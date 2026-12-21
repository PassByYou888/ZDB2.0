unit Z.ZDB2.Server.Catalog;
(* The method catalog: what this server can do, who may do it, and what each
  method needs - stored as data, not as a chain of if-statements.

  Why it is data: three separate consumers read this table and must never
  disagree. The dispatcher uses it to route a name to code; the permission gate
  uses it to refuse a caller before any handler runs; and method.list /
  method.describe hand it to a client so a front end can build its own form
  without hard-coding the schema. If the table is the code, the third consumer
  does not exist and every client ends up re-implementing the first two.

  What this unit deliberately does NOT know: storage, sessions, transports. It
  holds descriptors plus an opaque handler reference, and the handler is only
  ever invoked by the dispatcher. That is what makes the catalog testable on its
  own - a test can register two methods, check that an unknown name is refused,
  and check that a write method is denied to a read-only session, without a
  database and without a socket.

  Invariants enforced here:
    * a method name is unique; a duplicate registration raises instead of
      silently shadowing a handler, because a shadowed handler is a permission
      check that stops running;
    * a method name is a non-empty ASCII token (dots allowed) - it travels on a
      wire and lands in logs, so anything that needs quoting is refused at
      registration time rather than at three in the morning;
    * every method declares its permissions. A method with an empty set is
      reachable by anyone holding a session, which is a deliberate statement and
      therefore must be written down, not defaulted. *)

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, SyncObjs,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.Status, Z.Json,
  Z.ZDB2.Server.Types;

type
  EZDB2SrvCatalog = class(Exception);

  { A registered method plus its runtime counters.

    Sender in the handler is the dispatcher object that owns the registration, so
    the catalog never needs to know what a dispatcher is. The counters live here,
    next to the descriptor, because "how many times was this refused" and "how
    slow is this method" are questions about a method, not about a session. }
  TZDB2SrvHandlerEvent = function(Sender: TObject; Req: TZDB2SrvRequest;
    Resp: TZDB2SrvResponse): Boolean of object;

  TZDB2SrvMethodEntry = class(TCore_Object_Intermediate)
  public
    Info: TZDB2SrvMethodInfo;
    Handler: TZDB2SrvHandlerEvent;
    { Cleared by configuration, not by the handler: a method that refuses to run
      is different from a method that runs and fails, and the difference must be
      visible in method.list. }
    Enabled: Boolean;
    { Observability, kept per method: calls, refusals, errors, total wall time.
      Refusals are counted separately because a spike in denials is a security
      signal, not a performance one. }
    Calls: Int64;
    Denials: Int64;
    Errors: Int64;
    Total_MS: Int64;
    Max_MS: Int64;
    destructor Destroy; override;
  end;

  TZDB2MethodRegistry = class(TCore_Object_Intermediate)
  private
    FEntries: TList;
    FGuard: TCriticalSection;
    function Index_Of(const Name: string): Integer;
  public
    constructor Create;
    destructor Destroy; override;

    { Registers one method. Raises EZDB2SrvCatalog on a duplicate name or an
      unusable name; returns the entry so a caller can flip Enabled later. }
    function Register(const Info: TZDB2SrvMethodInfo;
      Handler: TZDB2SrvHandlerEvent): TZDB2SrvMethodEntry;
    { Convenience overload for the common shape: a name, its permission set, a
      one-line summary and a read-only flag. Parameters are added by the caller
      afterwards through Add_Param, which keeps the table literal readable. }
    function Register_(const Name: string; const Perms: TZDB2SrvPerms;
      const Summary: string; Read_Only: Boolean;
      Handler: TZDB2SrvHandlerEvent): TZDB2SrvMethodEntry;

    function Count: Integer;
    function Get(Index: Integer): TZDB2SrvMethodEntry;
    { Nil when the name is not registered. The dispatcher turns that into
      scUnknownMethod; it is not an exception because an unknown method is a
      client mistake the server is expected to answer. }
    function Find(const Name: string): TZDB2SrvMethodEntry;
    { Fills a caller-owned array sorted by name, so two listings of the same
      catalog are byte-identical and a client can diff them. }
    procedure List(out Arr: TZDB2SrvMethodInfoArray);
    { A human table for the command line: one method per line with its
      permissions, its read-only flag and its summary. This is the "one command
      lists every method and what it requires" evidence, and it needs no live
      session because the catalog is static data. }
    function Dump_Text: string;
    { The same table as one JSON document, for method.list. }
    procedure Dump_Json(J: TZJ);
  end;

{ Adds one declared parameter to a descriptor. A free function rather than a
  method on the record, because the record is a value type that travels by copy
  and a dot-call on a copy would edit nothing. }
procedure ZDB2SrvMethod_Add_Param(var Info: TZDB2SrvMethodInfo;
  const Name, Kind_Text: string; Required: Boolean; const Text_: string);

{ True when Name is a usable method name: non-empty, ASCII, no whitespace, no
  quotes, dots allowed. Checked at registration so an unlintable name cannot
  reach a log or a URL. }
function ZDB2SrvMethod_Name_Ok(const Name: string): Boolean;

{ The permission gate, isolated so it can be tested without a dispatcher.
  Returns scOK when Held covers Required_, scPermissionDenied otherwise, and
  scDisabled when the method is switched off. The message names the missing
  permission, because "access denied" without the missing bit is a support
  ticket. }
function ZDB2Srv_Authorize(Entry: TZDB2SrvMethodEntry;
  const Held: TZDB2SrvPerms; out Code_: TZDB2SrvCode;
  out Message_: string): Boolean;

implementation

destructor TZDB2SrvMethodEntry.Destroy;
begin
  SetLength(Info.Params, 0);
  inherited Destroy;
end;

procedure ZDB2SrvMethod_Add_Param(var Info: TZDB2SrvMethodInfo;
  const Name, Kind_Text: string; Required: Boolean; const Text_: string);
var
  n: Integer;
begin
  n := Length(Info.Params);
  SetLength(Info.Params, n + 1);
  Info.Params[n] := ZDB2SrvParam_Make(Name, Kind_Text, Required, Text_);
end;

function ZDB2SrvMethod_Name_Ok(const Name: string): Boolean;
var
  i: Integer;
  c: Char;
begin
  Result := False;
  if Name = '' then
      exit;
  if Length(Name) > 64 then
      exit;
  for i := 1 to Length(Name) do
    begin
      c := Name[i];
      if (c >= 'a') and (c <= 'z') then
          continue;
      if (c >= 'A') and (c <= 'Z') then
          continue;
      if (c >= '0') and (c <= '9') then
          continue;
      if (c = '.') or (c = '_') or (c = '-') then
          continue;
      exit;
    end;
  Result := True;
end;

function ZDB2Srv_Authorize(Entry: TZDB2SrvMethodEntry;
  const Held: TZDB2SrvPerms; out Code_: TZDB2SrvCode;
  out Message_: string): Boolean;
var
  missing: TZDB2SrvPerms;
  p: TZDB2SrvPerm;
  txt: string;
begin
  Code_ := scOK;
  Message_ := '';
  Result := False;
  if Entry = nil then
    begin
      Code_ := scUnknownMethod;
      Message_ := ZDB2SrvCode_Text(scUnknownMethod);
      exit;
    end;
  if not Entry.Enabled then
    begin
      Code_ := scDisabled;
      Message_ := 'method "' + Entry.Info.Name + '" is switched off on this server';
      exit;
    end;
  missing := Entry.Info.Perms - Held;
  if missing <> [] then
    begin
      txt := '';
      for p := Low(TZDB2SrvPerm) to High(TZDB2SrvPerm) do
        if p in missing then
          begin
            if txt <> '' then
                txt := txt + ',';
            txt := txt + ZDB2SrvPerm_Name(p);
          end;
      Code_ := scPermissionDenied;
      Message_ := 'method "' + Entry.Info.Name + '" requires ' + txt;
      exit;
    end;
  Code_ := scOK;
  Result := True;
end;

{ ---------------------------------------------------------------- registry }

constructor TZDB2MethodRegistry.Create;
begin
  inherited Create;
  FEntries := TList.Create;
  FGuard := TCriticalSection.Create;
end;

destructor TZDB2MethodRegistry.Destroy;
var
  i: Integer;
begin
  for i := 0 to FEntries.Count - 1 do
      TZDB2SrvMethodEntry(FEntries[i]).Free;
  DisposeObject(FEntries);
  DisposeObject(FGuard);
  inherited Destroy;
end;

function TZDB2MethodRegistry.Index_Of(const Name: string): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to FEntries.Count - 1 do
    if TZDB2SrvMethodEntry(FEntries[i]).Info.Name = Name then
        exit(i);
end;

function TZDB2MethodRegistry.Register(const Info: TZDB2SrvMethodInfo;
  Handler: TZDB2SrvHandlerEvent): TZDB2SrvMethodEntry;
var
  e: TZDB2SrvMethodEntry;
begin
  if not ZDB2SrvMethod_Name_Ok(Info.Name) then
      raise EZDB2SrvCatalog.CreateFmt('unusable method name "%s": use ASCII letters, ' +
        'digits, dot, underscore or hyphen (at most 64 characters)', [Info.Name]);

  FGuard.Enter;
  try
    if Index_Of(Info.Name) >= 0 then
        raise EZDB2SrvCatalog.CreateFmt('method "%s" is already registered; a ' +
          'duplicate would shadow the first handler', [Info.Name]);

    e := TZDB2SrvMethodEntry.Create;
    e.Info := Info;
    e.Handler := Handler;
    e.Enabled := True;
    FEntries.Add(e);
    Result := e;
  finally
    FGuard.Leave;
  end;
end;

function TZDB2MethodRegistry.Register_(const Name: string;
  const Perms: TZDB2SrvPerms; const Summary: string; Read_Only: Boolean;
  Handler: TZDB2SrvHandlerEvent): TZDB2SrvMethodEntry;
var
  Info: TZDB2SrvMethodInfo;
begin
  Info.Name := Name;
  Info.Perms := Perms;
  Info.Summary := Summary;
  Info.Read_Only := Read_Only;
  SetLength(Info.Params, 0);
  Result := Register(Info, Handler);
end;

function TZDB2MethodRegistry.Count: Integer;
begin
  FGuard.Enter;
  try
    Result := FEntries.Count;
  finally
    FGuard.Leave;
  end;
end;

function TZDB2MethodRegistry.Get(Index: Integer): TZDB2SrvMethodEntry;
begin
  Result := nil;
  FGuard.Enter;
  try
    if (Index >= 0) and (Index < FEntries.Count) then
        Result := TZDB2SrvMethodEntry(FEntries[Index]);
  finally
    FGuard.Leave;
  end;
end;

function TZDB2MethodRegistry.Find(const Name: string): TZDB2SrvMethodEntry;
var
  i: Integer;
begin
  Result := nil;
  FGuard.Enter;
  try
    i := Index_Of(Name);
    if i >= 0 then
        Result := TZDB2SrvMethodEntry(FEntries[i]);
  finally
    FGuard.Leave;
  end;
end;

procedure TZDB2MethodRegistry.List(out Arr: TZDB2SrvMethodInfoArray);
var
  i, j, n: Integer;
  tmp: TZDB2SrvMethodInfo;
begin
  FGuard.Enter;
  try
    n := FEntries.Count;
    SetLength(Arr, n);
    for i := 0 to n - 1 do
        Arr[i] := TZDB2SrvMethodEntry(FEntries[i]).Info;
  finally
    FGuard.Leave;
  end;

  { Insertion sort by name: the table has tens of entries, and this avoids
    depending on a string-list comparator whose collation differs per platform -
    the listing must be identical on Windows, Linux and FreeBSD. }
  for i := 1 to n - 1 do
    begin
      tmp := Arr[i];
      j := i - 1;
      while (j >= 0) and (Arr[j].Name > tmp.Name) do
        begin
          Arr[j + 1] := Arr[j];
          Dec(j);
        end;
      Arr[j + 1] := tmp;
    end;
end;

function TZDB2MethodRegistry.Dump_Text: string;
var
  Arr: TZDB2SrvMethodInfoArray;
  i: Integer;
  Info: TZDB2SrvMethodInfo;
  line: string;
  pad: Integer;
begin
  List(Arr);
  Result := 'METHOD' + #9 + 'PERMS' + #9 + 'R/W' + #9 + 'SUMMARY' + sLineBreak;
  for i := 0 to Length(Arr) - 1 do
    begin
      Info := Arr[i];
      pad := 28 - Length(Info.Name);
      if pad < 1 then
          pad := 1;
      line := Info.Name + StringOfChar(' ', pad) + #9;
      line := line + ZDB2SrvPerms_Text(Info.Perms);
      if Info.Perms = [] then
          line := line + '-';
      line := line + #9;
      if Info.Read_Only then
          line := line + 'R'
      else
          line := line + 'W';
      line := line + #9 + Info.Summary;
      Result := Result + line + sLineBreak;
    end;
end;

procedure TZDB2MethodRegistry.Dump_Json(J: TZJ);
var
  Arr: TZDB2SrvMethodInfoArray;
  i, k: Integer;
  Info: TZDB2SrvMethodInfo;
  e: TZDB2SrvMethodEntry;
  pa: TZ_JsonArray;
  o, po: TZJ;
begin
  if J = nil then
      exit;
  List(Arr);
  pa := J.A['methods'];
  pa.Clear;
  for i := 0 to Length(Arr) - 1 do
    begin
      Info := Arr[i];
      o := pa.AddObject;
      o.S['name'] := Info.Name;
      o.S['perms'] := ZDB2SrvPerms_Text(Info.Perms);
      o.B['read_only'] := Info.Read_Only;
      o.S['summary'] := Info.Summary;
      { The switch state is runtime, so it is read back from the entry rather
        than from the descriptor copy. }
      e := Find(Info.Name);
      o.B['enabled'] := (e <> nil) and e.Enabled;
      for k := 0 to Length(Info.Params) - 1 do
        begin
          po := o.A['params'].AddObject;
          po.S['name'] := Info.Params[k].Name;
          po.S['kind'] := ZDB2SrvParamKind_Name(Info.Params[k].Kind);
          po.B['required'] := Info.Params[k].Required;
          po.S['text'] := Info.Params[k].Text;
        end;
    end;
end;

end.

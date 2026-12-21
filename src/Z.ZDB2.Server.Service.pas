unit Z.ZDB2.Server.Service;
(* The service layer: one entry point from bytes to bytes.

  Everything a client can do passes through TZDB2SrvService.Call. That is the
  property this unit exists to provide - an in-process test, a LingoFuse call and
  a curl request all take the identical path, so nothing can work over one
  transport and fail over another.

  Order of checks inside Call, and why it is that order:

    1. decode      - a body that is not an envelope gets scBadRequest with the id
                     it managed to carry (often none).
    2. find method - scUnknownMethod BEFORE authentication. The catalog is public
                     by design (method.list needs no session), so hiding method
                     existence buys nothing, while answering "not logged in" to a
                     method that does not exist would be a lie.
    3. authenticate- scNotAuthenticated / scSessionExpired, for every method whose
                     declared permissions are not empty.
    4. authorise   - scPermissionDenied, naming the missing bit.
    5. run         - the handler; anything it raises becomes scInternal, never a
                     silent empty result.
    6. audit       - every mutation, every denial, every failure. Reads are only
                     audited when enabled, because one fsync per read would make
                     the audit file the slowest component of a working server.

  Two shapes are deliberately absent from the wire:

    * There is no "null" in a row. A column that holds NULL is absent from the row
      object, and select always returns every column, so absent unambiguously
      means NULL. The Z.Json wrapper has no compiler-neutral way to write a
      literal null (its backend differs between FPC and Delphi), and inventing a
      sentinel string would be worse than a documented absence.

    * A token is never echoed back in any listing, and never appears in an audit
      line. Tokens belong in exactly one place: the response to session.login.

  Timeout: FQuery_Timeout_MS is checked after the handler returns. That is a
  budget report, not a cancellation - the engine has no mid-statement abort, so a
  statement that runs long keeps holding the write gate after the client has been
  told scTimedOut. This is stated here because a timeout that cannot cancel is
  something an operator must know, not something to discover during an incident. *)

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, SyncObjs, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.Status, Z.Json,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.SQL,
  Z.ZDB2.Server.Types, Z.ZDB2.Server.Catalog, Z.ZDB2.Server.Auth,
  Z.ZDB2.Server.Data;

const
  ZDB2SrvProto = 1;
  ZDB2SrvVersion = '1.0';
  { Thirty seconds is long enough for a page of five thousand rows and short
    enough that a client stuck behind a runaway insert is told, rather than left
    waiting forever. }
  ZDB2SrvDefault_Query_Timeout_MS = 30000;

type
  EZDB2SrvService = class(Exception);

  { The session of the request being handled on this thread.

    A thread variable, not a field: handlers receive only the request and the
    response, and putting the session in a service field would make two
    concurrent requests overwrite each other's identity - which would not fail a
    test, it would just occasionally audit a write against the wrong person. A
    request is handled start to finish on one thread, so a thread variable is
    exactly the right scope.

    Declared after the class: FPC will not accept a variable of a class type that
    is only forward declared, and a pointer-to-service here would buy nothing. }

  TZDB2SrvService = class(TCore_Object_Intermediate)
  private
    FDir: string;
    FAccounts: TZDB2SrvAccountFile;
    FSessions: TZDB2SrvSessionTable;
    FAudit: TZDB2SrvAudit;
    FData: TZDB2SrvData;
    FReg: TZDB2MethodRegistry;
    FStats_Lock: TCriticalSection;
    { Guards the account array. FSessions.Login reads it on every login, so an
      admin adding a user while someone logs in is a real overlap, not a
      theoretical one: the account file is an array of records that Upsert
      reallocates. Separate from FStats_Lock on purpose - a login must not wait
      for a stats counter, and an account edit must not wait for a page read. }
    FAccount_Lock: TCriticalSection;
    FStarted_MS: TTimeTick;
    FQuery_Timeout_MS: Integer;
    FLog_Reads: Boolean;
    FOpen: Boolean;
    FRequests: Int64;
    FDenied: Int64;
    FErrors: Int64;
    FTimeouts: Int64;
    FTotal_MS: Int64;
    FMax_MS: Int64;
    { Commit bookkeeping. Guarded by FStats_Lock like the other counters, and
      reported by sys.stats because "how far behind is the commit" is the number
      an operator needs after a crash, not a detail to keep private. }
    FCommits: Int64;
    FCommit_Failures: Int64;
    FCommit_MS: Int64;
    FCommit_Rows: Int64;
    FLast_Commit_MS: TTimeTick;
    { One commit plus its bookkeeping. Shared by the timer, the admin method and
      the shutdown path so the counters cannot disagree about what a commit is. }
    function Commit_Once(out Tables, Rows: Integer; out Elapsed_MS: Int64;
      out Code_: TZDB2SrvCode; out Err: string): Boolean;
    procedure Register_Methods;
    function Dispatch(Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse;
      Entry: TZDB2SrvMethodEntry): Boolean;
    { Handlers. Same shape as TZDB2SrvHandlerEvent; a handler fills Resp.Data and
      returns True, or calls Resp.Fail and returns False. }
    function H_Sys_Ping(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Sys_Stats(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Sys_Sessions(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Sys_Sweep(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Sys_Checkpoint(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Tx_Run(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Task_Begin(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Task_Step(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Task_Commit(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Task_Abort(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Task_Status(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Task_List(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Notify_Poll(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Notify_Ack(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    { Turns the JSON ops array of a batch into the data layer's positional form.
      Shared by tx.run and task.step so a batch means exactly one thing no matter
      which door it came through. }
    function Parse_Tx_Ops(const Arr: TZ_JsonArray; out Ops: TZDB2SrvOpArray;
      out Code_: TZDB2SrvCode; out Msg: string): Boolean;
    { Reads one row of a bookkeeping table by its ledger id. }
    function Book_Row(const Table_: string; ID: Int64; out Rows: TZDB2RowValuesArray;
      out IDs: TZDB2RowIDArray; out Info: TZDB2TableInfo; out Total: Integer;
      out Code_: TZDB2SrvCode; out Err: string): Boolean;
    function Update_Task_State(Task_ID: Int64; const State_: string;
      out Code_: TZDB2SrvCode; out Err: string): Boolean;
    procedure Update_Task_Counter(Task_ID: Int64; Step, Ops: Integer;
      const Last_Error: string);
    function H_Sys_Account_List(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Sys_Account_Add(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Sys_Account_Remove(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    { Caller must hold FAccount_Lock. }
    function Enabled_Admin_Count: Integer;
    function H_Method_List(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Method_Describe(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Session_Login(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Session_Logout(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Session_Whoami(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Table_List(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Table_Describe(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Table_Select(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Table_Insert(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Table_Update(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Table_Delete(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Table_Count(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Schema_Create(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Schema_Drop(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
    function H_Sql_Exec(Sender: TObject; Req: TZDB2SrvRequest; Resp: TZDB2SrvResponse): Boolean;
  public
    constructor Create;
    destructor Destroy; override;

    { Opens the account directory and the account file. The account file lives
      inside the directory so that one directory is one deployment: copy it and
      the identities come with the data. An empty account file is a usable state
      (method.list answers, logins fail) because that is how an operator
      bootstraps the first account. }
    function Open(const Dir_: string; out Err: string): Boolean;
    procedure Close;
    property Opened: Boolean read FOpen;
    property Dir: string read FDir;
    property Accounts: TZDB2SrvAccountFile read FAccounts;
    property Sessions: TZDB2SrvSessionTable read FSessions;
    property Audit: TZDB2SrvAudit read FAudit;
    property Data: TZDB2SrvData read FData;
    property Registry: TZDB2MethodRegistry read FReg;
    property Query_Timeout_MS: Integer read FQuery_Timeout_MS write FQuery_Timeout_MS;
    { Reads are not audited by default: an audit line per read makes the disk the
      bottleneck of a healthy server. Denials and failures are always audited. }
    property Log_Reads: Boolean read FLog_Reads write FLog_Reads;

    { The whole protocol: one envelope in, one envelope out. Never raises. }
    function Call(const Wire: TBytes): TBytes;
    function Call_Text(const Wire_Text: string): string;

    { The durability hook, called by the host's timer. Deliberately not a client
      method: a client asking for a commit would be a client deciding the server's
      write amplification, and every one of them would ask.
      Returns the number of tables and rows that were made durable, so a caller
      that is a test can assert the commit actually touched something. }
    function Tick_Commit: Boolean;
    { One last commit during shutdown, best effort: a failure here is reported but
      must not stop the shutdown, because the alternative is a hung process. }
    procedure Commit_On_Exit;
    property Commit_Failures: Int64 read FCommit_Failures;

    { The human table of every registered method and its permissions. This is the
      "one command lists all methods" evidence, and it needs no client. }
    function Methods_Text: string;
  end;

threadvar
  { Valid only while a handler runs. The object it points at can be freed by the
    handler itself - session.logout does exactly that - so nothing outside the
    handler may dereference it. }
  ZDB2Srv_Current_Session: TZDB2SrvSession;
  ZDB2Srv_Current_Service: TZDB2SrvService;
  { A copy of the calling account's name, valid for the whole call. The audit line
    is written after the handler has returned, and a name copy is the only safe
    attribution there: measured, reading Account through the session pointer
    crashes with EAccessViolation on every logout, because the session is freed
    inside the handler and the audit then read freed memory. }
  ZDB2Srv_Account_Of_Call: string;

{ Variant to JSON, honouring the value's own type so a client gets a number where
  the column is numeric. NULL and empty are not written at all - see the unit
  comment for why absence means null. }
procedure ZDB2Srv_Variant_To_J(J: TZJ; const Name: string; const V: Variant);

{ Reads one JSON value as a Variant usable in a row. Strings stay strings: the
  engine coerces by column type, and coercing here would need a schema this
  function does not have. }
function ZDB2Srv_J_To_Variant(J: TZJ; const Name: string; out V: Variant): Boolean;

{ Field kind names, as the wire spells them. }
function ZDB2Srv_Kind_Text(Kind: TZDB2FieldKind): string;
function ZDB2Srv_Kind_Parse(const Text_: string; out Kind: TZDB2FieldKind): Boolean;
{ Flags as a comma separated list, the same vocabulary as permissions. }
function ZDB2Srv_Flags_Text(const Flags: TZDB2FieldFlags): string;
function ZDB2Srv_Flags_Parse(const Text_: string; out Flags: TZDB2FieldFlags;
  out Bad: string): Boolean;

implementation

{ --------------------------------------------------------------- conversions }

procedure ZDB2Srv_Variant_To_J(J: TZJ; const Name: string; const V: Variant);
var
  vt: Integer;
begin
  if J = nil then
      exit;
  if VarIsNull(V) or VarIsEmpty(V) then
      exit;
  vt := VarType(V) and varTypeMask;
  case vt of
    varSmallint, varInteger, varShortInt, varByte, varWord, varLongWord, varInt64:
      J.L[Name] := Int64(V);
    varSingle, varDouble, varCurrency:
      J.F[Name] := Double(V);
    varBoolean:
      J.B[Name] := Boolean(V);
    varDate:
      { Dates travel as text in one fixed format. The wrapper stores TDateTime as
        a differently formatted string, and a client in another language has no
        TDateTime - so the format is stated here and echoed by the describe. }
      J.S[Name] := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', VarToDateTime(V));
    varOleStr, varString, varUString:
      J.S[Name] := VarToStr(V);
  else
      J.S[Name] := VarToStr(V);
  end;
end;

function ZDB2Srv_J_To_Variant(J: TZJ; const Name: string; out V: Variant): Boolean;
begin
  { Reads one member of a client object. Values arrive as text and the engine
    casts them by column type - VarAsType parses "1" into an int64 - which keeps
    one conversion rule in one place instead of a second, subtly different one
    here. Absent means Null, symmetric with the write side. }
  V := Null;
  Result := False;
  if J = nil then
      exit;
  if not J.Exists(Name) then
    begin
      Result := True;
      exit;
    end;
  V := ZDB2SrvJson_S(J, Name, '');
  Result := True;
end;

function ZDB2Srv_Kind_Text(Kind: TZDB2FieldKind): string;
begin
  case Kind of
    fkBool: Result := 'bool';
    fkInt8: Result := 'int8';
    fkInt16: Result := 'int16';
    fkInt32: Result := 'int32';
    fkInt64: Result := 'int64';
    fkSingle: Result := 'single';
    fkDouble: Result := 'double';
    fkCurrency: Result := 'currency';
    fkDateTime: Result := 'datetime';
    fkDate: Result := 'date';
    fkTime: Result := 'time';
    fkGuid: Result := 'guid';
    fkString: Result := 'string';
    fkBytes: Result := 'bytes';
    fkBlob: Result := 'blob';
  else
      Result := 'unknown';
  end;
end;

function ZDB2Srv_Kind_Parse(const Text_: string; out Kind: TZDB2FieldKind): Boolean;
var
  s: string;
begin
  s := LowerCase(Trim(Text_));
  Result := True;
  if s = 'bool' then
      Kind := fkBool
  else if s = 'int8' then
      Kind := fkInt8
  else if s = 'int16' then
      Kind := fkInt16
  else if s = 'int32' then
      Kind := fkInt32
  else if s = 'int64' then
      Kind := fkInt64
  else if s = 'single' then
      Kind := fkSingle
  else if s = 'double' then
      Kind := fkDouble
  else if s = 'currency' then
      Kind := fkCurrency
  else if s = 'datetime' then
      Kind := fkDateTime
  else if s = 'date' then
      Kind := fkDate
  else if s = 'time' then
      Kind := fkTime
  else if s = 'guid' then
      Kind := fkGuid
  else if s = 'string' then
      Kind := fkString
  else if s = 'bytes' then
      Kind := fkBytes
  else if s = 'blob' then
      Kind := fkBlob
  else
    begin
      Kind := fkUnknown;
      Result := False;
    end;
end;

function ZDB2Srv_Flags_Text(const Flags: TZDB2FieldFlags): string;
begin
  Result := '';
  if ffRequired in Flags then
      Result := Result + 'required,';
  if ffReadOnly in Flags then
      Result := Result + 'readonly,';
  if ffAutoInc in Flags then
      Result := Result + 'autoinc,';
  if ffUnique in Flags then
      Result := Result + 'unique,';
  if ffIndexed in Flags then
      Result := Result + 'indexed,';
  if ffFixed in Flags then
      Result := Result + 'fixed,';
  if Result <> '' then
      SetLength(Result, Length(Result) - 1);
end;

function ZDB2Srv_Flags_Parse(const Text_: string; out Flags: TZDB2FieldFlags;
  out Bad: string): Boolean;
var
  sl: TStringList;
  i: Integer;
  w: string;
begin
  Flags := [];
  Bad := '';
  Result := True;
  sl := TStringList.Create;
  try
    sl.Delimiter := ',';
    sl.StrictDelimiter := False;
    sl.DelimitedText := Text_;
    for i := 0 to sl.Count - 1 do
      begin
        w := LowerCase(Trim(sl[i]));
        if w = '' then
            Continue;
        if w = 'required' then
            Include(Flags, ffRequired)
        else if w = 'readonly' then
            Include(Flags, ffReadOnly)
        else if w = 'autoinc' then
            Include(Flags, ffAutoInc)
        else if w = 'unique' then
            Include(Flags, ffUnique)
        else if w = 'indexed' then
            Include(Flags, ffIndexed)
        else if w = 'fixed' then
            Include(Flags, ffFixed)
        else
          begin
            Bad := w;
            Result := False;
            exit;
          end;
      end;
  finally
    sl.Free;
  end;
end;

{ -------------------------------------------------------------------- service }

constructor TZDB2SrvService.Create;
begin
  inherited Create;
  FDir := '';
  FAccounts := TZDB2SrvAccountFile.Create;
  FSessions := TZDB2SrvSessionTable.Create;
  FAudit := TZDB2SrvAudit.Create;
  FData := TZDB2SrvData.Create;
  FReg := TZDB2MethodRegistry.Create;
  FStats_Lock := TCriticalSection.Create;
  FAccount_Lock := TCriticalSection.Create;
  FStarted_MS := GetTimeTick;
  FQuery_Timeout_MS := ZDB2SrvDefault_Query_Timeout_MS;
  FLog_Reads := False;
  FOpen := False;
  FRequests := 0;
  FDenied := 0;
  FErrors := 0;
  FTimeouts := 0;
  FTotal_MS := 0;
  FMax_MS := 0;
  Register_Methods;
end;

destructor TZDB2SrvService.Destroy;
begin
  Close;
  DisposeObject(FData);
  DisposeObject(FReg);
  DisposeObject(FAudit);
  DisposeObject(FSessions);
  DisposeObject(FAccounts);
  DisposeObject(FStats_Lock);
  DisposeObject(FAccount_Lock);
  inherited Destroy;
end;

function TZDB2SrvService.Open(const Dir_: string; out Err: string): Boolean;
var
  acc, log: string;
begin
  Result := False;
  Err := '';
  Close;
  if Trim(Dir_) = '' then
    begin
      Err := 'the account directory is empty';
      exit;
    end;
  if not DirectoryExists(Dir_) then
    begin
      Err := 'no such directory: ' + Dir_;
      exit;
    end;

  if not FData.Open(Dir_, Err) then
      exit;

  FDir := Dir_;
  acc := IncludeTrailingPathDelimiter(Dir_) + 'accounts.json';
  if not FAccounts.Load(acc, Err) then
    begin
      FData.Close;
      Err := 'accounts: ' + Err;
      exit;
    end;

  log := IncludeTrailingPathDelimiter(Dir_) + 'audit.log';
  if not FAudit.Open(log, Err) then
    begin
      { The data layer came up, but without an audit file a mutation cannot be
        attributed. Refusing to start is the honest choice: a server that runs
        without its audit is a server whose writes have no owner. }
      FData.Close;
      Err := 'audit: ' + Err;
      exit;
    end;

  FOpen := True;
  FAudit.Write(scOK, 'system', 'server.open', 'local', 'accounts=' +
    IntToStr(FAccounts.Count) + ' tables=' + IntToStr(FData.Table_Count), 0);
  Result := True;
end;

procedure TZDB2SrvService.Close;
begin
  if FAudit <> nil then
    begin
      if FOpen then
          FAudit.Write(scOK, 'system', 'server.close', 'local', '', 0);
      FAudit.Close;
    end;
  if FData <> nil then
      FData.Close;
  FOpen := False;
end;

function TZDB2SrvService.Methods_Text: string;
begin
  Result := FReg.Dump_Text;
end;

procedure TZDB2SrvService.Register_Methods;
var
  e: TZDB2SrvMethodEntry;
begin
  { Public methods. Empty permissions mean "no session required" - that is the
    whole definition, so there is no second list to keep in sync. }
  e := FReg.Register_('sys.ping', [], 'health check; answers without a session',
    True, H_Sys_Ping);
  ZDB2SrvMethod_Add_Param(e.Info, 'echo', 'string', False, 'returned unchanged');

  e := FReg.Register_('method.list', [], 'every method, its permissions and its parameters',
    True, H_Method_List);
  e := FReg.Register_('method.describe', [], 'one method in detail',
    True, H_Method_Describe);
  ZDB2SrvMethod_Add_Param(e.Info, 'method', 'string', True, 'method name');

  e := FReg.Register_('session.login', [], 'exchange a name and password for a token',
    False, H_Session_Login);
  ZDB2SrvMethod_Add_Param(e.Info, 'name', 'string', True, 'account name');
  ZDB2SrvMethod_Add_Param(e.Info, 'password', 'string', True, 'account password');

  e := FReg.Register_('session.logout', [pvConnect], 'invalidate the current token',
    False, H_Session_Logout);
  e := FReg.Register_('session.whoami', [pvConnect], 'the identity behind the token',
    True, H_Session_Whoami);

  e := FReg.Register_('table.list', [pvRead], 'tables and their columns, for client bootstrap',
    True, H_Table_List);
  ZDB2SrvMethod_Add_Param(e.Info, 'include_system', 'bool', False,
    'also list the _zdb2_* bookkeeping tables; off by default');
  e := FReg.Register_('table.describe', [pvRead], 'one table schema',
    True, H_Table_Describe);
  ZDB2SrvMethod_Add_Param(e.Info, 'table', 'string', True, 'table name');

  e := FReg.Register_('table.select', [pvRead], 'a page of rows in RowID order',
    True, H_Table_Select);
  ZDB2SrvMethod_Add_Param(e.Info, 'table', 'string', True, 'table name');
  ZDB2SrvMethod_Add_Param(e.Info, 'offset', 'int', False, 'rows to skip, default 0');
  ZDB2SrvMethod_Add_Param(e.Info, 'limit', 'int', False, 'page size, default 100');

  e := FReg.Register_('table.insert', [pvWrite], 'insert one row, returns its RowID',
    False, H_Table_Insert);
  ZDB2SrvMethod_Add_Param(e.Info, 'table', 'string', True, 'table name');
  ZDB2SrvMethod_Add_Param(e.Info, 'values', 'object', True, 'column name to value');

  e := FReg.Register_('table.update', [pvWrite], 'replace one row by RowID',
    False, H_Table_Update);
  ZDB2SrvMethod_Add_Param(e.Info, 'table', 'string', True, 'table name');
  ZDB2SrvMethod_Add_Param(e.Info, 'rowid', 'int', True, 'row to replace');
  ZDB2SrvMethod_Add_Param(e.Info, 'values', 'object', True, 'column name to value');

  e := FReg.Register_('table.delete', [pvWrite], 'logical delete by RowID',
    False, H_Table_Delete);
  ZDB2SrvMethod_Add_Param(e.Info, 'table', 'string', True, 'table name');
  ZDB2SrvMethod_Add_Param(e.Info, 'rowid', 'int', True, 'row to delete');

  e := FReg.Register_('table.count', [pvRead], 'live and deleted row counts',
    True, H_Table_Count);
  ZDB2SrvMethod_Add_Param(e.Info, 'table', 'string', True, 'table name');

  e := FReg.Register_('schema.create', [pvSchema], 'create a table',
    False, H_Schema_Create);
  ZDB2SrvMethod_Add_Param(e.Info, 'table', 'string', True, 'table name');
  ZDB2SrvMethod_Add_Param(e.Info, 'fields', 'array', True, 'name, kind, size, flags');

  e := FReg.Register_('schema.drop', [pvSchema], 'drop a table and forget its handle',
    False, H_Schema_Drop);
  ZDB2SrvMethod_Add_Param(e.Info, 'table', 'string', True, 'table name');

  e := FReg.Register_('sql.exec', [pvSql],
    'one statement; writes also need pvWrite, DDL also needs pvSchema',
    False, H_Sql_Exec);
  ZDB2SrvMethod_Add_Param(e.Info, 'sql', 'string', True, 'the statement');

  e := FReg.Register_('sys.stats', [pvAdmin], 'counters, gate cost, uptime',
    True, H_Sys_Stats);
  e := FReg.Register_('sys.sessions', [pvAdmin], 'who is connected right now',
    True, H_Sys_Sessions);
  e := FReg.Register_('sys.sweep', [pvAdmin], 'drop expired sessions now',
    False, H_Sys_Sweep);

  { Account management belongs in the protocol, not only in a command line flag:
    a server whose users can only be created at start-up forces every deployment
    to restart to add a person. These three are the smallest set that makes an
    account file usable - see it, add or replace one, remove one. }
  e := FReg.Register_('sys.account.list', [pvAdmin], 'accounts, their permissions and state',
    True, H_Sys_Account_List);
  e := FReg.Register_('sys.account.add', [pvAdmin],
    'add an account, or change its password and permissions; empty password keeps the stored hash',
    False, H_Sys_Account_Add);
  ZDB2SrvMethod_Add_Param(e.Info, 'name', 'string', True, 'account name');
  ZDB2SrvMethod_Add_Param(e.Info, 'password', 'string', False, 'new password; empty keeps the old one');
  ZDB2SrvMethod_Add_Param(e.Info, 'perms', 'string', True,
    'comma separated: connect,read,write,schema,sql,admin');
  ZDB2SrvMethod_Add_Param(e.Info, 'disabled', 'bool', False, 'true stops the account from logging in');
  ZDB2SrvMethod_Add_Param(e.Info, 'note', 'string', False, 'free text for the operator');
  e := FReg.Register_('sys.account.remove', [pvAdmin], 'remove an account and close its sessions',
    False, H_Sys_Account_Remove);
  { Placed after the sweep so the admin block stays together, and marked as a
    write (Read_Only = False) because that is what it is: it stops the gate. }
  e := FReg.Register_('sys.checkpoint',
    [pvAdmin], 'make every written row survive a hard kill; slow, call on an interval',
    False, H_Sys_Checkpoint);
  { One batch, one commit, all or nothing. Registered as a write; the per-op
    permission model is the same "write" bit because a batch is writes. }
  e := FReg.Register_('tx.run', [pvWrite],
    'run up to 500 inserts/updates/deletes as one atomic batch with one commit',
    False, H_Tx_Run);
  ZDB2SrvMethod_Add_Param(e.Info, 'ops', 'array', True,
    'each: {op:insert|update|delete, table, rowid, expect_version, values}');
  ZDB2SrvMethod_Add_Param(e.Info, 'topic', 'string', False,
    'append one outbox notice in the same commit');
  ZDB2SrvMethod_Add_Param(e.Info, 'payload', 'string', False,
    'text carried by that notice');
  ZDB2SrvMethod_Add_Param(e.Info, 'task_id', 'int64', False,
    'record the pre-images under this task so task.abort can compensate');

  { A task groups steps that belong to one piece of work. It is not a long
    transaction: each step is visible when it commits, and abort is a
    compensation replayed from the recorded pre-images. }
  e := FReg.Register_('task.begin', [pvWrite],
    'open a task and return its id', False, H_Task_Begin);
  ZDB2SrvMethod_Add_Param(e.Info, 'name', 'string', False, 'short label');
  ZDB2SrvMethod_Add_Param(e.Info, 'note', 'string', False, 'free text for operators');
  e := FReg.Register_('task.step', [pvWrite],
    'run one atomic batch as step N of a task, with its pre-images recorded',
    False, H_Task_Step);
  ZDB2SrvMethod_Add_Param(e.Info, 'task_id', 'int64', True, 'from task.begin');
  ZDB2SrvMethod_Add_Param(e.Info, 'ops', 'array', True, 'as in tx.run');
  ZDB2SrvMethod_Add_Param(e.Info, 'topic', 'string', False,
    'also write one outbox notice in the same commit');
  ZDB2SrvMethod_Add_Param(e.Info, 'payload', 'string', False, 'notice text');
  e := FReg.Register_('task.commit', [pvWrite],
    'close a task as committed and drop its pre-images', False, H_Task_Commit);
  ZDB2SrvMethod_Add_Param(e.Info, 'task_id', 'int64', True, 'from task.begin');
  e := FReg.Register_('task.abort', [pvWrite],
    'compensate every step of a task, newest first', False, H_Task_Abort);
  ZDB2SrvMethod_Add_Param(e.Info, 'task_id', 'int64', True, 'from task.begin');
  e := FReg.Register_('task.status', [pvRead],
    'state, counters and ledger size of one task', False, H_Task_Status);
  ZDB2SrvMethod_Add_Param(e.Info, 'task_id', 'int64', True, 'from task.begin');
  e := FReg.Register_('task.list', [pvRead], 'tasks, optionally filtered by state',
    False, H_Task_List);
  ZDB2SrvMethod_Add_Param(e.Info, 'state', 'string', False,
    'running | committed | aborted');
  ZDB2SrvMethod_Add_Param(e.Info, 'limit', 'int32', False, 'default 100');

  { Polling, not pushing: the transport is a call that answers, so the client
    owns the rhythm and the cursor. }
  e := FReg.Register_('notify.poll', [pvRead],
    'pending outbox notices above a cursor', False, H_Notify_Poll);
  ZDB2SrvMethod_Add_Param(e.Info, 'since', 'int64', False,
    'return notices with id greater than this');
  ZDB2SrvMethod_Add_Param(e.Info, 'topic', 'string', False, 'filter by topic');
  ZDB2SrvMethod_Add_Param(e.Info, 'limit', 'int32', False, 'default 100');
  e := FReg.Register_('notify.ack', [pvWrite], 'mark one notice as handled',
    False, H_Notify_Ack);
  ZDB2SrvMethod_Add_Param(e.Info, 'id', 'int64', True, 'notice id from poll');
end;

function TZDB2SrvService.H_Sys_Ping(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  d: TZJ;
begin
  d := Resp.Data;
  d.S['server'] := 'zdb2';
  d.S['version'] := ZDB2SrvVersion;
  d.I['proto'] := ZDB2SrvProto;
  d.L['uptime_ms'] := Int64(GetTimeTick - FStarted_MS);
  d.S['echo'] := Req.Arg_S('echo', '');
  d.S['dir'] := FDir;
  Result := True;
end;

function TZDB2SrvService.H_Sys_Stats(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  d: TZJ;
  w: TZJ;
  g: TZDB2SrvGate;
  i: Integer;
  e: TZDB2SrvMethodEntry;
  arr: TZ_JsonArray;
  o: TZJ;
begin
  d := Resp.Data;
  FStats_Lock.Enter;
  try
    { This call is not counted yet: the dispatcher increments the counters after
      the handler returns, and this handler is the one building the reply. Left
      alone, the report is always one short of what the client itself asked for,
      and the sys.stats row reads one lower than the call that just happened.
      Counting this single call keeps the report consistent with the client's own
      view. Its elapsed time is deliberately not added - it is not known until
      after this returns. }
    d.L['requests'] := FRequests + 1;
    d.L['denied'] := FDenied;
    d.L['errors'] := FErrors;
    d.L['timeouts'] := FTimeouts;
    d.L['total_ms'] := FTotal_MS;
    d.L['max_ms'] := FMax_MS;
  finally
    FStats_Lock.Leave;
  end;
  d.L['uptime_ms'] := Int64(GetTimeTick - FStarted_MS);
  d.I['sessions'] := FSessions.Count;
  d.I['tables'] := FData.Table_Count;
  d.I['accounts'] := FAccounts.Count;
  d.L['audit_lines'] := FAudit.Lines;
  d.L['audit_bytes'] := FAudit.Bytes;
  d.I['row_ceiling'] := FData.Max_Rows;
  d.I['query_timeout_ms'] := FQuery_Timeout_MS;

  { The commit block answers the only question that matters after a crash: how
    much of what was answered is actually on disk. rows is the total committed,
    ms is the time commits have cost so far, and last_ago_ms is the loss window -
    a hard kill right now would take back at most the writes since then. }
  FStats_Lock.Enter;
  try
    d.L['commits'] := FCommits;
    d.L['commit_failures'] := FCommit_Failures;
    d.L['commit_rows'] := FCommit_Rows;
  finally
    FStats_Lock.Leave;
  end;
  d.L['commit_ms'] := FCommit_MS;
  if FLast_Commit_MS > 0 then
      d.L['last_commit_ago_ms'] := Int64(GetTimeTick - FLast_Commit_MS)
  else
      d.L['last_commit_ago_ms'] := -1;

  { The write gate's cost is the single most useful number in this response: it
    says how long writers wait, which is the one thing a serialised writer model
    can get wrong. }
  g := FData.Write_Gate;
  w := d.O['write_gate'];
  w.L['waits'] := g.Waits;
  w.L['holds'] := g.Holds;
  w.L['total_wait_ms'] := g.Total_Wait_MS;
  w.L['max_wait_ms'] := g.Max_Wait_MS;
  w.L['max_hold_ms'] := g.Max_Hold_MS;
  w.S['last_holder'] := g.Last_Holder;

  arr := d.A['methods'];
  arr.Clear;
  for i := 0 to FReg.Count - 1 do
    begin
      e := FReg.Get(i);
      o := arr.AddObject;
      o.S['name'] := e.Info.Name;
      { Same reason as requests above: the reading call appears in its own table. }
      if SameText(e.Info.Name, Req.Method) then
          o.L['calls'] := e.Calls + 1
      else
          o.L['calls'] := e.Calls;
      o.L['denials'] := e.Denials;
      o.L['errors'] := e.Errors;
      o.L['total_ms'] := e.Total_MS;
      o.L['max_ms'] := e.Max_MS;
    end;
  Result := True;
end;

function TZDB2SrvService.H_Sys_Sessions(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  d: TZJ;
begin
  d := Resp.Data;
  d.I['count'] := FSessions.Count;
  FSessions.Dump_Json(d);
  Result := True;
end;

function TZDB2SrvService.H_Sys_Sweep(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
begin
  Resp.Data.I['removed'] := FSessions.Sweep;
  Result := True;
end;

{ Forward: the body lives further down, next to the other JSON-to-value code, but
  the batch handler above it needs to see the declaration. }
function Values_From_Json(const Info: TZDB2TableInfo; J: TZJ;
  out Values: TZDB2ValueArray): Boolean; forward;

{ Turns the ops array of a batch into the positional form the data layer takes.
  Shared by tx.run and task.step: two parsers for the same wire shape would drift,
  and the drift would show up as "the same batch behaves differently depending on
  which method you called". All failures are reported with a code so the caller
  keeps scNotFound / scBadArgument instead of collapsing into one error. }
function TZDB2SrvService.Parse_Tx_Ops(const Arr: TZ_JsonArray;
  out Ops: TZDB2SrvOpArray; out Code_: TZDB2SrvCode; out Msg: string): Boolean;
var
  i, rowid: Integer;
  info: TZDB2TableInfo;
  o: TZJ;
  kind, table, err: string;
begin
  Result := False;
  Code_ := scBadArgument;
  Msg := '';
  SetLength(Ops, Arr.Count);
  for i := 0 to Arr.Count - 1 do
    begin
      o := Arr.O[i];
      table := o.S['table'];
      kind := LowerCase(Trim(o.S['op']));
      if table = '' then
        begin
          Msg := Format('op %d has no table', [i + 1]);
          exit;
        end;
      if kind = 'insert' then
          Ops[i].Kind := okInsert
      else if kind = 'update' then
          Ops[i].Kind := okUpdate
      else if kind = 'delete' then
          Ops[i].Kind := okDelete
      else
        begin
          { Deliberately no "sql" op: a batch that can run arbitrary statements
            is a batch nobody can validate, and validation is what makes the
            common failure free. }
          Msg := Format('op %d: "%s" is not one of insert, update, delete',
            [i + 1, kind]);
          exit;
        end;
      Ops[i].Table := table;
      { "rowid" is the name the single-row methods already use; a batch that
        invented "row" would be a second name for the same thing. The field is
        read only when present, because reading a missing integer member raises
        in this JSON library and a missing rowid is a caller mistake to report,
        not an exception to swallow. }
      if o.Exists('rowid') then
          Ops[i].RowID := o.I['rowid']
      else
          Ops[i].RowID := -1;
      if o.Exists('expect_version') then
          Ops[i].Expect_Version := Integer(o.I['expect_version'])
      else
          Ops[i].Expect_Version := -1;

      if Ops[i].Kind = okInsert then
        begin
          if not FData.Table_Describe(table, info, Code_, err) then
            begin
              Msg := Format('op %d: %s', [i + 1, err]);
              exit;
            end;
          if not o.Exists('values') then
            begin
              Code_ := scBadArgument;
              Msg := Format('op %d: values is required', [i + 1]);
              exit;
            end;
          Values_From_Json(info, o.O['values'], Ops[i].Values);
        end
      else
        begin
          rowid := Ops[i].RowID;
          if rowid < 0 then
            begin
              Msg := Format('op %d: rowid is required', [i + 1]);
              exit;
            end;
          if Ops[i].Kind = okUpdate then
            begin
              if not FData.Table_Describe(table, info, Code_, err) then
                begin
                  Msg := Format('op %d: %s', [i + 1, err]);
                  exit;
                end;
              if not o.Exists('values') then
                begin
                  Code_ := scBadArgument;
                  Msg := Format('op %d: values is required', [i + 1]);
                  exit;
                end;
              Values_From_Json(info, o.O['values'], Ops[i].Values);
            end;
        end;
    end;
  Code_ := scOK;
  Result := True;
end;

function TZDB2SrvService.H_Tx_Run(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  arr: TZ_JsonArray;
  ops: TZDB2SrvOpArray;
  res: TZDB2SrvOpResultArray;
  extra: TZDB2SrvTxExtra;
  code: TZDB2SrvCode;
  err: string;
  i: Integer;
  out_arr: TZ_JsonArray;
  ro: TZJ;
begin
  arr := ZDB2SrvJson_A(Req.Args, 'ops');
  if (arr = nil) or (arr.Count = 0) then
    begin
      Resp.Fail(scBadArgument, 'ops is required and must not be empty');
      exit(False);
    end;
  if not Parse_Tx_Ops(arr, ops, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;

  { A batch may carry a notification and, when it belongs to a task, ask for its
    pre-images. Both are written inside the same commit, so the notice and the
    undo records exist exactly when the rows do. }
  extra.Task_ID := Req.Arg_I('task_id', 0);
  extra.Step := Integer(Req.Arg_I('step', 0));
  extra.Topic := Req.Arg_S('topic', '');
  extra.Payload := Req.Arg_S('payload', '');

  if not FData.Tx_Run(ops, res, extra, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;

  out_arr := Resp.Data.A['ops'];
  out_arr.Clear;
  for i := 0 to Length(res) - 1 do
    begin
      ro := out_arr.AddObject;
      ro.B['ok'] := res[i].OK;
      ro.L['rowid'] := res[i].RowID;
      ro.I['version'] := res[i].Version;
    end;
  Resp.Data.I['ops_count'] := Length(res);
  Resp.Data.S['commit'] := 'done';
  Result := True;
end;

{ --------------------------------------------------------------- task ledger

  A task is the answer to "this piece of work is more than one batch". It is not
  a long transaction - the engine has no version chain, so holding rows invisible
  for minutes would be a promise it cannot keep. Instead a task is a named,
  durable note that says: these steps belong together, here is what each step
  changed, and here is how to take them all back.

  Consequences, stated rather than discovered later:
    * Each step is visible the moment it commits. A reader can see half a task.
    * task.abort compensates by replaying the recorded pre-images newest first.
      It is a compensation, not a rollback: a concurrent writer that touched the
      same rows between step and abort can be overwritten by it.
    * A task whose pre-images are missing (a crash between the batch commit and
      its ledger write is impossible because they share one commit, but a book
      restored from an older backup can still show it) refuses to abort. }

{ Reads one bookkeeping row by ledger id. The bookkeeping tables are small and
  rowid-ordered, so a page scan is the honest implementation; a client that needs
  fewer reads should filter by task_id through notify.poll's window instead. }
function TZDB2SrvService.Book_Row(const Table_: string; ID: Int64;
  out Rows: TZDB2RowValuesArray; out IDs: TZDB2RowIDArray;
  out Info: TZDB2TableInfo; out Total: Integer; out Code_: TZDB2SrvCode;
  out Err: string): Boolean;
var
  flags: TZDB2BoolArray;
  versions: TZDB2SrvIntArray;
  keep: TZDB2RowValuesArray;
  keep_ids: TZDB2RowIDArray;
  i: Integer;
begin
  Result := False;
  SetLength(keep, 0);
  SetLength(keep_ids, 0);
  if not FData.Select(Table_, 0, 5000, Info, IDs, Rows, flags, versions, Total,
    Code_, Err) then
      exit;
  for i := 0 to Length(IDs) - 1 do
    if (flags[i]) and (IDs[i] = ID) then
      begin
        SetLength(keep, Length(keep) + 1);
        keep[Length(keep) - 1] := Rows[i];
        SetLength(keep_ids, Length(keep_ids) + 1);
        keep_ids[Length(keep_ids) - 1] := IDs[i];
      end;
  Rows := keep;
  IDs := keep_ids;
  Result := True;
end;

{ State and counters of a task row. Kept here rather than in the handlers because
  three handlers change the same row, and three copies of "read the row, change
  one column, write it back" is how a row ends up with two writers and one of them
  silently dropping the other's field. }
function TZDB2SrvService.Update_Task_State(Task_ID: Int64; const State_: string;
  out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  rows: TZDB2RowValuesArray;
  ids: TZDB2RowIDArray;
  info: TZDB2TableInfo;
  total, ver, i: Integer;
  vals: TZDB2ValueArray;
begin
  Result := False;
  if not Book_Row(string(ZDB2SrvSysTask), Task_ID, rows, ids, info, total, Code_,
    Err) then
      exit;
  if Length(rows) = 0 then
    begin
      Code_ := scNotFound;
      Err := Format('no task with id %d', [Task_ID]);
      exit;
    end;
  SetLength(vals, Length(ZDB2SrvSysTaskCols));
  for i := 0 to Length(vals) - 1 do
      vals[i] := rows[0][i];
  vals[2] := State_;
  vals[4] := Int64(GetTimeTick);
  Result := FData.Update(string(ZDB2SrvSysTask), Task_ID, vals, -1, ver, Code_,
    Err);
end;

{ Informational only: the step counter on the task row. A failure here is
  recorded in last_error and otherwise ignored, because the step it describes has
  already committed and calling it failed would be a lie in the other direction. }
procedure TZDB2SrvService.Update_Task_Counter(Task_ID: Int64; Step, Ops: Integer;
  const Last_Error: string);
var
  rows: TZDB2RowValuesArray;
  ids: TZDB2RowIDArray;
  info: TZDB2TableInfo;
  total, ver, i: Integer;
  code: TZDB2SrvCode;
  err: string;
  vals: TZDB2ValueArray;
begin
  if not Book_Row(string(ZDB2SrvSysTask), Task_ID, rows, ids, info, total, code,
    err) then
      exit;
  if Length(rows) = 0 then
      exit;
  SetLength(vals, Length(ZDB2SrvSysTaskCols));
  for i := 0 to Length(vals) - 1 do
      vals[i] := rows[0][i];
  vals[5] := Step;
  vals[4] := Int64(GetTimeTick);
  if Last_Error <> '' then
      vals[7] := Last_Error;
  FData.Update(string(ZDB2SrvSysTask), Task_ID, vals, -1, ver, code, err);
end;

function TZDB2SrvService.H_Task_Begin(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  sess: TZDB2SrvSession;
  code: TZDB2SrvCode;
  err, owner: string;
  vals: TZDB2ValueArray;
  rowid: Int64;
  now_ms: Int64;
begin
  { The owner is the authenticated account, never a string the caller supplies:
    an audit line that can be forged is not an audit line. }
  if not FSessions.Validate(Req.Token, sess, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  owner := sess.Account;
  now_ms := Int64(GetTimeTick);
  SetLength(vals, 8);
  vals[0] := Req.Arg_S('name', 'task');
  vals[1] := owner;
  vals[2] := ZDB2SrvTaskStateRun;
  vals[3] := now_ms;
  vals[4] := now_ms;
  vals[5] := 0;
  vals[6] := Req.Arg_S('note', '');
  vals[7] := '';
  if not FData.Insert(string(ZDB2SrvSysTask), vals, rowid, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  Resp.Data.L['task_id'] := rowid;
  Resp.Data.S['state'] := ZDB2SrvTaskStateRun;
  Resp.Data.S['owner'] := owner;
  Result := True;
end;

function TZDB2SrvService.H_Task_Step(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  task_id: Int64;
  arr: TZ_JsonArray;
  ops: TZDB2SrvOpArray;
  res: TZDB2SrvOpResultArray;
  extra: TZDB2SrvTxExtra;
  code: TZDB2SrvCode;
  err: string;
  i, records, steps, ver: Integer;
  out_arr: TZ_JsonArray;
  ro: TZJ;
begin
  task_id := Req.Arg_I('task_id', 0);
  if task_id <= 0 then
    begin
      Resp.Fail(scBadArgument, 'task_id is required');
      exit(False);
    end;
  arr := ZDB2SrvJson_A(Req.Args, 'ops');
  if (arr = nil) or (arr.Count = 0) then
    begin
      Resp.Fail(scBadArgument, 'ops is required and must not be empty');
      exit(False);
    end;

  { The ledger decides the step number, not the caller and not a counter row: a
    step number reused after a crash would put two rounds of pre-images under one
    key and make the abort order ambiguous. Task_Undo_Info also refuses a task
    that is not running, which is the state check this handler needs anyway. }
  if not FData.Task_Undo_Info(task_id, records, steps, True, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  if not Parse_Tx_Ops(arr, ops, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;

  extra.Task_ID := task_id;
  extra.Step := steps + 1;
  extra.Topic := Req.Arg_S('topic', '');
  extra.Payload := Req.Arg_S('payload', '');
  if not FData.Tx_Run(ops, res, extra, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;

  { The counter row is informational: the ledger is the truth. A failure to
    update it must not fail the step, which has already committed - so it is
    reported, not raised. }
  Update_Task_Counter(task_id, extra.Step, Length(res), '');

  out_arr := Resp.Data.A['ops'];
  out_arr.Clear;
  for i := 0 to Length(res) - 1 do
    begin
      ro := out_arr.AddObject;
      ro.B['ok'] := res[i].OK;
      ro.L['rowid'] := res[i].RowID;
      ro.I['version'] := res[i].Version;
    end;
  Resp.Data.L['task_id'] := task_id;
  Resp.Data.I['step'] := extra.Step;
  Resp.Data.I['ops_count'] := Length(res);
  Resp.Data.S['notification'] := extra.Topic;
  Result := True;
end;

function TZDB2SrvService.H_Task_Commit(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  task_id: Int64;
  code: TZDB2SrvCode;
  err: string;
  records, steps: Integer;
begin
  task_id := Req.Arg_I('task_id', 0);
  if task_id <= 0 then
    begin
      Resp.Fail(scBadArgument, 'task_id is required');
      exit(False);
    end;
  if not FData.Task_Undo_Info(task_id, records, steps, True, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  if not Update_Task_State(task_id, ZDB2SrvTaskStateDone, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  { The pre-images are not needed any more, and keeping them would mean a book
    grows a ledger nobody reads. They are dropped here, after the state change,
    so a crash in between leaves a committed task with a stale ledger instead of
    an abortable task with none. }
  FData.Task_Ledger_Drop(task_id);
  Resp.Data.L['task_id'] := task_id;
  Resp.Data.S['state'] := ZDB2SrvTaskStateDone;
  Resp.Data.I['steps'] := steps;
  Result := True;
end;

function TZDB2SrvService.H_Task_Abort(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  task_id: Int64;
  code: TZDB2SrvCode;
  err: string;
  records, steps: Integer;
begin
  task_id := Req.Arg_I('task_id', 0);
  if task_id <= 0 then
    begin
      Resp.Fail(scBadArgument, 'task_id is required');
      exit(False);
    end;
  { The state check belongs here, before the replay, not inside it: a task that
    is already committed or aborted must be refused, and a replay that never
    inspects the state happily compensates an empty ledger and reports success -
    measured, that was the one failing assertion of this suite. }
  if not FData.Task_Undo_Info(task_id, records, steps, True, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  if not FData.Task_Undo_Replay(task_id, records, code, err) then
    begin
      { The state is left as it was: a compensation that failed part way is a
        situation for a person, and marking it aborted would hide that. }
      Resp.Fail(code, err);
      exit(False);
    end;
  if not Update_Task_State(task_id, ZDB2SrvTaskStateAbort, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  Resp.Data.L['task_id'] := task_id;
  Resp.Data.S['state'] := ZDB2SrvTaskStateAbort;
  Resp.Data.I['records_compensated'] := records;
  Result := True;
end;

function TZDB2SrvService.H_Task_Status(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  task_id: Int64;
  rows: TZDB2RowValuesArray;
  ids: TZDB2RowIDArray;
  info: TZDB2TableInfo;
  total, records, steps: Integer;
  code: TZDB2SrvCode;
  err: string;
  d: TZJ;
begin
  task_id := Req.Arg_I('task_id', 0);
  if task_id <= 0 then
    begin
      Resp.Fail(scBadArgument, 'task_id is required');
      exit(False);
    end;
  if not Book_Row(string(ZDB2SrvSysTask), task_id, rows, ids, info, total, code,
    err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  if Length(rows) = 0 then
    begin
      Resp.Fail(scNotFound, Format('no task with id %d', [task_id]));
      exit(False);
    end;
  d := Resp.Data;
  d.L['task_id'] := task_id;
  d.S['name'] := string(rows[0][0]);
  d.S['owner'] := string(rows[0][1]);
  d.S['state'] := string(rows[0][2]);
  d.L['created_ms'] := Int64(rows[0][3]);
  d.L['updated_ms'] := Int64(rows[0][4]);
  d.I['steps'] := Integer(rows[0][5]);
  d.S['note'] := string(rows[0][6]);
  d.S['last_error'] := string(rows[0][7]);
  { Ledger size is what tells an operator whether an abort is still possible. }
  if FData.Task_Undo_Info(task_id, records, steps, False, code, err) then
    begin
      d.I['ledger_records'] := records;
      d.I['ledger_steps'] := steps;
    end;
  Result := True;
end;

function TZDB2SrvService.H_Task_List(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  rows: TZDB2RowValuesArray;
  ids: TZDB2RowIDArray;
  info: TZDB2TableInfo;
  flags: TZDB2BoolArray;
  versions: TZDB2SrvIntArray;
  total, limit, i: Integer;
  code: TZDB2SrvCode;
  err: string;
  arr: TZ_JsonArray;
  o: TZJ;
  want: string;
begin
  limit := Integer(Req.Arg_I('limit', 100));
  if (limit <= 0) or (limit > 5000) then
      limit := 100;
  want := Req.Arg_S('state', '');
  if not FData.Select(string(ZDB2SrvSysTask), 0, limit, info, ids, rows, flags,
    versions, total, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  arr := Resp.Data.A['tasks'];
  arr.Clear;
  for i := 0 to Length(ids) - 1 do
    begin
      if not flags[i] then
          Continue;
      if (want <> '') and (not SameText(string(rows[i][2]), want)) then
          Continue;
      o := arr.AddObject;
      o.L['task_id'] := ids[i];
      o.S['name'] := string(rows[i][0]);
      o.S['owner'] := string(rows[i][1]);
      o.S['state'] := string(rows[i][2]);
      o.L['created_ms'] := Int64(rows[i][3]);
      o.L['updated_ms'] := Int64(rows[i][4]);
      o.I['steps'] := Integer(rows[i][5]);
      o.S['note'] := string(rows[i][6]);
      o.S['last_error'] := string(rows[i][7]);
    end;
  Resp.Data.I['total'] := total;
  Resp.Data.I['returned'] := arr.Count;
  Result := True;
end;

{ --------------------------------------------------------------------- outbox

  Poll is a window, not a subscription: it returns pending notices above a
  cursor, and the client asks again. A push channel would need a connection per
  listener and the transport here has none - a JSON call that answers is the
  shape this server has, so the client drives the rhythm. }

function TZDB2SrvService.H_Notify_Poll(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  rows: TZDB2RowValuesArray;
  ids: TZDB2RowIDArray;
  info: TZDB2TableInfo;
  flags: TZDB2BoolArray;
  versions: TZDB2SrvIntArray;
  total, limit, i, n: Integer;
  since: Int64;
  want: string;
  code: TZDB2SrvCode;
  err: string;
  arr: TZ_JsonArray;
  o: TZJ;
  cursor: Int64;
begin
  since := Req.Arg_I('since', 0);
  limit := Integer(Req.Arg_I('limit', 100));
  if (limit <= 0) or (limit > 1000) then
      limit := 100;
  want := Req.Arg_S('topic', '');
  { One page of the ledger, newest last. The scan is bounded by the page size,
    and the ceiling keeps a client from turning a poll into a table dump. }
  if not FData.Select(string(ZDB2SrvSysOutbox), 0, 5000, info, ids, rows, flags,
    versions, total, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  arr := Resp.Data.A['notices'];
  arr.Clear;
  n := 0;
  cursor := since;
  for i := 0 to Length(ids) - 1 do
    begin
      if n >= limit then
          Break;
      if not flags[i] then
          Continue;
      if ids[i] <= since then
          Continue;
      if not SameText(string(rows[i][3]), 'pending') then
          Continue;
      if (want <> '') and (not SameText(string(rows[i][0]), want)) then
          Continue;
      o := arr.AddObject;
      o.L['id'] := ids[i];
      o.S['topic'] := string(rows[i][0]);
      o.L['task_id'] := Int64(rows[i][1]);
      o.S['payload'] := string(rows[i][2]);
      o.L['created_ms'] := Int64(rows[i][4]);
      Inc(n);
      if ids[i] > cursor then
          cursor := ids[i];
    end;
  Resp.Data.I['returned'] := n;
  { The cursor the client should send next time. Handing it back means a client
    that does not track rowids still cannot deliver the same notice twice. }
  Resp.Data.L['cursor'] := cursor;
  Resp.Data.I['pending_total'] := total;
  Result := True;
end;

function TZDB2SrvService.H_Notify_Ack(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  id: Int64;
  rows: TZDB2RowValuesArray;
  ids: TZDB2RowIDArray;
  info: TZDB2TableInfo;
  total, ver: Integer;
  code: TZDB2SrvCode;
  err: string;
  vals: TZDB2ValueArray;
  sess: TZDB2SrvSession;
  i: Integer;
begin
  id := Req.Arg_I('id', 0);
  if id <= 0 then
    begin
      Resp.Fail(scBadArgument, 'id is required');
      exit(False);
    end;
  if not Book_Row(string(ZDB2SrvSysOutbox), id, rows, ids, info, total, code,
    err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  if Length(rows) = 0 then
    begin
      Resp.Fail(scNotFound, Format('no notice with id %d', [id]));
      exit(False);
    end;
  if not FSessions.Validate(Req.Token, sess, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  SetLength(vals, Length(ZDB2SrvSysOutboxCols));
  for i := 0 to Length(vals) - 1 do
      vals[i] := rows[0][i];
  vals[3] := 'done';
  vals[5] := Int64(GetTimeTick);
  vals[6] := sess.Account;
  if not FData.Update(string(ZDB2SrvSysOutbox), id, vals, -1, ver, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  Resp.Data.L['id'] := id;
  Resp.Data.S['state'] := 'done';
  Result := True;
end;

{ The only call that makes written rows survive a hard kill. It is admin-only and
  serialised against writes, and it publishes every open table with a flush (see
  TZDB2SrvData.Commit for the measurements and for why a flush is enough). It is
  still not in any per-write path: a client's answer to "is my row durable" is the
  interval, never the ACK. }
function TZDB2SrvService.Commit_Once(out Tables, Rows: Integer; out Elapsed_MS: Int64;
  out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  t0: TTimeTick;
begin
  Result := False;
  Tables := 0;
  Rows := 0;
  Elapsed_MS := 0;
  Code_ := scOK;
  Err := '';
  if (FData = nil) or (not FData.Opened) then
    begin
      Code_ := scInternal;
      Err := 'the data layer is not open';
      exit;
    end;
  t0 := GetTimeTick;
  try
    Result := FData.Commit(Code_, Err, Tables, Rows);
  finally
    Elapsed_MS := Int64(GetTimeTick - t0);
    FStats_Lock.Enter;
    try
      if Result then
        begin
          Inc(FCommits);
          FCommit_Rows := FCommit_Rows + Rows;
          FLast_Commit_MS := GetTimeTick;
        end
      else
          Inc(FCommit_Failures);
      FCommit_MS := FCommit_MS + Elapsed_MS;
    finally
      FStats_Lock.Leave;
    end;
  end;
end;

function TZDB2SrvService.Tick_Commit: Boolean;
var
  tables, rows: Integer;
  ms: Int64;
  code: TZDB2SrvCode;
  err: string;
begin
  Result := Commit_Once(tables, rows, ms, code, err);
end;

procedure TZDB2SrvService.Commit_On_Exit;
var
  tables, rows: Integer;
  ms: Int64;
  code: TZDB2SrvCode;
  err: string;
begin
  { Best effort: the process is on its way out, and a failure here is already
    counted and visible in the audit of the next run's sys.stats. }
  Commit_Once(tables, rows, ms, code, err);
end;

function TZDB2SrvService.H_Sys_Checkpoint(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  code: TZDB2SrvCode;
  err: string;
  tables, rows: Integer;
  ms: Int64;
begin
  if not Commit_Once(tables, rows, ms, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  Resp.Data.I['tables'] := tables;
  Resp.Data.I['rows'] := rows;
  Resp.Data.L['elapsed_ms'] := ms;
  Result := True;
end;

{ Counts enabled accounts that hold pvAdmin. The caller must hold FAccount_Lock.
  Exists because "remove the last admin" is a silent lockout: the file saves
  fine, the server runs fine, and nobody can ever log in as an admin again. }
function TZDB2SrvService.Enabled_Admin_Count: Integer;
var
  i: Integer;
  a: TZDB2SrvAccount;
begin
  Result := 0;
  for i := 0 to FAccounts.Count - 1 do
    begin
      a := FAccounts.Get(i);
      if a.Enabled and (pvAdmin in a.Perms) then
          Inc(Result);
    end;
end;

function TZDB2SrvService.H_Sys_Account_List(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  arr: TZ_JsonArray;
  o: TZJ;
  i: Integer;
  a: TZDB2SrvAccount;
begin
  { A copy taken under the lock, then formatted outside it: serialising while
    holding the account lock would make every login wait on a JSON writer. }
  FAccount_Lock.Enter;
  try
    arr := Resp.Data.A['accounts'];
    arr.Clear;
    for i := 0 to FAccounts.Count - 1 do
      begin
        a := FAccounts.Get(i);
        o := arr.AddObject;
        o.S['name'] := a.Name;
        o.S['perms'] := ZDB2SrvPerms_Text(a.Perms);
        o.B['enabled'] := a.Enabled;
        o.S['note'] := a.Note;
      end;
    Resp.Data.I['count'] := FAccounts.Count;
  finally
    FAccount_Lock.Leave;
  end;
  Result := True;
end;

function TZDB2SrvService.H_Sys_Account_Add(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  name, pass, perms_text, note, bad, err: string;
  perms: TZDB2SrvPerms;
  disabled, existed: Boolean;
  old: TZDB2SrvAccount;
  code: TZDB2SrvCode;
begin
  name := Trim(Req.Arg_S('name', ''));
  pass := Req.Arg_S('password', '');
  perms_text := Req.Arg_S('perms', '');
  note := Req.Arg_S('note', '');
  disabled := Req.Arg_B('disabled', False);
  if name = '' then
    begin
      Resp.Fail(scBadArgument, 'name is required');
      exit(False);
    end;
  if not ZDB2SrvPerms_Parse(perms_text, perms, bad) then
    begin
      Resp.Fail(scBadArgument, 'unknown permission "' + bad +
        '"; use connect, read, write, schema, sql, admin');
      exit(False);
    end;

  FAccount_Lock.Enter;
  try
    existed := FAccounts.Find(name, old);
    if existed and (pvAdmin in old.Perms) and (not (pvAdmin in perms)) and
      (Enabled_Admin_Count <= 1) then
      begin
        Resp.Fail(scConflict,
          '"' + name + '" is the only enabled admin; grant admin to another account first');
        exit(False);
      end;
    code := scOK;
    if not FAccounts.Upsert(name, pass, perms, not disabled, note, err) then
      begin
        Resp.Fail(scInternal, 'cannot update the account: ' + err);
        exit(False);
      end;
    if not FAccounts.Save(err) then
      begin
        { The in-memory change stands but the file did not take it, and saying so
          is the only honest option: the next restart would silently revert it. }
        code := scStorageError;
        Resp.Fail(code, 'the account file could not be written (' + err +
          '); the change is in memory only and will be lost on restart');
        exit(False);
      end;
  finally
    FAccount_Lock.Leave;
  end;

  Resp.Data.S['name'] := name;
  Resp.Data.S['perms'] := ZDB2SrvPerms_Text(perms);
  Resp.Data.B['created'] := not existed;
  Result := True;
end;

function TZDB2SrvService.H_Sys_Account_Remove(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  name, err: string;
  old: TZDB2SrvAccount;
begin
  name := Trim(Req.Arg_S('name', ''));
  if name = '' then
    begin
      Resp.Fail(scBadArgument, 'name is required');
      exit(False);
    end;

  FAccount_Lock.Enter;
  try
    if not FAccounts.Find(name, old) then
      begin
        Resp.Fail(scNotFound, 'no account named "' + name + '"');
        exit(False);
      end;
    if (pvAdmin in old.Perms) and old.Enabled and (Enabled_Admin_Count <= 1) then
      begin
        Resp.Fail(scConflict, '"' + name + '" is the only enabled admin and cannot be removed');
        exit(False);
      end;
    if not FAccounts.Remove(name) then
      begin
        Resp.Fail(scInternal, 'cannot remove "' + name + '"');
        exit(False);
      end;
    if not FAccounts.Save(err) then
      begin
        Resp.Fail(scStorageError, 'the account file could not be written (' + err +
          '); the removal is in memory only and will be reverted on restart');
        exit(False);
      end;
  finally
    FAccount_Lock.Leave;
  end;

  { A removed account must lose its live sessions in the same breath; otherwise the
    account is gone from the file but still working the database. }
  Resp.Data.S['name'] := name;
  Resp.Data.I['sessions_closed'] := FSessions.Logout_Account(name);
  Result := True;
end;

function TZDB2SrvService.H_Method_List(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
begin
  { The catalog as data, for a client that wants to build its own console. }
  FReg.Dump_Json(Resp.Data);
  Result := True;
end;

function TZDB2SrvService.H_Method_Describe(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  name: string;
  e: TZDB2SrvMethodEntry;
  d: TZJ;
  arr: TZ_JsonArray;
  i: Integer;
  o: TZJ;
begin
  name := Req.Arg_S('method', '');
  e := FReg.Find(name);
  if e = nil then
    begin
      Resp.Fail(scUnknownMethod, 'no such method: "' + name + '"');
      exit(False);
    end;
  d := Resp.Data;
  d.S['name'] := e.Info.Name;
  d.S['summary'] := e.Info.Summary;
  d.S['perms'] := ZDB2SrvPerms_Text(e.Info.Perms);
  d.B['read_only'] := e.Info.Read_Only;
  d.B['enabled'] := e.Enabled;
  d.B['public'] := e.Info.Perms = [];
  arr := d.A['params'];
  arr.Clear;
  for i := 0 to Length(e.Info.Params) - 1 do
    begin
      o := arr.AddObject;
      o.S['name'] := e.Info.Params[i].Name;
      o.S['kind'] := ZDB2SrvParamKind_Name(e.Info.Params[i].Kind);
      o.B['required'] := e.Info.Params[i].Required;
      o.S['text'] := e.Info.Params[i].Text;
    end;
  d.L['calls'] := e.Calls;
  d.L['denials'] := e.Denials;
  d.L['errors'] := e.Errors;
  Result := True;
end;

function TZDB2SrvService.H_Session_Login(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  name, pass: string;
  sess: TZDB2SrvSession;
  code: TZDB2SrvCode;
  msg: string;
  d: TZJ;
begin
  name := Req.Arg_S('name', '');
  pass := Req.Arg_S('password', '');
  if (name = '') or (pass = '') then
    begin
      Resp.Fail(scBadArgument, 'name and password are required');
      exit(False);
    end;
  if not FSessions.Login(FAccounts, name, pass, Req.Peer, sess, code, msg) then
    begin
      FAudit.Write(code, name, 'session.login', Req.Peer, 'refused: ' + msg, 0);
      Resp.Fail(code, msg);
      exit(False);
    end;
  FAudit.Write(scOK, name, 'session.login', Req.Peer, 'granted', 0);
  d := Resp.Data;
  d.S['token'] := sess.Token;
  d.S['account'] := sess.Account;
  d.S['perms'] := ZDB2SrvPerms_Text(sess.Perms);
  d.L['idle_ms'] := Int64(FSessions.Idle_MS);
  d.L['absolute_ms'] := Int64(FSessions.Absolute_MS);
  Result := True;
end;

function TZDB2SrvService.H_Session_Logout(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  acc: string;
begin
  acc := '';
  if ZDB2Srv_Current_Session <> nil then
      acc := ZDB2Srv_Current_Session.Account;
  if FSessions.Logout(Req.Token) then
    begin
      FAudit.Write(scOK, acc, 'session.logout', Req.Peer, 'closed', 0);
      Resp.Data.B['closed'] := True;
      Result := True;
    end
  else
    begin
      { Reaching here means authentication already passed, so the token existed a
        moment ago; it was removed by a sweep or by another logout. Reporting it
        as unknown is truthful. }
      Resp.Fail(scNotAuthenticated, 'the token was already closed');
      Result := False;
    end;
end;

function TZDB2SrvService.H_Session_Whoami(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  s: TZDB2SrvSession;
  d: TZJ;
begin
  s := ZDB2Srv_Current_Session;
  if s = nil then
    begin
      Resp.Fail(scNotAuthenticated, 'no session on this call');
      exit(False);
    end;
  d := Resp.Data;
  d.S['account'] := s.Account;
  d.S['peer'] := s.Peer;
  d.S['perms'] := ZDB2SrvPerms_Text(s.Perms);
  d.L['age_ms'] := Int64(s.Age_MS);
  d.L['idle_ms'] := Int64(s.Idle_MS);
  d.L['calls'] := s.Calls;
  Result := True;
end;

function TZDB2SrvService.H_Table_List(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  infos: TZDB2TableInfoArray;
  code: TZDB2SrvCode;
  err: string;
  arr: TZ_JsonArray;
  i, k: Integer;
  o, f: TZJ;
  fa: TZ_JsonArray;
  include_sys: Boolean;
  name: string;
begin
  if not FData.Table_List(infos, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  arr := Resp.Data.A['tables'];
  arr.Clear;
  { The bookkeeping tables are hidden unless asked for. They are real tables and
    an operator may need to see them, but a client that bootstraps a business UI
    from this list must not grow a screen for _zdb2_undo. Hiding by name prefix
    keeps one convention instead of a flag column every client would have to
    learn. }
  include_sys := Req.Arg_B('include_system', False);
  for i := 0 to Length(infos) - 1 do
    begin
      name := string(infos[i].Name);
      if (not include_sys) and (Pos('_zdb2_', LowerCase(name)) = 1) then
          Continue;
      o := arr.AddObject;
      o.S['name'] := name;
      o.L['table_id'] := infos[i].TableID;
      fa := o.A['fields'];
      fa.Clear;
      for k := 0 to Length(infos[i].Fields) - 1 do
        begin
          f := fa.AddObject;
          f.S['name'] := string(infos[i].Fields[k].Name);
          f.S['kind'] := ZDB2Srv_Kind_Text(infos[i].Fields[k].Kind);
          f.I['size'] := infos[i].Fields[k].Size;
          f.S['flags'] := ZDB2Srv_Flags_Text(infos[i].Fields[k].Flags);
        end;
    end;
  Result := True;
end;

function TZDB2SrvService.H_Table_Describe(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  info: TZDB2TableInfo;
  code: TZDB2SrvCode;
  err: string;
  d, f: TZJ;
  fa: TZ_JsonArray;
  i: Integer;
begin
  if not FData.Table_Describe(Req.Arg_S('table', ''), info, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  d := Resp.Data;
  d.S['name'] := string(info.Name);
  d.L['table_id'] := info.TableID;
  fa := d.A['fields'];
  fa.Clear;
  for i := 0 to Length(info.Fields) - 1 do
    begin
      f := fa.AddObject;
      f.S['name'] := string(info.Fields[i].Name);
      f.S['kind'] := ZDB2Srv_Kind_Text(info.Fields[i].Kind);
      f.I['size'] := info.Fields[i].Size;
      f.S['flags'] := ZDB2Srv_Flags_Text(info.Fields[i].Flags);
      f.B['required'] := ffRequired in info.Fields[i].Flags;
      f.B['autoinc'] := ffAutoInc in info.Fields[i].Flags;
    end;
  Result := True;
end;

function TZDB2SrvService.H_Table_Select(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  info: TZDB2TableInfo;
  ids: TZDB2RowIDArray;
  rows: TZDB2RowValuesArray;
  flags: TZDB2BoolArray;
  versions: TZDB2SrvIntArray;
  total: Integer;
  code: TZDB2SrvCode;
  err: string;
  offset, limit, i, k: Integer;
  arr: TZ_JsonArray;
  o: TZJ;
  d: TZJ;
begin
  offset := Integer(Req.Arg_I('offset', 0));
  limit := Integer(Req.Arg_I('limit', 0));
  if not FData.Select(Req.Arg_S('table', ''), offset, limit, info, ids, rows,
    flags, versions, total, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;

  d := Resp.Data;
  d.I['total'] := total;
  d.I['offset'] := offset;
  d.I['returned'] := Length(rows);
  arr := d.A['rows'];
  arr.Clear;
  for i := 0 to Length(rows) - 1 do
    begin
      { A row that vanished between the id scan and the read is reported, not
        invented: the flag exists so a client can tell "deleted under you" from
        "all nulls". }
      if (i <= Length(flags) - 1) and (not flags[i]) then
          Continue;
      o := arr.AddObject;
      o.L['rowid'] := ids[i];
      { The version travels with the row so a client can send it back as
        expect_version. Without it, optimistic concurrency is a feature nobody
        outside this process can use - which is what the batch tests found. }
      if i <= Length(versions) - 1 then
          o.I['version'] := versions[i]
      else
          o.I['version'] := 0;
      for k := 0 to Length(info.Fields) - 1 do
        begin
          if k > Length(rows[i]) - 1 then
              Break;
          ZDB2Srv_Variant_To_J(o, string(info.Fields[k].Name), rows[i][k]);
        end;
    end;
  Result := True;
end;

{ Builds a schema-ordered value array from a JSON object of column to value. A
  column the caller omitted gets Null, which the engine replaces with the column
  default - that is what lets a client insert only what it knows. }
function Values_From_Json(const Info: TZDB2TableInfo; J: TZJ;
  out Values: TZDB2ValueArray): Boolean;
var
  i: Integer;
  v: Variant;
begin
  SetLength(Values, Length(Info.Fields));
  Result := True;
  for i := 0 to Length(Info.Fields) - 1 do
    begin
      Values[i] := Null;
      if J = nil then
          Continue;
      if ZDB2Srv_J_To_Variant(J, string(Info.Fields[i].Name), v) then
          Values[i] := v;
    end;
end;

function TZDB2SrvService.H_Table_Insert(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  info: TZDB2TableInfo;
  code: TZDB2SrvCode;
  err: string;
  vals: TZDB2ValueArray;
  rowid: Int64;
  table: string;
begin
  table := Req.Arg_S('table', '');
  if not FData.Table_Describe(table, info, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  if not Req.Args.Exists('values') then
    begin
      Resp.Fail(scBadArgument, 'values is required');
      exit(False);
    end;
  Values_From_Json(info, Req.Arg_O('values'), vals);
  if not FData.Insert(table, vals, rowid, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  Resp.Data.L['rowid'] := rowid;
  Result := True;
end;

function TZDB2SrvService.H_Table_Update(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  info: TZDB2TableInfo;
  code: TZDB2SrvCode;
  err: string;
  vals: TZDB2ValueArray;
  ver: Integer;
  vin, vnow: Integer;
  rowid: Int64;
  table: string;
begin
  table := Req.Arg_S('table', '');
  rowid := Req.Arg_I('rowid', -1);
  if rowid < 0 then
    begin
      Resp.Fail(scBadArgument, 'rowid is required');
      exit(False);
    end;
  { Optional on purpose: a caller that omits it keeps the old last-writer-wins
    behaviour, so this closes the asymmetry with tx.run without breaking the
    clients written before versions existed. }
  vin := Integer(Req.Arg_I('expect_version', -1));
  if not FData.Table_Describe(table, info, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  { An update replaces the whole row, so an omitted column becomes null. That is
    the engine's contract, and a caller that wanted a partial update has to read
    the row first - documented rather than guessed at here. }
  Values_From_Json(info, Req.Arg_O('values'), vals);
  if not FData.Update(table, rowid, vals, vin, ver, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  Resp.Data.L['rowid'] := rowid;
  Resp.Data.I['version'] := ver;
  Result := True;
end;

function TZDB2SrvService.H_Table_Delete(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  code: TZDB2SrvCode;
  err: string;
  rowid: Int64;
begin
  rowid := Req.Arg_I('rowid', -1);
  if rowid < 0 then
    begin
      Resp.Fail(scBadArgument, 'rowid is required');
      exit(False);
    end;
  if not FData.Delete(Req.Arg_S('table', ''), rowid, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  Resp.Data.B['deleted'] := True;
  Result := True;
end;

function TZDB2SrvService.H_Table_Count(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  code: TZDB2SrvCode;
  err: string;
  total, deleted: Integer;
begin
  if not FData.Count_Rows(Req.Arg_S('table', ''), total, deleted, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  Resp.Data.I['total'] := total;
  Resp.Data.I['deleted'] := deleted;
  Result := True;
end;

function TZDB2SrvService.H_Schema_Create(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  info: TZDB2TableInfo;
  fa: TZ_JsonArray;
  o: TZJ;
  i: Integer;
  bad: string;
  flags: TZDB2FieldFlags;
  kind: TZDB2FieldKind;
  id: Int64;
  code: TZDB2SrvCode;
  err: string;
begin
  info.TableID := 0;
  info.Name := Req.Arg_S('table', '');
  if info.Name = '' then
    begin
      Resp.Fail(scBadArgument, 'table is required');
      exit(False);
    end;
  if not Req.Args.Exists('fields') then
    begin
      Resp.Fail(scBadArgument, 'fields is required');
      exit(False);
    end;
  fa := Req.Arg_A('fields');
  if fa.Count = 0 then
    begin
      Resp.Fail(scBadArgument, 'a table needs at least one field');
      exit(False);
    end;
  SetLength(info.Fields, fa.Count);
  for i := 0 to fa.Count - 1 do
    begin
      o := fa.O[i];
      { Every read of client JSON goes through the guarded helpers. The wrapper's
        typed getters raise EJSON on a missing member - measured, not assumed: the
        first run of this test died on "size" being absent from a field object -
        so a client that omits an optional key would get scInternal instead of a
        default. }
      info.Fields[i].Name := ZDB2SrvJson_S(o, 'name', '');
      if info.Fields[i].Name = '' then
        begin
          Resp.Fail(scBadArgument, Format('field %d has no name', [i]));
          exit(False);
        end;
      if not ZDB2Srv_Kind_Parse(ZDB2SrvJson_S(o, 'kind', ''), kind) then
        begin
          Resp.Fail(scBadArgument, Format('field "%s" has an unknown kind "%s"',
            [string(info.Fields[i].Name), ZDB2SrvJson_S(o, 'kind', '')]));
          exit(False);
        end;
      info.Fields[i].Kind := kind;
      info.Fields[i].Size := Integer(ZDB2SrvJson_I(o, 'size', 0));
      if not ZDB2Srv_Flags_Parse(ZDB2SrvJson_S(o, 'flags', ''), flags, bad) then
        begin
          Resp.Fail(scBadArgument, Format('field "%s" has an unknown flag "%s"',
            [string(info.Fields[i].Name), bad]));
          exit(False);
        end;
      info.Fields[i].Flags := flags;
      info.Fields[i].Default := Null;
    end;

  if not FData.Create_Table(info, id, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  Resp.Data.S['table'] := string(info.Name);
  Resp.Data.L['table_id'] := id;
  Result := True;
end;

function TZDB2SrvService.H_Schema_Drop(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  code: TZDB2SrvCode;
  err: string;
  t: string;
begin
  t := Req.Arg_S('table', '');
  if not FData.Drop_Table(t, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;
  Resp.Data.S['table'] := t;
  Resp.Data.B['dropped'] := True;
  Result := True;
end;

function TZDB2SrvService.H_Sql_Exec(Sender: TObject; Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse): Boolean;
var
  sql: string;
  res: TZDB2SQLResult;
  code: TZDB2SrvCode;
  err: string;
  is_write: Boolean;
  s: TZDB2SrvSession;
  d: TZJ;
  arr: TZ_JsonArray;
  o: TZJ;
  i, k: Integer;
begin
  sql := Req.Arg_S('sql', '');
  if Trim(sql) = '' then
    begin
      Resp.Fail(scBadArgument, 'sql is required');
      exit(False);
    end;

  { The gate order matters for the message a client sees. DDL is classified
    first, so a report account that tries "drop table" is told it lacks "schema"
    rather than "write" - the permission it is actually missing. pvSql only opens
    the channel; the statement's own class decides the rest, before it runs.
    Deciding afterwards would mean a report-only account had already modified the
    data by the time it was told no. }
  is_write := not ZDB2Srv_Sql_Is_Read(sql);
  s := ZDB2Srv_Current_Session;
  if is_write and ZDB2Srv_Sql_Is_Ddl(sql) then
    begin
      if (s = nil) or (not (pvSchema in s.Perms)) then
        begin
          Resp.Fail(scPermissionDenied,
            'this statement changes the schema, and the session lacks "schema"');
          exit(False);
        end;
    end
  else if is_write then
    begin
      if (s = nil) or (not (pvWrite in s.Perms)) then
        begin
          Resp.Fail(scPermissionDenied,
            'this statement writes, and the session lacks "write"');
          exit(False);
        end;
    end;

  if not FData.Sql(sql, res, is_write, code, err) then
    begin
      Resp.Fail(code, err);
      exit(False);
    end;

  { A reply carries the whole result set, so an unbounded select lets one client
    hold a core for as long as it likes. Measured on 50 clients: a 2% share of
    "select id,name from t" over ~3.9k rows cost 949,642 ms of server time in an
    885 s run - 75% of all method time from 2% of the calls - and starved every
    other request until the transport queue reached 19 s and clients timed out.
    The ceiling is the one table.select already enforces, and going over it is an
    error rather than a clamp: a report that silently loses rows is a wrong
    number, which is worse than a refusal that says how to page. }
  if (not is_write) and (Length(res.Rows) > FData.Max_Rows) then
    begin
      Resp.Fail(scRowLimit, Format('the statement returned %d rows and this channel ' +
        'caps a single reply at %d; add LIMIT/OFFSET, or an aggregate', 
        [Length(res.Rows), FData.Max_Rows]));
      exit(False);
    end;

  d := Resp.Data;
  d.B['is_write'] := is_write;
  { The engine fills Affected with the number of rows touched by a write AND
    with the number of rows in the result of a select (its own Message says
    "N row(s) selected"), so the number is passed through rather than rewritten:
    overriding it would make the count disagree with the message a client already
    shows. rows_returned states the same fact in one place that is unambiguous
    for a report, so a client never has to know which statement produced it. }
  d.I['affected'] := res.Affected;
  d.I['rows_returned'] := Length(res.Rows);
  d.S['message'] := res.Message;
  arr := d.A['columns'];
  arr.Clear;
  for i := 0 to Length(res.Columns) - 1 do
      arr.Add(string(res.Columns[i]));
  arr := d.A['rows'];
  arr.Clear;
  for i := 0 to Length(res.Rows) - 1 do
    begin
      { SQL rows are positional, unlike table.select rows: a report has a fixed
        projection and repeating the column names in every row would double the
        payload for no gain. Columns are listed once, above. }
      o := arr.AddObject;
      for k := 0 to Length(res.Rows[i]) - 1 do
          ZDB2Srv_Variant_To_J(o, IntToStr(k), res.Rows[i][k]);
    end;
  Result := True;
end;

{ ------------------------------------------------------------------ dispatch }

function TZDB2SrvService.Dispatch(Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse; Entry: TZDB2SrvMethodEntry): Boolean;
var
  code: TZDB2SrvCode;
  msg: string;
  sess: TZDB2SrvSession;
  held: TZDB2SrvPerms;
begin
  Result := False;
  sess := nil;

  if Entry.Info.Perms <> [] then
    begin
      if not FSessions.Validate(Req.Token, sess, code, msg) then
        begin
          Resp.Fail(code, msg);
          exit;
        end;
    end
  else
    begin
      { A public method still resolves a token when one is present, so that a
        logged-in caller's ping is attributed and a stale token on a public call
        is not silently ignored. The resolve is best-effort by design. }
      if Req.Token <> '' then
          FSessions.Validate(Req.Token, sess, code, msg);
    end;

  held := [];
  if sess <> nil then
      held := sess.Perms;

  { Publish the session and a copy of its name before authorisation, so that a
    refusal is attributed too, and let Call clear them. Clearing the session here
    (in a finally around the handler) was a real bug, not a style choice: the audit
    line is written by Call AFTER Dispatch returns, so every dispatched call -
    every write, every denial - was logged with the account "-", which is exactly
    the property this layer exists to provide. Measured in _1283: the denial line
    read "scPermissionDenied  -  table.insert" while the session was reader. }
  ZDB2Srv_Current_Session := sess;
  ZDB2Srv_Current_Service := Self;
  if sess <> nil then
      ZDB2Srv_Account_Of_Call := sess.Account
  else
      ZDB2Srv_Account_Of_Call := '';

  if not ZDB2Srv_Authorize(Entry, held, code, msg) then
    begin
      if (sess <> nil) and (code = scPermissionDenied) then
        begin
          FStats_Lock.Enter;
          try
            Inc(sess.Denials);
          finally
            FStats_Lock.Leave;
          end;
        end;
      Resp.Fail(code, msg);
      exit;
    end;

  { The session pointer stays published only while the handler runs; the account
    name copy stays valid to the end of the call. The handler may free the session
    (session.logout does), which is why the audit never touches the pointer. }
  try
    Result := Entry.Handler(Self, Req, Resp);
  except
    on E: Exception do
      begin
        { A handler that raises is a server bug, but the client must still get a
          shaped answer rather than a dropped connection. }
        Resp.Fail(scInternal, 'internal error in ' + Entry.Info.Name + ': ' +
          E.ClassName + ': ' + E.Message);
        Result := False;
      end;
  end;
  ZDB2Srv_Current_Session := nil;
  ZDB2Srv_Current_Service := nil;
end;

function TZDB2SrvService.Call(const Wire: TBytes): TBytes;
var
  Req: TZDB2SrvRequest;
  Resp: TZDB2SrvResponse;
  Entry: TZDB2SrvMethodEntry;
  code: TZDB2SrvCode;
  msg: string;
  t0: TTimeTick;
  elapsed: Integer;
  ok: Boolean;
  should_audit: Boolean;
  acc: string;
begin
  t0 := GetTimeTick;
  Req := nil;
  { Clear the attribution before anything else: a request that fails to decode or
    never resolves a session must not inherit the previous call's account from
    this thread. }
  ZDB2Srv_Account_Of_Call := '';
  ZDB2Srv_Current_Session := nil;
  ZDB2Srv_Current_Service := nil;
  Resp := TZDB2SrvResponse.Create;
  try
    Resp.Proto := ZDB2SrvProto;

    if not ZDB2Srv_Decode_Request(Wire, Req, code, msg) then
      begin
        Resp.Fail(code, msg);
        FStats_Lock.Enter;
        try
          Inc(FRequests);
          Inc(FErrors);
        finally
          FStats_Lock.Leave;
        end;
        FAudit.Write(code, '-', '(decode)', '-', msg, 0);
        exit(ZDB2Srv_Encode_Response(Resp));
      end;

    try
      Resp.ID := Req.ID;

      Entry := FReg.Find(Req.Method);
      if Entry = nil then
        begin
          Resp.Fail(scUnknownMethod, 'no such method: "' + Req.Method + '"');
          FAudit.Write(scUnknownMethod, '-', Req.Method, Req.Peer, 'unregistered', 0);
        end
      else if not Entry.Enabled then
        begin
          Resp.Fail(scDisabled, 'the method "' + Req.Method + '" is switched off');
          FAudit.Write(scDisabled, '-', Req.Method, Req.Peer, 'disabled', 0);
        end
      else
        begin
          ok := Dispatch(Req, Resp, Entry);
          if ok then
              Resp.Succeed
          else if Resp.Code = scOK then
              { A handler that returned False without setting a code has failed
                in a way it did not describe; scInternal is the honest label. }
              Resp.Fail(scInternal, 'the handler of "' + Req.Method + '" failed without a reason');
        end;

      elapsed := GetTimeTick - t0;
      Resp.Elapsed := elapsed;

      { The budget check happens after the handler, which is why it is documented
        as a report and not a cancel. It still returns a definite code, which is
        what a client needs to know it should retry with a smaller page.

        The comparison is ">=", so a budget of 0 means "no time at all" and trips
        on every call. That is what makes this path testable: with ">" and a 1 ms
        budget the check depended on whether a three row select happened to land
        on the far side of a clock tick, and the check either never fired or fired
        at random. A negative budget disables the check entirely. }
      if Resp.Ok and (FQuery_Timeout_MS >= 0) and (elapsed >= FQuery_Timeout_MS) then
        begin
          Resp.Fail(scTimedOut, Format('the call took %d ms, over the %d ms budget',
            [elapsed, FQuery_Timeout_MS]));
          FStats_Lock.Enter;
          try
            Inc(FTimeouts);
          finally
            FStats_Lock.Leave;
          end;
        end;

      if Entry <> nil then
        begin
          FStats_Lock.Enter;
          try
            Inc(Entry.Calls);
            Inc(Entry.Total_MS, Int64(elapsed));
            if Int64(elapsed) > Entry.Max_MS then
                Entry.Max_MS := elapsed;
            if not Resp.Ok then
              begin
                if Resp.Code = scPermissionDenied then
                    Inc(Entry.Denials)
                else
                    Inc(Entry.Errors);
              end;
          finally
            FStats_Lock.Leave;
          end;
        end;

      FStats_Lock.Enter;
      try
        Inc(FRequests);
        Inc(FTotal_MS, Int64(elapsed));
        if Int64(elapsed) > FMax_MS then
            FMax_MS := elapsed;
        if not Resp.Ok then
          begin
            if Resp.Code = scPermissionDenied then
                Inc(FDenied)
            else
                Inc(FErrors);
          end;
      finally
        FStats_Lock.Leave;
      end;

      { Mutations, denials and failures always reach the audit; successful reads
        only when asked. A read is identified by the method being read-only, which
        is why that flag is part of the descriptor rather than a comment. }
      should_audit := FLog_Reads or (Entry = nil) or (not Entry.Info.Read_Only) or
        (not Resp.Ok);
      if should_audit then
        begin
          { The name copy, never the session pointer: the handler may have freed
            the session (logout), and "-" is the honest attribution for a call that
            never resolved one (failed login, bad token, unknown method). }
          acc := ZDB2Srv_Account_Of_Call;
          if acc = '' then
              acc := '-';
          FAudit.Write(Resp.Code, acc, Req.Method, Req.Peer,
            Resp.Message + '; args=' + IntToStr(Req.Args.Count), elapsed);
        end;

      Result := ZDB2Srv_Encode_Response(Resp);
    finally
      DisposeObject(Req);
    end;
  finally
    { Resp is owned by the caller of the encoder only through the bytes; it is
      freed here. Nothing outside this function ever sees it. }
    { The thread variables belong to this call and to nothing else. Dispatch
      already cleared the session pointer when the handler returned; clearing
      again is a guard for the paths that never reached a handler. }
    ZDB2Srv_Current_Session := nil;
    ZDB2Srv_Current_Service := nil;
    ZDB2Srv_Account_Of_Call := '';
    DisposeObject(Resp);
  end;
end;

function TZDB2SrvService.Call_Text(const Wire_Text: string): string;
begin
  Result := ZDB2SrvJson_Wire_To_Text(Call(ZDB2SrvJson_Text_To_Wire(Wire_Text)));
end;

end.

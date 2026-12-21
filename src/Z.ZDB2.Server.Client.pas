unit Z.ZDB2.Server.Client;
{ A LingoFuse JSON client for the ZDB2 server.

  Why this unit exists
  --------------------
  The protocol is one JSON envelope over one LingoFuse entry point, so every
  client language needs the same four things: build the envelope, send it, read
  one JSON document back, turn that document into rows. The non-Pascal clients
  (PHP, Python, Go, curl) each implement those four steps in ~80 lines; Pascal
  projects should not have to, and the dataset's network mode must not either.

  Deliberate design points
  ------------------------
  * One prepare per process. LingoFuse allows exactly one prepare per process, and
    a forced re-prepare hangs the process (measured - it cost a machine-wide
    outage: a wedged namespace made every later process block inside
    LF_PrepareDone). So the transport is a process-wide object keyed by endpoint,
    reference counted, and it is never shut down before the process exits.
  * Sessions are per client, not per transport. Two datasets in one process can
    log in as two accounts on the same connection and keep separate tokens.
  * Failures carry the server's code. "Refused" and "transport broke" must stay
    distinguishable at the call site, so every method returns False with
    Last_Code set: a protocol code from the server, or one of the two synthetic
    codes below for faults that never produced an envelope.
  * Rows are typed by the schema, not by guesswork. The server writes numbers for
    numeric columns, strings for text and dates, booleans for flags; reading a
    member with the wrong getter raises inside Z.Core's JSON layer, so the client
    reads each member according to the column kind the catalogue reported. }

{$IFDEF FPC}
{$mode delphi}{$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, Variants, SyncObjs,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.Json,
  lingofuse_import,
  Z.ZDB2.Server.Types, Z.ZDB2.DataSet.Types;

const
  { Published app and API names. They are part of the contract - every client
    hard-codes them, so they are constants here too rather than parameters. }
  ZDB2Cli_App = 'zdb2';
  ZDB2Cli_Api = 'call';

  { Synthetic codes for faults that never reached the server. They are negative
    so they can never collide with the protocol's 0..17 range. }
  ZDB2Cli_No_Transport = -1;
  ZDB2Cli_No_Reply = -2;
  ZDB2Cli_Bad_Reply = -3;
  { The transport prepared but the server app was not visible. Kept apart from
    No_Transport because the operator's next step differs: this one means a wrong
    endpoint or a stopped server, the other means a wedged local namespace. }
  ZDB2Cli_Unreachable = -4;

type
  { The row shape lives in the dataset types unit so a local-only program can name
    it without this unit. These two aliases keep the client's own spelling. }
  TZDB2CliRow = TZDB2RemoteRow;
  TZDB2CliRowArray = TZDB2RemoteRowArray;

  { One prepared endpoint for the whole process. Obtain it with Acquire, hand it
    back with Release; the underlying LingoFuse app lives until the process ends. }
  TZDB2CliTransport = class(TCore_Object_Intermediate)
  private
    FEndpoint: string;
    FApp: TAppHnd___;
    FTimeout: Integer;
    FUsers: Integer;
    FLock: TCriticalSection;
    FPrepared: Integer;
    FConnect_Err: string;
    { One of the synthetic codes, decided by Do_Connect, so a caller can tell "the transport never came up" from "the server is not there". }
    FConnect_Code: Integer;
    FConnected: Boolean;
    FSent: Int64;
    FReceived: Int64;
    { Kept so shutdown can wait for the parked prepare before the library is torn
      down. Measured: letting the DLL unload while a thread still sits inside
      LF_PrepareDone raises an access violation during process exit. }
    FPrep: TThread;
    function Do_Connect(out Err: string): Boolean;
  public
    constructor Create(const Endpoint_: string; Timeout_MS: Integer);
    destructor Destroy; override;
    { Sends one already-encoded envelope and returns the reply bytes. }
    function Send(const Wire: TBytes; out Reply: TBytes; out Err: string): Boolean;
    { Process-exit teardown, in the order the LingoFuse examples use: shut the
      library down so a parked PrepareDone returns, release the app, then wait for
      the prepare thread. Safe to call twice. }
    procedure Shutdown;
    property Endpoint: string read FEndpoint;
    property Connected: Boolean read FConnected;
    { Why Do_Connect failed: ZDB2Cli_No_Transport or ZDB2Cli_Unreachable. }
    property Connect_Code: Integer read FConnect_Code;
    property Timeout_MS: Integer read FTimeout;
    property Bytes_Sent: Int64 read FSent;
    property Bytes_Received: Int64 read FReceived;
  end;

  { A logged-in (or anonymous) view of one endpoint. Cheap to create: the heavy
    part is the transport, which is shared. }
  TZDB2SrvClient = class(TCore_Object_Intermediate)
  private
    FTransport: TZDB2CliTransport;
    FToken: string;
    FAccount: string;
    FLast_Code: Integer;
    FLast_Message: string;
    FID_Seq: Int64;
    function Send_Envelope(const Method, Args_Json: string;
      out Reply_Text, Err: string): Boolean;
    { One call that returns the parsed reply document. The caller owns nothing:
      the document is freed here. }
    function Call(const Method, Args_Json: string; out Doc: TZJ;
      out Err: string): Boolean;
    function Schema_Of(const Table: string; out Info: TZDB2TableInfo;
      out Err: string): Boolean;
  public
    constructor Create(const Endpoint_: string; Timeout_MS: Integer = 15000);
    destructor Destroy; override;

    { Prepares the transport and waits until the server app is visible. Idempotent
      for the same endpoint in one process. }
    function Connect(out Err: string): Boolean;

    function Login(const Name, Password: string; out Err: string): Boolean;
    function Logout(out Err: string): Boolean;

    { Raw text call, for methods this unit does not wrap yet. }
    function Call_Text(const Method, Args_Json: string; out Reply_Json, Err: string): Boolean;

    { Sends an envelope the caller already built. Exists for two callers: the CLI,
      which accepts a complete request file, and any future diagnostic tool that
      must reproduce a byte-exact request body. }
    function Send_Raw(const Wire: TBytes; out Reply_Text, Err: string): Boolean;

    { Catalogue: which tables and columns exist, so a UI can generate itself. }
    function Table_List(out Tables_Json, Err: string): Boolean;

    { Rows are read in pages. Total is the row count before paging. }
    function Table_Select(const Table: string; Offset, Limit: Integer;
      out Rows: TZDB2CliRowArray; out Total: Integer; out Err: string): Boolean;
    function Table_Count(const Table: string; out Total, Deleted: Integer;
      out Err: string): Boolean;

    { Writes. Values are positional and follow the schema order; passing nil means
      "let the column default decide". Expect_Version -1 keeps last-writer-wins. }
    function Table_Insert(const Table: string; const Values: TZDB2ValueArray;
      out RowID: Int64; out Err: string): Boolean;
    function Table_Update(const Table: string; RowID: Int64;
      const Values: TZDB2ValueArray; Expect_Version: Integer;
      out New_Version: Integer; out Err: string): Boolean;
    function Table_Delete(const Table: string; RowID: Int64; out Err: string): Boolean;

    property Token: string read FToken write FToken;
    property Account: string read FAccount;
    { Protocol code of the last failure, or one of the negative client codes. }
    property Last_Code: Integer read FLast_Code;
    property Last_Message: string read FLast_Message;
    property Transport: TZDB2CliTransport read FTransport;
  end;

  { The binding between a dataset and this transport. It exists so the dataset
    unit can stay free of a DLL dependency: the dataset asks the abstract provider
    declared in Z.ZDB2.DataSet.Types, and only a program that links this unit gets
    an implementation. }
  TZDB2LfProvider = class(TZDB2RemoteProvider)
  private
    FClient: TZDB2SrvClient;
    FEndpoint: string;
    FUser: string;
  public
    constructor Create;
    destructor Destroy; override;
    function Connect(const Endpoint, User, Password: string; out Err: string): Boolean; override;
    function Schema_Of(const Table: string; out Info: TZDB2TableInfo;
      out Err: string): Boolean; override;
    function Select_Page(const Table: string; Offset, Limit: Integer;
      out Rows: TZDB2RemoteRowArray; out Total: Integer; out Err: string): Boolean; override;
    function Count_Of(const Table: string; out Total: Integer; out Err: string): Boolean; override;
    function Insert_Row(const Table: string; const Values: TZDB2ValueArray;
      out RowID: Int64; out Err: string): Boolean; override;
    function Update_Row(const Table: string; RowID: Int64;
      const Values: TZDB2ValueArray; Expect_Version: Integer;
      out New_Version: Integer; out Err: string): Boolean; override;
    function Delete_Row(const Table: string; RowID: Int64; out Err: string): Boolean; override;
    function Last_Code: Integer; override;
    property Client: TZDB2SrvClient read FClient;
  end;

function ZDB2Cli_New_Provider: TZDB2RemoteProvider;

{ Reads one JSON member as text without knowing its type; numbers and booleans
  are rendered, absence and type mismatch give Default. }
function ZDB2Cli_Member_Text(J: TZJ; const Name, Default: string): string;
function ZDB2Cli_Member_Int(J: TZJ; const Name: string; Default: Int64): Int64;
function ZDB2Cli_Member_Float(J: TZJ; const Name: string; Default: Double): Double;
function ZDB2Cli_Member_Bool(J: TZJ; const Name: string; Default: Boolean): Boolean;
function ZDB2Cli_Member_Array(J: TZJ; const Name: string): TZ_JsonArray;
function ZDB2Cli_Member_Object(J: TZJ; const Name: string): TZJ;

{ A value to a JSON member, honouring the column kind so a numeric column holds a
  JSON number and a text column holds a string. Null and Unassigned are skipped,
  which the server reads as "use the column default". }
procedure ZDB2Cli_Variant_To_J(J: TZJ; const Name: string;
  const V: Variant; Kind: TZDB2FieldKind);

{ A JSON member to a value, according to the column kind. Absence is Null. }
function ZDB2Cli_J_To_Variant(J: TZJ; const Name: string;
  Kind: TZDB2FieldKind; out V: Variant): Boolean;

{ The schema-ordered JSON object used as the "values" argument of insert and
  update. Exposed because the dataset and any other Pascal caller need the same
  mapping and a second copy would drift. }
function ZDB2Cli_Values_To_J(const Info: TZDB2TableInfo;
  const Values: TZDB2ValueArray): TZJ;

{ Escapes one string for embedding in a JSON document. Kept here because Pascal
  callers build arguments by hand more often than through a tree. }
function ZDB2Cli_J_Esc(const S: string): string;

implementation

{ One atomic swap, spelled per compiler.  FPC reaches InterLockedExchange
  through its Windows unit, Delphi 13 dropped the old spelling and uses
  System.AtomicExchange instead; calling the raw name here broke the Delphi
  build of this unit.  Keeping the wrapper in one place means a future port
  only has to touch this function. }
function Exchange_Int(var V: Integer; const New_: Integer): Integer;
begin
{$IFDEF FPC}
  Result := InterLockedExchange(V, New_);
{$ELSE}
  Result := AtomicExchange(V, New_);
{$ENDIF}
end;

{ ------------------------------------------------------------------ escaping }

function ZDB2Cli_J_Esc(const S: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
    begin
      c := S[i];
      case c of
        '"': Result := Result + '\"';
        '\': Result := Result + '\\';
        #8: Result := Result + '\b';
        #9: Result := Result + '\t';
        #10: Result := Result + '\n';
        #12: Result := Result + '\f';
        #13: Result := Result + '\r';
      else
        if Ord(c) < 32 then
            Result := Result + '\u' + IntToHex(Ord(c), 4)
        else
            Result := Result + c;
      end;
    end;
end;

{ ------------------------------------------------------------- member access }

function ZDB2Cli_Member_Text(J: TZJ; const Name, Default: string): string;
var
  done: Boolean;
begin
  Result := Default;
  done := False;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  { Each getter raises on a type mismatch, so the readers are tried in order and
    the first one that does not raise wins. Empty handlers are on purpose: the
    exception is the answer to "is this member a string", not an error. }
  try
    Result := J.S[Name];
    done := True;
  except
    on E: Exception do
        done := False;
  end;
  if done then
      exit;
  try
    Result := IntToStr(J.L[Name]);
    done := True;
  except
    on E: Exception do
        done := False;
  end;
  if done then
      exit;
  try
    Result := FloatToStr(J.F[Name]);
    done := True;
  except
    on E: Exception do
        done := False;
  end;
  if done then
      exit;
  try
    if J.B[Name] then
        Result := 'true'
    else
        Result := 'false';
  except
    on E: Exception do
        Result := Default;
  end;
end;

function ZDB2Cli_Member_Int(J: TZJ; const Name: string; Default: Int64): Int64;
begin
  Result := Default;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  try
    Result := J.L[Name];
    exit;
  except
  end;
  try
    Result := Trunc(J.F[Name]);
  except
    Result := Default;
  end;
end;

function ZDB2Cli_Member_Float(J: TZJ; const Name: string; Default: Double): Double;
begin
  Result := Default;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  try
    Result := J.F[Name];
    exit;
  except
  end;
  try
    Result := J.L[Name];
  except
    Result := Default;
  end;
end;

function ZDB2Cli_Member_Bool(J: TZJ; const Name: string; Default: Boolean): Boolean;
begin
  Result := Default;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  try
    Result := J.B[Name];
  except
    Result := Default;
  end;
end;

function ZDB2Cli_Member_Array(J: TZJ; const Name: string): TZ_JsonArray;
begin
  Result := nil;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  try
    Result := J.A[Name];
  except
    Result := nil;
  end;
end;

function ZDB2Cli_Member_Object(J: TZJ; const Name: string): TZJ;
begin
  Result := nil;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  try
    Result := J.O[Name];
  except
    Result := nil;
  end;
end;

{ ------------------------------------------------------------ value mapping }

procedure ZDB2Cli_Variant_To_J(J: TZJ; const Name: string;
  const V: Variant; Kind: TZDB2FieldKind);
begin
  if J = nil then
      exit;
  { Absence means null on the wire, and null on a write means "column default".
    Writing an explicit JSON null would be read back as the string 'null'. }
  if VarIsNull(V) or VarIsEmpty(V) then
      exit;
  case Kind of
    fkBool:
      J.B[Name] := Boolean(V);
    fkInt8, fkInt16, fkInt32, fkInt64:
      J.L[Name] := Int64(V);
    fkSingle, fkDouble, fkCurrency:
      J.F[Name] := Double(V);
    fkDateTime, fkDate, fkTime:
      { Dates travel as text in the one format the server documents, because a
        TDateTime is a Delphi/FPC concept and nothing else can read a float day
        count. The engine parses it back by column type. }
      J.S[Name] := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', VarToDateTime(V));
    fkGuid:
      J.S[Name] := VarToStr(V);
    fkString:
      J.S[Name] := VarToStr(V);
  else
    { bytes and blob are not representable in this protocol version. They are
      written as text rather than silently dropped, so a mistake is visible on
      the server rather than appearing as a lost column. }
    J.S[Name] := VarToStr(V);
  end;
end;

function ZDB2Cli_J_To_Variant(J: TZJ; const Name: string;
  Kind: TZDB2FieldKind; out V: Variant): Boolean;
var
  s: string;
begin
  { Absent is Null and is not an error: the server omits null columns and the
    engine treats that as a null value. }
  V := Null;
  Result := True;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  case Kind of
    fkBool:
      V := ZDB2Cli_Member_Bool(J, Name, False);
    fkInt8, fkInt16, fkInt32, fkInt64:
      V := ZDB2Cli_Member_Int(J, Name, 0);
    fkSingle, fkDouble, fkCurrency:
      V := ZDB2Cli_Member_Float(J, Name, 0);
    fkDateTime, fkDate, fkTime:
      begin
        s := ZDB2Cli_Member_Text(J, Name, '');
        if s = '' then
            V := Null
        else
          try
            V := VarFromDateTime(StrToDateTime(s));
          except
            { A date the locale cannot parse stays text; the dataset decides how
              to show it rather than this layer raising mid-scroll. }
            V := s;
          end;
      end;
    fkGuid, fkString:
      V := ZDB2Cli_Member_Text(J, Name, '');
  else
    V := ZDB2Cli_Member_Text(J, Name, '');
  end;
end;

function ZDB2Cli_Values_To_J(const Info: TZDB2TableInfo;
  const Values: TZDB2ValueArray): TZJ;
var
  i: Integer;
begin
  Result := TZJ.Create(nil);
  for i := 0 to Length(Info.Fields) - 1 do
    begin
      if i > Length(Values) - 1 then
          Break;
      ZDB2Cli_Variant_To_J(Result, string(Info.Fields[i].Name), Values[i],
        Info.Fields[i].Kind);
    end;
end;

{ ------------------------------------------------------------ trace (opt-in) }

{ Crash forensics for the LingoFuse client path. Measured: roughly one connection
  in twenty kills the process outright (exit 217, access violation inside the
  DLL) and prints nothing at all while doing it, so the only way to learn which
  step dies is to leave a breadcrumb on disk before that step runs.

  Off by default. ZDB2_CLIENT_TRACE=1 writes "<exe dir>\zdb2_client.trace", any
  other value is used as the trace file path. Every line is opened, appended and
  closed on its own, because a crash cannot flush a buffered handle and the last
  breadcrumb is exactly the one worth keeping. }
var
  Cli_Trace_State: Integer = -1;   { -1 = not decided, 0 = off, 1 = on }
  Cli_Trace_Path: string = '';
  Cli_Trace_Lock: TCriticalSection = nil;

function ZDB2Cli_Trace_Enabled: Boolean;
var
  s: string;
begin
  if Cli_Trace_State >= 0 then
      exit(Cli_Trace_State = 1);
  s := GetEnvironmentVariable('ZDB2_CLIENT_TRACE');
  if (s = '') or (s = '0') then
    begin
      Cli_Trace_State := 0;
      exit(False);
    end;
  Cli_Trace_State := 1;
  if (s = '1') or SameText(s, 'yes') or SameText(s, 'true') then
      Cli_Trace_Path := ExtractFilePath(ParamStr(0)) + 'zdb2_client.trace'
  else
      Cli_Trace_Path := s;
  { A stale trace from an earlier run would look like the tail of this one. }
  if FileExists(Cli_Trace_Path) then
      DeleteFile(Cli_Trace_Path);
  exit(True);
end;

procedure ZDB2Cli_Trace(const Stage: string);
var
  fs: TFileStream;
  line: UTF8String;
  mode: Word;
begin
  if not ZDB2Cli_Trace_Enabled then
      exit;
  line := UTF8String(Format('[%10.3f] tid=%5d %s' + sLineBreak,
    [GetTimeTick / 1000, TThread.CurrentThread.ThreadID, Stage]));
  Cli_Trace_Lock.Enter;
  try
    if FileExists(Cli_Trace_Path) then
        mode := fmOpenWrite or fmShareDenyNone
    else
        mode := fmCreate or fmShareDenyNone;
    fs := TFileStream.Create(Cli_Trace_Path, mode);
    try
      fs.Seek(0, soEnd);
      fs.WriteBuffer(line[1], Length(line));
    finally
      fs.Free;
    end;
  except
    { Tracing must never change the outcome of the call it observes. }
  end;
  Cli_Trace_Lock.Leave;
end;

{ -------------------------------------------------------------- prep thread }

type
  { Runs the blocking prepare for the transport. A plain TThread, not a Z.Core
    TCompute task: this one may block for the lifetime of the process and must not
    occupy a pooled worker. }
  TZDB2CliPrep = class(TThread)
  private
    FEndpoint: string;
    FApp: TAppHnd___;
  protected
    procedure Execute; override;
  public
    { 0 = still running, 1 = prepared, -1 = the prepare raised. The negative state
      exists because an access violation inside the DLL used to kill the whole
      process from this thread; catching it here at least turns a silent death
      into a diagnosable connect failure. }
    Prepared: Integer;
    Fault: string;
    constructor Create(const Endpoint_: string; App: TAppHnd___);
  end;

constructor TZDB2CliPrep.Create(const Endpoint_: string; App: TAppHnd___);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FEndpoint := Endpoint_;
  FApp := App;
  Prepared := 0;
  Fault := '';
end;

procedure TZDB2CliPrep.Execute;
var
  addr: AnsiString;
begin
  try
    ZDB2Cli_Trace('prep enter');
    { AnsiString on purpose: the import layer takes pansichar, and a UTF-16 PChar
      would send the high half of every character as part of the address. }
    addr := AnsiString(FEndpoint);
    ZDB2Cli_Trace('prep reset prepare');
    LF_ResetPrepare();
    ZDB2Cli_Trace('prep prepare-client enter');
    LF_PrepareClient(PAnsiChar(addr), FApp);
    ZDB2Cli_Trace('prep prepare-client done');
    LF_PrepareDone();
    ZDB2Cli_Trace('prep prepare-done returned');
    Exchange_Int(Prepared, 1);
  except
    { An access violation raised inside the DLL on this thread used to take the
      whole process down with no output (measured exit code 217). Catching it
      keeps the fault local to the connect attempt and gives the caller a string
      to report instead of a dead process. }
    on E: Exception do
      begin
        Fault := E.ClassName + ': ' + E.Message;
        ZDB2Cli_Trace('prep EXCEPTION ' + Fault);
        Exchange_Int(Prepared, -1);
      end;
  end;
end;

{ -------------------------------------------------------------- transports }

var
  Transport_Lock: TCriticalSection = nil;
  Transport_List: TCore_List = nil;

constructor TZDB2CliTransport.Create(const Endpoint_: string; Timeout_MS: Integer);
begin
  inherited Create;
  FEndpoint := Endpoint_;
  FTimeout := Timeout_MS;
  FLock := TCriticalSection.Create;
  FUsers := 1;
  FPrepared := 0;
  FConnected := False;
  FConnect_Code := ZDB2Cli_No_Transport;
end;

destructor TZDB2CliTransport.Destroy;
begin
  Shutdown;
  DisposeObjectAndNil(FLock);
  inherited Destroy;
end;

procedure TZDB2CliTransport.Shutdown;
var
  prep: TThread;
  waited: Integer;
begin
  { Idempotent: the registry shutdown and the destructor both call it, and a
    second LF_Shutdown after the library is already down is undefined. }
  if (FApp = nil) and (FPrep = nil) then
      exit;
  FConnected := False;
  ZDB2Cli_Trace('shutdown enter');
  LF_Shutdown();
  ZDB2Cli_Trace('shutdown lf-shutdown returned');
  if FApp <> nil then
    begin
      LF_FreeApp(FApp);
      FApp := nil;
      ZDB2Cli_Trace('shutdown app freed');
    end;
  prep := FPrep;
  FPrep := nil;
  if prep <> nil then
    begin
      { Bounded: a prepare that never returns must not hang process exit. An
        unfinished thread is deliberately leaked - freeing a thread that is still
        inside the DLL is worse than losing its handle at exit. }
      waited := 0;
      while (waited < 5000) and (not prep.Finished) do
        begin
          Sleep(25);
          Inc(waited, 25);
        end;
      if prep.Finished then
          prep.Free;
    end;
end;

function TZDB2CliTransport.Do_Connect(out Err: string): Boolean;
var
  prep: TZDB2CliPrep;
  waited: Integer;
begin
  Result := False;
  Err := '';
  ZDB2Cli_Trace('connect enter ep=' + FEndpoint + ' timeout=' + IntToStr(FTimeout));

  { The DLL logs option changes and start-up to the console; left alone it lands
    in the middle of whatever the host program prints. }
  LF_Set_Opt_Quiet(True);
  LF_Set_Opt_ConsoleOutput(False);
  ZDB2Cli_Trace('connect lf opts set');
  { Bounded readiness wait. The library's default wait is unbounded, and a wedged
    transport namespace then blocks the process forever instead of failing. }
  LF_SetOptionEx('Wait_Connection_Timeout', IntToStr(FTimeout));

  FApp := LF_CreateAppEx(LF_Generate_AppNameEx(), 'zdb2 client');
  ZDB2Cli_Trace('connect create-app handle=' + IntToHex(NativeInt(FApp), 1));
  if FApp = nil then
    begin
      Err := 'LF_CreateApp failed';
      exit;
    end;

  prep := TZDB2CliPrep.Create(FEndpoint, FApp);
  FPrep := prep;
  try
    prep.Start;
    ZDB2Cli_Trace('connect prep started');
    { Wait for the prepare thread's published flag, and do NOT poll LF_CheckApp
      while that thread is inside the library.

      Measured, and this is the whole point of the loop shape below: polling
      LF_CheckAppEx from this thread while the prepare thread sits inside
      LF_PrepareClient raises an access violation inside the DLL about once in
      twenty runs (gdb: SIGSEGV in LINGOFUSE, stack LF_CheckApp <- LF_CheckAppEx
      <- Do_Connect, at the old polling line). Two threads do not belong in that
      library's state at the same time. Readiness is therefore decided by the
      prepare thread finishing (which is exactly what "the transport is ready"
      means), and LF_CheckAppEx is called once afterwards, with no other thread
      inside the library.

      The bound still exists: a wedged namespace makes the prepare thread block
      forever, and that is reported as a prepare timeout instead of hanging. }
    waited := 0;
    while (waited < FTimeout) and (prep.Prepared = 0) do
      begin
        Sleep(10);
        Inc(waited, 10);
      end;
    if prep.Prepared < 0 then
      begin
        Err := Format('the prepare raised inside LingoFuse: %s', [prep.Fault]);
        ZDB2Cli_Trace('connect failed: ' + Err);
        exit;
      end;
    if prep.Prepared = 0 then
      begin
        { The percent signs are doubled because this string is a Format template:
          a lone "%P" makes Format raise "invalid argument index", which replaced
          the useful diagnostic with a formatting error the moment it was first
          needed. }
        Err := Format('the transport did not finish preparing "%s" within %d ms; ' +
          'a force-killed LingoFuse process leaves a namespace that makes every ' +
          'later prepare block - clear %%ProgramData%%\boost_interprocess while ' +
          'nothing of LingoFuse is running', [FEndpoint, FTimeout]);
        ZDB2Cli_Trace('connect failed: ' + Err);
        exit;
      end;
    ZDB2Cli_Trace('connect prepared');
    { One check, now that the prepare thread has returned: the library is used by
      this thread alone here. }
    if not LF_CheckAppEx(ZDB2Cli_App) then
      begin
        FConnect_Code := ZDB2Cli_Unreachable;
        Err := Format('the server at "%s" is not reachable (no app named "%s"); ' +
          'the prepare finished, so the endpoint is wrong or the server is not running',
          [FEndpoint, ZDB2Cli_App]);
        ZDB2Cli_Trace('connect failed: ' + Err);
        exit;
      end;
    ZDB2Cli_Trace('connect app visible');
    FPrepared := prep.Prepared;
    Result := True;
    ZDB2Cli_Trace('connect exit result=' + BoolToStr(Result, True));
  finally
    { Not freed: the thread parks inside the library for the life of the process,
      and waiting for it here would hang a caller that only asked to connect. }
    prep.FreeOnTerminate := False;
  end;
  if Result then
      FConnected := True;
end;

function TZDB2CliTransport.Send(const Wire: TBytes; out Reply: TBytes;
  out Err: string): Boolean;
var
  d, o: TDataHnd___;
  n: Integer;
  phase: string;
begin
  Result := False;
  Err := '';
  Reply := nil;
  if not FConnected then
    begin
      Err := 'transport is not connected';
      exit;
    end;

  o := nil;
  d := nil;
  phase := 'create-data';
  try
    d := LF_CreateData(ZDB2Cli_Api);
    if d = nil then
      begin
        Err := 'LF_CreateData failed';
        exit;
      end;
    if Length(Wire) > 0 then
        LF_WriteBuffer(d, @Wire[0], Length(Wire));
    phase := 'call';
    ZDB2Cli_Trace('send call enter bytes=' + IntToStr(Length(Wire)));
    o := LF_CallEx(ZDB2Cli_App, d, FTimeout);
    ZDB2Cli_Trace('send call returned handle=' + IntToHex(NativeInt(o), 1));
    if o = nil then
      begin
        Err := Format('no reply from "%s" within %d ms', [FEndpoint, FTimeout]);
        exit;
      end;
    phase := 'read-reply';
    n := LF_GetSize(o);
    SetLength(Reply, n);
    if n > 0 then
        Move(LF_GetBuffer(o)^, Reply[0], n);
    { The server terminates its reply with a NUL. Trailing NULs would make the
      document invalid for a strict parser. }
    while (Length(Reply) > 0) and (Reply[Length(Reply) - 1] = 0) do
        SetLength(Reply, Length(Reply) - 1);
    Inc(FSent, Length(Wire));
    Inc(FReceived, Length(Reply));
    Result := True;
  except
    { Same reasoning as the prepare thread: a fault raised inside the DLL must
      arrive as an error string, not as a dead process. The transport is marked
      unusable afterwards because the library state is unknown. }
    on E: Exception do
      begin
        FConnected := False;
        Err := Format('LingoFuse raised during %s: %s: %s',
          [phase, E.ClassName, E.Message]);
        ZDB2Cli_Trace('send EXCEPTION at ' + phase + ' -> ' + Err);
      end;
  end;
  { Both handles are released even on the fault path; a nil handle is a no-op. }
  if o <> nil then
      LF_FreeData(o);
  if d <> nil then
      LF_FreeData(d);
end;

{ The transport registry. A function rather than a class method so the list can be
  created lazily without an initialization order trap, and so a caller never has
  to know that a registry exists. }
function ZDB2Cli_Acquire(const Endpoint_: string; Timeout_MS: Integer;
  out T: TZDB2CliTransport; out Err: string; out Code: Integer): Boolean;
var
  i: Integer;
  t0: TZDB2CliTransport;
begin
  Result := False;
  T := nil;
  Err := '';
  Code := 0;
  Transport_Lock.Enter;
  try
    for i := 0 to Transport_List.Count - 1 do
      begin
        t0 := TZDB2CliTransport(Transport_List[i]);
        if SameText(t0.Endpoint, Endpoint_) then
          begin
            Inc(t0.FUsers);
            T := t0;
            Break;
          end;
      end;
    if T = nil then
      begin
        t0 := TZDB2CliTransport.Create(Endpoint_, Timeout_MS);
        if not t0.Do_Connect(Err) then
          begin
            Code := t0.Connect_Code;
            DisposeObject(t0);
            exit;
          end;
        Transport_List.Add(t0);
        T := t0;
      end;
  finally
    Transport_Lock.Leave;
  end;
  Result := True;
end;

procedure ZDB2Cli_Release(var T: TZDB2CliTransport);
begin
  if T = nil then
      exit;
  { The instance is deliberately kept until the process exits: LingoFuse allows
    one prepare per process, so a transport that was torn down could never be
    re-created in the same process. Reference counting exists to keep the
    bookkeeping honest, not to free the socket-equivalent early. }
  Transport_Lock.Enter;
  try
    if T.FUsers > 0 then
        Dec(T.FUsers);
  finally
    Transport_Lock.Leave;
  end;
  T := nil;
end;

{ ------------------------------------------------------------ session client }

constructor TZDB2SrvClient.Create(const Endpoint_: string; Timeout_MS: Integer);
begin
  inherited Create;
  FLast_Code := 0;
  FLast_Message := '';
  FID_Seq := 0;
  FToken := '';
  { The acquire publishes the reason code: No_Transport (the library never came up)
    or Unreachable (prepared, but no app by that name). Callers branch on it. }
  ZDB2Cli_Acquire(Endpoint_, Timeout_MS, FTransport, FLast_Message, FLast_Code);
end;

destructor TZDB2SrvClient.Destroy;
begin
  ZDB2Cli_Release(FTransport);
  inherited Destroy;
end;

function TZDB2SrvClient.Connect(out Err: string): Boolean;
begin
  Err := '';
  Result := FTransport <> nil;
  if not Result then
      Err := FLast_Message;
end;

function TZDB2SrvClient.Send_Envelope(const Method, Args_Json: string;
  out Reply_Text, Err: string): Boolean;
var
  env, id: string;
  wire, reply: TBytes;
begin
  Result := False;
  Reply_Text := '';
  Err := '';
  if FTransport = nil then
    begin
      FLast_Code := ZDB2Cli_No_Transport;
      FLast_Message := 'no transport: the endpoint was never prepared';
      Err := FLast_Message;
      exit;
    end;

  Inc(FID_Seq);
  id := 'p' + IntToStr(FID_Seq);
  env := '{"proto":1,"id":"' + ZDB2Cli_J_Esc(id) + '","method":"' +
    ZDB2Cli_J_Esc(Method) + '","token":"' + ZDB2Cli_J_Esc(FToken) +
    '","args":' + Args_Json + '}';
  wire := ZDB2SrvJson_Text_To_Wire(env);

  if not FTransport.Send(wire, reply, Err) then
    begin
      FLast_Code := ZDB2Cli_No_Reply;
      FLast_Message := Err;
      exit;
    end;
  if Length(reply) = 0 then
    begin
      FLast_Code := ZDB2Cli_No_Reply;
      FLast_Message := 'the server returned an empty reply';
      Err := FLast_Message;
      exit;
    end;
  Reply_Text := ZDB2SrvJson_Wire_To_Text(reply);
  Result := True;
end;

function TZDB2SrvClient.Call(const Method, Args_Json: string; out Doc: TZJ;
  out Err: string): Boolean;
var
  text: string;
  bytes: TBytes;
  d: TZJ;
  code: Integer;
begin
  Result := False;
  Doc := nil;
  Err := '';
  if not Send_Envelope(Method, Args_Json, text, Err) then
      exit;

  bytes := ZDB2SrvJson_Text_To_Wire(text);
  try
    d := ZDB2SrvJson_Parse(bytes);
  except
    on E: Exception do
      begin
        FLast_Code := ZDB2Cli_Bad_Reply;
        FLast_Message := 'the reply is not valid JSON: ' + E.Message;
        Err := FLast_Message;
        exit;
      end;
  end;
  if d = nil then
    begin
      FLast_Code := ZDB2Cli_Bad_Reply;
      FLast_Message := 'the reply parsed to nothing';
      Err := FLast_Message;
      exit;
    end;

  code := Integer(ZDB2Cli_Member_Int(d, 'code', 0));
  FLast_Code := code;
  FLast_Message := ZDB2Cli_Member_Text(d, 'message', '');
  if code <> 0 then
    begin
      Err := Format('%s (code %d)', [FLast_Message, code]);
      DisposeObject(d);
      exit;
    end;
  Doc := d;
  Result := True;
end;

function TZDB2SrvClient.Call_Text(const Method, Args_Json: string;
  out Reply_Json, Err: string): Boolean;
begin
  Result := Send_Envelope(Method, Args_Json, Reply_Json, Err);
end;

function TZDB2SrvClient.Send_Raw(const Wire: TBytes; out Reply_Text, Err: string): Boolean;
var
  reply: TBytes;
begin
  Result := False;
  Reply_Text := '';
  Err := '';
  if FTransport = nil then
    begin
      FLast_Code := ZDB2Cli_No_Transport;
      FLast_Message := 'no transport: the endpoint was never prepared';
      Err := FLast_Message;
      exit;
    end;
  if not FTransport.Send(Wire, reply, Err) then
    begin
      FLast_Code := ZDB2Cli_No_Reply;
      FLast_Message := Err;
      exit;
    end;
  if Length(reply) = 0 then
    begin
      FLast_Code := ZDB2Cli_No_Reply;
      FLast_Message := 'the server returned an empty reply';
      Err := FLast_Message;
      exit;
    end;
  Reply_Text := ZDB2SrvJson_Wire_To_Text(reply);
  Result := True;
end;

function TZDB2SrvClient.Login(const Name, Password: string; out Err: string): Boolean;
var
  doc, data: TZJ;
begin
  Err := '';
  Result := Call('session.login',
    '{"name":"' + ZDB2Cli_J_Esc(Name) + '","password":"' +
    ZDB2Cli_J_Esc(Password) + '"}', doc, Err);
  if not Result then
      exit;
  try
    data := ZDB2Cli_Member_Object(doc, 'data');
    FToken := ZDB2Cli_Member_Text(data, 'token', '');
    FAccount := ZDB2Cli_Member_Text(data, 'account', Name);
    if FToken = '' then
      begin
        FLast_Code := ZDB2Cli_Bad_Reply;
        FLast_Message := 'the login reply carried no token';
        Err := FLast_Message;
        Result := False;
      end;
  finally
    DisposeObject(doc);
  end;
end;

function TZDB2SrvClient.Logout(out Err: string): Boolean;
var
  doc: TZJ;
begin
  Result := Call('session.logout', '{}', doc, Err);
  if Result then
      DisposeObject(doc);
  FToken := '';
end;

function TZDB2SrvClient.Table_List(out Tables_Json, Err: string): Boolean;
var
  doc, data: TZJ;
  arr: TZ_JsonArray;
  i: Integer;
begin
  Err := '';
  Tables_Json := '[]';
  Result := Call('table.list', '{}', doc, Err);
  if not Result then
      exit;
  try
    data := ZDB2Cli_Member_Object(doc, 'data');
    arr := ZDB2Cli_Member_Array(data, 'tables');
    if arr <> nil then
      begin
        { A flat text form is enough for a caller that only wants the names; the
          dataset needs the full document and asks for it through Table_Info. }
        Tables_Json := '';
        for i := 0 to arr.Count - 1 do
          begin
            if i > 0 then
                Tables_Json := Tables_Json + ',';
            Tables_Json := Tables_Json + '"' +
              ZDB2Cli_J_Esc(ZDB2Cli_Member_Text(arr.O[i], 'name', '')) + '"';
          end;
        Tables_Json := '[' + Tables_Json + ']';
      end;
  finally
    DisposeObject(doc);
  end;
end;

function ZDB2Cli_Kind_Of(const Text_: string): TZDB2FieldKind;
var
  s: string;
begin
  { Parsed here rather than through the server's helper: a client must not link
    the server's service unit just to read a kind name, and the vocabulary is
    fixed by the wire contract. }
  s := LowerCase(Trim(Text_));
  if s = 'bool' then
      Result := fkBool
  else if s = 'int8' then
      Result := fkInt8
  else if s = 'int16' then
      Result := fkInt16
  else if s = 'int32' then
      Result := fkInt32
  else if s = 'int64' then
      Result := fkInt64
  else if s = 'single' then
      Result := fkSingle
  else if s = 'double' then
      Result := fkDouble
  else if s = 'currency' then
      Result := fkCurrency
  else if s = 'datetime' then
      Result := fkDateTime
  else if s = 'date' then
      Result := fkDate
  else if s = 'time' then
      Result := fkTime
  else if s = 'guid' then
      Result := fkGuid
  else if s = 'bytes' then
      Result := fkBytes
  else if s = 'blob' then
      Result := fkBlob
  else
      Result := fkString;
end;

function ZDB2Cli_Flags_Of(const Text_: string): TZDB2FieldFlags;
var
  parts: TCore_Strings;
  i: Integer;
  s: string;
begin
  { Comma separated names, the same vocabulary the catalogue publishes. An unknown
    name is ignored rather than fatal: a newer server may add a flag this build
    does not know, and refusing the whole table over it would be worse than
    treating the column as plain. }
  Result := [];
  if Trim(Text_) = '' then
      exit;
  parts := TCore_StringList.Create;
  try
    parts.Delimiter := ',';
    parts.StrictDelimiter := False;
    parts.DelimitedText := Text_;
    for i := 0 to parts.Count - 1 do
      begin
        s := LowerCase(Trim(parts[i]));
        if s = 'required' then
            Include(Result, ffRequired)
        else if s = 'readonly' then
            Include(Result, ffReadOnly)
        else if s = 'autoinc' then
            Include(Result, ffAutoInc)
        else if s = 'unique' then
            Include(Result, ffUnique)
        else if s = 'indexed' then
            Include(Result, ffIndexed)
        else if s = 'fixed' then
            Include(Result, ffFixed);
      end;
  finally
    DisposeObject(parts);
  end;
end;

function TZDB2SrvClient.Schema_Of(const Table: string; out Info: TZDB2TableInfo;
  out Err: string): Boolean;
var
  doc, data, t: TZJ;
  arr: TZ_JsonArray;
  i, k: Integer;
  fields: TZ_JsonArray;
  fs: TZJ;
  flags: TZDB2FieldFlags;
  bad: string;
begin
  Result := False;
  Err := '';
  Info.Name := Table;
  SetLength(Info.Fields, 0);
  if not Call('table.list', '{}', doc, Err) then
      exit;
  try
    data := ZDB2Cli_Member_Object(doc, 'data');
    arr := ZDB2Cli_Member_Array(data, 'tables');
    t := nil;
    if arr <> nil then
      for i := 0 to arr.Count - 1 do
        if SameText(ZDB2Cli_Member_Text(arr.O[i], 'name', ''), Table) then
          begin
            t := arr.O[i];
            Break;
          end;
    if t = nil then
      begin
        FLast_Code := 7; { scNotFound }
        FLast_Message := 'no such table: ' + Table;
        Err := FLast_Message;
        exit;
      end;
    Info.TableID := Integer(ZDB2Cli_Member_Int(t, 'table_id', 0));
    fields := ZDB2Cli_Member_Array(t, 'fields');
    SetLength(Info.Fields, 0);
    if fields <> nil then
      begin
        SetLength(Info.Fields, fields.Count);
        k := 0;
        for i := 0 to fields.Count - 1 do
          begin
            fs := fields.O[i];
            Info.Fields[k].Name := RawByteString(ZDB2Cli_Member_Text(fs, 'name', ''));
            Info.Fields[k].Kind := ZDB2Cli_Kind_Of(ZDB2Cli_Member_Text(fs, 'kind', 'string'));
            Info.Fields[k].Size := Integer(ZDB2Cli_Member_Int(fs, 'size', 0));
            flags := ZDB2Cli_Flags_Of(ZDB2Cli_Member_Text(fs, 'flags', ''));
            Info.Fields[k].Flags := flags;
            Inc(k);
          end;
      end;
    Result := True;
  finally
    DisposeObject(doc);
  end;
end;

function TZDB2SrvClient.Table_Select(const Table: string; Offset, Limit: Integer;
  out Rows: TZDB2CliRowArray; out Total: Integer; out Err: string): Boolean;
var
  doc, data: TZJ;
  arr: TZ_JsonArray;
  info: TZDB2TableInfo;
  i, k: Integer;
  o: TZJ;
  args: string;
begin
  Result := False;
  Err := '';
  Total := 0;
  SetLength(Rows, 0);
  if not Schema_Of(Table, info, Err) then
      exit;

  args := '{"table":"' + ZDB2Cli_J_Esc(Table) + '","offset":' + IntToStr(Offset) +
    ',"limit":' + IntToStr(Limit) + '}';
  if not Call('table.select', args, doc, Err) then
      exit;
  try
    data := ZDB2Cli_Member_Object(doc, 'data');
    Total := Integer(ZDB2Cli_Member_Int(data, 'total', 0));
    arr := ZDB2Cli_Member_Array(data, 'rows');
    if arr = nil then
      begin
        Result := True;
        exit;
      end;
    SetLength(Rows, arr.Count);
    for i := 0 to arr.Count - 1 do
      begin
        o := arr.O[i];
        Rows[i].RowID := ZDB2Cli_Member_Int(o, 'rowid', 0);
        Rows[i].Version := Integer(ZDB2Cli_Member_Int(o, 'version', 0));
        SetLength(Rows[i].Values, Length(info.Fields));
        for k := 0 to Length(info.Fields) - 1 do
            ZDB2Cli_J_To_Variant(o, string(info.Fields[k].Name),
              info.Fields[k].Kind, Rows[i].Values[k]);
      end;
    Result := True;
  finally
    DisposeObject(doc);
  end;
end;

function TZDB2SrvClient.Table_Count(const Table: string;
  out Total, Deleted: Integer; out Err: string): Boolean;
var
  doc, data: TZJ;
begin
  Result := False;
  Err := '';
  Total := 0;
  Deleted := 0;
  if not Call('table.count',
    '{"table":"' + ZDB2Cli_J_Esc(Table) + '"}', doc, Err) then
      exit;
  try
    data := ZDB2Cli_Member_Object(doc, 'data');
    Total := Integer(ZDB2Cli_Member_Int(data, 'total', 0));
    Deleted := Integer(ZDB2Cli_Member_Int(data, 'deleted', 0));
    Result := True;
  finally
    DisposeObject(doc);
  end;
end;

function TZDB2SrvClient.Table_Insert(const Table: string;
  const Values: TZDB2ValueArray; out RowID: Int64; out Err: string): Boolean;
var
  doc, data, vj: TZJ;
  info: TZDB2TableInfo;
  args, txt: string;
begin
  Result := False;
  Err := '';
  RowID := 0;
  if not Schema_Of(Table, info, Err) then
      exit;
  vj := ZDB2Cli_Values_To_J(info, Values);
  try
    { Emitted through the same encoder the server uses, so a value containing a
      quote, a newline or a control character cannot break the envelope. }
    txt := ZDB2SrvJson_Wire_To_Text(ZDB2SrvJson_Emit(vj));
    args := '{"table":"' + ZDB2Cli_J_Esc(Table) + '","values":' + txt + '}';
    if not Call('table.insert', args, doc, Err) then
        exit;
    try
      data := ZDB2Cli_Member_Object(doc, 'data');
      RowID := ZDB2Cli_Member_Int(data, 'rowid', 0);
      Result := True;
    finally
      DisposeObject(doc);
    end;
  finally
    DisposeObject(vj);
  end;
end;

function TZDB2SrvClient.Table_Update(const Table: string; RowID: Int64;
  const Values: TZDB2ValueArray; Expect_Version: Integer;
  out New_Version: Integer; out Err: string): Boolean;
var
  doc, data, vj: TZJ;
  info: TZDB2TableInfo;
  args, txt: string;
begin
  Result := False;
  Err := '';
  New_Version := 0;
  if not Schema_Of(Table, info, Err) then
      exit;
  vj := ZDB2Cli_Values_To_J(info, Values);
  try
    txt := ZDB2SrvJson_Wire_To_Text(ZDB2SrvJson_Emit(vj));
    args := '{"table":"' + ZDB2Cli_J_Esc(Table) + '","rowid":' + IntToStr(RowID) +
      ',"expect_version":' + IntToStr(Expect_Version) + ',"values":' + txt + '}';
    if not Call('table.update', args, doc, Err) then
        exit;
    try
      data := ZDB2Cli_Member_Object(doc, 'data');
      New_Version := Integer(ZDB2Cli_Member_Int(data, 'version', 0));
      Result := True;
    finally
      DisposeObject(doc);
    end;
  finally
    DisposeObject(vj);
  end;
end;

function TZDB2SrvClient.Table_Delete(const Table: string; RowID: Int64;
  out Err: string): Boolean;
var
  doc: TZJ;
begin
  Result := Call('table.delete', '{"table":"' + ZDB2Cli_J_Esc(Table) +
    '","rowid":' + IntToStr(RowID) + '}', doc, Err);
  if Result then
      DisposeObject(doc);
end;

function ZDB2Cli_New_Provider: TZDB2RemoteProvider;
begin
  Result := TZDB2LfProvider.Create;
end;

constructor TZDB2LfProvider.Create;
begin
  inherited Create;
  FClient := nil;
end;

destructor TZDB2LfProvider.Destroy;
begin
  if FClient <> nil then
      DisposeObject(FClient);
  inherited Destroy;
end;

function TZDB2LfProvider.Connect(const Endpoint, User, Password: string;
  out Err: string): Boolean;
begin
  Err := '';
  Result := False;
  { One client per provider: the dataset reconnects only when the endpoint or the
    account changes, and a second login on the same transport would just replace
    the token. }
  if (FClient <> nil) and SameText(FEndpoint, Endpoint) and SameText(FUser, User) then
      exit(True);
  if FClient <> nil then
      DisposeObjectAndNil(FClient);
  FClient := TZDB2SrvClient.Create(Endpoint);
  if not FClient.Connect(Err) then
    begin
      DisposeObjectAndNil(FClient);
      exit;
    end;
  if not FClient.Login(User, Password, Err) then
    begin
      DisposeObjectAndNil(FClient);
      exit;
    end;
  FEndpoint := Endpoint;
  FUser := User;
  Result := True;
end;

function TZDB2LfProvider.Schema_Of(const Table: string;
  out Info: TZDB2TableInfo; out Err: string): Boolean;
begin
  if FClient = nil then
    begin
      Err := 'the remote provider is not connected';
      exit(False);
    end;
  Result := FClient.Schema_Of(Table, Info, Err);
end;

function TZDB2LfProvider.Select_Page(const Table: string; Offset, Limit: Integer;
  out Rows: TZDB2RemoteRowArray; out Total: Integer; out Err: string): Boolean;
begin
  if FClient = nil then
    begin
      Err := 'the remote provider is not connected';
      exit(False);
    end;
  Result := FClient.Table_Select(Table, Offset, Limit, Rows, Total, Err);
end;

function TZDB2LfProvider.Count_Of(const Table: string; out Total: Integer;
  out Err: string): Boolean;
var
  deleted: Integer;
begin
  if FClient = nil then
    begin
      Err := 'the remote provider is not connected';
      exit(False);
    end;
  Result := FClient.Table_Count(Table, Total, deleted, Err);
end;

function TZDB2LfProvider.Insert_Row(const Table: string;
  const Values: TZDB2ValueArray; out RowID: Int64; out Err: string): Boolean;
begin
  if FClient = nil then
    begin
      Err := 'the remote provider is not connected';
      exit(False);
    end;
  Result := FClient.Table_Insert(Table, Values, RowID, Err);
end;

function TZDB2LfProvider.Update_Row(const Table: string; RowID: Int64;
  const Values: TZDB2ValueArray; Expect_Version: Integer;
  out New_Version: Integer; out Err: string): Boolean;
begin
  if FClient = nil then
    begin
      Err := 'the remote provider is not connected';
      exit(False);
    end;
  Result := FClient.Table_Update(Table, RowID, Values, Expect_Version,
    New_Version, Err);
end;

function TZDB2LfProvider.Delete_Row(const Table: string; RowID: Int64;
  out Err: string): Boolean;
begin
  if FClient = nil then
    begin
      Err := 'the remote provider is not connected';
      exit(False);
    end;
  Result := FClient.Table_Delete(Table, RowID, Err);
end;

function TZDB2LfProvider.Last_Code: Integer;
begin
  if FClient = nil then
      Result := ZDB2Cli_No_Transport
  else
      Result := FClient.Last_Code;
end;

initialization
  Transport_Lock := TCriticalSection.Create;
  Transport_List := TCore_List.Create;
  Cli_Trace_Lock := TCriticalSection.Create;
  { Publishes the only implementation of the dataset's remote contract. A program
    that links this unit gets dmRemote for free; one that does not keeps a dataset
    with no network dependency at all. }
  ZDB2RemoteProvider_Create := ZDB2Cli_New_Provider;

finalization
  { Every transport is shut down in the order the library expects, then the
    objects are released. Without this the DLL can unload under a thread that is
    still parked inside it, which raises an access violation during exit. }
  if Transport_List <> nil then
    begin
      Transport_Lock.Enter;
      try
        while Transport_List.Count > 0 do
          begin
            TZDB2CliTransport(Transport_List[0]).Shutdown;
            DisposeObject(TZDB2CliTransport(Transport_List[0]));
            Transport_List.Delete(0);
          end;
      finally
        Transport_Lock.Leave;
      end;
    end;
  DisposeObjectAndNil(Transport_List);
  DisposeObjectAndNil(Transport_Lock);

end.

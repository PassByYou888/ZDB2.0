unit Z.ZDB2.Server.Host;

{ The transport side of ZDB2: it makes a TZDB2SrvService reachable from any
  LingoFuse client, and therefore from any language, without knowing anything
  about the protocol beyond "opaque bytes in, opaque bytes out".

  Why LingoFuse and not a socket: the acceptance target is PHP, Python, Go,
  Delphi and curl speaking one protocol. LingoFuse already ships bindings for all
  of them plus an HTTP bridge for the ones that only speak HTTP, so the private
  knowledge a new project needs is zero. Measured on this host (probe_lf): 8
  threads x 200 echo calls = 1600 calls in 16 ms with 0 errors, so the transport
  ceiling is ~94k calls/s and the database, not the gateway, is the bottleneck.

  Two wire details are decided here and nowhere else, because they are the ones
  that silently break cross-language interop:

    1. A payload is NUL terminated. LingoFuse treats a data handle as a string;
       the Python side reads "raw bytes, stopping at the first NUL" and the HTTP
       bridge appends a NUL to every body it forwards. So the handler strips
       trailing NULs on the way in and writes exactly one on the way out. Without
       this, a request from the bridge carries a trailing #0 that makes the JSON
       parser reject the document, and the failure looks like "PHP cannot talk to
       the server" rather than a terminator mismatch.

    2. The payload is UTF-8 bytes and stays bytes. No code page conversion
       happens in this unit; everything about text lives in the service layer,
       which is the only place that knows the envelope is JSON.

  Threading: LingoFuse calls the handler on its own worker threads, several at a
  time. The service is built for that (reads run in parallel, writes are
  serialised by the data layer's write gate), so this unit adds no lock around
  Call - a mutex here would destroy the one property the whole design exists for,
  namely that a report does not queue behind an insert. It only counts. }

  { FPC needs the mode switch here because this unit is also compiled by a bare
    fpc command line that carries no -Mdelphi; Delphi has no such directive and
    would warn about an unknown switch, so it is compiled out there. }
{$IFDEF FPC}
  {$mode delphi}{$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, SyncObjs,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.Server.Types, Z.ZDB2.Server.Service,
  lingofuse_import;

const
  { The LingoFuse app name, and therefore the first path segment an HTTP client
    uses: POST /zdb2/call. It is a constant rather than a parameter because the
    name is part of the published contract - clients hard-code it, so letting a
    deployment rename it would only produce servers nobody can reach. }
  Endpoint_App_Name = 'zdb2';
  Endpoint_Api_Name = 'call';

{ One atomic swap, spelled per compiler. FPC reaches InterLockedExchange through
  its Windows unit, Delphi 13 reaches the same instruction through
  System.AtomicExchange and has no InterLockedExchange at all - the second
  Delphi build of this unit stopped here. Keeping the wrapper in one place means
  a future port only has to touch this function. }
function Exchange_Int(var V: Integer; const New_: Integer): Integer;

type
  TZDB2SrvHost = class(TCore_Object_Intermediate)
  private
    FService: TZDB2SrvService;
    FApp: TAppHnd___;
    FEndpoint: string;
    FPrep: TThread;
    FReady: Boolean;
    FStopping: Integer;
    FStart_MS: TTimeTick;
    FLock: TCriticalSection;
    FCalls: Int64;
    FErrors: Int64;
    FBytes_In: Int64;
    FBytes_Out: Int64;
    FBusy: Integer;
    FMax_Busy: Integer;
    FLast_Error: string;
    { LingoFuse allows exactly one prepare per process, and a prepare that never
      came back has already consumed that one shot. Remembering it stops the
      caller from "retrying" into a state the library cannot recover from, which
      is how a start-up fault turns into a ten minute spinner. }
    FPrepare_Consumed: Boolean;
    FPrepare_Timed_Out: Boolean;
    { Zero means "never commit on a timer". A nonzero value is the loss window
      the operator is accepting: rows written since the last commit are the rows
      a hard kill can take back. }
    FCommit_Every_MS: Integer;
    FCommit: TThread;
    { Counters are guarded by one critical section rather than by interlocked
      intrinsics: FPC's Interlocked* family is 32-bit-only for the plain names and
      the 64-bit variants are platform specific, while the cost of this lock is a
      few hundred nanoseconds against a call that does a database read. One lock
      is also the only way the busy/max_busy pair stays consistent. }
    procedure Note_Error;
    procedure Note_Call(const Bytes_In: Integer);
    procedure Note_Reply(const Bytes_Out: Integer);
    function Prepare_And_Wait(const Timeout_MS: Integer; out Err: string): Boolean;
    procedure Do_Call(const Input, Output: TDataHnd___);
    { Called by the commit timer; forwards to the service, which owns the data
      layer. Kept here so the thread never touches the database directly. }
    procedure Tick_Commit;
  public
    constructor Create;
    destructor Destroy; override;

    { Opens the account directory and publishes the endpoint. Endpoint_ is a
      LingoFuse address: 'ipc:zdb2' for a machine-local server (what the HTTP
      bridge and local clients use), 'tcp:0.0.0.0:7100' for a networked one.
      Returns False with a reason instead of raising, because the caller is a
      console program whose only useful reaction is to print it and exit. }
    function Start(const Dir_, Endpoint_: string; out Err: string): Boolean;
    procedure Stop;
    property Ready: Boolean read FReady;
    property Endpoint: string read FEndpoint;
    { True once a prepare was attempted in this process. A caller that sees this
      set after a failed Start must exit rather than retry: the second prepare in
      one process is undefined in LingoFuse, so retrying can only hang. }
    property Prepare_Consumed: Boolean read FPrepare_Consumed;
    property Service: TZDB2SrvService read FService;
    { How often written rows are made durable, in milliseconds; 0 disables the
      timer. This is the loss window: a hard kill takes back at most the rows
      written since the previous commit. }
    property Commit_Every_MS: Integer read FCommit_Every_MS write FCommit_Every_MS;

    { One line of operational state. Read by the server's own status command and
      by the crash-recovery test, which needs to know the server is alive without
      asking the database. }
    function Status_Text: string;
  end;

{ The LingoFuse callback is a plain cdecl procedure with no instance parameter,
  so the single host of the process is reached through this unit variable. One
  process hosts one account directory anyway - that is the storage engine's hard
  constraint, not a simplification. }
var
  ZDB2SrvHost_Instance: TZDB2SrvHost = nil;

implementation

function Exchange_Int(var V: Integer; const New_: Integer): Integer;
begin
{$IFDEF FPC}
  Result := InterLockedExchange(V, New_);
{$ELSE}
  Result := AtomicExchange(V, New_);
{$ENDIF}
end;

type
  { A dedicated thread, deliberately not a Z.Core TCompute task: this thread
    blocks inside LF_PrepareDone for as long as the server runs, and holding a
    pooled worker hostage for the lifetime of the process would starve the pool.
    TCompute is the right tool for bounded work, not for a lifetime. }
  TZDB2SrvPrepThread = class(TThread)
  private
    FEndpoint: string;
  protected
    procedure Execute; override;
  public
    { Set as the very last statement of Execute. The host polls this instead of
      trusting a timeout alone: "PrepareDone has not returned yet" and "the node
      never became visible" are different faults with different advice, and only
      the flag can tell them apart. }
    Prepared: Integer;
    constructor Create(const Endpoint_: string);
  end;

  TZDB2SrvTick = procedure of object;

  { The commit timer. It needs a lifetime thread of its own: the prep thread is
    parked inside LF_PrepareDone for as long as the process runs and cannot tick,
    and holding a pooled TCompute worker for a lifetime would starve the pool.
    The blocking work is in the callback; this thread only decides when. }
  TZDB2SrvCommitThread = class(TThread)
  private
    FTick: TZDB2SrvTick;
    FEvery_MS: Integer;
    FStop: Boolean;
  protected
    procedure Execute; override;
  public
    constructor Create(const Tick_: TZDB2SrvTick; Every_MS_: Integer);
    procedure Request_Stop;
  end;

constructor TZDB2SrvPrepThread.Create(const Endpoint_: string);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  Prepared := 0;
  FEndpoint := Endpoint_;
end;

procedure TZDB2SrvPrepThread.Execute;
var
  addr: AnsiString;
begin
  { Order matters and is the one the LingoFuse examples use: reset, listen, then
    attach the client side, then hand control to PrepareDone. Skipping
    LF_ResetPrepare leaves the previous endpoint registered when a process
    prepares twice, and LingoFuse allows exactly one prepare per process.

    The address is passed as AnsiString because the import layer takes
    pansichar; handing it a PChar (UTF-16 here) would send the upper half of every
    character as part of the address. }
  addr := AnsiString(FEndpoint);
  LF_ResetPrepare();
  LF_PrepareService(PAnsiChar(addr), PAnsiChar(addr));
  LF_PrepareClient(PAnsiChar(addr), ZDB2SrvHost_Instance.FApp);
  LF_PrepareDone();
  { Published after the library call returns, never before: a reader that sees 1
    is entitled to assume the node is registered and the app handles are stable. }
  Exchange_Int(Prepared, 1);
end;

constructor TZDB2SrvCommitThread.Create(const Tick_: TZDB2SrvTick; Every_MS_: Integer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FTick := Tick_;
  FEvery_MS := Every_MS_;
  FStop := False;
end;

procedure TZDB2SrvCommitThread.Request_Stop;
begin
  FStop := True;
end;

procedure TZDB2SrvCommitThread.Execute;
var
  waited: Integer;
begin
  { Sliced sleep, so a stop request is honoured within a tenth of a second rather
    than after a whole interval: shutdown must not wait out the timer. }
  while not FStop do
    begin
      waited := 0;
      while (not FStop) and (waited < FEvery_MS) do
        begin
          Sleep(100);
          Inc(waited, 100);
        end;
      if FStop then
          Break;
      try
        FTick();
      except
        { A failed commit is counted by the callback; letting the exception out
          here would kill the timer and silently end durability. }
        on e: Exception do
            ;
      end;
    end;
end;

procedure ZDB2SrvHost_Call(Trigger: Pointer; Input, Output: TDataHnd___); cdecl;begin
  { A callback that raises would take down a LingoFuse worker thread and, with
    it, the server. Everything that can go wrong is turned into a shaped response
    inside Call, so the only job here is to not leak the exception. }
  try
    if ZDB2SrvHost_Instance <> nil then
        ZDB2SrvHost_Instance.Do_Call(Input, Output);
  except
    on E: Exception do
      begin
        if ZDB2SrvHost_Instance <> nil then
          begin
            ZDB2SrvHost_Instance.FLast_Error := E.ClassName + ': ' + E.Message;
            ZDB2SrvHost_Instance.Note_Error;
          end;
      end;
  end;
end;

constructor TZDB2SrvHost.Create;
begin
  inherited Create;
  FService := TZDB2SrvService.Create;
  FApp := nil;
  FLock := TCriticalSection.Create;
  FReady := False;
  FStopping := 0;
  FCalls := 0;
  FErrors := 0;
  FBytes_In := 0;
  FBytes_Out := 0;
  FBusy := 0;
  FMax_Busy := 0;
  FLast_Error := '';
  FStart_MS := GetTimeTick;
end;

destructor TZDB2SrvHost.Destroy;
begin
  Stop;
  DisposeObject(FService);
  FLock.Free;
  inherited Destroy;
end;

function Read_Handle_Bytes(Hnd: TDataHnd___): TBytes;
var
  n, k: Integer;
  p: PByte;
begin
  Result := nil;
  if Hnd = nil then
      exit;
  n := LF_GetSize(Hnd);
  if n <= 0 then
      exit;
  SetLength(Result, n);
  Move(LF_GetBuffer(Hnd)^, Result[0], n);
  { The handle is a string on the wire: drop every trailing NUL. The HTTP bridge
    appends one unconditionally, a Pascal client usually does not, and a JSON
    parser rejects the difference. Trimming here means neither client has to
    know. }
  k := n;
  while (k > 0) and (Result[k - 1] = 0) do
      Dec(k);
  if k <> n then
      SetLength(Result, k);
end;

procedure Write_Handle_Bytes(Hnd: TDataHnd___; const Data: TBytes);
var
  term: Byte;
begin
  if Hnd = nil then
      exit;
  if Length(Data) > 0 then
      LF_WriteBuffer(Hnd, @Data[0], Length(Data));
  { Exactly one terminator, so a reader that stops at NUL gets the whole document
    and a reader that uses the size gets one harmless trailing byte. }
  term := 0;
  LF_WriteBuffer(Hnd, @term, 1);
end;

{ The envelope a client receives when the transport itself failed, so that a
  server-side exception is never reported as a timeout or an empty body. }
function Fail_Envelope: TBytes;
var
  R: TZDB2SrvResponse;
begin
  R := TZDB2SrvResponse.Create;
  try
    R.Proto := ZDB2SrvProto;
    R.Fail(scInternal, 'the server failed while handling the request');
    Result := ZDB2Srv_Encode_Response(R);
  finally
    DisposeObject(R);
  end;
end;

procedure TZDB2SrvHost.Note_Error;
begin
  FLock.Enter;
  try
    Inc(FErrors);
  finally
    FLock.Leave;
  end;
end;

procedure TZDB2SrvHost.Note_Call(const Bytes_In: Integer);
var
  busy_now: Integer;
begin
  FLock.Enter;
  try
    Inc(FCalls);
    Inc(FBytes_In, Bytes_In);
    Inc(FBusy);
    busy_now := FBusy;
    if busy_now > FMax_Busy then
        FMax_Busy := busy_now;
  finally
    FLock.Leave;
  end;
end;

procedure TZDB2SrvHost.Note_Reply(const Bytes_Out: Integer);
begin
  FLock.Enter;
  try
    Inc(FBytes_Out, Bytes_Out);
    if FBusy > 0 then
        Dec(FBusy);
  finally
    FLock.Leave;
  end;
end;

procedure TZDB2SrvHost.Do_Call(const Input, Output: TDataHnd___);
var
  req, resp: TBytes;
begin
  req := Read_Handle_Bytes(Input);
  Note_Call(Length(req));
  try
    { No lock around this call, and that is the point of the whole design: the
      service serialises writes itself and lets reads run in parallel, so a mutex
      here would make every report queue behind every insert and destroy the one
      property the concurrency model exists for. }
    resp := FService.Call(req);
    Note_Reply(Length(resp));
    Write_Handle_Bytes(Output, resp);
  except
    on E: Exception do
      begin
        FLock.Enter;
        try
          FLast_Error := 'transport: ' + E.ClassName + ': ' + E.Message;
          Inc(FErrors);
          if FBusy > 0 then
              Dec(FBusy);
        finally
          FLock.Leave;
        end;
        { A failed call must still produce a shaped envelope, or the client sees
          an empty reply and cannot tell a server bug from a transport fault. }
        Write_Handle_Bytes(Output, Fail_Envelope);
      end;
  end;
end;

function TZDB2SrvHost.Prepare_And_Wait(const Timeout_MS: Integer; out Err: string): Boolean;
var
  waited: Integer;
  strikes: Integer;
  prep: TZDB2SrvPrepThread;
begin
  Result := False;
  Err := '';
  FPrepare_Consumed := True;
  FPrepare_Timed_Out := False;

  { LingoFuse's readiness wait is unbounded by default. Measured on this host: a
    prepare whose node never joins blocks inside LF_PrepareDone forever, and the
    process cannot be recovered afterwards because the library allows one
    prepare per process. A bounded connection wait turns that into a return, so
    the failure can be reported instead of hanging. The value must stay above the
    healthy path (~5 s here) with room for a loaded machine. }
  LF_SetOptionEx('Wait_Connection_Timeout', IntToStr(Timeout_MS));

  prep := TZDB2SrvPrepThread.Create(FEndpoint);
  FPrep := prep;
  prep.Start;

  { Readiness is polled rather than assumed: PrepareDone returns before the app
    is visible on the mesh (measured: ~5 s on this host for an ipc: endpoint),
    and a client that calls too early gets "app not found", which reads exactly
    like a broken server.

    "Visible once" is not the same as "reachable". Measured: a server printed
    READY the instant the name appeared, the very next call from another process
    came back with an empty answer, and the same call succeeded two seconds later
    - a client's first request was being dropped while the queue was still
    settling. So visibility has to hold for three consecutive polls before the
    endpoint is reported ready; the extra half second costs nothing and removes a
    startup race that looks like a data loss. }
  strikes := 0;
  waited := 0;
  while waited < Timeout_MS do
    begin
      if LF_CheckAppEx(Endpoint_App_Name) then
        begin
          Inc(strikes);
          if strikes >= 3 then
            begin
              Result := True;
              Break;
            end;
        end
      else
          strikes := 0;
      Sleep(250);
      Inc(waited, 250);
    end;

  { The two failures need different advice, so they must not share one message.
    "PrepareDone never returned" means the transport runtime itself is wedged -
    on Windows the usual cause is a stale shared-memory namespace left by a
    force-killed LingoFuse process. "It returned but the app is invisible" means
    the library accepted the prepare and the mesh still does not know us, which is
    an address or firewall question. }
  if not Result then
    begin
      FPrepare_Timed_Out := prep.Prepared = 0;
      if FPrepare_Timed_Out then
          Err := Format('LingoFuse did not finish preparing "%s" within %d ms; ' +
            'the transport runtime looks wedged. If an earlier LingoFuse ' +
            'process was force-killed, its shared-memory namespace is stale: ' +
            'with no LingoFuse process running, clear ' +
            '%%ProgramData%%\boost_interprocess and start again.',
            [FEndpoint, Timeout_MS])
      else
          Err := Format('the endpoint "%s" did not become reachable within %d ms ' +
            'although the transport finished preparing; check the address and ' +
            'that nothing else owns that name', [FEndpoint, Timeout_MS]);
    end;
end;

function TZDB2SrvHost.Start(const Dir_, Endpoint_: string; out Err: string): Boolean;
begin
  Result := False;
  Err := '';

  FEndpoint := Trim(Endpoint_);
  if FEndpoint = '' then
      FEndpoint := 'ipc:zdb2';

  { One prepare per process is a library rule, not our preference. A caller that
    ignored Prepare_Consumed and called again would hang inside LF_PrepareDone
    with no way back, so the refusal happens here with an explicit reason. }
  if FPrepare_Consumed then
    begin
      Err := 'this process already attempted a transport prepare; a LingoFuse ' +
        'process can only prepare once, so the process must be restarted ' +
        'instead of retried';
      exit;
    end;

  if not FService.Open(Dir_, Err) then
      exit;

  { The app name is what an HTTP client puts in the path: POST /zdb2/call. The
    API name is the single entry point, because the protocol already carries the
    method name inside the envelope - registering one LingoFuse API per ZDB2
    method would duplicate the catalogue in two places and let them drift. }
  FApp := LF_CreateApp(Endpoint_App_Name, 'ZDB2 database server');
  if FApp = nil then
    begin
      Err := 'LF_CreateApp failed';
      FService.Close;
      exit;
    end;
  if LF_RegisterCall(FApp, Endpoint_Api_Name, 'the only entry point', nil, ZDB2SrvHost_Call) = 0 then
    begin
      Err := 'LF_RegisterCall failed';
      LF_FreeApp(FApp);
      FApp := nil;
      FService.Close;
      exit;
    end;

  ZDB2SrvHost_Instance := Self;
  if not Prepare_And_Wait(30000, Err) then
    begin
      ZDB2SrvHost_Instance := nil;
      if FPrepare_Timed_Out then
        begin
          { The prep thread is still inside the transport library. Unregistering
            and freeing the app under a running prepare would corrupt library
            state that is shared with that thread, and there is no way to cancel
            a blocked cdecl call. The handles are therefore left alone on
            purpose: the caller is expected to exit the process, which is also
            the only way the library recovers. }
        end
      else
        begin
          LF_UnregisterEx(FApp, Endpoint_Api_Name);
          LF_FreeApp(FApp);
          FApp := nil;
          FService.Close;
        end;
      exit;
    end;

  FReady := True;
  FStart_MS := GetTimeTick;

  { Started after the endpoint is ready, so a commit cannot race the data layer
    opening, and skipped entirely when the operator asked for no timer. }
  if FCommit_Every_MS > 0 then
    begin
      FCommit := TZDB2SrvCommitThread.Create(Tick_Commit, FCommit_Every_MS);
      FCommit.Start;
    end;

  Result := True;
end;

procedure TZDB2SrvHost.Tick_Commit;
begin
  if FService <> nil then
      FService.Tick_Commit;
end;

procedure TZDB2SrvHost.Stop;
begin
  if Exchange_Int(FStopping, 1) <> 0 then
      exit;
  FReady := False;
  ZDB2SrvHost_Instance := nil;

  { The timer goes first: a commit running while the service closes would touch a
    data layer being torn down. }
  if FCommit <> nil then
    begin
      TZDB2SrvCommitThread(FCommit).Request_Stop;
      FCommit.WaitFor;
      FreeAndNil(FCommit);
    end;

  { One last commit, so a clean shutdown never loses rows that were written after
    the previous tick. This is the whole point of stopping a server properly: a
    hard kill can only promise the previous commit, this can promise everything. }
  if (FService <> nil) and FService.Opened then
      FService.Commit_On_Exit;

  { Order, learned the hard way in the transport probe: the first version of that
    probe simply fell off the end of the program and the DLL raised
    EAccessViolation inside its own teardown. Shutdown, then release the app. }
  if FApp <> nil then
    begin
      LF_UnregisterEx(FApp, Endpoint_Api_Name);
      LF_Shutdown();
      LF_FreeApp(FApp);
      FApp := nil;
    end;
  if FPrep <> nil then
    begin
      FPrep.WaitFor;
      FreeAndNil(FPrep);
    end;
  if FService.Opened then
      FService.Close;
end;

function TZDB2SrvHost.Status_Text: string;
var
  uptime: Int64;
  busy, maxbusy: Integer;
begin
  FLock.Enter;
  try
    busy := FBusy;
    maxbusy := FMax_Busy;
  finally
    FLock.Leave;
  end;
  uptime := GetTimeTick - FStart_MS;
  Result := Format('endpoint=%s ready=%s uptime_ms=%d calls=%d busy=%d max_busy=%d ' +
    'errors=%d bytes_in=%d bytes_out=%d last_error=%s',
    [FEndpoint, BoolToStr(FReady, True), uptime, FCalls, busy, maxbusy, FErrors,
    FBytes_In, FBytes_Out, FLast_Error]);
end;

end.

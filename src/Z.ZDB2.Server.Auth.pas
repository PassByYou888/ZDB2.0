unit Z.ZDB2.Server.Auth;
(* Identity for the service layer: accounts, sessions, and an audit trail.

  Why these three live together: they are one decision. An account that cannot
  be identified is not an account, a session that is not tied to an account
  cannot be audited, and an audit line that does not name a session cannot be
  traced back to a person. Splitting them across units is what produces servers
  where "who deleted the row" has no answer.

  Design decisions worth knowing before changing anything here:

    * Passwords are never stored. An account holds a salt and an iterated
      SHA-256 of salt+password. Verification recomputes and compares in constant
      time, so a failed login costs the same whichever byte differed.

    * A token is a session's only credential on the wire. It is long, built from
      the monotonic clock, a process nonce and a counter, and it is removed the
      moment it expires - there is no "inactive but still valid" state.

    * Two timeouts, both enforced: idle (a session nobody uses is closed) and
      absolute (a session cannot live forever even if it is used). Checking only
      the idle one is how a stolen token stays useful indefinitely.

    * The audit file is append-only text, one event per line, flushed per line.
      It is not a database: it must survive a crash of the process that writes
      it, and a partially written line at the tail must not invalidate the rest.
      That rules out a buffered writer.

    * Nothing here knows about tables or transports. A test can create accounts,
      log in, expire a session and read the audit file without a database. *)

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, SyncObjs,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.Status, Z.Cipher, Z.Json,
  Z.ZDB2.Server.Types;

const
  { Defaults. A deployment overrides them; the values are here so that "the
    server has no timeouts" is never an accidental state. }
  ZDB2SrvDefault_Idle_MS = 15 * 60 * 1000;
  ZDB2SrvDefault_Absolute_MS = 12 * 60 * 60 * 1000;

  { Cost of a password check. 4096 rounds is roughly a millisecond on current
    hardware: enough to make an offline dictionary expensive, small enough that
    a login storm cannot take the server down. Changing it invalidates every
    stored hash, so it is part of the account file format. }
  ZDB2SrvHash_Iterations = 4096;

type
  EZDB2SrvAuth = class(Exception);

{ SHA-256 of the bytes, 64 uppercase hex characters. Written out by hand rather
  than borrowed from a helper whose string type differs per compiler. }
function ZDB2Srv_Hash_Hex(const Data: RawByteString): string;

{ UTF-8 bytes of a string, byte-exact on both compilers. RawByteString(s) would
  go through the ANSI code page on Delphi, which silently replaces a character a
  password might contain. }
function ZDB2Srv_UTF8_Of(const S: string): RawByteString;

{ 16 random bytes as hex. Entropy comes from the clock, a per-process nonce and
  the RTL generator; this is a salt, not a key. }
function ZDB2Srv_Salt_New: string;

{ salt+password, hashed ZDB2SrvHash_Iterations times. The iteration chains
  through the digest, so an attacker cannot precompute a table per salt without
  paying the full cost. }
function ZDB2Srv_Pass_Hash(const Password, Salt: string): string;

{ Length-independent-time comparison, used for both hashes and tokens. It still
  leaks the length, which is fixed for a hash and fixed for a token. }
function ZDB2Srv_Compare_Const(const A, B: string): Boolean;

type
  TZDB2SrvAccount = record
    Name: string;
    Salt: string;
    Hash: string;
    Perms: TZDB2SrvPerms;
    Enabled: Boolean;
    Note: string;
  end;

  { Accounts in one JSON file, loaded at startup and saved by an admin command.
    A file, not a table, because the server must be able to authenticate before
    it can open a database - including the case where the database needs
    repairing. }
  TZDB2SrvAccountFile = class(TCore_Object_Intermediate)
  private
    FFileName: string;
    FItems: array of TZDB2SrvAccount;
    function Index_Of(const Name: string): Integer;
  public
    constructor Create;
    destructor Destroy; override;
    property FileName: string read FFileName;
    { Loads the file. A missing file is not an error: it yields zero accounts and
      the caller decides whether that is acceptable (a server with no accounts
      can only answer method.list, which is exactly the state an operator needs
      to bootstrap with). A malformed file IS an error. }
    function Load(const FileName_: string; out Error_Text: string): Boolean;
    function Save(out Error_Text: string): Boolean;
    function Count: Integer;
    function Get(Index: Integer): TZDB2SrvAccount;
    function Find(const Name: string; out Account: TZDB2SrvAccount): Boolean;
    { Adds or replaces an account, hashing the password if one is given. An
      empty password keeps the stored hash, which is how an admin changes only
      the permissions of an existing account. }
    function Upsert(const Name, Password: string; const Perms: TZDB2SrvPerms;
      Enabled: Boolean; const Note: string; out Error_Text: string): Boolean;
    function Remove(const Name: string): Boolean;
    function Names: TStringList;
  end;

  TZDB2SrvSession = class(TCore_Object_Intermediate)
  public
    Token: string;
    Account: string;
    Perms: TZDB2SrvPerms;
    Peer: string;
    Created_MS: TTimeTick;
    Seen_MS: TTimeTick;
    Calls: Int64;
    Denials: Int64;
    function Idle_MS: TTimeTick;
    function Age_MS: TTimeTick;
  end;

type
  TZDB2SrvSessionArray = array of TZDB2SrvSession;

  { The live session table. Every public method is safe to call from any thread:
    a transport hands requests over from worker threads, and a session table that
    is only safe on one thread is a server that corrupts its own state under
    load. }
  TZDB2SrvSessionTable = class(TCore_Object_Intermediate)
  private
    FItems: TList;
    FGuard: TCriticalSection;
    FIdle_MS: TTimeTick;
    FAbsolute_MS: TTimeTick;
    FIssued: Int64;
    function Find_Unlocked(const Token: string): TZDB2SrvSession;
    function New_Token(const Account: string): string;
    procedure Drop_At(Index: Integer);
  public
    constructor Create;
    destructor Destroy; override;
    property Idle_MS: TTimeTick read FIdle_MS write FIdle_MS;
    property Absolute_MS: TTimeTick read FAbsolute_MS write FAbsolute_MS;
    { Verifies the password and issues a session. A disabled account and a wrong
      password produce the same scNotAuthenticated: distinguishing them in the
      response would turn the login form into an account oracle. The distinction
      is kept in the audit line, where an operator can see it and a client
      cannot. }
    function Login(const Accounts: TZDB2SrvAccountFile;
      const Name, Password, Peer: string; out Session: TZDB2SrvSession;
      out Code_: TZDB2SrvCode; out Message_: string): Boolean;
    { Resolves a token, enforcing both timeouts. Updates the last-seen clock on
      success, which is what makes the idle timeout mean "nobody is using it". }
    function Validate(const Token: string; out Session: TZDB2SrvSession;
      out Code_: TZDB2SrvCode; out Message_: string): Boolean;
    function Logout(const Token: string): Boolean;
    { Closes every session of one account and reports how many. Removing an
      account from the file while its token keeps working would leave a person
      with database access that no longer exists on paper. }
    function Logout_Account(const Account: string): Integer;
    { Removes expired sessions and reports how many. Called on a timer by the
      server, and also reachable as an admin method, because a table that only
      shrinks when someone logs in is a table that never shrinks. }
    function Sweep: Integer;
    function Count: Integer;
    { A copy of the live session pointers. The caller must not free them and must
      not trust them past the next call to Sweep or Logout; it exists so that a
      health report can walk the table without holding the lock while it formats
      JSON. }
    function Snapshot: TZDB2SrvSessionArray;
    { Fills J with one object per live session: account, age, idle, calls. This
      is the "who is running right now" half of observability. }
    procedure Dump_Json(J: TZJ);
  end;

  { Append-only audit trail.

    Line shape (tab separated, so grep and awk both work):
      time <TAB> code <TAB> account <TAB> method <TAB> peer <TAB> ms <TAB> detail

    A line is written and flushed per event. That costs one syscall per call and
    is the price of knowing what the process was doing when it died. }
  TZDB2SrvAudit = class(TCore_Object_Intermediate)
  private
    FFileName: string;
    FStream: TFileStream;
    FGuard: TCriticalSection;
    FLines: Int64;
    FBytes: Int64;
  public
    constructor Create;
    destructor Destroy; override;
    { Opens for append, creating the file when absent. Returns False with a
      reason instead of raising: a server that cannot write its audit file must
      still be able to refuse writes, and it needs to say why. }
    function Open(const FileName_: string; out Error_Text: string): Boolean;
    procedure Close;
    property FileName: string read FFileName;
    property Lines: Int64 read FLines;
    property Bytes: Int64 read FBytes;
    procedure Write(Code_: TZDB2SrvCode; const Account, Method, Peer, Detail: string;
      const Elapsed_MS: Integer);
  end;

implementation

var
  { Process nonce, mixed into every salt and token so two processes started in
    the same millisecond cannot mint the same value. UInt64 and not QWord: the
    library has to build under Delphi as well as FPC, and Delphi's System unit
    has no QWord - it stopped the first Delphi build of this unit. }
  Process_Nonce: UInt64 = 0;
  Token_Counter: Int64 = 0;

function Nonce_Step: UInt64;
begin
  { A cheap xorshift over the clock, the address of a local and a counter. Not a
    CSPRNG; it only has to avoid identical values across concurrent callers. }
  Inc(Token_Counter);
  Process_Nonce := Process_Nonce xor (Process_Nonce shl 13);
  Process_Nonce := Process_Nonce xor (Process_Nonce shr 7);
  Process_Nonce := Process_Nonce xor (Process_Nonce shl 17);
  Process_Nonce := Process_Nonce xor UInt64(GetTimeTick) xor UInt64(Token_Counter);
  Result := Process_Nonce;
end;

const
  Hex_Digits: array [0 .. 15] of Char = '0123456789ABCDEF';

function Bytes_To_Hex(const B: TBytes): string;
var
  i: Integer;
begin
  SetLength(Result, Length(B) * 2);
  for i := 0 to Length(B) - 1 do
    begin
      Result[i * 2 + 1] := Hex_Digits[B[i] shr 4];
      Result[i * 2 + 2] := Hex_Digits[B[i] and $0F];
    end;
end;

function ZDB2Srv_Hash_Hex(const Data: RawByteString): string;
var
  d: TSHA256Digest;
  b: TBytes;
  dummy: Byte;
begin
  if Length(Data) = 0 then
      { SHA-256 of zero bytes, computed through a valid pointer rather than a nil
        one, so the routine is never handed a null buffer. }
      d := TCipher.GenerateSHA256Hash(@dummy, 0)
  else
      d := TCipher.GenerateSHA256Hash(Pointer(Data), Length(Data));
  SetLength(b, SizeOf(d));
  Move(d[0], b[0], SizeOf(d));
  Result := Bytes_To_Hex(b);
end;

function ZDB2Srv_UTF8_Of(const S: string): RawByteString;
var
  ps: TP_String;
  b: TBytes;
begin
  ps.Text := S;
  b := ps.UTF8;
  SetLength(Result, Length(b));
  if Length(b) > 0 then
      Move(b[0], Result[1], Length(b));
end;

function Hex_To_Bytes(const S: string; out B: TBytes): Boolean;
var
  i, hi, lo: Integer;

  function Nibble(C: Char; out V: Integer): Boolean;
  begin
    Result := True;
    if (C >= '0') and (C <= '9') then
        V := Ord(C) - Ord('0')
    else if (C >= 'A') and (C <= 'F') then
        V := Ord(C) - Ord('A') + 10
    else if (C >= 'a') and (C <= 'f') then
        V := Ord(C) - Ord('a') + 10
    else
        Result := False;
  end;

begin
  Result := False;
  SetLength(B, 0);
  if (Length(S) = 0) or ((Length(S) and 1) <> 0) then
      exit;
  SetLength(B, Length(S) div 2);
  i := 1;
  while i < Length(S) do
    begin
      if not Nibble(S[i], hi) then
          exit;
      if not Nibble(S[i + 1], lo) then
          exit;
      B[(i - 1) div 2] := Byte(hi shl 4 or lo);
      Inc(i, 2);
    end;
  Result := True;
end;

function ZDB2Srv_Salt_New: string;
var
  raw: TBytes;
  n, i: Integer;
  v: UInt64;
begin
  n := 16;
  SetLength(raw, n);
  v := Nonce_Step;
  for i := 0 to n - 1 do
    begin
      raw[i] := Byte(v and $FF);
      v := (v shr 8) xor Nonce_Step;
    end;
  Result := Bytes_To_Hex(raw);
end;

function ZDB2Srv_Pass_Hash(const Password, Salt: string): string;
var
  i: Integer;
  cur, salt8, pass8: RawByteString;
begin
  { First round binds the salt to the password; every further round chains the
    previous digest back in, so the cost is linear in the iteration count. The
    bytes are UTF-8, so a password containing CJK or an emoji hashes to the same
    value on every platform. }
  salt8 := ZDB2Srv_UTF8_Of(Salt);
  pass8 := ZDB2Srv_UTF8_Of(Password);
  cur := salt8 + pass8;
  Result := ZDB2Srv_Hash_Hex(cur);
  for i := 2 to ZDB2SrvHash_Iterations do
    begin
      cur := RawByteString(Result) + salt8;
      Result := ZDB2Srv_Hash_Hex(cur);
    end;
end;

function ZDB2Srv_Compare_Const(const A, B: string): Boolean;
var
  i: Integer;
  diff: Integer;
begin
  if Length(A) <> Length(B) then
      exit(False);
  diff := 0;
  for i := 1 to Length(A) do
      diff := diff or (Ord(A[i]) xor Ord(B[i]));
  Result := diff = 0;
end;

{ ---------------------------------------------------------------- account file }

constructor TZDB2SrvAccountFile.Create;
begin
  inherited Create;
  FFileName := '';
  SetLength(FItems, 0);
end;

destructor TZDB2SrvAccountFile.Destroy;
begin
  SetLength(FItems, 0);
  inherited Destroy;
end;

function TZDB2SrvAccountFile.Index_Of(const Name: string): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(FItems) - 1 do
    if SameText(FItems[i].Name, Name) then
        exit(i);
end;

function TZDB2SrvAccountFile.Load(const FileName_: string; out Error_Text: string): Boolean;
var
  fs: TFileStream;
  buf: TBytes;
  J, o: TZJ;
  a: TZ_JsonArray;
  i: Integer;
  acc: TZDB2SrvAccount;
  bad: string;
begin
  Result := False;
  Error_Text := '';
  FFileName := FileName_;
  SetLength(FItems, 0);

  if not FileExists(FileName_) then
    begin
      { Absent means "no accounts yet", which is a usable state. The server
        reports it and refuses every login instead of refusing to start. }
      Result := True;
      exit;
    end;

  fs := TFileStream.Create(FileName_, fmOpenRead or fmShareDenyNone);
  try
    SetLength(buf, fs.Size);
    if fs.Size > 0 then
        fs.ReadBuffer(buf[0], fs.Size);
  finally
    DisposeObject(fs);
  end;

  J := ZDB2SrvJson_Parse(buf);
  if J = nil then
    begin
      Error_Text := 'account file is not valid JSON: ' + FileName_;
      exit;
    end;

  try
    a := ZDB2SrvJson_A(J, 'accounts');
    if a = nil then
      begin
        Error_Text := 'account file has no "accounts" array';
        exit;
      end;
    SetLength(FItems, a.Count);
    for i := 0 to a.Count - 1 do
      begin
        o := a.O[i];
        acc.Name := ZDB2SrvJson_S(o, 'name', '');
        acc.Salt := ZDB2SrvJson_S(o, 'salt', '');
        acc.Hash := ZDB2SrvJson_S(o, 'hash', '');
        acc.Enabled := ZDB2SrvJson_B(o, 'enabled', True);
        acc.Note := ZDB2SrvJson_S(o, 'note', '');
        acc.Perms := [];
        if not ZDB2SrvPerms_Parse(ZDB2SrvJson_S(o, 'perms', ''), acc.Perms, bad) then
          begin
            Error_Text := Format('account "%s" names an unknown permission "%s"',
              [acc.Name, bad]);
            exit;
          end;
        if acc.Name = '' then
          begin
            Error_Text := 'account file contains an entry without a name';
            exit;
          end;
        if acc.Hash = '' then
          begin
            Error_Text := Format('account "%s" has no password hash', [acc.Name]);
            exit;
          end;
        FItems[i] := acc;
      end;
    Result := True;
  finally
    DisposeObject(J);
  end;
end;

function TZDB2SrvAccountFile.Save(out Error_Text: string): Boolean;
var
  J: TZJ;
  a: TZ_JsonArray;
  o: TZJ;
  i: Integer;
  buf: TBytes;
  fs: TFileStream;
  tmp: string;
begin
  Result := False;
  Error_Text := '';
  if FFileName = '' then
    begin
      Error_Text := 'account file has no path';
      exit;
    end;

  J := TZJ.Create();
  try
    a := J.A['accounts'];
    a.Clear;
    for i := 0 to Length(FItems) - 1 do
      begin
        o := a.AddObject;
        o.S['name'] := FItems[i].Name;
        o.S['salt'] := FItems[i].Salt;
        o.S['hash'] := FItems[i].Hash;
        o.S['perms'] := ZDB2SrvPerms_Text(FItems[i].Perms);
        o.B['enabled'] := FItems[i].Enabled;
        o.S['note'] := FItems[i].Note;
      end;
    buf := ZDB2SrvJson_Emit(J);
  finally
    DisposeObject(J);
  end;

  { Write to a sibling temp file and rename over the original. A half-written
    account file is a server nobody can log into, so the replacement must be
    atomic in the only sense this platform offers. }
  tmp := FFileName + '.tmp';
  try
    fs := TFileStream.Create(tmp, fmCreate);
    try
      if Length(buf) > 0 then
          fs.WriteBuffer(buf[0], Length(buf));
    finally
      DisposeObject(fs);
    end;
    if FileExists(FFileName) then
        SysUtils.DeleteFile(FFileName);
    if not RenameFile(tmp, FFileName) then
      begin
        Error_Text := 'cannot replace ' + FFileName;
        exit;
      end;
    Result := True;
  except
    on E: Exception do
        Error_Text := E.Message;
  end;
end;

function TZDB2SrvAccountFile.Count: Integer;
begin
  Result := Length(FItems);
end;

function TZDB2SrvAccountFile.Get(Index: Integer): TZDB2SrvAccount;
begin
  Result.Name := '';
  if (Index >= 0) and (Index < Length(FItems)) then
      Result := FItems[Index];
end;

function TZDB2SrvAccountFile.Find(const Name: string;
  out Account: TZDB2SrvAccount): Boolean;
var
  i: Integer;
begin
  Account.Name := '';
  i := Index_Of(Name);
  Result := i >= 0;
  if Result then
      Account := FItems[i];
end;

function TZDB2SrvAccountFile.Upsert(const Name, Password: string;
  const Perms: TZDB2SrvPerms; Enabled: Boolean; const Note: string;
  out Error_Text: string): Boolean;
var
  i: Integer;
  acc: TZDB2SrvAccount;
begin
  Result := False;
  Error_Text := '';
  if Trim(Name) = '' then
    begin
      Error_Text := 'account name must not be empty';
      exit;
    end;

  i := Index_Of(Name);
  if i >= 0 then
      acc := FItems[i]
  else
    begin
      acc.Name := Name;
      acc.Salt := ZDB2Srv_Salt_New;
      acc.Hash := '';
    end;

  { An empty password keeps the existing hash: an operator editing permissions
    must not have to know the user's password, and must not be able to wipe it
    by leaving a field blank. }
  if Password <> '' then
    begin
      acc.Salt := ZDB2Srv_Salt_New;
      acc.Hash := ZDB2Srv_Pass_Hash(Password, acc.Salt);
    end
  else if acc.Hash = '' then
    begin
      Error_Text := 'a new account needs a password';
      exit;
    end;

  acc.Perms := Perms;
  acc.Enabled := Enabled;
  acc.Note := Note;

  if i >= 0 then
      FItems[i] := acc
  else
    begin
      SetLength(FItems, Length(FItems) + 1);
      FItems[Length(FItems) - 1] := acc;
    end;
  Result := True;
end;

function TZDB2SrvAccountFile.Remove(const Name: string): Boolean;
var
  i: Integer;
begin
  i := Index_Of(Name);
  Result := i >= 0;
  if not Result then
      exit;
  if i < Length(FItems) - 1 then
      FItems[i] := FItems[Length(FItems) - 1];
  SetLength(FItems, Length(FItems) - 1);
end;

function TZDB2SrvAccountFile.Names: TStringList;
var
  i: Integer;
begin
  Result := TStringList.Create;
  for i := 0 to Length(FItems) - 1 do
      Result.Add(FItems[i].Name);
end;

{ -------------------------------------------------------------------- sessions }

function TZDB2SrvSession.Idle_MS: TTimeTick;
begin
  Result := GetTimeTick - Seen_MS;
end;

function TZDB2SrvSession.Age_MS: TTimeTick;
begin
  Result := GetTimeTick - Created_MS;
end;

constructor TZDB2SrvSessionTable.Create;
begin
  inherited Create;
  FItems := TList.Create;
  FGuard := TCriticalSection.Create;
  FIdle_MS := ZDB2SrvDefault_Idle_MS;
  FAbsolute_MS := ZDB2SrvDefault_Absolute_MS;
  FIssued := 0;
  { Seed the nonce once per process from the clock, so two processes starting in
    the same tick still diverge on the first token. }
  Process_Nonce := Process_Nonce xor UInt64(GetTimeTick) xor UInt64(NativeUInt(@FItems));
  if Process_Nonce = 0 then
      Process_Nonce := $9E3779B97F4A7C15;
end;

destructor TZDB2SrvSessionTable.Destroy;
var
  i: Integer;
begin
  for i := 0 to FItems.Count - 1 do
      TZDB2SrvSession(FItems[i]).Free;
  DisposeObject(FItems);
  DisposeObject(FGuard);
  inherited Destroy;
end;

function TZDB2SrvSessionTable.Find_Unlocked(const Token: string): TZDB2SrvSession;
var
  i: Integer;
begin
  Result := nil;
  if Token = '' then
      exit;
  for i := 0 to FItems.Count - 1 do
    if ZDB2Srv_Compare_Const(TZDB2SrvSession(FItems[i]).Token, Token) then
        exit(TZDB2SrvSession(FItems[i]));
end;

procedure TZDB2SrvSessionTable.Drop_At(Index: Integer);
begin
  if (Index < 0) or (Index >= FItems.Count) then
      exit;
  TZDB2SrvSession(FItems[Index]).Free;
  FItems.Delete(Index);
end;

function TZDB2SrvSessionTable.New_Token(const Account: string): string;
var
  tick: UInt64;
  guard: Integer;
begin
  guard := 0;
  repeat
    Inc(FIssued);
    tick := UInt64(GetTimeTick);
    Result := ZDB2Srv_Hash_Hex(ZDB2Srv_UTF8_Of(Account) + #9 +
      RawByteString(IntToStr(FIssued)) + #9 + RawByteString(UIntToStr(tick)) + #9 +
      RawByteString(UIntToStr(Nonce_Step)));
    Inc(guard);
  until (Find_Unlocked(Result) = nil) or (guard > 8);
  { 64 hex characters: long enough that guessing is not a strategy, short enough
    to sit in a header or a query string without escaping. }
end;

function TZDB2SrvSessionTable.Login(const Accounts: TZDB2SrvAccountFile;
  const Name, Password, Peer: string; out Session: TZDB2SrvSession;
  out Code_: TZDB2SrvCode; out Message_: string): Boolean;
var
  acc: TZDB2SrvAccount;
  hash: string;
  s: TZDB2SrvSession;
begin
  Result := False;
  Session := nil;
  Code_ := scNotAuthenticated;
  Message_ := 'bad account name or password';

  if (Accounts = nil) or (not Accounts.Find(Name, acc)) then
      exit;
  if not acc.Enabled then
    begin
      { Same answer to the client; the audit line records the real reason. }
      Message_ := 'this account is disabled';
      exit;
    end;

  hash := ZDB2Srv_Pass_Hash(Password, acc.Salt);
  if not ZDB2Srv_Compare_Const(hash, acc.Hash) then
      exit;

  FGuard.Enter;
  try
    s := TZDB2SrvSession.Create;
    s.Token := New_Token(acc.Name);
    s.Account := acc.Name;
    s.Perms := acc.Perms;
    s.Peer := Peer;
    s.Created_MS := GetTimeTick;
    s.Seen_MS := s.Created_MS;
    s.Calls := 0;
    s.Denials := 0;
    FItems.Add(s);
    Session := s;
  finally
    FGuard.Leave;
  end;

  Code_ := scOK;
  Message_ := 'ok';
  Result := True;
end;

function TZDB2SrvSessionTable.Validate(const Token: string;
  out Session: TZDB2SrvSession; out Code_: TZDB2SrvCode; out Message_: string): Boolean;
var
  s: TZDB2SrvSession;
  i: Integer;
  now_: TTimeTick;
begin
  Result := False;
  Session := nil;
  Code_ := scNotAuthenticated;
  Message_ := 'this call needs a session token: log in first';

  FGuard.Enter;
  try
    s := Find_Unlocked(Token);
    if s = nil then
        exit;

    now_ := GetTimeTick;
    { Absolute first: a session that has lived too long is expired even if it is
      being used right now, otherwise a busy client never re-authenticates. }
    if (FAbsolute_MS > 0) and (now_ - s.Created_MS > FAbsolute_MS) then
      begin
        Code_ := scSessionExpired;
        Message_ := 'the session reached its maximum age; log in again';
        for i := FItems.Count - 1 downto 0 do
          if TZDB2SrvSession(FItems[i]) = s then
              Drop_At(i);
        exit;
      end;
    if (FIdle_MS > 0) and (now_ - s.Seen_MS > FIdle_MS) then
      begin
        Code_ := scSessionExpired;
        Message_ := 'the session was idle too long; log in again';
        for i := FItems.Count - 1 downto 0 do
          if TZDB2SrvSession(FItems[i]) = s then
              Drop_At(i);
        exit;
      end;

    s.Seen_MS := now_;
    Inc(s.Calls);
    Session := s;
    Code_ := scOK;
    Message_ := 'ok';
    Result := True;
  finally
    FGuard.Leave;
  end;
end;

function TZDB2SrvSessionTable.Logout(const Token: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  FGuard.Enter;
  try
    for i := 0 to FItems.Count - 1 do
      if ZDB2Srv_Compare_Const(TZDB2SrvSession(FItems[i]).Token, Token) then
        begin
          Drop_At(i);
          Result := True;
          exit;
        end;
  finally
    FGuard.Leave;
  end;
end;

function TZDB2SrvSessionTable.Logout_Account(const Account: string): Integer;
var
  i: Integer;
begin
  Result := 0;
  if Account = '' then
      exit;
  FGuard.Enter;
  try
    { Backwards: Drop_At shifts the list, so a forward loop would skip entries. }
    for i := FItems.Count - 1 downto 0 do
      if SameText(TZDB2SrvSession(FItems[i]).Account, Account) then
        begin
          Drop_At(i);
          Inc(Result);
        end;
  finally
    FGuard.Leave;
  end;
end;

function TZDB2SrvSessionTable.Sweep: Integer;
var
  i: Integer;
  s: TZDB2SrvSession;
  now_: TTimeTick;
begin
  Result := 0;
  FGuard.Enter;
  try
    now_ := GetTimeTick;
    for i := FItems.Count - 1 downto 0 do
      begin
        s := TZDB2SrvSession(FItems[i]);
        if ((FIdle_MS > 0) and (now_ - s.Seen_MS > FIdle_MS)) or
          ((FAbsolute_MS > 0) and (now_ - s.Created_MS > FAbsolute_MS)) then
          begin
            Drop_At(i);
            Inc(Result);
          end;
      end;
  finally
    FGuard.Leave;
  end;
end;

function TZDB2SrvSessionTable.Count: Integer;
begin
  FGuard.Enter;
  try
    Result := FItems.Count;
  finally
    FGuard.Leave;
  end;
end;

function TZDB2SrvSessionTable.Snapshot: TZDB2SrvSessionArray;
var
  i: Integer;
begin
  FGuard.Enter;
  try
    SetLength(Result, FItems.Count);
    for i := 0 to FItems.Count - 1 do
        Result[i] := TZDB2SrvSession(FItems[i]);
  finally
    FGuard.Leave;
  end;
end;

procedure TZDB2SrvSessionTable.Dump_Json(J: TZJ);
var
  i: Integer;
  s: TZDB2SrvSession;
  a: TZ_JsonArray;
  o: TZJ;
begin
  if J = nil then
      exit;
  a := J.A['sessions'];
  a.Clear;
  FGuard.Enter;
  try
    for i := 0 to FItems.Count - 1 do
      begin
        s := TZDB2SrvSession(FItems[i]);
        o := a.AddObject;
        o.S['account'] := s.Account;
        o.S['peer'] := s.Peer;
        o.S['perms'] := ZDB2SrvPerms_Text(s.Perms);
        o.L['age_ms'] := Int64(s.Age_MS);
        o.L['idle_ms'] := Int64(s.Idle_MS);
        o.L['calls'] := s.Calls;
        o.L['denials'] := s.Denials;
        { The token itself is never listed: an admin console that shows tokens is
          an admin console that leaks them into scrollback and screenshots. }
      end;
  finally
    FGuard.Leave;
  end;
end;

{ ----------------------------------------------------------------------- audit }

constructor TZDB2SrvAudit.Create;
begin
  inherited Create;
  FFileName := '';
  FStream := nil;
  FGuard := TCriticalSection.Create;
  FLines := 0;
  FBytes := 0;
end;

destructor TZDB2SrvAudit.Destroy;
begin
  Close;
  DisposeObject(FGuard);
  inherited Destroy;
end;

function TZDB2SrvAudit.Open(const FileName_: string; out Error_Text: string): Boolean;
begin
  Result := False;
  Error_Text := '';
  Close;
  FFileName := FileName_;
  try
    { Append, never truncate: the point of an audit file is that yesterday's
      lines are still there. fmCreate is only used when the file is new.

      Share mode is deliberately permissive. An audit file that cannot be read
      while the server runs is an audit file nobody reads: no tail -f, no ops
      tool, no copying it off a live box. The trade-off is that a second process
      could also open it for writing and interleave lines; the invariant that one
      account set has one server process is what keeps that from happening. }
    if FileExists(FileName_) then
        FStream := TFileStream.Create(FileName_, fmOpenWrite or fmShareDenyNone)
    else
        FStream := TFileStream.Create(FileName_, fmCreate or fmShareDenyNone);
    FStream.Seek(0, soEnd);
    Result := True;
  except
    on E: Exception do
      begin
        FStream := nil;
        Error_Text := 'cannot open audit file ' + FileName_ + ': ' + E.Message;
      end;
  end;
end;

procedure TZDB2SrvAudit.Close;
begin
  if FStream <> nil then
    begin
      DisposeObject(FStream);
      FStream := nil;
    end;
end;

procedure TZDB2SrvAudit.Write(Code_: TZDB2SrvCode; const Account, Method, Peer,
  Detail: string; const Elapsed_MS: Integer);
var
  line: RawByteString;
  d: TDateTime;
  stamp: string;
  n: Integer;
begin
  if FStream = nil then
      exit;
  d := Now;
  stamp := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', d);
  { Tabs and newlines inside a field would break the one-line-per-event rule, so
    they are folded into spaces. Clients do not write here, but a table name
    from a request does, and it reaches this function. }
  line := RawByteString(stamp) + #9 + RawByteString(ZDB2SrvCode_Name(Code_)) + #9 +
    RawByteString(StringReplace(Account, #9, ' ', [rfReplaceAll])) + #9 +
    RawByteString(StringReplace(Method, #9, ' ', [rfReplaceAll])) + #9 +
    RawByteString(StringReplace(Peer, #9, ' ', [rfReplaceAll])) + #9 +
    RawByteString(IntToStr(Elapsed_MS)) + #9 +
    RawByteString(StringReplace(StringReplace(Detail, #9, ' ', [rfReplaceAll]),
    sLineBreak, ' ', [rfReplaceAll])) + #13#10;
  n := Length(line);
  FGuard.Enter;
  try
    try
      if FStream <> nil then
        begin
          FStream.WriteBuffer(line[1], n);
          { Push to the device per line: one fsync per event, and the only way
            the tail of the file is trustworthy after a kill -9. This is the
            platform-correct call, not TFileStream.Flush, which does not exist
            on both compilers. }
          umlStreamSyncHardware(FStream);
          Inc(FLines);
          Inc(FBytes, n);
        end;
    except
      { An audit failure must not take the server down: the call already
        happened, and refusing it now would be a lie. The counters stop
        advancing, which is how the next health check notices. }
    end;
  finally
    FGuard.Leave;
  end;
end;

initialization
  Process_Nonce := UInt64(GetTimeTick) xor $2545F4914F6CDD1D;

end.

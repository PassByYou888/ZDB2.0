unit Z.ZDB2.Tier;

{ The middle tier, as a library object instead of a copy per project.

  Every three-tier application in this tree used to open-code the same four
  things: where accounts live and how a password is hashed, how a session token
  is issued and expired, who may call which method, and where the audit line
  goes. The result was five slightly different answers and a bug fixed in one
  copy only. This unit is that layer, once:

    * accounts      - accounts.json next to the book, salted hash, atomic save
    * sessions      - random tokens with an idle and an absolute timeout
    * authorisation - a method registry that stores the required permission bits
                      as data, plus the one function that compares them
    * audit         - one tab separated line per call, flushed as it is written

  What deliberately does NOT live here: business rules. "A clerk may post a
  document but may not edit a bill of materials" is a property of the business,
  not of identity, and a library that tried to hold it would become the next
  thing every project overrides. The application registers its methods with the
  permission bits it wants and the library only answers the mechanical question.

  One instance serves one book folder inside one process. The server
  (Z.ZDB2.Server.Service) owns its own instance; a legacy program that only
  needs the tier can own one too, which is exactly how the PSS server dropped
  its private copy. }

{$IFDEF FPC}
  {$mode delphi}{$H+}
{$ENDIF}

interface

uses
  SysUtils, Classes, SyncObjs,
  Z.Core, Z.Json,
  Z.ZDB2.Server.Types, Z.ZDB2.Server.Auth, Z.ZDB2.Server.Catalog;

const
  Tier_Accounts_File = 'accounts.json';
  Tier_Audit_File = 'audit.log';

type
  TZDB2Tier = class(TCore_Object_Intermediate)
  private
    FDir: string;
    FAccounts: TZDB2SrvAccountFile;
    FSessions: TZDB2SrvSessionTable;
    FAudit: TZDB2SrvAudit;
    FRegistry: TZDB2MethodRegistry;
    FOpened: Boolean;
    FOpen_Error: string;
  public
    { Dir_ is the book folder, the same one the tables live in: a backup of the
      folder is then a backup of the users and the audit trail as well, which is
      the only arrangement an operator can reason about. }
    constructor Create(const Dir_: string);
    destructor Destroy; override;

    { Loads the account file (creating an empty one when the folder is new) and
      opens the audit log for append. Safe to call once; a second call returns
      the first result instead of reopening the file under a live session. }
    function Open(out Err: string): Boolean;

    { Creates the first administrator when the book has no accounts at all.
      Returns True when it created one, False when accounts already exist - the
      caller prints "already provisioned" and moves on. This is the migration
      entry point: a fresh book needs exactly one account before anything else
      can log in. }
    function Bootstrap(const Admin_Name, Admin_Password: string;
      out Created: Boolean; out Err: string): Boolean;

    property Dir: string read FDir;
    property Accounts: TZDB2SrvAccountFile read FAccounts;
    property Sessions: TZDB2SrvSessionTable read FSessions;
    property Registry: TZDB2MethodRegistry read FRegistry;
    property Audit_Log: TZDB2SrvAudit read FAudit;
    property Opened: Boolean read FOpened;

    { Identity ---------------------------------------------------------- }

    { Verifies and issues a session. A wrong password and a disabled account
      both answer scNotAuthenticated; the difference goes to the audit line. }
    function Login(const Name, Password, Peer: string; out Token: string;
      out Perms: TZDB2SrvPerms; out Code_: TZDB2SrvCode;
      out Message_: string): Boolean;

    function Logout(const Token: string): Boolean;

    { Resolves a token to its account and permissions, enforcing both timeouts. }
    function Session_Of(const Token: string; out Account: string;
      out Perms: TZDB2SrvPerms; out Code_: TZDB2SrvCode;
      out Message_: string): Boolean;

    { Authorisation ----------------------------------------------------- }

    { Registers one method with the permission bits it needs. Called by the host
      program at start-up, which is what makes "what may be called" data rather
      than a chain of ifs. Re-registering the same name replaces nothing: the
      registry raises, and a host that registers twice has a bug worth seeing. }
    procedure Register(const Name: string; const Perms: TZDB2SrvPerms;
      const Summary: string; Read_Only_: Boolean);

    { The single decision point. False with scNotAuthenticated for an unknown or
      expired token, scUnknownMethod for a name nobody registered, and
      scPermissionDenied naming the missing bit otherwise. }
    function Allowed(const Token, Method: string; out Code_: TZDB2SrvCode;
      out Message_: string): Boolean;

    { Audit ------------------------------------------------------------- }

    { Writes one line. Called after every method, success or refusal, because
      the refusals are the interesting half. Never raises: an audit write that
      takes the server down is worse than a missing line, and the failure is
      returned so a caller can count it. }
    function Audit(const Token, Method, Peer, Detail: string;
      Code_: TZDB2SrvCode; Elapsed_MS: Integer; out Err: string): Boolean;

    { The same line, for a caller that has already resolved the account - which
      is what a host with its own dispatcher does, and what a migration needs:
      the old code carried the user name, not the token, and rebuilding the token
      lookup just to log a line would add a failure mode to the audit path. }
    function Audit_As(const Account, Method, Peer, Detail: string;
      Code_: TZDB2SrvCode; Elapsed_MS: Integer; out Err: string): Boolean;
  end;

implementation

constructor TZDB2Tier.Create(const Dir_: string);
begin
  inherited Create;
  FDir := IncludeTrailingPathDelimiter(Dir_);
  FAccounts := TZDB2SrvAccountFile.Create;
  FSessions := TZDB2SrvSessionTable.Create;
  FAudit := TZDB2SrvAudit.Create;
  FRegistry := TZDB2MethodRegistry.Create;
  FOpened := False;
  FOpen_Error := '';
end;

destructor TZDB2Tier.Destroy;
begin
  { Audit first: closing the account file while a line is in flight would lose
    the record of the call that closed it. }
  FAudit.Close;
  FreeAndNil(FRegistry);
  FreeAndNil(FAudit);
  FreeAndNil(FSessions);
  FreeAndNil(FAccounts);
  inherited Destroy;
end;

function TZDB2Tier.Open(out Err: string): Boolean;
var
  acc_file: string;
begin
  Err := '';
  if FOpened then
    begin
      Err := FOpen_Error;
      exit(FOpened);
    end;

  acc_file := FDir + Tier_Accounts_File;
  { Load tolerates a missing file and answers True with an empty list: a new
    book must be able to start before anybody has ever logged in. }
  if not FAccounts.Load(acc_file, Err) then
    begin
      FOpen_Error := Err;
      exit(False);
    end;

  if not FAudit.Open(FDir + Tier_Audit_File, Err) then
    begin
      FOpen_Error := Err;
      exit(False);
    end;

  FOpened := True;
  Result := True;
end;

function TZDB2Tier.Bootstrap(const Admin_Name, Admin_Password: string;
  out Created: Boolean; out Err: string): Boolean;
var
  perms: TZDB2SrvPerms;
begin
  Result := False;
  Created := False;
  Err := '';
  if not FOpened then
    if not Open(Err) then
        exit;

  if FAccounts.Count > 0 then
    begin
      Result := True;
      exit;
    end;

  if Trim(Admin_Name) = '' then
    begin
      Err := 'an initial account needs a name';
      exit;
    end;
  if Length(Admin_Password) < 6 then
    begin
      { Six characters is not a security policy, it is a stop against the empty
        password that a demo always ends up shipping. }
      Err := 'the initial password must be at least 6 characters';
      exit;
    end;

  perms := [pvConnect, pvRead, pvWrite, pvSchema, pvSql, pvAdmin];
  if not FAccounts.Upsert(Admin_Name, Admin_Password, perms, True,
    'created by bootstrap', Err) then
      exit;
  if not FAccounts.Save(Err) then
      exit;
  Created := True;
  Result := True;
end;

function TZDB2Tier.Login(const Name, Password, Peer: string; out Token: string;
  out Perms: TZDB2SrvPerms; out Code_: TZDB2SrvCode; out Message_: string): Boolean;
var
  s: TZDB2SrvSession;
begin
  Token := '';
  Perms := [];
  if not FOpened then
    begin
      Code_ := scInternal;
      Message_ := 'the tier is not open: ' + FOpen_Error;
      Result := False;
      exit;
    end;
  Result := FSessions.Login(FAccounts, Name, Password, Peer, s, Code_, Message_);
  if Result then
    begin
      Token := s.Token;
      Perms := s.Perms;
    end;
end;

function TZDB2Tier.Logout(const Token: string): Boolean;
begin
  Result := FSessions.Logout(Token);
end;

function TZDB2Tier.Session_Of(const Token: string; out Account: string;
  out Perms: TZDB2SrvPerms; out Code_: TZDB2SrvCode;
  out Message_: string): Boolean;
var
  s: TZDB2SrvSession;
begin
  Account := '';
  Perms := [];
  Result := FSessions.Validate(Token, s, Code_, Message_);
  if Result then
    begin
      Account := s.Account;
      Perms := s.Perms;
    end;
end;

procedure TZDB2Tier.Register(const Name: string; const Perms: TZDB2SrvPerms;
  const Summary: string; Read_Only_: Boolean);
begin
  FRegistry.Register_(Name, Perms, Summary, Read_Only_, nil);
end;

function TZDB2Tier.Allowed(const Token, Method: string; out Code_: TZDB2SrvCode;
  out Message_: string): Boolean;
var
  acc: string;
  perms: TZDB2SrvPerms;
  entry: TZDB2SrvMethodEntry;
begin
  Result := False;
  Code_ := scOK;
  Message_ := '';

  if not Session_Of(Token, acc, perms, Code_, Message_) then
    begin
      { A method with no session gets scNotAuthenticated, never
        scPermissionDenied: the two send a client down different paths. }
      if Code_ = scOK then
          Code_ := scNotAuthenticated;
      exit;
    end;

  entry := FRegistry.Find(Method);
  if entry = nil then
    begin
      Code_ := scUnknownMethod;
      Message_ := 'method "' + Method + '" is not registered';
      exit;
    end;

  Result := ZDB2Srv_Authorize(entry, perms, Code_, Message_);
end;

function TZDB2Tier.Audit_As(const Account, Method, Peer, Detail: string;
  Code_: TZDB2SrvCode; Elapsed_MS: Integer; out Err: string): Boolean;
begin
  Err := '';
  try
    FAudit.Write(Code_, Account, Method, Peer, Detail, Elapsed_MS);
    Result := True;
  except
    on E: Exception do
      begin
        Err := E.ClassName + ': ' + E.Message;
        Result := False;
      end;
  end;
end;

function TZDB2Tier.Audit(const Token, Method, Peer, Detail: string;
  Code_: TZDB2SrvCode; Elapsed_MS: Integer; out Err: string): Boolean;
var
  acc: string;
  perms: TZDB2SrvPerms;
  code2: TZDB2SrvCode;
  msg2: string;
begin
  { The account is taken from the session table rather than from the caller's
    copy: after a logout the token is gone, and an audit line that says "-" is
    still more honest than one that names a session that no longer exists. }
  acc := '-';
  if Token <> '' then
      Session_Of(Token, acc, perms, code2, msg2);
  Result := Audit_As(acc, Method, Peer, Detail, Code_, Elapsed_MS, Err);
end;

end.

unit Z.ZDB2.Server.Types;
(* The wire vocabulary of the ZDB2 service layer: one JSON envelope that every
  transport carries unchanged.

  Why one envelope: PHP, Python, Go, curl, Delphi and FPC clients must learn the
  same three things - a method name, a named argument object, and a status code
  that does not move between releases. Everything else (which tables exist, what
  a method requires, whether a caller may write) is answered by the server, so a
  new client never hard-codes the schema.

  Text form, always UTF-8 JSON:

    request : {"proto":1,"id":"<client id>","method":"<name>",
               "token":"<session token, empty before login>","args":<object>}
    response: {"proto":1,"id":"<client id>","ok":true,"code":0,"message":"ok",
               "data":<object>,"ms":<elapsed>}

  This header uses paragraph-comment delimiters rather than brace comments,
  because the envelope sample above contains braces and a brace comment would
  end at the first JSON object it shows.

  Field rules a client may depend on:
    * "proto" is the only version tag. A mismatch is answered with scBadRequest
      and never with a best-effort reinterpretation of the body;
    * "id" is echoed verbatim, so an out-of-order transport can correlate;
    * "args" is always an object, never an array. Positional parameters break the
      day one parameter is inserted, and that break would be silent;
    * "code" is the only thing a client may branch on. "message" is for humans
      and its wording may change. ZDB2SrvCode_Name gives the symbolic name a test
      or a log line can assert on;
    * a successful call still carries "code":0 and "ok":true, so a client needs
      one branch, not two conventions.

  Representation: the canonical form on the wire is UTF-8 bytes. Z.Json stores
  its text in Unicode space, and routing JSON through a plain AnsiString is how
  an emoji or a rare CJK character silently becomes '?'. Text wrappers are
  provided for transports that hand over a string; they go through the same byte
  form, so there is one conversion rule in this layer, not one per transport.

  Measured behaviour of Z.Json that this unit is built on (probe_json, FPC 3.2.2):
    * a typed getter on an absent name raises "Unknown object member";
    * O[] / A[] on an absent name auto-creates the member;
    * O[] on a name holding a non-object raises instead of corrupting the tree;
    * an invalid document makes ParseText return False without raising.
  Every read below is therefore guarded by Exists and a try block; every write
  leans on the auto-creating accessors, which is what they are for.

  This unit knows nothing about storage and nothing about transports. It is the
  vocabulary, not the conversation. *)

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.Status, Z.Json;

const
  { Version of the envelope itself - not of a method, not of a database. Bumped
    only when a mandatory field changes meaning or disappears. }
  ZDB2SrvProto = 1;

  { Status codes. These numbers are the wire contract: append only, never
    renumber, never reuse. A client that meets an unknown code must treat it as
    scInternal and keep the number for its log, which is why the range is dense
    and starts at zero.

    The five failures a client is expected to distinguish without reading any
    message text are scNotAuthenticated, scPermissionDenied, scUnknownMethod,
    scTimedOut and scRowLimit. }
  scOK = 0; // the call ran; "data" holds the result
  scBadRequest = 1; // envelope unusable: bad JSON, wrong proto, no method
  scUnknownMethod = 2; // method is not registered in this catalog
  scNotAuthenticated = 3; // no token, or a token this server never issued
  scSessionExpired = 4; // token was valid, but idle or absolute timeout passed
  scPermissionDenied = 5; // session valid, its permission set is too small
  scBadArgument = 6; // method registered, but an argument is missing or wrong
  scNotFound = 7; // the named table, row or object does not exist
  scConflict = 8; // schema or uniqueness conflict; nothing was written
  scRowLimit = 9; // result exceeds the negotiated row or page limit
  scTimedOut = 10; // the call exceeded its time budget and was abandoned
  scSqlError = 11; // the SQL channel parsed but rejected the statement
  scStorageError = 12; // engine or IO failure; no data was changed
  scInternal = 13; // unexpected exception; a trace id is logged server side
  scRateLimited = 14; // per-session request budget exhausted
  scDisabled = 15; // method exists in the catalog but is switched off
  scReadOnly = 16; // this server instance was started read only
  { A method ran to completion and refused on grounds of its own: a stock rule,
    a closed period, a credit limit. It is added because a three-tier
    application must be able to tell "your request was understood and denied by
    the business" from "the server broke". The legacy PSS audit trail carried
    that distinction as a y/n column; without this code the migration would have
    to record business refusals as scInternal, which is a lie an operator would
    chase for a day. }
  scBusinessError = 17;

type
  { Kept as Integer rather than an enumeration: the values are wire constants and
    must not move because an unrelated edit reordered a source enum. }
  TZDB2SrvCode = Integer;

  { Permission bits. A method requires a set and the session must hold every bit
    of it - a method that both reads and writes needs both, which is how
    "INSERT ... SELECT" stays honest. pvConnect is what a session gets at login;
    every other bit comes from the account record, so a demo account can be
    read only without a special case in the code. }
  TZDB2SrvPerm = (
    pvConnect, // may hold a session at all
    pvRead, // may query and describe the schema
    pvWrite, // may change rows
    pvSchema, // may create, drop, alter tables
    pvSql, // may send raw statement text through the SQL channel
    pvAdmin); // may checkpoint, back up, inspect other sessions
  TZDB2SrvPerms = set of TZDB2SrvPerm;

  { pkNumber is appended rather than inserted so the ordinals of the existing
    kinds do not move for anything that already compares them. It exists because
    a price, a quantity or an amount is a JSON number: without it every numeric
    parameter had to be declared "string" and a generated form had no way to know
    it should render a number input. }
  TZDB2SrvParamKind = (pkString, pkInt, pkBool, pkObject, pkArray, pkNumber);

  { One declared parameter of one method. Declared, not inferred: the catalog is
    what a client generator reads to build its form, and a client that has to
    guess parameter names has not been given a contract. }
  TZDB2SrvParam = record
    Name: string;
    Kind: TZDB2SrvParamKind;
    Required: Boolean;
    Text: string;
  end;
  TZDB2SrvParamArray = array of TZDB2SrvParam;

  { What the catalog knows about a method. Read_Only is separate from Perms on
    purpose: an observer can classify a call without resolving permissions, and a
    read-only server can refuse a write method before asking who is calling. }
  TZDB2SrvMethodInfo = record
    Name: string;
    Perms: TZDB2SrvPerms;
    Summary: string;
    Read_Only: Boolean;
    Params: TZDB2SrvParamArray;
  end;
  TZDB2SrvMethodInfoArray = array of TZDB2SrvMethodInfo;

{ Text forms. The symbolic name is what a test asserts and what a log line
  carries; the text is the default human message a response falls back to when
  the method itself has nothing better to say. }
function ZDB2SrvCode_Name(Code: TZDB2SrvCode): string;
function ZDB2SrvCode_Text(Code: TZDB2SrvCode): string;

function ZDB2SrvPerm_Name(Perm: TZDB2SrvPerm): string;
function ZDB2SrvPerms_Text(const Perms: TZDB2SrvPerms): string;
{ Parses "read,write" - the form a config file and an account record use.
  Returns False with the offending word so the caller can quote it back. }
function ZDB2SrvPerms_Parse(const Text_: string; out Perms: TZDB2SrvPerms;
  out Bad_Word_: string): Boolean;
{ True when every bit of Required_ is present in Held_. }
function ZDB2SrvPerms_Covers(const Held_, Required_: TZDB2SrvPerms): Boolean;

function ZDB2SrvParam_Make(const Name, Kind_Text: string; Required: Boolean;
  const Text_: string): TZDB2SrvParam;
function ZDB2SrvParamKind_Name(Kind: TZDB2SrvParamKind): string;

{ ---------------------------------------------------------------- JSON access }
{ Guarded readers. One rule for the whole layer: a missing or mismatched member
  yields the default and never an exception, because an exception here would be
  turned into scInternal and hide the real cause (a client typo). }

function ZDB2SrvJson_Parse(const Data: TBytes): TZJ;
function ZDB2SrvJson_Emit(J: TZJ): TBytes;
{ Text <-> wire. The conversion goes through TP_String, which is the only path
  in this codebase that is right on both compilers: FPC keeps UTF-8 bytes in a
  UTF-16-capable record, Delphi keeps UTF-16 and encodes on demand. }
function ZDB2SrvJson_Text_To_Wire(const Text_: string): TBytes;
function ZDB2SrvJson_Wire_To_Text(const Data: TBytes): string;

function ZDB2SrvJson_S(J: TZJ; const Name, Default: string): string;
function ZDB2SrvJson_I(J: TZJ; const Name: string; Default: Int64): Int64;
function ZDB2SrvJson_B(J: TZJ; const Name: string; Default: Boolean): Boolean;
function ZDB2SrvJson_F(J: TZJ; const Name: string; Default: Double): Double;
{ Nested object / array, nil when absent or of another kind. The caller tests for
  nil instead of catching, so control flow stays visible. }
function ZDB2SrvJson_O(J: TZJ; const Name: string): TZJ;
function ZDB2SrvJson_A(J: TZJ; const Name: string): TZ_JsonArray;

type
  { A decoded request. Owns the parsed document; the Args wrapper is a child of
    it, so DisposeObject(Req) releases everything and there is exactly one owner. }
  TZDB2SrvRequest = class(TCore_Object_Intermediate)
  private
    FProto: Integer;
    FID: string;
    FMethod: string;
    FToken: string;
    FRoot: TZJ;
    FArgs: TZJ;
    { True when Args had to be built detached from the document instead of being
      a child of it. Needed because a caller can legitimately send "args": []
      (PHP cannot express an empty map), and the JSON tree refuses to hand back
      that member as an object - measured: O['args'] raises EJSON "Duplicate
      object member". The document keeps its array; the request gets its own
      empty object so handlers can query by name without a special case. }
    FArgs_Owned: Boolean;
    FPeer: string;
    function GetArgs: TZJ;
  public
    constructor Create;
    destructor Destroy; override;
    property Proto: Integer read FProto write FProto;
    property ID: string read FID write FID;
    property Method: string read FMethod write FMethod;
    property Token: string read FToken write FToken;
    { Transport supplied hint (remote address, process name). Never used for
      authorisation - only recorded on the audit line. }
    property Peer: string read FPeer write FPeer;
    { The argument object. Assigned for every request that decoded, never nil. }
    property Args: TZJ read GetArgs;

    { Takes ownership of an already parsed document and re-points Args at its
      "args" member. This is how the decoder hands over a tree WITHOUT Assign:
      Assign is implemented as SaveToStream + LoadFromStream, and LoadFromStream
      replaces FInstance, which detaches a child node from its parent - so the
      only safe way to move a whole document into an object is to swap the root. }
    procedure Adopt(Root: TZJ);

    function Has(const Name: string): Boolean;
    function Arg_S(const Name, Default: string): string;
    function Arg_I(const Name: string; Default: Int64): Int64;
    function Arg_F(const Name: string; Default: Double): Double;
    function Arg_B(const Name: string; Default: Boolean): Boolean;
    function Arg_O(const Name: string): TZJ;
    function Arg_A(const Name: string): TZ_JsonArray;
  end;

  { A response being built. Owns its envelope tree: DisposeObject(Resp) after use.

    The envelope is built top-down and never spliced, because a subtree cannot be
    moved into a child without detaching it (see Assign above). "data" is created
    on first use, so a response that only ever fails carries no "data" member at
    all rather than an empty object a careless client could read as a result. }
  TZDB2SrvResponse = class(TCore_Object_Intermediate)
  private
    FRoot: TZJ;
    FProto: Integer;
    FID: string;
    FOk: Boolean;
    FCode: TZDB2SrvCode;
    FMessage: string;
    FData: TZJ;
    FElapsed: Integer;
  public
    constructor Create;
    destructor Destroy; override;
    property Proto: Integer read FProto write FProto;
    property ID: string read FID write FID;
    property Ok: Boolean read FOk;
    property Code: TZDB2SrvCode read FCode;
    property Message: string read FMessage;
    property Elapsed: Integer read FElapsed write FElapsed;

    procedure Succeed;
    procedure Fail(Code_: TZDB2SrvCode; const Message_: string);
    { The payload member. Call it to obtain the object every method fills; the
      member is attached to the envelope at that moment, so an encode that never
      saw a Data() call writes no "data" at all. }
    function Data: TZJ;
    function Has_Data: Boolean;
    { The envelope tree, for the encoder only. Handlers fill Data(), never this;
      the separation is what keeps a handler from overwriting "code" by accident. }
    function Envelope: TZJ;
  end;

{ --------------------------------------------------------------- envelope codec }

{ Decode returns False with Code_/Message_ set when the body is unusable, and
  Req_ is assigned only on success. A body that decodes but names an unregistered
  method is NOT a decode failure - that is the catalog's answer to give, with
  scUnknownMethod, so the two conditions stay distinguishable to a client. }
function ZDB2Srv_Decode_Request(const Wire: TBytes;
  out Req_: TZDB2SrvRequest; out Code_: TZDB2SrvCode; out Message_: string): Boolean;
function ZDB2Srv_Decode_Request_Text(const Wire_Text: string;
  out Req_: TZDB2SrvRequest; out Code_: TZDB2SrvCode; out Message_: string): Boolean;

function ZDB2Srv_Encode_Response(Resp_: TZDB2SrvResponse): TBytes;
function ZDB2Srv_Encode_Response_Text(Resp_: TZDB2SrvResponse): string;

{ A complete failure response, for the case where the transport could not even
  build a request object. Keeps a transport from inventing a second error format
  on the same wire. }
function ZDB2Srv_Error_Text(const ID_: string; Code_: TZDB2SrvCode;
  const Message_: string): string;

implementation

{ ------------------------------------------------------------ code and perms }

const
  ZDB2SrvCodeNames: array [scOK .. scBusinessError] of string =
    ('scOK', 'scBadRequest', 'scUnknownMethod', 'scNotAuthenticated',
    'scSessionExpired', 'scPermissionDenied', 'scBadArgument', 'scNotFound',
    'scConflict', 'scRowLimit', 'scTimedOut', 'scSqlError', 'scStorageError',
    'scInternal', 'scRateLimited', 'scDisabled', 'scReadOnly', 'scBusinessError');

  ZDB2SrvCodeTexts: array [scOK .. scBusinessError] of string =
    ('ok',
    'the request envelope is not usable',
    'no such method in this server catalog',
    'this call needs a session token: log in first',
    'the session expired; log in again',
    'the session is valid but lacks the permission this method requires',
    'an argument is missing or has the wrong type',
    'the named object does not exist',
    'the change conflicts with the stored schema or with existing rows',
    'the result is larger than the negotiated row limit',
    'the call exceeded its time budget',
    'the SQL channel rejected the statement',
    'the storage engine reported a failure; no data was changed',
    'an unexpected internal error occurred',
    'too many requests in this session',
    'this method is switched off on this server',
    'this server was started read only',
    'the method refused on business grounds; nothing was changed');

function ZDB2SrvCode_Name(Code: TZDB2SrvCode): string;
begin
  if (Code >= scOK) and (Code <= scBusinessError) then
      Result := ZDB2SrvCodeNames[Code]
  else
      Result := 'sc?' + IntToStr(Code);
end;

function ZDB2SrvCode_Text(Code: TZDB2SrvCode): string;
begin
  if (Code >= scOK) and (Code <= scBusinessError) then
      Result := ZDB2SrvCodeTexts[Code]
  else
      Result := 'unknown status code ' + IntToStr(Code);
end;

function ZDB2SrvPerm_Name(Perm: TZDB2SrvPerm): string;
begin
  case Perm of
    pvConnect: Result := 'connect';
    pvRead: Result := 'read';
    pvWrite: Result := 'write';
    pvSchema: Result := 'schema';
    pvSql: Result := 'sql';
    pvAdmin: Result := 'admin';
    else Result := '?';
  end;
end;

function ZDB2SrvPerms_Text(const Perms: TZDB2SrvPerms): string;
var
  p: TZDB2SrvPerm;
begin
  Result := '';
  { Iterated in declaration order, not in set order: the text is cached by
    clients, and it must not reshuffle because the enum grew. }
  for p := Low(TZDB2SrvPerm) to High(TZDB2SrvPerm) do
    if p in Perms then
      begin
        if Result <> '' then
            Result := Result + ',';
        Result := Result + ZDB2SrvPerm_Name(p);
      end;
end;

function ZDB2SrvPerms_Parse(const Text_: string; out Perms: TZDB2SrvPerms;
  out Bad_Word_: string): Boolean;
var
  rest, w: string;
  p: TZDB2SrvPerm;
  found: Boolean;

  procedure Take_Word;
  var
    cut: Integer;
  begin
    cut := Pos(',', rest);
    if cut > 0 then
      begin
        w := Trim(Copy(rest, 1, cut - 1));
        rest := Copy(rest, cut + 1, MaxInt);
      end
    else
      begin
        w := Trim(rest);
        rest := '';
      end;
  end;

begin
  Perms := [];
  Bad_Word_ := '';
  Result := True;
  rest := Text_;
  while rest <> '' do
    begin
      Take_Word;
      w := LowerCase(w);
      if w = '' then
          continue;
      found := False;
      for p := Low(TZDB2SrvPerm) to High(TZDB2SrvPerm) do
        if ZDB2SrvPerm_Name(p) = w then
          begin
            Include(Perms, p);
            found := True;
            break;
          end;
      if not found then
        begin
          Bad_Word_ := w;
          Result := False;
          exit;
        end;
    end;
end;

function ZDB2SrvPerms_Covers(const Held_, Required_: TZDB2SrvPerms): Boolean;
begin
  Result := Required_ <= Held_;
end;

function ZDB2SrvParamKind_Name(Kind: TZDB2SrvParamKind): string;
begin
  case Kind of
    pkString: Result := 'string';
    pkInt: Result := 'int';
    pkBool: Result := 'bool';
    pkObject: Result := 'object';
    pkArray: Result := 'array';
    pkNumber: Result := 'number';
    else Result := '?';
  end;
end;

function ZDB2SrvParam_Make(const Name, Kind_Text: string; Required: Boolean;
  const Text_: string): TZDB2SrvParam;
var
  k: string;
begin
  Result.Name := Name;
  Result.Required := Required;
  Result.Text := Text_;
  k := LowerCase(Trim(Kind_Text));
  if k = 'int' then
      Result.Kind := pkInt
  else if k = 'bool' then
      Result.Kind := pkBool
  else if k = 'object' then
      Result.Kind := pkObject
  else if k = 'array' then
      Result.Kind := pkArray
  else if (k = 'number') or (k = 'float') or (k = 'double') then
      Result.Kind := pkNumber
  else
      Result.Kind := pkString;
end;

{ -------------------------------------------------------------- json helpers }

{ Decodes \uXXXX escapes inside JSON strings into raw UTF-8 bytes.

  Why this exists rather than leaving it to the backend: the byte entry point
  (Parae) parses with the system code page, so the backend's own escape decoder
  produces text in that code page and a value written by PHP arrives as mojibake
  (measured: \u4e2d\u6587 came back as three CP936 bytes instead of the six UTF-8
  bytes it started as). PHP's json_encode emits \uXXXX by default, so without this
  a PHP client - one of the three languages in the acceptance criteria - cannot
  send a single non-ASCII value.

  Only \u is touched. The other escapes (\", \\, \n, ...) are left exactly as they
  are, because replacing "\n" with a real newline inside a string would produce an
  invalid document; the backend already handles those correctly. The scan tracks
  whether it is inside a string and whether the previous byte was a backslash, so
  an escaped quote cannot be mistaken for the end of a string.

  Surrogate pairs are combined; a lone surrogate is emitted as U+FFFD rather than
  being turned into invalid UTF-8. }
function ZDB2Srv_Json_Decode_Escapes(const Data: TBytes): TBytes; forward;

function ZDB2SrvJson_Parse(const Data: TBytes): TZJ;
var
  body: TBytes;
begin
  Result := nil;
  if Length(Data) = 0 then
      exit;
  { A BOM is not part of a JSON document and some HTTP clients add one. Dropping
    it here keeps every transport from having to know about it. The parameter is
    a const array, so the trimmed copy is built locally. }
  if (Length(Data) >= 3) and (Data[0] = $EF) and (Data[1] = $BB) and (Data[2] = $BF) then
      body := Copy(Data, 3, Length(Data) - 3)
  else
      body := Data;
  if Length(body) = 0 then
      exit;

  body := ZDB2Srv_Json_Decode_Escapes(body);

  try
    Result := TZJ.Create();
    { Byte entry point, on purpose. The text entry point (ParseText) defaults to
      UseUTF8 = False, which tells the fpjson backend that the input is in the
      system code page; handed UTF-8 it then converts once too often and a
      Chinese value comes back as mojibake (measured: the two-character word for
      "customer" came back as six CP936 bytes instead of the six UTF-8 bytes it
      started as). A document that arrives as bytes is UTF-8 by definition here,
      so it is parsed as bytes and no code page is consulted. This file is
      deliberately ASCII-only: it is compiled by both FPC and Delphi, and a
      UTF-8 literal would depend on each compiler guessing the source encoding. }
    if not Result.Parae(body) then
      begin
        DisposeObject(Result);
        Result := nil;
      end;
  except
    { The backends disagree about raising versus returning False on malformed
      input; both mean "unusable" to every caller, so both end here. }
    DisposeObject(Result);
    Result := nil;
  end;
end;

function ZDB2Srv_Json_Decode_Escapes(const Data: TBytes): TBytes;
var
  out_: TBytes;
  n, i, cap: Integer;
  in_str: Boolean;
  esc: Boolean;
  cp, lo: Cardinal;
  has_esc: Boolean;

  procedure Put(B: Byte);
  begin
    if n >= cap then
      begin
        cap := cap * 2 + 64;
        SetLength(out_, cap);
      end;
    out_[n] := B;
    Inc(n);
  end;

  function Hex4(At_: Integer; out V: Cardinal): Boolean;
  var
    k: Integer;
    c: Byte;
    d: Integer;
  begin
    Result := False;
    V := 0;
    if At_ + 3 > Length(Data) - 1 then
        exit;
    for k := 0 to 3 do
      begin
        c := Data[At_ + k];
        if (c >= Ord('0')) and (c <= Ord('9')) then
            d := c - Ord('0')
        else if (c >= Ord('A')) and (c <= Ord('F')) then
            d := c - Ord('A') + 10
        else if (c >= Ord('a')) and (c <= Ord('f')) then
            d := c - Ord('a') + 10
        else
            exit;
        V := (V shl 4) or Cardinal(d);
      end;
    Result := True;
  end;

  procedure Put_Utf8(Code: Cardinal);
  begin
    if Code < $80 then
        Put(Byte(Code))
    else if Code < $800 then
      begin
        Put(Byte($C0 or (Code shr 6)));
        Put(Byte($80 or (Code and $3F)));
      end
    else if Code < $10000 then
      begin
        Put(Byte($E0 or (Code shr 12)));
        Put(Byte($80 or ((Code shr 6) and $3F)));
        Put(Byte($80 or (Code and $3F)));
      end
    else
      begin
        Put(Byte($F0 or (Code shr 18)));
        Put(Byte($80 or ((Code shr 12) and $3F)));
        Put(Byte($80 or ((Code shr 6) and $3F)));
        Put(Byte($80 or (Code and $3F)));
      end;
  end;

begin
  { Fast path: a document with no backslash has nothing to decode, and copying
    every body would tax every request for a case that does not occur. }
  has_esc := False;
  for i := 0 to Length(Data) - 1 do
    if Data[i] = Ord('\') then
      begin
        has_esc := True;
        Break;
      end;
  if not has_esc then
      exit(Data);

  n := 0;
  cap := Length(Data) + 16;
  SetLength(out_, cap);
  in_str := False;
  esc := False;
  i := 0;
  while i <= Length(Data) - 1 do
    begin
      if esc then
        begin
          esc := False;
          { Inside a string, \u is decoded into UTF-8. Every other escape is
            copied WITH its backslash, because replacing "\n" with a raw newline
            would produce an invalid document - the backend already handles those
            correctly and must keep seeing them. }
          if in_str and (Data[i] = Ord('u')) and Hex4(i + 1, cp) then
            begin
              Inc(i, 5);
              if (cp >= $D800) and (cp <= $DBFF) and (i <= Length(Data) - 6) and
                (Data[i] = Ord('\')) and (Data[i + 1] = Ord('u')) and
                Hex4(i + 2, lo) and (lo >= $DC00) and (lo <= $DFFF) then
                begin
                  cp := $10000 + ((cp - $D800) shl 10) + (lo - $DC00);
                  Inc(i, 6);
                end
              else if (cp >= $D800) and (cp <= $DFFF) then
                  { A lone surrogate has no UTF-8 form; U+FFFD is valid and keeps
                    the document parseable. }
                  cp := $FFFD;
              Put_Utf8(cp);
              Continue;
            end;
          Put(Ord('\'));
          Put(Data[i]);
          Inc(i);
          Continue;
        end;

      if in_str and (Data[i] = Ord('\')) then
        begin
          esc := True;
          Inc(i);
          Continue;
        end;
      if Data[i] = Ord('"') then
          in_str := not in_str;
      Put(Data[i]);
      Inc(i);
    end;
  if esc then
      Put(Ord('\'));
  SetLength(out_, n);
  Result := out_;
end;

function ZDB2SrvJson_Emit(J: TZJ): TBytes;
var
  js: TZ_JsonString;
begin
  if J = nil then
    begin
      SetLength(Result, 0);
      exit;
    end;
  js := J.ToJSONString(False);
  Result := js.UTF8;
end;

function ZDB2SrvJson_Text_To_Wire(const Text_: string): TBytes;
var
  ps: TP_String;
begin
  ps.Text := Text_;
  Result := ps.UTF8;
end;

function ZDB2SrvJson_Wire_To_Text(const Data: TBytes): string;
var
  ps: TP_String;
begin
  ps.UTF8 := Data;
  Result := ps.Text;
end;

function ZDB2SrvJson_S(J: TZJ; const Name, Default: string): string;
begin
  Result := Default;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  try
    Result := J.S[Name];
  except
    Result := Default;
  end;
end;

function ZDB2SrvJson_I(J: TZJ; const Name: string; Default: Int64): Int64;
begin
  Result := Default;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  try
    Result := J.L[Name];
  except
    Result := Default;
  end;
end;

function ZDB2SrvJson_B(J: TZJ; const Name: string; Default: Boolean): Boolean;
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

function ZDB2SrvJson_F(J: TZJ; const Name: string; Default: Double): Double;
begin
  Result := Default;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  try
    Result := J.F[Name];
  except
    Result := Default;
  end;
end;

function ZDB2SrvJson_O(J: TZJ; const Name: string): TZJ;
begin
  Result := nil;
  if (J = nil) or (not J.Exists(Name)) then
      exit;
  try
    Result := J.O[Name];
  except
    { A name that holds a string or a number raises here; nil tells the caller
      the truth without pretending the object exists. }
    Result := nil;
  end;
end;

function ZDB2SrvJson_A(J: TZJ; const Name: string): TZ_JsonArray;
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

{ -------------------------------------------------------------- request side }

constructor TZDB2SrvRequest.Create;
begin
  inherited Create;
  FProto := 0;
  FID := '';
  FMethod := '';
  FToken := '';
  FPeer := '';
  FRoot := TZJ.Create();
  { The wrapper is a child of the root, so the root owns it and Destroy has one
    object to release. Created empty so Args is never nil. }
  FArgs := FRoot.O['args'];
end;

destructor TZDB2SrvRequest.Destroy;
begin
  { FArgs is owned by FRoot; freeing it here would be a double free. The one
    exception is the attached-empty-object case, where the request built Args
    itself because the document held an empty array instead of an object. }
  if FArgs_Owned then
      DisposeObject(FArgs);
  DisposeObject(FRoot);
  inherited Destroy;
end;

function TZDB2SrvRequest.GetArgs: TZJ;
begin
  Result := FArgs;
end;

procedure TZDB2SrvRequest.Adopt(Root: TZJ);
begin
  if Root = nil then
      exit;
  if Root = FRoot then
      exit;
  DisposeObject(FRoot);
  FRoot := Root;
  { A child wrapper, owned by FRoot. Created on demand, so a body without "args"
    still yields an object a handler can query without a nil test. }
  FArgs := ZDB2SrvJson_O(FRoot, 'args');
  if FArgs = nil then
    begin
      { The member is absent, or it is an empty array: PHP writes [] for an empty
        array even when the caller meant an empty map, and the JSON tree will not
        convert a member in place (O['args'] raises on a non-object member, and
        there is no member-removal call to rewrite the document). So give the
        request a detached empty object. Readers default to absent, which is
        exactly what an empty argument set means, and ownership is tracked so the
        object is released with the request. }
      FArgs := TZJ.Create();
      FArgs_Owned := True;
    end;
end;

function TZDB2SrvRequest.Has(const Name: string): Boolean;
begin
  Result := (FArgs <> nil) and FArgs.Exists(Name);
end;

function TZDB2SrvRequest.Arg_S(const Name, Default: string): string;
begin
  Result := ZDB2SrvJson_S(FArgs, Name, Default);
end;

function TZDB2SrvRequest.Arg_I(const Name: string; Default: Int64): Int64;
begin
  Result := ZDB2SrvJson_I(FArgs, Name, Default);
end;

function TZDB2SrvRequest.Arg_F(const Name: string; Default: Double): Double;
begin
  Result := ZDB2SrvJson_F(FArgs, Name, Default);
end;

function TZDB2SrvRequest.Arg_B(const Name: string; Default: Boolean): Boolean;
begin
  Result := ZDB2SrvJson_B(FArgs, Name, Default);
end;

function TZDB2SrvRequest.Arg_O(const Name: string): TZJ;
begin
  Result := ZDB2SrvJson_O(FArgs, Name);
end;

function TZDB2SrvRequest.Arg_A(const Name: string): TZ_JsonArray;
begin
  Result := ZDB2SrvJson_A(FArgs, Name);
end;

{ ------------------------------------------------------------- response side }

constructor TZDB2SrvResponse.Create;
begin
  inherited Create;
  FRoot := TZJ.Create();
  FProto := ZDB2SrvProto;
  FID := '';
  FOk := False;
  FCode := scInternal;
  FMessage := '';
  FData := nil;
  FElapsed := 0;
end;

destructor TZDB2SrvResponse.Destroy;
begin
  { FData, when it exists, is a child of FRoot and is released with it. }
  DisposeObject(FRoot);
  inherited Destroy;
end;

procedure TZDB2SrvResponse.Succeed;
begin
  FOk := True;
  FCode := scOK;
  FMessage := ZDB2SrvCode_Text(scOK);
end;

procedure TZDB2SrvResponse.Fail(Code_: TZDB2SrvCode; const Message_: string);
begin
  FOk := False;
  FCode := Code_;
  if Message_ <> '' then
      FMessage := Message_
  else
      FMessage := ZDB2SrvCode_Text(Code_);
  { Clearing the payload is a defensive act, not the contract: the dispatcher
    builds a fresh response for any failure, so a client never receives a
    half-built result. This only protects against a handler that called Data()
    and then failed. The member itself stays in the tree (a JSON node cannot be
    detached safely here), but it will be empty, and "ok":false outranks it. }
  if FData <> nil then
      FData.Clear;
end;

function TZDB2SrvResponse.Data: TZJ;
begin
  if FData = nil then
      FData := FRoot.O['data'];
  Result := FData;
end;

function TZDB2SrvResponse.Has_Data: Boolean;
begin
  Result := FData <> nil;
end;

function TZDB2SrvResponse.Envelope: TZJ;
begin
  Result := FRoot;
end;

{ ------------------------------------------------------------------ envelope }

function ZDB2Srv_Decode_Request(const Wire: TBytes;
  out Req_: TZDB2SrvRequest; out Code_: TZDB2SrvCode; out Message_: string): Boolean;
var
  Root: TZJ;
  o: TZJ;
  arr_: TZ_JsonArray;
  proto: Integer;
  id_: string;
begin
  Result := False;
  Req_ := nil;
  Code_ := scBadRequest;
  Message_ := '';

  if Length(Wire) = 0 then
    begin
      Message_ := 'empty request body';
      exit;
    end;

  Root := ZDB2SrvJson_Parse(Wire);
  if Root = nil then
    begin
      Message_ := 'request body is not valid JSON';
      exit;
    end;

  try
    proto := ZDB2SrvJson_I(Root, 'proto', 0);
    if proto <> ZDB2SrvProto then
      begin
        Message_ := Format('unsupported protocol version %d, this server speaks %d',
          [proto, ZDB2SrvProto]);
        exit;
      end;

    id_ := ZDB2SrvJson_S(Root, 'id', '');

    if not Root.Exists('method') then
      begin
        Message_ := 'request has no method name';
        exit;
      end;

    { "args" is optional on the wire - a method without parameters may omit it -
      but when present it must be an object. Accepting an array here would hand
      every handler an argument set it cannot address by name.

      One exception, and it is not cosmetic: an EMPTY array is accepted as an
      empty object. PHP cannot express an empty map - json_encode([]) writes []
      even when the caller meant "no arguments" - so refusing [] means every PHP
      client that calls a parameterless method (table.list, session.logout,
      sys.stats) gets "args must be a JSON object" and has no way to fix it
      without knowing this rule. Measured: that is exactly how the first PHP
      client failed on three calls while the same envelope worked from Pascal. A
      non-empty array stays refused, because dropping its names would silently
      lose the caller's arguments. }
    if Root.Exists('args') then
      begin
        o := ZDB2SrvJson_O(Root, 'args');
        if o = nil then
          begin
            arr_ := ZDB2SrvJson_A(Root, 'args');
            if arr_ = nil then
              begin
                Message_ := '"args" must be a JSON object';
                exit;
              end;
            if arr_.Count > 0 then
              begin
                Message_ := '"args" must be a JSON object, not an array with elements';
                exit;
              end;
          end;
      end;

    Req_ := TZDB2SrvRequest.Create;
    Req_.Proto := proto;
    Req_.ID := id_;
    Req_.Method := Trim(ZDB2SrvJson_S(Root, 'method', ''));
    Req_.Token := ZDB2SrvJson_S(Root, 'token', '');

    if Req_.Method = '' then
      begin
        Message_ := 'request has no method name';
        DisposeObject(Req_);
        Req_ := nil;
        exit;
      end;

    { Hand the parsed document to the request. The decoder drops its own copy
      afterwards, so ownership moves here and there is exactly one owner. }
    Req_.Adopt(Root);
    Root := nil;

    Code_ := scOK;
    Message_ := 'ok';
    Result := True;
  finally
    DisposeObject(Root);
  end;
end;

function ZDB2Srv_Decode_Request_Text(const Wire_Text: string;
  out Req_: TZDB2SrvRequest; out Code_: TZDB2SrvCode; out Message_: string): Boolean;
begin
  Result := ZDB2Srv_Decode_Request(ZDB2SrvJson_Text_To_Wire(Wire_Text), Req_, Code_, Message_);
end;

function ZDB2Srv_Encode_Response(Resp_: TZDB2SrvResponse): TBytes;
var
  J: TZJ;
begin
  if Resp_ = nil then
    begin
      Result := ZDB2SrvJson_Text_To_Wire(ZDB2Srv_Error_Text('', scInternal, 'no response was built'));
      exit;
    end;

  { The envelope already holds whatever Data() attached, so the scalars are
    written last and nothing is copied between trees. }
  J := Resp_.Envelope;
  J.I['proto'] := Resp_.Proto;
  J.S['id'] := Resp_.ID;
  J.B['ok'] := Resp_.Ok;
  J.I['code'] := Resp_.Code;
  J.S['message'] := Resp_.Message;
  J.I['ms'] := Resp_.Elapsed;
  Result := ZDB2SrvJson_Emit(J);
end;

function ZDB2Srv_Encode_Response_Text(Resp_: TZDB2SrvResponse): string;
begin
  Result := ZDB2SrvJson_Wire_To_Text(ZDB2Srv_Encode_Response(Resp_));
end;

function ZDB2Srv_Error_Text(const ID_: string; Code_: TZDB2SrvCode;
  const Message_: string): string;
var
  Resp: TZDB2SrvResponse;
begin
  Resp := TZDB2SrvResponse.Create;
  try
    Resp.ID := ID_;
    Resp.Fail(Code_, Message_);
    Result := ZDB2Srv_Encode_Response_Text(Resp);
  finally
    DisposeObject(Resp);
  end;
end;

end.

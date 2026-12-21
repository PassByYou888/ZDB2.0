unit Z.ZDB2.DataSet.Types;
{ Row and value codec for the ZDB2 relational layer.

  This unit is deliberately free of any ZDB2 dependency: it only knows how a
  row looks in memory and on disk. Everything above (store, table, dataset)
  depends on this, and this depends on nothing but Z.Core/Z.PascalStrings, so a
  coding mistake here surfaces in one narrow test instead of inside a database.

  On-disk row layout (all integers little endian, no alignment padding):

      +-------------------------- 48 bytes --------------------------+
      | RowHeader: magic, version, flags, RowID, TableID, payload     |
      |            size, field count, checksum, row version, TxID     |
      +---------------------------------------------------------------+
      | Null bitmap: (FieldCount + 7) div 8 bytes, bit i = field i null|
      +---------------------------------------------------------------+
      | Field payload: non-null fields only, in schema order          |
      +---------------------------------------------------------------+

  The header is fixed size on purpose: opening a table reads exactly 48 bytes
  per row (plus the 8-byte Lite id in front) and can rebuild the whole row
  index without touching a single row body.

  Null fields occupy no bytes at all; that is why the bitmap exists separately
  from the payload. A field's encoded width is therefore NEVER derived from its
  position - the decoder must walk the schema.

  Every decoder in this unit is total: for any byte sequence it either returns
  a value or returns False with an error text. It never raises and never trusts
  a length it has not checked against the remaining bytes, because a database
  file can be truncated, half-written or hostile.

  Value carriers (chosen to be identical on FPC and Delphi):
    * scalars        - plain Variants (Integer/Int64/Double/Currency/Boolean/string)
    * fkGuid         - canonical GUID text, see ZDB2GUIDToText
    * fkBytes/fkBlob - a varByte Variant array (Variant cannot hold TBytes) }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib;

const
  { 'ZDBR' as it appears on disk. Stored as a little endian Cardinal, so the
    byte sequence in the file is 'Z','D','B','R'. }
  ZDB2RowMagic: Cardinal = $5242445A;
  ZDB2RowFormatVersion = 1;
  ZDB2RowHeaderSize = 48;

  { Row flag bits. Stored as a Word so adding a bit never changes the header
    size or the meaning of an old file. }
  ZDB2RowFlagDeleted = $0001;
  ZDB2RowFlagHasBlob = $0002;
  ZDB2RowFlagCompressed = $0004;

type
  { Physical storage class of a column. The order is part of the file format:
    a saved schema stores this ordinal, so entries may only be appended. }
  TZDB2FieldKind = (
    fkUnknown, // 0 - placeholder, never valid in a schema
    fkBool, // 1 - 1 byte, 0 or 1
    fkInt8, // 2 - 1 byte
    fkInt16, // 3 - 2 bytes
    fkInt32, // 4 - 4 bytes
    fkInt64, // 5 - 8 bytes
    fkSingle, // 6 - 4 bytes IEEE
    fkDouble, // 7 - 8 bytes IEEE
    fkCurrency, // 8 - 8 bytes Int64 scaled by 10000
    fkDateTime, // 9 - 8 bytes TDateTime (Double days)
    fkDate, // 10 - 8 bytes TDateTime, time part must be zero
    fkTime, // 11 - 8 bytes TDateTime, date part must be zero
    fkGuid, // 12 - 16 raw bytes on disk, canonical text in a Variant
    fkString, // 13 - 4-byte length + UTF-8 bytes
    fkBytes, // 14 - 4-byte length + raw bytes
    fkBlob); // 15 - 4-byte length + inline bytes, or an external ref marker

  TZDB2FieldFlag = (
    ffRequired, // NULL is rejected on write
    ffReadOnly, // the dataset refuses Edit/Post on this column
    ffAutoInc, // generator-owned, never written by a client
    ffUnique, // no two rows may share a non-null value
    ffIndexed, // ask the table to maintain a secondary index
    ffFixed); // fkString keeps a fixed byte width (padding inside the payload)

  TZDB2FieldFlags = set of TZDB2FieldFlag;

  { One column. Kept as a record so a schema is a flat array that can be
    streamed to disk without per-column heap objects. }
  TZDB2FieldDef = record
    Name: RawByteString; // UTF-8 identifier; ASCII expected, not enforced
    Kind: TZDB2FieldKind;
    Size: Integer; // fkString: max characters (0 = unbounded), fkBytes/fkBlob: max bytes
    Precision: Byte; // decimal digits in total, 0 when irrelevant
    Scale: Byte; // digits after the decimal point
    Flags: TZDB2FieldFlags;
    Default: Variant; // used when an INSERT omits the column
  end;
  TZDB2FieldDefArray = array of TZDB2FieldDef;

  { Fixed 48-byte row header. Field order and width define the file format. }
  TZDB2RowHeader = packed record
    Magic: Cardinal; // ZDB2RowMagic
    Version: Word; // ZDB2RowFormatVersion
    Flags: Word; // ZDB2RowFlag* bits
    RowID: Int64; // Lite Sequence_ID; 0 before the row is first stored
    TableID: Int64; // catalog id of the owning table
    PayloadSize: Integer; // bitmap + field payload, header excluded
    FieldCount: Word; // must equal Length(Fields) of the writing schema
    Reserved: Word; // must be written as 0
    Checksum: Cardinal; // CRC32 over the payload (bitmap included)
    RowVersion: Integer; // incremented on every update, for optimistic locking
    TxID: Int64; // last transaction that touched the row, 0 = none
  end;

  TZDB2ValueArray = array of Variant;

{ Header helpers. Plain functions instead of a record helper: the helper
  syntax is one of the few places where FPC and Delphi still disagree. }
function ZDB2RowHeader_IsValid(const Hdr: TZDB2RowHeader): Boolean;
function ZDB2RowHeader_Encode(const Hdr: TZDB2RowHeader): TBytes;
function ZDB2RowHeader_IsDeleted(const Hdr: TZDB2RowHeader): Boolean;
procedure ZDB2RowHeader_SetDeleted(var Hdr: TZDB2RowHeader; const Value: Boolean);

{ Bytes needed by the null bitmap of a schema with FieldCount columns. }
function ZDB2NullBitmapSize(FieldCount: Integer): Integer;

{ True when the kind carries a length prefix instead of a fixed width. }
function ZDB2KindIsVariable(Kind: TZDB2FieldKind): Boolean;

{ Fixed encoded width per non-null value; 0 for variable-length kinds. }
function ZDB2KindFixedSize(Kind: TZDB2FieldKind): Integer;

{ Text of a kind, for diagnostics and SQL error messages. }
function ZDB2KindName(Kind: TZDB2FieldKind): string;

{ Field name as printable text (stored as UTF-8 bytes). }
function ZDB2FieldNameText(const Field_: TZDB2FieldDef): string;

{ A NULL test that does not care whether the Variant is Unassigned or Null:
  both mean "no value" everywhere in this layer. }
function ZDB2IsNullValue(const Value: Variant): Boolean;

{ Number of payload bytes one non-null value occupying Kind needs. }
function ZDB2ValueBytes(Kind: TZDB2FieldKind; const Value: Variant; out Size_: Integer): Boolean;

{ Schema/values consistency: same count, required fields present, values that
  fit their declared size. Returns False with a readable reason. }
function ZDB2CheckRow(const Fields: TZDB2FieldDefArray; const Values: TZDB2ValueArray;
  out Error_Text: string): Boolean;

{ Encode a row. Values must match Fields one to one; a NULL slot is written to
  the bitmap and contributes no payload bytes. Magic, Version, FieldCount,
  PayloadSize and Checksum are filled in here; Flags, RowID, TableID,
  RowVersion and TxID are taken from Hdr as given. }
function ZDB2EncodeRow(const Fields: TZDB2FieldDefArray; const Values: TZDB2ValueArray;
  var Hdr: TZDB2RowHeader; out Payload: TBytes; out Error_Text: string): Boolean;

{ Decode a payload produced by ZDB2EncodeRow. Verifies header, field count,
  payload length and CRC32; every length inside the payload is checked against
  the remaining bytes before it is used. }
function ZDB2DecodeRow(const Fields: TZDB2FieldDefArray; const Payload: TBytes;
  var Hdr: TZDB2RowHeader; out Values: TZDB2ValueArray; out Error_Text: string): Boolean;

{ Decode only the header. Accepts a buffer of any size >= 48, which is what a
  Lite position-extract hands us when rebuilding an index. }
function ZDB2DecodeRowHeader(const Buf: TBytes; out Hdr: TZDB2RowHeader;
  out Error_Text: string): Boolean;

{ Value <-> standalone bytes, for index keys and for tools that must hash or
  compare a single column without materialising a row. An empty result means
  NULL: a null key must never collide with an empty string, so callers must
  test ZDB2IsNullValue before comparing Data. }
function ZDB2ValueToBytes(Kind: TZDB2FieldKind; const Value: Variant;
  out Data: TBytes; out Error_Text: string): Boolean;
function ZDB2BytesToValue(Kind: TZDB2FieldKind; const Data: TBytes;
  out Value: Variant; out Error_Text: string): Boolean;

{ GUID text parsing that behaves the same on every compiler. Delphi 13's
  StringToGUID rejects the brace-less 36-character form that FPC accepts, which
  would make one CSV importable on Linux and not on Windows; this parser takes
  both, with or without hyphens, in any case. }
function ZDB2ParseGUIDText(const Text: string; out Guid: TGUID; out Error_Text: string): Boolean;

{ Canonical text form of a GUID: lower case, braced, hyphenated. Written by hand
  so FPC and Delphi cannot disagree about case or braces. }
function ZDB2GUIDToText(const Guid: TGUID): string;

{ A 16-byte GUID carried in a Variant is not portable; text is. }
function ZDB2GuidValue(const Guid: TGUID): Variant;

{ Byte payloads (fkBytes / fkBlob) travel as a varByte Variant array, because
  Variant has no TBytes type on either compiler. }
function ZDB2BytesValue(const Data: TBytes): Variant;
function ZDB2VariantAsBytes(const Value: Variant; out Data: TBytes): Boolean;

{ UTF-8 bridge. TPascalString keeps UTF-8 bytes internally on FPC and a native
  string on Delphi, so going through it is the only conversion that is right on
  both; TEncoding is not available on every FPC target we must support. }
function ZDB2StringToUTF8(const Value: Variant; out Bytes: TBytes): Boolean;
function ZDB2UTF8ToString(const Bytes: TBytes): string; overload;
function ZDB2UTF8ToString(const Bytes: RawByteString): string; overload;

const
  { 'ZDBS' as it appears on disk. A schema blob is stored as one object body in
    the catalog database, so it needs its own magic and its own version. }
  ZDB2SchemaMagic: Cardinal = $5342445A;
  ZDB2SchemaFormatVersion = 1;

  { A schema is measured against these limits before it is written, so a corrupt
    or hostile blob can never make the decoder allocate on its word alone. }
  ZDB2MaxFieldCount = 4096;
  ZDB2MaxNameBytes = 255;

type
  { Everything that must survive a restart about one table. The catalog keeps
    one of these per table; the table's own database keeps only rows. }
  TZDB2TableInfo = record
    TableID: Int64; // catalog allocated id, also the row header's TableID
    Name: RawByteString; // UTF-8 table name
    Fields: TZDB2FieldDefArray;
  end;

  { One row as a remote server hands it over: identity, version for optimistic
    concurrency, and the values in schema order. }
  TZDB2RemoteRow = record
    RowID: Int64;
    Version: Integer;
    Values: TZDB2ValueArray;
  end;
  TZDB2RemoteRowArray = array of TZDB2RemoteRow;

  { What a dataset needs from a remote database, and nothing more.

    The abstraction lives here rather than in the transport unit on purpose: the
    local dataset is used by programs that have no business linking a transport
    DLL, so this unit must stay free of any network dependency. The transport unit
    registers a factory for this class in its initialization section; a dataset in
    dmRemote mode with no transport linked reports exactly that, instead of
    failing to load. }
  TZDB2RemoteProvider = class(TObject)
  public
    function Connect(const Endpoint, User, Password: string; out Err: string): Boolean; virtual; abstract;
    function Schema_Of(const Table: string; out Info: TZDB2TableInfo;
      out Err: string): Boolean; virtual; abstract;
    function Select_Page(const Table: string; Offset, Limit: Integer;
      out Rows: TZDB2RemoteRowArray; out Total: Integer; out Err: string): Boolean; virtual; abstract;
    function Count_Of(const Table: string; out Total: Integer; out Err: string): Boolean; virtual; abstract;
    function Insert_Row(const Table: string; const Values: TZDB2ValueArray;
      out RowID: Int64; out Err: string): Boolean; virtual; abstract;
    function Update_Row(const Table: string; RowID: Int64;
      const Values: TZDB2ValueArray; Expect_Version: Integer;
      out New_Version: Integer; out Err: string): Boolean; virtual; abstract;
    function Delete_Row(const Table: string; RowID: Int64; out Err: string): Boolean; virtual; abstract;
    function Last_Code: Integer; virtual; abstract;
  end;

{ Creates the provider a dataset uses in dmRemote mode. nil means the transport
  unit was not linked into the program. }
type
  TZDB2RemoteProviderFactory = function: TZDB2RemoteProvider;

var
  { Set by Z.ZDB2.Server.Client's initialization. One variable, one assignment:
    a plugin registry for a single implementation would be ceremony. }
  ZDB2RemoteProvider_Create: TZDB2RemoteProviderFactory = nil;

{ Schema blob codec. Layout, all integers little endian:

      [Magic:Cardinal][Version:Word][FieldCount:Word][TableID:Int64]
      [NameBytes:Word][Name utf8]
      per field: [NameBytes:Word][Name utf8][Kind:Byte][Size:Int32]
                 [Precision:Byte][Scale:Byte][Flags:Word]
                 [HasDefault:Byte][DefaultLen:Int32][DefaultBytes]
      [CRC32 over everything above:Cardinal]

  The decoder is total and strict: it rejects a bad magic, a future version, a
  CRC mismatch, a field count out of range, a duplicate or unusable name, a
  known-invalid kind, a default that does not decode, and any trailing bytes. }
function ZDB2EncodeSchema(const Info: TZDB2TableInfo; out Data: TBytes;
  out Error_Text: string): Boolean;
function ZDB2DecodeSchema(const Data: TBytes; out Info: TZDB2TableInfo;
  out Error_Text: string): Boolean;

{ Index of a column by name, ASCII case insensitive, -1 when absent. Every layer
  above (dataset, SQL, import/export) resolves columns through this so that
  "ID", "id" and "Id" cannot end up as three different columns. }
function ZDB2FieldIndexByName(const Fields: TZDB2FieldDefArray; const Name: RawByteString): Integer;

{ ASCII case insensitive byte string compare, used for every identifier test.
  Written by hand because AnsiCompareText differs between Delphi and FPC on
  non-ASCII input and identifiers are ASCII by convention. }
function ZDB2SameName(const A, B: RawByteString): Boolean;

implementation

const
  { Upper bound for one variable-length value. A row may contain a blob that
    big only when we wrote it; anything larger in a file is treated as
    corruption rather than allocated. }
  ZDB2MaxVariableFieldSize = 256 * 1024 * 1024;

{ ------------------------------------------------------------------ helpers }

function ZDB2NullBitmapSize(FieldCount: Integer): Integer;
begin
  if FieldCount <= 0 then
      Result := 0
  else
      Result := (FieldCount + 7) div 8;
end;

function ZDB2KindIsVariable(Kind: TZDB2FieldKind): Boolean;
begin
  Result := Kind in [fkString, fkBytes, fkBlob];
end;

function ZDB2KindFixedSize(Kind: TZDB2FieldKind): Integer;
begin
  case Kind of
    fkBool, fkInt8: Result := 1;
    fkInt16: Result := 2;
    fkInt32, fkSingle: Result := 4;
    fkInt64, fkDouble, fkCurrency, fkDateTime, fkDate, fkTime: Result := 8;
    fkGuid: Result := 16;
    else Result := 0;
  end;
end;

function ZDB2KindName(Kind: TZDB2FieldKind): string;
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
    else Result := 'unknown';
  end;
end;

function ZDB2IsNullValue(const Value: Variant): Boolean;
begin
  Result := VarIsNull(Value) or VarIsEmpty(Value);
end;

function ZDB2UTF8ToString(const Bytes: TBytes): string;
var
  ps: U_String;
begin
  ps := '';
  if Length(Bytes) > 0 then
      ps.UTF8 := Bytes;
  Result := ps.Text;
  {$IFDEF FPC}
  { TPascalString.GetText tags its result CP_UTF8, which is an honest description
    of the bytes but a trap for everything downstream: measured on FPC 3.2.2, two
    strings with identical bytes compare equal as cp0/cp936 and unequal as soon as
    one of them is tagged CP_UTF8, and 'literal' + tagged_value converts the value
    to the system code page. Row text is therefore handed out untagged: every
    string operation on it stays a byte operation, which is what UTF-8 wants and
    what lets a demo compare a row against a Chinese literal and get True. }
  SetCodePage(RawByteString(Result), 0, False);
  {$ENDIF}
end;

{ Overload for UTF-8 bytes that are already held in a RawByteString, which is
  how field names travel (a schema column name is not a TBytes). }
function ZDB2UTF8ToString(const Bytes: RawByteString): string; overload;
var
  b: TBytes;
begin
  SetLength(b, Length(Bytes));
  if Length(Bytes) > 0 then
      Move(Bytes[1], b[0], Length(Bytes));
  Result := ZDB2UTF8ToString(b);
end;

function ZDB2StringToUTF8(const Value: Variant; out Bytes: TBytes): Boolean;
var
  ps: U_String;
  s: string;
begin
  Result := True;
  SetLength(Bytes, 0);
  if ZDB2IsNullValue(Value) then
      exit;
  try
    s := VarToStr(Value);
    ps := s;
    Bytes := ps.UTF8;
  except
    Result := False;
  end;
end;

function ZDB2FieldNameText(const Field_: TZDB2FieldDef): string;
begin
  Result := ZDB2UTF8ToString(Field_.Name);
end;

{ --------------------------------------------------------------- row header }

function ZDB2RowHeader_IsValid(const Hdr: TZDB2RowHeader): Boolean;
begin
  Result := (Hdr.Magic = ZDB2RowMagic) and (Hdr.Version >= 1) and
    (Hdr.Version <= ZDB2RowFormatVersion) and (Hdr.PayloadSize >= 0) and (Hdr.Reserved = 0);
end;

function ZDB2RowHeader_Encode(const Hdr: TZDB2RowHeader): TBytes;
var
  p: PAnsiChar;
begin
  SetLength(Result, ZDB2RowHeaderSize);
  p := PAnsiChar(@Result[0]);
  Move(Hdr.Magic, p[0], 4);
  Move(Hdr.Version, p[4], 2);
  Move(Hdr.Flags, p[6], 2);
  Move(Hdr.RowID, p[8], 8);
  Move(Hdr.TableID, p[16], 8);
  Move(Hdr.PayloadSize, p[24], 4);
  Move(Hdr.FieldCount, p[28], 2);
  Move(Hdr.Reserved, p[30], 2);
  Move(Hdr.Checksum, p[32], 4);
  Move(Hdr.RowVersion, p[36], 4);
  Move(Hdr.TxID, p[40], 8);
end;

function ZDB2RowHeader_IsDeleted(const Hdr: TZDB2RowHeader): Boolean;
begin
  Result := (Hdr.Flags and ZDB2RowFlagDeleted) <> 0;
end;

procedure ZDB2RowHeader_SetDeleted(var Hdr: TZDB2RowHeader; const Value: Boolean);
begin
  if Value then
      Hdr.Flags := Hdr.Flags or ZDB2RowFlagDeleted
  else
      Hdr.Flags := Hdr.Flags and (not ZDB2RowFlagDeleted);
end;

{ ------------------------------------------------------------- typed values }

function ZDB2BytesValue(const Data: TBytes): Variant;
var
  i: Integer;
begin
  { An empty varByte array uses bounds [0, -1]; that is the only way a Variant
    can tell "no bytes" apart from "NULL bytes", and the distinction matters to
    a blob column just as much as it does to a text column. }
  if Length(Data) = 0 then
    begin
      Result := VarArrayCreate([0, -1], varByte);
      exit;
    end;
  Result := VarArrayCreate([0, Length(Data) - 1], varByte);
  for i := 0 to Length(Data) - 1 do
      Result[i] := Data[i];
end;

function ZDB2VariantAsBytes(const Value: Variant; out Data: TBytes): Boolean;
var
  i, n: Integer;
begin
  Result := False;
  SetLength(Data, 0);
  if ZDB2IsNullValue(Value) then
    begin
      Result := True;
      exit;
    end;
  if not VarIsArray(Value) then
      exit;
  n := VarArrayHighBound(Value, 1) - VarArrayLowBound(Value, 1) + 1;
  if n < 0 then
      exit;
  SetLength(Data, n);
  for i := 0 to n - 1 do
      Data[i] := Byte(Value[i]);
  Result := True;
end;

function ZDB2GuidValue(const Guid: TGUID): Variant;
begin
  Result := ZDB2GUIDToText(Guid);
end;

{ --------------------------------------------------------------- validation }

function ZDB2CheckRow(const Fields: TZDB2FieldDefArray; const Values: TZDB2ValueArray;
  out Error_Text: string): Boolean;
var
  i, n: Integer;
  s: string;
begin
  Result := False;
  Error_Text := '';
  n := Length(Fields);
  if n = 0 then
    begin
      Error_Text := 'row has no fields';
      exit;
    end;
  if Length(Values) <> n then
    begin
      Error_Text := Format('field count mismatch: schema %d, values %d', [n, Length(Values)]);
      exit;
    end;
  if n > High(Word) then
    begin
      Error_Text := Format('too many fields: %d', [n]);
      exit;
    end;

  for i := 0 to n - 1 do
    begin
      if Fields[i].Kind = fkUnknown then
        begin
          Error_Text := Format('field %d has no usable kind', [i]);
          exit;
        end;
      if Fields[i].Name = '' then
        begin
          Error_Text := Format('field %d has an empty name', [i]);
          exit;
        end;

      if ZDB2IsNullValue(Values[i]) then
        begin
          if ffRequired in Fields[i].Flags then
            begin
              Error_Text := Format('field "%s" is required but NULL', [ZDB2FieldNameText(Fields[i])]);
              exit;
            end;
          Continue;
        end;

      { Silent truncation is how databases lose data without telling anyone,
        so an over-long value is rejected at write time instead. }
      if (Fields[i].Kind = fkString) and (Fields[i].Size > 0) then
        begin
          s := VarToStr(Values[i]);
          if Length(s) > Fields[i].Size then
            begin
              Error_Text := Format('field "%s" exceeds its %d character size',
                [ZDB2FieldNameText(Fields[i]), Fields[i].Size]);
              exit;
            end;
        end;

      if (Fields[i].Kind in [fkBytes, fkBlob]) and (Fields[i].Size > 0) then
        begin
          if VarIsArray(Values[i]) then
              if (VarArrayHighBound(Values[i], 1) - VarArrayLowBound(Values[i], 1) + 1) > Fields[i].Size then
                begin
                  Error_Text := Format('field "%s" exceeds its %d byte size',
                    [ZDB2FieldNameText(Fields[i]), Fields[i].Size]);
                  exit;
                end;
        end;
    end;

  Result := True;
end;

{ ------------------------------------------------------------------ encoding }

{ Variant casts are the one place where this unit would still unwind: VarAsType
  raises EVariantError when it refuses a conversion, and the compilers do not
  agree on what is acceptable (Delphi casts Boolean to Integer, FPC does not).
  These guards take the raising out of the picture; only EVariantError is caught,
  so any other exception is a real defect and keeps travelling. }
function Cast_Boolean(const V: Variant; out R: Boolean; out Error_Text: string): Boolean;
begin
  Result := False;
  R := False;
  try
    R := VarAsType(V, varBoolean);
    Result := True;
  except
    on E: EVariantError do
        Error_Text := E.Message;
  end;
end;

function Cast_Int64(const V: Variant; out R: Int64; out Error_Text: string): Boolean;
begin
  Result := False;
  R := 0;
  { Normalised here instead of left to the compiler: a Boolean written into an
    integer column has to mean the same thing on every platform. VarType is used
    rather than VarIsBool because the latter is not available in every compiler. }
  if VarType(V) = varBoolean then
    begin
      try
        if VarAsType(V, varBoolean) then
            R := 1;
        Result := True;
      except
        on E: EVariantError do
            Error_Text := E.Message;
      end;
      exit;
    end;
  try
    R := VarAsType(V, varInt64);
    Result := True;
  except
    on E: EVariantError do
        Error_Text := E.Message;
  end;
end;

function Cast_Single(const V: Variant; out R: Single; out Error_Text: string): Boolean;
begin
  Result := False;
  R := 0;
  try
    R := VarAsType(V, varSingle);
    Result := True;
  except
    on E: EVariantError do
        Error_Text := E.Message;
  end;
end;

function Cast_Double(const V: Variant; out R: Double; out Error_Text: string): Boolean;
begin
  Result := False;
  R := 0;
  try
    R := VarAsType(V, varDouble);
    Result := True;
  except
    on E: EVariantError do
        Error_Text := E.Message;
  end;
end;

function Cast_Currency(const V: Variant; out R: Currency; out Error_Text: string): Boolean;
begin
  Result := False;
  R := 0;
  try
    R := VarAsType(V, varCurrency);
    Result := True;
  except
    on E: EVariantError do
        Error_Text := E.Message;
  end;
end;

{ Writes one non-null value into Buf at Pos and advances Pos. Buf was sized by
  the caller from the same measurement, so a mismatch here is a programming
  error rather than bad user data. }
function PutValue(Kind: TZDB2FieldKind; const Value: Variant; var Buf: TBytes;
  var Pos: Integer; out Error_Text: string): Boolean;
var
  p: PAnsiChar;
  i8: Int8;
  i16: Int16;
  i32: Integer;
  i64: Int64;
  sgl: Single;
  dbl: Double;
  curr: Currency;
  b: Byte;
  bl: Boolean;
  u: TGUID;
  bytes: TBytes;
begin
  Result := False;
  Error_Text := '';
  p := PAnsiChar(@Buf[0]);
  case Kind of
    fkBool:
      begin
        if not Cast_Boolean(Value, bl, Error_Text) then
            exit;
        if bl then
            b := 1
        else
            b := 0;
        p[Pos] := AnsiChar(b);
        Inc(Pos, 1);
      end;
    fkInt8:
      begin
        { Narrowing is checked, never truncated: a silent wrap would turn 1000
          into -24 inside the file and nobody would ever find out. }
        if not Cast_Int64(Value, i64, Error_Text) then
            exit;
        if (i64 < Low(Int8)) or (i64 > High(Int8)) then
          begin
            Error_Text := Format('%d does not fit %s', [i64, ZDB2KindName(Kind)]);
            exit;
          end;
        i8 := Int8(i64);
        Move(i8, p[Pos], 1);
        Inc(Pos, 1);
      end;
    fkInt16:
      begin
        if not Cast_Int64(Value, i64, Error_Text) then
            exit;
        if (i64 < Low(Int16)) or (i64 > High(Int16)) then
          begin
            Error_Text := Format('%d does not fit %s', [i64, ZDB2KindName(Kind)]);
            exit;
          end;
        i16 := Int16(i64);
        Move(i16, p[Pos], 2);
        Inc(Pos, 2);
      end;
    fkInt32:
      begin
        if not Cast_Int64(Value, i64, Error_Text) then
            exit;
        if (i64 < Low(Integer)) or (i64 > High(Integer)) then
          begin
            Error_Text := Format('%d does not fit %s', [i64, ZDB2KindName(Kind)]);
            exit;
          end;
        i32 := Integer(i64);
        Move(i32, p[Pos], 4);
        Inc(Pos, 4);
      end;
    fkInt64:
      begin
        if not Cast_Int64(Value, i64, Error_Text) then
            exit;
        Move(i64, p[Pos], 8);
        Inc(Pos, 8);
      end;
    fkSingle:
      begin
        if not Cast_Single(Value, sgl, Error_Text) then
            exit;
        Move(sgl, p[Pos], 4);
        Inc(Pos, 4);
      end;
    fkDouble, fkDate, fkTime, fkDateTime:
      begin
        if not Cast_Double(Value, dbl, Error_Text) then
            exit;
        Move(dbl, p[Pos], 8);
        Inc(Pos, 8);
      end;
    fkCurrency:
      begin
        { Currency is stored as its raw scaled Int64, not as a Double: a
          money column that loses a cent on the way to disk is a bug that only
          shows up in accounting software. }
        if not Cast_Currency(Value, curr, Error_Text) then
            exit;
        Move(curr, i64, 8);
        Move(i64, p[Pos], 8);
        Inc(Pos, 8);
      end;
    fkGuid:
      begin
        if VarIsStr(Value) then
          begin
            if not ZDB2ParseGUIDText(VarToStr(Value), u, Error_Text) then
                exit;
          end
        else
          begin
            Error_Text := 'guid value must be canonical text';
            exit;
          end;
        Move(u, p[Pos], 16);
        Inc(Pos, 16);
      end;
    fkString:
      begin
        if not ZDB2StringToUTF8(Value, bytes) then
          begin
            Error_Text := 'string is not convertible to UTF-8';
            exit;
          end;
        i32 := Length(bytes);
        Move(i32, p[Pos], 4);
        Inc(Pos, 4);
        if i32 > 0 then
          begin
            Move(bytes[0], p[Pos], i32);
            Inc(Pos, i32);
          end;
      end;
    fkBytes, fkBlob:
      begin
        if not ZDB2VariantAsBytes(Value, bytes) then
          begin
            Error_Text := 'byte value is not a varByte array';
            exit;
          end;
        i32 := Length(bytes);
        Move(i32, p[Pos], 4);
        Inc(Pos, 4);
        if i32 > 0 then
          begin
            Move(bytes[0], p[Pos], i32);
            Inc(Pos, i32);
          end;
      end;
    else
      begin
        Error_Text := 'unsupported kind ' + ZDB2KindName(Kind);
        exit;
      end;
  end;
  Result := True;
end;

function ZDB2ValueBytes(Kind: TZDB2FieldKind; const Value: Variant; out Size_: Integer): Boolean;
var
  w: Integer;
  bytes: TBytes;
begin
  Result := True;
  Size_ := 0;
  if ZDB2IsNullValue(Value) then
      exit;
  w := ZDB2KindFixedSize(Kind);
  if w > 0 then
    begin
      Size_ := w;
      exit;
    end;
  case Kind of
    fkString:
      begin
        { Measured after the UTF-8 conversion, never before: Length(string)
          counts characters, the payload stores bytes. }
        if not ZDB2StringToUTF8(Value, bytes) then
          begin
            Result := False;
            exit;
          end;
        Size_ := 4 + Length(bytes);
      end;
    fkBytes, fkBlob:
      begin
        if not ZDB2VariantAsBytes(Value, bytes) then
          begin
            Result := False;
            exit;
          end;
        Size_ := 4 + Length(bytes);
      end;
  else
      Result := False;
  end;
end;

function ZDB2EncodeRow(const Fields: TZDB2FieldDefArray; const Values: TZDB2ValueArray;
  var Hdr: TZDB2RowHeader; out Payload: TBytes; out Error_Text: string): Boolean;
var
  i, n, bmp, total, pos, sz: Integer;
begin
  Result := False;
  SetLength(Payload, 0);
  Error_Text := '';
  if not ZDB2CheckRow(Fields, Values, Error_Text) then
      exit;

  n := Length(Fields);
  bmp := ZDB2NullBitmapSize(n);

  { Two passes: measure, then fill. Growing a buffer while writing makes it
    trivial to write a length that no longer matches the buffer it describes. }
  total := bmp;
  for i := 0 to n - 1 do
    begin
      if ZDB2IsNullValue(Values[i]) then
          Continue;
      if not ZDB2ValueBytes(Fields[i].Kind, Values[i], sz) then
        begin
          Error_Text := Format('field "%s" cannot be measured', [ZDB2FieldNameText(Fields[i])]);
          exit;
        end;
      if sz > ZDB2MaxVariableFieldSize then
        begin
          Error_Text := Format('field "%s" is too large: %d bytes',
            [ZDB2FieldNameText(Fields[i]), sz]);
          exit;
        end;
      Inc(total, sz);
    end;

  SetLength(Payload, total);
  if bmp > 0 then
      FillChar(Payload[0], bmp, 0);
  for i := 0 to n - 1 do
      if ZDB2IsNullValue(Values[i]) then
          Payload[i shr 3] := Payload[i shr 3] or (1 shl (i and 7));

  pos := bmp;
  for i := 0 to n - 1 do
    begin
      if ZDB2IsNullValue(Values[i]) then
          Continue;
      if not PutValue(Fields[i].Kind, Values[i], Payload, pos, Error_Text) then
        begin
          Error_Text := Format('field "%s": %s', [ZDB2FieldNameText(Fields[i]), Error_Text]);
          SetLength(Payload, 0);
          exit;
        end;
    end;

  if pos <> total then
    begin
      Error_Text := Format('internal size mismatch: wrote %d of %d bytes', [pos, total]);
      SetLength(Payload, 0);
      exit;
    end;

  Hdr.Magic := ZDB2RowMagic;
  Hdr.Version := ZDB2RowFormatVersion;
  Hdr.PayloadSize := total;
  Hdr.FieldCount := n;
  Hdr.Reserved := 0;
  if total > 0 then
      Hdr.Checksum := umlCRC32(@Payload[0], total)
  else
      Hdr.Checksum := 0;

  Result := True;
end;

{ ------------------------------------------------------------------ decoding }

function GetValue(Kind: TZDB2FieldKind; const Buf: TBytes; var Pos: Integer;
  out Value: Variant; out Error_Text: string): Boolean;
var
  p: PAnsiChar;
  i8: Int8;
  i16: Int16;
  i32: Integer;
  i64: Int64;
  sgl: Single;
  dbl: Double;
  curr: Currency;
  b: Byte;
  u: TGUID;
  bytes: TBytes;
  remain: Integer;
begin
  Result := False;
  Value := Null;
  Error_Text := '';
  remain := Length(Buf) - Pos;
  if remain <= 0 then
    begin
      Error_Text := 'buffer exhausted';
      exit;
    end;
  p := PAnsiChar(@Buf[0]);
  case Kind of
    fkBool:
      begin
        if remain < 1 then
          begin
            Error_Text := 'truncated bool';
            exit;
          end;
        b := Byte(p[Pos]);
        Inc(Pos, 1);
        Value := (b <> 0);
      end;
    fkInt8:
      begin
        if remain < 1 then
          begin
            Error_Text := 'truncated int8';
            exit;
          end;
        Move(p[Pos], i8, 1);
        Inc(Pos, 1);
        Value := Integer(i8);
      end;
    fkInt16:
      begin
        if remain < 2 then
          begin
            Error_Text := 'truncated int16';
            exit;
          end;
        Move(p[Pos], i16, 2);
        Inc(Pos, 2);
        Value := Integer(i16);
      end;
    fkInt32:
      begin
        if remain < 4 then
          begin
            Error_Text := 'truncated int32';
            exit;
          end;
        Move(p[Pos], i32, 4);
        Inc(Pos, 4);
        Value := i32;
      end;
    fkInt64:
      begin
        if remain < 8 then
          begin
            Error_Text := 'truncated int64';
            exit;
          end;
        Move(p[Pos], i64, 8);
        Inc(Pos, 8);
        Value := i64;
      end;
    fkSingle:
      begin
        if remain < 4 then
          begin
            Error_Text := 'truncated single';
            exit;
          end;
        Move(p[Pos], sgl, 4);
        Inc(Pos, 4);
        Value := sgl;
      end;
    fkDouble, fkDate, fkTime, fkDateTime:
      begin
        if remain < 8 then
          begin
            Error_Text := 'truncated double';
            exit;
          end;
        Move(p[Pos], dbl, 8);
        Inc(Pos, 8);
        Value := dbl;
      end;
    fkCurrency:
      begin
        if remain < 8 then
          begin
            Error_Text := 'truncated currency';
            exit;
          end;
        Move(p[Pos], i64, 8);
        Inc(Pos, 8);
        Move(i64, curr, 8);
        Value := curr;
      end;
    fkGuid:
      begin
        if remain < 16 then
          begin
            Error_Text := 'truncated guid';
            exit;
          end;
        Move(p[Pos], u, 16);
        Inc(Pos, 16);
        Value := ZDB2GUIDToText(u);
      end;
    fkString, fkBytes, fkBlob:
      begin
        if remain < 4 then
          begin
            Error_Text := 'truncated length prefix';
            exit;
          end;
        Move(p[Pos], i32, 4);
        Inc(Pos, 4);
        if (i32 < 0) or (i32 > ZDB2MaxVariableFieldSize) then
          begin
            Error_Text := Format('illegal length %d', [i32]);
            exit;
          end;
        if i32 > remain - 4 then
          begin
            Error_Text := Format('length %d exceeds the %d bytes left', [i32, remain - 4]);
            exit;
          end;
        SetLength(bytes, i32);
        if i32 > 0 then
          begin
            Move(p[Pos], bytes[0], i32);
            Inc(Pos, i32);
          end;
        if Kind = fkString then
            Value := ZDB2UTF8ToString(bytes)
        else
            Value := ZDB2BytesValue(bytes);
      end;
    else
      begin
        Error_Text := 'unsupported kind ' + ZDB2KindName(Kind);
        exit;
      end;
  end;
  Result := True;
end;

function ZDB2DecodeRowHeader(const Buf: TBytes; out Hdr: TZDB2RowHeader;
  out Error_Text: string): Boolean;
var
  p: PAnsiChar;
begin
  Result := False;
  Error_Text := '';
  FillChar(Hdr, SizeOf(Hdr), 0);
  if Length(Buf) < ZDB2RowHeaderSize then
    begin
      Error_Text := Format('row header truncated: %d of %d bytes',
        [Length(Buf), ZDB2RowHeaderSize]);
      exit;
    end;
  p := PAnsiChar(@Buf[0]);
  Move(p[0], Hdr.Magic, 4);
  Move(p[4], Hdr.Version, 2);
  Move(p[6], Hdr.Flags, 2);
  Move(p[8], Hdr.RowID, 8);
  Move(p[16], Hdr.TableID, 8);
  Move(p[24], Hdr.PayloadSize, 4);
  Move(p[28], Hdr.FieldCount, 2);
  Move(p[30], Hdr.Reserved, 2);
  Move(p[32], Hdr.Checksum, 4);
  Move(p[36], Hdr.RowVersion, 4);
  Move(p[40], Hdr.TxID, 8);
  if Hdr.Magic <> ZDB2RowMagic then
    begin
      Error_Text := Format('bad row magic $%.8x', [Hdr.Magic]);
      exit;
    end;
  if (Hdr.Version = 0) or (Hdr.Version > ZDB2RowFormatVersion) then
    begin
      Error_Text := Format('unsupported row version %d', [Hdr.Version]);
      exit;
    end;
  if Hdr.Reserved <> 0 then
    begin
      Error_Text := 'row header reserved field is not zero';
      exit;
    end;
  if Hdr.PayloadSize < 0 then
    begin
      Error_Text := Format('negative payload size %d', [Hdr.PayloadSize]);
      exit;
    end;
  Result := True;
end;

function ZDB2DecodeRow(const Fields: TZDB2FieldDefArray; const Payload: TBytes;
  var Hdr: TZDB2RowHeader; out Values: TZDB2ValueArray; out Error_Text: string): Boolean;
var
  i, n, bmp, pos: Integer;
  crc: Cardinal;
begin
  Result := False;
  SetLength(Values, 0);
  Error_Text := '';
  n := Length(Fields);
  if n = 0 then
    begin
      Error_Text := 'decode without a schema';
      exit;
    end;
  if not ZDB2RowHeader_IsValid(Hdr) then
    begin
      Error_Text := 'invalid row header';
      exit;
    end;
  if Hdr.FieldCount <> n then
    begin
      Error_Text := Format('schema has %d fields, row was written with %d', [n, Hdr.FieldCount]);
      exit;
    end;
  if Length(Payload) <> Hdr.PayloadSize then
    begin
      Error_Text := Format('payload is %d bytes, header says %d',
        [Length(Payload), Hdr.PayloadSize]);
      exit;
    end;
  if Length(Payload) > 0 then
    begin
      crc := umlCRC32(@Payload[0], Length(Payload));
      if crc <> Hdr.Checksum then
        begin
          Error_Text := Format('checksum mismatch: $%.8x <> $%.8x', [crc, Hdr.Checksum]);
          exit;
        end;
    end;

  bmp := ZDB2NullBitmapSize(n);
  if Length(Payload) < bmp then
    begin
      Error_Text := 'payload is shorter than its null bitmap';
      exit;
    end;
  SetLength(Values, n);
  pos := bmp;
  for i := 0 to n - 1 do
    begin
      if (Payload[i shr 3] and (1 shl (i and 7))) <> 0 then
        begin
          Values[i] := Null;
          Continue;
        end;
      if not GetValue(Fields[i].Kind, Payload, pos, Values[i], Error_Text) then
        begin
          Error_Text := Format('field "%s": %s', [ZDB2FieldNameText(Fields[i]), Error_Text]);
          SetLength(Values, 0);
          exit;
        end;
    end;
  if pos <> Length(Payload) then
    begin
      Error_Text := Format('trailing bytes: consumed %d of %d', [pos, Length(Payload)]);
      SetLength(Values, 0);
      exit;
    end;
  Result := True;
end;

{ --------------------------------------------------------- standalone values }

function ZDB2ValueToBytes(Kind: TZDB2FieldKind; const Value: Variant;
  out Data: TBytes; out Error_Text: string): Boolean;
var
  buf: TBytes;
  pos, sz: Integer;
begin
  Result := False;
  SetLength(Data, 0);
  Error_Text := '';
  if ZDB2IsNullValue(Value) then
    begin
      Result := True;
      exit;
    end;
  if not ZDB2ValueBytes(Kind, Value, sz) then
    begin
      Error_Text := 'unsupported kind ' + ZDB2KindName(Kind);
      exit;
    end;
  { +1 keeps @buf[0] valid even when the kind encodes to zero bytes. }
  SetLength(buf, sz + 1);
  pos := 0;
  if not PutValue(Kind, Value, buf, pos, Error_Text) then
      exit;
  { The value was written into the scratch buffer; copy the used prefix out.
    Returning the buffer itself would leak the spare byte into every key. }
  SetLength(Data, pos);
  if pos > 0 then
      Move(buf[0], Data[0], pos);
  Result := True;
end;

function ZDB2BytesToValue(Kind: TZDB2FieldKind; const Data: TBytes;
  out Value: Variant; out Error_Text: string): Boolean;
var
  pos: Integer;
begin
  Result := False;
  Value := Null;
  Error_Text := '';
  if Length(Data) = 0 then
    begin
      { Empty bytes are the canonical encoding of NULL for a standalone key. }
      Result := True;
      exit;
    end;
  pos := 0;
  Result := GetValue(Kind, Data, pos, Value, Error_Text);
  if Result and (pos <> Length(Data)) then
    begin
      Error_Text := Format('trailing bytes: consumed %d of %d', [pos, Length(Data)]);
      Value := Null;
      Result := False;
    end;
end;

{ ---------------------------------------------------------------------- guid }

function HexDigit(C: AnsiChar; out Value: Byte): Boolean;
begin
  Result := True;
  case C of
    '0'..'9': Value := Ord(C) - Ord('0');
    'a'..'f': Value := Ord(C) - Ord('a') + 10;
    'A'..'F': Value := Ord(C) - Ord('A') + 10;
    else
      begin
        Value := 0;
        Result := False;
      end;
  end;
end;

function ZDB2ParseGUIDText(const Text: string; out Guid: TGUID; out Error_Text: string): Boolean;
var
  digits: array [0 .. 31] of Byte;
  i, n: Integer;
  hi: Byte;
  c: AnsiChar;
begin
  Result := False;
  Error_Text := '';
  FillChar(Guid, SizeOf(Guid), 0);
  n := 0;
  for i := 1 to Length(Text) do
    begin
      c := AnsiChar(Text[i]);
      case c of
        ' ', '{', '}', '-':
          Continue;
      else
        begin
          if not HexDigit(c, hi) then
            begin
              Error_Text := Format('guid contains a non-hex character at %d', [i]);
              exit;
            end;
          if n > 31 then
            begin
              Error_Text := 'guid has more than 32 hex digits';
              exit;
            end;
          digits[n] := hi;
          Inc(n);
        end;
      end;
    end;
  if n <> 32 then
    begin
      Error_Text := Format('guid has %d hex digits, 32 expected', [n]);
      exit;
    end;

  Guid.D1 := (digits[0] shl 28) or (digits[1] shl 24) or (digits[2] shl 20) or (digits[3] shl 16) or
    (digits[4] shl 12) or (digits[5] shl 8) or (digits[6] shl 4) or digits[7];
  Guid.D2 := Word((digits[8] shl 12) or (digits[9] shl 8) or (digits[10] shl 4) or digits[11]);
  Guid.D3 := Word((digits[12] shl 12) or (digits[13] shl 8) or (digits[14] shl 4) or digits[15]);
  for i := 0 to 7 do
      Guid.D4[i] := Byte((digits[16 + i * 2] shl 4) or digits[17 + i * 2]);
  Result := True;
end;

function ZDB2GUIDToText(const Guid: TGUID): string;
begin
  Result := Format('{%.8x-%.4x-%.4x-%.2x%.2x-%.2x%.2x%.2x%.2x%.2x%.2x}',
    [Guid.D1, Guid.D2, Guid.D3, Guid.D4[0], Guid.D4[1], Guid.D4[2], Guid.D4[3],
    Guid.D4[4], Guid.D4[5], Guid.D4[6], Guid.D4[7]]);
end;

{ ------------------------------------------------------------- schema codec }

function ZDB2SameName(const A, B: RawByteString): Boolean;
var
  i: Integer;
  ca, cb: Byte;
begin
  Result := False;
  if Length(A) <> Length(B) then
      exit;
  for i := 1 to Length(A) do
    begin
      ca := Byte(A[i]);
      cb := Byte(B[i]);
      if (ca >= Ord('a')) and (ca <= Ord('z')) then
          Dec(ca, 32);
      if (cb >= Ord('a')) and (cb <= Ord('z')) then
          Dec(cb, 32);
      if ca <> cb then
          exit;
    end;
  Result := True;
end;

function ZDB2FieldIndexByName(const Fields: TZDB2FieldDefArray; const Name: RawByteString): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(Fields) - 1 do
      if ZDB2SameName(Fields[i].Name, Name) then
          exit(i);
end;

{ A set of flags is stored as a Word, one bit per flag ordinal. Converting this
  way instead of casting keeps the file format stable no matter how many bytes
  the compiler picks for the set (Delphi uses one byte for <= 8 members, FPC may
  differ), and makes adding a flag a no-op for old files. Bits with no matching
  flag are ignored on read. }
function Flags_To_U16(const Flags: TZDB2FieldFlags): Word;
var
  f: TZDB2FieldFlag;
begin
  Result := 0;
  for f := Low(TZDB2FieldFlag) to High(TZDB2FieldFlag) do
    if f in Flags then
        Result := Result or (1 shl Ord(f));
end;

function U16_To_Flags(const Bits: Word): TZDB2FieldFlags;
var
  f: TZDB2FieldFlag;
begin
  Result := [];
  for f := Low(TZDB2FieldFlag) to High(TZDB2FieldFlag) do
    if (Bits and (1 shl Ord(f))) <> 0 then
        Include(Result, f);
end;

{ An identifier must be non empty, short enough for a Word length prefix and
  printable: a name with control bytes cannot be shown in a grid, a CSV header or
  an SQL token without escaping, so it is refused at definition time. }
function Schema_Name_Ok(const S: RawByteString; const What: string; out Error_Text: string): Boolean;
var
  i: Integer;
  b: Byte;
begin
  Result := False;
  if Length(S) = 0 then
    begin
      Error_Text := What + ' name is empty';
      exit;
    end;
  if Length(S) > ZDB2MaxNameBytes then
    begin
      Error_Text := Format('%s name is %d bytes, at most %d allowed',
        [What, Length(S), ZDB2MaxNameBytes]);
      exit;
    end;
  for i := 1 to Length(S) do
    begin
      b := Byte(S[i]);
      if (b < 32) or (b = 127) then
        begin
          Error_Text := Format('%s name has a control byte $%.2x at %d', [What, b, i]);
          exit;
        end;
    end;
  Result := True;
end;

function Schema_Check(const Info: TZDB2TableInfo; out Error_Text: string): Boolean;
var
  i, j, n: Integer;
  b: TBytes;
  probe: string;
begin
  Result := False;
  Error_Text := '';
  if Info.TableID < 0 then
    begin
      Error_Text := Format('table id %d is negative', [Info.TableID]);
      exit;
    end;
  if not Schema_Name_Ok(Info.Name, 'table', Error_Text) then
      exit;
  n := Length(Info.Fields);
  if n = 0 then
    begin
      Error_Text := 'a table must have at least one column';
      exit;
    end;
  if n > ZDB2MaxFieldCount then
    begin
      Error_Text := Format('%d columns, at most %d allowed', [n, ZDB2MaxFieldCount]);
      exit;
    end;
  for i := 0 to n - 1 do
    begin
      if not Schema_Name_Ok(Info.Fields[i].Name, 'column', Error_Text) then
          exit;
      if (Info.Fields[i].Kind = fkUnknown) or (Info.Fields[i].Kind > High(TZDB2FieldKind)) then
        begin
          Error_Text := Format('column "%s" has no usable type', [ZDB2FieldNameText(Info.Fields[i])]);
          exit;
        end;
      if Info.Fields[i].Size < 0 then
        begin
          Error_Text := Format('column "%s" has a negative size', [ZDB2FieldNameText(Info.Fields[i])]);
          exit;
        end;
      { A default that cannot be encoded would fail every later insert at a
        point where the cause is long gone, so it is refused here. }
      if not ZDB2IsNullValue(Info.Fields[i].Default) then
        begin
          b := nil;
          if not ZDB2ValueToBytes(Info.Fields[i].Kind, Info.Fields[i].Default, b, probe) then
            begin
              Error_Text := Format('column "%s" default: %s',
                [ZDB2FieldNameText(Info.Fields[i]), probe]);
              exit;
            end;
        end;
      for j := 0 to i - 1 do
          if ZDB2SameName(Info.Fields[i].Name, Info.Fields[j].Name) then
            begin
              Error_Text := Format('column "%s" appears twice', [ZDB2FieldNameText(Info.Fields[i])]);
              exit;
            end;
    end;
  Result := True;
end;

function Schema_Encoded_Size(const Info: TZDB2TableInfo): Integer;
var
  i: Integer;
  b: TBytes;
  probe: string;
begin
  { Measure pass: every length is known before a byte is written, so the buffer
    is allocated once and the decoder is told the exact size it may consume. }
  Result := SizeOf(Cardinal) + SizeOf(Word) + SizeOf(Word) + SizeOf(Int64);
  Inc(Result, SizeOf(Word) + Length(Info.Name));
  for i := 0 to Length(Info.Fields) - 1 do
    begin
      Inc(Result, SizeOf(Word) + Length(Info.Fields[i].Name));
      Inc(Result, SizeOf(Byte) + SizeOf(Int32) + SizeOf(Byte) + SizeOf(Byte) + SizeOf(Word));
      if ZDB2IsNullValue(Info.Fields[i].Default) then
          Inc(Result, SizeOf(Byte))
      else
        begin
          b := nil;
          ZDB2ValueToBytes(Info.Fields[i].Kind, Info.Fields[i].Default, b, probe);
          Inc(Result, SizeOf(Byte) + SizeOf(Int32) + Length(b));
        end;
    end;
  Inc(Result, SizeOf(Cardinal)); // CRC
end;

procedure Put_U16(const B: TBytes; var P: Integer; const V: Word);
begin
  Move(V, B[P], 2);
  Inc(P, 2);
end;

procedure Put_U32(const B: TBytes; var P: Integer; const V: Cardinal);
begin
  Move(V, B[P], 4);
  Inc(P, 4);
end;

procedure Put_I64(const B: TBytes; var P: Integer; const V: Int64);
begin
  Move(V, B[P], 8);
  Inc(P, 8);
end;

procedure Put_Buf(const B: TBytes; var P: Integer; const Src; const Count: Integer);
begin
  if Count > 0 then
      Move(Src, B[P], Count);
  Inc(P, Count);
end;

function ZDB2EncodeSchema(const Info: TZDB2TableInfo; out Data: TBytes;
  out Error_Text: string): Boolean;
var
  i, p, total, deflen: Integer;
  def: TBytes;
  deferr: string;
  len16: Word;
  sz: Int32;
begin
  Result := False;
  SetLength(Data, 0);
  Error_Text := '';
  if not Schema_Check(Info, Error_Text) then
      exit;

  total := Schema_Encoded_Size(Info);
  SetLength(Data, total);
  p := 0;
  Put_U32(Data, p, ZDB2SchemaMagic);
  Put_U16(Data, p, ZDB2SchemaFormatVersion);
  Put_U16(Data, p, Word(Length(Info.Fields)));
  Put_I64(Data, p, Info.TableID);
  len16 := Word(Length(Info.Name));
  Put_U16(Data, p, len16);
  Put_Buf(Data, p, Info.Name[1], len16);
  for i := 0 to Length(Info.Fields) - 1 do
    begin
      len16 := Word(Length(Info.Fields[i].Name));
      Put_U16(Data, p, len16);
      Put_Buf(Data, p, Info.Fields[i].Name[1], len16);
      Data[p] := Byte(Info.Fields[i].Kind);
      Inc(p);
      sz := Info.Fields[i].Size;
      Put_U32(Data, p, Cardinal(sz));
      Data[p] := Info.Fields[i].Precision;
      Inc(p);
      Data[p] := Info.Fields[i].Scale;
      Inc(p);
      Put_U16(Data, p, Flags_To_U16(Info.Fields[i].Flags));
      if ZDB2IsNullValue(Info.Fields[i].Default) then
        begin
          Data[p] := 0;
          Inc(p);
        end
      else
        begin
          Data[p] := 1;
          Inc(p);
          def := nil;
          if not ZDB2ValueToBytes(Info.Fields[i].Kind, Info.Fields[i].Default, def, deferr) then
            begin
              { Schema_Check already proved this encodes; reaching here means the
                two passes disagree, which is a bug worth reporting loudly. }
              Error_Text := Format('column "%s" default changed between passes: %s',
                [ZDB2FieldNameText(Info.Fields[i]), deferr]);
              SetLength(Data, 0);
              exit;
            end;
          deflen := Length(def);
          Put_U32(Data, p, Cardinal(deflen));
          if deflen > 0 then
              Put_Buf(Data, p, def[0], deflen);
        end;
    end;
  if p <> total - SizeOf(Cardinal) then
    begin
      Error_Text := Format('internal schema size mismatch: wrote %d of %d bytes',
        [p, total - SizeOf(Cardinal)]);
      SetLength(Data, 0);
      exit;
    end;
  Put_U32(Data, p, umlCRC32(@Data[0], total - SizeOf(Cardinal)));
  Result := True;
end;

function ZDB2DecodeSchema(const Data: TBytes; out Info: TZDB2TableInfo;
  out Error_Text: string): Boolean;
var
  p, body, n, i: Integer;
  magic, crc_stored, crc_calc: Cardinal;
  ver, fc, flags16: Word;
  kindb, prec, scale, has_def: Byte;
  sz32, deflen: Cardinal;
  def: TBytes;
  defval: Variant;

  function Take_U8(out V: Byte): Boolean;
  begin
    Result := False;
    if p + 1 > body then
        exit;
    V := Data[p];
    Inc(p, 1);
    Result := True;
  end;

  function Take_U16(out V: Word): Boolean;
  begin
    Result := False;
    if p + 2 > body then
        exit;
    Move(Data[p], V, 2);
    Inc(p, 2);
    Result := True;
  end;

  function Take_U32(out V: Cardinal): Boolean;
  begin
    Result := False;
    if p + 4 > body then
        exit;
    Move(Data[p], V, 4);
    Inc(p, 4);
    Result := True;
  end;

  function Take_I64(out V: Int64): Boolean;
  begin
    Result := False;
    if p + 8 > body then
        exit;
    Move(Data[p], V, 8);
    Inc(p, 8);
    Result := True;
  end;

  function Take_Name(out S: RawByteString): Boolean;
  var
    n16: Word;
  begin
    Result := False;
    SetLength(S, 0);
    if not Take_U16(n16) then
        exit;
    if n16 > ZDB2MaxNameBytes then
      begin
        Error_Text := Format('name is %d bytes, at most %d allowed', [n16, ZDB2MaxNameBytes]);
        exit;
      end;
    if p + n16 > body then
      begin
        Error_Text := 'name runs past the end of the schema blob';
        exit;
      end;
    if n16 > 0 then
      begin
        SetLength(S, n16);
        Move(Data[p], S[1], n16);
        Inc(p, n16);
      end;
    Result := True;
  end;

begin
  Result := False;
  FillChar(Info, SizeOf(Info), 0);
  SetLength(Info.Fields, 0);
  Error_Text := '';
  if Length(Data) < SizeOf(Cardinal) * 2 + SizeOf(Word) * 2 + SizeOf(Int64) then
    begin
      Error_Text := Format('schema blob is only %d bytes', [Length(Data)]);
      exit;
    end;

  { CRC first: after it checks out, the rest of the walk is about meaning rather
    than about damage, which keeps the per field code short. }
  Move(Data[Length(Data) - SizeOf(Cardinal)], crc_stored, SizeOf(Cardinal));
  crc_calc := umlCRC32(@Data[0], Length(Data) - SizeOf(Cardinal));
  if crc_stored <> crc_calc then
    begin
      Error_Text := Format('schema crc $%.8x does not match $%.8x', [crc_stored, crc_calc]);
      exit;
    end;
  body := Length(Data) - SizeOf(Cardinal);

  p := 0;
  if not Take_U32(magic) then
      exit;
  if magic <> ZDB2SchemaMagic then
    begin
      Error_Text := Format('bad schema magic $%.8x', [magic]);
      exit;
    end;
  if not Take_U16(ver) then
      exit;
  if (ver = 0) or (ver > ZDB2SchemaFormatVersion) then
    begin
      Error_Text := Format('unsupported schema version %d', [ver]);
      exit;
    end;
  if not Take_U16(fc) then
      exit;
  if (fc = 0) or (fc > ZDB2MaxFieldCount) then
    begin
      Error_Text := Format('schema claims %d columns', [fc]);
      exit;
    end;
  if not Take_I64(Info.TableID) then
      exit;
  if not Take_Name(Info.Name) then
      exit;

  SetLength(Info.Fields, fc);
  for i := 0 to fc - 1 do
    begin
      if not Take_Name(Info.Fields[i].Name) then
          exit;
      if not Take_U8(kindb) then
          exit;
      if (kindb = 0) or (kindb > Ord(High(TZDB2FieldKind))) then
        begin
          Error_Text := Format('column %d has unknown type %d', [i, kindb]);
          exit;
        end;
      Info.Fields[i].Kind := TZDB2FieldKind(kindb);
      if not Take_U32(sz32) then
          exit;
      if sz32 > Cardinal(High(Int32)) then
        begin
          Error_Text := Format('column %d size %u is out of range', [i, sz32]);
          exit;
        end;
      Info.Fields[i].Size := Int32(sz32);
      if not Take_U8(prec) then
          exit;
      Info.Fields[i].Precision := prec;
      if not Take_U8(scale) then
          exit;
      Info.Fields[i].Scale := scale;
      if not Take_U16(flags16) then
          exit;
      Info.Fields[i].Flags := U16_To_Flags(flags16);
      Info.Fields[i].Default := Null;
      if not Take_U8(has_def) then
          exit;
      if has_def <> 0 then
        begin
          if not Take_U32(deflen) then
              exit;
          if deflen > Cardinal(body - p) then
            begin
              Error_Text := Format('column %d default runs past the blob', [i]);
              exit;
            end;
          SetLength(def, deflen);
          if deflen > 0 then
            begin
              Move(Data[p], def[0], deflen);
              Inc(p, deflen);
            end;
          if not ZDB2BytesToValue(Info.Fields[i].Kind, def, defval, Error_Text) then
            begin
              Error_Text := Format('column %d default: %s', [i, Error_Text]);
              exit;
            end;
          Info.Fields[i].Default := defval;
        end;
    end;

  if p <> body then
    begin
      Error_Text := Format('schema blob has %d trailing bytes', [body - p]);
      exit;
    end;

  { Structurally sound is not the same as sane: run the writer's own semantic
    checks again on what was just parsed. }
  if not Schema_Check(Info, Error_Text) then
      exit;
  Result := True;
end;

end.

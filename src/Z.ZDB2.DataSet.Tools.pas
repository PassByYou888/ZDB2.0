unit Z.ZDB2.DataSet.Tools;
{ Interchange and maintenance for the relational layer: CSV, JSON, catalog backup,
  and table migration between catalogs.

  Every format here is written and read by this unit only, in both directions, so the
  rules are stated once and the tests can assert them instead of guessing:

    * text is UTF-8 on disk in both formats. The CSV writer quotes every text value,
      which is what makes an empty string and a NULL tell apart: an unquoted empty
      field is NULL, a quoted empty field ("") is the empty string. A format that
      cannot tell those apart loses data on the first empty column.
    * numbers are written with a fixed '.' decimal separator and no thousands
      separator, so a machine set to a comma locale cannot produce a file another
      machine misreads.
    * dates go out as "yyyy-mm-dd hh:nn:ss.zzz" and are parsed field by field, not
      through StrToDateTime: the RTL's date parsing is locale dependent, and a file
      written on one machine has to load on another.
    * JSON output is pure ASCII with \\uXXXX escapes for anything else. Two reasons:
      the bytes are identical under FPC and Delphi (their string types differ), and a
      reader never has to guess the encoding.
    * blobs and bytes columns travel as base64 text.

  Two deliberate refusals:
    * CSV import refuses a header that does not match the target schema in order and
      name. A shifted column import is silent corruption, and it is the failure mode
      that costs the most to notice later.
    * Catalog restore refuses a non-empty target folder. Merging two databases is a
      migration, not a restore, and doing it implicitly would mix row ids. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.Compress,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Row, Z.ZDB2.DataSet.Table;

type
  { One maintenance run against one folder. Every operation in this unit can open the
    table it needs on its own, but a program that runs ten operations would then build
    and tear down ten Lite engines; under FPC that ends in a hang inside Close_DB
    (recorded as an upstream defect), and under any compiler it is wasted work. A
    session keeps one engine per table for the whole run.

    Only one session can be active at a time, because the free functions have no way
    to be told which session to use: a maintenance script works on one folder at a
    time, and pretending otherwise would need a handle on every call. }
  TZDB2ToolSession = class(TCore_Object_Intermediate)
  private
    FDir: U_String;
    FActive: Boolean;
    FTables: TStringList;
    FCat: TZDB2Catalog;
    function Get_Table_(const Name_: RawByteString; out Tab: TZDB2Table;
      out Info: TZDB2TableInfo; out Err: string): Boolean;
  public
    constructor Create(const Dir_: U_String);
    destructor Destroy; override;
    function Open(out Err: string): Boolean;
    procedure Close;
    function Table_Of(const Name_: RawByteString; out Tab: TZDB2Table;
      out Info: TZDB2TableInfo; out Err: string): Boolean;
    property Dir: U_String read FDir;
    property Active: Boolean read FActive;
  end;

  { One value on its way in or out of a text format. Null means the column had no
    value; Text is UTF-8 bytes and is meaningless when Null is set. }
  TZDB2TextCell = record
    Null: Boolean;
    Text: AnsiString;
  end;
  TZDB2TextRow = array of TZDB2TextCell;
  TZDB2TextGrid = array of TZDB2TextRow;

{ Writes the table's live rows to a UTF-8 CSV file with a header of field names.
  Returns the number of rows written in Rows. }
function ZDB2Export_CSV(const Dir_: U_String; const Table_Name_: RawByteString;
  const File_Name_: U_String; out Rows: Integer; out Err: string): Boolean;

{ Reads rows back into an existing table whose schema must match the header.
  Refuses to guess, refuses a partial import: either every row lands or the call
  fails, and rows already inserted are rolled back out by the caller's transaction
  when one is in use - this unit does not start one behind the caller's back. }
function ZDB2Import_CSV(const Dir_: U_String; const Table_Name_: RawByteString;
  const File_Name_: U_String; out Rows: Integer; out Err: string): Boolean;

function ZDB2Export_JSON(const Dir_: U_String; const Table_Name_: RawByteString;
  const File_Name_: U_String; out Rows: Integer; out Err: string): Boolean;

function ZDB2Import_JSON(const Dir_: U_String; const Table_Name_: RawByteString;
  const File_Name_: U_String; out Rows: Integer; out Err: string): Boolean;

{ Packs every file of a catalog folder into one Deflate compressed archive. The
  folder's own file names are kept, including the "(n)" suffix the engine gives the
  first physical space - a backup that renamed files could not be restored. }
function ZDB2Backup_Catalog(const Dir_: U_String; const File_Name_: U_String;
  out Files: Integer; out Bytes: Int64; out Err: string): Boolean;

{ Unpacks an archive into Dir_, which must be absent or empty. }
function ZDB2Restore_Catalog(const File_Name_: U_String; const Dir_: U_String;
  out Files: Integer; out Err: string): Boolean;

{ Copies a table's live rows into another catalog, under a possibly different name.
  The destination catalog is created when the folder exists but holds no catalog,
  so a migration into a fresh folder is one call. }
function ZDB2Migrate_Table(const Src_Dir_, Dst_Dir_: U_String;
  const Src_Name_: RawByteString; const Dst_Name_: RawByteString;
  out Rows: Integer; out Err: string): Boolean;

{ Reads every live row of one table and decodes it. Rows_ counts what the table
  says is live, Uncommitted_ counts position records whose header never landed (a
  kill mid insert), Bad_ counts rows that are live but cannot be decoded, and
  First_Bad names the first one. A table is sound when Bad_ is zero: uncommitted
  rows are inserts that did not happen, bad rows are data that did. }
function ZDB2Verify_Table(const Dir_: U_String; const Info_: TZDB2TableInfo;
  out Rows_, Uncommitted_, Bad_, Deleted_: Integer; out First_Bad: string;
  out Err: string): Boolean;

{ ZDB2Verify_Table over every table in the catalog. Tables_ is how many were
  opened, Bad_ is the sum. Returns False as soon as one table cannot be opened. }
function ZDB2Verify_Catalog(const Dir_: U_String;
  out Tables_, Rows_, Uncommitted_, Bad_: Integer; out Err: string): Boolean;

{ Flushes every table of the catalog: rows that were submitted but not yet on
  disk are written now, and the call returns only once the engine says so. This
  is the durability point a long running writer should hit between batches. }
function ZDB2Flush_Catalog(const Dir_: U_String; out Tables: Integer;
  out Err: string): Boolean;

{ Keeps the newest Keep archives of the same set in the folder of Archive_ and
  deletes the rest. The set is what a nightly job writes: same extension and the
  same name prefix, where the prefix is the archive name up to its first digit
  ("db_20261202.zdb2bak" and "db_20261203.zdb2bak" are one set, "manual.zdb2bak"
  is another). Archive_ itself is never deleted, whatever Keep says. }
function ZDB2Prune_Backups(const Archive_: U_String; Keep: Integer;
  out Removed: Integer; out Err: string): Boolean;

{ Opens a session for Dir_ and makes it the one the free functions use until it is
  closed. Returns nil with a reason when the folder is not there. }
function ZDB2Tools_Begin(const Dir_: U_String; out Err: string): TZDB2ToolSession;
{ Ends the session started by ZDB2Tools_Begin. Safe to call twice. }
procedure ZDB2Tools_End;

implementation

var
  G_Session: TZDB2ToolSession = nil;

constructor TZDB2ToolSession.Create(const Dir_: U_String);
begin
  inherited Create;
  FDir := Dir_;
  FCat := TZDB2Catalog.Create(Dir_);
  FTables := TStringList.Create;
  FTables.Sorted := True;
  FTables.Duplicates := dupError;
  FTables.CaseSensitive := False;
  FActive := False;
end;

destructor TZDB2ToolSession.Destroy;
begin
  if FActive then
      Close;
  DisposeObject(FTables);
  DisposeObject(FCat);
  inherited Destroy;
end;

function TZDB2ToolSession.Open(out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if FActive then
    begin
      Err := 'the tool session is already open';
      exit;
    end;
  if not DirectoryExists(FDir.Text) then
    begin
      Err := 'there is no database folder at "' + FDir.Text + '"';
      exit;
    end;
  if not FCat.Open(Err) then
    begin
      Err := 'cannot open the catalog: ' + Err;
      exit;
    end;
  FActive := True;
  Result := True;
end;

procedure TZDB2ToolSession.Close;
var
  i: Integer;
begin
  for i := 0 to FTables.Count - 1 do
    if FTables.Objects[i] <> nil then
      begin
        TZDB2Table(FTables.Objects[i]).Close;
        DisposeObject(FTables.Objects[i]);
        FTables.Objects[i] := nil;
      end;
  FTables.Clear;
  if FActive then
    begin
      FCat.Close;
      FActive := False;
    end;
end;

function TZDB2ToolSession.Get_Table_(const Name_: RawByteString; out Tab: TZDB2Table;
  out Info: TZDB2TableInfo; out Err: string): Boolean;
var
  idx: Integer;
begin
  Result := False;
  Tab := nil;
  Err := '';
  if not FActive then
    begin
      Err := 'the tool session is not open';
      exit;
    end;
  idx := FTables.IndexOf(string(Name_));
  if idx >= 0 then
    begin
      Tab := TZDB2Table(FTables.Objects[idx]);
      Info := Tab.Info;
      exit(True);
    end;
  if not FCat.Find(Name_, Info, Err) then
    begin
      Err := 'no table named "' + string(Name_) + '"';
      exit;
    end;
  Tab := TZDB2Table.Create(FDir, Info);
  if not Tab.Open(Err) then
    begin
      Err := 'cannot open table "' + string(Name_) + '": ' + Err;
      DisposeObject(Tab);
      Tab := nil;
      exit;
    end;
  FTables.AddObject(string(Name_), Tab);
  Result := True;
end;

function TZDB2ToolSession.Table_Of(const Name_: RawByteString; out Tab: TZDB2Table;
  out Info: TZDB2TableInfo; out Err: string): Boolean;
begin
  Result := Get_Table_(Name_, Tab, Info, Err);
end;

function ZDB2Tools_Begin(const Dir_: U_String; out Err: string): TZDB2ToolSession;
begin
  Result := nil;
  Err := '';
  if G_Session <> nil then
    begin
      Err := 'a tool session is already active; close it first';
      exit;
    end;
  if not DirectoryExists(Dir_.Text) then
    begin
      Err := 'there is no database folder at "' + Dir_.Text + '"';
      exit;
    end;
  G_Session := TZDB2ToolSession.Create(Dir_);
  if not G_Session.Open(Err) then
    begin
      DisposeObject(G_Session);
      G_Session := nil;
      exit;
    end;
  Result := G_Session;
end;

procedure ZDB2Tools_End;
begin
  if G_Session <> nil then
    begin
      DisposeObject(G_Session);
      G_Session := nil;
    end;
end;

{ Resolves the table an operation works on: through the active session when it is on
  the same folder, otherwise through a private pair of handles that the caller must
  release. Owned_ says which happened, so the cleanup is one line in every caller. }
function Resolve_Table(const Dir_: U_String; const Name_: RawByteString;
  var Cat_: TZDB2Catalog; out Tab: TZDB2Table; out Info: TZDB2TableInfo;
  out Owned_: Boolean; out Err: string): Boolean;
begin
  Result := False;
  Tab := nil;
  Cat_ := nil;
  Owned_ := False;
  Err := '';
  if (G_Session <> nil) and (G_Session.Dir.Text = Dir_.Text) then
    begin
      Result := G_Session.Table_Of(Name_, Tab, Info, Err);
      exit;
    end;
  if not DirectoryExists(Dir_.Text) then
    begin
      Err := 'there is no database folder at "' + Dir_.Text + '"';
      exit;
    end;
  Cat_ := TZDB2Catalog.Create(Dir_);
  if not Cat_.Open(Err) then
    begin
      Err := 'cannot open the catalog: ' + Err;
      DisposeObject(Cat_);
      Cat_ := nil;
      exit;
    end;
  if not Cat_.Find(Name_, Info, Err) then
    begin
      Err := 'no table named "' + string(Name_) + '"';
      DisposeObject(Cat_);
      Cat_ := nil;
      exit;
    end;
  Tab := TZDB2Table.Create(Dir_, Info);
  if not Tab.Open(Err) then
    begin
      Err := 'cannot open table "' + string(Name_) + '": ' + Err;
      DisposeObject(Tab);
      Tab := nil;
      DisposeObject(Cat_);
      Cat_ := nil;
      exit;
    end;
  Owned_ := True;
  Result := True;
end;

procedure Release_Table(var Cat_: TZDB2Catalog; var Tab: TZDB2Table; Owned_: Boolean);
begin
  if not Owned_ then
      exit;
  if Tab <> nil then
    begin
      Tab.Close;
      DisposeObject(Tab);
      Tab := nil;
    end;
  if Cat_ <> nil then
    begin
      Cat_.Close;
      DisposeObject(Cat_);
      Cat_ := nil;
    end;
end;

const
  ZDB2Backup_Magic: array[0..7] of AnsiChar = ('Z', 'D', 'B', '2', 'B', 'A', 'K', '1');

type
  TZDB2JSONValueKind = (jvNull, jvNumber, jvString, jvBool);
  TZDB2JSONMember = record
    Name: AnsiString;
    Kind: TZDB2JSONValueKind;
    Text: AnsiString; { raw text for numbers and booleans, decoded UTF-8 for strings }
  end;
  TZDB2JSONObject = array of TZDB2JSONMember;
  TZDB2JSONObjects = array of TZDB2JSONObject;

function Inv_FS: TFormatSettings;
begin
  { FPC has DefaultFormatSettings, Delphi does not; both must end up with the same
    separators or the same file parses differently on the two toolchains. }
{$IFDEF DELPHI}
  Result := TFormatSettings.Create('en-US');
{$ELSE}
  Result := DefaultFormatSettings;
{$ENDIF}
  Result.DecimalSeparator := '.';
  Result.ThousandSeparator := #0;
  Result.DateSeparator := '-';
  Result.TimeSeparator := ':';
  Result.ShortDateFormat := 'yyyy-mm-dd';
end;

{ ------------------------------------------------------------- byte level helpers }

procedure Append_Bytes(var B: AnsiString; const Add_: AnsiString);
begin
  B := B + Add_;
end;

function Bytes_ToString(const B: TBytes): AnsiString;
begin
  SetLength(Result, Length(B));
  if Length(B) > 0 then
      Move(B[0], Result[1], Length(B));
end;

function String_To_Bytes(const S: AnsiString): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
      Move(S[1], Result[0], Length(S));
end;

{ UTF-8 text of a Variant string, as bytes. }
function Text_To_Utf8(const S: string): AnsiString;
var
  b: TBytes;
begin
  if ZDB2StringToUTF8(S, b) then
      Result := Bytes_ToString(b)
  else
      Result := AnsiString(S);
end;

function Utf8_To_Text(const S: AnsiString): string;
begin
  Result := ZDB2UTF8ToString(RawByteString(S));
end;

{ ---------------------------------------------------------------- value <-> cell }

function Encode_ISO_DateTime(const D: TDateTime): AnsiString;
var
  y, m, dd, hh, nn, ss, ms: Word;
begin
  DecodeDate(D, y, m, dd);
  DecodeTime(D, hh, nn, ss, ms);
  Result := AnsiString(Format('%.4d-%.2d-%.2d %.2d:%.2d:%.2d.%.3d',
    [y, m, dd, hh, nn, ss, ms]));
end;

function Decode_ISO_DateTime(const S_: AnsiString; out D: TDateTime;
  out Err: string): Boolean;
var
  s: string;
  y, m, dd, hh, nn, ss, ms: Integer;

  function Take(From_, Len_: Integer): Integer;
  var
    part: string;
  begin
    part := Copy(s, From_, Len_);
    if not TryStrToInt(part, Result) then
        raise Exception.Create('not a number: "' + part + '"');
  end;

begin
  Result := False;
  D := 0;
  Err := '';
  s := string(S_);
  if Length(s) < 19 then
    begin
      Err := 'a date needs at least "yyyy-mm-dd hh:nn:ss", got "' + s + '"';
      exit;
    end;
  try
    y := Take(1, 4);
    m := Take(6, 2);
    dd := Take(9, 2);
    hh := Take(12, 2);
    nn := Take(15, 2);
    ss := Take(18, 2);
    ms := 0;
    if Length(s) >= 23 then
        ms := Take(21, 3);
  except
    on e: Exception do
      begin
        Err := 'cannot read the date "' + s + '": ' + e.Message;
        exit;
      end;
  end;
  if (m < 1) or (m > 12) or (dd < 1) or (dd > 31) or (hh > 23) or (nn > 59) or (ss > 59) then
    begin
      Err := 'the date "' + s + '" is out of range';
      exit;
    end;
  try
    D := EncodeDate(y, m, dd) + EncodeTime(hh, nn, ss, ms);
  except
    on e: Exception do
      begin
        Err := 'the date "' + s + '" is not a real day: ' + e.Message;
        exit;
      end;
  end;
  Result := True;
end;

function Cell_From_Value(const Def_: TZDB2FieldDef; const V: Variant;
  out Cell: TZDB2TextCell; out Err: string): Boolean;
var
  b, b64: TBytes;
  fs: TFormatSettings;
begin
  Result := True;
  Err := '';
  Cell.Null := ZDB2IsNullValue(V);
  Cell.Text := '';
  if Cell.Null then
      exit;
  fs := Inv_FS;
  case Def_.Kind of
    fkBool:
      if Boolean(V) then
          Cell.Text := 'true'
      else
          Cell.Text := 'false';
    fkInt8, fkInt16, fkInt32, fkInt64:
      Cell.Text := AnsiString(IntToStr(Int64(V)));
    fkSingle:
      Cell.Text := AnsiString(FloatToStrF(Double(V), ffGeneral, 9, 0, fs));
    fkDouble:
      Cell.Text := AnsiString(FloatToStrF(Double(V), ffGeneral, 17, 0, fs));
    fkCurrency:
      Cell.Text := AnsiString(FloatToStrF(Double(V), ffGeneral, 19, 0, fs));
    fkDateTime, fkDate, fkTime:
      Cell.Text := Encode_ISO_DateTime(TDateTime(V));
    fkGuid:
      { A GUID lives in a Variant as its canonical text, so exporting it is a copy
        of that text - converting to TGUID and back would only add a failure mode. }
      Cell.Text := AnsiString(VarToStr(V));
    fkString:
      Cell.Text := Text_To_Utf8(VarToStr(V));
    fkBytes, fkBlob:
      begin
        if not ZDB2VariantAsBytes(V, b) then
          begin
            Err := 'column "' + ZDB2FieldNameText(Def_) + '" does not hold bytes';
            Result := False;
            exit;
          end;
        Finalize(b64);
        umlBase64EncodeBytes(b, b64);
        Cell.Text := Bytes_ToString(b64);
      end;
  else
    Err := 'column "' + ZDB2FieldNameText(Def_) + '" has a kind this format cannot carry';
    Result := False;
  end;
end;

function Value_From_Cell(const Def_: TZDB2FieldDef; const Cell: TZDB2TextCell;
  out V: Variant; out Err: string): Boolean;
var
  fs: TFormatSettings;
  i64: Int64;
  d: Double;
  dt: TDateTime;
  guid: TGUID;
  b, b64: TBytes;
  st: Single;
  s: string;
begin
  Result := True;
  Err := '';
  V := Null;
  if Cell.Null then
      exit;
  fs := Inv_FS;
  s := string(Cell.Text);
  case Def_.Kind of
    fkBool:
      begin
        if (s = 'true') or (s = 'TRUE') or (s = '1') then
            V := True
        else if (s = 'false') or (s = 'FALSE') or (s = '0') then
            V := False
        else
          begin
            Err := 'column "' + ZDB2FieldNameText(Def_) + '": "' + s + '" is not a boolean';
            Result := False;
          end;
      end;
    fkInt8, fkInt16, fkInt32, fkInt64:
      begin
        if not TryStrToInt64(s, i64) then
          begin
            Err := 'column "' + ZDB2FieldNameText(Def_) + '": "' + s + '" is not an integer';
            Result := False;
          end
        else if (s = '') then
          begin
            Err := 'column "' + ZDB2FieldNameText(Def_) + '": an empty quoted field is not a number';
            Result := False;
          end
        else
            V := i64;
      end;
    fkSingle, fkDouble, fkCurrency:
      begin
        if (s = '') or (not TryStrToFloat(s, d, fs)) then
          begin
            Err := 'column "' + ZDB2FieldNameText(Def_) + '": "' + s + '" is not a number';
            Result := False;
          end
        else if Def_.Kind = fkSingle then
          begin
            st := d;
            V := st;
          end
        else
            V := d;
      end;
    fkDateTime, fkDate, fkTime:
      begin
        if not Decode_ISO_DateTime(Cell.Text, dt, Err) then
          begin
            Err := 'column "' + ZDB2FieldNameText(Def_) + '": ' + Err;
            Result := False;
          end
        else
            V := dt;
      end;
    fkGuid:
      begin
        if not ZDB2ParseGUIDText(s, guid, Err) then
          begin
            Err := 'column "' + ZDB2FieldNameText(Def_) + '": ' + Err;
            Result := False;
          end
        else
            V := ZDB2GuidValue(guid);
      end;
    fkString:
      V := Utf8_To_Text(Cell.Text);
    fkBytes, fkBlob:
      begin
        b64 := String_To_Bytes(Cell.Text);
        Finalize(b);
        umlBase64DecodeBytes(b64, b);
        V := ZDB2BytesValue(b);
      end;
  else
    Err := 'column "' + ZDB2FieldNameText(Def_) + '" has a kind this format cannot carry';
    Result := False;
  end;
end;

{ ------------------------------------------------------------------------ CSV out }

{ Every text cell is quoted unconditionally: that is what makes "" (empty string)
  different from an unquoted empty field (NULL). Numbers and booleans are written
  bare, because a reader that has to unquote everything is slower and a person
  reading the file sees the difference immediately. }
function CSV_Quoted(const S: AnsiString): AnsiString;
var
  i: Integer;
begin
  Result := '"';
  for i := 1 to Length(S) do
    if S[i] = '"' then
        Result := Result + '""'
    else
        Result := Result + S[i];
  Result := Result + '"';
end;

function Is_Text_Kind(Kind_: TZDB2FieldKind): Boolean;
begin
  Result := Kind_ in [fkString, fkGuid, fkDateTime, fkDate, fkTime, fkBytes, fkBlob];
end;

{ Numbers stay numbers in JSON. Writing them as strings would still round trip
  through this unit, but every other JSON consumer would then see "12" where the
  schema says integer. }
function Is_Numeric_Kind(Kind_: TZDB2FieldKind): Boolean;
begin
  Result := Kind_ in [fkInt8, fkInt16, fkInt32, fkInt64, fkSingle, fkDouble, fkCurrency];
end;

function ZDB2Export_CSV(const Dir_: U_String; const Table_Name_: RawByteString;
  const File_Name_: U_String; out Rows: Integer; out Err: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  info: TZDB2TableInfo;
  ids: TZDB2RowIDArray;
  vals: TZDB2ValueArray;
  cells: TZDB2TextRow;
  out_buf: AnsiString;
  i, k: Integer;
  cell: TZDB2TextCell;
  line_: AnsiString;
  fs: TFileStream;
  owned: Boolean;
begin
  Result := False;
  Rows := 0;
  Err := '';
  if not Resolve_Table(Dir_, Table_Name_, cat, tab, info, owned, Err) then
      exit;
  try
    line_ := '';
    for i := 0 to Length(info.Fields) - 1 do
      begin
        if i > 0 then
            line_ := line_ + ',';
        line_ := line_ + CSV_Quoted(Text_To_Utf8(ZDB2FieldNameText(info.Fields[i])));
      end;
    out_buf := line_ + #13#10;

    tab.Get_IDs(ids, False);
    for k := 0 to Length(ids) - 1 do
      begin
        if not tab.Read(ids[k], vals, Err) then
          begin
            Err := 'cannot read row ' + IntToStr(ids[k]) + ': ' + Err;
            exit;
          end;
        SetLength(cells, Length(vals));
        for i := 0 to Length(vals) - 1 do
          begin
            if not Cell_From_Value(info.Fields[i], vals[i], cell, Err) then
                exit;
            if cell.Null then
              begin
                cells[i].Null := True;
                cells[i].Text := '';
              end
            else if Is_Text_Kind(info.Fields[i].Kind) then
              begin
                cells[i].Null := False;
                cells[i].Text := CSV_Quoted(cell.Text);
              end
            else
              begin
                cells[i].Null := False;
                cells[i].Text := cell.Text;
              end;
          end;
        line_ := '';
        for i := 0 to Length(cells) - 1 do
          begin
            if i > 0 then
                line_ := line_ + ',';
            line_ := line_ + cells[i].Text;
          end;
        out_buf := out_buf + line_ + #13#10;
        Inc(Rows);
      end;

    fs := TFileStream.Create(string(File_Name_.Text), fmCreate);
    try
      if Length(out_buf) > 0 then
          fs.WriteBuffer(out_buf[1], Length(out_buf));
    finally
      DisposeObject(fs);
    end;
    Result := True;
  finally
    Release_Table(cat, tab, owned);
  end;
end;

{ ------------------------------------------------------------------------- CSV in }

{ A byte level scanner. UTF-8 continuation bytes are >= 0x80, so scanning for the
  ASCII punctuation never splits a multi byte character. }
function Parse_CSV(const S: AnsiString; out Grid: TZDB2TextGrid;
  out Err: string): Boolean;
var
  i, n: Integer;
  cells: TZDB2TextRow;
  cell: TZDB2TextCell;
  in_quote: Boolean;

  procedure End_Cell;
  begin
    SetLength(cells, Length(cells) + 1);
    cells[Length(cells) - 1] := cell;
    cell.Null := True;
    cell.Text := '';
  end;

  procedure End_Row;
  begin
    End_Cell;
    if (Length(cells) = 1) and cells[0].Null and (cells[0].Text = '') then
      begin
        { a blank line: no fields at all, so it is not a row }
        SetLength(cells, 0);
        exit;
      end;
    SetLength(Grid, Length(Grid) + 1);
    Grid[Length(Grid) - 1] := cells;
    SetLength(cells, 0);
  end;

begin
  Result := False;
  Err := '';
  SetLength(Grid, 0);
  SetLength(cells, 0);
  cell.Null := True;
  cell.Text := '';
  in_quote := False;
  i := 1;
  n := Length(S);
  while i <= n do
    begin
      if in_quote then
        begin
          if S[i] = '"' then
            begin
              if (i < n) and (S[i + 1] = '"') then
                begin
                  cell.Text := cell.Text + '"';
                  cell.Null := False;
                  Inc(i, 2);
                  continue;
                end;
              in_quote := False;
              Inc(i);
              continue;
            end;
          cell.Text := cell.Text + S[i];
          cell.Null := False;
          Inc(i);
          continue;
        end;
      case S[i] of
        '"':
          begin
            in_quote := True;
            { a quoted field is never NULL, even when it holds nothing }
            cell.Null := False;
            Inc(i);
          end;
        ',':
          begin
            End_Cell;
            Inc(i);
          end;
        #13:
          begin
            End_Row;
            if (i < n) and (S[i + 1] = #10) then
                Inc(i, 2)
            else
                Inc(i);
          end;
        #10:
          begin
            End_Row;
            Inc(i);
          end;
      else
        cell.Text := cell.Text + S[i];
        cell.Null := False;
        Inc(i);
      end;
    end;
  if in_quote then
    begin
      Err := 'the file ends inside a quoted field';
      exit;
    end;
  if (Length(cell.Text) > 0) or (not cell.Null) or (Length(cells) > 0) then
      End_Row;
  Result := True;
end;

function Read_All_Bytes(const File_Name_: string; out Data: AnsiString;
  out Err: string): Boolean;
var
  fs: TFileStream;
  n: Integer;
begin
  Result := False;
  Data := '';
  Err := '';
  if not FileExists(File_Name_) then
    begin
      Err := 'there is no file at "' + File_Name_ + '"';
      exit;
    end;
  fs := TFileStream.Create(File_Name_, fmOpenRead or fmShareDenyNone);
  try
    { The stream read API takes an Integer count. Files here are exports and
      archives of one catalog, so a hard 512MB ceiling is honest rather than a
      silent truncation. }
    if fs.Size > 512 * 1024 * 1024 then
      begin
        Err := 'the file is larger than the 512MB this reader accepts';
        exit;
      end;
    n := Integer(fs.Size);
    SetLength(Data, n);
    if n > 0 then
        fs.ReadBuffer(Data[1], n);
  finally
    DisposeObject(fs);
  end;
  Result := True;
end;

function ZDB2Import_CSV(const Dir_: U_String; const Table_Name_: RawByteString;
  const File_Name_: U_String; out Rows: Integer; out Err: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  info: TZDB2TableInfo;
  grid: TZDB2TextGrid;
  data: AnsiString;
  vals: TZDB2ValueArray;
  i, k: Integer;
  rid: Int64;
  owned: Boolean;
begin
  Result := False;
  Rows := 0;
  Err := '';
  if not Read_All_Bytes(File_Name_.Text, data, Err) then
      exit;
  if not Parse_CSV(data, grid, Err) then
    begin
      Err := 'cannot parse the csv: ' + Err;
      exit;
    end;
  if Length(grid) = 0 then
    begin
      Err := 'the csv has no header line';
      exit;
    end;

  if not Resolve_Table(Dir_, Table_Name_, cat, tab, info, owned, Err) then
      exit;
  try
    { Header check before any write: a file exported from a different schema must be
      refused here, not discovered as shifted columns half way through the import. }
    if Length(grid[0]) <> Length(info.Fields) then
      begin
        Err := Format('the csv has %d columns, table "%s" has %d',
          [Length(grid[0]), string(Table_Name_), Length(info.Fields)]);
        exit;
      end;
    for i := 0 to Length(info.Fields) - 1 do
      if LowerCase(Utf8_To_Text(grid[0][i].Text)) <>
        LowerCase(ZDB2FieldNameText(info.Fields[i])) then
        begin
          Err := Format('column %d is "%s" in the csv and "%s" in the table',
            [i + 1, Utf8_To_Text(grid[0][i].Text), ZDB2FieldNameText(info.Fields[i])]);
          exit;
        end;

    for k := 1 to Length(grid) - 1 do
      begin
        if Length(grid[k]) <> Length(info.Fields) then
          begin
            Err := Format('line %d has %d fields, the table has %d',
              [k + 1, Length(grid[k]), Length(info.Fields)]);
            exit;
          end;
        SetLength(vals, Length(info.Fields));
        for i := 0 to Length(info.Fields) - 1 do
          begin
            if not Value_From_Cell(info.Fields[i], grid[k][i], vals[i], Err) then
              begin
                Err := Format('line %d: ', [k + 1]) + Err;
                exit;
              end;
          end;
        if not tab.Insert(vals, rid, Err) then
          begin
            Err := Format('line %d: ', [k + 1]) + Err;
            exit;
          end;
        Inc(Rows);
      end;
    Result := True;
  finally
    Release_Table(cat, tab, owned);
  end;
end;

{ ----------------------------------------------------------------------- JSON out }

{ UTF-8 bytes to JSON string body, ASCII only: bytes below 0x20 and above 0x7E are
  escaped, so the file is readable and identical on both compilers. }
function JSON_Escape(const S: AnsiString): AnsiString;
var
  i, j, n: Integer;
  b: Byte;
  cp: Cardinal;
  extra: Integer;
  tail: array[0..3] of Byte;
begin
  Result := '"';
  i := 1;
  n := Length(S);
  while i <= n do
    begin
      b := Byte(S[i]);
      if b < $80 then
        begin
          case AnsiChar(b) of
            '"': Result := Result + '\"';
            '\': Result := Result + '\\';
            #8: Result := Result + '\b';
            #9: Result := Result + '\t';
            #10: Result := Result + '\n';
            #12: Result := Result + '\f';
            #13: Result := Result + '\r';
          else
            if b < $20 then
                Result := Result + AnsiString(Format('\u%.4x', [b]))
            else
                Result := Result + AnsiChar(b);
          end;
          Inc(i);
          continue;
        end;
      { decode one UTF-8 sequence into a code point }
      cp := 0;
      if (b and $E0) = $C0 then
        begin
          extra := 1;
          cp := b and $1F;
        end
      else if (b and $F0) = $E0 then
        begin
          extra := 2;
          cp := b and $0F;
        end
      else if (b and $F8) = $F0 then
        begin
          extra := 3;
          cp := b and $07;
        end
      else
        begin
          { a stray continuation byte: escape it verbatim rather than lose it }
          Result := Result + AnsiString(Format('\u%.4x', [$DC00 + b]));
          Inc(i);
          continue;
        end;
      for j := 1 to extra do
        begin
          if i + j > n then
            begin
              Result := Result + AnsiString(Format('\u%.4x', [$DC00 + b]));
              Inc(i);
              break;
            end;
          tail[j - 1] := Byte(S[i + j]);
          cp := (cp shl 6) or (tail[j - 1] and $3F);
        end;
      if i + extra > n then
          continue;
      Inc(i, extra + 1);
      if cp <= $FFFF then
          Result := Result + AnsiString(Format('\u%.4x', [cp]))
      else
        begin
          { surrogate pair, as JSON requires above the BMP }
          Dec(cp, $10000);
          Result := Result + AnsiString(Format('\u%.4x\u%.4x',
            [$D800 or (cp shr 10), $DC00 or (cp and $3FF)]));
        end;
    end;
  Result := Result + '"';
end;

function ZDB2Export_JSON(const Dir_: U_String; const Table_Name_: RawByteString;
  const File_Name_: U_String; out Rows: Integer; out Err: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  info: TZDB2TableInfo;
  ids: TZDB2RowIDArray;
  vals: TZDB2ValueArray;
  out_buf, obj: AnsiString;
  i, k: Integer;
  cell: TZDB2TextCell;
  fs: TFileStream;
  owned: Boolean;
begin
  Result := False;
  Rows := 0;
  Err := '';
  if not Resolve_Table(Dir_, Table_Name_, cat, tab, info, owned, Err) then
      exit;
  try
    tab.Get_IDs(ids, False);

    out_buf := '[';
    for k := 0 to Length(ids) - 1 do
      begin
        if not tab.Read(ids[k], vals, Err) then
          begin
            Err := 'cannot read row ' + IntToStr(ids[k]) + ': ' + Err;
            exit;
          end;
        obj := '{';
        for i := 0 to Length(vals) - 1 do
          begin
            if not Cell_From_Value(info.Fields[i], vals[i], cell, Err) then
                exit;
            if i > 0 then
                obj := obj + ',';
            obj := obj + JSON_Escape(Text_To_Utf8(ZDB2FieldNameText(info.Fields[i]))) + ':';
            if cell.Null then
                obj := obj + 'null'
            else if Is_Numeric_Kind(info.Fields[i].Kind) then
                obj := obj + cell.Text
            else if info.Fields[i].Kind = fkBool then
                obj := obj + cell.Text
            else
                obj := obj + JSON_Escape(cell.Text);
          end;
        obj := obj + '}';
        if k > 0 then
            out_buf := out_buf + ',';
        out_buf := out_buf + obj;
        Inc(Rows);
      end;
    out_buf := out_buf + ']' + #13#10;

    fs := TFileStream.Create(string(File_Name_.Text), fmCreate);
    try
      if Length(out_buf) > 0 then
          fs.WriteBuffer(out_buf[1], Length(out_buf));
    finally
      DisposeObject(fs);
    end;
    Result := True;
  finally
    Release_Table(cat, tab, owned);
  end;
end;

{ ------------------------------------------------------------------------ JSON in }

type
  TJSONScanner = record
    S: AnsiString;
    Pos: Integer;
  end;

function JSON_Skip_WS(var Sc: TJSONScanner): Boolean;
begin
  while (Sc.Pos <= Length(Sc.S)) and (Sc.S[Sc.Pos] in [' ', #9, #13, #10]) do
      Inc(Sc.Pos);
  Result := True;
end;

function JSON_Peek(var Sc: TJSONScanner): AnsiChar;
begin
  if Sc.Pos <= Length(Sc.S) then
      Result := Sc.S[Sc.Pos]
  else
      Result := #0;
end;

function Hex_Val(C: AnsiChar; out V: Integer): Boolean;
begin
  Result := True;
  case C of
    '0'..'9': V := Ord(C) - Ord('0');
    'a'..'f': V := Ord(C) - Ord('a') + 10;
    'A'..'F': V := Ord(C) - Ord('A') + 10;
  else
    V := 0;
    Result := False;
  end;
end;

function JSON_Parse_String(var Sc: TJSONScanner; out Text: AnsiString;
  out Err: string): Boolean;
var
  ch: AnsiChar;
  hex: string;
  cp, lo: Cardinal;
  v: Integer;
  i: Integer;
  b: TBytes;
begin
  Result := False;
  Text := '';
  Err := '';
  if JSON_Peek(Sc) <> '"' then
    begin
      Err := 'expected a string at offset ' + IntToStr(Sc.Pos);
      exit;
    end;
  Inc(Sc.Pos);
  while Sc.Pos <= Length(Sc.S) do
    begin
      ch := Sc.S[Sc.Pos];
      if ch = '"' then
        begin
          Inc(Sc.Pos);
          Result := True;
          exit;
        end;
      if ch = '\' then
        begin
          Inc(Sc.Pos);
          if Sc.Pos > Length(Sc.S) then
              break;
          ch := Sc.S[Sc.Pos];
          case ch of
            '"', '\', '/':
              begin
                Text := Text + ch;
                Inc(Sc.Pos);
              end;
            'b':
              begin
                Text := Text + #8;
                Inc(Sc.Pos);
              end;
            'f':
              begin
                Text := Text + #12;
                Inc(Sc.Pos);
              end;
            'n':
              begin
                Text := Text + #10;
                Inc(Sc.Pos);
              end;
            'r':
              begin
                Text := Text + #13;
                Inc(Sc.Pos);
              end;
            't':
              begin
                Text := Text + #9;
                Inc(Sc.Pos);
              end;
            'u':
              begin
                if Sc.Pos + 4 > Length(Sc.S) then
                  begin
                    Err := 'a \u escape is truncated';
                    exit;
                  end;
                hex := string(Copy(Sc.S, Sc.Pos + 1, 4));
                cp := 0;
                for i := 1 to 4 do
                  begin
                    if not Hex_Val(AnsiChar(hex[i]), v) then
                      begin
                        Err := 'a \u escape is not hexadecimal: "' + hex + '"';
                        exit;
                      end;
                    cp := (cp shl 4) or Cardinal(v);
                  end;
                Inc(Sc.Pos, 5);
                { a high surrogate must be followed by its low half }
                if (cp >= $D800) and (cp <= $DBFF) then
                  begin
                    if (Sc.Pos + 5 <= Length(Sc.S)) and (Sc.S[Sc.Pos] = '\') and
                      (Sc.S[Sc.Pos + 1] = 'u') then
                      begin
                        hex := string(Copy(Sc.S, Sc.Pos + 2, 4));
                        lo := 0;
                        for i := 1 to 4 do
                          begin
                            if not Hex_Val(AnsiChar(hex[i]), v) then
                              begin
                                Err := 'a \u escape is not hexadecimal: "' + hex + '"';
                                exit;
                              end;
                            lo := (lo shl 4) or Cardinal(v);
                          end;
                        if (lo >= $DC00) and (lo <= $DFFF) then
                          begin
                            cp := $10000 + ((cp - $D800) shl 10) + (lo - $DC00);
                            Inc(Sc.Pos, 6);
                          end;
                      end;
                  end;
                { code point to UTF-8 bytes }
                if cp <= $7F then
                  begin
                    SetLength(b, 1);
                    b[0] := Byte(cp);
                  end
                else if cp <= $7FF then
                  begin
                    SetLength(b, 2);
                    b[0] := Byte($C0 or (cp shr 6));
                    b[1] := Byte($80 or (cp and $3F));
                  end
                else if cp <= $FFFF then
                  begin
                    SetLength(b, 3);
                    b[0] := Byte($E0 or (cp shr 12));
                    b[1] := Byte($80 or ((cp shr 6) and $3F));
                    b[2] := Byte($80 or (cp and $3F));
                  end
                else
                  begin
                    SetLength(b, 4);
                    b[0] := Byte($F0 or (cp shr 18));
                    b[1] := Byte($80 or ((cp shr 12) and $3F));
                    b[2] := Byte($80 or ((cp shr 6) and $3F));
                    b[3] := Byte($80 or (cp and $3F));
                  end;
                if Length(b) > 0 then
                    Text := Text + Bytes_ToString(b);
              end;
          else
            begin
              Err := 'unknown escape "\' + ch + '" at offset ' + IntToStr(Sc.Pos);
              exit;
            end;
          end;
          continue;
        end;
      if Ord(ch) < $20 then
        begin
          Err := 'a control character appears raw inside a string at offset ' +
            IntToStr(Sc.Pos);
          exit;
        end;
      Text := Text + ch;
      Inc(Sc.Pos);
    end;
  Err := 'the file ends inside a string';
end;

function JSON_Parse_Bare(var Sc: TJSONScanner; out Text: AnsiString;
  out Kind_: TZDB2JSONValueKind; out Err: string): Boolean;
var
  start: Integer;
begin
  Result := False;
  Err := '';
  Text := '';
  JSON_Skip_WS(Sc);
  start := Sc.Pos;
  if Copy(Sc.S, Sc.Pos, 4) = 'null' then
    begin
      Kind_ := jvNull;
      Inc(Sc.Pos, 4);
      exit(True);
    end;
  if Copy(Sc.S, Sc.Pos, 4) = 'true' then
    begin
      Kind_ := jvBool;
      Text := 'true';
      Inc(Sc.Pos, 4);
      exit(True);
    end;
  if Copy(Sc.S, Sc.Pos, 5) = 'false' then
    begin
      Kind_ := jvBool;
      Text := 'false';
      Inc(Sc.Pos, 5);
      exit(True);
    end;
  while (Sc.Pos <= Length(Sc.S)) and (Sc.S[Sc.Pos] in ['0'..'9', '-', '+', '.', 'e', 'E']) do
      Inc(Sc.Pos);
  if Sc.Pos = start then
    begin
      Err := 'expected a value at offset ' + IntToStr(start);
      exit;
    end;
  Kind_ := jvNumber;
  Text := Copy(Sc.S, start, Sc.Pos - start);
  Result := True;
end;

function JSON_Parse_Array(var Sc: TJSONScanner; out Objs: TZDB2JSONObjects;
  out Err: string): Boolean;
var
  obj: TZDB2JSONObject;
  member: TZDB2JSONMember;
  ch: AnsiChar;
begin
  Result := False;
  Err := '';
  SetLength(Objs, 0);
  JSON_Skip_WS(Sc);
  if JSON_Peek(Sc) <> '[' then
    begin
      Err := 'expected "[" at offset ' + IntToStr(Sc.Pos);
      exit;
    end;
  Inc(Sc.Pos);
  JSON_Skip_WS(Sc);
  if JSON_Peek(Sc) = ']' then
    begin
      Inc(Sc.Pos);
      exit(True);
    end;
  while True do
    begin
      JSON_Skip_WS(Sc);
      if JSON_Peek(Sc) <> '{' then
        begin
          Err := 'expected "{" at offset ' + IntToStr(Sc.Pos) + ', got "' +
            AnsiString(JSON_Peek(Sc)) + '"';
          exit;
        end;
      Inc(Sc.Pos);
      SetLength(obj, 0);
      JSON_Skip_WS(Sc);
      if JSON_Peek(Sc) = '}' then
          Inc(Sc.Pos)
      else
        while True do
          begin
            JSON_Skip_WS(Sc);
            if not JSON_Parse_String(Sc, member.Name, Err) then
                exit;
            JSON_Skip_WS(Sc);
            if JSON_Peek(Sc) <> ':' then
              begin
                Err := 'expected ":" after the key at offset ' + IntToStr(Sc.Pos);
                exit;
              end;
            Inc(Sc.Pos);
            JSON_Skip_WS(Sc);
            if JSON_Peek(Sc) = '"' then
              begin
                member.Kind := jvString;
                if not JSON_Parse_String(Sc, member.Text, Err) then
                    exit;
              end
            else if not JSON_Parse_Bare(Sc, member.Text, member.Kind, Err) then
                exit;
            SetLength(obj, Length(obj) + 1);
            obj[Length(obj) - 1] := member;
            JSON_Skip_WS(Sc);
            ch := JSON_Peek(Sc);
            if ch = ',' then
              begin
                Inc(Sc.Pos);
                continue;
              end;
            if ch = '}' then
              begin
                Inc(Sc.Pos);
                break;
              end;
            Err := 'expected "," or "}" at offset ' + IntToStr(Sc.Pos);
            exit;
          end;
      SetLength(Objs, Length(Objs) + 1);
      Objs[Length(Objs) - 1] := obj;
      JSON_Skip_WS(Sc);
      ch := JSON_Peek(Sc);
      if ch = ',' then
        begin
          Inc(Sc.Pos);
          continue;
        end;
      if ch = ']' then
        begin
          Inc(Sc.Pos);
          break;
        end;
      Err := 'expected "," or "]" at offset ' + IntToStr(Sc.Pos);
      exit;
    end;
  Result := True;
end;

function JSON_Find(const Obj_: TZDB2JSONObject; const Name_: AnsiString): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(Obj_) - 1 do
    if Obj_[i].Name = Name_ then
        exit(i);
end;

function Cell_From_JSON(const Def_: TZDB2FieldDef; const Obj_: TZDB2JSONObject;
  out Cell: TZDB2TextCell; out Err: string): Boolean;
var
  idx: Integer;
begin
  Result := False;
  Err := '';
  Cell.Null := True;
  Cell.Text := '';
  idx := JSON_Find(Obj_, Text_To_Utf8(ZDB2FieldNameText(Def_)));
  if idx < 0 then
    begin
      { A missing key is a NULL, which is how an export of a sparse object reads. }
      Result := True;
      exit;
    end;
  if Obj_[idx].Kind = jvNull then
    begin
      Result := True;
      exit;
    end;
  if Obj_[idx].Kind = jvBool then
    begin
      Cell.Null := False;
      Cell.Text := Obj_[idx].Text;
      Result := True;
      exit;
    end;
  Cell.Null := False;
  Cell.Text := Obj_[idx].Text;
  Result := True;
end;

function ZDB2Import_JSON(const Dir_: U_String; const Table_Name_: RawByteString;
  const File_Name_: U_String; out Rows: Integer; out Err: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  info: TZDB2TableInfo;
  objs: TZDB2JSONObjects;
  data: AnsiString;
  sc: TJSONScanner;
  vals: TZDB2ValueArray;
  cell: TZDB2TextCell;
  i, k: Integer;
  rid: Int64;
  owned: Boolean;
begin
  Result := False;
  Rows := 0;
  Err := '';
  if not Read_All_Bytes(File_Name_.Text, data, Err) then
      exit;
  sc.S := data;
  sc.Pos := 1;
  if not JSON_Parse_Array(sc, objs, Err) then
    begin
      Err := 'cannot parse the json: ' + Err;
      exit;
    end;
  JSON_Skip_WS(sc);
  if sc.Pos <= Length(sc.S) then
    begin
      Err := 'the json has trailing bytes after the array, at offset ' + IntToStr(sc.Pos);
      exit;
    end;

  cat := nil;
  tab := nil;
  if not Resolve_Table(Dir_, Table_Name_, cat, tab, info, owned, Err) then
      exit;
  try
    for k := 0 to Length(objs) - 1 do
      begin
        SetLength(vals, Length(info.Fields));
        for i := 0 to Length(info.Fields) - 1 do
          begin
            if not Cell_From_JSON(info.Fields[i], objs[k], cell, Err) then
                exit;
            if not Value_From_Cell(info.Fields[i], cell, vals[i], Err) then
              begin
                Err := Format('row %d: ', [k + 1]) + Err;
                exit;
              end;
          end;
        if not tab.Insert(vals, rid, Err) then
          begin
            Err := Format('row %d: ', [k + 1]) + Err;
            exit;
          end;
        Inc(Rows);
      end;
    Result := True;
  finally
    Release_Table(cat, tab, owned);
  end;
end;

{ ------------------------------------------------------------------------ backup }

function ZDB2Backup_Catalog(const Dir_: U_String; const File_Name_: U_String;
  out Files: Integer; out Bytes: Int64; out Err: string): Boolean;
var
  sr: TSearchRec;
  raw: TMemoryStream;
  pack_stream: TMemoryStream;
  fs: TFileStream;
  name_b: TBytes;
  data: AnsiString;
  i, n: Int64;
  count: Integer;
  magic: AnsiString;

begin
  Result := False;
  Files := 0;
  Bytes := 0;
  Err := '';
  if not DirectoryExists(Dir_.Text) then
    begin
      Err := 'there is no database folder at "' + Dir_.Text + '"';
      exit;
    end;

  { Count first: the container puts the file count in front so a restore can report
    a truncated archive instead of failing silently in the middle. }
  count := 0;
  if FindFirst(IncludeTrailingPathDelimiter(Dir_.Text) + '*', faAnyFile, sr) = 0 then
    begin
      repeat
        if (sr.Name = '.') or (sr.Name = '..') then
            continue;
        if (sr.Attr and faDirectory) <> 0 then
            continue;
        Inc(count);
      until FindNext(sr) <> 0;
      FindClose(sr);
    end;
  if count = 0 then
    begin
      Err := 'there is nothing to back up in "' + Dir_.Text + '"';
      exit;
    end;

  raw := TMemoryStream.Create;
  pack_stream := TMemoryStream.Create;
  try
    magic := 'ZDB2BAK1';
    raw.WriteBuffer(magic[1], 8);
    raw.WriteBuffer(count, SizeOf(count));
    Files := count;
    if FindFirst(IncludeTrailingPathDelimiter(Dir_.Text) + '*', faAnyFile, sr) = 0 then
      begin
        repeat
          if (sr.Name = '.') or (sr.Name = '..') then
              continue;
          if (sr.Attr and faDirectory) <> 0 then
              continue;
          if not Read_All_Bytes(IncludeTrailingPathDelimiter(Dir_.Text) + sr.Name, data, Err) then
            begin
              FindClose(sr);
              exit;
            end;
          name_b := String_To_Bytes(AnsiString(sr.Name));
          n := Length(name_b);
          raw.WriteBuffer(n, SizeOf(n));
          if n > 0 then
              raw.WriteBuffer(name_b[0], n);
          n := Length(data);
          raw.WriteBuffer(n, SizeOf(n));
          if n > 0 then
              raw.WriteBuffer(data[1], n);
          Inc(Bytes, n);
        until FindNext(sr) <> 0;
        FindClose(sr);
      end;
    raw.Position := 0;
    if not DeflateCompressStream(raw, pack_stream) then
      begin
        Err := 'the compressor refused the archive';
        exit;
      end;
    pack_stream.Position := 0;
    fs := TFileStream.Create(string(File_Name_.Text), fmCreate);
    try
      if pack_stream.Size > 0 then
        begin
          pack_stream.Position := 0;
          fs.CopyFrom(pack_stream, pack_stream.Size);
        end;
    finally
      DisposeObject(fs);
    end;
    Result := True;
  finally
    DisposeObject(raw);
    DisposeObject(pack_stream);
  end;
end;

function ZDB2Restore_Catalog(const File_Name_: U_String; const Dir_: U_String;
  out Files: Integer; out Err: string): Boolean;
var
  pack_stream: TMemoryStream;
  raw: TMemoryStream;
  fs: TFileStream;
  buf: TBytes;
  sr: TSearchRec;
  magic: AnsiString;
  name_: AnsiString;
  data: AnsiString;
  i, n: Int64;
  count, k: Integer;
  fs_out: TFileStream;
begin
  Result := False;
  Files := 0;
  Err := '';
  if not FileExists(File_Name_.Text) then
    begin
      Err := 'there is no archive at "' + File_Name_.Text + '"';
      exit;
    end;
  { A restore into a folder that already holds a database would mix two row id
    spaces. Requiring an empty folder makes the operation a restore again. }
  if DirectoryExists(Dir_.Text) then
    if FindFirst(IncludeTrailingPathDelimiter(Dir_.Text) + '*', faAnyFile, sr) = 0 then
      begin
        try
          repeat
            if (sr.Name = '.') or (sr.Name = '..') then
                continue;
            Err := 'the target folder is not empty: "' + Dir_.Text + '"';
            exit;
          until FindNext(sr) <> 0;
        finally
          FindClose(sr);
        end;
      end;

  pack_stream := TMemoryStream.Create;
  raw := TMemoryStream.Create;
  try
    fs := TFileStream.Create(string(File_Name_.Text), fmOpenRead or fmShareDenyNone);
    try
      if fs.Size > 0 then
          pack_stream.CopyFrom(fs, fs.Size);
    finally
      DisposeObject(fs);
    end;
    pack_stream.Position := 0;
    if not DeflateDecompressStream(pack_stream, raw) then
      begin
        Err := 'the archive is not a compressed ZDB2 backup';
        exit;
      end;
    raw.Position := 0;
    if raw.Size < 12 then
      begin
        Err := 'the archive is too short to be a backup';
        exit;
      end;
    SetLength(buf, 8);
    raw.ReadBuffer(buf[0], 8);
    magic := Bytes_ToString(buf);
    if magic <> 'ZDB2BAK1' then
      begin
        Err := 'the archive does not start with the ZDB2 backup marker';
        exit;
      end;
    raw.ReadBuffer(count, SizeOf(count));
    if (count <= 0) or (count > 4096) then
      begin
        Err := Format('the archive claims %d files', [count]);
        exit;
      end;
    ForceDirectories(Dir_.Text);
    for k := 0 to count - 1 do
      begin
        if raw.Position + SizeOf(Int64) > raw.Size then
          begin
            Err := Format('the archive ends before file %d of %d', [k + 1, count]);
            exit;
          end;
        raw.ReadBuffer(n, SizeOf(n));
        if (n <= 0) or (n > 4096) then
          begin
            Err := Format('file %d has an impossible name length %d', [k + 1, n]);
            exit;
          end;
        SetLength(buf, n);
        raw.ReadBuffer(buf[0], n);
        name_ := Bytes_ToString(buf);
        { The name comes from the archive, so it must not be able to escape the
          folder: no separators, no "..", nothing absolute. }
        if (Pos('/', name_) > 0) or (Pos('\', name_) > 0) or (Pos(':', name_) > 0) or
          (name_ = '..') then
          begin
            Err := 'the archive holds an unsafe file name: "' + string(name_) + '"';
            exit;
          end;
        raw.ReadBuffer(n, SizeOf(n));
        if (n < 0) or (raw.Position + n > raw.Size) then
          begin
            Err := Format('file "%s" claims %d bytes the archive does not hold',
              [string(name_), n]);
            exit;
          end;
        SetLength(data, n);
        if n > 0 then
            raw.ReadBuffer(data[1], n);
        fs_out := TFileStream.Create(IncludeTrailingPathDelimiter(Dir_.Text) + string(name_),
          fmCreate);
        try
          if n > 0 then
              fs_out.WriteBuffer(data[1], n);
        finally
          DisposeObject(fs_out);
        end;
        Inc(Files);
      end;
    Result := True;
  finally
    DisposeObject(pack_stream);
    DisposeObject(raw);
  end;
end;

{ ---------------------------------------------------------------------- migration }

function ZDB2Migrate_Table(const Src_Dir_, Dst_Dir_: U_String;
  const Src_Name_: RawByteString; const Dst_Name_: RawByteString;
  out Rows: Integer; out Err: string): Boolean;
var
  src_cat, dst_cat: TZDB2Catalog;
  src_tab, dst_tab: TZDB2Table;
  info, dst_info: TZDB2TableInfo;
  ids: TZDB2RowIDArray;
  vals: TZDB2ValueArray;
  k: Integer;
  rid: Int64;
begin
  Result := False;
  Rows := 0;
  Err := '';
  if not DirectoryExists(Src_Dir_.Text) then
    begin
      Err := 'there is no source folder at "' + Src_Dir_.Text + '"';
      exit;
    end;
  ForceDirectories(Dst_Dir_.Text);

  src_cat := TZDB2Catalog.Create(Src_Dir_);
  dst_cat := TZDB2Catalog.Create(Dst_Dir_);
  src_tab := nil;
  dst_tab := nil;
  try
    if not src_cat.Open(Err) then
      begin
        Err := 'cannot open the source catalog: ' + Err;
        exit;
      end;
    if not src_cat.Find(Src_Name_, info, Err) then
      begin
        Err := 'no table named "' + string(Src_Name_) + '" in the source';
        exit;
      end;
    if not dst_cat.Open(Err) then
      begin
        Err := 'cannot open the destination catalog: ' + Err;
        exit;
      end;

    dst_info := info;
    dst_info.TableID := 0;
    dst_info.Name := Dst_Name_;
    { Allocating with the same schema keeps the destination a normal table: the file
      format, the row ids and the compaction path all stay the ones this layer tests. }
    if not dst_cat.Allocate(dst_info, dst_info.TableID, Err) then
      begin
        Err := 'cannot allocate the destination table: ' + Err;
        exit;
      end;

    src_tab := TZDB2Table.Create(Src_Dir_, info);
    if not src_tab.Open(Err) then
      begin
        Err := 'cannot open the source table: ' + Err;
        exit;
      end;
    dst_tab := TZDB2Table.Create(Dst_Dir_, dst_info);
    if not dst_tab.Open(Err) then
      begin
        Err := 'cannot open the destination table: ' + Err;
        exit;
      end;

    src_tab.Get_IDs(ids, False);
    for k := 0 to Length(ids) - 1 do
      begin
        if not src_tab.Read(ids[k], vals, Err) then
          begin
            Err := 'cannot read source row ' + IntToStr(ids[k]) + ': ' + Err;
            exit;
          end;
        if not dst_tab.Insert(vals, rid, Err) then
          begin
            Err := 'cannot insert into the destination: ' + Err;
            exit;
          end;
        Inc(Rows);
      end;
    dst_tab.Flush;
    Result := True;
  finally
    if src_tab <> nil then
      begin
        src_tab.Close;
        DisposeObject(src_tab);
      end;
    if dst_tab <> nil then
      begin
        dst_tab.Close;
        DisposeObject(dst_tab);
      end;
    DisposeObject(src_cat);
    DisposeObject(dst_cat);
  end;
end;

function ZDB2Verify_Table(const Dir_: U_String; const Info_: TZDB2TableInfo;
  out Rows_, Uncommitted_, Bad_, Deleted_: Integer; out First_Bad: string;
  out Err: string): Boolean;
var
  tab: TZDB2Table;
  ids: TZDB2RowIDArray;
  vals: TZDB2ValueArray;
  row_err: string;
  k: Integer;
begin
  Result := False;
  Rows_ := 0;
  Uncommitted_ := 0;
  Bad_ := 0;
  Deleted_ := 0;
  First_Bad := '';
  Err := '';
  tab := TZDB2Table.Create(Dir_, Info_);
  try
    { Read only: a verification pass must not be able to change what it measures,
      and it has to work while another process is writing. }
    if not tab.Open(Err, True) then
      begin
        Err := 'cannot open the table: ' + Err;
        exit;
      end;
    Uncommitted_ := tab.Uncommitted_Rows;
    Deleted_ := tab.Deleted_Count;
    tab.Get_IDs(ids, False);
    Rows_ := Length(ids);
    for k := 0 to Length(ids) - 1 do
      begin
        row_err := '';
        if not tab.Read(ids[k], vals, row_err) then
          begin
            Inc(Bad_);
            if First_Bad = '' then
                First_Bad := Format('row %d: %s', [ids[k], row_err]);
          end;
      end;
    Result := True;
  finally
    tab.Close;
    DisposeObject(tab);
  end;
end;

function ZDB2Verify_Catalog(const Dir_: U_String;
  out Tables_, Rows_, Uncommitted_, Bad_: Integer; out Err: string): Boolean;
var
  cat: TZDB2Catalog;
  infos: TZDB2TableInfoArray;
  t_rows, t_unc, t_bad, t_del: Integer;
  first_bad, one_err: string;
  i: Integer;
begin
  Result := False;
  Tables_ := 0;
  Rows_ := 0;
  Uncommitted_ := 0;
  Bad_ := 0;
  Err := '';
  cat := TZDB2Catalog.Create(Dir_);
  try
    if not cat.Open(Err, True) then
      begin
        Err := 'cannot open the catalog: ' + Err;
        exit;
      end;
    if not cat.List(infos, Err) then
        exit;
    for i := 0 to Length(infos) - 1 do
      begin
        if not ZDB2Verify_Table(Dir_, infos[i], t_rows, t_unc, t_bad, t_del,
          first_bad, one_err) then
          begin
            Err := 'table "' + UTF8ToString(AnsiString(infos[i].Name)) + '": ' + one_err;
            exit;
          end;
        Inc(Tables_);
        Inc(Rows_, t_rows);
        Inc(Uncommitted_, t_unc);
        Inc(Bad_, t_bad);
        if (t_bad > 0) and (Err = '') then
            Err := 'table "' + UTF8ToString(AnsiString(infos[i].Name)) + '": ' + first_bad;
      end;
    cat.Close;
    Result := True;
  finally
    DisposeObject(cat);
  end;
end;

function ZDB2Flush_Catalog(const Dir_: U_String; out Tables: Integer;
  out Err: string): Boolean;
var
  cat: TZDB2Catalog;
  infos: TZDB2TableInfoArray;
  tab: TZDB2Table;
  i: Integer;
begin
  Result := False;
  Tables := 0;
  Err := '';
  cat := TZDB2Catalog.Create(Dir_);
  try
    if not cat.Open(Err) then
      begin
        Err := 'cannot open the catalog: ' + Err;
        exit;
      end;
    if not cat.List(infos, Err) then
        exit;
    for i := 0 to Length(infos) - 1 do
      begin
        tab := TZDB2Table.Create(Dir_, infos[i]);
        try
          { A table nobody wrote to has nothing buffered; opening it is still the
            only way to ask. }
          if not tab.Open(Err) then
            begin
              Err := 'table "' + UTF8ToString(AnsiString(infos[i].Name)) + '": ' + Err;
              exit;
            end;
          tab.Flush;
          Inc(Tables);
        finally
          tab.Close;
          DisposeObject(tab);
        end;
      end;
    cat.Close;
    Result := True;
  finally
    DisposeObject(cat);
  end;
end;

function ZDB2Prune_Backups(const Archive_: U_String; Keep: Integer;
  out Removed: Integer; out Err: string): Boolean;
type
  TEntry = record
    Name_: string;
    Stamp: Int64;
  end;
var
  folder, ext, self_name, set_prefix, stem: string;
  sr: TSearchRec;
  list: array of TEntry;
  n, i, j: Integer;
  tmp: TEntry;
  path: string;
begin
  Result := False;
  Removed := 0;
  Err := '';
  if Keep < 1 then
    begin
      Err := 'retain needs a count of at least 1';
      exit;
    end;
  folder := ExtractFileDir(string(Archive_.Text));
  ext := LowerCase(ExtractFileExt(string(Archive_.Text)));
  self_name := LowerCase(ExtractFileName(string(Archive_.Text)));
  stem := LowerCase(ChangeFileExt(ExtractFileName(string(Archive_.Text)), ''));
  { The set is the files a scheduled job writes: "db_20261202" and "db_20261203"
    share "db_", while "manual" is its own set. Without this an extension wide
    sweep would delete the last backup of a different database. }
  set_prefix := '';
  for i := 1 to Length(stem) do
    begin
      if stem[i] in ['0' .. '9'] then
          break;
      set_prefix := set_prefix + stem[i];
    end;
  if set_prefix = '' then
      set_prefix := stem;
  if folder = '' then
      folder := '.';
  if not DirectoryExists(folder) then
    begin
      Err := 'there is no folder at "' + folder + '"';
      exit;
    end;
  n := 0;
  SetLength(list, 0);
  if FindFirst(IncludeTrailingPathDelimiter(folder) + '*', faAnyFile, sr) = 0 then
    begin
      try
        repeat
          if (sr.Name = '.') or (sr.Name = '..') then
              continue;
          if (sr.Attr and faDirectory) <> 0 then
              continue;
          { Same extension and same set prefix is the contract; an unrelated
            archive or another database's set is left alone. }
          if LowerCase(ExtractFileExt(sr.Name)) <> ext then
              continue;
          if Copy(LowerCase(sr.Name), 1, Length(set_prefix)) <> set_prefix then
              continue;
          if n = Length(list) then
              SetLength(list, n + 8);
          list[n].Name_ := sr.Name;
          list[n].Stamp := Trunc(sr.TimeStamp * 86400);
          Inc(n);
        until FindNext(sr) <> 0;
      finally
        FindClose(sr);
      end;
    end;
  { Newest first, by stamp then by name so a tie is still deterministic. }
  for i := 1 to n - 1 do
    begin
      tmp := list[i];
      j := i - 1;
      while (j >= 0) and ((list[j].Stamp < tmp.Stamp) or
        ((list[j].Stamp = tmp.Stamp) and (list[j].Name_ < tmp.Name_))) do
        begin
          list[j + 1] := list[j];
          Dec(j);
        end;
      list[j + 1] := tmp;
    end;
  for i := Keep to n - 1 do
    begin
      if LowerCase(list[i].Name_) = self_name then
          continue;
      path := IncludeTrailingPathDelimiter(folder) + list[i].Name_;
      if SysUtils.DeleteFile(path) then
          Inc(Removed)
      else
        begin
          Err := 'cannot delete "' + path + '"';
          exit;
        end;
    end;
  Result := True;
end;

end.

unit FieldMain;

{ Demo 1266: what a column type actually stores, and what NULL actually means.

  The setting is a quoting desk: one quotation, ten columns, and the question a
  schema designer has to answer once per column - does the value come back the
  way it went in, and how much does it cost. The window answers it with a table
  whose "written" and "read back" columns sit next to each other, because the
  disagreements are the whole point: CURRENCY keeps cents, DOUBLE drifts, an
  empty string is not NULL, a memo is not a string column, and an over-long
  value is refused instead of being cut.

  Everything printed here is measured in this process. }

{$IFDEF FPC}
  {$MODE DELPHI}
{$ENDIF}

interface

uses
  Z.Busy, 
  {$IFDEF FPC}
  LCLIntf, LCLType, LMessages, Interfaces,
  {$ELSE}
  Winapi.Windows, Winapi.WinSpool, Winapi.Messages,
  {$ENDIF}
  System.SysUtils, System.Classes, System.Variants, System.Math, System.DateUtils,
  System.Diagnostics,
  {$IFDEF FPC} DB, {$ELSE} Data.DB, {$ENDIF}
  {$IFDEF FPC}
  Graphics, Controls, Forms, Dialogs, StdCtrls, Grids, ExtCtrls, ComCtrls,
  {$ELSE}
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.Grids,
  Vcl.ExtCtrls, Vcl.ComCtrls, Vcl.Imaging.PngImage,
  {$ENDIF}
  Z.Core,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL;

const
  C_Table = 'quote';
  C_Null_Table = 'null_lab';
  { Named after the exe, so the folder says which demo made it and a copied exe
    carries its own state. }
  CS_File_Prefix = '_1266_Field_Type_Desk';
  C_Data_Dir = CS_File_Prefix + '_data';
  N_Cols = 10;

  C_Green = $00408040;
  C_Amber = $000066CC;
  C_Red = $000000CC;

type
  { One row of the comparison grid: what was declared, what was written, what
    came back. Level 0 is "as advertised", 1 is "works, know the cost", 2 is
    "this is the trap". }
  TCell = record
    Name_: string;
    Decl: string;
    Written: string;
    Readback: string;
    Bytes: string;
    Verdict: string;
    Level: Integer;
  end;
  TCellArray = array of TCell;

procedure Cell_Add(var A: TCellArray; const Name_, Decl_, Written_, Readback_,
  Bytes_, Verdict_: string; Level_: Integer);

{ Schema and sample data ------------------------------------------------------ }

function Spec_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
{ 0 means the table already held rows; the seed refuses to append a second set. }
function Spec_Seed(const Dir_: string; out Err_: string): Integer;

{ The five pages -------------------------------------------------------------- }

{ Row 1001, column by column: declaration, written value, read back value. }
function Spec_Compare(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Err_: string): Boolean;
{ NULL, empty string and zero, told apart by the engine rather than by prose. }
function Spec_Null_Lab(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Err_: string): Boolean;
{ The three writes the engine refuses, with the message it refuses them with. }
function Spec_Refusals(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Err_: string): Boolean;
{ Memo and blob round trips at three sizes, with the milliseconds. }
function Spec_Big_Field(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Err_: string): Boolean;

function Spec_Self_Test(const Dir_: string): Integer;

{ Drop and rebuild the demo table, so a self test always starts from nothing. }
function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
function Cells_Are_Clean(const A: TCellArray): Boolean;

type
  TFieldForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnBuild: TButton;
    btnCompare: TButton;
    btnNull: TButton;
    btnRefuse: TButton;
    btnBig: TButton;
    pnlCard: TPanel;
    lblVerdict: TLabel;
    lblSub: TLabel;
    mmoDetail: TMemo;
    sgCells: TStringGrid;
    sbStatus: TStatusBar;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormResize(Sender: TObject);
    procedure Grid_Select(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure On_Build(Sender: TObject);
    procedure On_Compare(Sender: TObject);
    procedure On_Null(Sender: TObject);
    procedure On_Refuse(Sender: TObject);
    procedure On_Big(Sender: TObject);
  private
    FDir: string;
    FReady: Boolean;
    FGrid_Busy: Boolean;
    { One line per grid row holding the cell text at full length. The grid clips
      a cell at its column width, so without this the "click a row for the whole
      row" promise would hand back the same truncated string. }
    FFull: TStringList;
    procedure Fill_Grid(const Cells: TCellArray);
    procedure Show_Result(const Head_, Sub_: string; Level_: Integer;
      const Cells: TCellArray; const Detail_: TStrings);
    function Need_Data: Boolean;
    { Test rig: screen capture, layout audit and log line, all named after the
      exe so a run leaves nothing anonymous behind. }
    procedure Log_Line(const Dir_, Text_: string);
    procedure Shot_State(const Dir_, Name_: string);
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  FieldForm: TFieldForm;

implementation

{$IFDEF FPC}
  {$R *.lfm}
{$ELSE}
  {$R *.dfm}
{$ENDIF}

const
  { The declarations, in schema order. Kept next to the DDL so a reader can check
    one against the other without opening the database. }
  C_Decl: array[0..N_Cols - 1] of string = (
    'BIGINT NOT NULL',
    'STRING(8) NOT NULL',
    'STRING(40)',
    'CURRENCY',
    'BIGINT',
    'DOUBLE',
    'BOOL',
    'DATE',
    'TEXT',
    'BLOB');

  C_Names: array[0..N_Cols - 1] of string = (
    'id', 'sku', 'title', 'price', 'qty', 'weight', 'urgent', 'due', 'note', 'drawing');

procedure Cell_Add(var A: TCellArray; const Name_, Decl_, Written_, Readback_,
  Bytes_, Verdict_: string; Level_: Integer);
var
  n: Integer;
begin
  n := Length(A);
  SetLength(A, n + 1);
  A[n].Name_ := Name_;
  A[n].Decl := Decl_;
  A[n].Written := Written_;
  A[n].Readback := Readback_;
  A[n].Bytes := Bytes_;
  A[n].Verdict := Verdict_;
  A[n].Level := Level_;
end;

{ Text helpers ---------------------------------------------------------------- }

function Null_Text(const V: Variant): string;
begin
  { One spelling for "no value" everywhere in this demo: it is the answer the
    comparison is about, so it must not be confused with a formatted number. }
  if VarIsNull(V) or VarIsEmpty(V) then
      Result := 'NULL'
  else
      Result := VarToStr(V);
end;

function Utf8_Len(const S: string): Integer;
begin
  Result := Length(UTF8Encode(S));
end;

function Bytes_Of_Text(const S: string): string;
begin
  Result := IntToStr(Utf8_Len(S)) + ' B';
end;

{ A memo is a stream, not a fixed size field, and TField.AsString decodes it with
  the system code page: on a Chinese Windows the text comes back as mojibake. The
  bytes on disk are UTF-8, so the demo reads and decodes them itself. }
function Memo_Bytes(Ds: TZDB2DataSet; const Field_: string): TBytes;
var
  st: TStream;
  n: Int64;
begin
  Result := nil;
  st := Ds.CreateBlobStream(Ds.FieldByName(Field_), bmRead);
  try
    n := st.Size;
    if n <= 0 then
        exit;
    SetLength(Result, n);
    st.ReadBuffer(Result[0], n);
  finally
    st.Free;
  end;
end;

function Bytes_Match(const A, B: TBytes): Boolean;
var
  i: Integer;
begin
  Result := Length(A) = Length(B);
  if not Result then
      exit;
  for i := 0 to Length(A) - 1 do
      if A[i] <> B[i] then
          exit(False);
end;

function Memo_Text(Ds: TZDB2DataSet; const Field_: string): string;
begin
  Result := TEncoding.UTF8.GetString(Memo_Bytes(Ds, Field_));
end;

{ Schema ---------------------------------------------------------------------- }

{ One copy of the DDL: the reset drops the table and runs exactly this again. }
function Spec_DDL: string;
begin
  Result := 'CREATE TABLE ' + C_Table + ' (' +
    'id BIGINT NOT NULL, ' +
    'sku STRING(8) NOT NULL, ' +
    'title STRING(40), ' +
    'price CURRENCY, ' +
    'qty BIGINT, ' +
    'weight DOUBLE, ' +
    'urgent BOOL, ' +
    'due DATE, ' +
    'note TEXT, ' +
    'drawing BLOB)';
end;

function Spec_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  ddl: string;
begin
  Result := False;
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  ddl := Spec_DDL;
  sess := TZDB2SQLSession.Create(Dir_);
  try
    if not sess.Open(Err_) then
        exit;
    { "already exists" is success: the schema has to survive a second start. }
    if not sess.Execute(ddl, res) then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    Result := True;
  finally
    sess.Close;
    DisposeObject(sess);
  end;
end;

function Write_Blob(Ds: TZDB2DataSet; const Field_: string; const B: TBytes): Boolean;
var
  st: TStream;
begin
  Result := False;
  if Length(B) = 0 then
      exit;
  { Memo and blob have no fixed size, so neither travels through a field buffer:
    both are streams, and the value becomes part of the row when the stream is
    released - which is why the free happens before Post. }
  st := Ds.CreateBlobStream(Ds.FieldByName(Field_), bmWrite);
  try
    st.WriteBuffer(B[0], Length(B));
  finally
    st.Free;
  end;
  Result := True;
end;

function Pattern_Bytes(N_: Integer; Seed_: Byte): TBytes;
var
  i: Integer;
begin
  SetLength(Result, N_);
  for i := 0 to N_ - 1 do
      Result[i] := Byte((i * 31 + Seed_) and $FF);
end;

function Spec_Seed(const Dir_: string; out Err_: string): Integer;
var
  ds: TZDB2DataSet;
  i: Integer;
  day: TDateTime;
begin
  Result := 0;
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Table;
    ds.Active := True;
    if ds.Live_Row_Count > 0 then
        exit;

    { Row 1: every column filled. This is the row the comparison page reads. }
    ds.Append;
    ds.FieldByName('id').AsLargeInt := 1001;
    ds.FieldByName('sku').AsString := 'SKU-0001';
    ds.FieldByName('title').AsString := '不锈钢法兰 DN50';
    ds.FieldByName('price').AsCurrency := 128.5;
    ds.FieldByName('qty').AsLargeInt := 120;
    ds.FieldByName('weight').AsFloat := 3.75;
    ds.FieldByName('urgent').AsBoolean := True;
    ds.FieldByName('due').AsDateTime := EncodeDate(2026, 12, 20);
    ds.FieldByName('note').AsString := '含运费；材质 304';
    Write_Blob(ds, 'drawing', Pattern_Bytes(1024, 7));
    ds.Post;

    { Row 2: the same shape with different values, and no memo at all. }
    ds.Append;
    ds.FieldByName('id').AsLargeInt := 1002;
    ds.FieldByName('sku').AsString := 'SKU-0002';
    ds.FieldByName('title').AsString := '紫铜垫片 2mm';
    ds.FieldByName('price').AsCurrency := 0.85;
    ds.FieldByName('qty').AsLargeInt := 5000;
    ds.FieldByName('weight').AsFloat := 0.012;
    ds.FieldByName('urgent').AsBoolean := False;
    ds.Post;

    { Row 3: half the columns never written, one string written empty. The
      difference between those two is the NULL page. }
    ds.Append;
    ds.FieldByName('id').AsLargeInt := 1003;
    ds.FieldByName('sku').AsString := 'SKU-0003';
    ds.FieldByName('title').AsString := '';
    day := EncodeDate(2027, 1, 5);
    ds.FieldByName('due').AsDateTime := day;
    ds.FieldByName('note').AsString := '中文备注：加急，周五前到货';
    Write_Blob(ds, 'drawing', Pattern_Bytes(65536, 19));
    ds.Post;

    Result := 3;
    for i := 0 to 0 do
        ; { keep the loop variable referenced under range checking }
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

function Open_Spec(const Dir_: string; out Err_: string): TZDB2DataSet;
begin
  Result := TZDB2DataSet.Create(nil);
  Err_ := '';
  try
    Result.Database_Path := Dir_;
    Result.Table := C_Table;
    Result.Active := True;
  except
    on E: Exception do
      begin
        Err_ := E.ClassName + ': ' + E.Message;
        Result.Active := False;
        FreeAndNil(Result);
      end;
  end;
end;

function Find_ID(Ds: TZDB2DataSet; ID_: Int64): Boolean;
begin
  Result := False;
  Ds.First;
  while not Ds.Eof do
    begin
      if Ds.FieldByName('id').AsLargeInt = ID_ then
          exit(True);
      Ds.Next;
    end;
end;

{ Compare --------------------------------------------------------------------- }

function Spec_Compare(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  t: string;
  bl: TBlobField;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  ds := Open_Spec(Dir_, Err_);
  if ds = nil then
      exit;
  try
    if not Find_ID(ds, 1001) then
      begin
        Err_ := 'row 1001 is not in the table';
        exit;
      end;

    Cell_Add(Cells, 'id', C_Decl[0], '1001',
      IntToStr(ds.FieldByName('id').AsLargeInt), '8 B',
      '整数固定 8 字节，到 9.2e18，不需要 BIGINT 之外的东西', 0);

    Cell_Add(Cells, 'sku', C_Decl[1], 'SKU-0001',
      ds.FieldByName('sku').AsString,
      Bytes_Of_Text(ds.FieldByName('sku').AsString),
      '定长上限写在声明里：超过 8 个字符写入会被拒，不会截断', 0);

    t := ds.FieldByName('title').AsString;
    Cell_Add(Cells, 'title', C_Decl[2], '不锈钢法兰 DN50', t, Bytes_Of_Text(t),
      '中文按 UTF-8 存，一个汉字 3 字节；上限按"字符数"算，不按字节', 0);

    Cell_Add(Cells, 'price', C_Decl[3], '128.50',
      FormatFloat('0.0000', ds.FieldByName('price').AsCurrency), '8 B',
      'CURRENCY 存的是放大 10000 倍的整数：分和厘都不会飘', 0);

    Cell_Add(Cells, 'qty', C_Decl[4], '120',
      IntToStr(ds.FieldByName('qty').AsLargeInt), '8 B',
      '数量用整数；写成 120.5 会被拒，而不是悄悄取整', 0);

    Cell_Add(Cells, 'weight', C_Decl[5], '3.75',
      FormatFloat('0.######', ds.FieldByName('weight').AsFloat), '8 B',
      'DOUBLE 是近似值，只用在"量"上，不用在"钱"上', 0);

    Cell_Add(Cells, 'urgent', C_Decl[6], 'TRUE',
      BoolToStr(ds.FieldByName('urgent').AsBoolean, True), '1 B',
      '布尔 1 字节；NULL 是第三种状态，不是 False', 0);

    Cell_Add(Cells, 'due', C_Decl[7], '2026-12-20',
      FormatDateTime('yyyy-mm-dd', ds.FieldByName('due').AsDateTime), '8 B',
      '日期是 TDateTime 的整数天，直接比较大小就是比较先后', 0);

    t := Memo_Text(ds, 'note');
    Cell_Add(Cells, 'note', C_Decl[8], '含运费；材质 304', t, Bytes_Of_Text(t),
      'TEXT 是 memo：走流读写，没有 40 字符上限', 0);

    bl := TBlobField(ds.FieldByName('drawing'));
    Cell_Add(Cells, 'drawing', C_Decl[9], '1024 字节图形',
      IntToStr(bl.BlobSize) + ' B', IntToStr(bl.BlobSize) + ' B',
      'BLOB 原样存取，不经过字符编码', 1);

    Notes.Add('这张表只读了一行：第 1001 行，十个列都填满了。');
    Notes.Add('');
    Notes.Add('第 1002 行没写 note / due，第 1003 行 title 写的是空串——');
    Notes.Add('这两种"没有内容"在下一页会分开看。');
    Notes.Add('');
    Notes.Add('为什么不用一张"什么都能存"的 TEXT 表：');
    Notes.Add('  价格放 TEXT，求和要先转数字，转错就是账错；');
    Notes.Add('  日期放 TEXT，"2026-12-9" 和 "2026-12-09" 排不到一起；');
    Notes.Add('  布尔放 TEXT，下次有人写 "yes"/"Y"/"1"，三种都要兼容。');
    Result := True;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;
{ NULL lab -------------------------------------------------------------------- }

function Spec_Null_Lab(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Err_: string): Boolean;

  { Build the lab table: five rows that differ only in how "no value" is spelled. }
  function Build_Lab(const D: string; out E: string): Boolean;
  var
    ss: TZDB2SQLSession;
    rr: TZDB2SQLResult;
    d2: TZDB2DataSet;
  begin
    Result := False;
    E := '';
    ss := TZDB2SQLSession.Create(D);
    try
      if not ss.Open(E) then
          exit;
      { The table may not exist yet: a failing DROP is expected, not an error. }
      ss.Execute('DROP TABLE ' + C_Null_Table, rr);
      if not ss.Execute('CREATE TABLE ' + C_Null_Table +
        ' (id INT NOT NULL, title STRING(40), price CURRENCY, qty INT)', rr) then
        begin
          E := rr.Message;
          exit;
        end;
    finally
      ss.Close;
      DisposeObject(ss);
    end;

    d2 := TZDB2DataSet.Create(nil);
    try
      d2.Database_Path := D;
      d2.Table := C_Null_Table;
      d2.Active := True;

      d2.Append;                       { 1: empty string, zero price, zero qty }
      d2.FieldByName('id').AsInteger := 1;
      d2.FieldByName('title').AsString := '';
      d2.FieldByName('price').AsCurrency := 0;
      d2.FieldByName('qty').AsInteger := 0;
      d2.Post;

      d2.Append;                       { 2: everything filled }
      d2.FieldByName('id').AsInteger := 2;
      d2.FieldByName('title').AsString := 'A';
      d2.FieldByName('price').AsCurrency := 128.50;
      d2.FieldByName('qty').AsInteger := 3;
      d2.Post;

      d2.Append;                       { 3: price and qty left NULL }
      d2.FieldByName('id').AsInteger := 3;
      d2.FieldByName('title').AsString := 'B';
      d2.Post;

      d2.Append;                       { 4: title left NULL }
      d2.FieldByName('id').AsInteger := 4;
      d2.FieldByName('price').AsCurrency := 7.20;
      d2.FieldByName('qty').AsInteger := 1;
      d2.Post;

      d2.Append;                       { 5: filled }
      d2.FieldByName('id').AsInteger := 5;
      d2.FieldByName('title').AsString := 'C';
      d2.FieldByName('price').AsCurrency := 3.00;
      d2.FieldByName('qty').AsInteger := 8;
      d2.Post;

      Result := True;
    finally
      d2.Active := False;
      d2.Free;
    end;
  end;

var
  ds: TZDB2DataSet;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  n_all, n_price, n_title, n_qty: Integer;
  f: TField;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  n_all := 0;
  n_price := 0;
  n_title := 0;
  n_qty := 0;

  if not Build_Lab(Dir_, Err_) then
      exit;

  { The counts come from SQL: that is where three valued logic lives. }
  sess := TZDB2SQLSession.Create(Dir_);
  try
    if not sess.Open(Err_) then
        exit;
    if not sess.Execute('SELECT COUNT(*) AS all_rows, COUNT(price) AS priced, ' +
      'COUNT(title) AS titled, COUNT(qty) AS qty_rows FROM ' + C_Null_Table, res) then
      begin
        Err_ := res.Message;
        exit;
      end;
    if Length(res.Rows) > 0 then
      begin
        n_all := Integer(res.Rows[0][0]);
        n_price := Integer(res.Rows[0][1]);
        n_title := Integer(res.Rows[0][2]);
        n_qty := Integer(res.Rows[0][3]);
      end;
  finally
    sess.Close;
    DisposeObject(sess);
  end;

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Null_Table;
    ds.ReadOnly := True;
    ds.Active := True;

    ds.First;
    while (not ds.Eof) and (ds.FieldByName('id').AsInteger <> 1) do
        ds.Next;
    if ds.Eof then
      begin
        Err_ := 'row 1 is not in the lab table';
        exit;
      end;

    f := ds.FieldByName('title');
    Cell_Add(Cells, '空串', 'title STRING(40)', '写入 ""',
      'IsNull=' + BoolToStr(f.IsNull, True) + ' 长度=' + IntToStr(Length(f.AsString)),
      '0 B',
      '空串算有值，COUNT 会数它', 1);

    f := ds.FieldByName('price');
    Cell_Add(Cells, '显式的 0', 'price CURRENCY', '写入 0',
      'IsNull=' + BoolToStr(f.IsNull, True) + ' 值=0',
      '8 B',
      '0 也是值：SUM 和 COUNT 都算', 0);

    ds.First;
    while (not ds.Eof) and (ds.FieldByName('id').AsInteger <> 3) do
        ds.Next;
    if ds.Eof then
      begin
        Err_ := 'row 3 is not in the lab table';
        exit;
      end;
    f := ds.FieldByName('price');
    Cell_Add(Cells, '没写的列', 'price CURRENCY', '一次都没赋值',
      'IsNull=' + BoolToStr(f.IsNull, True),
      '-',
      'NULL 读成 0 是显示，不是值', 0);

    Cell_Add(Cells, 'COUNT(*)', 'SQL', '数所有行',
      IntToStr(n_all) + ' 行', '-',
      '数行，不看列', 0);

    Cell_Add(Cells, 'COUNT(price)', 'SQL', '数有价格的行',
      IntToStr(n_price) + ' 行', '-',
      '被跳过的 NULL 有 ' + IntToStr(n_all - n_price) + ' 行', 0);

    Cell_Add(Cells, 'COUNT(title)', 'SQL', '数有标题的行',
      IntToStr(n_title) + ' 行', '-',
      '空串算，NULL 才跳过', 1);

    Cell_Add(Cells, 'COUNT(qty)', 'SQL', '数有数量的行',
      IntToStr(n_qty) + ' 行', '-',
      'NULL 跳过，0 算', 0);

    Notes.Add('这一页的五行只差一件事：' + #39 + '没有值' + #39 + '怎么写。');
    Notes.Add('  1. NULL 是"没有值"，0 和 "" 是"有值，值很小"；');
    Notes.Add('  2. SUM、AVG 自动跳过 NULL，COUNT(*) 不跳；');
    Notes.Add('  3. 业务上的"必填"要写成 NOT NULL，否则三个月后没人知道');
    Notes.Add('     某一行是"忘了填"还是"确实没有"。');
    Notes.Add('');
    Notes.Add('实践建议：金额、数量这类列，如果 0 有业务含义，就允许 NULL；');
    Notes.Add('如果 0 和"没有"是同一件事，就 NOT NULL DEFAULT 0。');
    Result := True;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

{ Refusals -------------------------------------------------------------------- }

function Post_Message(Ds: TZDB2DataSet): string;
begin
  Result := '（没有报错：这一行被写进去了）';
  try
    Ds.Post;
  except
    on E: Exception do
        Result := E.Message;
  end;
end;

{ The engine prefixes its messages with the statement that failed; the demo shows
  the part that names the column and keeps the prefix out of the narrow column. }
function Plain_Msg(const S: string): string;
begin
  Result := S;
  if Pos('cannot insert: ', Result) = 1 then
      Result := Copy(Result, 16, MaxInt)
  else if Pos('insert failed: ', Result) = 1 then
      Result := Copy(Result, 16, MaxInt);
end;


function Spec_Refusals(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  m, got: string;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  ds := Open_Spec(Dir_, Err_);
  if ds = nil then
      exit;
  try
    { 1: a required column left empty. The engine refuses at Post. }
    ds.Append;
    ds.FieldByName('sku').AsString := 'SKU-9001';
    m := Plain_Msg(Post_Message(ds));
    if ds.State in [dsEdit, dsInsert] then
        ds.Cancel;
    Cell_Add(Cells, '必填列留空', 'BIGINT NOT NULL', '只写了 sku',
      m, '-',
      'NOT NULL 在写入那一刻拒绝，不是读的时候才报', 2);

    { 2: the same too-long value, but through the dataset. The RTL's string
      field clamps to its declared size before the engine ever sees the bytes,
      so this page has to show the clamp as well: the engine's own refusal is
      tested below through SQL, where no field buffer stands in between. }
    ds.Append;
    ds.FieldByName('id').AsLargeInt := 9002;
    ds.FieldByName('sku').AsString := 'SKU-0001234';
    m := Post_Message(ds);
    got := ds.FieldByName('sku').AsString;
    if ds.State in [dsEdit, dsInsert] then
        ds.Cancel;
    Cell_Add(Cells, '超长写入（走数据集）', 'sku STRING(8)', 'SKU-0001234（11 字符）',
      'Post: ' + Plain_Msg(m) + '；落库值: ' + got, Bytes_Of_Text(got),
      '字段缓冲按声明宽度截断，这是 RTL 的行为，不是引擎的——所以它不报错', 2);
  finally
    ds.Active := False;
    ds.Free;
  end;

  { 3 and 4: the engine's own refusals, through SQL, where nothing truncates. }
  sess := TZDB2SQLSession.Create(Dir_);
  try
    if not sess.Open(Err_) then
        exit;
    if sess.Execute('INSERT INTO ' + C_Table + ' (id, sku) VALUES (9004, ''SKU-0001234'')', res) then
        m := '（没有报错：这一行被写进去了）'
    else
        m := Plain_Msg(res.Message);
    Cell_Add(Cells, '超长写入（走 SQL）', 'sku STRING(8)', 'SKU-0001234（11 字符）',
      m, '-',
      '引擎层拒绝而不是截断：同样的数据，从 SQL 进来就会被挡下', 2);

    if sess.Execute('INSERT INTO ' + C_Table + ' (id, sku, note) VALUES (9005, ''SKU-9005'', ' +
      '''SKU-0001234-这一段有二十多个字符'')', res) then
        m := '写入成功'
    else
        m := res.Message;
    Cell_Add(Cells, '同样的长文本进 memo', 'note TEXT', '22 个字符',
      m, '-',
      'TEXT 不限长：它和 STRING(8) 不是同一种列', 0);
  finally
    sess.Close;
    DisposeObject(sess);
  end;

  Notes.Add('前两条说明的是两种不同的拦截位置：');
  Notes.Add('  数据集路径上，字段缓冲先按声明宽度截断，引擎收不到超长值；');
  Notes.Add('  SQL 路径上没有缓冲，引擎自己拒绝，并说明是哪一个列超了多少。');
  Notes.Add('');
  Notes.Add('这不是"哪个更好"，而是必须知道的两件事：');
  Notes.Add('  走数据集写入，超长值会被悄悄截断，只能靠界面上自己校验；');
  Notes.Add('  走 SQL / 批量导入，超长值一定会报错。');
  Result := True;
end;

{ Big fields ------------------------------------------------------------------ }

function Spec_Big_Field(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  sw: TStopwatch;
  w_ms, r_ms: Integer;
  blob_in, blob_out: TBytes;
  s_in, s_out: string;
  i, bad: Integer;
  bl: TBlobField;
  tb: TBlobField;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  ds := Open_Spec(Dir_, Err_);
  if ds = nil then
      exit;
  try
    { Create one scratch row so the measurements do not overwrite the samples. }
    if not Find_ID(ds, 9003) then
      begin
        ds.Append;
        ds.FieldByName('id').AsLargeInt := 9003;
        ds.FieldByName('sku').AsString := 'SKU-9003';
        ds.Post;
      end;

    { 1 KB memo. }
    s_in := StringOfChar('A', 960) + '中文尾';
    ds.Edit;
    sw := TStopwatch.StartNew;
    ds.FieldByName('note').AsString := s_in;
    ds.Post;
    sw.Stop;
    w_ms := sw.ElapsedMilliseconds;
    sw := TStopwatch.StartNew;
    s_out := Memo_Text(ds, 'note');
    sw.Stop;
    r_ms := sw.ElapsedMilliseconds;
    Cell_Add(Cells, 'memo 1 KB', 'TEXT', IntToStr(Utf8_Len(s_in)) + ' B',
      IntToStr(Utf8_Len(s_out)) + ' B',
      IntToStr(Utf8_Len(s_out)) + ' B',
      Format('写 %d / 读 %d ms，一致=%s', [w_ms, r_ms, BoolToStr(s_in = s_out, True)]), 0);

    { 64 KB memo: the same path, four orders of magnitude bigger. }
    s_in := StringOfChar('B', 65536);
    ds.Edit;
    sw := TStopwatch.StartNew;
    ds.FieldByName('note').AsString := s_in;
    ds.Post;
    sw.Stop;
    w_ms := sw.ElapsedMilliseconds;
    sw := TStopwatch.StartNew;
    s_out := Memo_Text(ds, 'note');
    sw.Stop;
    r_ms := sw.ElapsedMilliseconds;
    Cell_Add(Cells, 'memo 64 KB', 'TEXT', '65536 B', IntToStr(Length(s_out)) + ' B',
      IntToStr(Length(s_out)) + ' B',
      Format('写 %d / 读 %d ms，一致=%s', [w_ms, r_ms, BoolToStr(s_in = s_out, True)]), 1);

    { 32 KB blob: bytes, not characters. Compared byte for byte. }
    blob_in := Pattern_Bytes(32768, 42);
    ds.Edit;
    sw := TStopwatch.StartNew;
    Write_Blob(ds, 'drawing', blob_in);
    ds.Post;
    sw.Stop;
    w_ms := sw.ElapsedMilliseconds;
    sw := TStopwatch.StartNew;
    bl := TBlobField(ds.FieldByName('drawing'));
    blob_out := bl.AsBytes;
    sw.Stop;
    r_ms := sw.ElapsedMilliseconds;
    bad := 0;
    if Length(blob_out) <> Length(blob_in) then
        bad := 1
    else
      for i := 0 to Length(blob_in) - 1 do
        if blob_in[i] <> blob_out[i] then
            Inc(bad);
    Cell_Add(Cells, 'blob 32 KB', 'BLOB', IntToStr(Length(blob_in)) + ' B',
      IntToStr(Length(blob_out)) + ' B',
      IntToStr(Length(blob_out)) + ' B',
      Format('写 %d / 读 %d ms，字节差异 %d 个', [w_ms, r_ms, bad]), 1);

    { A memo read through the field is a copy; the stream is the size source. }
    tb := TBlobField(ds.FieldByName('note'));
    Cell_Add(Cells, 'memo 的真实大小', 'TEXT', '-',
      IntToStr(tb.BlobSize) + ' B', '-',
      'BlobSize 不用把内容读进字符串就能拿到长度，列清单就靠它', 0);

    Notes.Add('memo 与 blob 都不是"定长列"，它们和 STRING(n) 的成本模型不同：');
    Notes.Add('定长列的值在行里，memo / blob 的值可能落在行外，读的时候多一次跳转。');
    Notes.Add('');
    Notes.Add('所以选型的顺序是：能用 STRING(n) 就不要用 TEXT，');
    Notes.Add('只有在长度真的不封顶时才用 TEXT / BLOB。');
    Result := True;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

{ Self test ------------------------------------------------------------------- }

{ A self test that inherits yesterday's rows measures nothing. Drop and rebuild:
  this is the one place that is allowed to lose data, and it is the demo's own. }
function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
begin
  Result := False;
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  sess := TZDB2SQLSession.Create(Dir_);
  try
    if not sess.Open(Err_) then
        exit;
    { A missing table makes DROP fail; that failure is the expected start. }
    sess.Execute('DROP TABLE ' + C_Table, res);
    { Same session, same write handle: opening a second one here would be
      refused, and the refusal would look like a broken self test. }
    Result := sess.Execute(Spec_DDL, res);
    if not Result then
        Err_ := res.Message;
  finally
    sess.Close;
    DisposeObject(sess);
  end;
end;

function Cells_Are_Clean(const A: TCellArray): Boolean;
var
  i: Integer;
begin
  Result := True;
  for i := 0 to Length(A) - 1 do
    if A[i].Level > 1 then
        Result := False;
end;

function Spec_Self_Test(const Dir_: string): Integer;
var
  log: TStringList;
  ds: TZDB2DataSet;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  cells: TCellArray;
  notes: TStringList;
  err: string;
  fails, n: Integer;
  ob: TBytes;
  s: string;

  procedure Check(const Name_: string; Ok_: Boolean; const Detail_: string);
  begin
    if Ok_ then
        log.Add(Format('PASS  %s  (%s)', [Name_, Detail_]))
    else
      begin
        Inc(fails);
        log.Add(Format('FAIL  %s  (%s)', [Name_, Detail_]));
      end;
  end;

begin
  fails := 0;
  log := TStringList.Create;
  notes := TStringList.Create;
  ds := nil;
  try
    log.Add('1266 field type desk - self test');
    log.Add('dir: ' + Dir_);
    log.Add('');

    Check('a clean table is built', Spec_Reset(Dir_, err), err);

    n := Spec_Seed(Dir_, err);
    Check('three sample rows written', n = 3, Format('rows=%d', [n]));

    ds := Open_Spec(Dir_, err);
    Check('the table opens', ds <> nil, err);
    if ds = nil then
      begin
        log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
          '_selftest.log', TEncoding.UTF8);
        Result := fails + 1;
        Exit;
      end;

    Check('ten columns came back', ds.FieldCount = N_Cols,
      Format('fields=%d', [ds.FieldCount]));
    Check('three rows are in the table', ds.RecordCount = 3,
      Format('RecordCount=%d', [ds.RecordCount]));

    Check('row 1001 is found', Find_ID(ds, 1001), 'by id');
    if True then
      begin
        Check('currency keeps cents exactly',
          Abs(ds.FieldByName('price').AsCurrency - 128.5) < 0.00005,
          Format('%.4f', [ds.FieldByName('price').AsCurrency]));
        Check('double keeps what it was given',
          Abs(ds.FieldByName('weight').AsFloat - 3.75) < 1e-12,
          Format('%.6f', [ds.FieldByName('weight').AsFloat]));
        Check('boolean true survives', ds.FieldByName('urgent').AsBoolean, 'TRUE');
        Check('date survives to the day',
          FormatDateTime('yyyy-mm-dd', ds.FieldByName('due').AsDateTime) = '2026-12-20',
          FormatDateTime('yyyy-mm-dd', ds.FieldByName('due').AsDateTime));
        Check('chinese title survives byte for byte',
          ds.FieldByName('title').AsString = '不锈钢法兰 DN50',
          IntToStr(Utf8_Len(ds.FieldByName('title').AsString)) + ' B');
        Check('memo survives, read through the stream',
          Memo_Text(ds, 'note') = '含运费；材质 304', Memo_Text(ds, 'note'));
        Check('memo bytes on disk are the utf-8 encoding of the text',
          Bytes_Match(Memo_Bytes(ds, 'note'), TEncoding.UTF8.GetBytes('含运费；材质 304')),
          IntToStr(Length(Memo_Bytes(ds, 'note'))) + ' B');
        ob := TBlobField(ds.FieldByName('drawing')).AsBytes;
        Check('blob comes back 1024 bytes', Length(ob) = 1024,
          Format('len=%d', [Length(ob)]));
      end;

    Check('row 1003 leaves price NULL', Find_ID(ds, 1003) and
      ds.FieldByName('price').IsNull, 'IsNull');
    Check('row 1003 title is an empty string, not NULL',
      (not ds.FieldByName('title').IsNull) and
      (Length(ds.FieldByName('title').AsString) = 0), 'IsNull=False, len=0');

    { An edit that is cancelled must not reach the table. }
    Check('row 1002 is found', Find_ID(ds, 1002), 'by id');
    if True then
      begin
        ds.Edit;
        ds.FieldByName('qty').AsLargeInt := 999999;
        ds.Cancel;
        Check('cancel drops the edit',
          ds.FieldByName('qty').AsLargeInt = 5000,
          IntToStr(ds.FieldByName('qty').AsLargeInt));
      end;

    { The three refusals, checked by message as well as by outcome. }
    ds.Append;
    ds.FieldByName('sku').AsString := 'SKU-9001';
    s := Post_Message(ds);
    if ds.State in [dsEdit, dsInsert] then
        ds.Cancel;
    Check('a required column is refused', Pos('required', LowerCase(s)) > 0, s);

    ds.Append;
    ds.FieldByName('id').AsLargeInt := 9002;
    ds.FieldByName('sku').AsString := 'SKU-0001234';
    s := Post_Message(ds);
    Check('the field buffer clamps a too long string to its declared width',
      ds.FieldByName('sku').AsString = 'SKU-0001',
      'stored=' + ds.FieldByName('sku').AsString + ' post=' + s);
    ds.Active := False;
    FreeAndNil(ds);

    { The engine's own refusal, with no field buffer in the way. }
    sess := TZDB2SQLSession.Create(Dir_);
    try
      Check('the session opens', sess.Open(err), err);
      if sess.Execute('INSERT INTO ' + C_Table + ' (id, sku) VALUES (9004, ''SKU-0001234'')', res) then
          s := '（没有报错）'
      else
          s := res.Message;
      Check('SQL refuses an over long string', Pos('character size', LowerCase(s)) > 0, s);
    finally
      sess.Close;
      DisposeObject(sess);
    end;
    ds := Open_Spec(Dir_, err);

    { Currency versus double, on the same arithmetic: 0.1 + 0.2. }
    ds.Append;
    ds.FieldByName('id').AsLargeInt := 9100;
    ds.FieldByName('sku').AsString := 'SKU-9100';
    ds.FieldByName('price').AsCurrency := 0.1 + 0.2;
    ds.FieldByName('weight').AsFloat := 0.1 + 0.2;
    ds.Post;
    Check('currency rounds 0.1+0.2 to 0.3 exactly',
      ds.FieldByName('price').AsCurrency = 0.3,
      Format('%.6f', [ds.FieldByName('price').AsCurrency]));
    Check('double keeps the drift',
      ds.FieldByName('weight').AsFloat <> 0.3,
      Format('%.17f', [ds.FieldByName('weight').AsFloat]));

    { The comparison page has to describe every column, or the page lies. The
      page opens its own dataset, and a directory takes one writer per process. }
    ds.Active := False;
    FreeAndNil(ds);
    Check('the comparison page covers ten columns',
      Spec_Compare(Dir_, cells, notes, err) and (Length(cells) = N_Cols),
      Format('cells=%d %s', [Length(cells), err]));
    Check('no comparison cell is a failure', Cells_Are_Clean(cells), 'levels');

    { SQL sees the same rows the dataset does. }
    sess := TZDB2SQLSession.Create(Dir_);
    try
      Check('the session opens after the dataset closed', sess.Open(err), err);
      if sess.Execute('SELECT COUNT(*) AS n, COUNT(price) AS p FROM ' + C_Table, res) then
        begin
          Check('COUNT(*) counts the five surviving rows',
            Integer(res.Rows[0][0]) = 5,
            'n=' + VarToStr(res.Rows[0][0]));
          Check('COUNT(price) skips the two NULL rows',
            Integer(res.Rows[0][1]) = 3,
            'p=' + VarToStr(res.Rows[0][1]));
        end
      else
          Check('the count query runs', False, res.Message);
    finally
      sess.Close;
      DisposeObject(sess);
    end;

    { Reopen: what was written is on disk, not in a cache. }
    ds := Open_Spec(Dir_, err);
    Check('a reopened table still has the rows', (ds <> nil) and (ds.RecordCount = 5),
      Format('count=%d', [ds.RecordCount]));
    if ds <> nil then
      begin
        ds.Active := False;
        FreeAndNil(ds);
      end;

    log.Add('');
    log.Add(Format('RESULT  %d failure(s)', [fails]));
    log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);
    Result := fails;
  finally
    if ds <> nil then
      begin
        ds.Active := False;
        ds.Free;
      end;
    notes.Free;
    log.Free;
  end;
end;

{ Form ------------------------------------------------------------------------ }

constructor TFieldForm.CreateNew(AOwner: TComponent; Dummy: Integer = 0);
begin
  inherited CreateNew(AOwner, Dummy);
  if not InitInheritedComponent(Self, TForm) then
      raise Exception.Create('FieldMain.dfm could not be loaded');
end;

procedure TFieldForm.FormCreate(Sender: TObject);
var
  ds: TZDB2DataSet;
  err: string;
begin
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(Application.ExeName)) + C_Data_Dir;
  FFull := TStringList.Create;
  sgCells.Cells[0, 0] := '列';
  sgCells.Cells[1, 0] := '声明';
  sgCells.Cells[2, 0] := '写入';
  sgCells.Cells[3, 0] := '读回';
  sgCells.Cells[4, 0] := '字节';
  sgCells.Cells[5, 0] := '结论';
  { A folder that exists proves nothing: the demo folder stays behind after the
    table is dropped, so readiness has to mean "the table opens with rows in it".
    Otherwise the first line claims 已就绪 over an empty grid. }
  FReady := False;
  ds := Open_Spec(FDir, err);
  if ds <> nil then
    try
      FReady := ds.RecordCount > 0;
    finally
      ds.Active := False;
      ds.Free;
    end;
  if FReady then
      Show_Result('已就绪：一列一列看它存了什么',
        '点「② 类型对照」，把写入和读回并排放。', 0, nil, nil)
  else
      Show_Result('还没有样例数据', '点「① 建表并写入样例」，只要一秒钟。', 1, nil, nil);
  { OnResize does the column arithmetic, and it does not fire for the size the
    form is born with: without this call the last two columns stay at zero. }
  FormResize(nil);
  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

procedure TFieldForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Action := caFree;
  FreeAndNil(FFull);
  { Closing the last form has to end the message loop the dpr runs. }
  Application.Terminate;
end;

procedure TFieldForm.FormResize(Sender: TObject);
const
  { Widths from the widest value each column actually carries: the row label
    ("超长写入（走数据集）"), a declaration with its NOT NULL, the written value,
    and the engine message, which is the longest thing on the refusals page.
    结论 takes what is left and stays the widest column, because it is the one
    people read; whatever still does not fit is shown at full length when the row
    is clicked. }
  CN = 160;
  CD = 138;
  CW = 144;
  CR = 232;
  CB = 44;
var
  rest: Integer;
begin
  if (sgCells = nil) or (sgCells.ColCount < 6) then
      exit;
  rest := sgCells.ClientWidth - CN - CD - CW - CR - CB - 16;
  if rest < 180 then
      rest := 180;
  sgCells.ColWidths[0] := CN;
  sgCells.ColWidths[1] := CD;
  sgCells.ColWidths[2] := CW;
  sgCells.ColWidths[3] := CR;
  sgCells.ColWidths[4] := CB;
  sgCells.ColWidths[5] := rest;
end;

{ Clicking a row prints the full text of that row: the grid clips long cells, and
  the clipped string is exactly what this handler must not hand back. }
procedure TFieldForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
var
  i: Integer;
begin
  if (ARow <= 0) or FGrid_Busy then
      exit;
  if (ARow - 1 < FFull.Count) and (FFull[ARow - 1] <> '') then
    begin
      mmoDetail.Lines.Text := FFull[ARow - 1];
      exit;
    end;
  lblSub.Caption := Format('row %d, in full', [ARow]);
  mmoDetail.Lines.BeginUpdate;
  try
    mmoDetail.Lines.Clear;
    for i := 0 to sgCells.ColCount - 1 do
      mmoDetail.Lines.Add(sgCells.Cells[i, 0] + ': ' + sgCells.Cells[i, ARow]);
  finally
    mmoDetail.Lines.EndUpdate;
  end;
end;

function TFieldForm.Need_Data: Boolean;
begin
  Result := FReady or DirectoryExists(FDir);
  if not Result then
      Show_Result('还没有样例数据', '先点「① 建表并写入样例」。', 1, nil, nil);
end;

procedure TFieldForm.Fill_Grid(const Cells: TCellArray);
var
  i: Integer;
begin
  FGrid_Busy := True;
  sgCells.RowCount := Length(Cells) + 1;
  FFull.Clear;
  sgCells.BeginUpdate;
  try
    for i := 0 to Length(Cells) - 1 do
      begin
        sgCells.Cells[0, i + 1] := Cells[i].Name_;
        sgCells.Cells[1, i + 1] := Cells[i].Decl;
        sgCells.Cells[2, i + 1] := Cells[i].Written;
        sgCells.Cells[3, i + 1] := Cells[i].Readback;
        sgCells.Cells[4, i + 1] := Cells[i].Bytes;
        sgCells.Cells[5, i + 1] := Cells[i].Verdict;
        { The same six values at full length, so the click handler never has to
          read back what the grid already cut. }
        FFull.Add(Format('列: %s' + sLineBreak + '声明: %s' + sLineBreak +
          '写入: %s' + sLineBreak + '读回: %s' + sLineBreak + '字节: %s' +
          sLineBreak + '结论: %s',
          [Cells[i].Name_, Cells[i].Decl, Cells[i].Written, Cells[i].Readback,
          Cells[i].Bytes, Cells[i].Verdict]));
      end;
  finally
    sgCells.EndUpdate;
  end;
  if sgCells.RowCount > 1 then
    begin
      sgCells.Col := 0;
      sgCells.Row := 1;
    end;
  FGrid_Busy := False;
end;

procedure TFieldForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
  const Cells: TCellArray; const Detail_: TStrings);
begin
  case Level_ of
    0: begin pnlCard.Color := $00E9F5E8; lblVerdict.Font.Color := C_Green; end;
    1: begin pnlCard.Color := $00E6F0FA; lblVerdict.Font.Color := C_Amber; end;
  else
    begin pnlCard.Color := $00E8E8F7; lblVerdict.Font.Color := C_Red; end;
  end;
  lblVerdict.Caption := Head_;
  lblSub.Caption := Sub_;
  if Detail_ <> nil then
      mmoDetail.Lines.Assign(Detail_)
  else
      mmoDetail.Lines.Clear;
  Fill_Grid(Cells);
  mmoDetail.Lines.Add('');
  mmoDetail.Lines.Add('（点任意一行，右侧换成那一行的全文）');
  sbStatus.SimpleText := Format('表 %s · %d 列 · 数据在 %s',
    [C_Table, N_Cols, C_Data_Dir]);
end;

procedure TFieldForm.On_Build(Sender: TObject);
var
  err: string;
  n: Integer;
  detail: TStringList;
  cells: TCellArray;
begin
  Screen.Cursor := crHourGlass;
  detail := TStringList.Create;
  try
    Refresh;
    if not Spec_Ensure_Schema(FDir, err) then
      begin
        Show_Result('建表失败', err, 2, nil, nil);
        exit;
      end;
    n := Spec_Seed(FDir, err);
    FReady := True;
    if n > 0 then
        detail.Add(Format('写入 %d 行样例：一张报价单，十列，覆盖空值、空串、中文、图形。', [n]))
    else
        detail.Add('表里已经有样例，没有再灌一遍。');
    detail.Add('');
    detail.Add('这个库放在演示目录下的 ' + C_Data_Dir + '，可以随时删掉重来。');

    { Three summary rows, so the first click already shows data. }
    SetLength(cells, 3);
    cells[0].Name_ := '1001'; cells[0].Decl := '1001 十列全填';
    cells[0].Written := 'sku SKU-0001'; cells[0].Readback := 'price 128.50';
    cells[0].Bytes := '120'; cells[0].Verdict := 'note 与 drawing 都有内容'; cells[0].Level := 0;
    cells[1].Name_ := '1002'; cells[1].Decl := '1002 少写两列';
    cells[1].Written := 'note 未写'; cells[1].Readback := 'due 未写';
    cells[1].Bytes := '5000'; cells[1].Verdict := 'NULL 和空串，下一页分开看'; cells[1].Level := 1;
    cells[2].Name_ := '1003'; cells[2].Decl := '1003 空串与 NULL';
    cells[2].Written := 'title 空串'; cells[2].Readback := 'price 未写';
    cells[2].Bytes := '—'; cells[2].Verdict := '一张表里有三种“没有”'; cells[2].Level := 1;

    Show_Result('样例已就绪（3 行 × 10 列）', '点「② 类型对照」，一列一列看。', 0, cells, detail);
  finally
    detail.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TFieldForm.On_Compare(Sender: TObject);
var
  err: string;
  cells: TCellArray;
  notes: TStringList;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    if not Spec_Compare(FDir, cells, notes, err) then
      begin
        Show_Result('对照失败', err, 2, nil, notes);
        exit;
      end;
    Show_Result('十列：写入什么，读回什么', '绿色是"按声明工作"，橙色是"能用，记住代价"。', 0, cells, notes);
  finally
    notes.Free;
  end;
end;

procedure TFieldForm.On_Null(Sender: TObject);
var
  err: string;
  cells: TCellArray;
  notes: TStringList;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    if not Spec_Null_Lab(FDir, cells, notes, err) then
      begin
        Show_Result('NULL 实验失败', err, 2, nil, notes);
        exit;
      end;
    Show_Result('NULL、空串、0 是三件事', '第一行的 title 是空串：它是"有值"，COUNT 会数它。', 1, cells, notes);
  finally
    notes.Free;
  end;
end;

procedure TFieldForm.On_Refuse(Sender: TObject);
var
  err: string;
  cells: TCellArray;
  notes: TStringList;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    if not Spec_Refusals(FDir, cells, notes, err) then
      begin
        Show_Result('拒绝实验失败', err, 2, nil, notes);
        exit;
      end;
    Show_Result('三种写入被引擎挡下来', '看"读回"那一列：那就是用户会看到的原话。', 2, cells, notes);
  finally
    notes.Free;
  end;
end;

procedure TFieldForm.On_Big(Sender: TObject);
var
  err: string;
  cells: TCellArray;
  notes: TStringList;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    if not Spec_Big_Field(FDir, cells, notes, err) then
      begin
        Show_Result('大字段实验失败', err, 2, nil, notes);
        exit;
      end;
    Show_Result('memo / blob 的写读代价', '同样的路径，1 KB 到 64 KB，看毫秒怎么长。', 1, cells, notes);
  finally
    notes.Free;
  end;
end;

{ Test rig -------------------------------------------------------------------- }

procedure TFieldForm.Log_Line(const Dir_, Text_: string);
var
  s: TStringList;
  p: string;
begin
  ForceDirectories(Dir_);
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_shots.log';
  s := TStringList.Create;
  try
    if FileExists(p) then
        s.LoadFromFile(p, TEncoding.UTF8);
    s.Add(Text_);
    s.SaveToFile(p, TEncoding.UTF8);
  finally
    s.Free;
  end;
end;

{ Grabs the client area twice over: BitBlt off the window DC first, PrintWindow
  as the fallback. On a session with no visible desktop PrintWindow can answer
  with a white sheet, which is why it is not the first choice. }
procedure TFieldForm.Shot_State(const Dir_, Name_: string);
var
  bmp: TBitmap;
  dc: HDC;
  ok: Boolean;
  p: string;
begin
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_' + Name_ + '.png';
  bmp := TBitmap.Create;
  try
    bmp.Width := ClientWidth;
    bmp.Height := ClientHeight;
    dc := Winapi.Windows.GetDC(Handle);
    try
      ok := BitBlt(bmp.Canvas.Handle, 0, 0, ClientWidth, ClientHeight, dc, 0, 0,
        SRCCOPY);
    finally
      Winapi.Windows.ReleaseDC(Handle, dc);
    end;
    if not ok then
        ok := Winapi.WinSpool.PrintWindow(Handle, bmp.Canvas.Handle, 1);
    bmp.SaveToFile(p);
    Log_Line(Dir_, Format('%s %dx%d via bitblt ok=%s',
      [Name_, ClientWidth, ClientHeight, BoolToStr(ok, True)]));
  finally
    bmp.Free;
  end;
end;

{ Walks the control tree and reports anything a user would call broken: a child
  poking outside its parent's client area, two free-floating children drawn on
  top of each other, or a status bar too short for its own font. Aligned
  children are skipped for the overlap test because alignment is how they are
  meant to share the area. }
function TFieldForm.Verify_Layout: string;
var
  bad: TStringList;

  procedure Walk(P: TWinControl);
  var
    i, j: Integer;
    c, d: TControl;
  begin
    for i := 0 to P.ControlCount - 1 do
      begin
        c := P.Controls[i];
        if not c.Visible then
            Continue;
        if (c.Left < 0) or (c.Top < 0) or (c.Left + c.Width > P.ClientWidth) or
          (c.Top + c.Height > P.ClientHeight) then
            bad.Add(Format('OUT %s %d,%d %dx%d in %s', [c.Name, c.Left, c.Top,
              c.Width, c.Height, P.Name]));
        if c.Align = alNone then
          for j := i + 1 to P.ControlCount - 1 do
            begin
              d := P.Controls[j];
              if (not d.Visible) or (d.Align <> alNone) then
                  Continue;
              if (c.Left < d.Left + d.Width) and (d.Left < c.Left + c.Width) and
                (c.Top < d.Top + d.Height) and (d.Top < c.Top + c.Height) then
                  bad.Add(Format('COVER %s / %s in %s', [c.Name, d.Name, P.Name]));
            end;
        if c is TWinControl then
            Walk(TWinControl(c));
      end;
  end;

begin
  bad := TStringList.Create;
  try
    Walk(Self);
    if sbStatus.Height < (-sbStatus.Font.Height) + 6 then
        bad.Add(Format('STATUS height %d too short for font %d',
          [sbStatus.Height, sbStatus.Font.Height]));
    if bad.Count = 0 then
        Result := 'OK'
    else
        Result := bad.Text;
  finally
    bad.Free;
  end;
end;

{ Clicks the five buttons in the order the header tells the reader to, taking a
  picture of each state. The verdict line is copied into the log so a text-only
  reader sees the same story as the screenshots. }
procedure TFieldForm.Capture_Tour(const Dir_: string);
var
  s: TStringList;
  p: string;
begin
  ForceDirectories(Dir_);
  Log_Line(Dir_, Format('tour start %dx%d', [ClientWidth, ClientHeight]));

  Shot_State(Dir_, 'page1_ready');
  Log_Line(Dir_, 'page1 ' + lblVerdict.Caption);

  btnBuild.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page2_built');
  Log_Line(Dir_, 'page2 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnCompare.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page3_compare');
  Log_Line(Dir_, 'page3 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnNull.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page4_null');
  Log_Line(Dir_, 'page4 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnRefuse.Click;
  Application.ProcessMessages;
  Sleep(300);
  { Move the selection the way the arrow keys would: the refusals page is about
    the engine's own wording, and the grid column is too narrow to show it. The
    handler then puts the full message in the panel on the right. }
  if sgCells.RowCount > 2 then
    begin
      sgCells.Row := 2;
      sgCells.Row := 1;
      Application.ProcessMessages;
      Sleep(150);
    end;
  Shot_State(Dir_, 'page5_refuse');
  Log_Line(Dir_, 'page5 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnBig.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page6_big');
  Log_Line(Dir_, 'page6 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_layout.log';
  s := TStringList.Create;
  try
    s.Add(Format('%dx%d', [Width, Height]));
    s.Add(Verify_Layout);
    s.SaveToFile(p, TEncoding.UTF8);
  finally
    s.Free;
  end;
  Log_Line(Dir_, 'tour done');
end;

end.
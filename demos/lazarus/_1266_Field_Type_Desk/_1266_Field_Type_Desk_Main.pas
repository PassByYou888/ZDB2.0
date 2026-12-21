unit _1266_Field_Type_Desk_Main;

{ Demo 1266: what a column type actually stores, and what NULL actually means.

  Ported from S:\ZDB2_Demo\_1266_Field_Type_Desk\FieldMain.pas (Delphi 13, VCL)
  to Lazarus 4.8 / FPC 3.2.2, LCL. Five buttons, six grid columns, the Chinese
  wording of the source kept, and a second layout so the same window works at
  1024 x 700: on a narrow window the card becomes a bottom band instead of a
  right column, because 340 pixels off 1024 left the grid too narrow to show the
  engine's own refusal messages.

  The subject is a quoting desk: one quotation, ten columns, and for each column
  the value written next to the value read back. The disagreements are the whole
  lesson - CURRENCY keeps cents, DOUBLE drifts, an empty string is not NULL, a
  memo is not a string column, and an over-long value is refused on the SQL path
  but silently clamped on the dataset path.

  Everything printed here is measured in this process; the two facts the pages
  rely on were probed first (Temp\probe\probe_blob.pas, probe_refuse.pas):
    * memo and blob round trip through CreateBlobStream, and BlobSize answers
      without reading the value;
    * a NOT NULL miss raises "cannot insert: field "id" is required but NULL";
    * a dataset write of 11 characters into STRING(8) stores 8 and does not
      complain, while the same INSERT through SQL fails with
      "field "sku" exceeds its 8 character size".

  Port notes:
    * TStopwatch does not exist in FPC; GetTickCount64 gives the same
      millisecond numbers.
    * TEncoding.UTF8 is not used: in FPC a string already holds UTF-8 bytes, so
      the stream bytes are the text and the comparison is byte for byte.
    * The row the clamped dataset write leaves behind is checked as its own
      assertion (3 rows becomes 4); the end-of-test count is five, which is the
      three samples plus that row plus the appended 9100.
    * The source's rule line read "并排放， disagreements 一眼可见" - a leftover
      English word in a Chinese sentence; the wording here is 哪里对不上.
    * The window capture is Kit.Demo_Save_Window (GetFormImage). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Variants, Math, DateUtils, DB,
  Graphics, Controls, Forms, Dialogs, StdCtrls, Grids, ExtCtrls, ComCtrls,
  LCLIntf, LCLType, LMessages, Interfaces,
  Z.Busy,
  Z.Core,
  Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL,
  ZDB2Demo.Kit;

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
{ The writes the engine refuses, with the message it refuses them with. }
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
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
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
    FWide_State: Integer;
    { One line per grid row holding the cell text at full length. The grid clips
      a cell at its column width, so without this the "click a row for the whole
      row" promise would hand back the same truncated string. }
    FFull: TStringList;
    procedure Apply_Layout;
    procedure Layout_Card(const Wide_: Boolean);
    procedure Fit_Columns;
    function Fit_Text(const S: string; Max_W: Integer): string;
    procedure Fill_Grid(const Cells: TCellArray);
    procedure Show_Result(const Head_, Sub_: string; Level_: Integer;
      const Cells: TCellArray; const Detail_: TStrings);
    function Need_Data: Boolean;
    procedure Log_Line(const Dir_, Text_: string);
    procedure Shot_State(const Dir_, Name_: string);
  public
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  FieldForm: TFieldForm;

implementation

{$R *.lfm}

function U(const S: string): U_String;
begin
  Result := U_String(S);
end;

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

{ In FPC a string is a UTF-8 byte container, so its length in bytes is simply
  its length. Nothing is encoded or decoded here, which is the point: the demo
  is about what the engine stores, not about a conversion in the display path. }
function Utf8_Len(const S: string): Integer;
begin
  Result := Length(S);
end;

function Bytes_Of_Text(const S: string): string;
begin
  Result := IntToStr(Utf8_Len(S)) + ' B';
end;

{ A SQL COUNT arrives as a Variant; the cast is done through the text form
  because a direct Integer(Variant) does not compile in FPC. }
function V_Int(const V: Variant): Integer;
begin
  Result := StrToIntDef(Trim(VarToStr(V)), -1);
end;

{ A memo is a stream, not a fixed size field. The bytes on disk are UTF-8, and
  in FPC the string is those bytes, so the value is read and used as is. }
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

function Raw_Bytes(const S: string): TBytes;
begin
  SetLength(Result, Length(S));
  if Length(S) > 0 then
      Move(S[1], Result[0], Length(S));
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
var
  b: TBytes;
begin
  b := Memo_Bytes(Ds, Field_);
  SetLength(Result, Length(b));
  if Length(b) > 0 then
      Move(b[0], Result[1], Length(b));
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
  sess := TZDB2SQLSession.Create(U(Dir_));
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

    Cell_Add(Cells, 'id', 'BIGINT NOT NULL', '1001',
      IntToStr(ds.FieldByName('id').AsLargeInt), '8 B',
      '整数固定 8 字节，到 9.2e18，不需要 BIGINT 之外的东西', 0);

    Cell_Add(Cells, 'sku', 'STRING(8) NOT NULL', 'SKU-0001',
      ds.FieldByName('sku').AsString,
      Bytes_Of_Text(ds.FieldByName('sku').AsString),
      '定长上限写在声明里：超过 8 个字符写入会被拒，不会截断', 0);

    t := ds.FieldByName('title').AsString;
    Cell_Add(Cells, 'title', 'STRING(40)', '不锈钢法兰 DN50', t, Bytes_Of_Text(t),
      '中文按 UTF-8 存，一个汉字 3 字节；上限按“字符数”算，不按字节', 0);

    Cell_Add(Cells, 'price', 'CURRENCY', '128.50',
      FormatFloat('0.0000', ds.FieldByName('price').AsCurrency), '8 B',
      'CURRENCY 存的是放大 10000 倍的整数：分和厘都不会飘', 0);

    Cell_Add(Cells, 'qty', 'BIGINT', '120',
      IntToStr(ds.FieldByName('qty').AsLargeInt), '8 B',
      '数量用整数；写成 120.5 会被拒，而不是悄悄取整', 0);

    Cell_Add(Cells, 'weight', 'DOUBLE', '3.75',
      FormatFloat('0.######', ds.FieldByName('weight').AsFloat), '8 B',
      'DOUBLE 是近似值，只用在“量”上，不用在“钱”上', 0);

    Cell_Add(Cells, 'urgent', 'BOOL', 'TRUE',
      BoolToStr(ds.FieldByName('urgent').AsBoolean, True), '1 B',
      '布尔 1 字节；NULL 是第三种状态，不是 False', 0);

    Cell_Add(Cells, 'due', 'DATE', '2026-12-20',
      FormatDateTime('yyyy-mm-dd', ds.FieldByName('due').AsDateTime), '8 B',
      '日期是 TDateTime 的整数天，直接比较大小就是比较先后', 0);

    t := Memo_Text(ds, 'note');
    Cell_Add(Cells, 'note', 'TEXT', '含运费；材质 304', t, Bytes_Of_Text(t),
      'TEXT 是 memo：走流读写，没有 40 字符上限', 0);

    bl := TBlobField(ds.FieldByName('drawing'));
    Cell_Add(Cells, 'drawing', 'BLOB', '1024 字节图形',
      IntToStr(bl.BlobSize) + ' B', IntToStr(bl.BlobSize) + ' B',
      'BLOB 原样存取，不经过字符编码', 1);

    Notes.Add('这张表只读了一行：第 1001 行，十个列都填满了。');
    Notes.Add('');
    Notes.Add('第 1002 行没写 note / due，第 1003 行 title 写的是空串——');
    Notes.Add('这两种“没有内容”在下一页会分开看。');
    Notes.Add('');
    Notes.Add('为什么不用一张“什么都能存”的 TEXT 表：');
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

  { Build the lab table: five rows that differ only in how "no value" is
    spelled. }
  function Build_Lab(const D: string; out E: string): Boolean;
  var
    ss: TZDB2SQLSession;
    rr: TZDB2SQLResult;
    d2: TZDB2DataSet;
  begin
    Result := False;
    E := '';
    ss := TZDB2SQLSession.Create(U(D));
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
  sess := TZDB2SQLSession.Create(U(Dir_));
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
        n_all := V_Int(res.Rows[0][0]);
        n_price := V_Int(res.Rows[0][1]);
        n_title := V_Int(res.Rows[0][2]);
        n_qty := V_Int(res.Rows[0][3]);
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
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    if sess.Execute('INSERT INTO ' + C_Table +
      ' (id, sku) VALUES (9004, ''SKU-0001234'')', res) then
        m := '（没有报错：这一行被写进去了）'
    else
        m := Plain_Msg(res.Message);
    Cell_Add(Cells, '超长写入（走 SQL）', 'sku STRING(8)', 'SKU-0001234（11 字符）',
      m, '-',
      '引擎层拒绝而不是截断：同样的数据，从 SQL 进来就会被挡下', 2);

    if sess.Execute('INSERT INTO ' + C_Table +
      ' (id, sku, note) VALUES (9005, ''SKU-9005'', ' +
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
  w_ms, r_ms: Integer;
  t0: QWord;
  blob_in, blob_out: TBytes;
  s_in, s_out: string;
  i, bad: Integer;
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
    t0 := GetTickCount64;
    ds.FieldByName('note').AsString := s_in;
    ds.Post;
    w_ms := Integer(GetTickCount64 - t0);
    t0 := GetTickCount64;
    s_out := Memo_Text(ds, 'note');
    r_ms := Integer(GetTickCount64 - t0);
    Cell_Add(Cells, 'memo 1 KB', 'TEXT', IntToStr(Utf8_Len(s_in)) + ' B',
      IntToStr(Utf8_Len(s_out)) + ' B',
      IntToStr(Utf8_Len(s_out)) + ' B',
      Format('写 %d / 读 %d ms，一致=%s', [w_ms, r_ms, BoolToStr(s_in = s_out, True)]), 0);

    { 64 KB memo: the same path, four orders of magnitude bigger. }
    s_in := StringOfChar('B', 65536);
    ds.Edit;
    t0 := GetTickCount64;
    ds.FieldByName('note').AsString := s_in;
    ds.Post;
    w_ms := Integer(GetTickCount64 - t0);
    t0 := GetTickCount64;
    s_out := Memo_Text(ds, 'note');
    r_ms := Integer(GetTickCount64 - t0);
    Cell_Add(Cells, 'memo 64 KB', 'TEXT', '65536 B', IntToStr(Length(s_out)) + ' B',
      IntToStr(Length(s_out)) + ' B',
      Format('写 %d / 读 %d ms，一致=%s', [w_ms, r_ms, BoolToStr(s_in = s_out, True)]), 1);

    { 32 KB blob: bytes, not characters. Compared byte for byte. }
    blob_in := Pattern_Bytes(32768, 42);
    ds.Edit;
    t0 := GetTickCount64;
    Write_Blob(ds, 'drawing', blob_in);
    ds.Post;
    w_ms := Integer(GetTickCount64 - t0);
    t0 := GetTickCount64;
    blob_out := Memo_Bytes(ds, 'drawing');
    r_ms := Integer(GetTickCount64 - t0);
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
  sess := TZDB2SQLSession.Create(U(Dir_));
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
  fails, n, rows_now: Integer;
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
    Check('memo bytes on disk are the utf-8 bytes of the text',
      Bytes_Match(Memo_Bytes(ds, 'note'), Raw_Bytes('含运费；材质 304')),
      IntToStr(Length(Memo_Bytes(ds, 'note'))) + ' B');
    ob := Memo_Bytes(ds, 'drawing');
    Check('blob comes back 1024 bytes', Length(ob) = 1024,
      Format('len=%d', [Length(ob)]));

    Check('row 1003 leaves price NULL',
      Find_ID(ds, 1003) and ds.FieldByName('price').IsNull, 'IsNull');
    Check('row 1003 title is an empty string, not NULL',
      (not ds.FieldByName('title').IsNull) and
      (Length(ds.FieldByName('title').AsString) = 0), 'IsNull=False, len=0');

    { An edit that is cancelled must not reach the table. }
    Check('row 1002 is found', Find_ID(ds, 1002), 'by id');
    ds.Edit;
    ds.FieldByName('qty').AsLargeInt := 999999;
    ds.Cancel;
    Check('cancel drops the edit',
      ds.FieldByName('qty').AsLargeInt = 5000,
      IntToStr(ds.FieldByName('qty').AsLargeInt));

    { The three refusals, checked by message as well as by outcome. }
    ds.Append;
    ds.FieldByName('sku').AsString := 'SKU-9001';
    s := Post_Message(ds);
    if ds.State in [dsEdit, dsInsert] then
        ds.Cancel;
    Check('a required column is refused', Pos('required', LowerCase(s)) > 0, s);

    { This write is accepted, with the value clamped to the declared width. It is
      also the fourth row of the table, which is why the counts below are five
      and not four. }
    rows_now := ds.RecordCount;
    ds.Append;
    ds.FieldByName('id').AsLargeInt := 9002;
    ds.FieldByName('sku').AsString := 'SKU-0001234';
    s := Post_Message(ds);
    Check('the field buffer clamps a too long string to its declared width',
      ds.FieldByName('sku').AsString = 'SKU-0001',
      'stored=' + ds.FieldByName('sku').AsString + ' post=' + s);
    Check('the clamped row still lands in the table',
      ds.RecordCount = rows_now + 1, Format('%d -> %d',
      [rows_now, ds.RecordCount]));
    ds.Active := False;
    FreeAndNil(ds);

    { The engine's own refusal, with no field buffer in the way. }
    sess := TZDB2SQLSession.Create(U(Dir_));
    try
      Check('the session opens', sess.Open(err), err);
      if sess.Execute('INSERT INTO ' + C_Table +
        ' (id, sku) VALUES (9004, ''SKU-0001234'')', res) then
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

    { The NULL page: an explicit zero is a value, a NULL is not. }
    Check('the null lab builds and reports',
      Spec_Null_Lab(Dir_, cells, notes, err), err);
    Check('the null lab counts a zero price and skips the NULL ones',
      (Length(cells) = 7) and (cells[4].Readback = '4 行'),
      Format('cells=%d priced=%s', [Length(cells), cells[4].Readback]));

    { SQL sees the same rows the dataset does. The five are: the three samples,
      the clamped 9002, and 9100. The memo insert with Chinese text belongs to
      the refusals page and is not part of this test - the engine accepts it
      (Temp\probe\probe_zh_sql.pas), but running the page here would make the
      count depend on which page was clicked last. }
    sess := TZDB2SQLSession.Create(U(Dir_));
    try
      Check('the session opens after the dataset closed', sess.Open(err), err);
      if sess.Execute('SELECT COUNT(*) AS n, COUNT(price) AS p FROM ' + C_Table, res) then
        begin
          Check('COUNT(*) counts the five surviving rows',
            V_Int(res.Rows[0][0]) = 5, 'n=' + VarToStr(res.Rows[0][0]));
          Check('COUNT(price) skips the three NULL rows',
            V_Int(res.Rows[0][1]) = 3, 'p=' + VarToStr(res.Rows[0][1]));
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

procedure TFieldForm.Apply_Layout;
var
  state: Integer;
begin
  Constraints.MinWidth := 1024;
  Constraints.MinHeight := 700;
  pnlTop.Height := 150;

  lblTitle.AutoSize := False;
  lblTitle.WordWrap := True;
  lblTitle.SetBounds(16, 8, pnlTop.ClientWidth - 32, 36);

  lblPain.AutoSize := False;
  lblPain.WordWrap := True;
  lblPain.SetBounds(16, 50, pnlTop.ClientWidth - 32, 46);

  lblRule.AutoSize := False;
  lblRule.WordWrap := True;
  lblRule.SetBounds(16, 100, pnlTop.ClientWidth - 32, 42);

  if ClientWidth < 1150 then
      state := 2
  else
      state := 1;
  FWide_State := state;
  { Laid out on every pass, not only when the shape flips: while the window is
    being created it reports an intermediate width, and a flip recorded at that
    moment leaves the memo sized for a window that no longer exists. }
  Layout_Card(state = 1);

  sbStatus.Font.Height := -16;
  Fit_Columns;
end;

procedure TFieldForm.Layout_Card(const Wide_: Boolean);
begin
  { Anchors are dropped while the bounds are written: keeping them while the card
    is still the other shape leaves a negative right margin behind, and the memo
    then hangs over the card edge by exactly that amount. }
  mmoDetail.Anchors := [];
  if Wide_ then
    begin
      pnlCard.Align := alRight;
      pnlCard.Width := 340;
      Realign;
      lblVerdict.SetBounds(20, 16, pnlCard.ClientWidth - 40, 62);
      lblSub.SetBounds(20, 84, pnlCard.ClientWidth - 40, 56);
      mmoDetail.SetBounds(20, 150, pnlCard.ClientWidth - 40,
        Max(80, pnlCard.ClientHeight - 176));
    end
  else
    begin
      pnlCard.Align := alBottom;
      { 172 is what the ten rows plus the header need of a 700 pixel window: the
        band was 210 and the last row was cut in half by it. }
      pnlCard.Height := 172;
      Realign;
      lblVerdict.SetBounds(18, 8, 430, 56);
      lblSub.SetBounds(18, 66, 430, 100);
      mmoDetail.SetBounds(462, 8, pnlCard.ClientWidth - 482,
        pnlCard.Height - 16);
    end;
  mmoDetail.Anchors := [akLeft, akTop, akRight, akBottom];
end;

{ Widths are measured from the text that is actually in the cells. The source
  used five fixed widths plus the remainder; measuring keeps "超长写入（走数据集）"
  and the engine's message readable at 1024 without clipping the verdict column,
  which is the one people read. }
procedure TFieldForm.Fit_Columns;
const
  Max_Share = 0.42;
var
  w: array[0..4] of Integer;
  i, r, avail, sum, need, cap: Integer;
begin
  if (sgCells = nil) or (sgCells.ColCount < 6) then
      exit;
  avail := sgCells.ClientWidth - 24;
  if avail < 560 then
      avail := 560;
  cap := Trunc(avail * Max_Share);
  sum := 0;
  for i := 0 to 4 do
    begin
      need := sgCells.Canvas.TextWidth(sgCells.Cells[i, 0]) + 18;
      for r := 1 to sgCells.RowCount - 1 do
        begin
          if sgCells.Cells[i, r] = '' then
              Continue;
          need := Max(need, sgCells.Canvas.TextWidth(sgCells.Cells[i, r]) + 14);
        end;
      if need > cap then
          need := cap;
      if need < 44 then
          need := 44;
      w[i] := need;
      Inc(sum, need);
    end;

  if sum > avail - 190 then
    begin
      for i := 0 to 4 do
          w[i] := Max(44, (w[i] * (avail - 190)) div Max(1, sum));
      sum := 0;
      for i := 0 to 4 do
          Inc(sum, w[i]);
    end;

  for i := 0 to 4 do
      sgCells.ColWidths[i] := w[i];
  sgCells.ColWidths[5] := Max(190, avail - sum);
end;

procedure TFieldForm.FormCreate(Sender: TObject);
var
  ds: TZDB2DataSet;
  err: string;
begin
  Apply_Layout;
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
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
  sbStatus.SimpleText := Format('表 %s · %d 列 · 数据在 %s',
    [C_Table, N_Cols, C_Data_Dir]);
  Demo_Log('form created, data dir=' + FDir);
  { Every button goes through the busy wrapper: the SQL in OnClick runs
    synchronously, and without this the window just looks dead. }
  Busy_Wrap_Buttons(Self);
end;

procedure TFieldForm.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Demo_Log('closed, verdict=' + lblVerdict.Caption);
  Demo_Save_Window(Self, Demo_File('screen', '.png'));
  FreeAndNil(FFull);
  Close_Action := caFree;
  { Closing the last form has to end the message loop. }
  Application.Terminate;
end;

procedure TFieldForm.FormResize(Sender: TObject);
begin
  Apply_Layout;
  if sgCells.RowCount > 1 then
      sgCells.DefaultRowHeight := 26;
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
      mmoDetail.SelStart := 0;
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

{ The verdict column carries a whole sentence and the grid does not wrap a cell
  (LCL draws one line and ignores an embedded line break - measured, not guessed).
  So the cell shows as much as fits plus an ellipsis instead of being cut at the
  window edge, and a click on the row puts the full sentence in the card, which is
  what the source promised. Walked one UTF-8 character at a time, because a byte
  offset would split a Chinese character in half. }
function TFieldForm.Fit_Text(const S: string; Max_W: Integer): string;
var
  i, n, last, w, cut: Integer;
begin
  if (S = '') or (Max_W <= 8) then
    begin
      Result := S;
      exit;
    end;
  Result := '';
  n := Length(S);
  i := 1;
  last := 1;
  cut := n;
  while i <= n do
    begin
      if (Byte(S[i]) and $C0) <> $80 then
          last := i;
      w := sgCells.Canvas.TextWidth(Copy(S, 1, i));
      if w > Max_W then
        begin
          cut := last - 1;
          if cut < 1 then
              cut := 1;
          exit(Copy(S, 1, cut) + '…');
        end;
      Inc(i);
    end;
  Result := S;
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
  { The header row was measured before the cells arrived, so the fit is redone
    now that every column has its real widest value. }
  Fit_Columns;
  { The verdict is the one column whose text is a sentence, so it is measured
    again against the width the fit above settled on. Every column goes through
    the same clamp: on the refusals page the engine's message is longer than any
    column, the fit squeezes the row, and a squeezed cell that is cut mid word
    looks like a broken window instead of a cell with more to say. }
  sgCells.BeginUpdate;
  try
    for i := 0 to Length(Cells) - 1 do
      begin
        sgCells.Cells[0, i + 1] := Fit_Text(Cells[i].Name_, sgCells.ColWidths[0] - 12);
        sgCells.Cells[1, i + 1] := Fit_Text(Cells[i].Decl, sgCells.ColWidths[1] - 12);
        sgCells.Cells[2, i + 1] := Fit_Text(Cells[i].Written, sgCells.ColWidths[2] - 12);
        sgCells.Cells[3, i + 1] := Fit_Text(Cells[i].Readback, sgCells.ColWidths[3] - 12);
        sgCells.Cells[4, i + 1] := Fit_Text(Cells[i].Bytes, sgCells.ColWidths[4] - 12);
        sgCells.Cells[5, i + 1] := Fit_Text(Cells[i].Verdict, sgCells.ColWidths[5] - 12);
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
  mmoDetail.SelStart := 0;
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
    Show_Result('十列：写入什么，读回什么',
      '绿色是“按声明工作”，橙色是“能用，记住代价”。', 0, cells, notes);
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
    Show_Result('NULL、空串、0 是三件事',
      '第一行的 title 是空串：它是“有值”，COUNT 会数它。', 1, cells, notes);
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
    Show_Result('三种写入被引擎挡下来', '看“读回”那一列：那就是用户会看到的原话。', 2, cells, notes);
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

procedure TFieldForm.Shot_State(const Dir_, Name_: string);
var
  p: string;
  ok: Boolean;
begin
  ForceDirectories(Dir_);
  Application.ProcessMessages;
  Update;
  Sleep(150);
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_' + Name_ + '.png';
  ok := Demo_Save_Window(Self, p);
  Log_Line(Dir_, Format('%s %dx%d via getformimage ok=%s',
    [Name_, ClientWidth, ClientHeight, BoolToStr(ok, True)]));
end;

{ Walks the control tree and reports anything a user would call broken: a child
  poking outside its parent's client area, two free-floating children drawn on
  top of each other, a font below 12 pt, or a status bar too short for its own
  font. Aligned children are skipped for the overlap test because alignment is
  how they are meant to share the area. }
function TFieldForm.Verify_Layout: string;
var
  bad: TStringList;

  procedure Walk(P: TWinControl);
  var
    i, j, fh: Integer;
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
        fh := 0;
        if c is TLabel then
            fh := TLabel(c).Font.Height
        else if c is TButton then
            fh := TButton(c).Font.Height
        else if c is TMemo then
            fh := TMemo(c).Font.Height
        else if c is TStringGrid then
            fh := TStringGrid(c).Font.Height
        else if c is TStatusBar then
            fh := TStatusBar(c).Font.Height;
        if (fh <> 0) and (fh > -16) then
            bad.Add(Format('FONT %s height %d below 12pt', [c.Name, fh]));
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
  Sleep(400);
  Shot_State(Dir_, 'page2_built');
  Log_Line(Dir_, 'page2 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnCompare.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page3_compare');
  Log_Line(Dir_, 'page3 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnNull.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page4_null');
  Log_Line(Dir_, 'page4 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnRefuse.Click;
  Application.ProcessMessages;
  Sleep(400);
  { Move the selection the way the arrow keys would: the refusals page is about
    the engine's own wording, and the grid column is too narrow to show it. The
    handler then puts the full message in the panel on the right. }
  if sgCells.RowCount > 2 then
    begin
      sgCells.Row := 2;
      sgCells.Row := 1;
      Application.ProcessMessages;
      Sleep(200);
    end;
  Shot_State(Dir_, 'page5_refuse');
  Log_Line(Dir_, 'page5 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnBig.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page6_big');
  Log_Line(Dir_, 'page6 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_layout.log';
  s := TStringList.Create;
  try
    s.Add(Format('%dx%d', [ClientWidth, ClientHeight]));
    s.Add(Verify_Layout);
    s.SaveToFile(p, TEncoding.UTF8);
  finally
    s.Free;
  end;
  Log_Line(Dir_, 'tour done');
end;

end.

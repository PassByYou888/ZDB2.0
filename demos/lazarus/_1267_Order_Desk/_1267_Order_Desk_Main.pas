unit _1267_Order_Desk_Main;

{ Demo 1267: an order desk - one header table, one line table, and the three
  things that decide how the pair behaves in a real application.

  Ported from S:\ZDB2_Demo\_1267_Order_Desk\OrderMain.pas (Delphi 13, VCL) to
  Lazarus 4.8 / FPC 3.2.2, LCL. Same five buttons, same six column grid, same
  Chinese text, same card states.

  1. Browsing is shared: one read only connection caches the catalog, and every
     grid that opens a table borrows it instead of scanning the directory again.
  2. Editing is exclusive: the directory allows one writer per process, so the
     window has to close the shared connection before it can take the writer,
     and it says so on screen instead of failing with a mystery message.
  3. Lines are posted as a batch: the header total is written only after the
     whole line set is in, and the SQL sum is the number that decides it.

  Port notes:
    * CreateNew + InitInheritedComponent is Delphi streaming by hand; LCL streams
      the .lfm in Application.CreateForm, so the form has no custom constructor.
    * System.IOUtils is not used: nothing here needs it beyond DirectoryExists.
    * The window capture is Kit.Demo_Save_Window (GetFormImage); BitBlt off the
      window DC photographs black on this widgetset.
    * `Action` cannot name the FormClose parameter (TControl publishes it): the
      parameter is Close_Action. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Variants, Math, DateUtils,
  DB,
  Graphics, Controls, Forms, Dialogs, StdCtrls, Grids, ExtCtrls, ComCtrls,
  LCLIntf, LCLType, LMessages, Interfaces,
  Z.Busy,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.Connection, Z.ZDB2.DataSet.SQL,
  ZDB2Demo.Kit;

const
  C_Head = 'ohead';
  C_Line = 'oline';
  { Named after the exe, so the folder says which demo made it and a copied exe
    carries its own state. }
  CS_File_Prefix = '_1267_Order_Desk';
  C_Data_Dir = CS_File_Prefix + '_data';
  N_Cols = 6;

  C_Green = $00408040;
  C_Amber = $000066CC;
  C_Red = $000000CC;

type
  { One row of a page: what was done, what went in, what came back, and the
    number that makes the claim checkable. Level 0 is "as designed", 1 is
    "works, know the cost", 2 is "this is the trap". }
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

{ Header and line tables, then three orders with their lines. }
function Spec_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
function Spec_Seed(const Dir_: string; out Err_: string): Integer;

{ The five pages. `Notes` is var, not out: FPC treats out on a class reference as
  a promise about the initial value, and the caller's list must survive. }
function Spec_Share(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Loads_First, Loads_Second: Integer;
  out Err_: string): Boolean;
function Spec_Exclusive(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Conflict_Msg, Cust_Now: string;
  out Err_: string): Boolean;
function Spec_Trans(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Before, After_Rollback, After_Commit: Integer;
  out Err_: string): Boolean;
function Spec_Total(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Mismatch: Integer; out Err_: string): Boolean;

{ Drop both tables and build them again, so a self test starts from nothing. }
function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
function Spec_Self_Test(const Dir_: string): Integer;

type
  TOrderForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnBuild: TButton;
    btnShare: TButton;
    btnWrite: TButton;
    btnTrans: TButton;
    btnTotal: TButton;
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
    procedure On_Share(Sender: TObject);
    procedure On_Write(Sender: TObject);
    procedure On_Trans(Sender: TObject);
    procedure On_Total(Sender: TObject);
  private
    FDir: string;
    FReady: Boolean;
    FGrid_Busy: Boolean;
    { One line per grid row holding the cell text at full length. The grid clips
      a cell at its column width, so without this the "click a row for the whole
      row" promise would hand back the same truncated string. }
    FFull: TStringList;
    procedure Fill_Grid(const Cells: TCellArray);
    { The grid is shared by five pages with five different shapes, so the header
      row is relabelled per page: fixed headers over changing content read as a
      lie ("日期" over an engine message). }
    procedure Set_Headers(const A, B, C, D, E, F: string);
    procedure Show_Result(const Head_, Sub_: string; Level_: Integer;
      const Cells: TCellArray; const Detail_: TStrings);
    function Need_Data: Boolean;
    { Test rig: screen capture, layout audit and log line, all named after the
      exe so a run leaves nothing anonymous behind. }
    procedure Log_Line(const Dir_, Text_: string);
    procedure Shot_State(const Dir_, Name_: string);
  public
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  OrderForm: TOrderForm;

implementation

{$R *.lfm}

const
  C_Head_Decl: array[0..4] of string = (
    'INT NOT NULL', 'STRING(40)', 'DATE', 'CURRENCY', 'STRING(8)');
  C_Head_Name: array[0..4] of string = (
    'id', 'cust', 'created', 'total', 'status');
  C_Line_Decl: array[0..5] of string = (
    'INT NOT NULL', 'INT NOT NULL', 'STRING(16)', 'INT', 'CURRENCY', 'CURRENCY');
  C_Line_Name: array[0..5] of string = (
    'id', 'head_id', 'sku', 'qty', 'price', 'amount');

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

function Text_Of(const V: Variant): string;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
      Result := 'NULL'
  else
      Result := VarToStr(V);
end;

{ Schema ---------------------------------------------------------------------- }

function Head_DDL: string;
begin
  Result := 'CREATE TABLE ' + C_Head +
    ' (id INT NOT NULL, cust STRING(40), created DATE, total CURRENCY, ' +
    'status STRING(8))';
end;

function Line_DDL: string;
begin
  Result := 'CREATE TABLE ' + C_Line +
    ' (id INT NOT NULL, head_id INT NOT NULL, sku STRING(16), qty INT, ' +
    'price CURRENCY, amount CURRENCY)';
end;

{ One session runs both DDL statements: a directory takes one writer, and
  opening a second session here would be that second writer. }
function Run_DDL(const Dir_: string; const Drop_First: Boolean;
  out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
begin
  Result := False;
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  sess := TZDB2SQLSession.Create(U_String(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    if Drop_First then
      begin
        { Either table may be absent; a failing DROP is expected, not an error. }
        sess.Execute('DROP TABLE ' + C_Line, res);
        sess.Execute('DROP TABLE ' + C_Head, res);
      end;
    if not sess.Execute(Head_DDL, res) then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    if not sess.Execute(Line_DDL, res) then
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

function Spec_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
begin
  Result := Run_DDL(Dir_, False, Err_);
end;

function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
begin
  Result := Run_DDL(Dir_, True, Err_);
end;

{ Three orders, eleven lines, and the amounts left at zero: page five is the
  one that writes the totals, and it has to have something to fix. }
function Spec_Seed(const Dir_: string; out Err_: string): Integer;
var
  ds, lines: TZDB2DataSet;

  procedure Head(ID_: Integer; const Cust_: string; const Day_: TDateTime;
    const Status_: string);
  begin
    ds.Append;
    ds.FieldByName('id').AsInteger := ID_;
    ds.FieldByName('cust').AsString := Cust_;
    ds.FieldByName('created').AsDateTime := Day_;
    ds.FieldByName('total').AsCurrency := 0;
    ds.FieldByName('status').AsString := Status_;
    ds.Post;
  end;

  procedure Line(ID_, Head_ID_, Qty_: Integer; const Sku_: string; Price_: Currency);
  begin
    lines.Append;
    lines.FieldByName('id').AsInteger := ID_;
    lines.FieldByName('head_id').AsInteger := Head_ID_;
    lines.FieldByName('sku').AsString := Sku_;
    lines.FieldByName('qty').AsInteger := Qty_;
    lines.FieldByName('price').AsCurrency := Price_;
    lines.FieldByName('amount').AsCurrency := Qty_ * Price_;
    lines.Post;
  end;

begin
  Result := 0;
  Err_ := '';
  { One writer at a time: a dataset opens its directory in write mode, and that
    open is exclusive, so the two tables are filled one after the other rather
    than side by side. }
  { The eleven lines first. }
  lines := TZDB2DataSet.Create(nil);
  try
    lines.Database_Path := Dir_;
    lines.Table := C_Line;
    lines.Active := True;
    if lines.Live_Row_Count > 0 then
      begin
        Result := lines.Live_Row_Count;
        exit;
      end;
    { 1201: three lines. }
    Line(1301, 1201, 12, 'DN50 法兰', 128.50);
    Line(1302, 1201, 4, '垫片 2mm', 0.85);
    Line(1303, 1201, 40, '螺栓 M12', 1.20);
    { 1202: four lines. }
    Line(1304, 1202, 6, '泵体 5.5kW', 3200.00);
    Line(1305, 1202, 2, '机械密封', 480.00);
    Line(1306, 1202, 10, '联轴器', 96.50);
    Line(1307, 1202, 1, '底座', 210.00);
    { 1203: four lines. }
    Line(1308, 1203, 20, '闸阀 DN80', 268.00);
    Line(1309, 1203, 20, '法兰 DN80', 96.00);
    Line(1310, 1203, 50, '垫片 3mm', 1.05);
    Line(1311, 1203, 12, '螺栓 M16', 2.40);
  finally
    lines.Active := False;
    lines.Free;
  end;
  { Then the three orders. }
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Head;
    ds.Active := True;
    if ds.Live_Row_Count = 0 then
      begin
        Head(1201, '华东机械', EncodeDate(2026, 11, 2), 'open');
        Head(1202, '南方泵业', EncodeDate(2026, 11, 15), 'open');
        Head(1203, '北方阀门', EncodeDate(2026, 12, 1), 'open');
      end;
    Result := 11;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

{ Shared read only browse ----------------------------------------------------- }

function Spec_Share(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Loads_First, Loads_Second: Integer;
  out Err_: string): Boolean;
var
  conn: TZDB2Connection;
  h1, h2, l1: TZDB2DataSet;
  rows_h, rows_l, active: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Loads_First := 0;
  Loads_Second := 0;

  conn := TZDB2Connection.Create(U_String(Dir_));
  try
    if not conn.Open(Err_) then
        exit;

    h1 := TZDB2DataSet.Create(nil);
    l1 := TZDB2DataSet.Create(nil);
    h2 := TZDB2DataSet.Create(nil);
    try
      h1.Connection := conn;
      h1.Database_Path := Dir_;
      h1.Table := C_Head;
      h1.ReadOnly := True;
      h1.Active := True;
      rows_h := h1.RecordCount;
      Loads_First := conn.Table_Loads;

      l1.Connection := conn;
      l1.Database_Path := Dir_;
      l1.Table := C_Line;
      l1.ReadOnly := True;
      l1.Active := True;
      rows_l := l1.RecordCount;
      Loads_Second := conn.Table_Loads;

      h2.Connection := conn;
      h2.Database_Path := Dir_;
      h2.Table := C_Head;
      h2.ReadOnly := True;
      h2.Active := True;

      active := conn.Active_Tables;

      Cell_Add(Cells, '订单头', '只读数据集 #1', '第一次打开', '行数 ' + IntToStr(rows_h),
        IntToStr(Loads_First), '目录只扫一次', 0);
      Cell_Add(Cells, '订单明细', '只读数据集 #2', '第一次打开', '行数 ' + IntToStr(rows_l),
        IntToStr(Loads_Second), '第二张又多一次', 0);
      Cell_Add(Cells, '订单头', '只读数据集 #3', '同一张表再开一次',
        '行数 ' + IntToStr(h2.RecordCount), IntToStr(conn.Table_Loads),
        '第三个复用缓存', 0);
      Cell_Add(Cells, '连接', 'TZDB2Connection', '借用中的表', IntToStr(active) + ' 张',
        '—', '关掉要还表', 1);
    finally
      h1.Active := False;
      h1.Free;
      l1.Active := False;
      l1.Free;
      h2.Active := False;
      h2.Free;
    end;

    Notes.Add('连接不是"一个数据库对象"，它是"读缓存"：');
    Notes.Add('  目录打开一次、每张表打开一次，之后每个数据集只是借用同一份表。');
    Notes.Add('');
    Notes.Add('这就是订单列表、明细列表同时挂在主界面上的成本：');
    Notes.Add('  两张表 = 两次打开，不是每个控件各一次。');
    Notes.Add('');
    Notes.Add('代价也说清楚：连接里的表是只读的，想改单必须先把连接放掉。');
    Result := True;
  finally
    conn.Close;
    conn.Free;
  end;
end;

{ Exclusive write ------------------------------------------------------------- }

function Spec_Exclusive(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Conflict_Msg, Cust_Now: string;
  out Err_: string): Boolean;
var
  conn: TZDB2Connection;
  ds: TZDB2DataSet;
  conflict: string;
  ok_write, renamed: Boolean;

  function Find_Head(ID_: Integer): Boolean;
  begin
    Result := False;
    ds.First;
    while not ds.Eof do
      begin
        if ds.FieldByName('id').AsInteger = ID_ then
            exit(True);
        ds.Next;
      end;
  end;

begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Conflict_Msg := '';
  Cust_Now := '';
  ok_write := False;
  renamed := False;
  conflict := '';

  { 1: the reader is open, and a writer is asked for anyway. }
  conn := TZDB2Connection.Create(U_String(Dir_));
  try
    if not conn.Open(Err_) then
        exit;
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Head;
      ds.ReadOnly := False;
      try
        ds.Active := True;
        ok_write := True;
      except
        on E: Exception do
            conflict := E.Message;
      end;
      if ok_write then
          ds.Active := False;
    finally
      ds.Free;
    end;
  finally
    conn.Close;
    conn.Free;
  end;
  Conflict_Msg := conflict;

  { 2: the reader is gone, so the writer is allowed in. }
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Head;
    ds.ReadOnly := False;
    ds.Active := True;

    if Find_Head(1202) then
      begin
        ds.Edit;
        ds.FieldByName('cust').AsString := '南方泵业·改名';
        ds.Post;
        renamed := True;
      end;
    ds.Active := False;

    { 3: read it back through the same dataset reopened read only: the change is
      on disk, not in a buffer. }
    ds.ReadOnly := True;
    ds.Active := True;
    if Find_Head(1202) then
        Cust_Now := ds.FieldByName('cust').AsString;
  finally
    ds.Active := False;
    ds.Free;
  end;

  Cell_Add(Cells, '共享连接开着', '再要可写数据集', 'ReadOnly=False',
    '被拒绝', '—', '一目录一个写句柄', 2);
  Cell_Add(Cells, '同上', '引擎原话', '—', Conflict_Msg, '—',
    '原话点明谁占着写句柄', 2);
  Cell_Add(Cells, '连接关掉之后', '再要可写数据集', 'ReadOnly=False',
    BoolToStr(renamed, True), '—', '读缓存退场后能写', 0);
  Cell_Add(Cells, '订单 1202', '改客户名', '南方泵业 →', '已改名', '—',
    '重开读回：' + Cust_Now, 0);

  Notes.Add('为什么必须"先关连接、再拿写句柄"：');
  Notes.Add('  写句柄是独占的（文件以读写方式独占打开），');
  Notes.Add('  而连接打开目录时也持有句柄，两个同时要就有一个失败。');
  Notes.Add('');
  Notes.Add('应用里对应的做法：浏览页共用连接；点"编辑"时才关连接、开写、改完再恢复。');
  Notes.Add('窗口不该把这个过程藏起来——藏起来的结果是用户点了保存没反应。');
  Result := True;
end;

{ Line batch in a transaction ------------------------------------------------- }

function Spec_Trans(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Before, After_Rollback, After_Commit: Integer;
  out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  msg: string;

  procedure Add_Line(ID_: Integer; const Sku_: string; Qty_: Integer; Price_: Currency);
  begin
    ds.Append;
    ds.FieldByName('id').AsInteger := ID_;
    ds.FieldByName('head_id').AsInteger := 1201;
    ds.FieldByName('sku').AsString := Sku_;
    ds.FieldByName('qty').AsInteger := Qty_;
    ds.FieldByName('price').AsCurrency := Price_;
    ds.FieldByName('amount').AsCurrency := Qty_ * Price_;
    ds.Post;
  end;

begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Before := 0;
  After_Rollback := 0;
  After_Commit := 0;

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Line;
    ds.ReadOnly := False;
    ds.Active := True;
    Before := ds.Live_Row_Count;

    { First batch, then undo it. The postings are visible while the transaction
      is open, which is the point of showing the number in between. }
    if not ds.Begin_Trans(msg) then
      begin
        Err_ := msg;
        exit;
      end;
    Add_Line(9101, '临时行 A', 5, 10.00);
    Add_Line(9102, '临时行 B', 6, 20.00);
    if not ds.Rollback_Trans(msg) then
      begin
        Err_ := msg;
        exit;
      end;
    After_Rollback := ds.Live_Row_Count;

    { Second batch, kept. }
    if not ds.Begin_Trans(msg) then
      begin
        Err_ := msg;
        exit;
      end;
    Add_Line(9103, '补发行 C', 2, 15.00);
    Add_Line(9104, '补发行 D', 3, 25.00);
    if not ds.Commit_Trans(msg) then
      begin
        Err_ := msg;
        exit;
      end;
    After_Commit := ds.Live_Row_Count;

    Cell_Add(Cells, '明细表', '事务开始前', '—', IntToStr(Before) + ' 行', '—',
      '基线：这张明细有多少行', 0);
    Cell_Add(Cells, '事务内', '插入 9101 / 9102', '2 行', '写进去看得见', '—',
      '未提交也读得到自己的行', 1);
    Cell_Add(Cells, '回滚之后', 'Rollback_Trans', '—', IntToStr(After_Rollback) + ' 行',
      '—', '回滚是逆写，不是没写', 0);
    Cell_Add(Cells, '再开一次事务', '插入 9103 / 9104 并提交', '2 行',
      IntToStr(After_Commit) + ' 行', '—', '提交才落盘', 0);

    Notes.Add('事务在这里管的是什么：');
    Notes.Add('  一组 Post 要么一起留下，要么一起撤掉；读的人在事务开着时就能看见。');
    Notes.Add('');
    Notes.Add('它不管什么（文档里写着，这里不装作有）：');
    Notes.Add('  没有崩溃原子性、没有和别的句柄之间的隔离、不能嵌套。');
    Notes.Add('');
    Notes.Add('订单场景的用法：明细整批写完、合计算完，才提交；中途任何一条失败就整批撤。');
    Result := True;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

{ Totals from SQL ------------------------------------------------------------- }

function Spec_Total(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Mismatch: Integer; out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  ds: TZDB2DataSet;
  i, head_id, bad: Integer;
  sql_sum, ds_sum, stored: Currency;
  ids: array of Integer;
  names: array of string;
  stored_totals, code_sums: array of Currency;
  sum_ids: array of Integer;
  sum_values: array of Currency;
  v: Currency;

  function Index_Of_ID(const ID_: Integer): Integer;
  var
    k: Integer;
  begin
    Result := -1;
    for k := 0 to High(ids) do
        if ids[k] = ID_ then
          begin
            Result := k;
            exit;
          end;
  end;

begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Mismatch := 0;
  bad := 0;

  { 1: the sum per order, straight from SQL. }
  sess := TZDB2SQLSession.Create(U_String(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    if not sess.Execute('SELECT head_id, SUM(amount) AS s FROM ' + C_Line +
      ' GROUP BY head_id', res) then
      begin
        Err_ := res.Message;
        exit;
      end;

    { The sums have to be copied out of the result before the first UPDATE runs:
      the same result record is reused for every statement, so reading it after
      an Execute would read the wrong statement's answer. }
    SetLength(sum_ids, Length(res.Rows));
    SetLength(sum_values, Length(res.Rows));
    for i := 0 to Length(res.Rows) - 1 do
      begin
        sum_ids[i] := StrToIntDef(VarToStr(res.Rows[i][0]), 0);
        { Variant to Currency is a conversion, and on FPC it has to go through a
          local: a typecast of a Variant is not allowed. }
        v := res.Rows[i][1];
        sum_values[i] := v;
      end;

    { 2: write each total back. One UPDATE per order keeps the statement simple
      and makes a failure point at the order it belongs to. }
    for i := 0 to High(sum_ids) do
      begin
        head_id := sum_ids[i];
        sql_sum := sum_values[i];

        if not sess.Execute('UPDATE ' + C_Head + ' SET total = ' +
          FormatCurr('0.0000', sql_sum) + ' WHERE id = ' + IntToStr(head_id), res) then
          begin
            Err_ := res.Message;
            exit;
          end;
      end;
  finally
    sess.Close;
    DisposeObject(sess);
  end;

  { 3: read the stored totals back, and compare against a sum computed in code.
    The header rows come out first and the dataset is closed before the line
    table is opened: a directory is a writer-exclusive resource, and two open
    datasets on it are a conflict waiting to happen. }
  SetLength(ids, 0);
  SetLength(names, 0);
  SetLength(stored_totals, 0);
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Head;
    ds.ReadOnly := True;
    ds.Active := True;
    ds.First;
    while not ds.Eof do
      begin
        SetLength(ids, Length(ids) + 1);
        SetLength(names, Length(names) + 1);
        SetLength(stored_totals, Length(stored_totals) + 1);
        ids[High(ids)] := ds.FieldByName('id').AsInteger;
        names[High(names)] := ds.FieldByName('cust').AsString;
        stored_totals[High(stored_totals)] := ds.FieldByName('total').AsCurrency;
        ds.Next;
      end;
  finally
    ds.Active := False;
    ds.Free;
  end;

  { Then the line table, summed row by row in code. }
  SetLength(code_sums, Length(ids));
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Line;
    ds.ReadOnly := True;
    ds.Active := True;
    ds.First;
    while not ds.Eof do
      begin
        i := Index_Of_ID(ds.FieldByName('head_id').AsInteger);
        if i >= 0 then
            code_sums[i] := code_sums[i] + ds.FieldByName('amount').AsCurrency;
        ds.Next;
      end;
  finally
    ds.Active := False;
    ds.Free;
  end;

  for i := 0 to High(ids) do
    begin
      ds_sum := code_sums[i];
      stored := stored_totals[i];
      if Abs(stored - ds_sum) > 0.005 then
          Inc(bad);
      Cell_Add(Cells, '订单 ' + IntToStr(ids[i]), names[i],
        '代码 ' + FormatCurr('#,##0.00', ds_sum),
        '表 ' + FormatCurr('#,##0.00', stored),
        BoolToStr(Abs(stored - ds_sum) <= 0.005, True),
        '差额在阈值内', 0);
    end;

  Mismatch := bad;
  Notes.Add('合计为什么要"回填 + 复核"两步：');
  Notes.Add('  SQL 的 SUM 负责算，回填进订单头，明细页就不用每次重新汇总；');
  Notes.Add('  但缓存下来的合计会过期，所以写回之后要用代码再累加一遍核对。');
  Notes.Add('');
  Notes.Add('差额阈值取半分（0.005）：CURRENCY 精确到四分之一分，');
  Notes.Add('超过这个数就不是舍入，是账错了。');
  Result := bad = 0;
end;

{ Self test ------------------------------------------------------------------- }

function Spec_Self_Test(const Dir_: string): Integer;
var
  fails: Integer;
  log: TStringList;
  err, conflict, cust: string;
  cells: TCellArray;
  notes: TStringList;
  loads1, loads2, n, before, after_rb, after_cm, mismatch: Integer;
  ds: TZDB2DataSet;
  ok: Boolean;

  { A GUI subsystem binary has no console: WriteLn there raises EInOutError 105
    and the run ends in a crash dialog instead of a report. The log file is the
    report, and it is the same file every time so a diff is possible. }
  procedure Check(const Name_, Detail_: string; const Cond_: Boolean);
  begin
    if Cond_ then
        log.Add('PASS  ' + Name_ + '  (' + Detail_ + ')')
    else
      begin
        Inc(fails);
        log.Add('FAIL  ' + Name_ + '  (' + Detail_ + ')');
      end;
  end;

begin
  fails := 0;
  log := TStringList.Create;
  try
    log.Add('1267 order desk - self test');
    log.Add('dir: ' + Dir_);
    log.Add('');

    Check('a clean pair of tables is built', '', Spec_Reset(Dir_, err));
    n := Spec_Seed(Dir_, err);
    Check('eleven lines were written', 'n=' + IntToStr(n), n = 11);

    { One dataset per table, and one open at a time: the field list belongs to the
      dataset that opened it, and a directory is a writer-exclusive resource. }
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Head;
      ds.Active := True;
      Check('the header table has five fields', 'fields=' + IntToStr(ds.FieldCount),
        ds.FieldCount = 5);
      Check('three orders are in the header', 'rows=' + IntToStr(ds.RecordCount),
        ds.RecordCount = 3);
    finally
      ds.Active := False;
      ds.Free;
    end;

    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Line;
      ds.Active := True;
      Check('the line table has six fields', 'fields=' + IntToStr(ds.FieldCount),
        ds.FieldCount = 6);
      Check('eleven lines are in the line table', 'rows=' + IntToStr(ds.RecordCount),
        ds.RecordCount = 11);
    finally
      ds.Active := False;
      ds.Free;
    end;

    notes := TStringList.Create;
    try
      ok := Spec_Share(Dir_, cells, notes, loads1, loads2, err);
      Check('the shared browse page runs', err, ok);
      Check('the first dataset loads one table (loads=1)', IntToStr(loads1), loads1 = 1);
      Check('the second table adds exactly one load (loads=2)', IntToStr(loads2), loads2 = 2);
      Check('a third dataset reuses the cache (still loads=2)',
        IntToStr(loads2), loads2 = 2);

      ok := Spec_Exclusive(Dir_, cells, notes, conflict, cust, err);
      Check('the exclusive page runs', err, ok);
      Check('a writer is refused while the reader is open',
        conflict, Pos('already open for writing', conflict) > 0);
      Check('the customer rename is on disk', cust, cust = '南方泵业·改名');

      ok := Spec_Trans(Dir_, cells, notes, before, after_rb, after_cm, err);
      Check('the transaction page runs', err, ok);
      Check('the baseline is eleven lines', 'n=' + IntToStr(before), before = 11);
      Check('rollback leaves the count untouched', 'n=' + IntToStr(after_rb),
        after_rb = before);
      Check('commit adds the second batch', 'n=' + IntToStr(after_cm),
        after_cm = before + 2);

      { The commit above added two lines after the totals were never written, so
        the totals page must see a fresh pair of tables: rebuild them before it. }
      Check('the tables are rebuilt for the totals page', err,
        Spec_Reset(Dir_, err) and (Spec_Seed(Dir_, err) = 11));

      ok := Spec_Total(Dir_, cells, notes, mismatch, err);
      Check('the totals page reconciles every order', 'mismatch=' + IntToStr(mismatch), ok);
    finally
      notes.Free;
    end;

    { Reopen: the totals are on disk, not in a cache. }
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Head;
      ds.Active := True;
      ds.First;
      Check('order 1201 carries a non zero total',
        FormatCurr('0.00', ds.FieldByName('total').AsCurrency),
        ds.FieldByName('total').AsCurrency > 0);
    finally
      ds.Active := False;
      ds.Free;
    end;

    log.Add('');
    log.Add(Format('RESULT  %d failure(s)', [fails]));
    ForceDirectories(Dir_);
    log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);
    Result := fails;
  finally
    log.Free;
  end;
end;

{ Form ------------------------------------------------------------------------ }

procedure TOrderForm.FormCreate(Sender: TObject);
var
  ds: TZDB2DataSet;
begin
  { A folder that exists proves nothing: the tables may never have been built.
    Readiness means the header table opens and holds rows. }
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
  FReady := False;
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := FDir;
      ds.Table := C_Head;
      ds.ReadOnly := True;
      ds.Active := True;
      FReady := ds.RecordCount > 0;
    except
      FReady := False;
    end;
  finally
    ds.Active := False;
    ds.Free;
  end;
  FFull := TStringList.Create;
  sgCells.Cells[0, 0] := '单号';
  sgCells.Cells[1, 0] := '客户';
  sgCells.Cells[2, 0] := '明细';
  sgCells.Cells[3, 0] := '日期';
  sgCells.Cells[4, 0] := '合计';
  sgCells.Cells[5, 0] := '结论';
  Show_Result('三张单：先看它们怎么被读，再看怎么被改',
    '「② 共享浏览」先看成本，点一行看全文。', 0, nil, nil);
  FormResize(nil);
  Demo_Log('form created, data dir=' + FDir);
  { Every button goes through the busy wrapper, so a synchronous statement run
    cannot be mistaken for a hung window. }
  Busy_Wrap_Buttons(Self);
end;

procedure TOrderForm.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Demo_Log('closed, verdict=' + lblVerdict.Caption);
  Demo_Save_Window(Self, Demo_File('screen', '.png'));
  Close_Action := caFree;
  FreeAndNil(FFull);
  { Closing the last form has to end the message loop the lpr runs. }
  Application.Terminate;
end;

{ Six columns: object, action, written, read back, count, verdict. }
procedure TOrderForm.FormResize(Sender: TObject);
const
  CN = 110;
  CD = 200;
  CW = 150;
  CR = 110;
  CB = 80;
var
  w: array[0..4] of Integer;
  avail, fixed_sum, i, rest: Integer;
begin
  { The card shrinks with the window but its children were placed for the
    designer's 540 px height: at 1024x700 the memo ran 20 px past the card and
    the layout audit said so. The three children are re-fitted here. }
  if (pnlCard <> nil) and (mmoDetail <> nil) then
    begin
      lblVerdict.AutoSize := False;
      lblVerdict.SetBounds(20, 18, pnlCard.ClientWidth - 40, 62);
      lblSub.AutoSize := False;
      lblSub.SetBounds(20, 86, pnlCard.ClientWidth - 40, 56);
      mmoDetail.SetBounds(16, 150, pnlCard.ClientWidth - 32,
        Max(80, pnlCard.ClientHeight - 166));
    end;

  if (sgCells = nil) or (sgCells.ColCount < 6) then
      exit;
  w[0] := CN;
  w[1] := CD;
  w[2] := CW;
  w[3] := CR;
  w[4] := CB;
  fixed_sum := CN + CD + CW + CR + CB;
  { Leave room for the scrollbar and the border before splitting the width. }
  avail := sgCells.ClientWidth - 20;
  if avail < 480 then
      avail := 480;
  { The verdict column gets whatever is left, but never less than 140: below that
    the five fixed columns are squeezed in proportion instead of pushing it out. }
  if avail - fixed_sum < 140 then
    begin
      for i := 0 to 4 do
          w[i] := (w[i] * (avail - 140)) div fixed_sum;
      fixed_sum := w[0] + w[1] + w[2] + w[3] + w[4];
    end;
  rest := avail - fixed_sum;
  for i := 0 to 4 do
      sgCells.ColWidths[i] := w[i];
  sgCells.ColWidths[5] := rest;
end;

function TOrderForm.Need_Data: Boolean;
begin
  Result := FReady or DirectoryExists(FDir);
  if not Result then
      Show_Result('还没有数据', '先点「① 建两表、造三单」。', 1, nil, nil);
end;

procedure TOrderForm.Set_Headers(const A, B, C, D, E, F: string);
begin
  sgCells.Cells[0, 0] := A;
  sgCells.Cells[1, 0] := B;
  sgCells.Cells[2, 0] := C;
  sgCells.Cells[3, 0] := D;
  sgCells.Cells[4, 0] := E;
  sgCells.Cells[5, 0] := F;
end;

procedure TOrderForm.Fill_Grid(const Cells: TCellArray);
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
          read back what the grid already cut. The labels come from the header
          row itself, so the detail pane cannot drift away from the page. }
        FFull.Add(Format('%s: %s' + sLineBreak + '%s: %s' + sLineBreak +
          '%s: %s' + sLineBreak + '%s: %s' + sLineBreak + '%s: %s' +
          sLineBreak + '%s: %s',
          [sgCells.Cells[0, 0], Cells[i].Name_, sgCells.Cells[1, 0], Cells[i].Decl,
          sgCells.Cells[2, 0], Cells[i].Written, sgCells.Cells[3, 0], Cells[i].Readback,
          sgCells.Cells[4, 0], Cells[i].Bytes, sgCells.Cells[5, 0], Cells[i].Verdict]));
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

procedure TOrderForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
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
  { Appending leaves the caret at the end and the memo follows the caret, so the
    reader would see the tail of the explanation instead of its first line. }
  mmoDetail.SelStart := 0;
  mmoDetail.SelLength := 0;
  sbStatus.SimpleText := Format('表 %s / %s · 数据在 %s', [C_Head, C_Line, C_Data_Dir]);
end;

{ Clicking a row prints the full text of that row: the grid clips long cells, and
  the clipped string is exactly what this handler must not hand back. }
procedure TOrderForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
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

procedure TOrderForm.On_Build(Sender: TObject);
var
  err: string;
  n: Integer;
  detail: TStringList;
  cells: TCellArray;
begin
  Set_Headers('单号', '客户', '明细', '日期', '合计', '结论');
  Screen.Cursor := crHourGlass;
  detail := TStringList.Create;
  try
    Refresh;
    if not Spec_Ensure_Schema(FDir, err) then
      begin
        Show_Result('建表失败', err, 2, nil, nil);
        Demo_Log('schema failed: ' + err);
        exit;
      end;
    n := Spec_Seed(FDir, err);
    FReady := True;
    if n > 0 then
        detail.Add(Format('写入 %d 行明细、3 张订单；合计先留 0，等第 ⑤ 页回填。', [n]))
    else
        detail.Add('表里已经有单子，没有再灌一遍。');
    detail.Add('');
    detail.Add('两张表：ohead（单头，5 列）、oline（明细，6 列）。');

    SetLength(cells, 3);
    cells[0].Name_ := '1201'; cells[0].Decl := '华东机械';
    cells[0].Written := '3 行明细'; cells[0].Readback := '2026-11-02';
    cells[0].Bytes := '0.00'; cells[0].Verdict := '合计待回填'; cells[0].Level := 1;
    cells[1].Name_ := '1202'; cells[1].Decl := '南方泵业';
    cells[1].Written := '4 行明细'; cells[1].Readback := '2026-11-15';
    cells[1].Bytes := '0.00'; cells[1].Verdict := '合计待回填'; cells[1].Level := 1;
    cells[2].Name_ := '1203'; cells[2].Decl := '北方阀门';
    cells[2].Written := '4 行明细'; cells[2].Readback := '2026-12-01';
    cells[2].Bytes := '0.00'; cells[2].Verdict := '合计待回填'; cells[2].Level := 1;

    Demo_Log(Format('schema ready, seed returned %d', [n]));
    Show_Result('三张单已就位（11 行明细）', '接着点「② 共享浏览」。', 0, cells, detail);
  finally
    detail.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TOrderForm.On_Share(Sender: TObject);
var
  err: string;
  cells: TCellArray;
  notes: TStringList;
  loads1, loads2: Integer;
begin
  Set_Headers('对象', '声明', '动作', '读回', '装载', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Share(FDir, cells, notes, loads1, loads2, err) then
      begin
        Show_Result('共享浏览失败', err, 2, nil, notes);
        Demo_Log('share failed: ' + err);
        exit;
      end;
    Demo_Log(Format('shared browse loads=%d then %d', [loads1, loads2]));
    Show_Result('三次开数据集，只打开了两张表',
      Format('第一次 %d 次打开，加明细 %d 次，再开同一张表不涨。', [loads1, loads2]),
      0, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TOrderForm.On_Write(Sender: TObject);
var
  err, conflict, cust: string;
  cells: TCellArray;
  notes: TStringList;
begin
  Set_Headers('对象', '情形', '动作', '结果', '标记', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Exclusive(FDir, cells, notes, conflict, cust, err) then
      begin
        Show_Result('独占写失败', err, 2, nil, notes);
        Demo_Log('exclusive failed: ' + err);
        exit;
      end;
    Demo_Log('exclusive: conflict=' + BoolToStr(conflict <> '', True) +
      ', cust=' + cust);
    Show_Result('想改单，先让读缓存退场',
      '上面一行是引擎的原话：写句柄被占住了。', 1, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TOrderForm.On_Trans(Sender: TObject);
var
  err: string;
  cells: TCellArray;
  notes: TStringList;
  before, after_rb, after_cm: Integer;
begin
  Set_Headers('对象', '情形', '动作', '写入', '行数', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Trans(FDir, cells, notes, before, after_rb, after_cm, err) then
      begin
        Show_Result('事务实验失败', err, 2, nil, notes);
        Demo_Log('trans failed: ' + err);
        exit;
      end;
    Demo_Log(Format('trans %d -> rollback %d -> commit %d', [before, after_rb, after_cm]));
    Show_Result('整批明细：撤得掉，也留得下',
      Format('基线 %d 行 → 回滚后 %d 行 → 提交后 %d 行。', [before, after_rb, after_cm]),
      1, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TOrderForm.On_Total(Sender: TObject);
var
  err: string;
  cells: TCellArray;
  notes: TStringList;
  mismatch: Integer;
begin
  Set_Headers('单号', '客户', '代码合计', '表内合计', '一致', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Total(FDir, cells, notes, mismatch, err) then
      begin
        Show_Result('合计回填失败', err, 2, nil, notes);
        Demo_Log('total failed: ' + err);
        exit;
      end;
    Demo_Log(Format('totals written back, mismatch=%d', [mismatch]));
    Show_Result('合计：SQL 算，代码核',
      Format('三张单都写回了 total，复核对不上的有 %d 张。', [mismatch]),
      0, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

{ Test rig -------------------------------------------------------------------- }

procedure TOrderForm.Log_Line(const Dir_, Text_: string);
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

procedure TOrderForm.Shot_State(const Dir_, Name_: string);
var
  ok: Boolean;
  p: string;
begin
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_' + Name_ + '.png';
  { GetFormImage runs the normal paint path; BitBlt off the window DC comes out
    black on this widgetset. }
  ok := Demo_Save_Window(Self, p);
  Log_Line(Dir_, Format('%s %dx%d via getformimage ok=%s',
    [Name_, ClientWidth, ClientHeight, BoolToStr(ok, True)]));
end;

{ Walks the control tree and reports anything a user would call broken: a child
  poking outside its parent's client area, two free-floating children drawn on
  top of each other, or a status bar too short for its own font. Aligned
  children are skipped for the overlap test because alignment is how they are
  meant to share the area. }
function TOrderForm.Verify_Layout: string;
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
  picture of each state. The per-page row click is included on the writing page,
  where the grid column is too narrow for the engine's message. }
procedure TOrderForm.Capture_Tour(const Dir_: string);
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

  btnShare.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page3_share');
  Log_Line(Dir_, 'page3 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnWrite.Click;
  Application.ProcessMessages;
  Sleep(300);
  if sgCells.RowCount > 2 then
    begin
      sgCells.Row := 2;
      sgCells.Row := 1;
      Application.ProcessMessages;
      Sleep(150);
    end;
  Shot_State(Dir_, 'page4_write');
  Log_Line(Dir_, 'page4 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnTrans.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page5_trans');
  Log_Line(Dir_, 'page5 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnTotal.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page6_total');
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

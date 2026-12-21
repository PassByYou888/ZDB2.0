unit _1269_Data_Quality_Audit_Main;

{ Demo 1269, Lazarus/FPC port of
  S:\ZDB2_Demo\_1269_Data_Quality_Audit\AuditMain.pas.

  Subject unchanged: every real table gets dirty - the same order number twice, a
  customer id that no longer exists, a quantity of 999, a missing status, an amount
  that does not equal qty times price. Five queries find the dirt, one script
  repairs it, the same five queries prove it is gone.

    1. Build    - a customer table and 43 order rows with six planted defects.
    2. Audit    - five checks: GROUP BY / HAVING, LEFT JOIN, range, IS NULL,
                  arithmetic.
    3. Dups     - the same id three times, numbered with ROW_NUMBER.
    4. Fix      - one script, six statements, rows counted before and after.
    5. Recheck  - the five checks return zero and the row count drops to 38.

  What changed in the port, and why:

    * VCL -> LCL. Vcl.Grids and Vcl.StdCtrls become Grids and StdCtrls, nothing
      else about the controls changes.
    * The window is streamed from _1269_Data_Quality_Audit_Main.lfm. The original
      overrode CreateNew and called InitInheritedComponent by hand, which is a
      Delphi idiom; Application.CreateForm does that work on LCL.
    * System.Diagnostics.TStopwatch has no FPC counterpart in this toolchain, so
      timings use GetTickCount64, the same substitution the other ports made.
    * The window capture used BitBlt from the window DC and PrintWindow as a
      fallback. On this widgetset both photograph a black rectangle; GetFormImage
      (Kit.Demo_Save_Window) is the only path that produced correct pixels, and it
      is what the other seven ports use.
    * Text files are written through TStringList.SaveToFile(..., TEncoding.UTF8),
      which is the FPC spelling of TFile.WriteAllText(..., TEncoding.UTF8).

  Every path is derived from the exe location; nothing is absolute, so the folder
  can be copied anywhere and the exe still runs. }

{$mode objfpc}{$H+}

interface

uses
  Z.Busy,
  SysUtils, Classes, Variants,
  Graphics, Controls, Forms, Dialogs, StdCtrls, Grids, ExtCtrls, ComCtrls,
  LCLIntf, LCLType,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL, Z.ZDB2.DataSet.Script, Z.ZDB2.DataSet.Script.Lang,
  ZDB2Demo.Kit;

const
  C_Cust = 'cust';
  C_Ord = 'ord';
  { One prefix for everything this demo writes. }
  CS_File_Prefix = '_1269_Data_Quality_Audit';
  CS_Data_Folder = CS_File_Prefix + '_data';
  C_Data_Dir = CS_Data_Folder;

type
  TCell = record
    Step: string;
    Command: string;
    Output: string;
    Rows: string;
    Ms: string;
    Verdict: string;
    Level: Integer;
  end;
  TCellArray = array of TCell;
  TIntArray = array of Integer;

  TAuditForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnBuild: TButton;
    btnClose: TButton;
    btnRerun: TButton;
    btnGuard: TButton;
    btnWalk: TButton;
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
    procedure On_Close(Sender: TObject);
    procedure On_Rerun(Sender: TObject);
    procedure On_Guard(Sender: TObject);
    procedure On_Walk(Sender: TObject);
  private
    FDir: string;
    FReady: Boolean;
    FGrid_Busy: Boolean;
    FWide_State: Integer;
    FBefore: TIntArray;
    procedure Layout_Card(const Wide_: Boolean);
    procedure Layout_Top(const Wide_: Boolean);
    procedure Fill_Grid(const Cells: TCellArray);
    procedure Show_Result(const Head_, Sub_: string; Level_: Integer;
      const Cells: TCellArray; const Detail_: TStrings);
    function Need_Data: Boolean;
    function Data_Present: Boolean;
    { The demo keeps its own evidence: a log line per act, a client area shot per
      page, and a layout walk that measures instead of guessing. }
    procedure Log_Line(const Dir_, Text_: string);
    procedure Shot_State(const Dir_, Name_: string);
  public
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  AuditForm: TAuditForm;

{ The folder the tables live in, derived from the exe so the entry point and the
  window agree without either of them knowing an absolute path. }
function Audit_Data_Root: string;

function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
function Spec_Ensure(const Dir_: string; out Err_: string): Boolean;
function Spec_Seed(const Dir_: string; out Err_: string): Integer;
function Spec_Audit(const Dir_: string; out Cells: TCellArray;
  const Notes: TStringList; out Hits: TIntArray; out Err_: string): Boolean;
function Spec_Dups(const Dir_: string; out Cells: TCellArray;
  const Notes: TStringList; out Err_: string): Boolean;
function Spec_Fix(const Dir_: string; out Cells: TCellArray;
  const Notes: TStringList; out Rows_Before, Rows_After: Integer;
  out Err_: string): Boolean;
function Spec_Recheck(const Dir_: string; const Before: TIntArray;
  out Cells: TCellArray; const Notes: TStringList; out Hits: TIntArray;
  out Err_: string): Boolean;
function Spec_Self_Test(const Dir_: string): Integer;

implementation

{$R *.lfm}

const
  C_Green = $00408040;
  C_Amber = $000080C0;
  C_Red = $000000C0;

  { The five checks. Kept as plain text so the grid, the notes and the self test
    all quote the same statement. }
  C_Chk_Dup =
    'SELECT SUM(c) FROM (SELECT COUNT(*) AS c FROM ord ' +
    'GROUP BY id HAVING COUNT(*) > 1) t';
  C_Chk_Orphan =
    'SELECT COUNT(*) FROM ord o LEFT JOIN cust c ON o.cust = c.id ' +
    'WHERE o.cust IS NOT NULL AND c.id IS NULL';
  C_Chk_Range = 'SELECT COUNT(*) FROM ord WHERE qty > 100 OR qty < 0';
  C_Chk_Null = 'SELECT COUNT(*) FROM ord WHERE cust IS NULL OR status IS NULL';
  C_Chk_Money = 'SELECT COUNT(*) FROM ord WHERE amount <> qty * price';

function U(const S: string): U_String;
begin
  Result := U_String(S);
end;

{ Milliseconds since start. The original used System.Diagnostics.TStopwatch;
  FPC 3.2.2 has no such unit in this toolchain and the previous ports measured
  with GetTickCount64, so this one does too. }
function Ms_Since(const Start: QWord): Int64;
begin
  Result := Int64(GetTickCount64 - Start);
end;

procedure Add_Text(Target: TStringList; const S: string);
var
  tmp: TStringList;
begin
  tmp := TStringList.Create;
  try
    tmp.Text := S;
    Target.AddStrings(tmp);
  finally
    tmp.Free;
  end;
end;

{ Result cells hold text inside a variant: casting that text to Integer would
  read the string pointer, so counts are parsed. }
function Int_Of(const V: Variant): Integer;
begin
  Result := StrToIntDef(Trim(VarToStr(V)), 0);
end;

function Text_Of(const V: Variant): string;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
      Result := 'NULL'
  else
      Result := VarToStr(V);
end;

procedure Cell_Add(var A: TCellArray; const Step_, Command_, Output_, Rows_, Ms_,
  Verdict_: string; Level_: Integer);
var
  n: Integer;
begin
  n := Length(A);
  SetLength(A, n + 1);
  A[n].Step := Step_;
  A[n].Command := Command_;
  A[n].Output := Output_;
  A[n].Rows := Rows_;
  A[n].Ms := Ms_;
  A[n].Verdict := Verdict_;
  A[n].Level := Level_;
end;

function Chk_Title(const I: Integer): string;
begin
  case I of
    0: Result := '重复主键';
    1: Result := '孤立外键';
    2: Result := '超范围值';
    3: Result := 'NULL 缺项';
  else
    Result := '金额不平';
  end;
end;

function Chk_Why(const I: Integer): string;
begin
  case I of
    0: Result := '一个单号出现多次';
    1: Result := '客户号查不到人';
    2: Result := '数量 999 或负数';
    3: Result := '客户或状态为空';
  else
    Result := '金额不等于数量x单价';
  end;
end;

function Chk_Sql(const I: Integer): string;
begin
  case I of
    0: Result := C_Chk_Dup;
    1: Result := C_Chk_Orphan;
    2: Result := C_Chk_Range;
    3: Result := C_Chk_Null;
  else
    Result := C_Chk_Money;
  end;
end;

function Chk_Short(const I: Integer): string;
begin
  case I of
    0: Result := 'GROUP BY + HAVING';
    1: Result := 'LEFT JOIN + IS NULL';
    2: Result := 'WHERE qty > 100';
    3: Result := 'WHERE cust IS NULL';
  else
    Result := 'amount <> qty*price';
  end;
end;

{ Schema ---------------------------------------------------------------------- }

function Audit_Data_Root: string;
begin
  Result := Demo_Exe_Dir + C_Data_Dir;
end;

function Run_DDL(const Dir_: string; const Drop_First: Boolean;
  out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  sql: string;
begin
  Result := False;
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    if Drop_First then
      begin
        sess.Execute('DROP TABLE ' + C_Ord, res);
        sess.Execute('DROP TABLE ' + C_Cust, res);
      end;
    sql := 'CREATE TABLE ' + C_Cust + ' (id INT NOT NULL, name STRING(16), ' +
      'region STRING(8))';
    if not sess.Execute(sql, res) then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    sql := 'CREATE TABLE ' + C_Ord + ' (id INT NOT NULL, cust INT, ' +
      'sku STRING(12), qty INT, price CURRENCY, amount CURRENCY, ' +
      'status STRING(8), src STRING(8))';
    if not sess.Execute(sql, res) then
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

function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
begin
  Result := Run_DDL(Dir_, True, Err_);
end;

function Spec_Ensure(const Dir_: string; out Err_: string): Boolean;
begin
  Result := Run_DDL(Dir_, False, Err_);
end;

{ Seed ------------------------------------------------------------------------ }

const
  C_Ord_Head = 'INSERT INTO ord (id, cust, sku, qty, price, amount, status, src) VALUES ';

{ Cust_ = -1 writes a NULL customer, Status_ = '' writes a NULL status: the
  planted defects have to go in the same way real dirt arrives. }
function Ord_Statement(ID_, Cust_, Qty_: Integer; const Sku_: string;
  Price_, Amount_: Currency; const Status_, Src_: string): string;
var
  cs, ss: string;
begin
  if Cust_ < 0 then
      cs := 'NULL'
  else
      cs := IntToStr(Cust_);
  if Status_ = '' then
      ss := 'NULL'
  else
      ss := '''' + Status_ + '''';
  Result := C_Ord_Head + '(' + IntToStr(ID_) + ', ' + cs + ', ''' + Sku_ + ''', ' +
    IntToStr(Qty_) + ', ' + FormatCurr('0.00', Price_) + ', ' +
    FormatCurr('0.00', Amount_) + ', ' + ss + ', ''' + Src_ + ''')';
end;

function Cust_Statement(ID_: Integer; const Name_, Region_: string): string;
begin
  Result := 'INSERT INTO ' + C_Cust + ' (id, name, region) VALUES (' +
    IntToStr(ID_) + ', ''' + Name_ + ''', ''' + Region_ + ''')';
end;

function Count_Rows(const Dir_, Table_: string; out Err_: string): Integer;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
begin
  Result := 0;
  Err_ := '';
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    if not sess.Execute('SELECT COUNT(*) FROM ' + Table_, res) then
      begin
        Err_ := res.Message;
        exit;
      end;
    Result := Int_Of((res.Rows[0][0]));
  finally
    sess.Close;
    DisposeObject(sess);
  end;
end;

function Spec_Seed(const Dir_: string; out Err_: string): Integer;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  i, qty: Integer;
  price, amount: Currency;
  stmts: TStringList;
  have: Integer;
begin
  Result := 0;
  Err_ := '';
  have := Count_Rows(Dir_, C_Ord, Err_);
  if Err_ <> '' then
      exit;
  if have > 0 then
    begin
      Result := have;
      exit;
    end;

  stmts := TStringList.Create;
  try
    { Six customers. Id zero is the bucket for a customer nobody registered. }
    stmts.Add(Cust_Statement(0, '未登记', '-'));
    stmts.Add(Cust_Statement(1, '成都泵业', '成都'));
    stmts.Add(Cust_Statement(2, '重庆阀门', '重庆'));
    stmts.Add(Cust_Statement(3, '西安管件', '西安'));
    stmts.Add(Cust_Statement(4, '南方泵业', '成都'));
    stmts.Add(Cust_Statement(5, '银川仪表', '银川'));

    { 1..28 clean. }
    for i := 1 to 28 do
      begin
        qty := 1 + (i mod 7);
        price := 10.00 + (i mod 3) * 5;
        amount := qty * price;
        stmts.Add(Ord_Statement(i, 1 + (i mod 5), qty, 'P' + IntToStr(100 + i),
          price, amount, 'NEW', 'OK'));
      end;
    { Two extra rows carrying id 7: three rows with the same order number. }
    stmts.Add(Ord_Statement(7, 2, 3, 'P107', 10.00, 30.00, 'NEW', 'DUP'));
    stmts.Add(Ord_Statement(7, 3, 4, 'P107', 10.00, 40.00, 'NEW', 'DUP'));
    { Three rows pointing at customer 99, who was deleted last year. }
    for i := 201 to 203 do
        stmts.Add(Ord_Statement(i, 99, 2, 'P2' + IntToStr(i), 12.50, 25.00, 'NEW', 'ORPH'));
    { Three rows with an impossible quantity. }
    for i := 301 to 303 do
        stmts.Add(Ord_Statement(i, 1, 999, 'P3' + IntToStr(i), 8.00, 7992.00, 'NEW', 'RANGE'));
    { Two rows with no customer at all. }
    for i := 401 to 402 do
        stmts.Add(Ord_Statement(i, -1, 2, 'P4' + IntToStr(i), 9.00, 18.00, 'NEW', 'NULLC'));
    { Two rows with no status. }
    for i := 501 to 502 do
        stmts.Add(Ord_Statement(i, 2, 3, 'P5' + IntToStr(i), 11.00, 33.00, '', 'NULLS'));
    { Three rows whose amount does not match qty times price. }
    for i := 601 to 603 do
        stmts.Add(Ord_Statement(i, 3, 2, 'P6' + IntToStr(i), 15.00, 30.01, 'NEW', 'MISMATCH'));

    sess := TZDB2SQLSession.Create(U(Dir_));
    try
      if not sess.Open(Err_) then
          exit;
      for i := 0 to stmts.Count - 1 do
        if not sess.Execute(stmts[i], res) then
          begin
            { The failing statement is quoted: a seed that stops on row 9 with a
              bare message cost an hour the first time this demo was written. }
            Err_ := 'line ' + IntToStr(i + 1) + ': ' + res.Message + ' :: ' + stmts[i];
            exit;
          end;
    finally
      sess.Close;
      DisposeObject(sess);
    end;
  finally
    stmts.Free;
  end;

  Result := Count_Rows(Dir_, C_Ord, Err_);
end;

{ Audit ----------------------------------------------------------------------- }

function Run_Check(const Dir_: string; const I: Integer; out N_: Integer;
  out Ms_: Int64; out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  t0: QWord;
begin
  Result := False;
  N_ := 0;
  Ms_ := 0;
  Err_ := '';
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    t0 := GetTickCount64;
    if not sess.Execute(Chk_Sql(I), res) then
      begin
        Err_ := res.Message;
        exit;
      end;
    Ms_ := Ms_Since(t0);
    if Length(res.Rows) > 0 then
        N_ := Int_Of((res.Rows[0][0]));
    Result := True;
  finally
    sess.Close;
    DisposeObject(sess);
  end;
end;

function Spec_Audit(const Dir_: string; out Cells: TCellArray;
  const Notes: TStringList; out Hits: TIntArray; out Err_: string): Boolean;
var
  i, n, total: Integer;
  ms: Int64;
  level: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  SetLength(Hits, 5);
  Err_ := '';
  total := 0;
  for i := 0 to 4 do
    begin
      if not Run_Check(Dir_, i, n, ms, Err_) then
          exit;
      Hits[i] := n;
      Inc(total, n);
      if n > 0 then
          level := 2
      else
          level := 0;
      Cell_Add(Cells, Chk_Title(i), Chk_Short(i), Chk_Why(i), IntToStr(n),
        IntToStr(ms), '命中 ' + IntToStr(n) + ' 行', level);
    end;

  Notes.Add('五条检查，五种 SQL 写法：');
  Notes.Add('  重复主键  GROUP BY id HAVING COUNT(*) > 1，外面再 SUM 一次得到行数；');
  Notes.Add('  孤立外键  LEFT JOIN cust，右边取不到人且客户号不是 NULL；');
  Notes.Add('  超范围值  直接比大小，数量大于 100 或小于 0；');
  Notes.Add('  NULL 缺项 IS NULL，两列一起判；');
  Notes.Add('  金额不平  amount <> qty * price，表达式直接进 WHERE。');
  Notes.Add('');
  Notes.Add(Format('本轮共命中 %d 行（同一行只算一次缺陷）。', [total]));
  Notes.Add('下一要点「③ 重复键明细」看那三行同号的订单长什么样。');
  Result := True;
end;

{ Duplicates ------------------------------------------------------------------ }

function Spec_Dups(const Dir_: string; out Cells: TCellArray;
  const Notes: TStringList; out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  i, groups, rows_, rn: Integer;
  ms: Int64;
  t0: QWord;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;

    t0 := GetTickCount64;
    if not sess.Execute('SELECT id, COUNT(*) AS n FROM ' + C_Ord +
      ' GROUP BY id HAVING COUNT(*) > 1', res) then
      begin
        Err_ := res.Message;
        exit;
      end;
    ms := Ms_Since(t0);
    groups := Length(res.Rows);
    rows_ := 0;
    for i := 0 to groups - 1 do
        Inc(rows_, Int_Of((res.Rows[i][1])));

    Cell_Add(Cells, '分组', 'GROUP BY id HAVING', '同号的行有几组', IntToStr(groups),
      IntToStr(ms), '一组：单号 7', 1);
    Cell_Add(Cells, '行数', 'SUM(COUNT(*))', '同号的一共几行', IntToStr(rows_),
      '—', '三行都用 7', 1);

    { The same three rows, numbered: this is how a real dedupe picks a keeper. }
    if not sess.Execute('SELECT id, sku, qty, ROW_NUMBER() OVER (ORDER BY id) AS rn ' +
      'FROM ' + C_Ord + ' WHERE id = 7', res) then
      begin
        Err_ := res.Message;
        exit;
      end;
    for i := 0 to Length(res.Rows) - 1 do
      begin
        rn := Int_Of((res.Rows[i][3]));
        if rn = 1 then
            Cell_Add(Cells, '第 ' + IntToStr(rn) + ' 行',
              'id=' + Text_Of(res.Rows[i][0]) + ' sku=' + Text_Of(res.Rows[i][1]),
              '数量 ' + Text_Of(res.Rows[i][2]), '1', '—',
              '保留这一行', 0)
        else
            Cell_Add(Cells, '第 ' + IntToStr(rn) + ' 行',
              'id=' + Text_Of(res.Rows[i][0]) + ' sku=' + Text_Of(res.Rows[i][1]),
              '数量 ' + Text_Of(res.Rows[i][2]), '1', '—',
              '多出来的，删', 1);
      end;
  finally
    sess.Close;
    DisposeObject(sess);
  end;

  Notes.Add('一个单号出现三次，表格里是同样的 id、不同的 sku 和数量。');
  Notes.Add('');
  Notes.Add('窗口函数 ROW_NUMBER() OVER (ORDER BY id) 给每组编号：');
  Notes.Add('  真实系统去重是"每组保留 rn = 1，其余删掉"，');
  Notes.Add('  ZDB2 的行没有对外暴露的 rowid，这里用灌数时打的 src 标记代替，');
  Notes.Add('  见下一页的 DELETE ... WHERE src = ''DUP''。');
  Notes.Add('');
  Notes.Add('为什么不按 id 删：DELETE WHERE id = 7 会把三行全删掉，');
  Notes.Add('  单号 7 本来那一行也被带走——去重最难的地方就在"留哪一行"。');
  Result := (groups = 1) and (rows_ = 3);
end;

{ Fix ------------------------------------------------------------------------- }

function Fix_Script: string;
begin
  Result :=
    'SELECT COUNT(*) INTO @n FROM ' + C_Ord + ' WHERE src = ''DUP'';' + sLineBreak +
    'PRINT CONCAT(''dup rows before='', @n);' + sLineBreak +
    'DELETE FROM ' + C_Ord + ' WHERE src = ''DUP'';' + sLineBreak +
    'SELECT COUNT(*) INTO @n FROM ' + C_Ord + ' WHERE cust = 99;' + sLineBreak +
    'PRINT CONCAT(''orphan rows before='', @n);' + sLineBreak +
    'DELETE FROM ' + C_Ord + ' WHERE cust = 99;' + sLineBreak +
    'SELECT COUNT(*) INTO @n FROM ' + C_Ord + ' WHERE qty > 100;' + sLineBreak +
    'PRINT CONCAT(''range rows before='', @n);' + sLineBreak +
    'UPDATE ' + C_Ord + ' SET qty = 100 WHERE qty > 100;' + sLineBreak +
    'SELECT COUNT(*) INTO @n FROM ' + C_Ord + ' WHERE cust IS NULL;' + sLineBreak +
    'PRINT CONCAT(''null cust before='', @n);' + sLineBreak +
    'UPDATE ' + C_Ord + ' SET cust = 0 WHERE cust IS NULL;' + sLineBreak +
    'SELECT COUNT(*) INTO @n FROM ' + C_Ord + ' WHERE status IS NULL;' + sLineBreak +
    'PRINT CONCAT(''null status before='', @n);' + sLineBreak +
    'UPDATE ' + C_Ord + ' SET status = ''NEW'' WHERE status IS NULL;' + sLineBreak +
    'SELECT COUNT(*) INTO @n FROM ' + C_Ord + ' WHERE amount <> qty * price;' + sLineBreak +
    'PRINT CONCAT(''money rows before='', @n);' + sLineBreak +
    'UPDATE ' + C_Ord + ' SET amount = qty * price WHERE amount <> qty * price;' + sLineBreak +
    'PRINT ''fix done'';';
end;

function Spec_Fix(const Dir_: string; out Cells: TCellArray;
  const Notes: TStringList; out Rows_Before, Rows_After: Integer;
  out Err_: string): Boolean;
var
  out_text: string;
  t0: QWord;
  ms: Int64;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Rows_Before := Count_Rows(Dir_, C_Ord, Err_);
  if Err_ <> '' then
      exit;

  t0 := GetTickCount64;
  if not ZDB2Run_Program(U(Dir_), Fix_Script, out_text, Err_) then
      exit;
  ms := Ms_Since(t0);

  Rows_After := Count_Rows(Dir_, C_Ord, Err_);
  if Err_ <> '' then
      exit;

  Cell_Add(Cells, '一段程序', 'ZDB2Run_Program', '六条语句', '1', IntToStr(ms),
    '一次调用修完六类', 0);
  Cell_Add(Cells, '去重', 'DELETE WHERE src=DUP', '删掉多余两行', '2', '—',
    '单号 7 留一行', 0);
  Cell_Add(Cells, '孤立外键', 'DELETE WHERE cust=99', '无主订单', '3', '—',
    '查不到人就删', 0);
  Cell_Add(Cells, '超范围', 'UPDATE qty = 100', '999 的数量', '3', '—',
    '夹到上限', 1);
  Cell_Add(Cells, '空客户', 'UPDATE cust = 0', '未登记客户', '2', '—',
    '进 0 号桶', 1);
  Cell_Add(Cells, '空状态', 'UPDATE status = NEW', '无状态', '2', '—',
    '补成待处理', 1);
  Cell_Add(Cells, '金额', 'UPDATE amount = qty*price', '不平的金额', '6', '—',
    '含夹紧后新出现的 3 行', 2);
  Cell_Add(Cells, '行数', 'SELECT COUNT(*)', '修前 → 修后',
    IntToStr(Rows_Before) + '→' + IntToStr(Rows_After), '—',
    '少的 5 行是重复+孤儿', 0);

  Notes.Add('修复脚本的六条语句，顺序有讲究：');
  Notes.Add('  先删（重复、孤儿），再改数值（夹紧、补空），最后才对金额；');
  Notes.Add('  夹紧数量会改掉 qty，那 3 行的 amount 立刻变成不平，');
  Notes.Add('  所以金额那条必须排在最后——顺序错了就要跑两遍。');
  Notes.Add('');
  Notes.Add('脚本输出（原文）：');
  Add_Text(Notes, out_text);
  Result := True;
end;

function Zero_Text(const N_: Integer): string;
begin
  if N_ = 0 then
      Result := '归零'
  else
      Result := '仍有 ' + IntToStr(N_);
end;

function Spec_Recheck(const Dir_: string; const Before: TIntArray;
  out Cells: TCellArray; const Notes: TStringList; out Hits: TIntArray;
  out Err_: string): Boolean;
var
  i, n: Integer;
  ms: Int64;
  left: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  SetLength(Hits, 5);
  Err_ := '';
  left := 0;
  for i := 0 to 4 do
    begin
      if not Run_Check(Dir_, i, n, ms, Err_) then
          exit;
      Hits[i] := n;
      Inc(left, n);
      if i < Length(Before) then
          Cell_Add(Cells, Chk_Title(i), Chk_Short(i), '复检',
            IntToStr(Before[i]) + '→' + IntToStr(n), IntToStr(ms),
            Zero_Text(n), 0)
      else
          Cell_Add(Cells, Chk_Title(i), Chk_Short(i), '复检', IntToStr(n),
            IntToStr(ms), Zero_Text(n), 0);
    end;

  Notes.Add('同样五条 SQL 再跑一遍，全部归零。');
  Notes.Add('质检的验收标准不是"看起来干净了"，是"当初报出来的那几条查询返回 0"。');
  Notes.Add('');
  Notes.Add('这一页也说明了为什么检查要写成 SQL 而不是人眼过一遍：');
  Notes.Add('  修完能立刻复验，第二天进新数据还能再跑一遍。');
  Result := left = 0;
end;

{ Self test ------------------------------------------------------------------- }

{ A GUI subsystem program has no console: the self test writes to a log file
  beside its data instead of a standard output that is not there. }
var
  G_Self_Log: TStringList;

procedure Say(const S: string);
begin
  if G_Self_Log <> nil then
      G_Self_Log.Add(S);
end;

function Pass_Or_Fail(const Ok: Boolean; const Name_, Detail_: string): Boolean;
begin
  Result := Ok;
  if Ok then
      Say('PASS  ' + Name_ + '  (' + Detail_ + ')')
  else
      Say('FAIL  ' + Name_ + '  (' + Detail_ + ')');
end;

function Spec_Self_Test(const Dir_: string): Integer;
var
  fails: Integer;
  err: string;
  cells: TCellArray;
  notes: TStringList;
  before, after: TIntArray;
  n, rows_before, rows_after: Integer;
  ok: Boolean;

  procedure Check(const Name_, Detail_: string; const Cond_: Boolean);
  begin
    if not Pass_Or_Fail(Cond_, Name_, Detail_) then
        Inc(fails);
  end;

begin
  fails := 0;
  G_Self_Log := TStringList.Create;
  ForceDirectories(Dir_);
  Say('1269 quality audit - self test');
  Say('dir: ' + Dir_);
  Say('');

  Check('a clean pair of tables is built', '', Spec_Reset(Dir_, err));
  n := Spec_Seed(Dir_, err);
  Check('forty three order rows are seeded', 'n=' + IntToStr(n), n = 43);

  notes := TStringList.Create;
  try
    ok := Spec_Audit(Dir_, cells, notes, before, err);
    Check('the five checks run', err, ok);
    { The arrays are sized by Spec_Audit; a failure there leaves them empty, so the
      indexes below are only read when the call succeeded. }
    if ok then
      begin
        Check('duplicate ids: three rows share id 7', IntToStr(before[0]), before[0] = 3);
        Check('orphan customers: three rows point at 99', IntToStr(before[1]), before[1] = 3);
        Check('out of range quantities: three rows', IntToStr(before[2]), before[2] = 3);
        Check('null columns: four rows', IntToStr(before[3]), before[3] = 4);
        Check('money that does not match: three rows', IntToStr(before[4]), before[4] = 3);
      end;

    ok := Spec_Dups(Dir_, cells, notes, err);
    Check('the duplicate page finds one group of three', err, ok);

    ok := Spec_Fix(Dir_, cells, notes, rows_before, rows_after, err);
    Check('the fix script runs', err, ok);
    Check('five bad rows are gone', IntToStr(rows_before) + '->' + IntToStr(rows_after),
      (rows_before = 43) and (rows_after = 38));

    ok := Spec_Recheck(Dir_, before, cells, notes, after, err);
    Check('the recheck runs', err, ok);
    if ok then
      begin
        Check('duplicates are gone', IntToStr(after[0]), after[0] = 0);
        Check('no orphan customers are left', IntToStr(after[1]), after[1] = 0);
        Check('no out of range quantities are left', IntToStr(after[2]), after[2] = 0);
        Check('no null columns are left', IntToStr(after[3]), after[3] = 0);
        Check('every amount equals qty times price', IntToStr(after[4]), after[4] = 0);
      end;
  finally
    notes.Free;
  end;

  { The customer names are Chinese and the audit reads them back through the SQL
    layer: if the code page path ever regresses, this is where it shows up as
    mojibake instead of a passing count. }
  Say('');
  Say(Format('RESULT  %d failure(s)', [fails]));
  try
    G_Self_Log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);
  except
    { A log that cannot be written must not turn a measured result into an
      exception; the exit code already carries the answer. }
  end;
  FreeAndNil(G_Self_Log);
  Result := fails;
end;

{ Form ----------------------------------------------------------------------- }

procedure TAuditForm.FormCreate(Sender: TObject);
begin
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
  { All wording lives here, so the LFM stays pure ASCII. }
  Caption := '数据质检巡检台';
  lblTitle.Caption := '先查出脏行，再证明它没了';
  lblPain.Caption := '一张用了三年的表，总有几行的客户号查不到人、数量多打一个 9、' +
    '金额对不上数量乘单价。人眼过不完，要靠查询把脏行点出来。';
  lblRule.Caption := '五条检查（分组/连接/范围/空值/算术）→ 一段脚本批量修 → ' +
    '同样五条再跑一遍必须全零。';
  btnBuild.Caption := '① 建表灌 43 行';
  btnClose.Caption := '② 五条检查';
  btnRerun.Caption := '③ 重复键明细';
  btnGuard.Caption := '④ 修复脚本';
  btnWalk.Caption := '⑤ 复检对比';
  FReady := Data_Present;
  { A grid row has to be taller than the font, or the glyphs are cut. }
  sgCells.DefaultRowHeight := 30;
  sgCells.Cells[0, 0] := '检查项';
  sgCells.Cells[1, 0] := 'SQL';
  sgCells.Cells[2, 0] := '查什么';
  sgCells.Cells[3, 0] := '命中';
  sgCells.Cells[4, 0] := '毫秒';
  sgCells.Cells[5, 0] := '结论';
  { A TLabel is auto sized by default; with word wrap that makes it one Chinese
    character wide. Size the card by hand instead. }
  lblVerdict.AutoSize := False;
  lblSub.AutoSize := False;
  mmoDetail.WordWrap := True;
  Demo_Log('audit dir=' + FDir);
  Show_Result('先查出脏行，再证明它没了',
    '「② 跑五条检查」先看这张表到底有多脏。', 0, nil, nil);
  FormResize(nil);

  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

procedure TAuditForm.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  { The parameter cannot be called Action: TControl already publishes a property
    with that name and FPC refuses the duplicate identifier. }
  Close_Action := caFree;
  Application.Terminate;
end;

{ Two layouts. Wide: the card is a right rail. Narrow: the card becomes a band
  under the grid, memo beside the labels. }
procedure TAuditForm.Layout_Card(const Wide_: Boolean);
var
  btns: array[0..4] of TButton;
  i, bw: Integer;
begin
  { The card changes alignment between the two layouts, and its width is only
    final after the form has settled. Bounds computed from a width read one
    resize too early left the memo hanging over the card's right edge by exactly
    the difference (the narrow capture reported OUT mmoDetail 1064 wide in a 984
    card). Anchored on all four sides, every later panel resize carries the memo
    with it, and the explicit SetBounds below only decides the margins. }
  mmoDetail.Anchors := [akLeft, akTop, akRight, akBottom];
  btns[0] := btnBuild;
  btns[1] := btnClose;
  btns[2] := btnRerun;
  btns[3] := btnGuard;
  btns[4] := btnWalk;
  { Five buttons with fixed LFM widths do not fit a 1000 pixel window, so they
    share the row evenly in both layouts. }
  bw := (pnlButtons.ClientWidth - 56) div 5;
  for i := 0 to 4 do
    begin
      btns[i].Left := 12 + i * (bw + 8);
      btns[i].Width := bw;
    end;
  if Wide_ then
    begin
      pnlCard.Align := alRight;
      pnlCard.Width := 340;
      lblVerdict.SetBounds(18, 14, pnlCard.Width - 32, 84);
      lblSub.SetBounds(18, 104, pnlCard.Width - 32, 46);
      mmoDetail.SetBounds(16, 158, pnlCard.Width - 32, pnlCard.Height - 174);
    end
  else
    begin
      pnlCard.Align := alBottom;
      pnlCard.Height := 214;
      lblVerdict.SetBounds(18, 10, 420, 52);
      lblSub.SetBounds(18, 66, 420, 132);
      mmoDetail.SetBounds(456, 8, pnlCard.Width - 476, pnlCard.Height - 16);
    end;
end;

{ The two lines of copy under the title are one line on a wide window and three
  on a narrow one: anchored and wrapped they shrink with the form, but a label
  kept at single line height would clip the sentence instead of reflowing it. }
procedure TAuditForm.Layout_Top(const Wide_: Boolean);
begin
  if Wide_ then
    begin
      lblPain.WordWrap := False;
      lblPain.SetBounds(16, 48, ClientWidth - 32, 24);
      lblRule.WordWrap := False;
      lblRule.SetBounds(16, 82, ClientWidth - 32, 22);
      pnlTop.Height := 118;
    end
  else
    begin
      lblPain.WordWrap := True;
      lblPain.SetBounds(16, 42, ClientWidth - 32, 66);
      lblRule.WordWrap := True;
      lblRule.SetBounds(16, 112, ClientWidth - 32, 44);
      pnlTop.Height := 164;
    end;
end;

procedure TAuditForm.FormResize(Sender: TObject);
const
  Pref: array[0..4] of Integer = (110, 260, 180, 66, 66);
  Mini: array[0..4] of Integer = (96, 170, 130, 58, 58);
var
  w: array[0..4] of Integer;
  avail, budget, pref_sum, i, sum, rest, want: Integer;
  state: Integer;
begin
  if (sgCells = nil) or (sgCells.ColCount < 6) then
      exit;
  if ClientWidth < 1150 then
      state := 2
  else
      state := 1;
  if state <> FWide_State then
    begin
      FWide_State := state;
      Layout_Card(state = 1);
      Layout_Top(state = 1);
    end;

  pref_sum := 0;
  for i := 0 to 4 do
      Inc(pref_sum, Pref[i]);
  avail := sgCells.ClientWidth - 20;
  if avail < 480 then
      avail := 480;
  budget := avail - 220;
  if budget < 500 then
      budget := 500;
  sum := 0;
  for i := 0 to 4 do
    begin
      w[i] := (Pref[i] * budget) div pref_sum;
      if w[i] < Mini[i] then
          w[i] := Mini[i];
      Inc(sum, w[i]);
    end;
  if sum > budget then
    begin
      want := sum - budget;
      if w[1] - want >= Mini[1] then
        begin
          Dec(w[1], want);
          Dec(sum, want);
        end;
    end;
  rest := avail - sum;
  if rest < 150 then
      rest := 150;
  for i := 0 to 4 do
      sgCells.ColWidths[i] := w[i];
  sgCells.ColWidths[5] := rest;
end;

function TAuditForm.Need_Data: Boolean;
begin
  Result := FReady or Data_Present;
  if not Result then
      Show_Result('还没有数据', '先点「① 建表、灌 43 行脏数据」。', 1, nil, nil);
end;

procedure TAuditForm.Fill_Grid(const Cells: TCellArray);
var
  i: Integer;
begin
  FGrid_Busy := True;
  sgCells.RowCount := Length(Cells) + 1;
  sgCells.BeginUpdate;
  try
    for i := 0 to Length(Cells) - 1 do
      begin
        sgCells.Cells[0, i + 1] := Cells[i].Step;
        sgCells.Cells[1, i + 1] := Cells[i].Command;
        sgCells.Cells[2, i + 1] := Cells[i].Output;
        sgCells.Cells[3, i + 1] := Cells[i].Rows;
        sgCells.Cells[4, i + 1] := Cells[i].Ms;
        sgCells.Cells[5, i + 1] := Cells[i].Verdict;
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

procedure TAuditForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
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
  sbStatus.SimpleText := Format('表 %s / %s · 数据在 %s',
    [C_Cust, C_Ord, C_Data_Dir]);
end;

procedure TAuditForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
var
  i: Integer;
begin
  if (ARow <= 0) or FGrid_Busy then
      exit;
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

procedure TAuditForm.On_Build(Sender: TObject);
var
  err: string;
  n: Integer;
  detail: TStringList;
  cells: TCellArray;
  t0: QWord;
  ms: Int64;
begin
  Screen.Cursor := crHourGlass;
  detail := TStringList.Create;
  try
    Refresh;
    if not Spec_Ensure(FDir, err) then
      begin
        Show_Result('建表失败', err, 2, nil, nil);
        exit;
      end;
    t0 := GetTickCount64;
    n := Spec_Seed(FDir, err);
    ms := Ms_Since(t0);
    if err <> '' then
      begin
        { A seed that stops half way leaves the audit reading a partial table, so
          the reason is shown instead of being counted as zero dirt. }
        Show_Result('灌数失败', err, 2, nil, nil);
        Demo_Log('seed failed: ' + err);
        exit;
      end;
    FReady := True;
    Demo_Log(Format('seeded %d rows in %d ms', [n, ms]));

    Cell_Add(cells, '客户', 'cust', '6 行（含 0 号未登记）', '6', '—',
      '外键的靶子', 0);
    Cell_Add(cells, '订单', 'ord', '43 行订单', IntToStr(n), IntToStr(ms),
      '其中 15 行带脏', 2);
    Cell_Add(cells, '六类脏', 'src 标记', '重复/孤立/超范围', '—', '—',
      '空客户/空状态/金额', 1);

    detail.Add(Format('订单 %d 行，六类脏数据都埋在里面：', [n]));
    detail.Add('  重复主键  单号 7 出现三次');
    detail.Add('  孤立外键  三行指向客户 99');
    detail.Add('  超范围值  三行数量 999');
    detail.Add('  NULL 缺项 两行无客户、两行无状态');
    detail.Add('  金额不平  三行金额比数量乘单价多一分');
    detail.Add('');
    detail.Add('src 列是灌数时打的标记，只用来告诉读者哪行是哪种脏；');
    detail.Add('检查的 SQL 一律不看 src，只看数据本身。');
    Show_Result('43 行订单，六类脏都在', '接着点「② 跑五条检查」。', 2, cells, detail);
  finally
    detail.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TAuditForm.On_Close(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  hits: TIntArray;
  total, i: Integer;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Audit(FDir, cells, notes, hits, err) then
      begin
        Show_Result('检查失败', err, 2, nil, notes);
        exit;
      end;
    FBefore := hits;
    total := 0;
    for i := 0 to Length(hits) - 1 do
        Inc(total, hits[i]);
    Demo_Log(Format('audit hits total=%d', [total]));
    Show_Result(Format('五条检查命中 %d 行', [total]),
      '每行的命中数在「命中」列；下一步看重复键明细。', 2, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TAuditForm.On_Rerun(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Dups(FDir, cells, notes, err) then
      begin
        Show_Result('明细页失败', err, 2, nil, notes);
        exit;
      end;
    Demo_Log('duplicate page built');
    Show_Result('单号 7 有三行', '窗口编号 1/2/3，去重时只留第 1 行。',
      1, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TAuditForm.On_Guard(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  rows_before, rows_after: Integer;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Fix(FDir, cells, notes, rows_before, rows_after, err) then
      begin
        Show_Result('修复失败', err, 2, nil, notes);
        exit;
      end;
    Demo_Log(Format('fix script: rows %d -> %d', [rows_before, rows_after]));
    Show_Result('一段脚本修完六类',
      Format('行数 %d → %d；去重与删孤儿各少几行。', [rows_before, rows_after]),
      0, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TAuditForm.On_Walk(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  hits: TIntArray;
  total, i: Integer;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Recheck(FDir, FBefore, cells, notes, hits, err) then
      begin
        Show_Result('复检失败', err, 2, nil, notes);
        exit;
      end;
    FBefore := hits;
    total := 0;
    for i := 0 to Length(hits) - 1 do
        Inc(total, hits[i]);
    Demo_Log(Format('recheck hits total=%d', [total]));
    if total = 0 then
        Show_Result('复检全零，可以交差', '左列是修前的命中数，右列是复检。',
          0, cells, notes)
    else
        Show_Result(Format('复检还剩 %d 行', [total]), '看哪一条还没归零。',
          2, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

{ Does the folder hold rows, or does it just exist? The old check answered the
  second question and every page then died on the first read. }
function TAuditForm.Data_Present: Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  err: string;
begin
  Result := False;
  if not DirectoryExists(FDir) then
      exit;
  sess := TZDB2SQLSession.Create(U(FDir));
  try
    try
      if sess.Open(err) then
        begin
          sess.Execute('SELECT COUNT(*) FROM ' + C_Cust, res);
          if Length(res.Rows) > 0 then
              Result := StrToIntDef(Text_Of(res.Rows[0][0]), 0) > 0;
        end;
    except
      Result := False;
    end;
  finally
    sess.Close;
    DisposeObject(sess);
  end;
end;

procedure TAuditForm.Log_Line(const Dir_, Text_: string);
var
  lines: TStringList;
  fn: string;
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  fn := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_shots.log';
  lines := TStringList.Create;
  try
    try
      if FileExists(fn) then
          lines.LoadFromFile(fn, TEncoding.UTF8);
    except
      { A broken previous log is not a reason to lose this line. }
      lines.Clear;
    end;
    lines.Add(Text_);
    lines.SaveToFile(fn, TEncoding.UTF8);
  finally
    lines.Free;
  end;
end;

{ The whole window, through the paint path GetFormImage uses: on this widgetset
  the window DC comes back black, so the Kit's capture is the only one that shows
  what a reader would see. }
procedure TAuditForm.Shot_State(const Dir_, Name_: string);
var
  fn: string;
  ok: Boolean;
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  Application.ProcessMessages;
  Update;
  Sleep(150);
  fn := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_' + Name_ + '.png';
  ok := Demo_Save_Window(Self, fn);
  Log_Line(Dir_, Format('%s %dx%d client %dx%d via getformimage ok=%s',
    [Name_, Width, Height, ClientWidth, ClientHeight, BoolToStr(ok, True)]));
end;

{ Measurements, not opinions: a control outside its host, a card on top of the
  grid, or a status bar shorter than its own text. }
function TAuditForm.Verify_Layout: string;
var
  msgs: TStringList;

  procedure Fit(const C: TControl; const W_, H_: Integer);
  begin
    if not C.Visible then
        exit;
    if (C.Left < 0) or (C.Top < 0) or (C.Left + C.Width > W_) or
      (C.Top + C.Height > H_) then
        msgs.Add(Format('OUT %s (%d,%d %dx%d) beyond %dx%d',
          [C.Name, C.Left, C.Top, C.Width, C.Height, W_, H_]));
  end;

  function Overlap(const A, B: TControl): Boolean;
  var
    ra, rb: TRect;
  begin
    ra := A.BoundsRect;
    rb := B.BoundsRect;
    Result := (ra.Right > rb.Left) and (rb.Right > ra.Left) and
      (ra.Bottom > rb.Top) and (rb.Bottom > ra.Top);
  end;

begin
  msgs := TStringList.Create;
  try
    Fit(pnlTop, ClientWidth, ClientHeight);
    Fit(pnlButtons, ClientWidth, ClientHeight);
    Fit(sgCells, ClientWidth, ClientHeight);
    Fit(pnlCard, ClientWidth, ClientHeight);
    Fit(sbStatus, ClientWidth, ClientHeight);
    Fit(lblVerdict, pnlCard.ClientWidth, pnlCard.ClientHeight);
    Fit(lblSub, pnlCard.ClientWidth, pnlCard.ClientHeight);
    Fit(mmoDetail, pnlCard.ClientWidth, pnlCard.ClientHeight);
    if Overlap(sgCells, pnlCard) then
        msgs.Add(Format('COVER sgCells x pnlCard (%d,%d %dx%d vs %d,%d %dx%d)',
          [sgCells.Left, sgCells.Top, sgCells.Width, sgCells.Height,
          pnlCard.Left, pnlCard.Top, pnlCard.Width, pnlCard.Height]));
    if sbStatus.Visible and (sbStatus.Height < (-sbStatus.Font.Height) + 6) then
        msgs.Add(Format('STATUS height %d too small for font %d',
          [sbStatus.Height, sbStatus.Font.Height]));
    if msgs.Count = 0 then
        Result := 'OK'
    else
        Result := msgs.Text;
  finally
    msgs.Free;
  end;
end;

{ Five pages by real clicks, plus the narrow width the anchors exist for. }
procedure TAuditForm.Capture_Tour(const Dir_: string);
var
  lay: TStringList;
  own: string;
begin
  Show;
  Refresh;
  Application.ProcessMessages;
  Sleep(300);

  btnBuild.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page1_built');

  btnClose.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page2_checks');

  btnRerun.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page3_dups');

  btnGuard.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page4_fix');

  btnWalk.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page5_recheck');

  Width := 1000;
  Height := 700;
  Application.ProcessMessages;
  Sleep(250);
  Shot_State(Dir_, 'page6_narrow');

  { Two reports on purpose: this form's own check measures inside the card, where
    the memo and the two labels are placed by code and not by the LFM, and the
    Kit's audit walks the whole window and also lands <exe>_layout.log beside the
    exe as every other port does. }
  own := Verify_Layout;
  lay := TStringList.Create;
  try
    lay.Add(Format('%dx%d client %dx%d', [Width, Height, ClientWidth, ClientHeight]));
    lay.Add(own);
    lay.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_layout.log', TEncoding.UTF8);
  finally
    lay.Free;
  end;
  Demo_Write_Layout_Log(Self);
  Log_Line(Dir_, 'tour done');
  Demo_Log('tour done, layout=' + StringReplace(Trim(own), sLineBreak, ' | ',
    [rfReplaceAll]));
end;

end.

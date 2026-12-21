unit _1268_Nightly_Close_Main;

{ Demo 1268: the nightly close - a batch job written as a script.

  Ported from S:\ZDB2_Demo\_1268_Nightly_Close\CloseMain.pas (Delphi 13, VCL) to
  Lazarus 4.8 / FPC 3.2.2, LCL. Five buttons, six grid columns, two layouts (a
  right rail when wide, a band under the grid when narrow), all Chinese wording
  kept as the original wrote it in FormCreate.

  A month end job is not one statement, it is a program: read the period, check
  it, write the balance, write a log line, and be safe to run twice. The five
  pages run real scripts against a small sales table.

  Port notes:
    * TStopwatch does not exist on FPC: GetTickCount64 around the same spans.
    * TFile.WriteAllText (System.IOUtils) is replaced by Save_Text: the text is
      already UTF-8 bytes on FPC, and TEncoding.GetBytes would treat them as the
      system code page and mangle every Chinese character.
    * CreateNew + InitInheritedComponent is Delphi streaming by hand; LCL streams
      the .lfm in Application.CreateForm.
    * The window capture is Kit.Demo_Save_Window (GetFormImage).
    * `Action` cannot name the FormClose parameter (TControl publishes it). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Variants, Math, DateUtils,
  Graphics, Controls, Forms, Dialogs, StdCtrls, Grids, ExtCtrls, ComCtrls,
  LCLIntf, LCLType, LMessages, Interfaces,
  Z.Busy,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL, Z.ZDB2.DataSet.Script, Z.ZDB2.DataSet.Script.Lang,
  ZDB2Demo.Kit;

const
  { Everything this demo writes carries this prefix, so a copy of the exe that is
    dropped next to another demo's files still leaves its own trail. }
  CS_File_Prefix = '_1268_Nightly_Close';
  CS_Data_Folder = CS_File_Prefix + '_data';
  C_Sale = 'sale';
  C_Bal = 'close_bal';
  C_Log = 'close_log';
  C_Data_Dir = CS_Data_Folder;
  C_Bulk = 40;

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

  TCloseForm = class(TForm)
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
  CloseForm: TCloseForm;

{ The five pages, callable from the headless self test. }
function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
function Spec_Seed(const Dir_: string; out Err_: string): Integer;
function Spec_Close(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Rows_In: Integer; out Err_: string): Boolean;
function Spec_Rerun(const Dir_: string; out Output_, Skip_: string;
  out Bal_Rows: Integer; out Err_: string): Boolean;
function Spec_Guard(const Dir_: string; out Out_Pass, Out_Block: string;
  out Err_: string): Boolean;
function Spec_Walk(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Walked: Integer; out Err_: string): Boolean;
function Spec_Self_Test(const Dir_: string): Integer;

implementation

{$R *.lfm}

const
  C_Green = $00408040;
  C_Amber = $000080C0;
  C_Red = $000000C0;

function U(const S: string): U_String;
begin
  Result := U_String(S);
end;

{ Milliseconds since a GetTickCount64 reading (TStopwatch is Delphi only). }
function Ms_Since(const T0: QWord): Int64;
begin
  Result := Int64(GetTickCount64 - T0);
end;

{ Writes the string's bytes as they are. On FPC a string is UTF-8, so this file
  is UTF-8 by construction; going through TEncoding.GetBytes would read the same
  bytes as the system code page first and turn every Chinese character into
  replacement characters. }
procedure Save_Text(const Path_, Text_: string);
var
  fs: TFileStream;
  n: Integer;
begin
  fs := TFileStream.Create(Path_, fmCreate);
  try
    n := Length(Text_);
    if n > 0 then
        fs.WriteBuffer(Text_[1], n);
  finally
    fs.Free;
  end;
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

function Money_Of(const V: Variant): Currency;
var
  c: Currency;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
      Result := 0
  else
    begin
      c := V;
      Result := c;
    end;
end;

{ The result cells are variants holding text: casting the text to Integer would
  reinterpret the string pointer, so every count has to be parsed. }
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

{ Schema ---------------------------------------------------------------------- }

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
        sess.Execute('DROP TABLE ' + C_Log, res);
        sess.Execute('DROP TABLE ' + C_Bal, res);
        sess.Execute('DROP TABLE ' + C_Sale, res);
      end;
    sql := 'CREATE TABLE ' + C_Sale + ' (id INT NOT NULL, sku STRING(16), ' +
      'qty INT, amount CURRENCY, mon STRING(8), posted BOOL)';
    if not sess.Execute(sql, res) then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    sql := 'CREATE TABLE ' + C_Bal + ' (mon STRING(8) NOT NULL, ' +
      'total CURRENCY, rows_ INT)';
    if not sess.Execute(sql, res) then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    sql := 'CREATE TABLE ' + C_Log + ' (id INT NOT NULL, mon STRING(8), ' +
      'msg STRING(60))';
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
  C_Seed_Head =
    'INSERT INTO sale (id, sku, qty, amount, mon, posted) VALUES ';

function Seed_Statement(ID_: Integer; const Sku_: string; Qty_: Integer;
  Amount_: Currency; const Mon_: string; Posted_: Boolean): string;
begin
  Result := C_Seed_Head + '(' + IntToStr(ID_) + ', ''' + Sku_ + ''', ' +
    IntToStr(Qty_) + ', ' + FormatCurr('0.00', Amount_) + ', ''' + Mon_ + ''', ' +
    BoolToStr(Posted_, True) + ')';
end;

function Bulk_Script: string;
begin
  Result :=
    'SET @i = 1;' + sLineBreak +
    'WHILE @i <= ' + IntToStr(C_Bulk) + ' DO' + sLineBreak +
    '  EXECUTE CONCAT(''INSERT INTO ' + C_Sale + ' (id, sku, qty, amount, mon, ' +
    'posted) VALUES ('', 9000 + @i, '', ''''BULK'''', 1, 1.25, ''''2026-10'''', ' +
    '0)'');' + sLineBreak +
    '  SET @i = @i + 1;' + sLineBreak +
    'END WHILE;' + sLineBreak +
    'PRINT CONCAT(''bulk rows='', ' + IntToStr(C_Bulk) + ');';
end;

function Count_Sale(const Dir_: string; out Err_: string): Integer;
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
    if not sess.Execute('SELECT COUNT(*) FROM ' + C_Sale, res) then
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
  i, have: Integer;
  rows: array[0..11] of string;
  out_text, perr: string;
begin
  Result := 0;
  Err_ := '';
  have := Count_Sale(Dir_, Err_);
  if Err_ <> '' then
      exit;
  if have > 0 then
    begin
      Result := have;
      exit;
    end;

  { The twelve November rows go in as plain statements. }
  rows[0] := Seed_Statement(1, 'DN50 法兰', 12, 128.50, '2026-11', True);
  rows[1] := Seed_Statement(2, '垫片 2mm', 40, 0.85, '2026-11', True);
  rows[2] := Seed_Statement(3, '螺栓 M12', 40, 1.20, '2026-11', True);
  rows[3] := Seed_Statement(4, '泵体 5.5kW', 2, 3200.00, '2026-11', True);
  rows[4] := Seed_Statement(5, '机械密封', 2, 480.00, '2026-11', True);
  rows[5] := Seed_Statement(6, '联轴器', 4, 96.50, '2026-11', True);
  rows[6] := Seed_Statement(7, '底座', 1, 210.00, '2026-11', True);
  rows[7] := Seed_Statement(8, '闸阀 DN80', 20, 268.00, '2026-11', True);
  rows[8] := Seed_Statement(9, '法兰 DN80', 20, 96.00, '2026-11', True);
  rows[9] := Seed_Statement(10, '垫片 3mm', 50, 1.05, '2026-11', True);
  rows[10] := Seed_Statement(11, '螺栓 M16', 12, 2.40, '2026-11', True);
  rows[11] := Seed_Statement(12, '试压单', 1, 300.00, '2026-11', True);

  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    for i := 0 to 11 do
      if not sess.Execute(rows[i], res) then
        begin
          Err_ := 'line ' + IntToStr(i + 1) + ': ' + res.Message;
          exit;
        end;
  finally
    sess.Close;
    DisposeObject(sess);
  end;

  { The October rows come from a script: a loader grows rows in a loop, and the
    loop body has to build its statement text at run time. }
  if not ZDB2Run_Program(U(Dir_), Bulk_Script, out_text, perr) then
    begin
      Err_ := perr;
      exit;
    end;

  Result := Count_Sale(Dir_, Err_);
end;

{ The scripts ---------------------------------------------------------------- }

function Close_Script(const Mon_: string): string;
begin
  Result :=
    'SET @mon = ''' + Mon_ + ''';' + sLineBreak +
    'PRINT CONCAT(''close start '', @mon);' + sLineBreak +
    'SET @done = 0;' + sLineBreak +
    'SELECT COUNT(*) INTO @done FROM ' + C_Log + ' WHERE mon = ''' + Mon_ + ''';' + sLineBreak +
    'PRINT CONCAT(''log rows='', @done);' + sLineBreak +
    'IF @done > 0 THEN' + sLineBreak +
    '  PRINT ''already closed, skip'';' + sLineBreak +
    'ELSE' + sLineBreak +
    '  SELECT COUNT(*) INTO @rows FROM ' + C_Sale + ' WHERE mon = ''' + Mon_ + ''';' + sLineBreak +
    '  SELECT SUM(amount) INTO @sum FROM ' + C_Sale + ' WHERE mon = ''' + Mon_ + ''';' + sLineBreak +
    '  PRINT CONCAT(''period rows='', @rows, '' sum='', @sum);' + sLineBreak +
    '  IF @rows = 0 THEN' + sLineBreak +
    '    PRINT ''nothing to close'';' + sLineBreak +
    '  ELSE' + sLineBreak +
    '    BEGIN' + sLineBreak +
    '      INSERT INTO ' + C_Bal + ' (mon, total, rows_) VALUES (@mon, @sum, @rows);' + sLineBreak +
    '      INSERT INTO ' + C_Log + ' (id, mon, msg) VALUES (1, @mon, ''closed'');' + sLineBreak +
    '      PRINT CONCAT(''closed rows='', @rows);' + sLineBreak +
    '    EXCEPTION' + sLineBreak +
    '      WHEN OTHERS THEN' + sLineBreak +
    '        PRINT ''close failed, nothing written'';' + sLineBreak +
    '    END;' + sLineBreak +
    '  END IF;' + sLineBreak +
    'END IF;' + sLineBreak +
    'PRINT ''close end'';';
end;

function Guard_Script(const Mon_: string): string;
begin
  Result :=
    'SET @bad = 0;' + sLineBreak +
    'SELECT COUNT(*) INTO @bad FROM ' + C_Sale +
    ' WHERE mon = ''' + Mon_ + ''' AND amount < 0;' + sLineBreak +
    'PRINT CONCAT(''negative rows='', @bad);' + sLineBreak +
    'BEGIN' + sLineBreak +
    '  IF @bad > 0 THEN' + sLineBreak +
    '    RAISE ''negative amount in period'';' + sLineBreak +
    '  END IF;' + sLineBreak +
    '  PRINT ''guard passed'';' + sLineBreak +
    'EXCEPTION' + sLineBreak +
    '  WHEN OTHERS THEN' + sLineBreak +
    '    PRINT ''guard blocked the run'';' + sLineBreak +
    'END;' + sLineBreak +
    'PRINT ''script continues'';';
end;

function Walk_Script(const Mon_: string): string;
begin
  Result :=
    'SET @n = 0;' + sLineBreak +
    'FOR @id IN (SELECT id FROM ' + C_Sale + ' WHERE mon = ''' + Mon_ + ''') DO' + sLineBreak +
    '  EXECUTE CONCAT(''UPDATE ' + C_Sale + ' SET posted = 1 WHERE id = '', @id);' + sLineBreak +
    '  SET @n = @n + 1;' + sLineBreak +
    'END FOR;' + sLineBreak +
    'PRINT CONCAT(''walked rows='', @n);';
end;

{ Pages ----------------------------------------------------------------------- }

function Spec_Close(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Rows_In: Integer; out Err_: string): Boolean;
var
  out_text: string;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  t0: QWord;
  ms: Int64;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Rows_In := 0;
  t0 := GetTickCount64;
  if not ZDB2Run_Program(U(Dir_), Close_Script('2026-11'), out_text, Err_) then
      exit;
  ms := Ms_Since(t0);

  { Read the balance back through SQL: the script wrote it, the table proves it. }
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    if not sess.Execute('SELECT total, rows_ FROM ' + C_Bal +
      ' WHERE mon = ''2026-11''', res) then
      begin
        Err_ := res.Message;
        exit;
      end;
    if Length(res.Rows) = 0 then
      begin
        Err_ := 'the close wrote no balance row';
        exit;
      end;
    Rows_In := Int_Of((res.Rows[0][1]));
  finally
    sess.Close;
    DisposeObject(sess);
  end;

  Cell_Add(Cells, '整个程序', 'ZDB2Run_Program', '一段脚本跑完', '1',
    IntToStr(ms), '成败只看返回值', 0);
  Cell_Add(Cells, '第一步', 'SELECT COUNT(*) INTO @done',
    '查日志：这个月结过吗', '1', '—', '幂等的判据放在最前面', 0);
  Cell_Add(Cells, '第二步', 'IF @done > 0 ... END IF',
    '分支：跳过或结账', '—', '—', '第二次跑不会重结', 0);
  Cell_Add(Cells, '第三步', 'INSERT + EXCEPTION',
    '余额与日志各一行', '2', '—', '失败进 handler，不留半账', 0);
  Cell_Add(Cells, '读回', 'SELECT ... FROM close_bal',
    '总计与行数', IntToStr(Rows_In), '—', '表里读得回来，才算落了盘', 0);

  Notes.Add('月结脚本在做什么：');
  Notes.Add('  先查日志表里这个月有没有结过，结过就整段跳过；');
  Notes.Add('  没结过就查行数与金额，把余额写进 close_bal、把日志写进 close_log。');
  Notes.Add('');
  Notes.Add('为什么幂等要写在脚本里：');
  Notes.Add('  定时任务会在重启后重跑、运维会手工补跑、失败重试也会再跑一遍；');
  Notes.Add('  脚本自己认日志，才轮不到人去猜这个月到底结没结。');
  Notes.Add('');
  Notes.Add('脚本输出（原文）：');
  Add_Text(Notes, out_text);
  Result := True;
end;

function Spec_Rerun(const Dir_: string; out Output_, Skip_: string;
  out Bal_Rows: Integer; out Err_: string): Boolean;
var
  out_text: string;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
begin
  Result := False;
  Err_ := '';
  Output_ := '';
  Skip_ := '';
  Bal_Rows := 0;
  if not ZDB2Run_Program(U(Dir_), Close_Script('2026-11'), out_text, Err_) then
      exit;
  Output_ := out_text;
  if Pos('already closed, skip', out_text) > 0 then
      Skip_ := 'skipped';
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    if not sess.Execute('SELECT COUNT(*) FROM ' + C_Bal +
      ' WHERE mon = ''2026-11''', res) then
      begin
        Err_ := res.Message;
        exit;
      end;
    Bal_Rows := Int_Of((res.Rows[0][0]));
    Result := True;
  finally
    sess.Close;
    DisposeObject(sess);
  end;
end;

function Spec_Guard(const Dir_: string; out Out_Pass, Out_Block: string;
  out Err_: string): Boolean;
var
  out_text: string;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
begin
  Result := False;
  Err_ := '';
  Out_Pass := '';
  Out_Block := '';
  if not ZDB2Run_Program(U(Dir_), Guard_Script('2026-11'), out_text, Err_) then
      exit;
  Out_Pass := out_text;

  { Plant one negative amount, then run the same guard again. }
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    if not sess.Execute('INSERT INTO ' + C_Sale +
      ' (id, sku, qty, amount, mon, posted) VALUES (77, ''NEG'', 1, -5.00, ' +
      '''2026-11'', 0)', res) then
      begin
        Err_ := res.Message;
        exit;
      end;
  finally
    sess.Close;
    DisposeObject(sess);
  end;

  if not ZDB2Run_Program(U(Dir_), Guard_Script('2026-11'), out_text, Err_) then
      exit;
  Out_Block := out_text;

  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if sess.Open(Err_) then
        sess.Execute('DELETE FROM ' + C_Sale + ' WHERE id = 77', res);
    Result := True;
  finally
    sess.Close;
    DisposeObject(sess);
  end;
end;

{ Two ways to post the same forty rows: a cursor that commits per row, and one
  statement that commits once. The page exists to put the two numbers side by
  side, so both are timed in this process. }
function Spec_Walk(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Walked: Integer; out Err_: string): Boolean;
var
  out_text: string;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  t0: QWord;
  ms_cursor, ms_set: Int64;
  posted_cursor, posted_set: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Walked := 0;

  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    sess.Execute('UPDATE ' + C_Sale + ' SET posted = 0 WHERE mon = ''2026-10''', res);
  finally
    sess.Close;
    DisposeObject(sess);
  end;

  t0 := GetTickCount64;
  if not ZDB2Run_Program(U(Dir_), Walk_Script('2026-10'), out_text, Err_) then
      exit;
  ms_cursor := Ms_Since(t0);
  if Pos('walked rows=', out_text) > 0 then
      Walked := StrToIntDef(Trim(Copy(out_text, Pos('walked rows=', out_text) + 12, 12)), 0);

  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    if not sess.Execute('SELECT COUNT(*) FROM ' + C_Sale +
      ' WHERE mon = ''2026-10'' AND posted = 1', res) then
      begin
        Err_ := res.Message;
        exit;
      end;
    posted_cursor := Int_Of((res.Rows[0][0]));

    { Same rows, same work, one statement. Reset first so the count is honest. }
    sess.Execute('UPDATE ' + C_Sale + ' SET posted = 0 WHERE mon = ''2026-10''', res);
    t0 := GetTickCount64;
    if not sess.Execute('UPDATE ' + C_Sale + ' SET posted = 1 WHERE mon = ''2026-10''', res) then
      begin
        Err_ := res.Message;
        exit;
      end;
    ms_set := Ms_Since(t0);

    if not sess.Execute('SELECT COUNT(*) FROM ' + C_Sale +
      ' WHERE mon = ''2026-10'' AND posted = 1', res) then
      begin
        Err_ := res.Message;
        exit;
      end;
    posted_set := Int_Of((res.Rows[0][0]));
  finally
    sess.Close;
    DisposeObject(sess);
  end;

  Cell_Add(Cells, '游标逐行', 'FOR @id ... EXECUTE UPDATE', '每行一次提交',
    IntToStr(posted_cursor) + ' 行', IntToStr(ms_cursor),
    FormatFloat('0.0', ms_cursor / posted_cursor) + ' ms/行', 1);
  Cell_Add(Cells, '一条语句', 'UPDATE ... WHERE mon=2026-10', '提交一次',
    IntToStr(posted_set) + ' 行', IntToStr(ms_set), '同样 40 行', 0);
  Cell_Add(Cells, '倍差', '游标耗时 / 集合耗时',
    'x' + FormatFloat('0.0', ms_cursor / ms_set), '—', '—',
    '差在提交次数，不在 SQL', 0);
  Cell_Add(Cells, 'ROW_COUNT', '在 EXECUTE 之后', '恒为 0', '—', '—',
    'EXECUTE 后不更新', 2);

  Notes.Add('游标和一条语句，做的是同一件事：把十月的 40 行 posted 置 1。');
  Notes.Add('');
  Notes.Add('游标为什么慢：循环体里每一行都是一条独立语句，每一条都要自己提交，');
  Notes.Add('  提交一次就要把这一页数据刷下去；40 行就是 40 次。');
  Notes.Add('一条 UPDATE 只提交一次，所以它和行数基本无关。');
  Notes.Add('');
  Notes.Add('那游标还有什么用：需要逐行业务判断、需要调用外部接口、需要按行报进度');
  Notes.Add('  的场合，游标绕不开；能写成集合语句的，就别用游标。');
  Notes.Add('');
  Notes.Add('脚本输出（原文）：');
  Add_Text(Notes, out_text);
  Result := (posted_cursor = Walked) and (posted_set = Walked);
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
  err, out1, out2, skip: string;
  cells: TCellArray;
  notes: TStringList;
  n, rows_in, bal_rows, walked: Integer;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  total: Currency;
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
  Say('1268 nightly close - self test');
  Say('dir: ' + Dir_);
  Say('');

  Check('a clean set of tables is built', '', Spec_Reset(Dir_, err));
  n := Spec_Seed(Dir_, err);
  Check('twelve November rows and forty October rows are in the sales table',
    'n=' + IntToStr(n), n = 12 + C_Bulk);

  notes := TStringList.Create;
  try
    ok := Spec_Close(Dir_, cells, notes, rows_in, err);
    Check('the close program runs', err, ok);
    Check('the close saw twelve rows', IntToStr(rows_in), rows_in = 12);

    ok := Spec_Rerun(Dir_, out1, skip, bal_rows, err);
    Check('the second run is a no-op', skip, ok and (skip = 'skipped'));
    Check('the balance table still holds one row for the month',
      IntToStr(bal_rows), bal_rows = 1);
    Check('the skip is the script decision, not the caller',
      Copy(out1, 1, 60), Pos('already closed, skip', out1) > 0);

    ok := Spec_Guard(Dir_, out1, out2, err);
    Check('the guard page runs', err, ok);
    Check('a clean period passes the guard', Copy(out1, 1, 40),
      Pos('guard passed', out1) > 0);
    Check('a negative amount is blocked by RAISE', Copy(out2, 1, 40),
      Pos('guard blocked the run', out2) > 0);
    Check('the script continues after its own handler', Copy(out2, 1, 40),
      Pos('script continues', out2) > 0);

    ok := Spec_Walk(Dir_, cells, notes, walked, err);
    Check('the cursor walked the October rows', IntToStr(walked),
      ok and (walked = C_Bulk));
  finally
    notes.Free;
  end;

  { The balance equals what SQL says the period is worth. }
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if sess.Open(err) then
      begin
        sess.Execute('SELECT total FROM ' + C_Bal + ' WHERE mon = ''2026-11''', res);
        total := Money_Of(res.Rows[0][0]);
        sess.Execute('SELECT SUM(amount) FROM ' + C_Sale +
          ' WHERE mon = ''2026-11''', res);
        Check('the stored total equals the period sum',
          FormatCurr('0.00', total) + ' vs ' + Text_Of(res.Rows[0][0]),
          Abs(total - Money_Of(res.Rows[0][0])) <= 0.005);
      end;
  finally
    sess.Close;
    DisposeObject(sess);
  end;

  Say('');
  Say(Format('RESULT  %d failure(s)', [fails]));
  Save_Text(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
    '_selftest.log', G_Self_Log.Text);
  FreeAndNil(G_Self_Log);
  Result := fails;
end;

{ Form ----------------------------------------------------------------------- }

procedure TCloseForm.FormCreate(Sender: TObject);
begin
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
  { All wording lives here, so the LFM stays pure ASCII and the text stays in one
    place next to the code that decides it. }
  Caption := '月结批处理脚本台';
  lblTitle.Caption := '月结不是一条 SQL，是一段程序';
  lblPain.Caption := '每个月都要有人点一次结账：查期间、算余额、写日志、失败要能重跑。' +
    '这件事写在脚本里，比藏在十个按钮后面可靠。';
  lblRule.Caption := '这一页摆出脚本的四种能力：循环灌数、IF 判幂等、RAISE/EXCEPTION 兜失败、' +
    'FOR 游标逐行结转（并和一条集合更新对时间）。';
  btnBuild.Caption := '① 建三表、灌流水';
  btnClose.Caption := '② 跑月结脚本';
  btnRerun.Caption := '③ 再跑一次（幂等）';
  btnGuard.Caption := '④ 守卫与 RAISE';
  btnWalk.Caption := '⑤ 游标 vs 集合';
  FReady := Data_Present;
  sgCells.Cells[0, 0] := '段落';
  sgCells.Cells[1, 0] := '命令';
  sgCells.Cells[2, 0] := '输出';
  sgCells.Cells[3, 0] := '行数';
  sgCells.Cells[4, 0] := '毫秒';
  sgCells.Cells[5, 0] := '结论';
  { A TLabel is auto sized by default, and auto size plus word wrap makes the
    label as narrow as its longest word - which is one Chinese character. The
    card is laid out by hand instead; FormResize decides which of the two
    layouts applies. }
  lblVerdict.AutoSize := False;
  lblSub.AutoSize := False;
  mmoDetail.WordWrap := True;
  Show_Result('月结不是一条 SQL，是一段程序',
    '「② 跑月结脚本」先看它整段跑完说了什么。', 0, nil, nil);
  FormResize(nil);
  Demo_Log('form created, data dir=' + FDir);
  { Every button goes through the busy wrapper, so a synchronous script run
    cannot be mistaken for a hung window. }
  Busy_Wrap_Buttons(Self);
end;

procedure TCloseForm.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Demo_Log('closed, verdict=' + lblVerdict.Caption);
  Demo_Save_Window(Self, Demo_File('screen', '.png'));
  Close_Action := caFree;
  Application.Terminate;
end;

{ Two layouts. Wide: the card is a right rail. Narrow: the card becomes a band
  under the grid and its memo sits beside the two labels, because a 340 pixel
  rail next to a 640 pixel grid leaves no room for six columns. }
procedure TCloseForm.Layout_Card(const Wide_: Boolean);
begin
  { The card switches between alRight and alBottom, and its width is only final
    after the form has settled. Anchored on all four sides, the memo follows
    every later resize; the SetBounds calls below only decide the margins. }
  mmoDetail.Anchors := [akLeft, akTop, akRight, akBottom];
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

{ Two layouts, and the top band changes with them. Wide: one line of copy and
  one row of five buttons. Narrow: the copy wraps to two lines and the buttons
  take two rows, because five 200 pixel captions side by side do not fit in a
  thousand pixel window and the fifth one would be cut in half. }
procedure TCloseForm.Layout_Top(const Wide_: Boolean);
begin
  if Wide_ then
    begin
      lblPain.WordWrap := False;
      lblPain.SetBounds(16, 48, ClientWidth - 32, 24);
      lblRule.WordWrap := False;
      lblRule.SetBounds(16, 82, ClientWidth - 32, 22);
      pnlTop.Height := 118;
      btnBuild.SetBounds(12, 10, 208, 36);
      btnClose.SetBounds(228, 10, 178, 36);
      btnRerun.SetBounds(414, 10, 196, 36);
      btnGuard.SetBounds(618, 10, 196, 36);
      btnWalk.SetBounds(822, 10, 196, 36);
      pnlButtons.Height := 58;
    end
  else
    begin
      lblPain.WordWrap := True;
      lblPain.SetBounds(16, 44, ClientWidth - 32, 42);
      lblRule.WordWrap := True;
      lblRule.SetBounds(16, 90, ClientWidth - 32, 42);
      pnlTop.Height := 142;
      btnBuild.SetBounds(12, 10, 220, 36);
      btnClose.SetBounds(240, 10, 220, 36);
      btnRerun.SetBounds(468, 10, 240, 36);
      btnGuard.SetBounds(12, 52, 220, 36);
      btnWalk.SetBounds(240, 52, 220, 36);
      pnlButtons.Height := 96;
    end;
end;

procedure TCloseForm.FormResize(Sender: TObject);
const
  Pref: array[0..4] of Integer = (100, 260, 180, 76, 76);
  Mini: array[0..4] of Integer = (86, 160, 140, 64, 64);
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
  { Whatever the minimums cost has to come off the command column, not off the
    verdict: the verdict is the sentence the reader came for. }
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

function TCloseForm.Need_Data: Boolean;
begin
  Result := FReady or Data_Present;
  if not Result then
      Show_Result('还没有数据', '先点「① 建三表、灌流水」。', 1, nil, nil);
end;

procedure TCloseForm.Fill_Grid(const Cells: TCellArray);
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

procedure TCloseForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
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
  { Appending leaves the caret at the end and the memo follows the caret. }
  mmoDetail.SelStart := 0;
  mmoDetail.SelLength := 0;
  sbStatus.SimpleText := Format('表 %s / %s / %s · 数据在 %s',
    [C_Sale, C_Bal, C_Log, C_Data_Dir]);
end;

procedure TCloseForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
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

procedure TCloseForm.On_Build(Sender: TObject);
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
        Demo_Log('schema failed: ' + err);
        exit;
      end;
    t0 := GetTickCount64;
    n := Spec_Seed(FDir, err);
    ms := Ms_Since(t0);
    FReady := True;

    Cell_Add(cells, '十二行', 'INSERT ... VALUES', '十一月流水', '12',
      '—', '一次一条，适合种子', 0);
    Cell_Add(cells, '四十行', 'WHILE + EXECUTE', '十月流水', IntToStr(C_Bulk),
      IntToStr(ms), '循环体里拼语句才是批量', 0);
    Cell_Add(cells, '合计', 'SELECT COUNT(*)', '流水总数', IntToStr(n), '—',
      '12 + 40，数出来的', 0);

    detail.Add(Format('流水 %d 行：十一月 12 行、十月 %d 行。',
      [n, C_Bulk]));
    detail.Add('');
    detail.Add('三张表：sale（流水）、close_bal（月结余额）、close_log（月结日志）。');
    detail.Add('十月的四十行是一个 WHILE 循环写进去的，整段耗时 ' + IntToStr(ms) + ' ms。');
    detail.Add('');
    detail.Add('为什么批量要用 EXECUTE 拼语句：脚本的变量不能写在 VALUES 的值位');
    detail.Add('置（解析器只认字面量），EXECUTE + CONCAT 才是正路。');
    Demo_Log(Format('seeded %d rows in %d ms', [n, ms]));
    Show_Result('三张表就位，52 行流水', '接着点「② 跑月结脚本」。', 0, cells, detail);
  finally
    detail.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TCloseForm.On_Close(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  rows_in: Integer;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Close(FDir, cells, notes, rows_in, err) then
      begin
        Show_Result('月结失败', err, 2, nil, notes);
        Demo_Log('close failed: ' + err);
        exit;
      end;
    Demo_Log(Format('close wrote a balance row of %d rows', [rows_in]));
    Show_Result('整段跑完，账写进去了',
      Format('余额行数 %d；下面几行是脚本自己的输出。', [rows_in]), 0, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TCloseForm.On_Rerun(Sender: TObject);
var
  err, out1, skip: string;
  bal_rows: Integer;
  cells: TCellArray;
  notes: TStringList;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Rerun(FDir, out1, skip, bal_rows, err) then
      begin
        Show_Result('重跑失败', err, 2, nil, nil);
        Demo_Log('rerun failed: ' + err);
        exit;
      end;
    Cell_Add(cells, '第二次运行', '同一份脚本', '走到日志判断', '1', '—',
      '已结过就整段跳过', 1);
    Cell_Add(cells, '余额表', 'close_bal', '这个月仍是一行', IntToStr(bal_rows),
      '—', '没有重复记账', 0);
    notes.Add('脚本这次的原话：');
    Add_Text(notes, out1);
    notes.Add('');
    notes.Add('幂等不是多跑一次没事，是多跑一次明确知道自己在跳过：');
    notes.Add('日志表里有一行这个月的记录，脚本就打印 skip 并结束；');
    notes.Add('余额表里仍然只有一行，这才叫没重复记账。');
    Demo_Log(Format('rerun skip=%s bal_rows=%d', [skip, bal_rows]));
    Show_Result('第二次跑：它自己说不结',
      Format('skip=%s，余额行数 %d。', [skip, bal_rows]), 0, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TCloseForm.On_Guard(Sender: TObject);
var
  err, out_pass, out_block: string;
  cells: TCellArray;
  notes: TStringList;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Guard(FDir, out_pass, out_block, err) then
      begin
        Show_Result('守卫页失败', err, 2, nil, nil);
        Demo_Log('guard failed: ' + err);
        exit;
      end;
    Cell_Add(cells, '干净期间', 'guard 脚本', 'guard passed', '—', '—',
      '没有负数就放行', 0);
    Cell_Add(cells, '插入一笔负数', 'INSERT amount = -5.00', '2026-11', '1', '—',
      '模拟一张红字单', 1);
    Cell_Add(cells, '再跑一次', 'RAISE 被 WHEN OTHERS 接住', 'guard blocked',
      '—', '—', '拦住了，而且脚本继续走', 2);
    Cell_Add(cells, '之后', 'DELETE 这笔负数', '回到干净状态', '1', '—',
      'demo 自己收拾干净', 0);
    notes.Add('守卫脚本这次的原话（干净期间）：');
    Add_Text(notes, out_pass);
    notes.Add('');
    notes.Add('插入负数之后再跑一次：');
    Add_Text(notes, out_block);
    notes.Add('');
    notes.Add('RAISE 与 EXCEPTION 的分工：');
    notes.Add('  RAISE 让脚本按业务规则主动失败，而不是等引擎报错；');
    notes.Add('  WHEN OTHERS 接住之后脚本可以选择继续——月结里就是这一单不结、别的照结。');
    Demo_Log('guard pass/block captured');
    Show_Result('守卫拦住了，脚本没停', '先 PASS、再 BLOCK，两次输出都在下面。',
      2, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TCloseForm.On_Walk(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  walked: Integer;
begin
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Walk(FDir, cells, notes, walked, err) then
      begin
        Show_Result('游标页失败', err, 2, nil, notes);
        Demo_Log('walk failed: ' + err);
        exit;
      end;
    Demo_Log(Format('walked %d rows', [walked]));
    Show_Result('四十行：游标 vs 一条语句',
      Format('走了 %d 行，两个耗时并排在第 5 列。', [walked]), 0, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

{ Does the folder hold rows, or does it just exist? The old check answered the
  second question and every page then died on the first read. }
function TCloseForm.Data_Present: Boolean;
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
          sess.Execute('SELECT COUNT(*) FROM ' + C_Sale, res);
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

procedure TCloseForm.Log_Line(const Dir_, Text_: string);
var
  lines: TStringList;
  fn: string;
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  fn := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_shots.log';
  lines := TStringList.Create;
  try
    if FileExists(fn) then
        lines.LoadFromFile(fn, TEncoding.UTF8);
    lines.Add(Text_);
    lines.SaveToFile(fn, TEncoding.UTF8);
  finally
    lines.Free;
  end;
end;

{ The client area only: the frame and the desktop behind it are not the page the
  reader is being asked to judge. }
procedure TCloseForm.Shot_State(const Dir_, Name_: string);
var
  p: string;
  ok: Boolean;
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  Application.ProcessMessages;
  Update;
  Sleep(150);
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_' + Name_ + '.png';
  ok := Demo_Save_Window(Self, p);
  Log_Line(Dir_, Format('%s %dx%d via getformimage ok=%s',
    [Name_, ClientWidth, ClientHeight, BoolToStr(ok, True)]));
end;

{ Measurements, not opinions: a control outside its host, a card on top of the
  grid, or a status bar shorter than its own text. }
function TCloseForm.Verify_Layout: string;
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
procedure TCloseForm.Capture_Tour(const Dir_: string);
var
  lay: TStringList;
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
  Shot_State(Dir_, 'page2_close');

  btnRerun.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page3_rerun');

  btnGuard.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page4_guard');

  btnWalk.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page5_walk');

  Width := 1000;
  Height := 680;
  Application.ProcessMessages;
  Sleep(250);
  Shot_State(Dir_, 'page6_narrow');

  lay := TStringList.Create;
  try
    lay.Add(Format('%dx%d', [ClientWidth, ClientHeight]));
    lay.Add(Verify_Layout);
    lay.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_layout.log', TEncoding.UTF8);
  finally
    lay.Free;
  end;
  Log_Line(Dir_, 'tour done');
end;

end.

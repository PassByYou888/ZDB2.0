unit ToolMain;

{ Demo 1270: the command line tool, moved into a window.

  Z.ZDB2.Tool.CLI is the thing you would normally drive from a prompt: one
  session per database folder, a script or a single line per run, a SELECT
  printed as a table, backslash meta commands, and an exit code that a batch job
  can test. This window is the same surface with the output kept on screen: the
  five pages run the tool's own entry point, so what is shown here is what a
  shell would have printed, exit code included.

  1. Build: create the table and put two rows in it, then \dt.
  2. Query: SELECT printed in the aligned layout the tool uses for people.
  3. Meta: \d kv reads the catalog rather than asking SQL.
  4. Fail: a wrong table name, and the exit code that goes with it.
  5. Script: three statements and a meta command in one run.

  The line at the bottom is a live prompt: it goes through the same session
  object the tool builds, one line at a time. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Z.Busy, 
  Winapi.Windows, Winapi.WinSpool, Winapi.Messages,
  System.SysUtils, System.Classes, System.Variants, System.Diagnostics, System.IOUtils,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.Grids,
  Vcl.ExtCtrls, Vcl.ComCtrls, Vcl.Imaging.PngImage,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.Tool.CLI;

const
  { Everything this demo writes carries the demo's name, so a copy of the exe
    dropped next to another demo's files still leaves its own trail. }
  CS_File_Prefix = '_1270_ZDB2_Tool';
  CS_Data_Folder = CS_File_Prefix + '_data';
  C_Data_Dir = CS_Data_Folder;
  C_Table = 'kv';

type
  TCell = record
    Step: string;
    Command: string;
    Exit: string;
    Ms: string;
    Output: string;
    Verdict: string;
    Level: Integer;
  end;
  TCellArray = array of TCell;

  TToolForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnBuild: TButton;
    btnQuery: TButton;
    btnMeta: TButton;
    btnFail: TButton;
    btnScript: TButton;
    pnlCmd: TPanel;
    lblCmdHint: TLabel;
    edCmd: TEdit;
    btnRun: TButton;
    mmoOut: TMemo;
    pnlCard: TPanel;
    lblVerdict: TLabel;
    lblSub: TLabel;
    sgCells: TStringGrid;
    sbStatus: TStatusBar;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormResize(Sender: TObject);
    procedure Grid_Select(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure On_Build(Sender: TObject);
    procedure On_Query(Sender: TObject);
    procedure On_Meta(Sender: TObject);
    procedure On_Fail(Sender: TObject);
    procedure On_Script(Sender: TObject);
    procedure On_Run(Sender: TObject);
  private
    FDir: string;
    FGrid_Busy: Boolean;
    FReady: Boolean;
    FWide_State: Integer;
    FSess: TZDB2CLI;
    procedure Layout_Card(const Wide_: Boolean);
    procedure Layout_Top(const Wide_: Boolean);
    procedure Fill_Grid(const Cells: TCellArray);
    procedure Show_Result(const Head_, Sub_: string; Level_: Integer;
      const Cells: TCellArray; const Raw_: string);
    function Need_Table: Boolean;
    function Data_Present: Boolean;
    function Session_: TZDB2CLI;
    procedure Log_Line(const Dir_, Text_: string);
    procedure Shot_State(const Dir_, Name_: string);
  public
    { override, not a fresh constructor: TCustomForm.CreateNew is virtual, and a
      hiding method would be skipped by anything holding the form as TCustomForm }
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  ToolForm: TToolForm;

{ The five pages, callable from the console self test. }
function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
function Spec_Run(const Dir_, Cmd_: string; out Out_, Err_: string): Integer;
function Spec_Build(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Query(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Meta(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Fail(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Script(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Self_Test(const Dir_: string): Integer;

implementation

{ The DFM is a resource of this unit: without this the form would be an empty
  shell and CreateNew would raise. }
{$IFDEF FPC}
  {$R *.lfm}
{$ELSE}
  {$R *.dfm}
{$ENDIF}

uses
  Z.ZDB2.DataSet.Types;

const
  C_Green = $00448822;
  C_Amber = $002A6B9A;
  C_Red = $002A2AC0;

function S_(const C: Boolean; const A, B: string): string;
begin
  if C then
      Result := A
  else
      Result := B;
end;

function I_(const C: Boolean; const A, B: Integer): Integer;
begin
  if C then
      Result := A
  else
      Result := B;
end;

function U(const S: string): U_String;
begin
  Result := S;
end;

procedure Cell_Add(var A: TCellArray; const Step_, Command_, Exit_, Ms_,
  Output_, Verdict_: string; Level_: Integer);
begin
  SetLength(A, Length(A) + 1);
  A[High(A)].Step := Step_;
  A[High(A)].Command := Command_;
  A[High(A)].Exit := Exit_;
  A[High(A)].Ms := Ms_;
  A[High(A)].Output := Output_;
  A[High(A)].Verdict := Verdict_;
  A[High(A)].Level := Level_;
end;

function First_Line(const S: string): string;
var
  p: Integer;
begin
  Result := Trim(S);
  p := Pos(#10, Result);
  if p > 0 then
      Result := Trim(Copy(Result, 1, p - 1));
  if Length(Result) > 60 then
      Result := Copy(Result, 1, 57) + '...';
end;

function Line_Count(const S: string): Integer;
var
  i: Integer;
begin
  Result := 1;
  for i := 1 to Length(S) do
      if S[i] = #10 then
          Inc(Result);
  if Trim(S) = '' then
      Result := 0;
end;

{ One run of the real tool: the folder, -c, the text. The return value is the
  exit code a shell would have seen. }
function Spec_Run(const Dir_, Cmd_: string; out Out_, Err_: string): Integer;
begin
  Result := ZDB2CLI_Main([Dir_, '-c', Cmd_], Out_, Err_);
end;

function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
var
  out_: string;
  code: Integer;
begin
  Result := False;
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  { The pages have to be re-runnable, so the reset drops the table and creates it
    again. A first run has nothing to drop, so the DROP is allowed to fail and its
    exit code is deliberately not part of the verdict; the CREATE decides, and the
    caller gets its error text. }
  Spec_Run(Dir_, 'DROP TABLE ' + C_Table + ';', out_, Err_);
  code := Spec_Run(Dir_, 'CREATE TABLE ' + C_Table +
    ' (k VARCHAR(32), v VARCHAR(64));', out_, Err_);
  Result := code = ZDB2CLI_Exit_Ok;
end;

function Spec_Build(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  out1, err1: string;
  code: Integer;
  sw: TStopwatch;
  ms: Int64;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;

  sw := TStopwatch.StartNew;
  code := Spec_Run(Dir_, 'INSERT INTO ' + C_Table +
    ' VALUES (''alpha'', ''first value'');', out1, err1);
  sw.Stop;
  ms := sw.ElapsedMilliseconds;
  Cell_Add(Cells, '写入 alpha', 'INSERT INTO kv VALUES (...)',
    IntToStr(code), IntToStr(ms), First_Line(out1),
    S_(code = 0, '一行进去了', '被拒绝'), I_(code = 0, 0, 2));
  Raw_ := Raw_ + '> INSERT ... alpha' + sLineBreak + out1 + err1;
  if code <> 0 then
    begin
      Err_ := err1;
      exit;
    end;

  sw := TStopwatch.StartNew;
  code := Spec_Run(Dir_, 'INSERT INTO ' + C_Table +
    ' VALUES (''beta'', ''second value'');', out1, err1);
  sw.Stop;
  ms := sw.ElapsedMilliseconds;
  Cell_Add(Cells, '写入 beta', 'INSERT INTO kv VALUES (...)',
    IntToStr(code), IntToStr(ms), First_Line(out1),
    S_(code = 0, '第二行', '被拒绝'), I_(code = 0, 0, 2));
  Raw_ := Raw_ + '> INSERT ... beta' + sLineBreak + out1 + err1;;

  sw := TStopwatch.StartNew;
  code := Spec_Run(Dir_, '\dt', out1, err1);
  sw.Stop;
  ms := sw.ElapsedMilliseconds;
  Cell_Add(Cells, '看有哪些表', '\dt', IntToStr(code), IntToStr(ms),
    First_Line(out1), S_(Pos(C_Table, out1) > 0, '目录里报出了 ' + C_Table,
    '目录里没有它'), I_(Pos(C_Table, out1) > 0, 0, 2));
  Raw_ := Raw_ + '> \dt' + sLineBreak + out1 + err1;

  Result := Pos(C_Table, out1) > 0;
  if not Result then
      Err_ := 'the catalog listing did not mention the table';
end;

function Spec_Query(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  out1, err1: string;
  code: Integer;
  sw: TStopwatch;
begin
  Cells := nil;
  Err_ := '';
  sw := TStopwatch.StartNew;
  code := Spec_Run(Dir_, 'SELECT k, v FROM ' + C_Table + ' ORDER BY k;', out1, err1);
  sw.Stop;
  Raw_ := '> SELECT k, v FROM kv ORDER BY k;' + sLineBreak + out1 + err1;
  Cell_Add(Cells, '对齐表格', 'SELECT k, v FROM kv ORDER BY k',
    IntToStr(code), IntToStr(sw.ElapsedMilliseconds), IntToStr(Line_Count(out1)) + ' 行输出',
    S_(Pos('alpha', out1) > 0, '两行都在', '没读到行'),
    I_(Pos('alpha', out1) > 0, 0, 2));
  Result := (code = 0) and (Pos('alpha', out1) > 0);
  if not Result then
      Err_ := err1 + ' ' + out1;
end;

function Spec_Meta(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  out1, err1: string;
  code: Integer;
  sw: TStopwatch;
  good: Boolean;
begin
  Cells := nil;
  Err_ := '';
  sw := TStopwatch.StartNew;
  code := Spec_Run(Dir_, '\d ' + C_Table, out1, err1);
  sw.Stop;
  Raw_ := '> \d kv' + sLineBreak + out1 + err1;
  { The catalog lists one line per field and prints the engine's own type name,
    which for a VARCHAR field is 'string'. }
  good := (code = 0) and (Pos('column', LowerCase(out1)) > 0) and
    (Pos('string', LowerCase(out1)) > 0);
  Cell_Add(Cells, '描述一张表', '\d kv', IntToStr(code),
    IntToStr(sw.ElapsedMilliseconds), IntToStr(Line_Count(out1)) + ' 行输出',
    S_(good, '字段、类型、长度都列了出来', '没读到结构'),
    I_(good, 0, 2));
  Result := good;
  if not Result then
      Err_ := err1 + ' ' + out1;
end;

function Spec_Fail(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  out1, err1: string;
  code: Integer;
  sw: TStopwatch;
  good: Boolean;
begin
  Cells := nil;
  Err_ := '';
  sw := TStopwatch.StartNew;
  code := Spec_Run(Dir_, 'SELECT * FROM nope;', out1, err1);
  sw.Stop;
  Raw_ := '> SELECT * FROM nope;' + sLineBreak + out1 + err1;
  good := (code = ZDB2CLI_Exit_Failed) and (Trim(err1) <> '');
  Cell_Add(Cells, '不存在的表', 'SELECT * FROM nope', IntToStr(code),
    IntToStr(sw.ElapsedMilliseconds), First_Line(err1),
    S_(good, '退出码 1，错误走的是错误流', '没有按约定失败'), I_(good, 0, 2));

  sw := TStopwatch.StartNew;
  code := Spec_Run(Dir_, 'SELECT k FROM ' + C_Table + ';', out1, err1);
  sw.Stop;
  Cell_Add(Cells, '再跑一条对的', 'SELECT k FROM kv', IntToStr(code),
    IntToStr(sw.ElapsedMilliseconds), First_Line(out1),
    S_(code = 0, '上一条失败没有影响这一条', '这条也失败了'),
    I_(code = 0, 0, 2));
  Result := good and (code = 0);
end;

function Spec_Script(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  out1, err1: string;
  code: Integer;
  sw: TStopwatch;
  script: string;
  good1, good3: Boolean;
begin
  Cells := nil;
  Err_ := '';
  Raw_ := '';
  { Three statements and nothing else: they run in order inside one session. }
  script := 'INSERT INTO ' + C_Table + ' VALUES (''gamma'', ''third'');' +
    sLineBreak + 'INSERT INTO ' + C_Table + ' VALUES (''delta'', ''fourth'');' +
    sLineBreak + 'SELECT COUNT(*) AS n FROM ' + C_Table + ';';
  sw := TStopwatch.StartNew;
  code := Spec_Run(Dir_, script, out1, err1);
  sw.Stop;
  Raw_ := '> (三条语句一次跑完)' + sLineBreak + out1 + err1;
  good1 := (code = 0) and (Pos('4', out1) > 0);
  Cell_Add(Cells, '三条语句', '两条 INSERT、一条 COUNT', IntToStr(code),
    IntToStr(sw.ElapsedMilliseconds), First_Line(out1),
    S_(good1, '顺序跑完，计数是 4', '没有按预期跑完'), I_(good1, 0, 2));

  { And the same meta command in its own run, which is how it is meant to be
    used: a fresh session, no writer held. }
  sw := TStopwatch.StartNew;
  code := Spec_Run(Dir_, '\dt', out1, err1);
  sw.Stop;
  Raw_ := Raw_ + sLineBreak + '> (\dt 单独跑)' + sLineBreak + out1 + err1;
  good3 := (code = 0) and (Pos(C_Table, out1) > 0);
  Cell_Add(Cells, '单独跑 \dt', '\dt', IntToStr(code),
    IntToStr(sw.ElapsedMilliseconds), First_Line(out1),
    S_(good3, '换个会话就能列目录', '单独跑也不行'), I_(good3, 0, 2));

  Result := good1 and good3;
  if not Result then
      Err_ := err1 + ' ' + out1;
end;

{ The shape that used to be flaky: an INSERT and a \dt in the same -c text. The
  tool splits that text into chunks and runs each one as its own statement, and
  the listing opens the catalog read only - so any write lock that outlived the
  INSERT showed up here and nowhere else. Kept as a regression case: the demo
  used to route around this shape instead of proving it. }
function Spec_Insert_Then_List(const Dir_: string; out Cells: TCellArray;
  var Raw_, Err_: string): Boolean;
var
  out1, err1, script: string;
  code: Integer;
begin
  Cells := nil;
  Err_ := '';
  script := 'INSERT INTO ' + C_Table + ' VALUES (''epsilon'', ''fifth'');' +
    sLineBreak + 'INSERT INTO ' + C_Table + ' VALUES (''zeta'', ''sixth'');' +
    sLineBreak + '\dt';
  code := Spec_Run(Dir_, script, out1, err1);
  Raw_ := '> (同一次跑:INSERT 之后接 \dt)' + sLineBreak + out1 + err1;
  Result := (code = 0) and (Pos(C_Table, out1) > 0);
  Cell_Add(Cells, '写完立刻 \dt', '同一个 -c 文本:两条 INSERT 接 \dt',
    IntToStr(code), '', First_Line(out1),
    S_(Result, '写锁没有留到元命令', '元命令被本进程的写锁挡住'),
    I_(Result, 0, 2));
  Err_ := err1;
end;
{ ---------------------------------------------------------------------------
  Self test: the pages, plus the parts of the command line contract a page does
  not show (-h, -V, and the unaligned layout).
  --------------------------------------------------------------------------- }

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
  err, out1, err1, raw: string;
  cells: TCellArray;
  code: Integer;

  procedure Check(const Name_, Detail_: string; const Cond_: Boolean);
  begin
    if not Pass_Or_Fail(Cond_, Name_, Detail_) then
        Inc(fails);
  end;

begin
  fails := 0;
  G_Self_Log := TStringList.Create;
  ForceDirectories(Dir_);
  Say('1270 command line tool - self test');
  Say('dir: ' + Dir_);
  Say('');

  Check('a clean table is created', '', Spec_Reset(Dir_, err));
  Check('two rows go in and the catalog lists the table', err,
    Spec_Build(Dir_, cells, raw, err));
  Check('a SELECT comes back as a table', err, Spec_Query(Dir_, cells, raw, err));
  Check('the meta command describes the table', err, Spec_Meta(Dir_, cells, raw, err));
  Check('a wrong table name fails with exit code 1', err, Spec_Fail(Dir_, cells, raw, err));
  Check('a three statement script commits, and \dt works on its own', err,
    Spec_Script(Dir_, cells, raw, err));
  Check('an insert and a listing in one text both succeed', err,
    Spec_Insert_Then_List(Dir_, cells, raw, err));

  code := ZDB2CLI_Main(['-h'], out1, err1);
  Check('-h prints the usage and returns 0', 'code=' + IntToStr(code),
    (code = 0) and (Pos('zdb2', out1) > 0));
  code := ZDB2CLI_Main(['-V'], out1, err1);
  Check('-V prints the version', Trim(out1), (code = 0) and (Pos('0.4', out1) > 0));
  code := ZDB2CLI_Main(['-c'], out1, err1);
  Check('a bare -c is a usage error, not a crash', 'code=' + IntToStr(code),
    code = ZDB2CLI_Exit_Usage);

  code := ZDB2CLI_Main([Dir_, '-A', '-t', '-c',
    'SELECT k, v FROM ' + C_Table + ' ORDER BY k;'], out1, err1);
  Check('the unaligned layout is pipe separated and has no header',
    First_Line(out1), (code = 0) and (Pos('|', out1) > 0) and
    (Pos('alpha', out1) > 0) and (Pos('k|v', out1) = 0));

  code := ZDB2CLI_Main([Dir_, '-c', 'SELECT nope FROM ' + C_Table + ';'], out1, err1);
  Check('a bad column is refused by the engine, not by the tool',
    First_Line(err1), (code = ZDB2CLI_Exit_Failed) and (Trim(err1) <> ''));

  Say('');
  Say(Format('RESULT  %d failure(s)', [fails]));
  TFile.WriteAllText(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
    '_selftest.log', G_Self_Log.Text, TEncoding.UTF8);
  FreeAndNil(G_Self_Log);
  Result := fails;
end;

{ Form ----------------------------------------------------------------------- }

constructor TToolForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
  { CreateNew builds an empty shell: the DFM has to be streamed in by hand, and
    without it every control on the form is nil. }
  if not InitInheritedComponent(Self, TForm) then
      raise Exception.Create('ToolMain.dfm could not be loaded');
end;

procedure TToolForm.FormCreate(Sender: TObject);
begin
  Caption := 'ZDB2 命令行工作台';
  lblTitle.Caption := '命令行没有消失，只是搬进了窗口';
  lblPain.Caption := '同一个目录，平时要开两个终端：一个跑 -c，一个手敲 \d 看结构。';
  lblRule.Caption := '五页各跑一次真正的工具入口：命令文本进去，输出与退出码出来；' +
    '最下面一行是活的提示符。';
  btnBuild.Caption := '① 建表写两行';
  btnQuery.Caption := '② SELECT';
  btnMeta.Caption := '③ \d 看结构';
  btnFail.Caption := '④ 错误与退出码';
  btnScript.Caption := '⑤ 一段脚本';
  lblCmdHint.Caption := '自选命令：';
  btnRun.Caption := '运行';
  edCmd.Text := 'SELECT COUNT(*) AS n FROM kv;';
  FReady := Data_Present;
  lblVerdict.AutoSize := False;
  lblSub.AutoSize := False;
  mmoOut.WordWrap := False;
  sgCells.Cells[0, 0] := '动作';
  sgCells.Cells[1, 0] := '命令';
  sgCells.Cells[2, 0] := '退出码';
  sgCells.Cells[3, 0] := '毫秒';
  sgCells.Cells[4, 0] := '输出首行';
  sgCells.Cells[5, 0] := '结论';
  Show_Result('命令行没有消失，只是搬进了窗口',
    '「① 建表写两行」先看一次真实的 -c 跑完是什么样。', 0, nil, '');
  FormResize(nil);
  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

procedure TToolForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Action := caFree;
  if FSess <> nil then
      FreeAndNil(FSess);
  Application.Terminate;
end;

{ A TLabel is auto sized by default and the DFM loader applies that before any
  code runs, so every label that wraps has to be given its width back by hand. }
procedure TToolForm.Layout_Card(const Wide_: Boolean);
begin
  if Wide_ then
    begin
      pnlCard.Align := alRight;
      pnlCard.Width := 400;
      lblVerdict.SetBounds(18, 14, pnlCard.ClientWidth - 36, 84);
      lblSub.SetBounds(18, 102, pnlCard.ClientWidth - 36, 56);
      mmoOut.SetBounds(16, 168, pnlCard.ClientWidth - 32, pnlCard.ClientHeight - 182);
    end
  else
    begin
      pnlCard.Align := alBottom;
      pnlCard.Height := 210;
      lblVerdict.SetBounds(18, 10, 420, 48);
      lblSub.SetBounds(18, 62, 420, 134);
      mmoOut.SetBounds(452, 10, pnlCard.ClientWidth - 472, pnlCard.ClientHeight - 20);
    end;
end;
{ The copy under the title is one line on a wide window and two on a narrow one;
  a label kept at one line height would clip the sentence instead of reflowing. }
procedure TToolForm.Layout_Top(const Wide_: Boolean);
begin
  if Wide_ then
    begin
      lblPain.WordWrap := False;
      lblPain.SetBounds(16, 48, ClientWidth - 32, 24);
      lblRule.WordWrap := False;
      lblRule.SetBounds(16, 80, ClientWidth - 32, 22);
      pnlTop.Height := 112;
    end
  else
    begin
      lblPain.WordWrap := True;
      lblPain.SetBounds(16, 44, ClientWidth - 32, 46);
      lblRule.WordWrap := True;
      lblRule.SetBounds(16, 96, ClientWidth - 32, 46);
      pnlTop.Height := 150;
    end;
end;
procedure TToolForm.FormResize(Sender: TObject);
const
  Pref: array[0..4] of Integer = (120, 340, 66, 60, 240);
  Mini: array[0..4] of Integer = (100, 240, 56, 50, 180);
var
  w: array[0..4] of Integer;
  pref_sum, avail, budget, i, sum, rest: Integer;
  btns: array[0..4] of TButton;
  bw, state2: Integer;
begin
  { Two layouts. Wide: the card is a right rail. Narrow: it becomes a band
    under the grid, because a 380 pixel rail next to a 600 pixel grid leaves
    nothing for six columns. }
  if ClientWidth < 1150 then
      state2 := 2
  else
      state2 := 1;
  if state2 <> FWide_State then
    begin
      FWide_State := state2;
      Layout_Card(state2 = 1);
      Layout_Top(state2 = 1);
    end;
  if (sgCells = nil) or (sgCells.ColCount < 6) then
      exit;
  { The five buttons share the row: fixed widths from the DFM do not fit the
    narrowest legal window. }
  btns[0] := btnBuild;
  btns[1] := btnQuery;
  btns[2] := btnMeta;
  btns[3] := btnFail;
  btns[4] := btnScript;
  bw := (pnlButtons.ClientWidth - 56) div 5;
  for i := 0 to 4 do
    begin
      btns[i].Left := 12 + i * (bw + 8);
      btns[i].Width := bw;
    end;
  btnRun.Left := pnlCmd.ClientWidth - btnRun.Width - 16;
  edCmd.Width := btnRun.Left - edCmd.Left - 8;

  pref_sum := 0;
  for i := 0 to 4 do
      Inc(pref_sum, Pref[i]);
  avail := sgCells.ClientWidth - 20;
  if avail < 480 then
      avail := 480;
  budget := avail - 200;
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
  rest := avail - sum;
  if rest < 150 then
      rest := 150;
  for i := 0 to 4 do
      sgCells.ColWidths[i] := w[i];
  sgCells.ColWidths[5] := rest;
end;

function TToolForm.Data_Present: Boolean;
var
  out1, err1: string;
begin
  Result := DirectoryExists(FDir) and
    (Spec_Run(FDir, 'SELECT COUNT(*) AS n FROM ' + C_Table + ';', out1, err1) = 0);
end;

function TToolForm.Need_Table: Boolean;
begin
  Result := FReady or Data_Present;
  if not Result then
      Show_Result('还没有表', '先点「① 建表写两行」。', 1, nil, '');
end;

function TToolForm.Session_: TZDB2CLI;
begin
  if FSess = nil then
      FSess := TZDB2CLI.Create(U(FDir));
  Result := FSess;
end;

procedure TToolForm.Fill_Grid(const Cells: TCellArray);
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
        sgCells.Cells[2, i + 1] := Cells[i].Exit;
        sgCells.Cells[3, i + 1] := Cells[i].Ms;
        sgCells.Cells[4, i + 1] := Cells[i].Output;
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

procedure TToolForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
  const Cells: TCellArray; const Raw_: string);
begin
  case Level_ of
    0: begin pnlCard.Color := $00E9F5E8; lblVerdict.Font.Color := C_Green; end;
    1: begin pnlCard.Color := $00E6F0FA; lblVerdict.Font.Color := C_Amber; end;
  else
    begin pnlCard.Color := $00E8E8F7; lblVerdict.Font.Color := C_Red; end;
  end;
  lblVerdict.Caption := Head_;
  lblSub.Caption := Sub_;
  mmoOut.Lines.Text := Raw_;
  Fill_Grid(Cells);
  sbStatus.SimpleText := Format('库目录 %s · 表 %s · 工具版本 %s',
    [C_Data_Dir, C_Table, ZDB2CLI_Version]);
end;

procedure TToolForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  { The grid is a summary; the memo is the transcript. Selecting a row only
    says which row was read, it does not re-run anything. }
  if (ARow <= 0) or FGrid_Busy then
      exit;
  lblSub.Caption := Format('第 %d 条：%s', [ARow, sgCells.Cells[5, ARow]]);
end;

procedure TToolForm.On_Build(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    Refresh;
    if not Spec_Reset(FDir, err) then
      begin
        Show_Result('建表失败', err, 2, nil, '');
        exit;
      end;
    FReady := True;
    if Spec_Build(FDir, cells, raw, err) then
        Show_Result('表建好，两行在里面', '接着点「② SELECT」，看工具怎么排表格。',
          0, cells, raw)
    else
        Show_Result('写入失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TToolForm.On_Query(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  if not Need_Table then
      exit;
  Screen.Cursor := crHourGlass;
  try
    if Spec_Query(FDir, cells, raw, err) then
        Show_Result('SELECT 打印成一张表', '列宽是按数据算的，和终端里一模一样。',
          0, cells, raw)
    else
        Show_Result('查询失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TToolForm.On_Meta(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  if not Need_Table then
      exit;
  Screen.Cursor := crHourGlass;
  try
    if Spec_Meta(FDir, cells, raw, err) then
        Show_Result('结构是从目录里读的', '\d 不经过 SQL：引擎不支持某条语法时它照样能答。',
          0, cells, raw)
    else
        Show_Result('元命令失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TToolForm.On_Fail(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  if not Need_Table then
      exit;
  Screen.Cursor := crHourGlass;
  try
    if Spec_Fail(FDir, cells, raw, err) then
        Show_Result('失败有失败的形状', '输出走一条流，错误走另一条，退出码是给脚本看的。',
          2, cells, raw)
    else
        Show_Result('错误页没有按约定失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TToolForm.On_Script(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  if not Need_Table then
      exit;
  Screen.Cursor := crHourGlass;
  try
    if Spec_Script(FDir, cells, raw, err) then
        Show_Result('一段脚本，一次会话', '语句按分号切开顺序执行；元命令放在单独一次运行里。',
          0, cells, raw)
    else
        Show_Result('脚本没跑完', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TToolForm.On_Run(Sender: TObject);
var
  out1, err1: string;
  line: string;
  quit: Boolean;
  ok: Boolean;
begin
  line := Trim(edCmd.Text);
  if line = '' then
      exit;
  Screen.Cursor := crHourGlass;
  try
    ok := Session_.Exec_Line(U(line), out1, err1, quit);
    if ok then
        mmoOut.Lines.Text := '> ' + line + sLineBreak + out1
    else
        mmoOut.Lines.Text := '> ' + line + sLineBreak + err1;
    lblVerdict.Caption := S_(ok, '这一行跑通了', '这一行没跑通');
    lblSub.Caption := Format('会话在 %s 上；最后一行是工具自己吐出来的。', [C_Data_Dir]);
    if ok then
      begin
        pnlCard.Color := $00E9F5E8;
        lblVerdict.Font.Color := C_Green;
      end
    else
      begin
        pnlCard.Color := $00E8E8F7;
        lblVerdict.Font.Color := C_Red;
      end;
  finally
    Screen.Cursor := crDefault;
  end;
end;

{ Evidence ------------------------------------------------------------------ }

procedure TToolForm.Log_Line(const Dir_, Text_: string);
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

procedure TToolForm.Shot_State(const Dir_, Name_: string);
const
  SRCCOPY = $00CC0020;
var
  bmp: TBitmap;
  png: TPNGImage;
  dc: HDC;
  r: TRect;
  ok: Boolean;
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  Application.ProcessMessages;
  Update;
  Sleep(150);
  bmp := TBitmap.Create;
  try
    Winapi.Windows.GetClientRect(Handle, r);
    bmp.Width := r.Right - r.Left;
    bmp.Height := r.Bottom - r.Top;
    bmp.PixelFormat := pf24bit;
    dc := GetDC(Handle);
    try
      ok := BitBlt(bmp.Canvas.Handle, 0, 0, bmp.Width, bmp.Height, dc, 0, 0, SRCCOPY);
    finally
      ReleaseDC(Handle, dc);
    end;
    if not ok then
        ok := PrintWindow(Handle, bmp.Canvas.Handle, 1);
    png := TPNGImage.Create;
    try
      png.Assign(bmp);
      png.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_' +
        Name_ + '.png');
    finally
      png.Free;
    end;
    Log_Line(Dir_, Format('%s %dx%d via bitblt ok=%s',
      [Name_, bmp.Width, bmp.Height, BoolToStr(ok, True)]));
  finally
    bmp.Free;
  end;
end;

function TToolForm.Verify_Layout: string;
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
    Fit(pnlCmd, ClientWidth, ClientHeight);
    Fit(sgCells, ClientWidth, ClientHeight);
    Fit(pnlCard, ClientWidth, ClientHeight);
    Fit(sbStatus, ClientWidth, ClientHeight);
    Fit(lblVerdict, pnlCard.ClientWidth, pnlCard.ClientHeight);
    Fit(lblSub, pnlCard.ClientWidth, pnlCard.ClientHeight);
    Fit(mmoOut, pnlCard.ClientWidth, pnlCard.ClientHeight);
    if Overlap(sgCells, pnlCard) then
        msgs.Add('COVER sgCells x pnlCard');
    if Overlap(pnlCmd, pnlButtons) then
        msgs.Add('COVER pnlCmd x pnlButtons');
    if (edCmd.Left + edCmd.Width) > (btnRun.Left - 2) then
        msgs.Add(Format('CMD edit %d wide, run button starts at %d',
          [edCmd.Left + edCmd.Width, btnRun.Left]));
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

procedure TToolForm.Capture_Tour(const Dir_: string);
var
  lay: TStringList;
begin
  Show;
  Refresh;
  Application.ProcessMessages;
  Sleep(300);

  btnBuild.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page1_build');

  btnQuery.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page2_query');

  btnMeta.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page3_meta');

  btnFail.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page4_fail');

  btnScript.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page5_script');

  { The live prompt is part of the page, so it is exercised too. }
  edCmd.Text := 'SELECT k FROM kv ORDER BY k;';
  btnRun.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page6_prompt');

  Width := 1000;
  Height := 700;
  Application.ProcessMessages;
  Sleep(250);
  Shot_State(Dir_, 'page7_narrow');

  lay := TStringList.Create;
  try
    lay.Add(Format('%dx%d', [ClientWidth, ClientHeight]));
    lay.Add(Format('verdict %dx%d sub %dx%d at %d,%d',
      [lblVerdict.Width, lblVerdict.Height, lblSub.Width, lblSub.Height,
      lblVerdict.Left, lblVerdict.Top]));
    lay.Add(Verify_Layout);
    lay.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_layout.log', TEncoding.UTF8);
  finally
    lay.Free;
  end;
  Log_Line(Dir_, 'tour done');
end;

end.

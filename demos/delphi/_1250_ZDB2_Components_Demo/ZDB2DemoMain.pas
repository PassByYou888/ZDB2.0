unit ZDB2DemoMain;
{ The interactive demo for the ZDB2 component set.

  It is one form with one tab per capability, and every tab says in its first
  label what it is for and which clicks drive it - the demo is meant to be opened,
  not read.

  The components come from ZDB2Components (lazarus\ZDB2Components.lpk,
  delphi\ZDB2Components.dpk): the dataset tab binds a real TZDB2DataSet to a
  TDBGrid through a TDataSource, exactly as an application would, and the other
  tabs drive the same relational layer through the SQL / tools / script units that
  the package installs alongside it. }

{$DEFINE FPC_DELPHI_MODE}

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Z.Busy, 
  System.SysUtils, System.Classes, System.Variants, System.IOUtils, System.Math,
  System.Diagnostics, System.Types,
  Winapi.Windows, Winapi.Messages, Winapi.ShellAPI,
  { PrintWindow lives in this unit, not in Winapi.Windows. }
  Winapi.WinSpool,
  Vcl.Graphics, Z.Core,
  Z.UnicodeMixedLib,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.ComCtrls,
  Vcl.Grids, Vcl.DBGrids, Vcl.Dialogs, Vcl.Imaging.pngimage, Data.DB,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL, Z.ZDB2.DataSet.Tools, Z.ZDB2.DataSet.Script,
  Z.ZDB2.DataSet.Compact, Z.ZDB2.DataSet.Trans;

const
  { The one user table this demo owns. The SQL text, the dataset and the tools
    calls all name it through this constant, so a rename cannot half-apply. }
  CS_Table = 'customers';

  { Every file this demo writes carries the exe name: the binary sits in a shared
    output folder beside the other demos, so an unprefixed trace.log or page1.png
    would be silently overwritten by whichever demo runs next. }
  CS_File_Prefix = '_1250_ZDB2_Components_Demo';

  { One folder holds every table, export, backup and probe this demo builds, so the
    output folder itself stays clean and a copy of the exe plus this folder runs
    from any location. }
  CS_Data_Folder = '_1250_ZDB2_Components_Demo_data';

  { Point size for the small print drawn by hand (the paint box). The demo runs at
    the default 96 dpi, where 9 pt is the shell's own UI size. }
  CS_Base_Font = 9;

type
  { The interface lives in ZDB2DemoMain.dfm: every control below is streamed from
    it, so the layout stays editable in the IDE and nothing is built by code at
    run time.

    Every object in the .dfm needs a field here, including the page headers and their
    two labels. The streamer learns a child's class from the form field that holds
    it; an object with no field falls back to the runtime class registry, and the
    VCL never registers its controls there, so such an object fails with
    EClassNotFound at start up. Keeping this list in step with the .dfm is the one
    rule that makes a hand edited form load. }
  TZDB2DemoForm = class(TForm)
    Pages: TPageControl;
    TabOverview: TTabSheet;
    pnlOverviewHead: TPanel;
    lblOverviewUse: TLabel;
    lblOverviewPath: TLabel;
    memoOverview: TMemo;
    btnRebuild: TButton;
    btnOpenDir: TButton;
    TabDataset: TTabSheet;
    pnlDatasetHead: TPanel;
    lblDatasetUse: TLabel;
    lblDatasetPath: TLabel;
    btnReload: TButton;
    btnAppend: TButton;
    btnPost: TButton;
    btnCancelEdit: TButton;
    btnDelete: TButton;
    lblRowCount: TLabel;
    gridData: TDBGrid;
    TabSQL: TTabSheet;
    pnlSQLHead: TPanel;
    lblSQLUse: TLabel;
    lblSQLPath: TLabel;
    memoSQL: TMemo;
    btnRunSQL: TButton;
    gridSQL: TStringGrid;
    memoSQLLog: TMemo;
    TabTools: TTabSheet;
    pnlToolsHead: TPanel;
    lblToolsUse: TLabel;
    lblToolsPath: TLabel;
    btnExportCSV: TButton;
    btnImportCSV: TButton;
    btnExportJSON: TButton;
    btnBackup: TButton;
    btnRestore: TButton;
    btnCompact: TButton;
    btnTrans: TButton;
    memoToolsLog: TMemo;
    TabScript: TTabSheet;
    pnlScriptHead: TPanel;
    lblScriptUse: TLabel;
    lblScriptPath: TLabel;
    memoScript: TMemo;
    btnRunScript: TButton;
    memoScriptLog: TMemo;
    TabBench: TTabSheet;
    pnlBenchHead: TPanel;
    lblBenchUse: TLabel;
    lblBenchPath: TLabel;
    btnBenchRun: TButton;
    gridBench: TStringGrid;
    paintBench: TPaintBox;
    memoBenchLog: TMemo;
    TabPower: TTabSheet;
    pnlPowerHead: TPanel;
    lblPowerUse: TLabel;
    lblPowerPath: TLabel;
    btnPowerRun: TButton;
    btnPowerTamper: TButton;
    memoPowerLog: TMemo;
    TabAbout: TTabSheet;
    pnlAboutHead: TPanel;
    lblAboutUse: TLabel;
    lblAboutPath: TLabel;
    memoAbout: TMemo;
    StatusBar: TStatusBar;

    { Handlers named in the .dfm have to be published methods, otherwise the
      streamer cannot resolve them; everything above is the same story. }
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure On_Rebuild_DB(Sender: TObject);
    procedure On_Open_Dir(Sender: TObject);
    procedure On_Reload(Sender: TObject);
    procedure On_Append(Sender: TObject);
    procedure On_Post(Sender: TObject);
    procedure On_Cancel(Sender: TObject);
    procedure On_Delete(Sender: TObject);
    procedure On_SQL_Execute(Sender: TObject);
    procedure On_Export_CSV(Sender: TObject);
    procedure On_Import_CSV(Sender: TObject);
    procedure On_Export_JSON(Sender: TObject);
    procedure On_Backup(Sender: TObject);
    procedure On_Restore(Sender: TObject);
    procedure On_Compact(Sender: TObject);
    procedure On_Trans_Rollback(Sender: TObject);
    procedure On_Run_Script(Sender: TObject);
    procedure On_Bench_Run(Sender: TObject);
    procedure On_Bench_Paint(Sender: TObject);
    procedure On_Power_Run(Sender: TObject);
    procedure On_Power_Tamper(Sender: TObject);
  public
    { The exe starts the form through CreateNew (its own message pump), so the
      .dfm has to be streamed by hand; CreateForm would do it inside the VCL. }
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
  private
    FDir: string;
    FDataSet: TZDB2DataSet;
    FDataSource: TDataSource;
    FSelfTimer: TTimer;
    FBusy: Boolean;

    FBench_Open_Ms: array[0..2] of Integer;
    FBench_Scan_Ms: array[0..2] of Integer;
    FBench_Rows_Per_Sec: array[0..2] of Integer;
    FBench_Rows: array[0..2] of Integer;
    FBench_Ready: Boolean;
    FShots_Dir: string;

    procedure Seed_Texts;
    procedure Apply_Command_Line;
    procedure On_Self_Timer(Sender: TObject);
    procedure On_Shots_Timer(Sender: TObject);
    procedure Run_Self_Test;

    { Scale page: build 1k / 10k / 100k in a temp folder and time the open and a
      full scan of each, so the number on screen is measured, never quoted. }
    function  Bench_Build(const Dir_: string; Rows_: Integer; out Ms_: Integer;
      out Err_: string): Boolean;
    function  Bench_Scan(const Dir_: string; out Rows_, Ms_, Bad_: Integer): Boolean;

    { Power page: a child process writes rows, the parent ends it abruptly, and
      the reopened table is counted; then a truncated copy is opened to show that
      a damaged file reports rather than silently returns an empty table. }
    function  Power_Cut(const Dir_: string; out Msg_: string): Boolean;
    function  Tamper_Copy(const Src_Dir_, Dst_Dir_: string; out Msg_: string): Boolean;

    function  Ensure_DB: Boolean;
    procedure Seed_Rows;
    procedure Open_Dataset;
    procedure Close_Dataset;
    procedure Refresh_Count;

    procedure Log(Memo_: TMemo; const S: string);
    { -shots mode: draw every page into a PNG and quit, so the layout can be
      inspected without a human at the keyboard. }
    procedure Capture_Pages(const Dir_: string);
    procedure Verify_Installed;
    { Returns '' when every visible control fits its parent and no two siblings cover
      each other; otherwise one line per offender. The screen is not a test bench:
      this walks the real bounds. }
    function  Verify_Layout: string;
  end;

{ Child mode of the power page: it opens a database, appends rows forever and
  records how many are on disk, so the parent can end it at a known point. Returns
  the process exit code. Called from the .dpr before the VCL starts, so it must not
  touch a form. }
function Run_Writer_Mode(const Dir_: string): Integer;

var
  ZDB2DemoForm: TZDB2DemoForm;

implementation

{ ZDB2 takes paths as TPascalString. The demo keeps plain string everywhere and
  converts only here, so no encoding decision leaks into the page code. }
function U(const S: string): U_String;
begin
  Result := U_String(S);
end;

{ The window and every widget in it come from this resource; nothing visible is
  created by code. }
{$R *.dfm}

{ The two things a demo must never do by code are the window and its widgets.
  Everything visible is streamed from ZDB2DemoMain.dfm; what is created here is
  the dataset and its datasource, which are plumbing and invisible. }
{ --------------------------------------------------------------- diagnostics }


procedure Append_Text(const File_Name, S: string); forward;

{ One spelling for pass and fail, so a log line and a grid cell cannot disagree. }
function OK_Text(Ok_: Boolean): string;
begin
  if Ok_ then
      Result := 'OK'
  else
      Result := 'FAIL';
end;

{ Breadcrumb trail for the unattended runs. When a headless self test hangs there
  is no window to look at, so every stage writes a timestamped line to trace.log
  next to the exe; a normal interactive run never reads it. }
procedure Trace(const S: string);
begin
  { Diagnostics must never be the reason a run fails: a locked or full disk would
    otherwise turn a breadcrumb into an exception at the worst possible place. }
  try
    Append_Text(IncludeTrailingPathDelimiter(ExtractFilePath(Application.ExeName)) +
      CS_File_Prefix + '_trace.log',
      FormatDateTime('hh:nn:ss.zzz', Now) + ' ' + S);
  except
  end;
end;

constructor TZDB2DemoForm.CreateNew(AOwner: TComponent; Dummy: Integer = 0);
begin
  inherited CreateNew(AOwner, Dummy);
  { Streaming the .dfm here keeps one description of the window: the designer and
    the exe read the same file. Without this the form would come up empty. }
  if not InitInheritedComponent(Self, TForm) then
      raise Exception.Create('ZDB2DemoMain.dfm could not be loaded');
  FormCreate(Self);
end;

procedure TZDB2DemoForm.FormCreate(Sender: TObject);
begin
  { The streamer also fires OnCreate when the .dfm is read, so this handler can run
    twice on one instance; the dataset is built once and the second pass returns. }
  if FDataSet <> nil then
      Exit;

  { Relative to the exe, never absolute: the folder is created beside the binary so
    the demo runs the same from the output folder, from a copy on a desktop or from
    a network share. }
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(Application.ExeName)) + CS_Data_Folder;

  FDataSet := TZDB2DataSet.Create(Self);
  FDataSet.Name := 'ZDB2DataSet1';
  FDataSource := TDataSource.Create(Self);
  FDataSource.Name := 'DataSource1';
  FDataSource.DataSet := FDataSet;
  gridData.DataSource := FDataSource;
  gridData.Options := gridData.Options + [dgEditing, dgTabs, dgRowSelect, dgAlwaysShowEditor];

  Seed_Texts;

  if not Ensure_DB then
    begin
      { Ensure_DB already wrote the reason; do not throw it away with a generic line. }
      if StatusBar.SimpleText = '' then
          StatusBar.SimpleText := '示例库初始化失败：' + FDir;
    end
  else
      Verify_Installed;
  { Until the first Execute the result grid has one fixed row and nothing else, and
    that lone cell reads as a drawing bug. A two-cell hint says what to do. }
  gridSQL.RowCount := 2;
  gridSQL.ColCount := 1;
  gridSQL.Cells[0, 0] := '查询结果';
  gridSQL.Cells[0, 1] := '点「执行」后结果显示在这里';
  gridSQL.ColWidths[0] := 260;
  gridSQL.Selection := TGridRect(Rect(-1, -1, -1, -1));

  { Page 6 otherwise opens as an empty 4x4 box with one lit cell. Set the final
    column widths now and leave a hint row so it reads as a table immediately. }
  { Column widths total less than the client width, or the grid grows a horizontal
    scrollbar that eats a row and draws a stray arrow. }
  gridBench.ColWidths[0] := 130;
  gridBench.ColWidths[1] := 100;
  gridBench.ColWidths[2] := 100;
  gridBench.ColWidths[3] := 190;
  gridBench.RowCount := 4;
  gridBench.Cells[0, 1] := '点上方按钮';
  gridBench.Cells[1, 1] := '-';
  gridBench.Cells[2, 1] := '-';
  gridBench.Cells[3, 1] := '-';

  gridBench.Selection := TGridRect(Rect(-1, -1, -1, -1));

  { Page 7 is one tall log memo; an empty page tells the reader nothing. }
  memoPowerLog.Lines.Clear;
  memoPowerLog.Lines.Add('还没有跑过断电演示。');
  memoPowerLog.Lines.Add('点上面  ① 写入中突然断电  —— 子进程写到一半被结束，这里记下逐行校验结果。');
  memoPowerLog.Lines.Add('点上面  ② 截断一个副本    —— 把库文件尾部砍掉，看它报错还是自愈。');

  Apply_Command_Line;
  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

procedure TZDB2DemoForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Close_Dataset;
  Action := caFree;
  { The pump lives in the project file, so the window has to end it from here. }
  Application.Terminate;
end;


{ The text inside the boxes is content, not layout: it is put here so the .dfm
  stays a description of the window and nothing else. }
procedure TZDB2DemoForm.Seed_Texts;
begin
  memoOverview.Lines.Clear;
  memoOverview.Lines.Add('ZDB2 关系层（第 5 层 Lite 之上的唯一入口）已经全部可用，本演示逐页验证：');
  memoOverview.Lines.Add('');
  memoOverview.Lines.Add('  1 总览          —— 架构与当前状态');
  memoOverview.Lines.Add('  2 数据集        —— TZDB2DataSet 绑 TDBGrid，标准 TDataSet 读写');
  memoOverview.Lines.Add('  3 SQL 控制台    —— 基于 Z.Parsing 的 SQL 前端');
  memoOverview.Lines.Add('  4 工具链        —— CSV / JSON / 备份 / 还原 / 压缩 / 事务');
  memoOverview.Lines.Add('  5 脚本引擎      —— 维护脚本（SQL 与指令混排）');
  memoOverview.Lines.Add('  6 规模与吞吐    —— 1k / 10k / 100k 三档实测');
  memoOverview.Lines.Add('  7 断电与自愈    —— 写入中被结束的进程，重开后逐行校验');
  memoOverview.Lines.Add('  8 关于          —— 控件包位置与安装方式');
  memoOverview.Lines.Add('');
  memoOverview.Lines.Add('五层结构（关系层只允许调用第 5 层）：');
  memoOverview.Lines.Add('  1 Z.UnicodeMixedLib / Z.MemoryStream   IO');
  memoOverview.Lines.Add('  2 Z.ZDB2.pas -> TZDB2_Core_Space        块存储');
  memoOverview.Lines.Add('  3 Z.ZDB2.Thread.Queue.pas              队列');
  memoOverview.Lines.Add('  4 Z.ZDB2.Thread.pas                    线程');
  memoOverview.Lines.Add('  5 Z.ZDB2.Thread.LiteData.pas           Lite 应用层');
  memoOverview.Lines.Add('  -- 以上为引擎；以下为本演示所在的关系层 --');
  memoOverview.Lines.Add('  Types / Row / Table / Dataset / Index / SQL / Compact / Trans / Tools / Script');
  memoOverview.Lines.Add('');
  memoOverview.Lines.Add('示例库目录：' + FDir);

  memoSQL.Lines.Clear;
  memoSQL.Lines.Add('SELECT * FROM customers ORDER BY amount DESC LIMIT 5');

  memoScript.Lines.Clear;
  memoScript.Lines.Add('-- 维护脚本：SQL 语句与维护指令可以混在一条脚本里，逐步返回结果。');
  memoScript.Lines.Add('-- 注意字符串规则是 C 规则：反斜杠要写两次，或者路径直接用正斜杠。');
  memoScript.Lines.Add('-- 写 ''out\nightly.bak'' 会被当成换行，路径立刻断开、备份建不出文件。');
  memoScript.Lines.Add('ECHO ''nightly start'';');
  memoScript.Lines.Add('BACKUP TO ''out/nightly.bak'';');
  memoScript.Lines.Add('ECHO ''phase 1 ok'';');
  memoScript.Lines.Add('ECHO ''nightly done'';');

  memoAbout.Lines.Clear;
  memoAbout.Lines.Add('控件包（可直接在 IDE 里安装）：');
  memoAbout.Lines.Add('  Lazarus : ObjectData\ZDB2Components\lazarus\ZDB2Components.lpk');
  memoAbout.Lines.Add('            打开 lpk -> 工具栏“安装” -> 重建 IDE 后，控件面板出现 ZDB2 页。');
  memoAbout.Lines.Add('  Delphi  : ObjectData\ZDB2Components\delphi\ZDB2Components.dpk（含 .dproj）');
  memoAbout.Lines.Add('            打开 dpk -> Install -> 组件面板出现 ZDB2 页。');
  memoAbout.Lines.Add('');
  memoAbout.Lines.Add('图标资源：icons\TZDB2DATASET.bmp（24bpp），由 Build-Icons.ps1 生成 .lrs 与 .dcr。');
  memoAbout.Lines.Add('一次性构建两个包：pwsh ObjectData\ZDB2Components\Build-Package.ps1');
  memoAbout.Lines.Add('完整说明见 ObjectData\ZDB2Components\README.md。');
  memoAbout.Lines.Add('');
  memoAbout.Lines.Add('写脚本时注意转义：脚本词法是 C 风格，路径里的反斜杠要写两遍；');
  memoAbout.Lines.Add('写单个反斜杠加 n 会被当成换行，整个 Run 会抛异常。');
  memoAbout.Lines.Add('');
  memoAbout.Lines.Add('本演示用到的关系层单元：');
  memoAbout.Lines.Add('  Z.ZDB2.DataSet.Types / Row / Table / Dataset / SQL / Tools / Script / Compact / Trans');
  memoAbout.Lines.Add('');
  memoAbout.Lines.Add('示例库：' + FDir);

  { Column widths are a property of the grid the user resizes, so they live in the
    .dfm; only the headings, which are data, are set here. }
  gridBench.Cells[0, 0] := '规模';
  gridBench.Cells[1, 0] := '建表 ms';
  gridBench.Cells[2, 0] := '扫描 ms';
  gridBench.Cells[3, 0] := '行/秒';
end;
{ ------------------------------------------------------------------- database }

function TZDB2DemoForm.Ensure_DB: Boolean;
var
  cat: TZDB2Catalog;
  info: TZDB2TableInfo;
  err: string;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  found: Boolean;
begin
  Result := False;
  if not DirectoryExists(FDir) then
      ForceDirectories(FDir);

  found := False;
  cat := TZDB2Catalog.Create(U(FDir));
  try
    if cat.Open(err) then
        found := cat.Find(CS_Table, info, err);
    cat.Close;
  finally
    FreeAndNil(cat);
  end;

  if not found then
    begin
      sess := TZDB2SQLSession.Create(U(FDir));
      try
        if not sess.Open(err) then
          begin
            StatusBar.SimpleText := 'SQL 会话打不开：' + err;
            exit;
          end;
        if not sess.Execute('CREATE TABLE ' + CS_Table +
          ' (id BIGINT, name STRING, city STRING, amount DOUBLE, joined DATETIME, note TEXT)',
          res) then
          begin
            StatusBar.SimpleText := '建表失败：' + res.Message;
            exit;
          end;
      finally
        FreeAndNil(sess);
      end;
    end;

  Open_Dataset;
  if not FDataSet.Active then
      exit;
  if FDataSet.IsEmpty then
      Seed_Rows;
  Refresh_Count;
  Result := True;
end;

procedure TZDB2DemoForm.Seed_Rows;
const
  Names: array[0..11] of string = ('Ada', 'Grace', 'Linus', 'Ken', 'Barbara',
    'Donald', 'Margaret', 'Edsger', 'Alan', 'Radia', 'Vint', 'Frances');
  Cities: array[0..5] of string = ('Chengdu', 'Shanghai', 'Beijing', 'Shenzhen',
    'Hangzhou', 'Wuhan');
var
  i: Integer;
begin
  FDataSet.DisableControls;
  try
    for i := 0 to 11 do
      begin
        FDataSet.Append;
        FDataSet.FieldByName('id').AsLargeInt := 1000 + i;
        FDataSet.FieldByName('name').AsString := Names[i];
        FDataSet.FieldByName('city').AsString := Cities[i mod 6];
        FDataSet.FieldByName('amount').AsFloat := 1000 + i * 137.25;
        FDataSet.FieldByName('joined').AsDateTime := Now - i;
        FDataSet.Post;
      end;
  finally
    FDataSet.EnableControls;
  end;
end;

procedure TZDB2DemoForm.Open_Dataset;
begin
  Close_Dataset;
  try
    FDataSet.Open_Table(U(FDir), CS_Table);
  except
    on E: Exception do
      begin
        StatusBar.SimpleText := '打开失败：' + E.Message;
        exit;
      end;
  end;
  if FDataSet.Active then
      StatusBar.SimpleText := '示例库：' + FDir;
end;

procedure TZDB2DemoForm.Close_Dataset;
begin
  if Assigned(FDataSet) and FDataSet.Active then
      FDataSet.Close;
end;

procedure TZDB2DemoForm.Refresh_Count;
begin
  if not Assigned(lblRowCount) then
      exit;
  if FDataSet.Active then
      lblRowCount.Caption := Format('活动行数 %d ／ 当前记录 %d ／ 字段 %d 个',
        [FDataSet.Live_Row_Count, FDataSet.RecNo, FDataSet.FieldCount])
  else
      lblRowCount.Caption := '数据集未打开';
end;

{ -------------------------------------------------------------------- actions }

procedure TZDB2DemoForm.On_Rebuild_DB(Sender: TObject);
begin
  if FBusy then exit;
  FBusy := True;
  try
    Close_Dataset;
    if DirectoryExists(FDir) then
      begin
        { Only the demo's own sub folder is removed, and only on an explicit click. }
        TDirectory.Delete(FDir, True);
      end;
    if Ensure_DB then
        StatusBar.SimpleText := '已重建示例库：' + FDir
    else
        StatusBar.SimpleText := '重建失败';
  finally
    FBusy := False;
  end;
end;

procedure TZDB2DemoForm.On_Open_Dir(Sender: TObject);
begin
  if DirectoryExists(FDir) then
      ShellExecute(0, 'open', PChar(FDir), nil, nil, SW_SHOWNORMAL);
end;

procedure TZDB2DemoForm.On_Reload(Sender: TObject);
begin
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Append(Sender: TObject);
begin
  if not FDataSet.Active then exit;
  FDataSet.Append;
  { An all-empty row reads as a failure, so two columns are pre-filled: the row
    appears in the grid as something a reader can edit, not as a blank slot. }
  FDataSet.FieldByName('name').AsString := '新客户';
  FDataSet.FieldByName('city').AsString := 'Chengdu';
  FDataSet.FieldByName('amount').AsFloat := 0;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Post(Sender: TObject);
begin
  if not FDataSet.Active then exit;
  try
    FDataSet.Post;
    Refresh_Count;
  except
    on E: Exception do
        StatusBar.SimpleText := '提交失败：' + E.Message;
  end;
end;

procedure TZDB2DemoForm.On_Cancel(Sender: TObject);
begin
  if not FDataSet.Active then exit;
  FDataSet.Cancel;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Delete(Sender: TObject);
begin
  if not FDataSet.Active then exit;
  FDataSet.Delete;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_SQL_Execute(Sender: TObject);
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  err: string;
  i, j, w: Integer;
  { GetTickCount is a Cardinal; keeping the snapshot signed made the subtraction
    mix types and the compiler widen both. Same clock, one type. }
  t0: Cardinal;
  v: Variant;
begin
  if FBusy then exit;
  FBusy := True;
  Close_Dataset;
  sess := TZDB2SQLSession.Create(U(FDir));
  try
    if not sess.Open(err) then
      begin
        Log(memoSQLLog, '会话打不开：' + err);
        exit;
      end;
    t0 := GetTickCount;
    if sess.Execute(memoSQL.Lines.Text, res) then
      begin
        Log(memoSQLLog, Format('OK %d ms · 影响 %d 行 · %s',
          [GetTickCount - t0, res.Affected, res.Message]));
        gridSQL.RowCount := Length(res.Rows) + 1;
        gridSQL.ColCount := Max(1, Length(res.Columns));
        for j := 0 to Length(res.Columns) - 1 do
            gridSQL.Cells[j, 0] := res.Columns[j];
        for i := 0 to Length(res.Rows) - 1 do
          for j := 0 to High(res.Rows[i]) do
            if j < gridSQL.ColCount then
              begin
                { A datetime column is stored as a float; VarToStr alone would show
                  46348.48 instead of a date, which reads as a broken column. }
                v := res.Rows[i][j];
                if VarType(v) = varDate then
                    gridSQL.Cells[j, i + 1] := FormatDateTime('yyyy-mm-dd', v)
                else
                    gridSQL.Cells[j, i + 1] := VarToStr(v);
              end;
        { Width each column to its widest visible cell: the default 64 px cuts
          "Shenzhen" and "2509.75" in half and overlaps the next column. }
        for j := 0 to gridSQL.ColCount - 1 do
          begin
            w := gridSQL.Canvas.TextWidth(gridSQL.Cells[j, 0]) + 18;
            for i := 0 to Min(Length(res.Rows), 60) - 1 do
              if j <= High(res.Rows[i]) then
                  w := Max(w, gridSQL.Canvas.TextWidth(VarToStr(res.Rows[i][j])) + 18);
            gridSQL.ColWidths[j] := Min(w, 240);
          end;
        { No cell is selected on purpose: with goRowSelect a selected fixed row is
          painted a second time at the top of the data area. }
        gridSQL.Selection := TGridRect(Rect(-1, -1, -1, -1));


      end
    else
      begin
        Log(memoSQLLog, 'FAIL ' + res.Message);
        gridSQL.RowCount := 1;
      end;
  finally
    FreeAndNil(sess);
    FBusy := False;
  end;
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Export_CSV(Sender: TObject);
var
  rows: Integer;
  err: string;
  file_: string;
begin
  Close_Dataset;
  ForceDirectories(FDir + '\out');
  file_ := FDir + '\out\customers.csv';
  if ZDB2Export_CSV(U(FDir), CS_Table, U(file_), rows, err) then
      Log(memoToolsLog, Format('CSV 导出 %d 行 → %s', [rows, file_]))
  else
      Log(memoToolsLog, 'CSV 导出失败：' + err);
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Import_CSV(Sender: TObject);
var
  rows: Integer;
  err: string;
  file_, target: string;
  cat: TZDB2Catalog;
  info: TZDB2TableInfo;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  found: Boolean;
begin
  Close_Dataset;
  file_ := FDir + '\out\customers.csv';
  { Into a second table, not back into customers: a round trip that appends duplicate
    ids to the very table being demonstrated would make the row count a moving
    target in every later step. }
  target := 'customers_csv';
  if not FileExists(file_) then
      Log(memoToolsLog, '先点“导出 CSV”，再点导入：' + file_)
  else
    begin
      found := False;
      cat := TZDB2Catalog.Create(U(FDir));
      try
        if cat.Open(err) then
            { The catalog and the CSV loader both take a RawByteString name; the
              cast says out loud that this one is plain ASCII and loses nothing. }
            found := cat.Find(RawByteString(target), info, err);
        cat.Close;
      finally
        FreeAndNil(cat);
      end;
      if not found then
        begin
          sess := TZDB2SQLSession.Create(U(FDir));
          try
            if sess.Open(err) then
                sess.Execute('CREATE TABLE ' + target +
                  ' (id BIGINT, name STRING, city STRING, amount DOUBLE, joined DATETIME, note TEXT)',
                  res)
            else
                Log(memoToolsLog, 'CSV 导入建表失败：' + err);
          finally
            FreeAndNil(sess);
          end;
        end;
      if ZDB2Import_CSV(U(FDir), RawByteString(target), U(file_), rows, err) then
          Log(memoToolsLog, Format('CSV 导入 %d 行 → 表 %s（customers 不受影响）', [rows, target]))
      else
          Log(memoToolsLog, 'CSV 导入失败：' + err);
    end;
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Export_JSON(Sender: TObject);
var
  rows: Integer;
  err: string;
begin
  Close_Dataset;
  ForceDirectories(FDir + '\out');
  if ZDB2Export_JSON(U(FDir), CS_Table, U(FDir + '\out\customers.json'), rows, err) then
      Log(memoToolsLog, Format('JSON 导出 %d 行 → %s', [rows, FDir + '\out\customers.json']))
  else
      Log(memoToolsLog, 'JSON 导出失败：' + err);
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Backup(Sender: TObject);
var
  files: Integer;
  bytes: Int64;
  err: string;
begin
  Close_Dataset;
  ForceDirectories(FDir + '\out');
  if ZDB2Backup_Catalog(U(FDir), U(FDir + '\out\full.bak'), files, bytes, err) then
      Log(memoToolsLog, Format('备份 %d 个文件 / %d 字节 → %s',
        [files, bytes, FDir + '\out\full.bak']))
  else
      Log(memoToolsLog, '备份失败：' + err);
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Restore(Sender: TObject);
var
  files: Integer;
  err: string;
  target: string;
begin
  Close_Dataset;
  target := FDir + '\restored';
  if DirectoryExists(target) then
      TDirectory.Delete(target, True);
  if not FileExists(FDir + '\out\full.bak') then
      Log(memoToolsLog, '先点“整库备份”生成 full.bak')
  else if ZDB2Restore_Catalog(U(FDir + '\out\full.bak'), U(target), files, err) then
      Log(memoToolsLog, Format('还原 %d 个文件 → %s', [files, target]))
  else
      Log(memoToolsLog, '还原失败：' + err);
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Compact(Sender: TObject);
var
  tables: Integer;
  err: string;
begin
  Close_Dataset;
  if ZDB2Compact_Catalog(U(FDir), tables, err) then
      Log(memoToolsLog, Format('压缩重建完成，%d 张表', [tables]))
  else
      Log(memoToolsLog, '压缩失败：' + err);
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Trans_Rollback(Sender: TObject);
var
  trans: TZDB2Trans;
  err: string;
  rid: Int64;
  vals: TZDB2ValueArray;
begin
  Close_Dataset;
  trans := TZDB2Trans.Create(U(FDir));
  try
    if not trans.Open(err) then
      begin
        Log(memoToolsLog, '事务打开失败：' + err);
        exit;
      end;
    if not trans.Begin_Trans(err) then
      begin
        Log(memoToolsLog, '开启事务失败：' + err);
        exit;
      end;
    SetLength(vals, 6);
    vals[0] := 9999;
    vals[1] := 'Rollback_Probe';
    vals[2] := 'Nowhere';
    vals[3] := 1.0;
    vals[4] := Null;
    vals[5] := Null;
    if trans.Insert(CS_Table, vals, rid, err) then
        Log(memoToolsLog, Format('事务内插入 RowID=%d（此时表里真的多了一行）', [rid]))
    else
        Log(memoToolsLog, '事务内插入失败：' + err);
    if trans.Rollback(err) then
        Log(memoToolsLog, '已回滚：刚才那一行被撤销，日志见“活动行数”不变')
    else
        Log(memoToolsLog, '回滚失败：' + err);
    trans.Close;
  finally
    FreeAndNil(trans);
  end;
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Run_Script(Sender: TObject);
var
  scr: TZDB2Script;
  i: Integer;
begin
  Close_Dataset;
  ForceDirectories(FDir + '\out');
  Trace('script: create');
  scr := TZDB2Script.Create(U(FDir));
  Trace('script: created');
  try
    Trace('script: run');
    if scr.Run(memoScript.Lines.Text) then
        Log(memoScriptLog, '脚本整体成功')
    else
        Log(memoScriptLog, '脚本中止：' + scr.Error_Text);
    Trace('script: run returned');
    for i := 0 to Length(scr.Steps) - 1 do
        Log(memoScriptLog, Format('  第 %d 行 [%s] %s → %s',
          [scr.Steps[i].Line, scr.Steps[i].Command,
            OK_Text(scr.Steps[i].Ok), scr.Steps[i].Message]));
  finally
    FreeAndNil(scr);
  end;
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.Verify_Installed;
begin
  { Called once at startup: a design-time package registers its classes, so the
    registry answers whether this process was started by an IDE that has the
    package installed. Either way the component works, so this only decides what
    the status bar says. }
  if GetClass('TZDB2DataSet') <> nil then
      StatusBar.SimpleText := '组件已注册（控件包已安装）：' + FDir
  else
      StatusBar.SimpleText := '组件运行期可用，设计期包未安装（见“关于”页）：' + FDir;
end;

{ Walks the live window and reports what a screenshot only hints at: a control that
  does not fit its parent, and two siblings that cover each other. Both are layout
  bugs that compile cleanly and still make the demo unusable, and both are hidden in
  the .dfm because the designer shows one page at one size at a time.

  Aligned children are exempt from the overlap pass - alTop and alClient children
  share edges because that is what the alignment means - but they still take the fit
  pass, since an aligned child wider than its parent clips text just the same. }
function TZDB2DemoForm.Verify_Layout: string;

  { One pixel of slack: sharing a border line covers nothing, and rounding at a non
    standard window size does the same. }
  function Covered(const A, B: TRect): Boolean;
  var
    r: TRect;
  begin
    Result := IntersectRect(r, A, B) and (r.Right - r.Left > 1) and
      (r.Bottom - r.Top > 1);
  end;

  procedure Walk(P: TWinControl; const Path_: string);
  var
    i, j, pc, ph: Integer;
    c, d: TControl;
    ra: TRect;
  begin
    pc := P.ClientWidth;
    ph := P.ClientHeight;
    for i := 0 to P.ControlCount - 1 do
      begin
        c := P.Controls[i];
        ra := c.BoundsRect;
        { A tab sheet of an inactive page is still sized by the page control, so the
          geometry of every page is checked, not only the one on screen. }
        if (ra.Left < 0) or (ra.Top < 0) or (ra.Right > pc) or (ra.Bottom > ph) then
            Result := Result + sLineBreak + 'OUT ' + Path_ + c.Name + ' ' +
              IntToStr(c.Left) + ',' + IntToStr(c.Top) + ' ' +
              IntToStr(c.Width) + 'x' + IntToStr(c.Height) + ' in ' +
              IntToStr(pc) + 'x' + IntToStr(ph);
        if c is TWinControl then
            Walk(TWinControl(c), Path_ + c.Name + '/');
      end;
    for i := 0 to P.ControlCount - 2 do
      begin
        c := P.Controls[i];
        if c.Align <> alNone then
            Continue;
        for j := i + 1 to P.ControlCount - 1 do
          begin
            d := P.Controls[j];
            if d.Align <> alNone then
                Continue;
            if Covered(c.BoundsRect, d.BoundsRect) then
                Result := Result + sLineBreak + 'COVER ' + Path_ + c.Name + ' / ' +
                  d.Name;
          end;
      end;
  end;

begin
  Result := '';
  Walk(Self, Name + '/');
  { The status bar prints one line in the form font. A bar shorter than that line
    clips the descenders at the window edge, which is exactly the kind of defect a
    screenshot shows as a cut glyph and no amount of clicking fixes. }
  if StatusBar.Height < (-StatusBar.Font.Height) + 6 then
      Result := Result + sLineBreak + 'STATUSBAR height=' + IntToStr(StatusBar.Height) +
        ' font=' + IntToStr(StatusBar.Font.Height);
end;

procedure TZDB2DemoForm.Log(Memo_: TMemo; const S: string);
begin  Memo_.Lines.Add(S);
  { Keep the newest line in view. A log the user has to scroll by hand during a
    demo is a log nobody reads. }
  SendMessage(Memo_.Handle, EM_LINESCROLL, 0, Memo_.Lines.Count);
end;

{ Optional switches; the demo also runs with none of them.
    -tab N      open page N (1 based, the same N the page captions show)
    -size WxH   start with this window size, in pixels
    -selftest   run the built in checks into <exe>_selftest.log and exit
    -shots DIR  render every page to a PNG in DIR and exit
  An unknown switch is ignored on purpose: a typo must not stop a demo. }
procedure TZDB2DemoForm.Apply_Command_Line;
var
  i, n, p_, w_, h_: Integer;
  s_: string;
begin
  for i := 1 to ParamCount do
    if SameText(ParamStr(i), '-tab') and (i < ParamCount) then
      begin
        n := StrToIntDef(ParamStr(i + 1), 1);
        if (n >= 1) and (n <= Pages.PageCount) then
            Pages.ActivePageIndex := n - 1;
      end
    else if SameText(ParamStr(i), '-size') and (i < ParamCount) then
      begin
        { With -shots this is how the anchors are proved: every page is captured at
          a size the designer never used, so a control that does not follow the
          window shows up as a gap or an overlap instead of passing unnoticed. }
        s_ := ParamStr(i + 1);
        p_ := Pos('x', LowerCase(s_));
        if p_ > 0 then
          begin
            w_ := StrToIntDef(Copy(s_, 1, p_ - 1), 0);
            h_ := StrToIntDef(Copy(s_, p_ + 1, MaxInt), 0);
            if (w_ >= 640) and (h_ >= 480) then
              begin
                Width := w_;
                Height := h_;
              end;
          end;
      end
    else if SameText(ParamStr(i), '-selftest') then
      begin
        { A timer, not a direct call: the checks run after the window has painted,
          so they exercise the same code paths a click would. }
        FSelfTimer := TTimer.Create(Self);
        FSelfTimer.Interval := 300;
        FSelfTimer.OnTimer := On_Self_Timer;
      end
    else if SameText(ParamStr(i), '-shots') and (i < ParamCount) then
      begin
        { Same trick as -selftest: the capture must wait for the window to paint, and
          inside FormCreate nothing has been shown yet. }
        FShots_Dir := ParamStr(i + 1);
        FSelfTimer := TTimer.Create(Self);
        FSelfTimer.Interval := 800;
        FSelfTimer.OnTimer := On_Shots_Timer;
      end;
end;

{ Renders the window once per page. PrintWindow is used instead of a screen grab
  because the demo may be covered by the console that started it, and a screenshot
  of another window's pixels would show the wrong thing. }
procedure TZDB2DemoForm.Capture_Pages(const Dir_: string);
var
  i: Integer;
  report: string;
  bmp, out_img: TBitmap;
  png: TPNGImage;
begin
  ForceDirectories(Dir_);
  bmp := TBitmap.Create;
  out_img := TBitmap.Create;
  png := TPNGImage.Create;
  try
    for i := 0 to Pages.PageCount - 1 do
      begin
        Pages.ActivePageIndex := i;
        { Two pumps around the sleep: one to react to the page change, one to let
          the deferred paint land before the pixels are taken. }
        Application.ProcessMessages;
        Sleep(150);
        Application.ProcessMessages;
        bmp.SetSize(ClientWidth, ClientHeight);
        { A 32 bit grab keeps the alpha channel, and an alpha of zero makes the PNG
          several megabytes of noise; the copy below drops it. }
        bmp.PixelFormat := pf32bit;
        bmp.Canvas.Lock;
        try
          PrintWindow(Handle, bmp.Canvas.Handle, 1 { PW_CLIENTONLY });
        finally
          bmp.Canvas.Unlock;
        end;
        out_img.PixelFormat := pf24bit;
        out_img.SetSize(ClientWidth, ClientHeight);
        out_img.Canvas.Draw(0, 0, bmp);
        { Through TPNGImage, not TBitmap.SaveToFile: the bitmap filter only knows BMP
          and would happily write one under a .png name. }
        png.Assign(out_img);
        png.SaveToFile(IncludeTrailingPathDelimiter(Dir_) +
          Format(CS_File_Prefix + '_page%d.png', [i + 1]));
      end;
  finally
    png.Free;
    bmp.Free;
    out_img.Free;
  end;
  { The layout verdict for the size this run used goes next to the pictures: the
    screenshots show what the eye can catch at one size, this line catches the rest
    at every size the caller asks for. }
  Report := Verify_Layout;
  if Report = '' then
      Report := 'OK';
  TFile.WriteAllText(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
    '_layout.log', 'client ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight) +
    sLineBreak + Report, TEncoding.UTF8);
  { A windowed demo ends when its last window closes; Application.Terminate on its
    own does not stop this exe's message pump, so the close handler ends it and the
    pump in the project file falls out on Application.Terminated. }
  Close;
  Application.Terminate;
end;

procedure Append_Text(const File_Name, S: string);
begin
  { UTF-8, so the log is readable whether it is opened in the IDE, in notepad or in
    a shell: a TextFile would use the machine's ANSI code page and mangle every
    Chinese step name. }
  TFile.AppendAllText(File_Name, S + sLineBreak, TEncoding.UTF8);
end;

procedure TZDB2DemoForm.On_Shots_Timer(Sender: TObject);
begin
  FSelfTimer.Enabled := False;
  Capture_Pages(FShots_Dir);
end;

procedure TZDB2DemoForm.On_Self_Timer(Sender: TObject);
begin
  FSelfTimer.Enabled := False;
  { A headless run must never hang on an exception: when one escapes the test the
    window keeps pumping and the process looks alive forever, with the log frozen
    on the last step that worked. Turn it into a line and an exit code instead. }
  try
    Run_Self_Test;
  except
    on E: Exception do
      begin
        Append_Text(ExtractFilePath(ParamStr(0)) + CS_File_Prefix + '_selftest.log',
          'EXCEPTION ' + E.ClassName + ': ' + E.Message);
        Close;
        ExitCode := 6;
        Application.Terminate;
      end;
  end;
end;

procedure TZDB2DemoForm.Run_Self_Test;
var
  log: string;
  fails: Integer;
  before_, after_: Integer;
  ms_, got_, scan_ms_: Integer;
  bad_: Integer;
  err_, msg_: string;
  bench_dir, power_dir, tamper_dir: string;

  procedure Step(const Name_: string; Ok_: Boolean; const Detail: string);
  begin
    if Ok_ then
        Append_Text(log, 'PASS ' + Name_ + ' :: ' + Detail)
    else
      begin
        Inc(fails);
        Append_Text(log, 'FAIL ' + Name_ + ' :: ' + Detail);
      end;
  end;

  function Last_Line(M: TMemo): string;
  begin
    if M.Lines.Count = 0 then
        Result := '(empty)'
    else
        Result := M.Lines[M.Lines.Count - 1];
  end;

begin
  log := ExtractFilePath(ParamStr(0)) + CS_File_Prefix + '_selftest.log';
  if FileExists(log) then
      System.SysUtils.DeleteFile(log);
  fails := 0;
  Append_Text(log, 'ZDB2 component demo self test ' +
    FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));

  { Folders the tools refuse to overwrite are removed first: restore refuses a
    non-empty target, and a leftover from an earlier run would turn a working
    restore into a failure that looks like an engine bug. }
  if DirectoryExists(FDir + '\restored') then
      TDirectory.Delete(FDir + '\restored', True);

  Step('open dataset', FDataSet.Active and (FDataSet.Live_Row_Count >= 12),
    Format('active=%s rows=%d', [BoolToStr(FDataSet.Active, True), FDataSet.Live_Row_Count]));

  before_ := FDataSet.Live_Row_Count;
  On_Append(nil);
  FDataSet.FieldByName('id').AsLargeInt := 70001;
  FDataSet.FieldByName('name').AsString := 'Selftest';
  FDataSet.FieldByName('city').AsString := 'Chengdu';
  FDataSet.FieldByName('amount').AsFloat := 42.5;
  FDataSet.FieldByName('joined').AsDateTime := Now;
  On_Post(nil);
  after_ := FDataSet.Live_Row_Count;
  Step('append + post', after_ = before_ + 1, Format('%d -> %d', [before_, after_]));

  On_Delete(nil);
  Step('delete', FDataSet.Live_Row_Count = before_,
    Format('rows=%d expected=%d', [FDataSet.Live_Row_Count, before_]));

  On_SQL_Execute(nil);
  Step('sql select', (gridSQL.RowCount > 1) and (Pos('FAIL', memoSQLLog.Lines.Text) = 0),
    Last_Line(memoSQLLog) + Format(' grid_rows=%d', [gridSQL.RowCount]));

  On_Export_CSV(nil);
  Step('export csv', FileExists(FDir + '\out\customers.csv'), Last_Line(memoToolsLog));

  On_Import_CSV(nil);
  Step('import csv', Pos('失败', Last_Line(memoToolsLog)) = 0, Last_Line(memoToolsLog));

  On_Export_JSON(nil);
  Step('export json', FileExists(FDir + '\out\customers.json'), Last_Line(memoToolsLog));

  On_Backup(nil);
  Step('backup', FileExists(FDir + '\out\full.bak'), Last_Line(memoToolsLog));

  On_Restore(nil);
  { "The folder exists" was the wrong question: restore refuses a non-empty target
    and leaves the old folder in place, so a stale run made this step pass while the
    log said it failed. Ask the log. }
  Step('restore', DirectoryExists(FDir + '\restored') and
    (Pos('失败', Last_Line(memoToolsLog)) = 0), Last_Line(memoToolsLog));

  On_Compact(nil);
  Step('compact', Pos('失败', Last_Line(memoToolsLog)) = 0, Last_Line(memoToolsLog));

  before_ := FDataSet.Live_Row_Count;
  On_Trans_Rollback(nil);
  Step('transaction rollback', FDataSet.Live_Row_Count = before_,
    Last_Line(memoToolsLog) + Format(' rows=%d', [FDataSet.Live_Row_Count]));

  On_Run_Script(nil);
  Step('script', Pos('中止', Last_Line(memoScriptLog)) = 0, Last_Line(memoScriptLog));

  { The two new pages are measured here too, so a number printed on screen is
    checked on every run instead of only when somebody clicks the button. }
  Step('layout ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight),
    Verify_Layout = '', Verify_Layout);
  bench_dir := IncludeTrailingPathDelimiter(FDir) + 'bench\1000';
  power_dir := IncludeTrailingPathDelimiter(FDir) + 'power';
  tamper_dir := IncludeTrailingPathDelimiter(FDir) + 'tampered';
  if Bench_Build(bench_dir, 1000, ms_, err_) and
    Bench_Scan(bench_dir, got_, scan_ms_, bad_) then
      Step('bench 1k', got_ = 1000,
        Format('build=%d ms scan=%d ms rows=%d %d rows/s bad=%d',
          [ms_, scan_ms_, got_, IfThen(scan_ms_ > 0, Round(got_ / (scan_ms_ / 1000)), got_),
           bad_]))
  else
      Step('bench 1k', False, err_);

  Step('power cut', Power_Cut(power_dir, msg_), msg_);
  Step('tamper copy', Tamper_Copy(bench_dir, tamper_dir, msg_), msg_);

  if fails = 0 then
      Append_Text(log, 'RESULT=PASS')
  else
      Append_Text(log, Format('RESULT=FAIL (%d)', [fails]));

  Trace(Format('selftest done fails=%d', [fails]));
  Close_Dataset;
  Close;
  Application.Terminate;
end;

{ ------------------------------------------------------- 6 scale and throughput }

const
  C_Bench_Rows: array[0..2] of Integer = (1000, 10000, 100000);

function TZDB2DemoForm.Bench_Build(const Dir_: string; Rows_: Integer;
  out Ms_: Integer; out Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  info: TZDB2TableInfo;
  vals: TZDB2ValueArray;
  i, inserted: Integer;
  watch: TStopwatch;
begin
  { Same schema as every other probe in the tree, so a number measured here can be
    compared with probe_read_speed and probe_threads without a footnote. }
  Result := False;
  Ms_ := 0;
  Err_ := '';
  if DirectoryExists(Dir_) then
      TDirectory.Delete(Dir_, True);
  ForceDirectories(Dir_);

  info.TableID := 0;
  info.Name := 'bench';
  SetLength(info.Fields, 4);
  info.Fields[0].Name := 'id';
  info.Fields[0].Kind := fkInt64;
  info.Fields[0].Flags := [ffRequired];
  info.Fields[1].Name := 'title';
  info.Fields[1].Kind := fkString;
  info.Fields[1].Size := 32;
  info.Fields[2].Name := 'amount';
  info.Fields[2].Kind := fkCurrency;
  info.Fields[2].Default := Null;
  info.Fields[3].Name := 'flag';
  info.Fields[3].Kind := fkBool;
  info.Fields[3].Default := False;

  cat := TZDB2Catalog.Create(U(Dir_));
  try
    if not cat.Open(Err_) then
        exit;
    if not cat.Allocate(info, info.TableID, Err_) then
      begin
        cat.Close;
        exit;
      end;
    cat.Close;
  finally
    DisposeObject(cat);
  end;

  tab := TZDB2Table.Create(U(Dir_), info);
  try
    if not tab.Open(Err_) then
        exit;
    SetLength(vals, 4);
    watch := TStopwatch.StartNew();
    tab.Begin_Batch;
    for i := 0 to Rows_ - 1 do
      begin
        vals[0] := i + 1;
        vals[1] := 'row-' + IntToStr(i);
        vals[2] := i * 1.5;
        vals[3] := (i and 1) = 0;
        if not tab.Insert_Pending(vals, Err_) then
          begin
            tab.End_Batch(inserted, Err_);
            exit;
          end;
        if (i mod 5000) = 0 then
          begin
            StatusBar.SimpleText := Format('建表中 %d / %d', [i, Rows_]);
            Application.ProcessMessages;
          end;
      end;
    if not tab.End_Batch(inserted, Err_) then
        exit;
    tab.Flush;
    watch.Stop();
    Ms_ := Integer(watch.ElapsedMilliseconds);
    Result := True;
  finally
    tab.Close;
    DisposeObject(tab);
  end;
end;

function TZDB2DemoForm.Bench_Scan(const Dir_: string; out Rows_, Ms_: Integer;
  out Bad_: Integer): Boolean;
var
  ds: TZDB2DataSet;
  watch: TStopwatch;
  id_v: Int64;
  s: string;
  amt: Currency;
  flg: Boolean;
  expect: Int64;
  bad: Integer;
begin
  Rows_ := 0;
  Ms_ := 0;
  Bad_ := 0;
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := 'bench';
    ds.ReadOnly := True;
    ds.Page_Rows := 32;
    ds.Active := True;
    watch := TStopwatch.StartNew();
    bad := 0;
    expect := 1;
    ds.First;
    while not ds.Eof do
      begin
        { All four columns are read: reading one would measure less than a grid
          repaint ever does. They are also checked against what the builder wrote,
          so a fast scan that decodes the wrong bytes is counted, not praised. }
        id_v := ds.FieldByName('id').AsLargeInt;
        s := ds.FieldByName('title').AsString;
        amt := ds.FieldByName('amount').AsCurrency;
        flg := ds.FieldByName('flag').AsBoolean;
        if (id_v <> expect) or (s <> 'row-' + IntToStr(expect - 1)) or
          (Abs(amt - (expect - 1) * 1.5) > 0.0001) or
          (flg <> (((expect - 1) and 1) = 0)) then
            inc(bad);
        inc(expect);
        inc(Rows_);
        ds.Next;
      end;
    watch.Stop();
    Ms_ := Integer(watch.ElapsedMilliseconds);
    Bad_ := bad;
    Result := (Rows_ > 0) and (bad = 0);
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
end;

procedure TZDB2DemoForm.On_Bench_Run(Sender: TObject);
var
  i, ms, got, scan_ms, bad: Integer;
  dir, marker: string;
  err: string;
begin
  if FBusy then exit;
  FBusy := True;
  try
    FBench_Ready := False;
    memoBenchLog.Lines.Clear;
    for i := 0 to 2 do
      begin
        dir := IncludeTrailingPathDelimiter(FDir) + 'bench\' + IntToStr(C_Bench_Rows[i]);
        marker := IncludeTrailingPathDelimiter(dir) + 'rows.txt';
        FBench_Rows[i] := C_Bench_Rows[i];
        { A previous run's data is reused: the interesting number is the read, and
          rebuilding 100k rows on every click would bury it. }
        if FileExists(marker) and (Trim(TFile.ReadAllText(marker)) = IntToStr(C_Bench_Rows[i])) then
          begin
            ms := 0;
            Log(memoBenchLog, Format('%d 行：沿用上次建好的库', [C_Bench_Rows[i]]));
          end
        else
          begin
            Log(memoBenchLog, Format('%d 行：开始建表…', [C_Bench_Rows[i]]));
            if not Bench_Build(dir, C_Bench_Rows[i], ms, err) then
              begin
                Log(memoBenchLog, Format('%d 行：建表失败 %s', [C_Bench_Rows[i], err]));
                FBench_Open_Ms[i] := -1;
                continue;
              end;
            TFile.WriteAllText(marker, IntToStr(C_Bench_Rows[i]));
          end;
        FBench_Open_Ms[i] := ms;

        if not Bench_Scan(dir, got, scan_ms, bad) then
          begin
            Log(memoBenchLog, Format('%d 行：扫描失败或校验不过（%d 行，坏行 %d）',
              [C_Bench_Rows[i], got, bad]));
            continue;
          end;
        FBench_Scan_Ms[i] := scan_ms;
        if scan_ms > 0 then
            FBench_Rows_Per_Sec[i] := Round(got / (scan_ms / 1000))
        else
            FBench_Rows_Per_Sec[i] := got;
        Log(memoBenchLog, Format('%d 行：建表 %d ms，打开+扫描 %d 行 %d ms（%d 行/秒，坏行 %d）',
          [C_Bench_Rows[i], ms, got, scan_ms, FBench_Rows_Per_Sec[i], bad]));
      end;
    FBench_Ready := True;
    { 76 px cuts "100000 行" at the border, so the first column is widened first. }
    gridBench.ColWidths[0] := 130;
    gridBench.ColWidths[1] := 100;
    gridBench.ColWidths[2] := 100;
    gridBench.ColWidths[3] := 190;
    gridBench.RowCount := 4;
    gridBench.Cells[0, 0] := '规模';
    gridBench.Cells[1, 0] := '建表 ms';
    gridBench.Cells[2, 0] := '扫描 ms';
    gridBench.Cells[3, 0] := '行/秒';
    for i := 0 to 2 do
      begin
        gridBench.Cells[0, i + 1] := Format('%d 行', [FBench_Rows[i]]);
        gridBench.Cells[1, i + 1] := IntToStr(FBench_Open_Ms[i]);
        gridBench.Cells[2, i + 1] := IntToStr(FBench_Scan_Ms[i]);
        gridBench.Cells[3, i + 1] := IntToStr(FBench_Rows_Per_Sec[i]);
      end;
    paintBench.Invalidate;
    StatusBar.SimpleText := '三档基准完成';
  finally
    FBusy := False;
  end;
end;

procedure TZDB2DemoForm.On_Bench_Paint(Sender: TObject);
var
  i, max_v, w, bar_h, y, len: Integer;
  r: TRect;
begin
  { A plain bar chart: the page should not need a chart package to show three
    numbers, and a bar makes the 10x steps visible at a glance. }
  with paintBench.Canvas do
    begin
      Brush.Color := clWhite;
      FillRect(ClipRect);
      Font.Size := CS_Base_Font;
      Font.Color := clBlack;
      if not FBench_Ready then
        begin
          Font.Color := clGray;
          TextOut(8, 8, '点上方“跑三档基准”，这里出现三档吞吐的柱状图');
          exit;
        end;
      max_v := 1;
      for i := 0 to 2 do
        if FBench_Rows_Per_Sec[i] > max_v then
            max_v := FBench_Rows_Per_Sec[i];
      bar_h := 50;
      { Each bar carries its number on the right, so the longest bar may only take
        what is left of that label - otherwise the number falls outside the box. }
      w := paintBench.Width - 120 - 160;
      for i := 0 to 2 do
        begin
          y := 12 + i * (bar_h + 26);
          TextOut(8, y + 12, Format('%d 行', [FBench_Rows[i]]));
          len := Round(w * (FBench_Rows_Per_Sec[i] / max_v));
          if len < 2 then
              len := 2;
          r := Rect(120, y, 120 + len, y + bar_h);
          Brush.Color := RGB(64, 120, 200);
          FillRect(r);
          Brush.Style := bsClear;
          TextOut(120 + len + 8, y + 12, Format('%d 行/秒', [FBench_Rows_Per_Sec[i]]));
          Brush.Style := bsSolid;
        end;
    end;
end;


{ ------------------------------------------------------------ 7 power and heal }

function Run_Writer_Mode(const Dir_: string): Integer;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  info: TZDB2TableInfo;
  vals: TZDB2ValueArray;
  i, j, inserted: Integer;
  err: string;
  progress: string;
begin
  { The child of the power page. It commits a batch, flushes, then publishes the
    count it has made durable, and loops. The parent ends the process between two
    of those steps, which is the only honest way to show what a crash costs.
    It never returns on its own: every way out is an exit code, so there is no
    final Result to set. }
  ForceDirectories(Dir_);
  info.TableID := 0;
  info.Name := 'power';
  SetLength(info.Fields, 4);
  info.Fields[0].Name := 'id';
  info.Fields[0].Kind := fkInt64;
  info.Fields[0].Flags := [ffRequired];
  info.Fields[1].Name := 'title';
  info.Fields[1].Kind := fkString;
  info.Fields[1].Size := 32;
  info.Fields[2].Name := 'amount';
  info.Fields[2].Kind := fkCurrency;
  info.Fields[2].Default := Null;
  info.Fields[3].Name := 'flag';
  info.Fields[3].Kind := fkBool;
  info.Fields[3].Default := False;

  cat := TZDB2Catalog.Create(U(Dir_));
  try
    if not cat.Open(err) then
        exit(2);
    if not cat.Allocate(info, info.TableID, err) then
      begin
        cat.Close;
        exit(2);
      end;
    cat.Close;
  finally
    DisposeObject(cat);
  end;

  tab := TZDB2Table.Create(U(Dir_), info);
  if not tab.Open(err) then
      exit(2);
  progress := IncludeTrailingPathDelimiter(Dir_) + 'progress.txt';
  SetLength(vals, 4);
  i := 1;
  while True do
    begin
      tab.Begin_Batch;
      for j := 1 to 32 do
        begin
          vals[0] := i;
          vals[1] := 'row-' + IntToStr(i);
          vals[2] := i * 1.5;
          vals[3] := (i and 1) = 0;
          if not tab.Insert_Pending(vals, err) then
              break;
          inc(i);
        end;
      if not tab.End_Batch(inserted, err) then
          exit(3);
      tab.Flush;
      { Written after the flush: a count here means those rows are on disk. }
      TFile.WriteAllText(progress, IntToStr(i - 1));
      Sleep(5);
    end;
end;

function TZDB2DemoForm.Power_Cut(const Dir_: string; out Msg_: string): Boolean;
var
  si: TStartupInfo;
  pi: TProcessInformation;
  job: THandle;
  cmd, progress: string;
  watch: TStopwatch;
  ds: TZDB2DataSet;
  rows, bad: Integer;
  expect: Int64;
  marker: Integer;
begin
  Result := False;
  Msg_ := '';
  if DirectoryExists(Dir_) then
      TDirectory.Delete(Dir_, True);
  ForceDirectories(Dir_);
  progress := IncludeTrailingPathDelimiter(Dir_) + 'progress.txt';

  cmd := Format('"%s" -writer "%s"', [ParamStr(0), Dir_]);
  Trace('power: start dir=' + Dir_);
  FillChar(si, SizeOf(si), 0);
  si.cb := SizeOf(si);
  if not CreateProcess(nil, PChar(cmd), nil, nil, False, CREATE_NO_WINDOW, nil,
    PChar(ExtractFilePath(ParamStr(0))), si, pi) then
    begin
      Msg_ := 'CreateProcess 失败：' + SysErrorMessage(GetLastError);
      exit;
    end;

  { A job object is what makes "the whole process goes away at once" exact: no
    handler, no finalisation, no flush. }
  job := CreateJobObject(nil, nil);
  AssignProcessToJobObject(job, pi.hProcess);

  watch := TStopwatch.StartNew();
  while (not FileExists(progress)) and (watch.ElapsedMilliseconds < 20000) do
    begin
      Sleep(20);
      Application.ProcessMessages;
    end;
  Trace(Format('power: progress=%s waited=%d ms', [BoolToStr(FileExists(progress), True),
    watch.ElapsedMilliseconds]));
  Sleep(400); { let it commit a batch or two past the marker }
  if FileExists(progress) then
      marker := StrToIntDef(Trim(TFile.ReadAllText(progress)), 0)
  else
      marker := 0;

  TerminateJobObject(job, 1);
  WaitForSingleObject(pi.hProcess, 5000);
  Trace('power: child terminated marker=' + IntToStr(marker));
  CloseHandle(pi.hThread);
  CloseHandle(pi.hProcess);
  CloseHandle(job);

  rows := 0;
  bad := 0;
  ds := TZDB2DataSet.Create(nil);
  try
    { Opening and reading are separated on purpose: a store that will not open
      and a store that opens but hands back torn fields are different failures,
      and the message should say which one happened. }
    try
      ds.Database_Path := Dir_;
      ds.Table := 'power';
      ds.ReadOnly := True;
      ds.Page_Rows := 64;
      ds.Active := True;
    except
      on E: Exception do
        begin
          Msg_ := '重开失败：' + E.Message;
          Result := False;
          exit;
        end;
    end;
    try
      expect := 1;
      ds.First;
      while not ds.Eof do
        begin
          { Every surviving row must still match what the writer wrote: a recovered
            row with a torn payload would be worse than a lost one. }
          if (ds.FieldByName('id').AsLargeInt <> expect) or
            (ds.FieldByName('title').AsString <> 'row-' + IntToStr(expect)) then
              inc(bad);
          inc(expect);
          inc(rows);
          ds.Next;
        end;
    except
      on E: Exception do
        begin
          Msg_ := Format('表能打开，但读到第 %d 行时出错：%s', [rows + 1, E.Message]);
          Result := False;
          exit;
        end;
    end;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;

  { marker is the last published row, rows is what the reopen actually proves;
    saying both without implying they must be equal. }
  Msg_ := Format('子进程写到第 %d 行时被杀；重开后表内 %d 行，逐行校验坏行 %d',
    [marker, rows, bad]);
  Result := (rows >= marker) and (bad = 0) and (rows > 0);
end;

function TZDB2DemoForm.Tamper_Copy(const Src_Dir_, Dst_Dir_: string;
  out Msg_: string): Boolean;
var
  f: string;
  biggest: Int64;
  fs: TFileStream;
  ds: TZDB2DataSet;
  rows, attempt, keep: Integer;
  err: string;

  { One fresh copy, cut to Keep_Bytes, opened: returns False when the engine
    refuses it, and Rows_ tells how many rows it could still prove. }
  function Probe_Cut(Keep_Bytes: Int64; out Rows_: Integer; out Err_: string): Boolean;
  begin
    Result := False;
    Rows_ := 0;
    Err_ := '';
    if DirectoryExists(Dst_Dir_) then
        TDirectory.Delete(Dst_Dir_, True);
    TDirectory.Copy(Src_Dir_, Dst_Dir_);
    fs := TFileStream.Create(IncludeTrailingPathDelimiter(Dst_Dir_) + ExtractFileName(f),
      fmOpenReadWrite or fmShareExclusive);
    try
      if Keep_Bytes < fs.Size then
          fs.Size := Keep_Bytes;
    finally
      fs.Free;
    end;
    ds := TZDB2DataSet.Create(nil);
    try
      try
        ds.Database_Path := Dst_Dir_;
        ds.Table := 'bench';
        ds.ReadOnly := True;
        ds.Page_Rows := 64;
        ds.Active := True;
        Rows_ := ds.Live_Row_Count;
        Result := True;
      except
        on E: Exception do
            Err_ := E.Message;
      end;
    finally
      ds.Active := False;
      DisposeObject(ds);
    end;
  end;

begin
  { A 1000-row table is 16 MB because the file is preallocated, so cutting it in
    half removes free space and proves nothing. Instead the copy is cut again and
    again until the engine notices, and the point where it notices is the answer:
    silence (0 rows, no error) is the only outcome that counts as a failure. }
  Result := False;
  Msg_ := '';
  if not DirectoryExists(Src_Dir_) then
    begin
      Msg_ := '先跑一次“跑三档基准”，本页要用它的 1000 行库做样本';
      exit;
    end;
  TDirectory.Copy(Src_Dir_, Dst_Dir_);
  biggest := 0;
  f := '';
  for var item in TDirectory.GetFiles(Dst_Dir_, '*.ZDB2') do
    if (ExtractFileName(item) <> 'catalog(1).ZDB2') and (TFile.GetSize(item) > biggest) then
      begin
        biggest := TFile.GetSize(item);
        f := item;
      end;
  if f = '' then
    begin
      Msg_ := '副本里没有找到表文件';
      exit;
    end;

  for attempt := 1 to 10 do
    begin
      keep := biggest shr attempt;
      if Probe_Cut(keep, rows, err) then
        begin
          if rows = 0 then
            begin
              Msg_ := Format('截到 %d 字节：打开成功但 0 行且无报错，静默变空表，判定失败', [keep]);
              exit;
            end;
          Msg_ := Format('截到 %d 字节时仍读出 %d 行（数据还没被切掉）', [keep, rows]);
        end
      else
        begin
          { The engine text is a long English paragraph; it goes to trace.log and the
            screen keeps a verdict that fits in the status bar. }
          Trace('tamper: refused at ' + IntToStr(keep) + ' bytes: ' + err);
          Msg_ := Format('截到 %d 字节：引擎拒绝打开（判定正确，损坏副本已隔离）', [keep]);
          Result := True;
          exit;
        end;
    end;
  { Ten halvings took 16 MB down to 16 KB without a complaint: report it as a
    finding rather than as a pass. }
  Msg_ := Msg_ + '；截到 1/1024 仍可读，说明页校验覆盖面需要复核';
end;
procedure TZDB2DemoForm.On_Power_Run(Sender: TObject);
var
  msg: string;
  ok: Boolean;
begin
  if FBusy then exit;
  FBusy := True;
  try
    { The opening hint has done its job once a run starts. }
    memoPowerLog.Lines.Clear;
    StatusBar.SimpleText := '子进程写入中，稍后会被强制结束…';
    ok := Power_Cut(IncludeTrailingPathDelimiter(FDir) + 'power', msg);
    if ok then
        Log(memoPowerLog, '① ' + msg)
    else
        Log(memoPowerLog, '① 失败：' + msg);
    StatusBar.SimpleText := msg;
  finally
    FBusy := False;
  end;
end;

procedure TZDB2DemoForm.On_Power_Tamper(Sender: TObject);
var
  msg: string;
  ok: Boolean;
begin
  if FBusy then exit;
  FBusy := True;
  try
    memoPowerLog.Lines.Clear;
    ok := Tamper_Copy(IncludeTrailingPathDelimiter(FDir) + 'bench\1000',
      IncludeTrailingPathDelimiter(FDir) + 'tampered', msg);
    if ok then
        Log(memoPowerLog, '② ' + msg)
    else
        Log(memoPowerLog, '② 失败：' + msg);
    StatusBar.SimpleText := msg;
  finally
    FBusy := False;
  end;
end;


end.

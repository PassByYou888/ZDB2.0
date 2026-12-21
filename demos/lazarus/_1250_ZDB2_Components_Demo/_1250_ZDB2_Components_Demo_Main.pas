unit _1250_ZDB2_Components_Demo_Main;

{ Port of S:\ZDB2_Demo\_1250_ZDB2_Components_Demo\ZDB2DemoMain.pas to Lazarus 4.8 /
  FPC 3.2.2 / LCL.

  The demo is one window with one page per capability of the ZDB2 relation layer.
  Every page says in its two header labels what it is for and which clicks drive
  it, because the demo is meant to be opened, not read.

  The interface lives in _1250_ZDB2_Components_Demo_Main.lfm: every control below
  is streamed from it, so the layout stays editable in the IDE and nothing visible
  is built by code at run time. Only the dataset and its datasource (invisible
  plumbing) are created in FormCreate.

  Differences from the Delphi original, all forced by the platform and all listed
  in Q:\ZDB2_Demo\_PORT_STATUS.md:
    - CreateNew plus a hand written message pump -> Application.CreateForm.
    - TStopwatch -> GetTickCount64.
    - PrintWindow capture -> ZDB2Demo.Kit.Demo_Save_Window (GetFormImage).
    - CreateProcess + job object -> TProcess + Terminate, which also ends the child
      abruptly (TerminateProcess) with no handler and no flush.
    - System.IOUtils helpers -> local FindFirst/FileStream helpers.
    - Busy_Wrap_Buttons -> dropped; the FBusy re-entry guard stays.
    - Z.PascalStrings is in the uses clause on purpose: without it FPC picks a
      conversion that appends a #0 to U_String, and every library routine that
      builds a path by appending (backup, restore, compact) then sees an empty
      folder. See Q:\Porting_KB\06_known_library_defects.md. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Types, Math,
  Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Grids, DBGrids, Graphics, Dialogs,
  LCLIntf, LCLType, DB,
  Process,
  Z.PascalStrings, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL, Z.ZDB2.DataSet.Tools, Z.ZDB2.DataSet.Script,
  Z.ZDB2.DataSet.Compact, Z.ZDB2.DataSet.Trans,
  ZDB2Demo.Kit;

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

  { Point size for the small print drawn by hand in the paint box. The Delphi demo
    used 9 pt; the port keeps Chinese UI at 12 pt or more, which the bar geometry
    below leaves room for. }
  CS_Base_Font = 12;

type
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

    { Handlers named in the .lfm have to be published methods, otherwise the
      streamer cannot resolve them. }
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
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

    { Scale page: build 1k / 10k / 100k in a sub folder and time the open and a full
      scan of each, so the number on screen is measured, never quoted. }
    function Bench_Build(const Dir_: string; Rows_: Integer; out Ms_: Integer;
      out Err_: string): Boolean;
    function Bench_Scan(const Dir_: string; out Rows_, Ms_, Bad_: Integer): Boolean;

    { Power page: a child process writes rows, the parent ends it abruptly, and the
      reopened table is counted; then a truncated copy is opened to show that a
      damaged file reports rather than silently returns an empty table. }
    function Power_Cut(const Dir_: string; out Msg_: string): Boolean;
    function Tamper_Copy(const Src_Dir_, Dst_Dir_: string; out Msg_: string): Boolean;

    function Ensure_DB: Boolean;
    procedure Seed_Rows;
    procedure Open_Dataset;
    procedure Close_Dataset;
    procedure Refresh_Count;

    procedure Log_Line(Memo_: TMemo; const S: string);
    { -shots mode: draw every page into a PNG and quit, so the layout can be
      inspected without a human at the keyboard. }
    procedure Capture_Pages(const Dir_: string);
    procedure Verify_Installed;
  end;

{ Child mode of the power page: it opens a database, appends rows forever and
  records how many are on disk, so the parent can end it at a known point. Returns
  the process exit code. Called from the .lpr before the GUI starts, so it must not
  touch a form. }
function Run_Writer_Mode(const Dir_: string): Integer;

var
  ZDB2DemoForm: TZDB2DemoForm;

implementation

{ The window and every widget in it come from this resource; nothing visible is
  created by code. }
{$R *.lfm}

{ ZDB2 takes paths as TPascalString. The demo keeps plain string everywhere and
  converts only here, so no encoding decision leaks into the page code. }
function U(const S: string): U_String;
begin
  Result := U_String(S);
end;

{ The three products of the tools page are written next to the exe, named after
  it, because the demo has to work after the folder is copied anywhere and a
  product buried in <book>\out is neither findable nor portable. The book folder
  itself stays the scratch area for the bench and recovery pages. }
function Out_Csv: string;
begin
  Result := Demo_File('customers', '.csv');
end;

function Out_Json: string;
begin
  Result := Demo_File('customers', '.json');
end;

function Out_Bak: string;
begin
  Result := Demo_File('full', '.bak');
end;

{ ---------------------------------------------------------------- diagnostics }

{ One spelling for pass and fail, so a log line and a grid cell cannot disagree. }
function OK_Text(Ok_: Boolean): string;
begin
  if Ok_ then
      Result := 'OK'
  else
      Result := 'FAIL';
end;

{ Breadcrumb trail for the unattended runs. When a headless self test hangs there
  is no window to look at, so every stage writes a timestamped line next to the exe;
  a normal interactive run never reads it. }
procedure Trace(const S: string);
begin
  try
    Demo_Log(FormatDateTime('hh:nn:ss.zzz', Now) + ' ' + S);
  except
  end;
end;

{ ------------------------------------------------------------------ file tools }

function Read_All_Text(const Path: string): string;
var
  fs: TFileStream;
  buf: TBytes;
begin
  Result := '';
  fs := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  try
    SetLength(buf, fs.Size);
    if Length(buf) > 0 then
        fs.ReadBuffer(buf[0], Length(buf));
    Result := TEncoding.UTF8.GetString(buf);
  finally
    fs.Free;
  end;
end;

procedure Write_All_Text(const Path, Text_: string);
var
  fs: TFileStream;
  buf: TBytes;
begin
  buf := TEncoding.UTF8.GetBytes(Text_);
  fs := TFileStream.Create(Path, fmCreate);
  try
    if Length(buf) > 0 then
        fs.WriteBuffer(buf[0], Length(buf));
  finally
    fs.Free;
  end;
end;

procedure Append_Text(const Path, S: string);
var
  fs: TFileStream;
  buf: TBytes;
begin
  { UTF-8, so the log is readable whether it is opened in the IDE, in notepad or in
    a shell: a TextFile would use the machine's ANSI code page and mangle every
    Chinese step name. }
  buf := TEncoding.UTF8.GetBytes(S + LineEnding);
  if FileExists(Path) then
      fs := TFileStream.Create(Path, fmOpenReadWrite or fmShareDenyNone)
  else
      fs := TFileStream.Create(Path, fmCreate);
  try
    fs.Seek(0, soEnd);
    if Length(buf) > 0 then
        fs.WriteBuffer(buf[0], Length(buf));
  finally
    fs.Free;
  end;
end;

function File_Size(const Path: string): Int64;
var
  fs: TFileStream;
begin
  fs := TFileStream.Create(Path, fmOpenRead or fmShareDenyNone);
  try
    Result := fs.Size;
  finally
    fs.Free;
  end;
end;

{ Copies one file byte for byte; used instead of a shell copy so a failure comes
  back as an exception here and not as a silent no-op. }
procedure Copy_File(const Src, Dst: string);
var
  si, di: TFileStream;
begin
  si := TFileStream.Create(Src, fmOpenRead or fmShareDenyNone);
  try
    di := TFileStream.Create(Dst, fmCreate);
    try
      di.CopyFrom(si, 0);
    finally
      di.Free;
    end;
  finally
    si.Free;
  end;
end;

procedure Copy_Tree(const Src, Dst: string);
var
  rec: TSearchRec;
  sp, dp: string;
begin
  if not DirectoryExists(Dst) then
      ForceDirectories(Dst);
  sp := IncludeTrailingPathDelimiter(Src);
  dp := IncludeTrailingPathDelimiter(Dst);
  if FindFirst(sp + '*', faAnyFile, rec) <> 0 then
      Exit;
  try
    repeat
      if (rec.Name = '.') or (rec.Name = '..') then
          Continue;
      if (rec.Attr and faDirectory) <> 0 then
          Copy_Tree(sp + rec.Name, dp + rec.Name)
      else
          Copy_File(sp + rec.Name, dp + rec.Name);
    until FindNext(rec) <> 0;
  finally
    FindClose(rec);
  end;
end;

{ Writes the first Keep_Bytes of Src into Dst. TFileStream.Size is read only in
  FPC, so a truncation is expressed as "copy the head", which is also what the page
  is describing: a half written file on disk. }
procedure Copy_Head(const Src, Dst: string; Keep: Int64);
var
  si, di: TFileStream;
  n: Int64;
begin
  si := TFileStream.Create(Src, fmOpenRead or fmShareDenyNone);
  try
    di := TFileStream.Create(Dst, fmCreate);
    try
      n := si.Size;
      if Keep < n then
          n := Keep;
      if n > 0 then
          di.CopyFrom(si, n);
    finally
      di.Free;
    end;
  finally
    si.Free;
  end;
end;

{ ------------------------------------------------------------------- database }

procedure TZDB2DemoForm.FormCreate(Sender: TObject);
begin
  { Relative to the exe, never absolute: the folder is created beside the binary so
    the demo runs the same from the output folder, from a copy on a desktop or from
    a network share. }
  FDir := Demo_Exe_Dir + CS_Data_Folder;

  FDataSet := TZDB2DataSet.Create(Self);
  FDataSet.Name := 'ZDB2DataSet1';
  FDataSource := TDataSource.Create(Self);
  FDataSource.Name := 'DataSource1';
  FDataSource.DataSet := FDataSet;
  gridData.DataSource := FDataSource;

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
    column widths now and leave a hint row so it reads as a table immediately.
    Their total stays under the client width, or the grid grows a horizontal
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
end;

procedure TZDB2DemoForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  Close_Dataset;
  CloseAction := caFree;
end;

{ The text inside the boxes is content, not layout: it is put here so the .lfm stays
  a description of the window and nothing else. }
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
  memoAbout.Lines.Add('            打开 lpk -> 工具栏"安装" -> 重建 IDE 后，控件面板出现 ZDB2 页。');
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
    .lfm; only the headings, which are data, are set here. }
  gridBench.Cells[0, 0] := '规模';
  gridBench.Cells[1, 0] := '建表 ms';
  gridBench.Cells[2, 0] := '扫描 ms';
  gridBench.Cells[3, 0] := '行/秒';
end;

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
        found := cat.Find(RawByteString(CS_Table), info, err);
    cat.Close;
  finally
    cat.Free;
  end;

  if not found then
    begin
      sess := TZDB2SQLSession.Create(U(FDir));
      try
        if not sess.Open(err) then
          begin
            StatusBar.SimpleText := 'SQL 会话打不开：' + err;
            Exit;
          end;
        if not sess.Execute('CREATE TABLE ' + CS_Table +
          ' (id BIGINT, name STRING, city STRING, amount DOUBLE, joined DATETIME, note TEXT)',
          res) then
          begin
            StatusBar.SimpleText := '建表失败：' + res.Message;
            Exit;
          end;
      finally
        sess.Close;
        sess.Free;
      end;
    end;

  Open_Dataset;
  if not FDataSet.Active then
      Exit;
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
        Exit;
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
      Exit;
  if FDataSet.Active then
      lblRowCount.Caption := Format('活动行数 %d ／ 当前记录 %d ／ 字段 %d 个',
        [FDataSet.Live_Row_Count, FDataSet.RecNo, FDataSet.FieldCount])
  else
      lblRowCount.Caption := '数据集未打开';
end;

{ -------------------------------------------------------------------- actions }

procedure TZDB2DemoForm.On_Rebuild_DB(Sender: TObject);
begin
  if FBusy then
      Exit;
  FBusy := True;
  try
    Close_Dataset;
    { Only the demo's own sub folder is removed, and only on an explicit click. }
    Demo_Delete_Tree(FDir);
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
      OpenDocument(FDir);
end;

procedure TZDB2DemoForm.On_Reload(Sender: TObject);
begin
  Open_Dataset;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Append(Sender: TObject);
begin
  if not FDataSet.Active then
      Exit;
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
  if not FDataSet.Active then
      Exit;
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
  if not FDataSet.Active then
      Exit;
  FDataSet.Cancel;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_Delete(Sender: TObject);
begin
  if not FDataSet.Active then
      Exit;
  FDataSet.Delete;
  Refresh_Count;
end;

procedure TZDB2DemoForm.On_SQL_Execute(Sender: TObject);
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  err: string;
  i, j, w: Integer;
  t0: QWord;
  v: Variant;
begin
  if FBusy then
      Exit;
  FBusy := True;
  Close_Dataset;
  sess := TZDB2SQLSession.Create(U(FDir));
  try
    if not sess.Open(err) then
      begin
        Log_Line(memoSQLLog, '会话打不开：' + err);
        Exit;
      end;
    t0 := GetTickCount64;
    if sess.Execute(memoSQL.Lines.Text, res) then
      begin
        Log_Line(memoSQLLog, Format('OK %d ms · 影响 %d 行 · %s',
          [GetTickCount64 - t0, res.Affected, res.Message]));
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
        Log_Line(memoSQLLog, 'FAIL ' + res.Message);
        gridSQL.RowCount := 1;
      end;
  finally
    sess.Close;
    sess.Free;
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
  file_ := Out_Csv;
  if ZDB2Export_CSV(U(FDir), RawByteString(CS_Table), U(file_), rows, err) then
      Log_Line(memoToolsLog, Format('CSV 导出 %d 行 → %s', [rows, file_]))
  else
      Log_Line(memoToolsLog, 'CSV 导出失败：' + err);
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
  file_ := Out_Csv;
  { Into a second table, not back into customers: a round trip that appends duplicate
    ids to the very table being demonstrated would make the row count a moving
    target in every later step. }
  target := 'customers_csv';
  if not FileExists(file_) then
      Log_Line(memoToolsLog, '先点"导出 CSV"，再点导入：' + file_)
  else
    begin
      found := False;
      cat := TZDB2Catalog.Create(U(FDir));
      try
        if cat.Open(err) then
            found := cat.Find(RawByteString(target), info, err);
        cat.Close;
      finally
        cat.Free;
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
                Log_Line(memoToolsLog, 'CSV 导入建表失败：' + err);
          finally
            sess.Close;
            sess.Free;
          end;
        end;
      if ZDB2Import_CSV(U(FDir), RawByteString(target), U(file_), rows, err) then
          Log_Line(memoToolsLog, Format('CSV 导入 %d 行 → 表 %s（customers 不受影响）', [rows, target]))
      else
          Log_Line(memoToolsLog, 'CSV 导入失败：' + err);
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
  if ZDB2Export_JSON(U(FDir), RawByteString(CS_Table), U(Out_Json), rows, err) then
      Log_Line(memoToolsLog, Format('JSON 导出 %d 行 → %s', [rows, Out_Json]))
  else
      Log_Line(memoToolsLog, 'JSON 导出失败：' + err);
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
  if ZDB2Backup_Catalog(U(FDir), U(Out_Bak), files, bytes, err) then
      Log_Line(memoToolsLog, Format('备份 %d 个文件 / %d 字节 → %s',
        [files, bytes, Out_Bak]))
  else
      Log_Line(memoToolsLog, '备份失败：' + err);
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
      Demo_Delete_Tree(target);
  if not FileExists(Out_Bak) then
      Log_Line(memoToolsLog, '先点"整库备份"生成 ' + ExtractFileName(Out_Bak))
  else if ZDB2Restore_Catalog(U(Out_Bak), U(target), files, err) then
      Log_Line(memoToolsLog, Format('还原 %d 个文件 → %s', [files, target]))
  else
      Log_Line(memoToolsLog, '还原失败：' + err);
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
      Log_Line(memoToolsLog, Format('压缩重建完成，%d 张表', [tables]))
  else
      Log_Line(memoToolsLog, '压缩失败：' + err);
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
        Log_Line(memoToolsLog, '事务打开失败：' + err);
        Exit;
      end;
    if not trans.Begin_Trans(err) then
      begin
        Log_Line(memoToolsLog, '开启事务失败：' + err);
        Exit;
      end;
    SetLength(vals, 6);
    vals[0] := 9999;
    vals[1] := 'Rollback_Probe';
    vals[2] := 'Nowhere';
    vals[3] := 1.0;
    vals[4] := Null;
    vals[5] := Null;
    if trans.Insert(RawByteString(CS_Table), vals, rid, err) then
        Log_Line(memoToolsLog, Format('事务内插入 RowID=%d（此时表里真的多了一行）', [rid]))
    else
        Log_Line(memoToolsLog, '事务内插入失败：' + err);
    if trans.Rollback(err) then
        Log_Line(memoToolsLog, '已回滚：刚才那一行被撤销，日志见"活动行数"不变')
    else
        Log_Line(memoToolsLog, '回滚失败：' + err);
    trans.Close;
  finally
    trans.Free;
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
        Log_Line(memoScriptLog, '脚本整体成功')
    else
        Log_Line(memoScriptLog, '脚本中止：' + scr.Error_Text);
    Trace('script: run returned');
    for i := 0 to Length(scr.Steps) - 1 do
        Log_Line(memoScriptLog, Format('  第 %d 行 [%s] %s → %s',
          [scr.Steps[i].Line, scr.Steps[i].Command,
            OK_Text(scr.Steps[i].Ok), scr.Steps[i].Message]));
  finally
    scr.Free;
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
      StatusBar.SimpleText := '组件运行期可用，设计期包未安装（见"关于"页）：' + FDir;
end;

procedure TZDB2DemoForm.Log_Line(Memo_: TMemo; const S: string);
begin
  Memo_.Lines.Add(S);
  { Keep the newest line in view. A log the user has to scroll by hand during a
    demo is a log nobody reads. }
  Memo_.SelStart := Length(Memo_.Text);
  Memo_.SelLength := 0;
end;

{ Optional switches; the demo also runs with none of them.
    -tab N      open page N (1 based, the same N the page captions show)
    -size WxH   start with this window size, in pixels
    -selftest   run the built in checks into <exe>_selftest.log and exit
    -shots DIR  render every page to a PNG in DIR and exit
  An unknown switch is ignored on purpose: a typo must not stop a demo. }
procedure TZDB2DemoForm.Apply_Command_Line;
var
  i, n: Integer;
  W_, H_: Integer;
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
        if Demo_Size_Switch(W_, H_) then
          begin
            Width := W_;
            Height := H_;
          end;
      end
    else if SameText(ParamStr(i), '-selftest') then
      begin
        { A timer, not a direct call: the checks run after the window has painted,
          so they exercise the same code paths a click would. }
        FSelfTimer := TTimer.Create(Self);
        FSelfTimer.Interval := 300;
        FSelfTimer.OnTimer := @On_Self_Timer;
      end
    else if SameText(ParamStr(i), '-shots') and (i < ParamCount) then
      begin
        { Same trick as -selftest: the capture must wait for the window to paint, and
          inside FormCreate nothing has been shown yet. }
        FShots_Dir := ParamStr(i + 1);
        FSelfTimer := TTimer.Create(Self);
        FSelfTimer.Interval := 800;
        FSelfTimer.OnTimer := @On_Shots_Timer;
      end;
end;

{ Renders the window once per page. The pixels come from the window itself (not
  from a screen grab), because the demo may be covered by the console that started
  it, and a screenshot of another window's pixels would show the wrong thing. }
procedure TZDB2DemoForm.Capture_Pages(const Dir_: string);
var
  i: Integer;
  report: string;
  file_: string;
begin
  ForceDirectories(Dir_);
  for i := 0 to Pages.PageCount - 1 do
    begin
      Pages.ActivePageIndex := i;
      { Two pumps around the sleep: one to react to the page change, one to let the
        deferred paint land before the pixels are taken. }
      Application.ProcessMessages;
      Sleep(150);
      Application.ProcessMessages;
      file_ := IncludeTrailingPathDelimiter(Dir_) + Format(CS_File_Prefix + '_page%d.png', [i + 1]);
      if not Demo_Save_Window(Self, file_) then
          Trace('shots: no pixels for ' + file_);
    end;
  { The layout verdict for the size this run used goes next to the pictures: the
    screenshots show what the eye can catch at one size, this line catches the rest
    at every size the caller asks for. }
  report := Demo_Layout_Audit(Self);
  if report = '' then
      report := 'OK';
  Write_All_Text(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_layout.log',
    'client ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight) + LineEnding + report);
  Close;
end;

procedure TZDB2DemoForm.On_Shots_Timer(Sender: TObject);
begin
  FSelfTimer.Enabled := False;
  Capture_Pages(FShots_Dir);
  Application.Terminate;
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
        Append_Text(Demo_File('selftest', '.log'),
          'EXCEPTION ' + E.ClassName + ': ' + E.Message);
        ExitCode := 6;
        Close;
      end;
  end;
  Application.Terminate;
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
  ok_: Boolean;

  procedure Step(const Name_: string; Ok__: Boolean; const Detail: string);
  begin
    if Ok__ then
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
  log := Demo_File('selftest', '.log');
  if FileExists(log) then
      SysUtils.DeleteFile(log);
  fails := 0;
  Append_Text(log, 'ZDB2 component demo self test ' +
    FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));

  { Folders the tools refuse to overwrite are removed first: restore refuses a
    non-empty target, and a leftover from an earlier run would turn a working
    restore into a failure that looks like an engine bug. }
  if DirectoryExists(FDir + '\restored') then
      Demo_Delete_Tree(FDir + '\restored');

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
  Step('export csv', FileExists(Out_Csv), Last_Line(memoToolsLog));

  On_Import_CSV(nil);
  Step('import csv', Pos('失败', Last_Line(memoToolsLog)) = 0, Last_Line(memoToolsLog));

  On_Export_JSON(nil);
  Step('export json', FileExists(Out_Json), Last_Line(memoToolsLog));

  On_Backup(nil);
  Step('backup', FileExists(Out_Bak), Last_Line(memoToolsLog));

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

  { The two measured pages are checked here too, so a number printed on screen is
    verified on every run instead of only when somebody clicks the button. }
  Step('layout ' + IntToStr(ClientWidth) + 'x' + IntToStr(ClientHeight),
    Demo_Layout_Audit(Self) = '', Demo_Layout_Audit(Self));

  bench_dir := IncludeTrailingPathDelimiter(FDir) + 'bench\1000';
  power_dir := IncludeTrailingPathDelimiter(FDir) + 'power';
  tamper_dir := IncludeTrailingPathDelimiter(FDir) + 'tampered';
  { Each call is completed before its values are formatted: FPC does not promise an
    argument evaluation order, and a Format built before the call would print the
    stale value and make a passing step look broken. }
  err_ := '';
  ok_ := Bench_Build(bench_dir, 1000, ms_, err_) and Bench_Scan(bench_dir, got_, scan_ms_, bad_);
  if ok_ then
    begin
      if scan_ms_ > 0 then
          got_ := Round(got_ / (scan_ms_ / 1000));
      Step('bench 1k', got_ > 0,
        Format('build=%d ms scan=%d ms rows/s=%d bad=%d', [ms_, scan_ms_, got_, bad_]));
    end
  else
      Step('bench 1k', False, err_);

  ok_ := Power_Cut(power_dir, msg_);
  Step('power cut', ok_, msg_);
  ok_ := Tamper_Copy(bench_dir, tamper_dir, msg_);
  Step('tamper copy', ok_, msg_);

  if fails = 0 then
      Append_Text(log, 'RESULT=PASS')
  else
      Append_Text(log, Format('RESULT=FAIL (%d)', [fails]));

  Trace(Format('selftest done fails=%d', [fails]));
  Close_Dataset;
  Close;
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
  t0: QWord;
begin
  { Same schema as every other probe in the tree, so a number measured here can be
    compared with the ZDB2 probes without a footnote. }
  Result := False;
  Ms_ := 0;
  Err_ := '';
  if DirectoryExists(Dir_) then
      Demo_Delete_Tree(Dir_);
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
        Exit;
    if not cat.Allocate(info, info.TableID, Err_) then
      begin
        cat.Close;
        Exit;
      end;
    cat.Close;
  finally
    cat.Free;
  end;

  tab := TZDB2Table.Create(U(Dir_), info);
  try
    if not tab.Open(Err_) then
        Exit;
    SetLength(vals, 4);
    t0 := GetTickCount64;
    tab.Begin_Batch;
    inserted := 0;
    for i := 0 to Rows_ - 1 do
      begin
        vals[0] := i + 1;
        vals[1] := 'row-' + IntToStr(i);
        vals[2] := i * 1.5;
        vals[3] := (i and 1) = 0;
        if not tab.Insert_Pending(vals, Err_) then
          begin
            tab.End_Batch(inserted, Err_);
            Exit;
          end;
        if (i mod 5000) = 0 then
          begin
            StatusBar.SimpleText := Format('建表中 %d / %d', [i, Rows_]);
            Application.ProcessMessages;
          end;
      end;
    if not tab.End_Batch(inserted, Err_) then
        Exit;
    tab.Flush;
    Ms_ := Integer(GetTickCount64 - t0);
    Result := True;
  finally
    tab.Close;
    tab.Free;
  end;
end;

function TZDB2DemoForm.Bench_Scan(const Dir_: string; out Rows_, Ms_: Integer;
  out Bad_: Integer): Boolean;
var
  ds: TZDB2DataSet;
  t0: QWord;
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
    t0 := GetTickCount64;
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
          (Abs(Double(amt) - (expect - 1) * 1.5) > 0.0001) or
          (flg <> (((expect - 1) and 1) = 0)) then
            Inc(bad);
        Inc(expect);
        Inc(Rows_);
        ds.Next;
      end;
    Ms_ := Integer(GetTickCount64 - t0);
    Bad_ := bad;
    Result := (Rows_ > 0) and (bad = 0);
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

procedure TZDB2DemoForm.On_Bench_Run(Sender: TObject);
var
  i, ms, got, scan_ms, bad: Integer;
  dir, marker: string;
  err: string;
begin
  if FBusy then
      Exit;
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
        if FileExists(marker) and (Trim(Read_All_Text(marker)) = IntToStr(C_Bench_Rows[i])) then
          begin
            ms := 0;
            Log_Line(memoBenchLog, Format('%d 行：沿用上次建好的库', [C_Bench_Rows[i]]));
          end
        else
          begin
            Log_Line(memoBenchLog, Format('%d 行：开始建表…', [C_Bench_Rows[i]]));
            if not Bench_Build(dir, C_Bench_Rows[i], ms, err) then
              begin
                Log_Line(memoBenchLog, Format('%d 行：建表失败 %s', [C_Bench_Rows[i], err]));
                FBench_Open_Ms[i] := -1;
                Continue;
              end;
            Write_All_Text(marker, IntToStr(C_Bench_Rows[i]));
          end;
        FBench_Open_Ms[i] := ms;

        if not Bench_Scan(dir, got, scan_ms, bad) then
          begin
            Log_Line(memoBenchLog, Format('%d 行：扫描失败或校验不过（%d 行，坏行 %d）',
              [C_Bench_Rows[i], got, bad]));
            Continue;
          end;
        FBench_Scan_Ms[i] := scan_ms;
        if scan_ms > 0 then
            FBench_Rows_Per_Sec[i] := Round(got / (scan_ms / 1000))
        else
            FBench_Rows_Per_Sec[i] := got;
        Log_Line(memoBenchLog, Format('%d 行：建表 %d ms，打开+扫描 %d 行 %d ms（%d 行/秒，坏行 %d）',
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
          TextOut(8, 8, '点上方"跑三档基准"，这里出现三档吞吐的柱状图');
          Exit;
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
          Brush.Color := RGBToColor(64, 120, 200);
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
    It never returns on its own: every way out is an exit code. }
  Result := 0;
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
        Exit(2);
    if not cat.Allocate(info, info.TableID, err) then
      begin
        cat.Close;
        Exit(2);
      end;
    cat.Close;
  finally
    cat.Free;
  end;

  tab := TZDB2Table.Create(U(Dir_), info);
  if not tab.Open(err) then
      Exit(2);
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
              Break;
          Inc(i);
        end;
      if not tab.End_Batch(inserted, err) then
          Exit(3);
      tab.Flush;
      { Written after the flush: a count here means those rows are on disk. }
      Write_All_Text(progress, IntToStr(i - 1));
      Sleep(5);
    end;
end;

function TZDB2DemoForm.Power_Cut(const Dir_: string; out Msg_: string): Boolean;
var
  proc: TProcess;
  progress: string;
  t0: QWord;
  ds: TZDB2DataSet;
  rows, bad: Integer;
  expect: Int64;
  marker: Integer;
begin
  Result := False;
  Msg_ := '';
  if DirectoryExists(Dir_) then
      Demo_Delete_Tree(Dir_);
  ForceDirectories(Dir_);
  progress := IncludeTrailingPathDelimiter(Dir_) + 'progress.txt';

  Trace('power: start dir=' + Dir_);
  proc := TProcess.Create(nil);
  try
    proc.Executable := ParamStr(0);
    proc.Parameters.Add('-writer');
    proc.Parameters.Add(Dir_);
    proc.Options := [poNoConsole];
    proc.Execute;
    Trace('power: child started');

    { The child publishes a count only after a flush, so waiting for the file is
      waiting for the first batch that is really on disk. }
    t0 := GetTickCount64;
    while (not FileExists(progress)) and (GetTickCount64 - t0 < 20000) do
      begin
        Sleep(20);
        Application.ProcessMessages;
      end;
    Trace(Format('power: progress=%s waited=%d ms',
      [BoolToStr(FileExists(progress), True), GetTickCount64 - t0]));
    Sleep(400); { let it commit a batch or two past the marker }
    if FileExists(progress) then
        marker := StrToIntDef(Trim(Read_All_Text(progress)), 0)
    else
        marker := 0;

    { TerminateProcess, not a window close: no handler, no finalisation, no flush,
      which is what a power cut looks like to the file on disk. }
    proc.Terminate(1);
    Sleep(300);
    Trace('power: child terminated marker=' + IntToStr(marker));
  finally
    proc.Free;
  end;

  rows := 0;
  bad := 0;
  ds := TZDB2DataSet.Create(nil);
  try
    { Opening and reading are separated on purpose: a store that will not open and
      a store that opens but hands back torn fields are different failures, and the
      message should say which one happened. }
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
          Exit;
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
              Inc(bad);
          Inc(expect);
          Inc(rows);
          ds.Next;
        end;
    except
      on E: Exception do
        begin
          Msg_ := Format('表能打开，但读到第 %d 行时出错：%s', [rows + 1, E.Message]);
          Exit;
        end;
    end;
  finally
    ds.Active := False;
    ds.Free;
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
  ds: TZDB2DataSet;
  rows, attempt, keep: Integer;
  err: string;
  rec: TSearchRec;
  item: string;

  { One fresh copy, cut to Keep_Bytes, opened: returns False when the engine
    refuses it, and Rows_ tells how many rows it could still prove. }
  function Probe_Cut(Keep_Bytes: Int64; out Rows_: Integer; out Err_: string): Boolean;
  begin
    Result := False;
    Rows_ := 0;
    Err_ := '';
    if DirectoryExists(Dst_Dir_) then
        Demo_Delete_Tree(Dst_Dir_);
    Copy_Tree(Src_Dir_, Dst_Dir_);
    Copy_Head(IncludeTrailingPathDelimiter(Dst_Dir_) + ExtractFileName(f),
      IncludeTrailingPathDelimiter(Dst_Dir_) + 'cut.tmp', Keep_Bytes);
    { The copy keeps the original name: the engine resolves a table through the
      catalog, so a renamed file would be reported as missing instead of damaged. }
    SysUtils.DeleteFile(IncludeTrailingPathDelimiter(Dst_Dir_) + ExtractFileName(f));
    if not RenameFile(IncludeTrailingPathDelimiter(Dst_Dir_) + 'cut.tmp',
      IncludeTrailingPathDelimiter(Dst_Dir_) + ExtractFileName(f)) then
      begin
        Err_ := 'the truncated copy could not be renamed back';
        Exit;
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
      ds.Free;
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
      Msg_ := '先跑一次"跑三档基准"，本页要用它的 1000 行库做样本';
      Exit;
    end;
  if DirectoryExists(Dst_Dir_) then
      Demo_Delete_Tree(Dst_Dir_);
  Copy_Tree(Src_Dir_, Dst_Dir_);
  biggest := 0;
  f := '';
  if FindFirst(IncludeTrailingPathDelimiter(Dst_Dir_) + '*.ZDB2', faAnyFile, rec) = 0 then
    try
      repeat
        item := rec.Name;
        if (item <> 'catalog(1).ZDB2') and (File_Size(IncludeTrailingPathDelimiter(Dst_Dir_) + item) > biggest) then
          begin
            biggest := File_Size(IncludeTrailingPathDelimiter(Dst_Dir_) + item);
            f := IncludeTrailingPathDelimiter(Dst_Dir_) + item;
          end;
      until FindNext(rec) <> 0;
    finally
      FindClose(rec);
    end;
  if f = '' then
    begin
      Msg_ := '副本里没有找到表文件';
      Exit;
    end;

  for attempt := 1 to 10 do
    begin
      keep := biggest shr attempt;
      if Probe_Cut(keep, rows, err) then
        begin
          if rows = 0 then
            begin
              Msg_ := Format('截到 %d 字节：打开成功但 0 行且无报错，静默变空表，判定失败', [keep]);
              Exit;
            end;
          Msg_ := Format('截到 %d 字节时仍读出 %d 行（数据还没被切掉）', [keep, rows]);
        end
      else
        begin
          { The engine text is a long English paragraph; it goes to the log and the
            screen keeps a verdict that fits in the status bar. }
          Trace('tamper: refused at ' + IntToStr(keep) + ' bytes: ' + err);
          Msg_ := Format('截到 %d 字节：引擎拒绝打开（判定正确，损坏副本已隔离）', [keep]);
          Result := True;
          Exit;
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
  if FBusy then
      Exit;
  FBusy := True;
  try
    { The opening hint has done its job once a run starts. }
    memoPowerLog.Lines.Clear;
    StatusBar.SimpleText := '子进程写入中，稍后会被强制结束…';
    ok := Power_Cut(IncludeTrailingPathDelimiter(FDir) + 'power', msg);
    if ok then
        Log_Line(memoPowerLog, '① ' + msg)
    else
        Log_Line(memoPowerLog, '① 失败：' + msg);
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
  if FBusy then
      Exit;
  FBusy := True;
  try
    memoPowerLog.Lines.Clear;
    ok := Tamper_Copy(IncludeTrailingPathDelimiter(FDir) + 'bench\1000',
      IncludeTrailingPathDelimiter(FDir) + 'tampered', msg);
    if ok then
        Log_Line(memoPowerLog, '② ' + msg)
    else
        Log_Line(memoPowerLog, '② 失败：' + msg);
    StatusBar.SimpleText := msg;
  finally
    FBusy := False;
  end;
end;

end.

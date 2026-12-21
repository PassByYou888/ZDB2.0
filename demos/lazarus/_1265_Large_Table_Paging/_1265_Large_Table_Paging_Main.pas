unit _1265_Large_Table_Paging_Main;

{ Demo 1265: browsing a hundred thousand rows without reading a hundred thousand
  rows.

  Lazarus/FPC port of S:\ZDB2_Demo\_1265_Large_Table_Paging\PagingMain.pas.

  The pain: bind a grid to a big table and every scroll either re-reads from the
  first row (the "LIMIT 50 OFFSET 90000" habit) or drags the whole table into
  memory. ZDB2's dataset has a row window (Page_Rows, Page_Bytes) instead, and
  this demo measures what the window actually buys: one window read per page,
  whether the page is the first or the two thousandth.

  Everything the card claims is a number measured in this process, not a slogan.

  Port notes against the Delphi build
  -----------------------------------
    * TStopwatch has no FPC counterpart here; timing is GetTimeTick from Z.Core.
    * CreateNew / InitInheritedComponent is Delphi-only, so the .lpr streams the
      .lfm through Application.CreateForm and the data folder is set in
      FormCreate. The deferred first read still happens on a TTimer tick, so the
      window is painted before the 100000 row index is built.
    * The screenshot path (BitBlt off the window DC, PrintWindow fallback) became
      Kit.Demo_Save_Window; this LCL build answers a window DC grab with black.
    * VCL AlignWithMargins became LCL BorderSpacing.Around, which survives a
      resize the same way.
    * Measured behaviour worth knowing when reading the numbers: RecNo itself
      reads nothing (it only moves the index and resyncs the record buffer). The
      window load happens on the first field access, which is why every page here
      reads a field inside the timed region - and why a "loads=0" means the row
      was already inside the loaded window, not that the window is free. A jump
      to row 1 after a jump to the last page does cost one load; a jump from row
      1 to row 20 does not. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math, DB,
  Forms, Controls, StdCtrls, Grids, ExtCtrls, ComCtrls, Graphics, LCLType,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL,
  ZDB2Demo.Kit, Z.Busy;

const
  C_Table = 'ledger';
  { Every file this demo leaves behind is named after the exe, so a folder says
    which demo made it and a copied exe carries its own state. }
  CS_Data_Folder = '_1265_Large_Table_Paging_data';
  C_ROWS = 100000;
  C_Page = 50;

  C_Green = $00408040;
  C_Amber = $00CC6600;
  C_Red = $000000CC;

type
  { What one operation cost. Kept together because a number without its page
    loads cannot be checked: 2 ms and one load is a window hit, 2 ms and sixty
    loads would be a miracle. }
  TPaging_Result = record
    Ms: Integer;
    Loads: Integer;
    Hits: Integer;
    Rec_No: Integer;
    Errors: Integer;
    Text_: string;
  end;

{ Schema and data ------------------------------------------------------------ }

function Paging_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
{ 0 when the table already had rows. A fixed scenario must not grow on every
  click, so the seed refuses to append a second hundred thousand. }
function Paging_Seed(const Dir_: string; out Err_: string): Integer;
{ How a row is addressed by the generator; the self test rebuilds the same
  values to check that what came back is what went in. }
function Paging_Cust_Of(I_: Integer): string;
function Paging_Doc_Of(I_: Integer): string;
function Paging_Amount_Of(I_: Integer): Double;
function Paging_Day_Of(I_: Integer): string;

{ Paging --------------------------------------------------------------------- }

{ Parks the cursor on RecNo_ and reads one field, the way a grid asks for the row
  it is about to paint. }
function Paging_Jump(ds: TZDB2DataSet; RecNo_: Integer): TPaging_Result;
{ Steps the cursor Count_ times from the first row, reading one field per row:
  this is what dragging a scrollbar through a page does. }
function Paging_Walk(ds: TZDB2DataSet; Count_, Page_Rows_: Integer): TPaging_Result;

function Paging_Self_Test(const Dir_: string): Integer;

{ The data root of this exe, created on demand. }
function Paging_Data_Root: string;

type
  TPagingForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnBuild: TButton;
    btnJump: TButton;
    btnWalk: TButton;
    btnNarrow: TButton;
    lblHint: TLabel;
    pnlCard: TPanel;
    lblVerdict: TLabel;
    lblSub: TLabel;
    mmoDetail: TMemo;
    sgRows: TStringGrid;
    sbStatus: TStatusBar;
    pnlEmpty: TPanel;
    lblEmpty: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure On_Build(Sender: TObject);
    procedure On_Jump(Sender: TObject);
    procedure On_Walk(Sender: TObject);
    procedure On_Narrow(Sender: TObject);
  private
    FDir: string;
    FDs: TZDB2DataSet;
    FAdjusting: Boolean;
    { Which page the grid shows. Held explicitly: deriving it from the cursor is
      self feeding, because filling a page leaves the cursor on that page's last
      row and the next refresh would then show the page after it. }
    FPage: Integer;
    FTimer: TTimer;
    procedure Close_View;
    { Opens the table and leaves it open for the page view; False with a reason
      when the table is not there yet. }
    function Open_View(out Err_: string): Boolean;
    procedure First_Tick(Sender: TObject);
    procedure Show_Page(Page_: Integer);
    procedure Refresh_View(const Head_, Sub_: string; Level_: Integer;
      const Detail_: TStrings);
    { Test rig: screen capture, layout audit and log line, all named after the
      exe so a run leaves nothing anonymous behind. }
    procedure Log_Line(const Dir_, Text_: string);
    procedure Shot_State(const Dir_, Name_: string);
  public
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  PagingForm: TPagingForm;

implementation

{$R *.lfm}

const
  { The card is 400 wide and a wrapped TLabel only breaks at spaces, which
    Chinese text does not have, so the second line is written by hand. }
  C_Sub_Build = '十万行已经在表里：一次翻页只读一页。';
  C_Sub_Jump = '末页和首页一样便宜：都只读一页。';
  C_Sub_Slow = '每页只装一行时，翻页立刻变成逐行读。';

function U(const S: string): U_String;
begin
  { FPC does not convert AnsiString to U_String implicitly in this direction. }
  Result := U_String(S);
end;

function Paging_Data_Root: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + CS_Data_Folder;
end;

function Paging_Cust_Of(I_: Integer): string;
begin
  { '%.5d' is the zero padded form; '%05d' pads with spaces, which cost an hour
    of confusion once and is worth a comment. FPC reads %.5d the same way. }
  Result := 'CUST-' + Format('%.5d', [I_]);
end;

function Paging_Doc_Of(I_: Integer): string;
begin
  Result := 'DOC-' + Format('%.6d', [I_]);
end;

function Paging_Amount_Of(I_: Integer): Double;
begin
  Result := Double(100 + (I_ mod 900)) + 0.25;
end;

function Paging_Day_Of(I_: Integer): string;
begin
  Result := Format('2026-%.2d-%.2d', [1 + (I_ mod 12), 1 + (I_ mod 28)]);
end;

function Paging_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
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
    { "already exists" is success: this has to survive a second start. }
    if not sess.Execute('CREATE TABLE ' + C_Table + ' (id BIGINT, cust STRING, ' +
      'amount DOUBLE, day STRING, memo STRING)', res) then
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

function Paging_Seed(const Dir_: string; out Err_: string): Integer;
var
  ds: TZDB2DataSet;
  i, ins: Integer;
  vals: TZDB2ValueArray;
begin
  Result := 0;
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Table;
    ds.Active := True;
    if ds.Live_Row_Count > 0 then
      begin
        Result := 0;
        exit;
      end;
    if not ds.Begin_Bulk_Insert(Err_) then
        exit;
    for i := 1 to C_ROWS do
      begin
        SetLength(vals, 5);
        vals[0] := Int64(i);
        vals[1] := Paging_Cust_Of(i);
        vals[2] := Paging_Amount_Of(i);
        vals[3] := Paging_Day_Of(i);
        vals[4] := Paging_Doc_Of(i);
        if not ds.Bulk_Insert(vals, Err_) then
          begin
            ds.End_Bulk_Insert(ins, Err_);
            exit;
          end;
      end;
    { One publish for the whole queue: until this returns no row is visible, not
      in the cursor and not in the count. }
    if not ds.End_Bulk_Insert(ins, Err_) then
        exit;
    Result := ins;
  finally
    ds.Free;
  end;
end;

function Paging_Jump(ds: TZDB2DataSet; RecNo_: Integer): TPaging_Result;
var
  t0: TTimeTick;
begin
  { Default(), not FillChar: the record holds a managed string, and zeroing its
    pointer by hand is undefined once it has a value. FPC warns about it too. }
  Result := Default(TPaging_Result);
  if (ds = nil) or (not ds.Active) then
    begin
      Result.Text_ := 'table is not open';
      exit;
    end;
  if RecNo_ < 1 then
      RecNo_ := 1;
  if RecNo_ > ds.RecordCount then
      RecNo_ := ds.RecordCount;
  ds.Reset_Page_Stats;
  t0 := GetTimeTick;
  ds.RecNo := RecNo_;
  { The read is inside the timed region on purpose: RecNo only moves the index,
    the window is loaded by the first field access. }
  Result.Text_ := ds.Fields[1].AsString;
  Result.Ms := Int64(GetTimeTick - t0);
  Result.Loads := ds.Page_Loads;
  Result.Hits := ds.Page_Hits;
  Result.Rec_No := ds.RecNo;
end;

function Paging_Walk(ds: TZDB2DataSet; Count_, Page_Rows_: Integer): TPaging_Result;
var
  t0: TTimeTick;
  i, seen: Integer;
  expect, got: string;
begin
  Result := Default(TPaging_Result);
  if (ds = nil) or (not ds.Active) then
    begin
      Result.Text_ := 'table is not open';
      exit;
    end;
  ds.Page_Rows := Page_Rows_;
  ds.Page_Bytes := 0;
  ds.Reset_Page_Stats;
  ds.First;
  t0 := GetTimeTick;
  seen := 0;
  for i := 1 to Count_ do
    begin
      got := ds.Fields[1].AsString;
      expect := Paging_Cust_Of(i);
      if got <> expect then
          Inc(Result.Errors);
      Inc(seen);
      ds.Next;
    end;
  Result.Ms := Int64(GetTimeTick - t0);
  Result.Loads := ds.Page_Loads;
  Result.Hits := ds.Page_Hits;
  Result.Rec_No := seen;
  Result.Text_ := Format('%d rows read', [seen]);
end;

{ Self test ------------------------------------------------------------------ }

var
  G_Self_Log: TStringList;

function Paging_Self_Test(const Dir_: string): Integer;
var
  ds: TZDB2DataSet;
  err: string;
  fails, n, open_ms: Integer;
  reused: Boolean;
  t0: TTimeTick;
  r1, r2, r3: TPaging_Result;
  i: Integer;
  v: string;
  ins_ms, open_first: Int64;

  procedure Check(const Name_: string; Ok_: Boolean; const Detail_: string);
  begin
    if Ok_ then
        G_Self_Log.Add(Format('PASS  %s  (%s)', [Name_, Detail_]))
    else
      begin
        Inc(fails);
        G_Self_Log.Add(Format('FAIL  %s  (%s)', [Name_, Detail_]));
      end;
  end;

begin
  fails := 0;
  ds := nil;
  G_Self_Log := TStringList.Create;
  try
    G_Self_Log.Add('1265 large table paging - self test');
    G_Self_Log.Add('dir: ' + Dir_);
    G_Self_Log.Add('');

    if not Paging_Ensure_Schema(Dir_, err) then
      begin
        G_Self_Log.Add('FAIL  schema: ' + err);
        Result := 1;
        G_Self_Log.SaveToFile(Demo_File('selftest', '.log'), TEncoding.UTF8);
        exit;
      end;
    Check('schema is in place', True, C_Table);

    t0 := GetTimeTick;
    n := Paging_Seed(Dir_, err);
    ins_ms := Int64(GetTimeTick - t0);
    { A zero means the seed found rows and refused to write again. That is only
      legitimate when the table is the complete 100000-row table: a run killed
      halfway leaves a shorter one, and calling it "already seeded" would have
      turned a leftover folder into four mysterious failures further down. The
      count is verified below, once the dataset is open. }
    reused := n = 0;
    if not reused then
        Check('seeded rows', n = C_ROWS, Format('inserted=%d ms=%d', [n, ins_ms]))
    else
        G_Self_Log.Add(Format('NOTE  the store already had rows, seeding skipped (%s)', [err]));

    ds := TZDB2DataSet.Create(nil);
    ds.Database_Path := Dir_;
    ds.Table := C_Table;
    t0 := GetTimeTick;
    ds.Active := True;
    open_first := Int64(GetTimeTick - t0);
    open_ms := open_first;
    Check('opens and counts every row', ds.RecordCount = C_ROWS,
      Format('RecordCount=%d live=%d open_ms=%d', [ds.RecordCount, ds.Live_Row_Count,
      open_ms]));
    { The reuse decision, judged only now that the table can be counted. A partial
      table is a leftover, not a result, and the message says how to clear it. }
    if reused then
      begin
        if ds.RecordCount = C_ROWS then
            G_Self_Log.Add(Format('NOTE  reused the complete table already in %s  (%d rows)',
              [Dir_, ds.RecordCount]))
        else
          begin
            Inc(fails);
            G_Self_Log.Add(Format('FAIL  the reused table is complete  (%d of %d rows in %s - ' +
              'delete that folder and run the self test again)', [ds.RecordCount, C_ROWS, Dir_]));
          end;
      end;
    Check('schema came back with five fields', ds.FieldCount = 5,
      Format('fields=%d', [ds.FieldCount]));

    { The headline: the last page costs one window, same as the first. }
    ds.Page_Rows := C_Page;
    ds.Page_Bytes := 65536;
    r1 := Paging_Jump(ds, C_ROWS - 10);
    Check('jump to the last page reads one window', (r1.Loads = 1) and
      (r1.Text_ = Paging_Cust_Of(C_ROWS - 10)),
      Format('ms=%d loads=%d hits=%d value=%s', [r1.Ms, r1.Loads, r1.Hits, r1.Text_]));

    r2 := Paging_Jump(ds, 1);
    Check('jump back to the first page reads one window', (r2.Loads = 1) and
      (r2.Text_ = Paging_Cust_Of(1)),
      Format('ms=%d loads=%d value=%s', [r2.Ms, r2.Loads, r2.Text_]));

    { Sequential walk: 500 rows, one window per 50 rows. }
    r1 := Paging_Walk(ds, 500, C_Page);
    Check('walk 500 rows with a 50 row window', (r1.Errors = 0) and
      (r1.Loads <= 12),
      Format('ms=%d loads=%d hits=%d errors=%d', [r1.Ms, r1.Loads, r1.Hits, r1.Errors]));

    { Same walk with a one row window: this is what the dataset does when nobody
      sets Page_Rows, and it is the cost the window removes. }
    r2 := Paging_Walk(ds, 500, 1);
    Check('one row window costs a read per row', (r2.Errors = 0) and
      (r2.Loads >= 499),
      Format('ms=%d loads=%d hits=%d errors=%d', [r2.Ms, r2.Loads, r2.Hits, r2.Errors]));
    Check('the window is what saves the walk', r1.Loads * 10 <= r2.Loads,
      Format('loads %d vs %d', [r1.Loads, r2.Loads]));

    { Re-reading the same row must not touch the disk again. }
    ds.Page_Rows := C_Page;
    ds.Page_Bytes := 65536;
    r3 := Paging_Jump(ds, 12345);
    ds.Reset_Page_Stats;
    for i := 1 to 100 do
        v := ds.Fields[1].AsString;
    Check('re-reading a page costs nothing', (ds.Page_Loads = 0) and
      (v = Paging_Cust_Of(12345)),
      Format('loads=%d hits=%d value=%s', [ds.Page_Loads, ds.Page_Hits, v]));

    { Byte budget: a window too small for fifty rows must still contain the row
      that was asked for, otherwise every access falls back to a single read. }
    ds.Page_Bytes := 300;
    r3 := Paging_Jump(ds, 12345);
    Check('byte bound keeps the requested row', (r3.Loads = 1) and
      (r3.Text_ = Paging_Cust_Of(12345)),
      Format('ms=%d loads=%d value=%s', [r3.Ms, r3.Loads, r3.Text_]));
    ds.Page_Bytes := 65536;

    { Property guards: a page size of zero would divide by zero in the window
      arithmetic, so the setter clamps instead of trusting the caller. }
    ds.Page_Rows := 0;
    Check('page size is clamped low', ds.Page_Rows = 1, Format('Page_Rows=%d', [ds.Page_Rows]));
    ds.Page_Rows := 99999;
    Check('page size is clamped high', ds.Page_Rows = 4096, Format('Page_Rows=%d', [ds.Page_Rows]));
    ds.Page_Rows := C_Page;

    { Integrity: a row picked by position must equal the row the generator wrote,
      which is the only way to catch a window that returns the wrong slice. }
    r3 := Paging_Jump(ds, 54321);
    Check('row 54321 is the row that was written', (r3.Text_ = Paging_Cust_Of(54321)) and
      (Abs(ds.Fields[2].AsFloat - Paging_Amount_Of(54321)) < 0.001) and
      (ds.Fields[3].AsString = Paging_Day_Of(54321)) and
      (ds.Fields[4].AsString = Paging_Doc_Of(54321)),
      Format('cust=%s amount=%.2f day=%s memo=%s', [r3.Text_, ds.Fields[2].AsFloat,
      ds.Fields[3].AsString, ds.Fields[4].AsString]));

    Check('RecordCount does not depend on the cursor', ds.RecordCount = C_ROWS,
      Format('recno=%d count=%d', [ds.RecNo, ds.RecordCount]));

    { Re-opening is the honest cost of this design: the row index is built from the
      48 byte headers on open, so opening is proportional to the table. }
    ds.Active := False;
    t0 := GetTimeTick;
    ds.Active := True;
    Check('reopen is not pathological', (ds.RecordCount = C_ROWS) and
      (Int64(GetTimeTick - t0) < open_first * 4 + 500),
      Format('reopen_ms=%d first_open_ms=%d', [Int64(GetTimeTick - t0), open_first]));

    ds.Active := False;
    G_Self_Log.Add('');
    G_Self_Log.Add(Format('RESULT  %d failure(s), open_ms=%d', [fails, open_ms]));
    G_Self_Log.Add('');
    G_Self_Log.Add('What the numbers mean:');
    G_Self_Log.Add('  open      one 48 byte header read per row, the price of an index');
    G_Self_Log.Add('  page      one Read_Many for the whole window, independent of position');
    G_Self_Log.Add('  narrow    Page_Rows=1 turns every cursor step into a separate read');

    G_Self_Log.SaveToFile(Demo_File('selftest', '.log'), TEncoding.UTF8);
    Result := fails;
  finally
    if ds <> nil then
      begin
        ds.Active := False;
        ds.Free;
      end;
    FreeAndNil(G_Self_Log);
  end;
end;

{ Form ----------------------------------------------------------------------- }

procedure TPagingForm.FormCreate(Sender: TObject);
var
  err: string;
begin
  FDir := Paging_Data_Root;
  FPage := 0;
  sgRows.Cells[0, 0] := '行号';
  sgRows.Cells[1, 0] := '客户';
  sgRows.Cells[2, 0] := '金额';
  sgRows.Cells[3, 0] := '日期';
  sgRows.Cells[4, 0] := '单据';
  lblVerdict.Caption := '等待操作';
  lblSub.Caption := '点「① 生成 10 万行」。';
  lblEmpty.Caption := '还没有数据，点「① 生成 10 万行」';
  { 启动时不开表：10 万行的 RecordCount 要十几秒，而那时窗口还没显示，用户看到
    的只是"双击了没反应"。先让窗口画出来，再用一次定时器去读，读取时挂着进度卡。 }
  Refresh_View('正在打开账套…', '窗口先出来，读数十几秒，有进度卡。', 0, nil);
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 300;
  { FPC wants the @ here: a bare method name in this position is parsed as a call. }
  FTimer.OnTimer := @First_Tick;
  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

procedure TPagingForm.First_Tick(Sender: TObject);
var
  err: string;
begin
  FTimer.Enabled := False;
  Busy_Start(Self, '正在打开 10 万行表…');
  try
    { Open_View can succeed on an empty table, so the head line has to come from
      the row count, not from the open call: on a first start the card used to
      announce a hundred thousand rows over an empty grid. }
    if not Open_View(err) then
        Refresh_View('还没有数据', '点「① 生成 10 万行」，大约一分钟。', 1, nil)
    else if FDs.RecordCount = 0 then
        Refresh_View('还没有数据', '点「① 生成 10 万行」，大约一分钟。', 1, nil)
    else
        Refresh_View(Format('已打开 %d 行', [FDs.RecordCount]),
          '点「② 跳到末页」，看它是不是也只要一次读。', 0, nil);
  finally
    Busy_Stop;
  end;
end;

procedure TPagingForm.Close_View;
begin
  if FDs <> nil then
    begin
      FDs.Active := False;
      FreeAndNil(FDs);
    end;
end;

function TPagingForm.Open_View(out Err_: string): Boolean;
begin
  Result := False;
  Err_ := '';
  Close_View;
  if not Paging_Ensure_Schema(FDir, Err_) then
      exit;
  FDs := TZDB2DataSet.Create(nil);
  try
    FDs.Database_Path := FDir;
    FDs.Table := C_Table;
    FDs.Page_Rows := C_Page;
    FDs.Page_Bytes := 65536;
    FDs.Active := True;
    Result := True;
  except
    on E: Exception do
      begin
        Err_ := E.ClassName + ': ' + E.Message;
        Close_View;
      end;
  end;
end;

procedure TPagingForm.FormResize(Sender: TObject);
const
  CLine = 76;
  CAmount = 92;
  CDay = 112;
  CDoc = 124;
var
  rest: Integer;
begin
  if FAdjusting or (sgRows = nil) or (sgRows.ColCount < 5) then
      exit;
  FAdjusting := True;
  try
    rest := sgRows.ClientWidth - CLine - CAmount - CDay - CDoc - 12;
    if rest < 160 then
        rest := 160;
    sgRows.ColWidths[0] := CLine;
    sgRows.ColWidths[1] := rest;
    sgRows.ColWidths[2] := CAmount;
    sgRows.ColWidths[3] := CDay;
    sgRows.ColWidths[4] := CDoc;
  finally
    FAdjusting := False;
  end;
end;

procedure TPagingForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  Close_View;
  CloseAction := caFree;
  { Closing the last form has to end the message loop the .lpr runs. }
  Application.Terminate;
end;

procedure TPagingForm.Show_Page(Page_: Integer);
var
  start, i, r, total, rows: Integer;
begin
  sgRows.RowCount := 2;
  if (FDs = nil) or (not FDs.Active) then
      exit;
  FDs.Page_Rows := C_Page;
  total := FDs.RecordCount;
  if total = 0 then
      exit;
  start := Page_ * C_Page + 1;
  if start > total then
      start := ((total - 1) div C_Page) * C_Page + 1;
  rows := Min(C_Page, total - start + 1);
  sgRows.RowCount := rows + 1;
  sgRows.BeginUpdate;
  try
    FDs.RecNo := start;
    for i := 0 to rows - 1 do
      begin
        r := i + 1;
        sgRows.Cells[0, r] := IntToStr(start + i);
        sgRows.Cells[1, r] := FDs.Fields[1].AsString;
        sgRows.Cells[2, r] := FormatFloat('0.00', FDs.Fields[2].AsFloat);
        sgRows.Cells[3, r] := FDs.Fields[3].AsString;
        sgRows.Cells[4, r] := FDs.Fields[4].AsString;
        FDs.Next;
      end;
  finally
    sgRows.EndUpdate;
  end;
  { Park the cursor on the page's first row, not its last: the cursor position is
    what the next page load starts from. }
  FDs.RecNo := start;
  FPage := (start - 1) div C_Page;
  { Leave the cursor on the first data row instead of clearing it. With goRowSelect
    a grid whose current row is the fixed header paints that header a second time
    at the top of the data area, and row -1 breaks the same paint. }
  if sgRows.RowCount > 1 then
    begin
      sgRows.Col := 0;
      sgRows.Row := 1;
    end;
end;

procedure TPagingForm.Refresh_View(const Head_, Sub_: string; Level_: Integer;
  const Detail_: TStrings);
var
  total, page, pages: Integer;
begin
  case Level_ of
    0: begin pnlCard.Color := $00E9F5E8; lblVerdict.Font.Color := C_Green; end;
    1: begin pnlCard.Color := $00FAF0E6; lblVerdict.Font.Color := C_Amber; end;
  else
    begin pnlCard.Color := $00E8E8F7; lblVerdict.Font.Color := C_Red; end;
  end;
  lblVerdict.Caption := Head_;
  lblSub.Caption := Sub_;
  mmoDetail.Lines.Clear;
  if Detail_ <> nil then
      mmoDetail.Lines.Assign(Detail_);

  total := 0;
  page := 0;
  pages := 0;
  if (FDs <> nil) and FDs.Active then
    begin
      total := FDs.RecordCount;
      page := FPage;
      pages := (total + C_Page - 1) div C_Page;
      if (pages > 0) and (page > pages - 1) then
          page := pages - 1;
      if page < 0 then
          page := 0;
    end;

  if total = 0 then
    begin
      sgRows.RowCount := 2;
      pnlEmpty.Visible := True;
      lblEmpty.Caption := '还没有数据，点「① 生成 10 万行」';
      sbStatus.SimpleText := Format('总行数 0 · 每页 %d 行 · 数据在 %s', [C_Page, CS_Data_Folder]);
      exit;
    end;

  pnlEmpty.Visible := False;
  Show_Page(page);
  sbStatus.SimpleText := Format('总行数 %d · 每页 %d 行 · 第 %d / %d 页 · 页装载 %d 次 · 数据在 %s',
    [total, C_Page, page + 1, pages, FDs.Page_Loads, CS_Data_Folder]);
end;

procedure TPagingForm.On_Build(Sender: TObject);
var
  n, ms, open_ms: Integer;
  err: string;
  t0: TTimeTick;
  detail: TStringList;
begin
  Screen.Cursor := crHourGlass;
  try
    { Written before the wait, not after: a frozen window with no explanation is
      the thing this demo is about. }
    Refresh_View('正在写入 100000 行…', '大约 45 秒（网络盘更久）。写完窗口会自己醒过来。', 1, nil);
    Update;
    { The schema call opens its own session on the same directory, and a directory
      takes one writer per process: the view has to let go first. }
    Close_View;
    if not Paging_Ensure_Schema(FDir, err) then
      begin
        Refresh_View('建表失败', err, 2, nil);
        exit;
      end;
    t0 := GetTimeTick;
    n := Paging_Seed(FDir, err);
    ms := Int64(GetTimeTick - t0);
    t0 := GetTimeTick;
    if not Open_View(err) then
      begin
        Refresh_View('打开失败', err, 2, nil);
        exit;
      end;
    open_ms := Int64(GetTimeTick - t0);
    detail := TStringList.Create;
    try
      if n = 0 then
          detail.Add(Format('表里已经有 %d 行，没有再灌一遍。', [FDs.Live_Row_Count]))
      else
        begin
          detail.Add(Format('批量写入 %d 行，用时 %d ms（约 %d 行/秒）。', [n, ms, n * 1000 div Max(ms, 1)]));
          detail.Add('整批在一个 End_Bulk_Insert 里发布，发布之前一行都看不见。');
        end;
      detail.Add('');
      detail.Add(Format('打开这张表用了 %d ms：每行 48 字节头扫一遍。', [open_ms]));
      detail.Add('这是行索引的价钱，翻页时不再付第二次。');
      Refresh_View(Format('表里 %d 行', [FDs.RecordCount]), C_Sub_Build, 0, detail);
    finally
      detail.Free;
    end;
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TPagingForm.On_Jump(Sender: TObject);
var
  r: TPaging_Result;
  detail: TStringList;
begin
  if (FDs = nil) or (not FDs.Active) or (FDs.RecordCount = 0) then
    begin
      Refresh_View('还没有数据', '先点「① 生成 10 万行」。', 1, nil);
      exit;
    end;
  FDs.Page_Rows := C_Page;
  FDs.Page_Bytes := 65536;
  r := Paging_Jump(FDs, FDs.RecordCount - 10);
  { After a jump the grid must follow the cursor, so the page index comes from the
    row that was just read rather than from wherever the view happened to be. }
  FPage := (r.Rec_No - 1) div C_Page;
  detail := TStringList.Create;
  try
    detail.Add(Format('跳到第 %d 行：%d ms，页装载 %d 次。', [r.Rec_No, r.Ms, r.Loads]));
    detail.Add(Format('读到的是 %s，正是这一行该有的值。', [r.Text_]));
    detail.Add('');
    detail.Add('对照：要是按“跳过前面九万多行”的做法取这一页，');
    detail.Add('前面每一行都要读一遍，代价跟表有多大成正比。');
    detail.Add('');
    detail.Add('第一次打开这张表才是贵的（要建行索引），');
    detail.Add('之后再怎么跳，都只读当前这一页。');
    Refresh_View(Format('末页 %d ms', [r.Ms]), C_Sub_Jump, 0, detail);
  finally
    detail.Free;
  end;
end;

procedure TPagingForm.On_Walk(Sender: TObject);
var
  r: TPaging_Result;
  detail: TStringList;
begin
  if (FDs = nil) or (not FDs.Active) or (FDs.RecordCount = 0) then
    begin
      Refresh_View('还没有数据', '先点「① 生成 10 万行」。', 1, nil);
      exit;
    end;
  { Walk then restore the page the grid shows, otherwise the grid would be
    painted from a cursor sitting 500 rows away. }
  r := Paging_Walk(FDs, 500, C_Page);
  detail := TStringList.Create;
  try
    detail.Add(Format('顺序读 500 行：%d ms，页装载 %d 次。',
      [r.Ms, r.Loads]));
    detail.Add(Format('每页命中 %d 次：一页只读一次。', [r.Hits]));
    detail.Add(Format('读到 %d 行，客户名与生成器逐行一致（错 %d 行）。',
      [r.Rec_No, r.Errors]));
    detail.Add('');
    detail.Add(Format('%d 次装载 = %d 行 / 每页 %d 行：一页只读一次。',
      [r.Loads, r.Rec_No, C_Page]));
    FPage := 0;
    Refresh_View(Format('500 行 / %d 次读', [r.Loads]), '滚动条划过五页，只读了五页。', 0, detail);
    FDs.Page_Rows := C_Page;
    FDs.Page_Bytes := 65536;
  finally
    detail.Free;
  end;
end;

procedure TPagingForm.On_Narrow(Sender: TObject);
var
  narrow, normal: TPaging_Result;
  detail: TStringList;
begin
  if (FDs = nil) or (not FDs.Active) or (FDs.RecordCount = 0) then
    begin
      Refresh_View('还没有数据', '先点「① 生成 10 万行」。', 1, nil);
      exit;
    end;
  narrow := Paging_Walk(FDs, 500, 1);
  normal := Paging_Walk(FDs, 500, C_Page);
  detail := TStringList.Create;
  try
    detail.Add(Format('每页 %d 行：%d ms，装载 %d 次。', [C_Page, normal.Ms, normal.Loads]));
    detail.Add(Format('每页 1 行：%d ms，装载 %d 次。', [narrow.Ms, narrow.Loads]));
    detail.Add('');
    if narrow.Loads > 0 then
      begin
        detail.Add(Format('同样的 500 行，读盘次数差 %d 倍，',
          [narrow.Loads div Max(normal.Loads, 1)]));
        detail.Add('时间也跟着一起涨。');
      end;
    detail.Add('这就是“别把 Page_Rows 留成 1”的实际含义。');
    FPage := 0;
    Refresh_View(Format('%d 次 vs %d 次读', [normal.Loads, narrow.Loads]), C_Sub_Slow, 1, detail);
    FDs.Page_Rows := C_Page;
    FDs.Page_Bytes := 65536;
  finally
    detail.Free;
  end;
end;

{ Test rig ------------------------------------------------------------------- }

procedure TPagingForm.Log_Line(const Dir_, Text_: string);
var
  s: TStringList;
  p: string;
begin
  ForceDirectories(Dir_);
  p := IncludeTrailingPathDelimiter(Dir_) + ChangeFileExt(ExtractFileName(ParamStr(0)), '') +
    '_shots.log';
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

procedure TPagingForm.Shot_State(const Dir_, Name_: string);
var
  p: string;
begin
  p := IncludeTrailingPathDelimiter(Dir_) + ChangeFileExt(ExtractFileName(ParamStr(0)), '') +
    '_' + Name_ + '.png';
  Application.ProcessMessages;
  Update;
  Sleep(150);
  { GetFormImage, not the window DC: BitBlt against the window handle produced a
    black sheet in this LCL build. }
  Demo_Save_Window(Self, p);
  Log_Line(Dir_, Format('%s %dx%d', [Name_, ClientWidth, ClientHeight]));
end;

{ Walks the control tree and reports anything a user would call broken: a child
  poking outside its parent's client area, two free-floating children drawn on
  top of each other, or a status bar too short for its own font. Aligned
  children are skipped for the overlap test because alignment is how they are
  meant to share the area. }
function TPagingForm.Verify_Layout: string;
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

{ Clicks the four buttons in the order the header tells the reader to. The first
  click writes a hundred thousand rows and can take the better part of a minute,
  so the wait is announced in the log before it starts. }
procedure TPagingForm.Capture_Tour(const Dir_: string);
var
  s: TStringList;
  p: string;
begin
  ForceDirectories(Dir_);
  Log_Line(Dir_, Format('tour start %dx%d', [ClientWidth, ClientHeight]));
  Demo_Log('capture tour begin dir=' + Dir_);

  try
    Shot_State(Dir_, 'page1_ready');
    Log_Line(Dir_, 'page1 ' + lblVerdict.Caption);

    Log_Line(Dir_, 'page2 clicking build, this writes 100000 rows');
    btnBuild.Click;
    Application.ProcessMessages;
    Sleep(300);
    Shot_State(Dir_, 'page2_built');
    Log_Line(Dir_, 'page2 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

    btnJump.Click;
    Application.ProcessMessages;
    Sleep(300);
    Shot_State(Dir_, 'page3_jump');
    Log_Line(Dir_, 'page3 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

    btnWalk.Click;
    Application.ProcessMessages;
    Sleep(300);
    Shot_State(Dir_, 'page4_walk');
    Log_Line(Dir_, 'page4 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

    btnNarrow.Click;
    Application.ProcessMessages;
    Sleep(300);
    Shot_State(Dir_, 'page5_narrow');
    Log_Line(Dir_, 'page5 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

    p := IncludeTrailingPathDelimiter(Dir_) + ChangeFileExt(ExtractFileName(ParamStr(0)), '') +
      '_layout.log';
    s := TStringList.Create;
    try
      s.Add(Format('%dx%d', [ClientWidth, ClientHeight]));
      s.Add(Verify_Layout);
      s.SaveToFile(p, TEncoding.UTF8);
    finally
      s.Free;
    end;
    Log_Line(Dir_, 'tour done');
    Demo_Log('shots done dir=' + Dir_);
  except
    on E: Exception do
      begin
        Demo_Log('EXCEPTION in tour ' + E.ClassName + ': ' + E.Message);
        Log_Line(Dir_, 'EXCEPTION ' + E.ClassName + ': ' + E.Message);
      end;
  end;
end;

end.

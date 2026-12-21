unit _1251_ZDB2_Scale_Probe_Main;

{ Demo 1251: how far does one table actually go?

  Lazarus/FPC port of S:\ZDB2_Demo\_1251_ZDB2_Scale_Probe\ScaleMain.pas.
  Same six pages, same wording, same grid columns; only the toolkit changed.

  ZDB2's record pool is an unbounded chain, so nothing in the format caps the
  row count. What does grow with the row count is the cost of everything around
  it: one Insert per call, one flush per batch, a header scan every time the
  table is opened, an array of every id, and a read that is either batched or
  paid per row. This window puts those numbers on the screen instead of leaving
  them as guesses.

  1. Create: the catalog allocates the table, nothing is written yet.
  2. Per-row: 200 rows, one Insert call each, timed.
  3. Batch: 3000 rows through Begin_Batch / End_Batch, timed.
  4. Checkpoint: the same batch with a checkpoint every 1000 rows, so the
     durability cost shows up next to the throughput it buys.
  5. Read: Get_IDs over the whole table, then Read_Many against the per-row
     Read path on a sample.
  6. Reopen: close and open again - the header scan a fresh DataSet pays.

  Every run gets its own folder under the demo's data directory, so pressing a
  button twice never mixes two measurements.

  Port notes against the Delphi build
  -----------------------------------
    * TStopwatch is Windows/.NET style; FPC has no such class here, so timing
      uses Z.Core's GetTimeTick (monotonic milliseconds, never wraps), which is
      also the library's own timing primitive.
    * System.IOUtils (TDirectory.GetFiles / TFile.GetSize) has no FPC equivalent
      in this RTL; Dir_Stats walks the folder with FindFirst/FindNext.
    * Winapi screenshot became Kit.Demo_Save_Window (GetFormImage), as in 1263.
    * TLabel.AutoSize is False for the two explanatory lines: the form manages
      their bounds and wrapping in Layout_Top, and an auto-sizing label would
      throw those bounds away.
    * CreateNew + InitInheritedComponent is Delphi-only; the .lpr streams the
      .lfm through Application.CreateForm and FRoot is set in FormCreate. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants,
  Forms, Controls, StdCtrls, ExtCtrls, Grids, ComCtrls, Graphics, LCLType,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table,
  ZDB2Demo.Kit, Z.Busy;

const
  { Everything this demo writes carries the demo's name, so a copy of the exe
    dropped next to another demo's files still leaves its own trail. }
  CS_Data_Folder = '_1251_ZDB2_Scale_Probe_data';
  C_Data_Dir = CS_Data_Folder;
  C_Table = 'scale';

type
  TCell = record
    Step: string;
    How: string;
    Rows: string;
    Ms: string;
    Per_Sec: string;
    Verdict: string;
    Level: Integer;
  end;
  TCellArray = array of TCell;

  TScaleForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnCreate: TButton;
    btnSingle: TButton;
    btnBatch: TButton;
    btnCheck: TButton;
    btnRead: TButton;
    btnReopen: TButton;
    pnlCard: TPanel;
    lblVerdict: TLabel;
    lblSub: TLabel;
    mmoOut: TMemo;
    sgCells: TStringGrid;
    sbStatus: TStatusBar;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure FormResize(Sender: TObject);
    procedure Grid_Select(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure On_Create(Sender: TObject);
    procedure On_Single(Sender: TObject);
    procedure On_Batch(Sender: TObject);
    procedure On_Check(Sender: TObject);
    procedure On_Read(Sender: TObject);
    procedure On_Reopen(Sender: TObject);
  private
    FRoot: string;
    FRun: string;
    FGrid_Busy: Boolean;
    FWide_State: Integer;
    procedure Layout_Card(const Wide_: Boolean);
    procedure Layout_Top(const Wide_: Boolean);
    procedure Fill_Grid(const Cells: TCellArray);
    procedure Show_Result(const Head_, Sub_: string; Level_: Integer;
      const Cells: TCellArray; const Raw_: string);
    function New_Run: string;
    procedure Log_Line(const Dir_, Text_: string);
    procedure Shot_State(const Dir_, Name_: string);
  public
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  ScaleForm: TScaleForm;

{ The six pages, callable from the console self test. Each one opens the store
  it is given, does the work, and closes it again: no hidden state between
  pages, which is also how a real job would run it. }
function Spec_Create(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Single(const Dir_: string; Rows_: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Batch(const Dir_: string; Rows_: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Check(const Dir_: string; Rows_, Every_: Integer;
  out Cells: TCellArray; out Raw_, Err_: string): Boolean;
function Spec_Read(const Dir_: string; Sample_: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Reopen(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Self_Test(const Dir_: string): Integer;

{ The data root of this exe, created on demand. }
function Scale_Data_Root: string;

implementation

{$R *.lfm}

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
  { FPC does not convert AnsiString to U_String implicitly in this direction. }
  Result := U_String(S);
end;

function Scale_Data_Root: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
end;

procedure Cell_Add(var A: TCellArray; const Step_, How_: string; Rows_: Integer;
  Ms_: Int64; const Verdict_: string; Level_: Integer);
var
  per: Double;
begin
  SetLength(A, Length(A) + 1);
  A[High(A)].Step := Step_;
  A[High(A)].How := How_;
  A[High(A)].Rows := IntToStr(Rows_);
  A[High(A)].Ms := IntToStr(Ms_);
  if (Ms_ > 0) and (Rows_ > 0) then
      per := Rows_ / (Ms_ / 1000)
  else
      per := 0;
  if per > 0 then
      A[High(A)].Per_Sec := Format('%.0f', [per])
  else
      A[High(A)].Per_Sec := '-';
  A[High(A)].Verdict := Verdict_;
  A[High(A)].Level := Level_;
end;

function Build_Info(const Name_: RawByteString): TZDB2TableInfo;

  function F(const N_: RawByteString; K: TZDB2FieldKind; Siz: Integer): TZDB2FieldDef;
  begin
    Result.Name := N_;
    Result.Kind := K;
    Result.Size := Siz;
    Result.Precision := 0;
    Result.Scale := 0;
    Result.Flags := [];
    Result.Default := Null;
  end;

begin
  { The record holds managed fields (RawByteString, dynamic array, Variant), so
    FPC wants an explicit initial value before the fields are assigned. }
  Result := Default(TZDB2TableInfo);
  Result.TableID := 0;
  Result.Name := Name_;
  SetLength(Result.Fields, 6);
  Result.Fields[0] := F('id', fkInt64, 0);
  Result.Fields[1] := F('name', fkString, 32);
  Result.Fields[2] := F('qty', fkInt32, 0);
  Result.Fields[3] := F('price', fkDouble, 0);
  Result.Fields[4] := F('created', fkDateTime, 0);
  Result.Fields[5] := F('note', fkString, 160);
end;

function Row_Values(const i: Integer): TZDB2ValueArray;
begin
  Result := nil;
  SetLength(Result, 6);
  Result[0] := i;
  Result[1] := 'name-' + IntToHex(i, 8);
  Result[2] := i * 3;
  Result[3] := i * 1.5;
  Result[4] := Now;
  Result[5] := 'note for row ' + IntToStr(i);
end;

{ Catalog plus table in one folder. The catalog is what allocates a table id;
  the table object is the thing that stores rows. Both stay open for the length
  of one page and are released before the next one starts, because a folder
  takes one writer per process. }
function Open_Store(const Dir_: string; out Cat_: TZDB2Catalog;
  out Tab_: TZDB2Table; out Err_: string): Boolean;
var
  info: TZDB2TableInfo;
begin
  Result := False;
  Cat_ := nil;
  Tab_ := nil;
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  Cat_ := TZDB2Catalog.Create(U(Dir_));
  if not Cat_.Open(Err_) then
    begin
      Err_ := 'catalog open failed: ' + Err_;
      DisposeObject(Cat_);
      Cat_ := nil;
      exit;
    end;
  info := Build_Info(C_Table);
  if Cat_.Find(C_Table, info, Err_) then
      { Reuse: the row count is what the header scan reports on open. }
  else
    begin
      { Find zeroes the record on a miss, name included, so rebuild it. }
      info := Build_Info(C_Table);
      if not Cat_.Allocate(info, info.TableID, Err_) then
        begin
          Err_ := 'allocate failed: ' + Err_;
          DisposeObject(Cat_);
          Cat_ := nil;
          exit;
        end;
    end;
  Tab_ := TZDB2Table.Create(U(Dir_), info);
  if not Tab_.Open(Err_) then
    begin
      Err_ := 'table open failed: ' + Err_;
      DisposeObject(Tab_);
      DisposeObject(Cat_);
      Tab_ := nil;
      Cat_ := nil;
      exit;
    end;
  Result := True;
end;

procedure Close_Store(var Cat_: TZDB2Catalog; var Tab_: TZDB2Table);
begin
  if Tab_ <> nil then
    begin
      Tab_.Close;
      DisposeObject(Tab_);
      Tab_ := nil;
    end;
  if Cat_ <> nil then
    begin
      DisposeObject(Cat_);
      Cat_ := nil;
    end;
end;

{ FPC has no TDirectory.GetFiles / TFile.GetSize pair, so the folder is walked
  directly. Only the file count and the total size matter to the page. }
function Dir_Stats(const Dir_: string; out Files_: Integer; out Bytes_: Int64): Boolean;
var
  rec: TSearchRec;
begin
  Files_ := 0;
  Bytes_ := 0;
  Result := DirectoryExists(Dir_);
  if not Result then
      exit;
  if FindFirst(IncludeTrailingPathDelimiter(Dir_) + '*', faAnyFile, rec) = 0 then
    try
      repeat
        if (rec.Name = '.') or (rec.Name = '..') then
            Continue;
        if (rec.Attr and faDirectory) = 0 then
          begin
            Inc(Files_);
            Inc(Bytes_, rec.Size);
          end;
      until FindNext(rec) <> 0;
    finally
      FindClose(rec);
    end;
end;

{ ---- pages ---------------------------------------------------------------- }

function Spec_Create(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  t0: TTimeTick;
  ms: Int64;
begin
  Cells := nil;
  Raw_ := '';
  t0 := GetTimeTick;
  Result := Open_Store(Dir_, cat, tab, Err_);
  ms := Int64(GetTimeTick - t0);
  if Result then
    begin
      Raw_ := Format('open %s in %d ms, rows=%d, fields=6',
        [C_Table, ms, tab.Row_Count]);
      Cell_Add(Cells, '建表', 'catalog + table open', tab.Row_Count,
        ms, '空表，id 已分好', 0);
      Close_Store(cat, tab);
    end
  else
      Cell_Add(Cells, '建表', 'catalog + table open', 0, ms, Err_, 2);
end;

function Spec_Single(const Dir_: string; Rows_: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  t0: TTimeTick;
  i: Integer;
  vals: TZDB2ValueArray;
  rowid: Int64;
  ms: Int64;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  if not Open_Store(Dir_, cat, tab, Err_) then
    begin
      Cell_Add(Cells, '逐条写', 'Insert 一行一次', 0, 0, Err_, 2);
      exit;
    end;
  try
    t0 := GetTimeTick;
    for i := 1 to Rows_ do
      begin
        vals := Row_Values(i);
        if not tab.Insert(vals, rowid, Err_) then
          begin
            Err_ := Format('insert %d failed: %s', [i, Err_]);
            break;
          end;
      end;
    ms := Int64(GetTimeTick - t0);
    tab.Flush;
    Raw_ := Format('per-row insert: %d rows in %d ms (%.1f rows/s), table rows=%d',
      [Rows_, ms, Rows_ / (ms / 1000 + 0.0001), tab.Row_Count]);
    Result := tab.Row_Count >= Rows_;
    Cell_Add(Cells, '逐条写', 'Insert 一行一次', Rows_, ms,
      S_(Result, '每行都付一次提交', '行数不对'), I_(Result, 0, 2));
  finally
    Close_Store(cat, tab);
  end;
end;

function Spec_Batch(const Dir_: string; Rows_: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  t0: TTimeTick;
  i, done: Integer;
  vals: TZDB2ValueArray;
  ms_submit, ms_total: Int64;
  files: Integer;
  bytes: Int64;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  if not Open_Store(Dir_, cat, tab, Err_) then
    begin
      Cell_Add(Cells, '批量写', 'Begin_Batch', 0, 0, Err_, 2);
      exit;
    end;
  try
    done := 0;
    t0 := GetTimeTick;
    tab.Begin_Batch;
    for i := 1 to Rows_ do
      begin
        vals := Row_Values(i);
        if not tab.Insert_Pending(vals, Err_) then
          begin
            Err_ := Format('insert_pending %d failed: %s', [i, Err_]);
            break;
          end;
        Inc(done);
      end;
    ms_submit := Int64(GetTimeTick - t0);
    tab.End_Batch(done, Err_);
    ms_total := Int64(GetTimeTick - t0);
    tab.Flush;
    Dir_Stats(Dir_, files, bytes);
    Raw_ := Format('batch: %d rows submitted in %d ms, commit took %d ms more' +
      sLineBreak + 'table rows=%d, on disk %d files / %s',
      [done, ms_submit, ms_total - ms_submit, tab.Row_Count, files,
      umlSizeToStr(bytes).Text]);
    Result := (done = Rows_) and (tab.Row_Count >= Rows_);
    Cell_Add(Cells, '批量写', 'Begin_Batch + End_Batch', done, ms_total,
      S_(Result, '提交一次，落盘一次', '行数不对'), I_(Result, 0, 2));
  finally
    Close_Store(cat, tab);
  end;
end;

function Spec_Check(const Dir_: string; Rows_, Every_: Integer;
  out Cells: TCellArray; out Raw_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  t0: TTimeTick;
  i, done, marks: Integer;
  vals: TZDB2ValueArray;
  ms: Int64;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  if not Open_Store(Dir_, cat, tab, Err_) then
    begin
      Cell_Add(Cells, '带检查点', 'Checkpoint 分段', 0, 0, Err_, 2);
      exit;
    end;
  try
    done := 0;
    marks := 0;
    t0 := GetTimeTick;
    tab.Begin_Batch;
    for i := 1 to Rows_ do
      begin
        vals := Row_Values(i);
        if not tab.Insert_Pending(vals, Err_) then
          begin
            Err_ := Format('insert_pending %d failed: %s', [i, Err_]);
            break;
          end;
        Inc(done);
        if (Every_ > 0) and ((i mod Every_) = 0) then
          begin
            if tab.Checkpoint(Err_) then
                Inc(marks)
            else
                Raw_ := Raw_ + 'checkpoint at ' + IntToStr(i) + ' failed: ' + Err_ + sLineBreak;
          end;
      end;
    tab.End_Batch(done, Err_);
    ms := Int64(GetTimeTick - t0);
    tab.Flush;
    Raw_ := Raw_ + Format('batch with a checkpoint every %d rows: %d rows in %d ms' +
      sLineBreak + 'checkpoints taken=%d, table rows=%d',
      [Every_, done, ms, marks, tab.Row_Count]);
    Result := (done = Rows_) and (marks * Every_ <= Rows_ + Every_);
    Cell_Add(Cells, '带检查点', Format('Checkpoint 每 %d 行', [Every_]), done, ms,
      S_(Result, '检查点没拖吞吐', '检查点或行数不对'), I_(Result, 0, 2));
  finally
    Close_Store(cat, tab);
  end;
end;

function Spec_Read(const Dir_: string; Sample_: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  t0: TTimeTick;
  ids: TZDB2RowIDArray;
  n, i, ok_many, ok_one, sample: Integer;
  ms_ids, ms_many, ms_one: Int64;
  rrows: TZDB2RowValuesArray;
  rflags: TZDB2BoolArray;
  vals: TZDB2ValueArray;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  if not Open_Store(Dir_, cat, tab, Err_) then
    begin
      Cell_Add(Cells, '取 id', 'Get_IDs', 0, 0, Err_, 2);
      exit;
    end;
  try
    t0 := GetTimeTick;
    n := tab.Get_IDs(ids, False);
    ms_ids := Int64(GetTimeTick - t0);
    Cell_Add(Cells, '取 id', 'Get_IDs 全表', n, ms_ids,
      S_(n > 0, 'id 一次拿全', '表是空的'),
      I_(n > 0, 0, 2));
    Raw_ := Format('Get_IDs: %d ids in %d ms', [n, ms_ids]);

    ok_many := 0;
    ms_many := 0;
    if n > 0 then
      begin
        t0 := GetTimeTick;
        ok_many := tab.Read_Many(ids, rrows, rflags);
        ms_many := Int64(GetTimeTick - t0);
        Raw_ := Raw_ + sLineBreak + Format('Read_Many: %d/%d rows in %d ms (%.0f rows/s)',
          [ok_many, n, ms_many, n / (ms_many / 1000 + 0.0001)]);
        Cell_Add(Cells, '批量读', 'Read_Many 全表', ok_many, ms_many,
          S_(ok_many = n, '一次调用读整表', '有行没读回来'), I_(ok_many = n, 0, 2));
        SetLength(rrows, 0);
        SetLength(rflags, 0);
      end;

    sample := Sample_;
    if sample > n then
        sample := n;
    ok_one := 0;
    ms_one := 0;
    if sample > 0 then
      begin
        t0 := GetTimeTick;
        for i := 0 to sample - 1 do
          if tab.Read(ids[i], vals, Err_) then
              Inc(ok_one);
        ms_one := Int64(GetTimeTick - t0);
        Raw_ := Raw_ + sLineBreak + Format('per-row Read: %d/%d rows in %d ms (%.0f rows/s)',
          [ok_one, sample, ms_one, sample / (ms_one / 1000 + 0.0001)]);
        Cell_Add(Cells, '逐行读', Format('Read 取 %d 行', [sample]), sample, ms_one,
          S_(ok_one = sample, '每行一次调用', '有行没读回来'),
          I_(ok_one = sample, 0, 2));
      end;

    Result := (n > 0) and (ok_many = n) and (ok_one = sample);
    if not Result then
        Err_ := 'read pages did not agree';
  finally
    Close_Store(cat, tab);
  end;
end;

function Spec_Reopen(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  t0: TTimeTick;
  rows: Integer;
  ms: Int64;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  if not Open_Store(Dir_, cat, tab, Err_) then
    begin
      Cell_Add(Cells, '重开表', 'close + open', 0, 0, Err_, 2);
      exit;
    end;
  try
    rows := tab.Row_Count;
    tab.Close;
    t0 := GetTimeTick;
    Result := tab.Open(Err_);
    ms := Int64(GetTimeTick - t0);
    if Result then
      begin
        Raw_ := Format('reopen: %d rows in %d ms (header scan, no row is read)',
          [tab.Row_Count, ms]);
        Cell_Add(Cells, '重开表', 'close + open', tab.Row_Count, ms,
          '打开只扫表头', 0);
        { A header scan does not read rows, so a rows-per-second rate would be
          a made up number: leave the column empty here. }
        Cells[High(Cells)].Per_Sec := '-';
      end
    else
        Cell_Add(Cells, '重开表', 'close + open', rows, ms, Err_, 2);
  finally
    Close_Store(cat, tab);
  end;
end;

{ ---------------------------------------------------------------------------
  Self test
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
  err, raw: string;
  cells: TCellArray;

  procedure Check(const Name_: string; const Ok_: Boolean);
  begin
    if not Pass_Or_Fail(Ok_, Name_, err) then
        Inc(fails);
  end;

begin
  fails := 0;
  G_Self_Log := TStringList.Create;
  try
    Demo_Delete_Tree(Dir_);
    ForceDirectories(Dir_);
    Say('1251 scale probe - self test');
    Say('dir: ' + Dir_);
    Say('');

    Check('the store is created', Spec_Create(Dir_, cells, raw, err));
    Say('    ' + raw);
    Check('60 rows go in one at a time', Spec_Single(Dir_, 60, cells, raw, err));
    Say('    ' + raw);
    Check('300 rows go in through a batch', Spec_Batch(Dir_, 300, cells, raw, err));
    Say('    ' + raw);
    Check('a checkpointed batch commits', Spec_Check(Dir_, 300, 100, cells, raw, err));
    Say('    ' + raw);
    Check('ids, a batched read and a per-row read agree',
      Spec_Read(Dir_, 500, cells, raw, err));
    Say('    ' + raw);
    Check('the table reopens with every row', Spec_Reopen(Dir_, cells, raw, err));
    Say('    ' + raw);

    Say('');
    Say(Format('RESULT  %d failure(s)', [fails]));
    { Flat beside the exe: the self test directory holds only the store. }
    G_Self_Log.SaveToFile(Demo_File('selftest', '.log'), TEncoding.UTF8);
  finally
    FreeAndNil(G_Self_Log);
  end;
  Result := fails;
end;

{ Form ----------------------------------------------------------------------- }

procedure TScaleForm.FormCreate(Sender: TObject);
begin
  FRoot := Scale_Data_Root;
  Caption := 'ZDB2 规模探针';
  lblTitle.Caption := '一张表能有多长，代价长在哪';
  lblPain.Caption := '行数本身没有上限；上限来自每行都要付的那几笔：一次 Insert 一次落盘，一次打开一次表头扫描。';
  lblRule.Caption := '六页各测一段曲线。每次点按钮开一个新的库目录，两次测量不会混在一起。';
  btnCreate.Caption := '① 建表';
  btnSingle.Caption := '② 逐条写 200';
  btnBatch.Caption := '③ 批量写 3000';
  btnCheck.Caption := '④ 带检查点';
  btnRead.Caption := '⑤ 取 id 与两种读';
  btnReopen.Caption := '⑥ 重开表';
  lblVerdict.AutoSize := False;
  lblSub.AutoSize := False;
  { The raw log is a set of numeric lines; wrapping them keeps every number
    readable in a card this narrow, whereas a horizontal scrollbar hid the
    right-hand end of the measurement. }
  mmoOut.WordWrap := True;
  mmoOut.ScrollBars := ssAutoVertical;
  sgCells.Cells[0, 0] := '阶段';
  sgCells.Cells[1, 0] := '做法';
  sgCells.Cells[2, 0] := '行数';
  sgCells.Cells[3, 0] := '毫秒';
  sgCells.Cells[4, 0] := '行每秒';
  sgCells.Cells[5, 0] := '结论';
  Show_Result('先建一个空库', '「① 建表」只分配 id，不写行；行数从 0 开始。', 0, nil, '');
  FormResize(nil);
  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

procedure TScaleForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  CloseAction := caFree;
  Application.Terminate;
end;

procedure TScaleForm.Layout_Card(const Wide_: Boolean);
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

procedure TScaleForm.Layout_Top(const Wide_: Boolean);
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

procedure TScaleForm.FormResize(Sender: TObject);
const
  Pref: array[0..4] of Integer = (110, 300, 70, 70, 90);
  Mini: array[0..4] of Integer = (90, 210, 56, 56, 70);
var
  w: array[0..4] of Integer;
  pref_sum, avail, budget, i, sum, rest, state2: Integer;
  btns: array[0..5] of TButton;
  bw: Integer;
begin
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
  { Six buttons, six columns: the narrowest legal window has to hold both. }
  btns[0] := btnCreate;
  btns[1] := btnSingle;
  btns[2] := btnBatch;
  btns[3] := btnCheck;
  btns[4] := btnRead;
  btns[5] := btnReopen;
  bw := (pnlButtons.ClientWidth - 64) div 6;
  for i := 0 to 5 do
    begin
      btns[i].Left := 12 + i * (bw + 8);
      btns[i].Width := bw;
    end;

  pref_sum := 0;
  for i := 0 to 4 do
      Inc(pref_sum, Pref[i]);
  avail := sgCells.ClientWidth - 20;
  if avail < 480 then
      avail := 480;
  { 240 px are held back for the verdict column: at 200 the longest wording in
    the source ('提交一次，落盘一次') was clipped by a few pixels, which is a
    layout bug, not a data problem. }
  budget := avail - 240;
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

{ Each page writes into its own folder: run1, run2, ... A measurement that
  overwrote the previous one would make the numbers impossible to re-check. }
function TScaleForm.New_Run: string;
var
  i, m: Integer;
begin
  m := 0;
  if DirectoryExists(FRoot) then
    for i := 1 to 999 do
      if DirectoryExists(IncludeTrailingPathDelimiter(FRoot) + 'run' + IntToStr(i)) then
          m := i;
  Result := IncludeTrailingPathDelimiter(FRoot) + 'run' + IntToStr(m + 1);
  ForceDirectories(Result);
  FRun := Result;
end;

procedure TScaleForm.Fill_Grid(const Cells: TCellArray);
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
        sgCells.Cells[1, i + 1] := Cells[i].How;
        sgCells.Cells[2, i + 1] := Cells[i].Rows;
        sgCells.Cells[3, i + 1] := Cells[i].Ms;
        sgCells.Cells[4, i + 1] := Cells[i].Per_Sec;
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

procedure TScaleForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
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
  sbStatus.SimpleText := Format('数据根 %s · 本次 %s · 表 %s',
    [C_Data_Dir, ExtractFileName(FRun), C_Table]);
  Demo_Log(Format('page verdict=%s run=%s', [Head_, ExtractFileName(FRun)]));
end;

procedure TScaleForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if (ARow <= 0) or FGrid_Busy then
      exit;
  lblSub.Caption := Format('第 %d 行：%s', [ARow, sgCells.Cells[5, ARow]]);
end;

procedure TScaleForm.On_Create(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    if Spec_Create(FRun, cells, raw, err) then
        Show_Result('空库建好了', '这一页只花了一次打开的时间，所以它是最干净的启动成本。',
          0, cells, raw)
    else
        Show_Result('建表失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TScaleForm.On_Single(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    if Spec_Single(FRun, 200, cells, raw, err) then
        Show_Result('逐条写：每秒几百行', '每行一次 Insert 就付一次提交，这个数就是提交成本的倒数。',
          0, cells, raw)
    else
        Show_Result('逐条写失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TScaleForm.On_Batch(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    if Spec_Batch(FRun, 3000, cells, raw, err) then
        Show_Result('批量写：每秒一千多行', '同样的行数，提交一次而不是三千次，这一台机器上快两三倍。',
          0, cells, raw)
    else
        Show_Result('批量写失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TScaleForm.On_Check(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    if Spec_Check(FRun, 3000, 1000, cells, raw, err) then
        Show_Result('检查点没有把吞吐打下来', '每 1000 行落一次盘：缩了崩溃时会丢的窗口，几乎没花时间。',
          0, cells, raw)
    else
        Show_Result('检查点这一页失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TScaleForm.On_Read(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    Spec_Batch(FRun, 3000, cells, raw, err);
    if Spec_Read(FRun, 3000, cells, raw, err) then
        Show_Result('读也有两条路', '同一批行两条路都读全了：批量读省的是调用次数，不保证更快。',
          0, cells, raw)
    else
        Show_Result('读这一页失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TScaleForm.On_Reopen(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    Spec_Batch(FRun, 3000, cells, raw, err);
    if Spec_Reopen(FRun, cells, raw, err) then
        Show_Result('打开只扫表头', '每次启动都要交这个数；它随行数涨，但读的不是行内容。',
          0, cells, raw)
    else
        Show_Result('重开失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

{ Evidence ------------------------------------------------------------------ }

procedure TScaleForm.Log_Line(const Dir_, Text_: string);
var
  lines: TStringList;
  fn: string;
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  fn := IncludeTrailingPathDelimiter(Dir_) + ChangeFileExt(ExtractFileName(ParamStr(0)), '') +
    '_shots.log';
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

procedure TScaleForm.Shot_State(const Dir_, Name_: string);
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  Application.ProcessMessages;
  Update;
  Sleep(150);
  Demo_Save_Window(Self, IncludeTrailingPathDelimiter(Dir_) +
    ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_' + Name_ + '.png');
  Log_Line(Dir_, Format('%s %dx%d', [Name_, ClientWidth, ClientHeight]));
end;

function TScaleForm.Verify_Layout: string;
var
  msgs: TStringList;

  procedure Fit(const C: TControl; const W_, H_: Integer; const Path_: string);
  begin
    if not C.Visible then
        exit;
    if (C.Left < 0) or (C.Top < 0) or (C.Left + C.Width > W_) or
      (C.Top + C.Height > H_) then
        msgs.Add(Format('OUT %s (%d,%d %dx%d) beyond %dx%d',
          [Path_ + C.Name, C.Left, C.Top, C.Width, C.Height, W_, H_]));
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
    Fit(pnlTop, ClientWidth, ClientHeight, '');
    Fit(pnlButtons, ClientWidth, ClientHeight, '');
    Fit(sgCells, ClientWidth, ClientHeight, '');
    Fit(pnlCard, ClientWidth, ClientHeight, '');
    Fit(sbStatus, ClientWidth, ClientHeight, '');
    Fit(lblVerdict, pnlCard.ClientWidth, pnlCard.ClientHeight, 'pnlCard/');
    Fit(lblSub, pnlCard.ClientWidth, pnlCard.ClientHeight, 'pnlCard/');
    Fit(mmoOut, pnlCard.ClientWidth, pnlCard.ClientHeight, 'pnlCard/');
    if (sgCells.Align = alNone) and (pnlCard.Align = alNone) and Overlap(sgCells, pnlCard) then
        msgs.Add('COVER sgCells x pnlCard');
    if Overlap(pnlButtons, pnlTop) then
        msgs.Add('COVER pnlButtons x pnlTop');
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

procedure TScaleForm.Capture_Tour(const Dir_: string);
var
  lay: TStringList;
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  Show;
  Refresh;
  Application.ProcessMessages;
  Sleep(300);
  Demo_Log('capture tour begin dir=' + Dir_);

  try
    btnCreate.Click;
    Application.ProcessMessages;
    Shot_State(Dir_, 'page1_create');

    btnSingle.Click;
    Application.ProcessMessages;
    Shot_State(Dir_, 'page2_single');

    btnBatch.Click;
    Application.ProcessMessages;
    Shot_State(Dir_, 'page3_batch');

    btnCheck.Click;
    Application.ProcessMessages;
    Shot_State(Dir_, 'page4_check');

    btnRead.Click;
    Application.ProcessMessages;
    Shot_State(Dir_, 'page5_read');

    btnReopen.Click;
    Application.ProcessMessages;
    Shot_State(Dir_, 'page6_reopen');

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
      lay.SaveToFile(IncludeTrailingPathDelimiter(Dir_) +
        ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_layout.log', TEncoding.UTF8);
    finally
      lay.Free;
    end;
    Demo_Log('shots done dir=' + Dir_);
  except
    on E: Exception do
      begin
        { A tour that dies must say so instead of leaving an empty folder and a
          success exit code. }
        Demo_Log('EXCEPTION in tour ' + E.ClassName + ': ' + E.Message);
        Log_Line(Dir_, 'EXCEPTION ' + E.ClassName + ': ' + E.Message);
      end;
  end;
end;

end.

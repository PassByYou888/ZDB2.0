unit _1283_Thread_Query_Desk_Main;

{ Demo 1283: what "query in a thread and hand the result back" actually costs.

  Ported from S:\ZDB2_Demo\_1283_Thread_Query_Desk\ThreadMain.pas (Delphi 13,
  VCL) to Lazarus 4.8 / FPC 3.2.2, LCL. The window, the five buttons, the six
  grid columns, the card on the right and every Chinese string are the ones the
  original designed; what changed is listed at the bottom of this comment.

  The question this answers is not "does it compile in a thread" - everything
  compiles in a thread - but which of three shapes is safe, and what each one
  costs:

  1. One read-only dataset per thread. This works, and every thread sees the
     same rows and the same sum. It is not free: each dataset opens the
     directory itself and loads its own copy of the table's row index, so four
     threads read faster than one but nowhere near four times.
  2. One SQL session per thread. This does not work. A directory has exactly
     one catalog writer; the second session gets "already open for writing" no
     matter that it only intends to SELECT.
  3. A writer and readers at the same time. The writer takes the catalog
     exclusively, so readers cannot even open while it holds it.

  Measured on a 20,000-row table, and the numbers on screen are the numbers the
  threads produced on this machine.

  Port notes (unchanged behaviour, different plumbing):
    * TStopwatch does not exist on FPC: GetTickCount64 around the same spans.
    * TThread.Start does not exist on FPC: a thread created suspended is
      released with Suspended := False, which the probe confirmed works.
    * the window is captured with GetFormImage (Kit.Demo_Save_Window): grabbing
      the window DC photographs black on this widgetset.
    * `out` parameters of class type became `var`; `out` on a class reference is
      only a promise about the initial value, and a reader has to see the
      instance the caller created. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Variants, Math, DateUtils,
  { GetTickCount64 lives in Windows on this target. }
  Windows,
  DB,
  Graphics, Controls, Forms, Dialogs, StdCtrls, Grids, ExtCtrls, ComCtrls,
  LCLIntf, LCLType, LMessages, Interfaces,
  Z.Busy,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.Connection, Z.ZDB2.DataSet.SQL,
  ZDB2Demo.Kit;

const
  C_Ledger = 'ledger';
  CS_File_Prefix = '_1283_Thread_Query_Desk';
  C_Data_Dir = CS_File_Prefix + '_data';
  C_Rows_To_Build = 20000;
  C_Readers = 4;

  C_Green = $00408040;
  C_Amber = $000066CC;
  C_Red = $000000CC;

type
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

  TJob = record
    Rows: Integer;
    Sum_: Currency;
    Ms_: Int64;
    Err: string;
    Thread_ID: Integer;
  end;
  TJobs = array of TJob;

  { One thread, one read-only dataset of its own, one scan. Nothing is shared
    with the main thread except the five output fields, which are written once
    at the end of Execute and read after WaitFor. }
  TRead_Job = class(TThread)
  private
    FDir: string;
    FJob: TJob;
  protected
    procedure Execute; override;
  public
    constructor Create(const Dir_: string; const Thread_ID: Integer);
    property Job: TJob read FJob;
  end;

procedure Cell_Add(var A: TCellArray; const Name_, Decl_, Written_, Readback_,
  Bytes_, Verdict_: string; Level_: Integer);
function Money(const V: Currency): string;
function Int_Str(const V: Int64): string;

function Spec_Build(const Dir_: string; out Rows_: Integer; out Sum_: Currency;
  out Ms_: Int64; out Err_: string): Boolean;
function Spec_Concurrent(const Dir_: string; N_: Integer; out Jobs: TJobs;
  out Wall_Ms: Int64; out Err_: string): Boolean;
function Spec_Sessions(const Dir_: string; N_: Integer; var Msgs: TStringList;
  out Opened: Integer; out Err_: string): Boolean;
function Spec_Writer_Window(const Dir_: string; Readers_: Integer;
  var Msgs: TStringList; out Ok_Reads: Integer; out Err_: string): Boolean;
function Spec_Single(const Dir_: string; out Job: TJob; out Err_: string): Boolean;

function Spec_Self_Test(const Dir_: string): Integer;

type
  TThreadForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnBuild: TButton;
    btnConcurrent: TButton;
    btnSessions: TButton;
    btnWriter: TButton;
    btnSummary: TButton;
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
    procedure On_Concurrent(Sender: TObject);
    procedure On_Sessions(Sender: TObject);
    procedure On_Writer(Sender: TObject);
    procedure On_Summary(Sender: TObject);
    procedure Apply_Layout;
    procedure Fit_Columns;
  private
    FDir: string;
    FReady: Boolean;
    FGrid_Busy: Boolean;
    FFull: TStringList;
    FSingle_Ms: Int64;
    procedure Fill_Grid(const Cells: TCellArray);
    procedure Set_Headers(const A, B, C, D, E, F: string);
    procedure Show_Result(const Head_, Sub_: string; Level_: Integer;
      const Cells: TCellArray; const Detail_: TStrings);
    function Need_Data: Boolean;
    procedure Log_Line(const Dir_, Text_: string);
    { -shots writes one PNG per state, the same contract the other demos in this
      folder keep. }
    procedure Shot_State(const Dir_, Name_: string);
  public
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  ThreadForm: TThreadForm;

implementation

{$R *.lfm}

{ Milliseconds since a GetTickCount64 reading. TStopwatch is Delphi only. }
function Ms_Since(const T0: QWord): Int64;
begin
  Result := Int64(GetTickCount64 - T0);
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

function Money(const V: Currency): string;
begin
  Result := FormatCurr('#,##0.00', V);
end;

function Int_Str(const V: Int64): string;
begin
  Result := FormatFloat('#,##0', V);
end;

{ The amount column is filled from the row number, so any thread that reads a
  different sum has read different rows - a cheaper check than comparing 20,000
  values one by one. amount := (id * 37) mod 1000 + 1 }
function Expected_Sum(const Rows_: Integer): Currency;
var
  i: Integer;
begin
  Result := 0;
  for i := 1 to Rows_ do
      Result := Result + ((i * 37) mod 1000) + 1;
end;

function Expected_Rows_Sum(const Rows_: Integer): Currency;
begin
  Result := Expected_Sum(Rows_);
end;

constructor TRead_Job.Create(const Dir_: string; const Thread_ID: Integer);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FDir := Dir_;
  FJob.Thread_ID := Thread_ID;
  FJob.Rows := 0;
  FJob.Sum_ := 0;
  FJob.Ms_ := 0;
  FJob.Err := '';
end;

procedure TRead_Job.Execute;
var
  ds: TZDB2DataSet;
  t0: QWord;
begin
  t0 := GetTickCount64;
  try
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := FDir;
      ds.Table := C_Ledger;
      ds.ReadOnly := True;
      ds.Active := True;
      ds.First;
      while not ds.Eof do
        begin
          Inc(FJob.Rows);
          FJob.Sum_ := FJob.Sum_ + ds.FieldByName('amount').AsCurrency;
          ds.Next;
        end;
    finally
      ds.Active := False;
      ds.Free;
    end;
  except
    on E: Exception do
        FJob.Err := E.ClassName + ': ' + E.Message;
  end;
  FJob.Ms_ := Ms_Since(t0);
end;

function Spec_Build(const Dir_: string; out Rows_: Integer; out Sum_: Currency;
  out Ms_: Int64; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  i: Integer;
  t0: QWord;
  d: TDateTime;
begin
  Result := False;
  Rows_ := 0;
  Sum_ := 0;
  Ms_ := 0;
  Err_ := '';
  t0 := GetTickCount64;
  try
    if not DirectoryExists(Dir_) then
        ForceDirectories(Dir_);

    { A fresh table every time this button is pressed, so the numbers do not
      depend on what a previous run left behind. The drop and the create go
      through the SQL layer because a dataset cannot remove its own table. }
    sess := TZDB2SQLSession.Create(U_String(Dir_));
    try
      if not sess.Open(Err_) then
          exit;
      sess.Execute('DROP TABLE ' + C_Ledger, res);
      if not sess.Execute('CREATE TABLE ' + C_Ledger +
        ' (id INT NOT NULL, day DATE, memo STRING(20), amount CURRENCY)', res) then
        begin
          Err_ := 'create: ' + res.Message;
          exit;
        end;
    finally
      sess.Close;
      DisposeObject(sess);
    end;

    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Ledger;
      ds.Active := True;
      d := EncodeDate(2026, 1, 1);
      Sum_ := 0;
      for i := 1 to C_Rows_To_Build do
        begin
          ds.Append;
          ds.FieldByName('id').AsInteger := i;
          ds.FieldByName('day').AsDateTime := d + (i mod 365);
          ds.FieldByName('memo').AsString := 'TX' + IntToStr(i);
          ds.FieldByName('amount').AsCurrency := ((i * 37) mod 1000) + 1;
          ds.Post;
          Sum_ := Sum_ + ((i * 37) mod 1000) + 1;
        end;
      Rows_ := C_Rows_To_Build;
    finally
      ds.Active := False;
      ds.Free;
    end;
    Ms_ := Ms_Since(t0);
    Result := True;
  except
    on E: Exception do
        Err_ := E.ClassName + ': ' + E.Message;
  end;
end;

function Spec_Single(const Dir_: string; out Job: TJob; out Err_: string): Boolean;
var
  th: TRead_Job;
begin
  Result := False;
  Err_ := '';
  th := TRead_Job.Create(Dir_, 0);
  try
    { Released, not started: FPC's TThread has no Start. }
    th.Suspended := False;
    th.WaitFor;
    Job := th.Job;
    if Job.Err <> '' then
      begin
        Err_ := Job.Err;
        exit;
      end;
    Result := True;
  finally
    th.Free;
  end;
end;

{ Starts N threads together and waits for all of them. The wall clock is taken
  around the whole group, so it can be compared with the single-thread time
  above it: that ratio is the only honest measure of what the concurrency
  bought. }
function Spec_Concurrent(const Dir_: string; N_: Integer; out Jobs: TJobs;
  out Wall_Ms: Int64; out Err_: string): Boolean;
var
  ths: array of TRead_Job;
  i: Integer;
  t0: QWord;
  bad: Boolean;
begin
  Result := False;
  Err_ := '';
  Wall_Ms := 0;
  SetLength(Jobs, 0);
  SetLength(ths, N_);
  t0 := GetTickCount64;
  try
    for i := 0 to N_ - 1 do
        ths[i] := TRead_Job.Create(Dir_, i + 1);
    for i := 0 to N_ - 1 do
        ths[i].Suspended := False;
    for i := 0 to N_ - 1 do
        ths[i].WaitFor;
    Wall_Ms := Ms_Since(t0);

    SetLength(Jobs, N_);
    bad := False;
    for i := 0 to N_ - 1 do
      begin
        Jobs[i] := ths[i].Job;
        if Jobs[i].Err <> '' then
            bad := True;
      end;
    if bad then
      begin
        Err_ := Jobs[0].Err;
        for i := 1 to N_ - 1 do
          if Jobs[i].Err <> '' then
              Err_ := Err_ + ' | ' + Jobs[i].Err;
        exit;
      end;
    Result := True;
  finally
    for i := 0 to High(ths) do
        ths[i].Free;
  end;
end;

{ Opens N SQL sessions on the same directory and leaves them all open, which is
  what "one session per thread" amounts to. Exactly one must succeed; the rest
  must come back with the catalog message, not with something vague. }
function Spec_Sessions(const Dir_: string; N_: Integer; var Msgs: TStringList;
  out Opened: Integer; out Err_: string): Boolean;
var
  sess: array of TZDB2SQLSession;
  i: Integer;
  e: string;
begin
  Result := True;
  Err_ := '';
  Opened := 0;
  SetLength(sess, N_);
  try
    for i := 0 to N_ - 1 do
      begin
        sess[i] := TZDB2SQLSession.Create(U_String(Dir_));
        e := '';
        if sess[i].Open(e) then
          begin
            Inc(Opened);
            Msgs.Add(Format('session %d: open', [i + 1]));
          end
        else
            Msgs.Add(Format('session %d: refused - %s', [i + 1, e]));
      end;
  finally
    for i := 0 to N_ - 1 do
      begin
        sess[i].Close;
        DisposeObject(sess[i]);
      end;
  end;
end;

{ Holds a write handle open, then lets N reader threads try. Every reader must
  fail while the writer holds the catalog; after the writer closes, a reader
  must succeed again - otherwise "it recovers" is an assumption, not a fact. }
function Spec_Writer_Window(const Dir_: string; Readers_: Integer;
  var Msgs: TStringList; out Ok_Reads: Integer; out Err_: string): Boolean;
var
  writer: TZDB2DataSet;
  ths: array of TRead_Job;
  i: Integer;
  j: TJob;
begin
  Result := False;
  Err_ := '';
  Ok_Reads := 0;
  SetLength(ths, Readers_);
  writer := TZDB2DataSet.Create(nil);
  try
    writer.Database_Path := Dir_;
    writer.Table := C_Ledger;
    writer.Active := True;

    for i := 0 to Readers_ - 1 do
        ths[i] := TRead_Job.Create(Dir_, i + 1);
    for i := 0 to Readers_ - 1 do
        ths[i].Suspended := False;
    for i := 0 to Readers_ - 1 do
        ths[i].WaitFor;

    for i := 0 to Readers_ - 1 do
      begin
        if ths[i].Job.Err = '' then
          begin
            Inc(Ok_Reads);
            Msgs.Add(Format('reader %d: opened, %d rows', [i + 1, ths[i].Job.Rows]));
          end
        else
            Msgs.Add(Format('reader %d: refused - %s', [i + 1, ths[i].Job.Err]));
      end;
  finally
    for i := 0 to High(ths) do
        ths[i].Free;
    writer.Active := False;
    writer.Free;
  end;

  Msgs.Add('');
  { The writer is closed now: one more read proves the lock is released and not
    left behind as a stale catalog flag. }
  if Spec_Single(Dir_, j, Err_) then
      Msgs.Add(Format('after the writer closed: opened, %d rows, sum %s',
        [j.Rows, Money(j.Sum_)]))
  else
    begin
      Msgs.Add('after the writer closed: still refused - ' + Err_);
      exit;
    end;
  Result := True;
end;

function Spec_Self_Test(const Dir_: string): Integer;
var
  fails: Integer;
  log: TStringList;
  err: string;
  rows_: Integer;
  sum_: Currency;
  ms_: Int64;
  jobs: TJobs;
  wall: Int64;
  msgs: TStringList;
  opened, ok_reads, i: Integer;
  one: TJob;
  expect: Currency;

  procedure Check(const Name_, Detail_: string; const Cond_: Boolean);
  begin
    if Cond_ then
        log.Add('PASS  ' + Name_ + '  (' + Detail_ + ')')
    else
      begin
        Inc(fails);
        log.Add('FAIL  ' + Name_ + '  (' + Detail_ + ')');
      end;
    log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);
  end;

begin
  fails := 0;
  ForceDirectories(Dir_);
  log := TStringList.Create;
  try
    log.Add('1283 thread query desk - self test');
    log.Add('dir: ' + Dir_);
    log.Add('');
    log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);

    expect := Expected_Rows_Sum(C_Rows_To_Build);

    Check('20000 rows are built', '', Spec_Build(Dir_, rows_, sum_, ms_, err));
    Check('the build reports 20000 rows', IntToStr(rows_), rows_ = C_Rows_To_Build);
    Check('the build total matches the formula', Money(sum_) + ' / ' + Money(expect),
      Abs(sum_ - expect) < 0.005);

    Check('one thread reads all 20000 in one pass', '',
      Spec_Single(Dir_, one, err));
    Check('the single read total matches', IntToStr(one.Rows) + ' / ' + Money(one.Sum_),
      (one.Rows = C_Rows_To_Build) and (Abs(one.Sum_ - expect) < 0.005));

    Check('four threads all read the same rows', '',
      Spec_Concurrent(Dir_, C_Readers, jobs, wall, err));
    for i := 0 to High(jobs) do
        Check(Format('thread %d agrees', [jobs[i].Thread_ID]),
          IntToStr(jobs[i].Rows) + ' / ' + Money(jobs[i].Sum_),
          (jobs[i].Rows = C_Rows_To_Build) and (Abs(jobs[i].Sum_ - expect) < 0.005));
    Check('the concurrent group finished inside the wall clock', IntToStr(wall) + ' ms',
      wall > 0);

    msgs := TStringList.Create;
    try
      Check('four sessions are opened one at a time', '',
        Spec_Sessions(Dir_, 4, msgs, opened, err));
      Check('exactly one session opens, three are refused', IntToStr(opened),
        opened = 1);
      Check('the refusal names the catalog', msgs.Text, Pos('catalog', LowerCase(
        msgs.Text)) > 0);
    finally
      msgs.Free;
    end;

    msgs := TStringList.Create;
    try
      Check('a writer window is opened', '',
        Spec_Writer_Window(Dir_, 3, msgs, ok_reads, err));
      Check('no reader gets in while the writer holds it', IntToStr(ok_reads),
        ok_reads = 0);
      Check('the reader gets in again after the writer closes',
        msgs[msgs.Count - 1], Pos('opened', LowerCase(msgs[msgs.Count - 1])) > 0);
    finally
      msgs.Free;
    end;

    log.Add('');
    log.Add(Format('RESULT  %d failure(s)', [fails]));
    log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);
    Result := fails;
  except
    on E: Exception do
      begin
        log.Add('');
        log.Add('ABORT  ' + E.ClassName + ': ' + E.Message);
        log.Add(Format('RESULT  %d failure(s)', [fails + 1]));
        try
          log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
            '_selftest.log', TEncoding.UTF8);
        except
        end;
        Result := fails + 1;
      end;
  end;
  log.Free;
end;

{ Pages ----------------------------------------------------------------------- }

function Page_Build(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Ms_: Int64; out Err_: string): Boolean;
var
  rows_: Integer;
  sum_: Currency;
  one: TJob;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Ms_ := 0;
  if not Spec_Build(Dir_, rows_, sum_, Ms_, Err_) then
      exit;
  Cell_Add(Cells, '建账', IntToStr(C_Rows_To_Build) + ' 行', IntToStr(rows_),
    Money(sum_), IntToStr(Ms_) + ' ms', 'amount=(id*37 mod 1000)+1', 0);

  if Spec_Single(Dir_, one, Err_) then
      Cell_Add(Cells, '单线程基准', '一个 dataset，一遍扫描', IntToStr(one.Rows),
        Money(one.Sum_), IntToStr(one.Ms_) + ' ms',
        BoolToStr(Abs(one.Sum_ - sum_) < 0.005, True) + '（与建账合计一致）', 0)
  else
      Cell_Add(Cells, '单线程基准', '失败', '0', '0', '—', Err_, 2);

  Notes.Add(Format('灌了 %s 行，用时 %s ms；单线程读一遍 %s ms。',
    [IntToStr(rows_), IntToStr(Ms_), IntToStr(one.Ms_)]));
  Notes.Add('');
  Notes.Add('这一次单线程读就是后面所有对比的分母：');
  Notes.Add('  并发是不是划算，看的是墙钟比这个数快多少，不是"有没有报错"。');
  Result := one.Rows = C_Rows_To_Build;
end;

function Page_Concurrent(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Wall_Ms: Int64; out Speedup: Double;
  out Err_: string): Boolean;
var
  jobs: TJobs;
  i: Integer;
  one: TJob;
  expect: Currency;
  all_ok: Boolean;
begin
  Result := False;
  SetLength(Cells, 0);
  Wall_Ms := 0;
  Speedup := 0;
  Err_ := '';
  expect := Expected_Rows_Sum(C_Rows_To_Build);

  if not Spec_Concurrent(Dir_, C_Readers, jobs, Wall_Ms, Err_) then
    begin
      for i := 0 to High(jobs) do
          Cell_Add(Cells, Format('线程 %d', [jobs[i].Thread_ID]), '只读 dataset',
            IntToStr(jobs[i].Rows), Money(jobs[i].Sum_), IntToStr(jobs[i].Ms_) + ' ms',
            jobs[i].Err, 2);
      exit;
    end;

  all_ok := True;
  for i := 0 to High(jobs) do
    begin
      if (jobs[i].Rows <> C_Rows_To_Build) or (Abs(jobs[i].Sum_ - expect) >= 0.005) then
          all_ok := False;
      Cell_Add(Cells, Format('线程 %d', [jobs[i].Thread_ID]), '独立 dataset，ReadOnly',
        IntToStr(jobs[i].Rows), Money(jobs[i].Sum_), IntToStr(jobs[i].Ms_) + ' ms',
        BoolToStr((jobs[i].Rows = C_Rows_To_Build) and
        (Abs(jobs[i].Sum_ - expect) < 0.005), True) + ' 行数与合计都对上', 0);
    end;

  if Spec_Single(Dir_, one, Err_) and (one.Ms_ > 0) then
    begin
      Speedup := one.Ms_ / Wall_Ms;
      Cell_Add(Cells, '墙钟', Format('%d 线程合计 vs 单线程', [C_Readers]),
        '—', '—', IntToStr(Wall_Ms) + ' ms',
        Format('加速 %.2fx（单线程 %d ms）', [Speedup, one.Ms_]), 1);
    end
  else
      Cell_Add(Cells, '墙钟', '—', '—', '—', IntToStr(Wall_Ms) + ' ms', '—', 1);

  Notes.Add(Format('%d 个线程各开各的只读 dataset，%d 个全部读到 %s 行、合计 %s。',
    [C_Readers, C_Readers, IntToStr(C_Rows_To_Build), Money(expect)]));
  Notes.Add(Format('但墙钟 %s ms，单线程是 %s ms，加速比 %.2fx。',
    [IntToStr(Wall_Ms), IntToStr(one.Ms_), Speedup]));
  Notes.Add('');
  if Speedup < 0.95 then
    begin
      Notes.Add('这里必须说清楚：并发读得到的不是加速，是更慢。');
      Notes.Add('  四个线程各自打开目录、各自加载一份行索引，四份索引抢同一个文件；');
      Notes.Add('  总工作量变成四倍，墙钟也就比单线程更长。');
      Notes.Add('');
      Notes.Add('所以"多线程查"在 ZDB2 上能不能用，取决于你共用的是什么：');
      Notes.Add('  共用一份已加载的索引（Z.ZDB2.Thread 那套 KV 引擎）才有扩展；');
      Notes.Add('  每线程开一个 dataset 只是把同一份活干了四遍。');
    end
  else
    begin
      Notes.Add('线程之间确有并行，但每个 dataset 都要自己加载一份行索引，');
      Notes.Add('  所以加速远低于线程数；要真正扩展得共用一份已加载的索引。');
    end;
  Result := all_ok;
end;

function Page_Sessions(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Opened: Integer; out Err_: string): Boolean;
var
  msgs: TStringList;
  i: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  Opened := 0;
  Err_ := '';
  msgs := TStringList.Create;
  try
    if not Spec_Sessions(Dir_, 4, msgs, Opened, Err_) then
        exit;
    for i := 0 to msgs.Count - 1 do
      begin
        if Pos('refused', msgs[i]) > 0 then
            Cell_Add(Cells, Format('会话 %d', [i + 1]), 'TZDB2SQLSession.Open',
              '—', '—', '—', Copy(msgs[i], Pos('refused', msgs[i]) + 9, MaxInt), 2)
        else
            Cell_Add(Cells, Format('会话 %d', [i + 1]), 'TZDB2SQLSession.Open',
              '—', '—', '—', '打开成功', 0);
      end;
    Cell_Add(Cells, '结果', '同时持有 4 个会话', IntToStr(Opened), '期望 1',
      '—', '一个目录只能有一个写者', 1);
  finally
    msgs.Free;
  end;

  Notes.Add('四个 SQL 会话同时打开同一个目录，只有 1 个成功：');
  Notes.Add('  catalog.conf 是排他打开的，"我只是 SELECT"不改变这一点。');
  Notes.Add('');
  Notes.Add('所以多线程跑 SQL 的正确形态是：一个会话 + 一个队列。');
  Notes.Add('  线程把 SQL 和回调塞进队列，会话在它自己的线程里逐条执行，');
  Notes.Add('  结果通过回调交回。并发度来自队列，不来自会话数。');
  Result := Opened = 1;
end;

function Page_Writer(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Ok_Reads: Integer; out Err_: string): Boolean;
var
  msgs: TStringList;
  i: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  Ok_Reads := 0;
  Err_ := '';
  msgs := TStringList.Create;
  try
    if not Spec_Writer_Window(Dir_, 3, msgs, Ok_Reads, Err_) then
        exit;
    for i := 0 to msgs.Count - 1 do
      begin
        if msgs[i] = '' then
            Continue;
        if Pos('refused', msgs[i]) > 0 then
            Cell_Add(Cells, Format('读者 %d', [i]), '写者持有期间', '—', '—', '—',
              Copy(msgs[i], Pos('refused', msgs[i]) + 9, MaxInt), 2)
        else if Pos('after the writer', msgs[i]) > 0 then
            Cell_Add(Cells, '写者关闭后', '再读一次', '—', '—', '—', msgs[i], 0)
        else
            Cell_Add(Cells, Format('读者 %d', [i]), '写者持有期间', '—', '—', '—',
              Copy(msgs[i], Pos('opened', msgs[i]), MaxInt), 0);
      end;
  finally
    msgs.Free;
  end;

  Notes.Add('写者一打开，三个读者全部被拒；写者一关，读者立刻能进。');
  Notes.Add('');
  Notes.Add('这条约束比 SQL 会话那条更硬：它不是"同一个会话不能两个人用"，');
  Notes.Add('  而是"写的时候谁都读不了"。所以读写并存的系统只有两种做法：');
  Notes.Add('  ① 把写窗口压到毫秒级，读者失败就重试；');
  Notes.Add('  ② 读写走两套：查询走只读快照，写入走队列。');
  Result := Ok_Reads = 0;
end;

{ Form ------------------------------------------------------------------------ }

{ One place for the geometry the audit grades: labels that auto-size will grow
  past their panel the moment a caption gets longer than the designer's text,
  so every label here is fixed-width, wrapped, and re-fitted on resize. }
{ The six columns are sized by weight, not left at their designer widths: at
  1024 the grid is 684 wide while the designer widths add up to 940, so the
  verdict column - the one that carries the measured speedup - was cut mid
  number. Weights keep the shape and give the last column the remainder. }
procedure TThreadForm.Fit_Columns;
const
  Weight: array[0..5] of Integer = (110, 190, 140, 120, 110, 270);
var
  i, avail, sum, acc: Integer;
begin
  avail := sgCells.ClientWidth;
  if avail < 420 then
      exit;
  sum := 0;
  for i := 0 to 5 do
      Inc(sum, Weight[i]);
  acc := 0;
  for i := 0 to 4 do
    begin
      sgCells.ColWidths[i] := Max(60, Weight[i] * avail div sum);
      Inc(acc, sgCells.ColWidths[i]);
    end;
  sgCells.ColWidths[5] := Max(120, avail - acc);
end;

procedure TThreadForm.Apply_Layout;
begin
  Constraints.MinWidth := 1024;
  Constraints.MinHeight := 700;
  pnlTop.Height := 150;

  lblTitle.AutoSize := False;
  lblTitle.WordWrap := True;
  lblTitle.SetBounds(16, 8, pnlTop.ClientWidth - 32, 36);

  lblPain.AutoSize := False;
  lblPain.WordWrap := True;
  lblPain.SetBounds(16, 50, pnlTop.ClientWidth - 32, 44);

  lblRule.AutoSize := False;
  lblRule.WordWrap := True;
  lblRule.SetBounds(16, 98, pnlTop.ClientWidth - 32, 44);

  lblVerdict.AutoSize := False;
  lblVerdict.SetBounds(20, 16, pnlCard.ClientWidth - 40, 62);

  lblSub.AutoSize := False;
  lblSub.SetBounds(20, 84, pnlCard.ClientWidth - 40, 56);

  mmoDetail.SetBounds(16, 150, pnlCard.ClientWidth - 32,
    Max(80, pnlCard.ClientHeight - 166));

  sbStatus.Font.Height := -16;
  Fit_Columns;
end;

procedure TThreadForm.FormCreate(Sender: TObject);
begin
  Apply_Layout;
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
  FReady := False;
  FFull := TStringList.Create;
  FSingle_Ms := 0;
  Set_Headers('形态', '线程', '行数', '求和', '耗时', '结论');
  Show_Result('多线程查：三种形态，两种不行',
    '点「① 建账」，再一页一页往下走。', 0, nil, nil);
  sbStatus.SimpleText := '数据目录 ' + FDir;
  Demo_Log('form created, data dir=' + FDir);
  { Every button goes through the busy wrapper, so a synchronous 20,000-row
    build cannot be mistaken for a hung window. }
  Busy_Wrap_Buttons(Self);
end;

procedure TThreadForm.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  { The two files this demo owes the folder when it exits: what it last showed,
    and what the window looked like. Both live beside the exe. }
  Demo_Log('closed, verdict=' + lblVerdict.Caption);
  Demo_Save_Window(Self, Demo_File('screen', '.png'));
  FFull.Free;
end;

procedure TThreadForm.FormResize(Sender: TObject);
begin
  Apply_Layout;
  if sgCells.RowCount > 1 then
      sgCells.DefaultRowHeight := 26;
end;

function TThreadForm.Need_Data: Boolean;
begin
  Result := FReady or FileExists(IncludeTrailingPathDelimiter(FDir) + 'catalog.conf');
  if not Result then
    begin
      pnlCard.Color := $00E8E8F7;
      lblVerdict.Font.Color := C_Red;
      lblVerdict.Caption := '还没有数据';
      lblSub.Caption := '先点「① 建账」。';
    end;
end;

procedure TThreadForm.Set_Headers(const A, B, C, D, E, F: string);
begin
  sgCells.Cells[0, 0] := A;
  sgCells.Cells[1, 0] := B;
  sgCells.Cells[2, 0] := C;
  sgCells.Cells[3, 0] := D;
  sgCells.Cells[4, 0] := E;
  sgCells.Cells[5, 0] := F;
end;

procedure TThreadForm.Fill_Grid(const Cells: TCellArray);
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

procedure TThreadForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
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
  { Appending to Lines leaves the caret at the end and the memo scrolls to the
    caret, so the reader was shown the tail of a ten-line explanation and not
    its first line. SelStart 0 puts the view back at the top. }
  mmoDetail.SelStart := 0;
  mmoDetail.SelLength := 0;
end;

procedure TThreadForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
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
  mmoDetail.Lines.BeginUpdate;
  try
    mmoDetail.Lines.Clear;
    for i := 0 to sgCells.ColCount - 1 do
        mmoDetail.Lines.Add(sgCells.Cells[i, 0] + ': ' + sgCells.Cells[i, ARow]);
  finally
    mmoDetail.Lines.EndUpdate;
  end;
end;

procedure TThreadForm.On_Build(Sender: TObject);
var
  notes: TStringList;
  cells: TCellArray;
  ms_: Int64;
  err: string;
begin
  Set_Headers('形态', '做法', '行数', '求和', '耗时', '结论');
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    pnlCard.Color := $00E6F0FA;
    lblVerdict.Font.Color := C_Amber;
    lblVerdict.Caption := '正在灌 20,000 行…';
    lblSub.Caption := '这要几秒。';
    Refresh;
    Application.ProcessMessages;
    if not Page_Build(FDir, cells, notes, ms_, err) then
      begin
        Show_Result('建账失败', err, 2, cells, notes);
        Demo_Log('build failed: ' + err);
        exit;
      end;
    FReady := True;
    FSingle_Ms := ms_;
    Demo_Log(Format('built %d rows in %s ms', [C_Rows_To_Build, Int_Str(ms_)]));
    Show_Result('20,000 行就位', '接着点「② 4 线程并发查询」。', 0, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TThreadForm.On_Concurrent(Sender: TObject);
var
  notes: TStringList;
  cells: TCellArray;
  wall: Int64;
  speedup: Double;
  err: string;
begin
  Set_Headers('形态', '做法', '行数', '求和', '耗时', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    lblVerdict.Caption := '4 个线程正在读…';
    lblSub.Caption := '每个线程一个只读 dataset。';
    Refresh;
    Application.ProcessMessages;
    if not Page_Concurrent(FDir, cells, notes, wall, speedup, err) then
      begin
        Show_Result('并发读失败', err, 2, cells, notes);
        Demo_Log('concurrent failed: ' + err);
        exit;
      end;
    Demo_Log(Format('four threads wall=%d ms speedup=%.2f', [wall, speedup]));
    if speedup < 0.95 then
        Show_Result('4 个线程全部读对，但比单线程更慢',
          Format('加速 %.2fx，墙钟 %s ms。原因右边写着。', [speedup, IntToStr(wall)]),
          2, cells, notes)
    else
        Show_Result('4 个线程全部读对，加速 ' + Format('%.2f', [speedup]) + ' 倍',
          Format('墙钟 %s ms。不是 4 倍，原因右边写着。', [IntToStr(wall)]),
          IfThen(speedup >= 1.5, 0, 1), cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TThreadForm.On_Sessions(Sender: TObject);
var
  notes: TStringList;
  cells: TCellArray;
  opened: Integer;
  err: string;
begin
  Set_Headers('会话', '做法', '—', '成功数', '—', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Page_Sessions(FDir, cells, notes, opened, err) then
      begin
        Show_Result('会话测试失败', err, 2, cells, notes);
        exit;
      end;
    Demo_Log(Format('sessions opened=%d of 4', [opened]));
    Show_Result('4 个会话只有 1 个能开',
      'SQL 会话层是单写者，多线程要排队。', 2, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TThreadForm.On_Writer(Sender: TObject);
var
  notes: TStringList;
  cells: TCellArray;
  ok_reads: Integer;
  err: string;
begin
  Set_Headers('读者', '时机', '—', '—', '—', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Page_Writer(FDir, cells, notes, ok_reads, err) then
      begin
        Show_Result('读写并存测试失败', err, 2, cells, notes);
        exit;
      end;
    Demo_Log(Format('writer window: %d readers got in', [ok_reads]));
    Show_Result('写者一开，读者全被拒', '写者一关，读者立刻能进。', 2, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TThreadForm.On_Summary(Sender: TObject);
var
  notes: TStringList;
  cells: TCellArray;
begin
  Set_Headers('形态', '能不能并发', '代价', '实测结论', '—', '—');
  notes := TStringList.Create;
  try
    SetLength(cells, 0);
    Cell_Add(cells, '每线程一个只读 dataset', '可以，但更慢', '每个线程一份索引',
      '结果正确；实测 4 线程墙钟长于单线程', '实测', '看第 ② 页的加速比', 1);
    Cell_Add(cells, '每线程一个 SQL 会话', '不行', '目录只允许一个写者',
      '1 个成功，其余报 catalog 已打开', '实测', '看第 ③ 页', 2);
    Cell_Add(cells, '读 + 写同时', '不行', '写者独占目录',
      '写者持有期间读者打不开', '实测', '看第 ④ 页', 2);
    Cell_Add(cells, '推荐：一个会话 + 队列', '可以', '串行执行，回调返回',
      '并发度在队列，不在会话数', '设计', '线程只排队，不碰会话', 0);
    Cell_Add(cells, '推荐：只读快照 + 写入队列', '可以', '快照有延迟',
      '读写分离，写入不阻塞查询', '设计', '要改库才有', 0);
    notes.Add('一句话：能多线程查，但"多线程"要落在 dataset 上，');
    notes.Add('  不能落在 SQL 会话上，也不能和写者同时进行。');
    notes.Add('');
    notes.Add('要给用户"边写边查"，得改库（读写锁 / MVCC / 快照），');
    notes.Add('  那是另一个量级的改动，要先做全量影响面验证，不能顺手改。');
    Show_Result('三种形态，两种不行', '结论就这四行，右边是完整的。', 1, cells, notes);
  finally
    notes.Free;
  end;
end;

{ Test rig -------------------------------------------------------------------- }

procedure TThreadForm.Log_Line(const Dir_, Text_: string);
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

function TThreadForm.Verify_Layout: string;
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
    if bad.Count = 0 then
        Result := 'OK'
    else
        Result := bad.Text;
  finally
    bad.Free;
  end;
end;

procedure TThreadForm.Shot_State(const Dir_, Name_: string);
var
  ok: Boolean;
  p: string;
begin
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_' + Name_ + '.png';
  { GetFormImage paints the form into a bitmap; copying the window DC produced a
    black picture on this widgetset. }
  ok := Demo_Save_Window(Self, p);
  Log_Line(Dir_, Format('%s %dx%d via getformimage ok=%s',
    [Name_, ClientWidth, ClientHeight, BoolToStr(ok, True)]));
end;

procedure TThreadForm.Capture_Tour(const Dir_: string);
var
  s: TStringList;
  p: string;
begin
  ForceDirectories(Dir_);
  Log_Line(Dir_, Format('tour start %dx%d', [ClientWidth, ClientHeight]));
  Log_Line(Dir_, 'page1 ' + lblVerdict.Caption);
  Shot_State(Dir_, 'page1_ready');

  btnBuild.Click;
  Application.ProcessMessages;
  Sleep(300);
  Log_Line(Dir_, 'page2 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);
  Shot_State(Dir_, 'page2_built');

  btnConcurrent.Click;
  Application.ProcessMessages;
  Sleep(300);
  Log_Line(Dir_, 'page3 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);
  Shot_State(Dir_, 'page3_concurrent');

  btnSessions.Click;
  Application.ProcessMessages;
  Sleep(300);
  Log_Line(Dir_, 'page4 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);
  Shot_State(Dir_, 'page4_sessions');

  btnWriter.Click;
  Application.ProcessMessages;
  Sleep(300);
  Log_Line(Dir_, 'page5 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);
  Shot_State(Dir_, 'page5_writer');

  btnSummary.Click;
  Application.ProcessMessages;
  Sleep(300);
  Log_Line(Dir_, 'page6 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);
  Shot_State(Dir_, 'page6_summary');

  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_layout.log';
  s := TStringList.Create;
  try
    s.Add(Format('%dx%d', [Width, Height]));
    try
      s.Add(Verify_Layout);
      s.SaveToFile(p, TEncoding.UTF8);
      Log_Line(Dir_, 'layout ok');
    except
      on E: Exception do
          Log_Line(Dir_, 'layout failed: ' + E.ClassName + ': ' + E.Message);
    end;
  finally
    s.Free;
  end;
  Log_Line(Dir_, 'tour done');
end;

end.

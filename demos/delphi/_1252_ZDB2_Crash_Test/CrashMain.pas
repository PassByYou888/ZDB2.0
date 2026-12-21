unit CrashMain;

{ Demo 1252: what actually survives a crash.

  ZDB2 writes through a batch: rows go into a pending set, a checkpoint makes
  them durable, and the table header is written last. That order is what the
  recovery story rests on, and it can be checked instead of trusted. This window
  runs the checks in front of you:

  1. Write: 400 rows, a checkpoint every 100, and the row count each one covers.
  2. Reopen: open the store again and count what is really there.
  3. Torn page: a child process is killed inside a checkpoint; the parent then
     reopens and says whether the half written row survived (it must not).
  4. Corrupt bytes: a copy of the store gets junk written over the middle of its
     largest file; the copy is opened and the damage is reported as it is.
  5. Two writers: a second process tries to open the same folder while this one
     holds it, which is the lock that keeps one folder single writer.
  6. Files: what the store leaves on disk, name and size.

  Pages 3 and 5 need a second process, so the exe re-launches itself with a
  private switch; nothing is installed and no path is absolute. }

{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Z.Busy, 
  Winapi.Windows, Winapi.WinSpool, Winapi.Messages,
  System.SysUtils, System.Classes, System.Variants, System.Diagnostics, System.IOUtils,
  System.Types,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.Grids,
  Vcl.ExtCtrls, Vcl.ComCtrls, Vcl.Imaging.PngImage,
  Z.Core, Z.UnicodeMixedLib,
  Z.FragmentBuffer,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table;

const
  CS_File_Prefix = '_1252_ZDB2_Crash_Test';
  CS_Data_Folder = CS_File_Prefix + '_data';
  C_Data_Dir = CS_Data_Folder;
  C_Table = 'crash';
  { The child writes its last durable row count here, so the parent can compare
    the claim against what actually survived. }
  C_Mark_Name = CS_File_Prefix + '_mark.txt';

type
  TCell = record
    Step: string;
    How: string;
    Rows: string;
    Ms: string;
    Code: string;
    Verdict: string;
    Level: Integer;
  end;
  TCellArray = array of TCell;

  TCashForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnWrite: TButton;
    btnReopen: TButton;
    btnTorn: TButton;
    btnCorrupt: TButton;
    btnLock: TButton;
    btnFiles: TButton;
    pnlCard: TPanel;
    lblVerdict: TLabel;
    lblSub: TLabel;
    mmoOut: TMemo;
    sgCells: TStringGrid;
    sbStatus: TStatusBar;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormResize(Sender: TObject);
    procedure Grid_Select(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure On_Write(Sender: TObject);
    procedure On_Reopen(Sender: TObject);
    procedure On_Torn(Sender: TObject);
    procedure On_Corrupt(Sender: TObject);
    procedure On_Lock(Sender: TObject);
    procedure On_Files(Sender: TObject);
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
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  CashForm: TCashForm;

function Spec_Write(const Dir_: string; N, Every_: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Reopen(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Torn(const Dir_: string; N, Every_: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Corrupt(const Dir_: string; N: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Lock(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Files(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
function Spec_Self_Test(const Dir_: string): Integer;

{ Child processes: the exe re-launches itself with one of these switches. }
function Child_Writer(const Dir_: string): Integer;
function Child_Lock(const Dir_: string): Integer;

implementation

{$IFDEF FPC}
  {$R *.lfm}
{$ELSE}
  {$R *.dfm}
{$ENDIF}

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

procedure Cell_Add(var A: TCellArray; const Step_, How_: string; Rows_: Integer;
  Ms_: Int64; const Code_: string; const Verdict_: string; Level_: Integer);
begin
  SetLength(A, Length(A) + 1);
  A[High(A)].Step := Step_;
  A[High(A)].How := How_;
  A[High(A)].Rows := IntToStr(Rows_);
  A[High(A)].Ms := IntToStr(Ms_);
  A[High(A)].Code := Code_;
  A[High(A)].Verdict := Verdict_;
  A[High(A)].Level := Level_;
end;

{ Two experiments, one page: the second run's rows go under the first. }
function Concat_Cells(const A, B: TCellArray): TCellArray;
var
  i: Integer;
begin
  Result := A;
  for i := 0 to Length(B) - 1 do
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := B[i];
    end;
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
  Result.TableID := 0;
  Result.Name := Name_;
  SetLength(Result.Fields, 4);
  Result.Fields[0] := F('id', fkInt64, 0);
  Result.Fields[1] := F('name', fkString, 32);
  Result.Fields[2] := F('qty', fkInt32, 0);
  Result.Fields[3] := F('note', fkString, 96);
end;

function Row_Values(const i: Integer): TZDB2ValueArray;
begin
  SetLength(Result, 4);
  Result[0] := i;
  Result[1] := 'name-' + IntToHex(i, 8);
  Result[2] := i * 3;
  Result[3] := 'note for row ' + IntToStr(i);
end;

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
      { Reuse the table that is already there. }
  else
    begin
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

{ One process at a time: this is the same lock a second writer would hit. }
function Run_Self(const Args_: string; out Code_: Cardinal): Boolean;
var
  si: TStartupInfo;
  pi: TProcessInformation;
  cmd: string;
begin
  Code_ := Cardinal($FFFFFFFF);
  FillChar(si, SizeOf(si), 0);
  si.cb := SizeOf(si);
  si.dwFlags := STARTF_USESHOWWINDOW;
  si.wShowWindow := SW_HIDE;
  cmd := '"' + ExpandFileName(ParamStr(0)) + '" ' + Args_;
  Result := CreateProcess(nil, PChar(cmd), nil, nil, False, CREATE_NO_WINDOW,
    nil, nil, si, pi);
  if not Result then
      exit;
  try
    WaitForSingleObject(pi.hProcess, 120000);
    GetExitCodeProcess(pi.hProcess, Code_);
  finally
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
  end;
end;

{ Start the same exe, let it write for a moment, then kill it without warning:
  that is the power cut, and it is the only way to get a write torn in half. }
function Run_Self_Kill(const Args_: string; After_Ms: Cardinal;
  out Code_: Cardinal): Boolean;
var
  si: TStartupInfo;
  pi: TProcessInformation;
  cmd: string;
begin
  Code_ := Cardinal($FFFFFFFF);
  FillChar(si, SizeOf(si), 0);
  si.cb := SizeOf(si);
  si.dwFlags := STARTF_USESHOWWINDOW;
  si.wShowWindow := SW_HIDE;
  cmd := '"' + ExpandFileName(ParamStr(0)) + '" ' + Args_;
  Result := CreateProcess(nil, PChar(cmd), nil, nil, False, CREATE_NO_WINDOW,
    nil, nil, si, pi);
  if not Result then
      exit;
  try
    Sleep(After_Ms);
    if WaitForSingleObject(pi.hProcess, 0) = WAIT_TIMEOUT then
        TerminateProcess(pi.hProcess, 9);
    WaitForSingleObject(pi.hProcess, 5000);
    GetExitCodeProcess(pi.hProcess, Code_);
  finally
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
  end;
end;
function Biggest_File(const Dir_: string; out Name_: string; out Size_: Int64): Boolean;
var
  list: TStringDynArray;
  s: string;
  n: Int64;
begin
  Result := False;
  Name_ := '';
  Size_ := 0;
  if not DirectoryExists(Dir_) then
      exit;
  list := TDirectory.GetFiles(Dir_);
  for s in list do
    begin
      n := TFile.GetSize(s);
      if n > Size_ then
        begin
          Size_ := n;
          Name_ := s;
        end;
    end;
  Result := Name_ <> '';
end;

{ ---- pages ---------------------------------------------------------------- }

function Spec_Write(const Dir_: string; N, Every_: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  sw: TStopwatch;
  i, marks: Integer;
  vals: TZDB2ValueArray;
  ms: Int64;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  if not Open_Store(Dir_, cat, tab, Err_) then
    begin
      Cell_Add(Cells, '写', 'Begin_Batch', 0, 0, '-', Err_, 2);
      exit;
    end;
  try
    marks := 0;
    sw := TStopwatch.StartNew;
    tab.Begin_Batch;
    for i := 1 to N do
      begin
        vals := Row_Values(i);
        if not tab.Insert_Pending(vals, Err_) then
          begin
            Err_ := Format('insert_pending %d failed: %s', [i, Err_]);
            break;
          end;
        if (Every_ > 0) and ((i mod Every_) = 0) then
          begin
            if tab.Checkpoint(Err_) then
                Inc(marks)
            else
                Raw_ := Raw_ + 'checkpoint at ' + IntToStr(i) + ' failed: ' + Err_ + sLineBreak;
          end;
      end;
    tab.End_Batch(N, Err_);
    sw.Stop;
    ms := sw.ElapsedMilliseconds;
    Raw_ := Raw_ + Format('wrote %d rows with a checkpoint every %d' + sLineBreak +
      'checkpoints taken=%d, table rows=%d, %d ms',
      [N, Every_, marks, tab.Row_Count, ms]);
    Result := (tab.Row_Count >= N) and (marks > 0);
    Cell_Add(Cells, '写', Format('每 %d 行检查点', [Every_]), N, ms, '-',
      S_(Result, '每段都落过盘', '行数或检查点不对'), I_(Result, 0, 2));
    { The last checkpoint is the row count a crash is allowed to keep. }
    Cell_Add(Cells, '落盘点', '最后一个 MARK', marks * Every_, 0, '-',
      '崩溃后最多回退到这里', 1);
  finally
    Close_Store(cat, tab);
  end;
end;

function Spec_Reopen(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  sw: TStopwatch;
  ids: TZDB2RowIDArray;
  rows_v: TZDB2RowValuesArray;
  ok_v: TZDB2BoolArray;
  n, i, bad, got: Integer;
  maxid: Int64;
  ms: Int64;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  sw := TStopwatch.StartNew;
  if not Open_Store(Dir_, cat, tab, Err_) then
    begin
      sw.Stop;
      Cell_Add(Cells, '重开', 'open', 0, sw.ElapsedMilliseconds, '-', Err_, 2);
      exit;
    end;
  try
    n := tab.Get_IDs(ids, False);
    bad := 0;
    maxid := 0;
    got := 0;
    if n > 0 then
      begin
        got := tab.Read_Many(ids, rows_v, ok_v);
        for i := 0 to n - 1 do
          if ok_v[i] and (Length(rows_v[i]) = 4) and (VarToStr(rows_v[i][1]) <> '') then
            begin
              if rows_v[i][0] > maxid then
                  maxid := rows_v[i][0];
            end
          else
              Inc(bad);
      end;
    sw.Stop;
    ms := sw.ElapsedMilliseconds;
    Raw_ := Raw_ + Format('reopen: %d ids, %d read back, %d bad, max id=%d, %d ms' +
      sLineBreak + 'sync=%d safe flush=%d',
      [n, got, bad, maxid, ms, umlSyncHardware_Calls, Safe_Flush_Write_Count]);
    Result := (n > 0) and (bad = 0) and (maxid > 0);
    Cell_Add(Cells, '重开', 'Get_IDs + Read_Many', n, ms, '-',
      S_(Result, '行都在，没有坏行', '有坏行或没读到'), I_(Result, 0, 2));
    Cell_Add(Cells, '最大 id', '最后一行', maxid, 0, '-', '崩溃前的行号边界', 1);
  finally
    Close_Store(cat, tab);
  end;
end;

{ The child is killed inside the table write. Whatever it printed last is the
  last state it claimed; what the parent finds on reopen is the truth. }
{ The child writes rows until it is killed. The last mark it wrote down is the
  last state it could claim; the parent reopens and compares the claim with
  what actually survived, because a claim is not evidence. }
function Spec_Torn(const Dir_: string; N, Every_: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  cells0: TCellArray;
  raw0, err0: string;
  code: Cardinal;
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  ids: TZDB2RowIDArray;
  rows_v: TZDB2RowValuesArray;
  ok_v: TZDB2BoolArray;
  cnt, i, bad: Integer;
  ms: Int64;
  sw: TStopwatch;
  durable, mark: Int64;
  mark_fn: string;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  mark_fn := IncludeTrailingPathDelimiter(Dir_) + C_Mark_Name;

  if not Spec_Write(Dir_, N, Every_, cells0, raw0, err0) then
    begin
      Err_ := 'the base write failed: ' + err0;
      Cell_Add(Cells, '掐断', '先写一批', 0, 0, '-', Err_, 2);
      exit;
    end;
  durable := (N div Every_) * Every_;
  Raw_ := raw0 + sLineBreak;
  if FileExists(mark_fn) then
      DeleteFile(mark_fn);

  sw := TStopwatch.StartNew;
  if not Run_Self_Kill('-writer "' + Dir_ + '"', 900, code) then
    begin
      Err_ := 'the child process could not be started';
      Cell_Add(Cells, '掐断', '子进程', 0, 0, '-', Err_, 2);
      exit;
    end;
  sw.Stop;
  ms := sw.ElapsedMilliseconds;

  mark := 0;
  if FileExists(mark_fn) then
      mark := StrToInt64Def(Trim(TFile.ReadAllText(mark_fn)), 0);
  Raw_ := Raw_ + Format('the child wrote for %d ms, then was killed; exit code %d' +
    sLineBreak + 'its last checkpoint claim: %d rows (the parent made %d durable before that)',
    [ms, code, mark, durable]);
  Cell_Add(Cells, '掐断', '杀掉写入中的子进程', 0, ms, IntToStr(code),
    S_(mark > 0, '子进程留下了落盘点', '没来得及写下落盘点'), I_(mark > 0, 1, 0));

  if not Open_Store(Dir_, cat, tab, Err_) then
    begin
      Cell_Add(Cells, '掐断', '重开', 0, 0, '-', '重开失败：' + Err_, 2);
      exit;
    end;
  try
    cnt := tab.Get_IDs(ids, False);
    bad := 0;
    if cnt > 0 then
      begin
        tab.Read_Many(ids, rows_v, ok_v);
        for i := 0 to cnt - 1 do
          if not (ok_v[i] and (Length(rows_v[i]) = 4) and
            (VarToStr(rows_v[i][1]) <> '')) then
              Inc(bad);
      end;
    Raw_ := Raw_ + sLineBreak + Format('after reopen: %d rows, %d bad',
      [cnt, bad]);
    Result := (bad = 0) and (cnt >= mark) and (cnt >= durable);
    Cell_Add(Cells, '掐断', '重开后清点', cnt, 0, '-',
      S_(bad = 0, '没有坏行', IntToStr(bad) + ' 行读不回来'), I_(bad = 0, 0, 2));
    Cell_Add(Cells, '落盘点', '承诺 vs 实际', cnt, 0, '-',
      S_(cnt >= mark, Format('%d >= %d', [cnt, mark]),
      Format('%d < %d', [cnt, mark])), I_(cnt >= mark, 0, 2));
  finally
    Close_Store(cat, tab);
  end;
end;
{ The same power cut, but aimed. A wall clock kill lands wherever it lands, so
  all it can promise is "nothing committed was lost". The library's own fault
  hook dies at a chosen checkpoint publish instead, which makes the stronger
  claim testable: what survives is exactly what the child had already committed,
  not one row less and not one row more. The child writes its row count into the
  mark file after every checkpoint, so the last number there is its last honest
  claim, and a claim is still not evidence - the parent reopens and counts.

  Five ways to die, one folder each, so a mode that breaks cannot be blamed on
  the folder the previous mode left behind. }
function Spec_Torn_At(const Dir_: string; Count: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
const
  C_Mode_How: array [1 .. 5] of string = (
    '第一个字节都没写进新分块就死',
    '第一个新分块刚追加完就死',
    '新链全追加完，文件头被抹成零',
    '数据全落盘，表头指针还没改',
    '改文件头的途中死');
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  ids: TZDB2RowIDArray;
  rows_v: TZDB2RowValuesArray;
  ok_v: TZDB2BoolArray;
  mode, i, cnt, bad: Integer;
  sub, mark_fn, arg: string;
  mark: Int64;
  code: Cardinal;
  ms: Int64;
  sw: TStopwatch;
  damaged: Integer;
  mode_ok, all_ok: Boolean;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  all_ok := True;

  for mode := 1 to 5 do
    begin
      sub := IncludeTrailingPathDelimiter(Dir_) + 'mode' + IntToStr(mode);
      ForceDirectories(sub);
      mark_fn := IncludeTrailingPathDelimiter(sub) + C_Mark_Name;
      if FileExists(mark_fn) then
          DeleteFile(mark_fn);

      { The child arms the hook through its own environment and then writes; the
        parent only waits, because the kill is not the parent's to time. }
      sw := TStopwatch.StartNew;
      arg := '-writer-at "' + sub + '" ' + IntToStr(mode) + ' ' + IntToStr(Count);
      if not Run_Self(arg, code) then
        begin
          Err_ := 'the child process could not be started';
          Cell_Add(Cells, '定点', '方式 ' + IntToStr(mode), 0, 0, '-', Err_, 2);
          all_ok := False;
          Continue;
        end;
      sw.Stop;
      ms := sw.ElapsedMilliseconds;

      mark := 0;
      if FileExists(mark_fn) then
          mark := StrToInt64Def(Trim(TFile.ReadAllText(mark_fn)), 0);

      cnt := -1;
      bad := -1;
      if not Open_Store(sub, cat, tab, Err_) then
          Cell_Add(Cells, '定点', '方式 ' + IntToStr(mode) + ' 重开', 0, ms,
            IntToStr(code), '重开失败：' + Err_, 2)
      else
        try
          cnt := tab.Get_IDs(ids, False);
          bad := 0;
          if cnt > 0 then
            begin
              tab.Read_Many(ids, rows_v, ok_v);
              for i := 0 to cnt - 1 do
                if not (ok_v[i] and (Length(rows_v[i]) = 4) and
                  (VarToStr(rows_v[i][1]) <> '')) then
                    Inc(bad);
            end;
        finally
          Close_Store(cat, tab);
        end;

      { A store that had to be set aside is a failure of recovery, whatever the
        row count says afterwards. }
      damaged := Length(TDirectory.GetFiles(sub, '*.damaged',
        TSearchOption.soAllDirectories));

      mode_ok := (code = 9) and (cnt = mark) and (bad = 0) and (damaged = 0);
      if not mode_ok then
          all_ok := False;

      Raw_ := Raw_ + Format('mode %d: %s' + sLineBreak +
        '  child exit code %d in %d ms, last checkpoint claim %d rows' + sLineBreak +
        '  after reopen: %d rows, %d bad, %d damaged copy' + sLineBreak,
        [mode, C_Mode_How[mode], code, ms, mark, cnt, bad, damaged]);

      Cell_Add(Cells, '定点掐断', C_Mode_How[mode], cnt, ms, IntToStr(code),
        S_(mode_ok, Format('%d 行 = 承诺 %d 行', [cnt, mark]),
          Format('%d 行 vs 承诺 %d 行，坏 %d 行', [cnt, mark, bad])),
        I_(mode_ok, 0, 2));
    end;

  Result := all_ok;
  if not Result then
      Err_ := '至少一种死法没有回到它承诺的位置';
end;

function Spec_Corrupt(const Dir_: string; N: Integer; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  cells0: TCellArray;
  raw0, err0: string;
  src, dst, big: string;
  size_: Int64;
  fs: TFileStream;
  buf: TBytes;
  i, at: Integer;
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  ids: TZDB2RowIDArray;
  cnt: Integer;
  sw: TStopwatch;
  opened: Boolean;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;

  if not Spec_Write(Dir_, N, 100, cells0, raw0, err0) then
    begin
      Err_ := 'the base write failed: ' + err0;
      Cell_Add(Cells, '损坏', '先写一批', 0, 0, '-', Err_, 2);
      exit;
    end;
  Raw_ := raw0 + sLineBreak;

  src := Dir_;
  { A sibling, not a child: copying a folder into itself would walk into the
    copy while it is being made. }
  dst := ExcludeTrailingPathDelimiter(Dir_) + '_broken';
  { The copy has to be closed before it can be opened as a store. }
  if DirectoryExists(dst) then
      TDirectory.Delete(dst, True);
  TDirectory.Copy(src, dst);
  if not Biggest_File(dst, big, size_) then
    begin
      Err_ := 'no file to corrupt in the copy';
      Cell_Add(Cells, '损坏', '复制库', 0, 0, '-', Err_, 2);
      exit;
    end;
  at := Integer(size_ div 2);
  fs := TFileStream.Create(big, fmOpenReadWrite);
  try
    SetLength(buf, 64);
    for i := 0 to 63 do
        buf[i] := Byte($A5 xor (i * 7));
    fs.Position := at;
    fs.WriteBuffer(buf[0], 64);
  finally
    fs.Free;
  end;
  Raw_ := Raw_ + Format('copied the store to _broken and wrote 64 bytes at %d of %s (%d bytes)',
    [at, ExtractFileName(big), size_]);
  Cell_Add(Cells, '损坏', '64 字节盖在文件中间', N, 0, '-',
    '复制品，原库没动', 1);

  sw := TStopwatch.StartNew;
  opened := Open_Store(dst, cat, tab, Err_);
  sw.Stop;
  if opened then
    begin
      try
        cnt := tab.Get_IDs(ids, False);
        Raw_ := Raw_ + sLineBreak + Format('the broken copy opened: %d ids in %d ms',
          [cnt, sw.ElapsedMilliseconds]);
        Cell_Add(Cells, '损坏', '打开复制品', cnt, sw.ElapsedMilliseconds, '0',
          S_(cnt > 0, '还能打开，行数见左', '打开了但一行没有'), 1);
      finally
        Close_Store(cat, tab);
      end;
    end
  else
    begin
      Raw_ := Raw_ + sLineBreak + 'the broken copy refused to open: ' + Err_;
      Cell_Add(Cells, '损坏', '打开复制品', 0, sw.ElapsedMilliseconds, '1',
        '拒绝打开，这就是它的答案', 1);
    end;
  { Either answer is a result here; what would be wrong is pretending. }
  Result := True;
end;

function Spec_Lock(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  code: Cardinal;
  note: string;
  sw: TStopwatch;
  ms: Int64;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  if not Open_Store(Dir_, cat, tab, Err_) then
    begin
      Cell_Add(Cells, '抢写', '本进程先占住', 0, 0, '-', Err_, 2);
      exit;
    end;
  try
    sw := TStopwatch.StartNew;
    if not Run_Self('-lock "' + Dir_ + '"', code) then
      begin
        Err_ := 'the child process could not be started';
        Cell_Add(Cells, '抢写', '子进程', 0, 0, '-', Err_, 2);
        exit;
      end;
    sw.Stop;
    ms := sw.ElapsedMilliseconds;
    note := '';
    if FileExists(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_child.txt') then
        note := Trim(TFile.ReadAllText(IncludeTrailingPathDelimiter(Dir_) +
          CS_File_Prefix + '_child.txt'));
    Raw_ := Format('this process holds the store; the child tried to open it too' +
      sLineBreak + 'child exit code %d in %d ms' + sLineBreak + 'child said: %s',
      [code, ms, note]);
    Result := code = 1;
    Cell_Add(Cells, '抢写', '第二个写者', 0, ms, IntToStr(code),
      S_(Result, '被拒了，一个目录一个写者', '第二个写者进去了'), I_(Result, 0, 2));
  finally
    Close_Store(cat, tab);
  end;
end;

function Spec_Files(const Dir_: string; out Cells: TCellArray;
  out Raw_, Err_: string): Boolean;
var
  list: TStringDynArray;
  s: string;
  total: Int64;
  n: Integer;
begin
  Cells := nil;
  Raw_ := '';
  Err_ := '';
  Result := False;
  if DirectoryExists(Dir_) then
      list := TDirectory.GetFiles(Dir_)
  else
      list := nil;
  total := 0;
  n := 0;
  for s in list do
    begin
      Inc(n);
      Inc(total, TFile.GetSize(s));
      Raw_ := Raw_ + Format('%s  %d' + sLineBreak, [ExtractFileName(s), TFile.GetSize(s)]);
    end;
  Result := n > 0;
  Cell_Add(Cells, '文件', '目录里的文件', n, 0, '-',
    S_(Result, '库就是一个目录', '目录是空的'), I_(Result, 0, 1));
  Cell_Add(Cells, '占用', '合计', 0, 0, '-', umlSizeToStr(total).Text, 1);
  if not Result then
      Err_ := 'nothing on disk yet';
end;

{ ---------------------------------------------------------------------------
  Child processes
  --------------------------------------------------------------------------- }

{ The child never finishes: it writes with a checkpoint every 40 rows and writes
  down what it just made durable. The parent kills it, so the last line of that
  file is the last thing the process could honestly claim. }
function Child_Writer(const Dir_: string): Integer;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  vals: TZDB2ValueArray;
  Err: string;
  i: Integer;
  mark_fn: string;
begin
  Result := 4;
  mark_fn := IncludeTrailingPathDelimiter(Dir_) + C_Mark_Name;
  try
    if not Open_Store(Dir_, cat, tab, Err) then
        exit;
    tab.Begin_Batch;
    i := 0;
    while i < 200000 do
      begin
        Inc(i);
        vals := Row_Values(1000 + i);
        if not tab.Insert_Pending(vals, Err) then
          begin
            Result := 5;
            exit;
          end;
        if (i mod 40) = 0 then
          begin
            if not tab.Checkpoint(Err) then
              begin
                Result := 6;
                exit;
              end;
            TFile.WriteAllText(mark_fn, IntToStr(tab.Row_Count), TEncoding.UTF8);
          end;
      end;
    Result := 7;
  except
    Result := 8;
  end;
end;
function Child_Lock(const Dir_: string): Integer;
var
  cat: TZDB2Catalog;
  tab: TZDB2Table;
  Err: string;
  fn: string;
begin
  fn := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_child.txt';
  if Open_Store(Dir_, cat, tab, Err) then
    begin
      TFile.WriteAllText(fn, 'the second process got in', TEncoding.UTF8);
      Close_Store(cat, tab);
      Result := 0;
    end
  else
    begin
      TFile.WriteAllText(fn, Err, TEncoding.UTF8);
      Result := 1;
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
  sub: string;

  procedure Check(const Name_: string; const Ok_: Boolean);
  begin
    if not Pass_Or_Fail(Ok_, Name_, err) then
        Inc(fails);
  end;

begin
  fails := 0;
  G_Self_Log := TStringList.Create;
  ForceDirectories(Dir_);
  Say('1252 crash test - self test');
  Say('dir: ' + Dir_);
  Say('');

  sub := IncludeTrailingPathDelimiter(Dir_) + 'write';
  Check('400 rows are written with a checkpoint every 100',
    Spec_Write(sub, 400, 100, cells, raw, err));
  Say('    ' + StringReplace(raw, sLineBreak, ' | ', [rfReplaceAll]));
  Check('the same rows are there after a reopen', Spec_Reopen(sub, cells, raw, err));
  Say('    ' + StringReplace(raw, sLineBreak, ' | ', [rfReplaceAll]));

  sub := IncludeTrailingPathDelimiter(Dir_) + 'torn';
  Check('a killed writer leaves no bad row and keeps its last checkpoint',
    Spec_Torn(sub, 400, 100, cells, raw, err));
  Say('    ' + StringReplace(raw, sLineBreak, ' | ', [rfReplaceAll]));

  sub := IncludeTrailingPathDelimiter(Dir_) + 'aimed';
  Check('every way of dying reopens at exactly the committed row count',
    Spec_Torn_At(sub, 11, cells, raw, err));
  Say('    ' + StringReplace(raw, sLineBreak, ' | ', [rfReplaceAll]));

  sub := IncludeTrailingPathDelimiter(Dir_) + 'corrupt';
  Check('a corrupted copy is opened or refused, and says which',
    Spec_Corrupt(sub, 200, cells, raw, err));
  Say('    ' + StringReplace(raw, sLineBreak, ' | ', [rfReplaceAll]));

  sub := IncludeTrailingPathDelimiter(Dir_) + 'lock';
  Check('a second writer on the same folder is refused', Spec_Lock(sub, cells, raw, err));
  Say('    ' + StringReplace(raw, sLineBreak, ' | ', [rfReplaceAll]));

  Check('the store leaves files on disk', Spec_Files(sub, cells, raw, err));

  Say('');
  Say(Format('RESULT  %d failure(s)', [fails]));
  TFile.WriteAllText(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
    '_selftest.log', G_Self_Log.Text, TEncoding.UTF8);
  FreeAndNil(G_Self_Log);
  Result := fails;
end;

{ Form ----------------------------------------------------------------------- }

constructor TCashForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  FRoot := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
  if not InitInheritedComponent(Self, TForm) then
      raise Exception.Create('CrashMain.dfm could not be loaded');
end;

procedure TCashForm.FormCreate(Sender: TObject);
begin
  Caption := 'ZDB2 崩溃恢复实验台';
  lblTitle.Caption := '断电之后，还剩下什么';
  lblPain.Caption := '行先进悬挂区，检查点让它落盘，表头最后写：恢复能成立全靠这个顺序。';
  lblRule.Caption := '六页各做一次实验，包括真的把写入中的子进程掐断；结果照实显示。';
  btnWrite.Caption := '① 写一批带检查点';
  btnReopen.Caption := '② 正常重开';
  btnTorn.Caption := '③ 掐断写入';
  btnCorrupt.Caption := '④ 字节损坏';
  btnLock.Caption := '⑤ 两个写者';
  btnFiles.Caption := '⑥ 文件清单';
  lblVerdict.AutoSize := False;
  lblSub.AutoSize := False;
  mmoOut.WordWrap := False;
  sgCells.Cells[0, 0] := '阶段';
  sgCells.Cells[1, 0] := '做法';
  sgCells.Cells[2, 0] := '行数';
  sgCells.Cells[3, 0] := '毫秒';
  sgCells.Cells[4, 0] := '退出码';
  sgCells.Cells[5, 0] := '结论';
  Show_Result('先写一批，让它落过盘', '「① 写一批」每 100 行一个检查点，最后一行是崩溃能回退到的位置。',
    0, nil, '');
  FormResize(nil);
  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

procedure TCashForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Action := caFree;
  Application.Terminate;
end;

procedure TCashForm.Layout_Card(const Wide_: Boolean);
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

procedure TCashForm.Layout_Top(const Wide_: Boolean);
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

procedure TCashForm.FormResize(Sender: TObject);
const
  Pref: array[0..4] of Integer = (100, 300, 70, 70, 80);
  Mini: array[0..4] of Integer = (80, 210, 56, 56, 60);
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
  btns[0] := btnWrite;
  btns[1] := btnReopen;
  btns[2] := btnTorn;
  btns[3] := btnCorrupt;
  btns[4] := btnLock;
  btns[5] := btnFiles;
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

function TCashForm.New_Run: string;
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

procedure TCashForm.Fill_Grid(const Cells: TCellArray);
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
        sgCells.Cells[4, i + 1] := Cells[i].Code;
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

procedure TCashForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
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
end;

procedure TCashForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if (ARow <= 0) or FGrid_Busy then
      exit;
  lblSub.Caption := Format('第 %d 行：%s', [ARow, sgCells.Cells[5, ARow]]);
end;

procedure TCashForm.On_Write(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    if Spec_Write(FRun, 400, 100, cells, raw, err) then
        Show_Result('400 行都落了盘', '第二行是崩溃时能回退到的最后位置。', 0, cells, raw)
    else
        Show_Result('写失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TCashForm.On_Reopen(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    if not Spec_Write(FRun, 400, 100, cells, raw, err) then
      begin
        Show_Result('写失败', err, 2, cells, raw);
        exit;
      end;
    if Spec_Reopen(FRun, cells, raw, err) then
        Show_Result('重开后行都在', 'Get_IDs 拿到 id，Read_Many 读回每一行，坏行数为 0。',
          0, cells, raw)
    else
        Show_Result('重开对不上', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TCashForm.On_Torn(Sender: TObject);
var
  cells, aimed: TCellArray;
  raw, raw_aimed, err, e2: string;
  ok_time, ok_aim: Boolean;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    ok_aim := Spec_Torn_At(FRun, 11, aimed, raw_aimed, e2);
    ok_time := Spec_Torn(IncludeTrailingPathDelimiter(FRun) + 'clock', 400, 100,
      cells, raw, err);
    cells := Concat_Cells(aimed, cells);
    raw_aimed := raw_aimed + sLineBreak + raw;
    if ok_aim and ok_time then
        Show_Result('五种死法都回到承诺的位置', '库自己的注入钩子选定第 11 次发布去死：重开后行数与子进程最后的落盘点逐位相等；再把时钟乱刀也算上，坏行 0。',
          0, cells, raw_aimed)
    else if ok_aim then
        Show_Result('定点掐断全过，时钟掐断没过', err, 1, cells, raw_aimed)
    else
        Show_Result('定点掐断这一页没通过', e2, 2, cells, raw_aimed);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TCashForm.On_Corrupt(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    if Spec_Corrupt(FRun, 200, cells, raw, err) then
        Show_Result('损坏的答案是它自己的', '复制品被盖了 64 字节：能开就报行数，开不了就报错误。',
          1, cells, raw)
    else
        Show_Result('损坏这一页失败', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TCashForm.On_Lock(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    if Spec_Lock(FRun, cells, raw, err) then
        Show_Result('第二个写者被拒', '一个目录一个写者，这就是运行期看到的那条错误。',
          0, cells, raw)
    else
        Show_Result('第二个写者进去了', '锁没有生效，这本身是个问题。', 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TCashForm.On_Files(Sender: TObject);
var
  cells: TCellArray;
  raw, err: string;
begin
  Screen.Cursor := crHourGlass;
  try
    New_Run;
    Spec_Write(FRun, 200, 100, cells, raw, err);
    if Spec_Files(FRun, cells, raw, err) then
        Show_Result('库就是一个目录', '每个表的块都在这里，大小和名字都照实列。', 0, cells, raw)
    else
        Show_Result('目录是空的', err, 2, cells, raw);
  finally
    Screen.Cursor := crDefault;
  end;
end;

{ Evidence ------------------------------------------------------------------ }

procedure TCashForm.Log_Line(const Dir_, Text_: string);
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

procedure TCashForm.Shot_State(const Dir_, Name_: string);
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

function TCashForm.Verify_Layout: string;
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
    Fit(mmoOut, pnlCard.ClientWidth, pnlCard.ClientHeight);
    if Overlap(sgCells, pnlCard) then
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

procedure TCashForm.Capture_Tour(const Dir_: string);
var
  lay: TStringList;
begin
  Show;
  Refresh;
  Application.ProcessMessages;
  Sleep(300);

  btnWrite.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page1_write');

  btnReopen.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page2_reopen');

  btnTorn.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page3_torn');

  btnCorrupt.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page4_corrupt');

  btnLock.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page5_lock');

  btnFiles.Click;
  Application.ProcessMessages;
  Shot_State(Dir_, 'page6_files');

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

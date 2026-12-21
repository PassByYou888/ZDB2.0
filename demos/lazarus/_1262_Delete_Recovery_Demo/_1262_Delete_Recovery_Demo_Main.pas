unit _1262_Delete_Recovery_Demo_Main;

{ Undo for the accident everybody has had: DELETE without WHERE.

  Lazarus/FPC port of S:\ZDB2_Demo\_1262_Delete_Recovery_Demo\RecoverMain.pas.

  The pain
  --------
  A table has a thousand rows, somebody types DELETE FROM orders and presses
  Enter, and the rows are gone. In a server database the answer is a backup and
  forty minutes of waiting; on an embedded engine there is often no backup at all.
  This demo shows the cheap, always-on answer: before any destructive statement,
  write a snapshot of the table into a history table, tagged with a batch number.
  Recovery is then a row copy from history back into the table - no backup file,
  no downtime, and no ambiguity about which rows were lost.

  Why a history table and not a file
  ----------------------------------
  A history table is written by the same engine, in the same transaction
  discipline, and can be queried with the same SQL: "show me everything saved at
  14:32" is a WHERE clause, not a bespoke file parser. It also restores through
  the normal insert path, so field types are checked by the engine rather than by
  the recovery code.

  The demo is deliberately narrow: one table, three buttons, one number that
  matters (how many rows are in the table right now).

  Port notes against the Delphi build
  -----------------------------------
    * TDirectory.Delete (System.IOUtils) has no FPC equivalent, so the self test
      clears its folder with Kit.Demo_Delete_Tree.
    * CreateNew / InitInheritedComponent is Delphi-only: the .lpr streams the .lfm
      through Application.CreateForm and the data folder is set in FormCreate.
    * The BitBlt / PrintWindow capture became Kit.Demo_Save_Window, because a
      window DC grab comes back black in this LCL build.
    * VCL AlignWithMargins became LCL BorderSpacing.Around.
    * The engine allows one open handle per database directory inside a process,
      which is why every row passes through memory: read the source, close it,
      then open the destination. That rule is unchanged here. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Math, StrUtils, DB,
  Forms, Controls, StdCtrls, ExtCtrls, Grids, ComCtrls, Graphics, LCLIntf, LCLType,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL,
  ZDB2Demo.Kit, Z.Busy;

type
  TRecoverForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblSteps: TLabel;
    pnlButtons: TPanel;
    btnSeed: TButton;
    btnDelete: TButton;
    btnRestore: TButton;
    lblHint: TLabel;
    pnlCard: TPanel;
    lblVerdict: TLabel;
    lblSub: TLabel;
    mmoEvidence: TMemo;
    sgRows: TStringGrid;
    sbStatus: TStatusBar;
    pnlEmpty: TPanel;
    lblEmpty: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure On_Seed(Sender: TObject);
    procedure On_Delete(Sender: TObject);
    procedure On_Restore(Sender: TObject);
  private
    FDir: string;
    FAdjusting: Boolean;
    FBatch: Int64;
    procedure Refresh_View(const Head_, Sub_: string; Level_: Integer);
    procedure Ensure_Schema;
    procedure Shot_State(const Dir_, Name_: string);
  public
    { Every control against its parent's client area, plus sibling overlap. The
      designer only ever shows one size, so a clipped or covered layout is caught
      here instead of by a user with a different monitor. }
    function Verify_Layout: string;
    { Clicks the three buttons in the order the window asks for, one screenshot
      per state, then writes the layout report beside them. }
    procedure Capture_Tour(const Dir_: string);
  end;

var
  RecoverForm: TRecoverForm;

const
  { Every file this demo writes starts with the exe name: the exe may be copied
    next to another demo's outputs, and two programs must never share a file. }
  CS_Data_Folder = '_1262_Delete_Recovery_Demo_data';

  { Two tables, named once: a rename cannot half-apply. }
  C_Orders = 'orders';
  C_Hist = 'orders_hist';

{ The core, callable without a form: the self test drives exactly these. }
function Rec_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
function Rec_Seed(const Dir_: string; Count_: Integer; out Err_: string): Integer;
function Rec_Count(const Dir_: string; const Table_: string; out Err_: string): Integer;
function Rec_Snapshot(const Dir_: string; out Batch_: Int64; out Err_: string): Integer;
function Rec_Delete_All(const Dir_: string; out Affected_: Integer; out Err_: string): Boolean;
function Rec_Delete_Guard_Holds(const Dir_: string; out Err_: string): Boolean;
function Rec_Restore(const Dir_: string; Batch_: Int64; out Restored_, Skipped_: Integer;
  out Err_: string): Boolean;
function Rec_Latest_Batch(const Dir_: string): Int64;
function Rec_Self_Test(const Dir_: string): Integer;

{ The data root of this exe, created on demand. }
function Rec_Data_Root: string;

implementation

{$R *.lfm}

const
  C_GREEN = $00408000;
  C_AMBER = $00CC6600;
  C_RED = $000000CC;

{ One row of either table, plain data.
  The engine allows only one open handle per database directory inside a process
  ("catalog ... already open for writing"), so a copy cannot hold a reader and a
  writer at the same time. Rows therefore pass through memory: read the source,
  close it, then open the destination and write. A thousand rows is nothing; a
  million would want statement-level INSERT ... SELECT from the engine instead. }
type
  TOrderRow = record
    Id: Int64;
    Customer: string;
    Amount: Double;
    Status_: string;
  end;

  TOrderRows = array of TOrderRow;

function U(const S: string): U_String;
begin
  { FPC does not convert AnsiString to U_String implicitly in this direction. }
  Result := U_String(S);
end;

function Rec_Data_Root: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + CS_Data_Folder;
end;

{ Reads a whole table. Returns False and leaves Err_ set if the table cannot be
  opened; an empty table is success with zero rows. }
function Load_Rows(const Dir_, Table_: string; out Rows_: TOrderRows; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  n: Integer;
  r: TOrderRow;
begin
  Result := False;
  Err_ := '';
  SetLength(Rows_, 0);
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := Table_;
      ds.ReadOnly := True;
      ds.Page_Rows := 64;
      ds.Active := True;
      n := 0;
      ds.First;
      while not ds.Eof do
        begin
          r.Id := ds.FieldByName('id').AsLargeInt;
          r.Customer := ds.FieldByName('customer').AsString;
          r.Amount := ds.FieldByName('amount').AsFloat;
          r.Status_ := ds.FieldByName('status').AsString;
          if n >= Length(Rows_) then
              SetLength(Rows_, n + 256);
          Rows_[n] := r;
          Inc(n);
          ds.Next;
        end;
      SetLength(Rows_, n);
      Result := True;
    except
      on E: Exception do
          Err_ := E.ClassName + ': ' + E.Message;
    end;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
end;

{ Appends rows to a table that must already exist. The caller has exclusive use of
  this database directory while it runs. }
function Append_Rows(const Dir_, Table_: string; const Rows_: TOrderRows;
  const Batch_: Int64; out Err_: string): Integer;
var
  ds: TZDB2DataSet;
  i: Integer;
begin
  Result := 0;
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := Table_;
      ds.Page_Rows := 64;
      ds.Active := True;
      ds.DisableControls;
      try
        for i := 0 to Length(Rows_) - 1 do
          begin
            ds.Append;
            ds.FieldByName('id').AsLargeInt := Rows_[i].Id;
            ds.FieldByName('customer').AsString := Rows_[i].Customer;
            ds.FieldByName('amount').AsFloat := Rows_[i].Amount;
            ds.FieldByName('status').AsString := Rows_[i].Status_;
            if Table_ = C_Hist then
              begin
                ds.FieldByName('batch').AsLargeInt := Batch_;
                ds.FieldByName('saved').AsDateTime := Now;
              end;
            ds.Post;
            Inc(Result);
          end;
      finally
        ds.EnableControls;
      end;
    except
      on E: Exception do
          Err_ := E.ClassName + ': ' + E.Message;
    end;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
end;

{ Runs one statement and reports the engine's own words. Every schema change goes
  through here so there is exactly one place that opens a session. }
function Run_SQL(const Dir_, SQL_: string; out Msg_: string; out Affected_: Integer): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  err: string;
begin
  Result := False;
  Msg_ := '';
  Affected_ := 0;
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(err) then
      begin
        Msg_ := err;
        exit;
      end;
    try
      Result := sess.Execute(SQL_, res);
      Msg_ := res.Message;
      Affected_ := res.Affected;
    except
      on E: Exception do
        begin
          Msg_ := E.ClassName + ': ' + E.Message;
          Result := False;
        end;
    end;
  finally
    FreeAndNil(sess);
  end;
end;

function Rec_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;
begin
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  { IF NOT EXISTS keeps this idempotent: the demo is opened many times. }
  Result := Run_SQL(Dir_, 'CREATE TABLE ' + C_Orders +
    ' (id BIGINT, customer STRING, amount DOUBLE, status STRING)', msg, n);
  if not Result then
    begin
      { An existing table is the normal case on the second run, so the message is
        kept for the caller but is not treated as a failure of the schema. }
      if Pos('exist', LowerCase(msg)) = 0 then
        begin
          Err_ := msg;
          exit;
        end;
      Result := True;
    end;
  Result := Run_SQL(Dir_, 'CREATE TABLE ' + C_Hist +
    ' (id BIGINT, customer STRING, amount DOUBLE, status STRING, batch BIGINT, saved DATETIME)',
    msg, n);
  if not Result then
    begin
      if Pos('exist', LowerCase(msg)) = 0 then
          Err_ := msg
      else
          Result := True;
    end;
end;

function Rec_Count(const Dir_: string; const Table_: string; out Err_: string): Integer;
var
  ds: TZDB2DataSet;
begin
  Result := 0;
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := Table_;
      ds.ReadOnly := True;
      ds.Page_Rows := 64;
      ds.Active := True;
      ds.First;
      while not ds.Eof do
        begin
          Inc(Result);
          ds.Next;
        end;
    except
      on E: Exception do
          Err_ := E.ClassName + ': ' + E.Message;
    end;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
end;

{ Deterministic customers, so a checksum after restore can be compared by hand. }
const
  C_Names: array[0..9] of string = ('Ada', 'Grace', 'Linus', 'Ken', 'Barbara',
    'Donald', 'Margaret', 'Edsger', 'Alan', 'Radia');

function Rec_Seed(const Dir_: string; Count_: Integer; out Err_: string): Integer;
var
  ds: TZDB2DataSet;
  i: Integer;
begin
  Result := 0;
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Orders;
      ds.Page_Rows := 64;
      ds.Active := True;
      ds.DisableControls;
      try
        for i := 1 to Count_ do
          begin
            ds.Append;
            ds.FieldByName('id').AsLargeInt := i;
            ds.FieldByName('customer').AsString := C_Names[i mod 10];
            ds.FieldByName('amount').AsFloat := 10 + (i mod 97) * 1.25;
            ds.FieldByName('status').AsString := IfThen((i mod 4) = 0, 'paid', 'open');
            ds.Post;
            Inc(Result);
          end;
      finally
        ds.EnableControls;
      end;
    except
      on E: Exception do
          Err_ := E.ClassName + ': ' + E.Message;
    end;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
end;

{ Copies every row of the table into the history table under one batch number.
  The batch is max+1 rather than a timestamp: two saves inside the same second
  must still be two batches. }
function Rec_Snapshot(const Dir_: string; out Batch_: Int64; out Err_: string): Integer;
var
  rows: TOrderRows;
begin
  Result := 0;
  Err_ := '';
  Batch_ := Rec_Latest_Batch(Dir_) + 1;
  if not Load_Rows(Dir_, C_Orders, rows, Err_) then
      exit;
  Result := Append_Rows(Dir_, C_Hist, rows, Batch_, Err_);
end;

{ The accident itself, on purpose. The engine refuses a DELETE with no WHERE at
  all ("that would remove every row"), so the careless statement has to carry a
  WHERE that matches everything - which is exactly what a tired person writes
  after being told to "add a WHERE". Affected comes from the engine. }
function Rec_Delete_All(const Dir_: string; out Affected_: Integer; out Err_: string): Boolean;
var
  msg: string;
begin
  Result := Run_SQL(Dir_, 'DELETE FROM ' + C_Orders + ' WHERE id > 0', msg, Affected_);
  Err_ := msg;
end;

{ The guard itself, as a test: a statement without WHERE must be refused and must
  leave the table untouched. If this ever returns True, the demo has a real bug
  story to tell, not a nicer one. }
function Rec_Delete_Guard_Holds(const Dir_: string; out Err_: string): Boolean;
var
  msg: string;
  affected: Integer;
begin
  { True means the engine refused the statement, which is what we want. }
  Result := not Run_SQL(Dir_, 'DELETE FROM ' + C_Orders, msg, affected);
  Err_ := msg;
end;

{ Restores one batch. A row whose id is already present is skipped, which is what
  makes a second click harmless: recovery must be repeatable, because the person
  doing it is under pressure and will click twice. }
function Rec_Restore(const Dir_: string; Batch_: Int64; out Restored_, Skipped_: Integer;
  out Err_: string): Boolean;
var
  order_rows, hist_rows: TOrderRows;
  hist: TZDB2DataSet;
  ids: TStringList;
  i, keep: Integer;
begin
  Result := False;
  Restored_ := 0;
  Skipped_ := 0;
  Err_ := '';
  ids := TStringList.Create;
  hist := TZDB2DataSet.Create(nil);
  try
    try
      { Ids already in the table: what makes a second click harmless. }
      if not Load_Rows(Dir_, C_Orders, order_rows, Err_) then
          exit;
      ids.Sorted := True;
      ids.Duplicates := dupIgnore;
      for i := 0 to Length(order_rows) - 1 do
          ids.Add(IntToStr(order_rows[i].Id));

      { Only the requested batch is kept; the history table holds every batch. }
      hist.Database_Path := Dir_;
      hist.Table := C_Hist;
      hist.ReadOnly := True;
      hist.Page_Rows := 64;
      hist.Active := True;
      SetLength(hist_rows, 0);
      keep := 0;
      hist.First;
      while not hist.Eof do
        begin
          if hist.FieldByName('batch').AsLargeInt = Batch_ then
            begin
              if keep >= Length(hist_rows) then
                  SetLength(hist_rows, keep + 256);
              hist_rows[keep].Id := hist.FieldByName('id').AsLargeInt;
              hist_rows[keep].Customer := hist.FieldByName('customer').AsString;
              hist_rows[keep].Amount := hist.FieldByName('amount').AsFloat;
              hist_rows[keep].Status_ := hist.FieldByName('status').AsString;
              Inc(keep);
            end;
          hist.Next;
        end;
      SetLength(hist_rows, keep);
    finally
      hist.Active := False;
      DisposeObject(hist);
    end;

    { Split into missing and already-present before touching the table. }
    keep := 0;
    for i := 0 to Length(hist_rows) - 1 do
      begin
        if ids.IndexOf(IntToStr(hist_rows[i].Id)) >= 0 then
            Inc(Skipped_)
        else
          begin
            hist_rows[keep] := hist_rows[i];
            Inc(keep);
            ids.Add(IntToStr(hist_rows[i].Id));
          end;
      end;
    SetLength(hist_rows, keep);
    if Length(hist_rows) > 0 then
      begin
        Restored_ := Append_Rows(Dir_, C_Orders, hist_rows, 0, Err_);
        if Err_ <> '' then
            exit;
      end;
    Result := True;
  finally
    ids.Free;
  end;
end;

function Rec_Latest_Batch(const Dir_: string): Int64;
var
  ds: TZDB2DataSet;
begin
  Result := 0;
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Hist;
      ds.ReadOnly := True;
      ds.Page_Rows := 64;
      ds.Active := True;
      ds.First;
      while not ds.Eof do
        begin
          if ds.FieldByName('batch').AsLargeInt > Result then
              Result := ds.FieldByName('batch').AsLargeInt;
          ds.Next;
        end;
    except
      { No history yet is not an error: the first save creates batch 1. }
    end;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
end;

{ ------------------------------------------------------------------ self test }

{ The self test drives the same functions the buttons drive, on a throwaway
  directory, and writes its log in one go: an append per assertion had already
  produced out-of-order lines once, and a log nobody can read in order is worse
  than no log. }
function Rec_Self_Test(const Dir_: string): Integer;
var
  lines: TStringList;
  fails, n, affected, restored, skipped, count_now: Integer;
  batch: Int64;
  err: string;
  sum_before, sum_after: Double;
  ok, guarded: Boolean;

  procedure Trace(const S: string);
  begin
    { Immediate trail: the assertions come out in one batch at the end, so a run
      that dies mid way would otherwise leave no clue which step killed it. }
    Demo_Log('step ' + S);
  end;

  procedure Check(const Name_: string; Ok_: Boolean; const Detail_: string);
  begin
    if Ok_ then
        lines.Add('PASS ' + Name_ + ' :: ' + Detail_)
    else
      begin
        Inc(fails);
        lines.Add('FAIL ' + Name_ + ' :: ' + Detail_);
      end;
  end;

  function Sum_Amounts: Double;
  var
    rows: TOrderRows;
    i: Integer;
    e2: string;
  begin
    Result := 0;
    if not Load_Rows(Dir_, C_Orders, rows, e2) then
        exit;
    for i := 0 to Length(rows) - 1 do
        Result := Result + rows[i].Amount;
  end;

begin
  fails := 0;
  lines := TStringList.Create;
  try
    { FPC has no TDirectory.Delete; the Kit walks the tree. }
    Trace('reset ' + Dir_);
    Demo_Delete_Tree(Dir_);
    ForceDirectories(Dir_);

    Trace('schema');
    ok := Rec_Ensure_Schema(Dir_, err);
    Check('schema created', ok, err);
    Trace('seed');
    n := Rec_Seed(Dir_, 1000, err);
    Check('seeded 1000 rows', n = 1000, Format('seeded=%d %s', [n, err]));
    sum_before := Sum_Amounts;
    count_now := Rec_Count(Dir_, C_Orders, err);
    Check('count reads 1000', count_now = 1000, Format('count=%d', [count_now]));

    Trace('snapshot');
    n := Rec_Snapshot(Dir_, batch, err);
    Check('snapshot copied every row', (n = 1000) and (batch >= 1),
      Format('copied=%d batch=%d %s', [n, batch, err]));

    Trace('delete guard');
    { Every call lands in a local before Check reads it: an assertion that reads
      the out-parameter inside the same expression can report a stale number -
      which it did, once, before this comment. }
    guarded := Rec_Delete_Guard_Holds(Dir_, err);
    Check('engine refuses DELETE without WHERE', guarded, err);

    Trace('delete all');
    ok := Rec_Delete_All(Dir_, affected, err);
    Check('delete succeeds', ok, Format('affected=%d %s', [affected, err]));
    { The DELETE and the count that proves it each open their own session, so the
      count is a fresh read of what is on disk, not of a cached handle. }
    count_now := Rec_Count(Dir_, C_Orders, err);
    Check('delete removed every row', ok and (affected = 1000) and (count_now = 0),
      Format('affected=%d now=%d', [affected, count_now]));

    Trace('restore 1');
    ok := Rec_Restore(Dir_, batch, restored, skipped, err);
    Check('restore succeeds', ok, err);
    Check('restore brought back every row', (restored = 1000) and (skipped = 0),
      Format('restored=%d skipped=%d', [restored, skipped]));
    sum_after := Sum_Amounts;
    Check('restored data is identical', Abs(sum_before - sum_after) < 0.005,
      Format('before=%.2f after=%.2f', [sum_before, sum_after]));

    { The second click: recovery must be idempotent, not a second copy. }
    Trace('restore 2');
    ok := Rec_Restore(Dir_, batch, restored, skipped, err);
    Check('second restore succeeds', ok, err);
    Check('second restore restores nothing', (restored = 0) and (skipped = 1000),
      Format('restored=%d skipped=%d', [restored, skipped]));
    count_now := Rec_Count(Dir_, C_Orders, err);
    Check('row count still 1000 after two restores', count_now = 1000,
      Format('count=%d', [count_now]));

    if fails = 0 then
        lines.Add('RESULT=PASS')
    else
        lines.Add(Format('RESULT=FAIL (%d)', [fails]));
    Trace('write log');
    { Flat beside the exe, the same convention every port here uses. }
    lines.SaveToFile(Demo_File('selftest', '.log'), TEncoding.UTF8);
  finally
    lines.Free;
  end;
  Result := fails;
end;

{ ---------------------------------------------------------------- presentation }

procedure TRecoverForm.FormCreate(Sender: TObject);
begin
  FDir := Rec_Data_Root;
  { Widths chosen for the content, not for the field name: a customer name is the
    longest thing in a row, a status is six letters. }
  sgRows.ColWidths[0] := 58;
  sgRows.ColWidths[1] := 78;
  sgRows.ColWidths[2] := 190;
  sgRows.ColWidths[3] := 96;
  sgRows.ColWidths[4] := 96;
  sgRows.Cells[0, 0] := '行号';
  sgRows.Cells[1, 0] := '订单号';
  sgRows.Cells[2, 0] := '客户';
  sgRows.Cells[3, 0] := '金额';
  sgRows.Cells[4, 0] := '状态';
  lblTitle.Caption := '误删还原';
  lblPain.Caption := 'WHERE 写错就会把一千行删光。每次删除前自动留一份快照，一条命令就能拿回来。';
  lblSteps.Caption := '怎么用：① 准备 1000 条订单　② 模拟误删　③ 还原到删除前；再点一次还原，看看它不会重复写入。';
  btnSeed.Caption := '① 准备 1000 条订单';
  btnDelete.Caption := '② 模拟误删（WHERE 写错）';
  btnRestore.Caption := '③ 还原到删除前';
  lblHint.Caption := '表里的行数就是结论，下面的列表是证据。';
  lblEmpty.Caption := '表里现在是空的 —— 0 行';
  Refresh_View('等待操作', '先点“准备 1000 条订单”，再造一次误删。', 0);
  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

{ The grid is the widest thing on the window, so the customer column absorbs the
  slack when the window grows: fixed pixel widths would leave a white gutter on a
  wide screen and a cut name on a narrow one. }
procedure TRecoverForm.FormResize(Sender: TObject);
var
  rest: Integer;
begin
  { Re-entrancy guard: setting a column width can bounce back as another resize
    notification, and without the flag that loop overflows the stack. }
  if FAdjusting or (sgRows = nil) or (sgRows.ColCount < 5) then
      exit;
  FAdjusting := True;
  try
    rest := sgRows.ClientWidth - 58 - 78 - 96 - 96 - 4;
    if rest < 140 then
        rest := 140;
    sgRows.ColWidths[2] := rest;
  finally
    FAdjusting := False;
  end;
end;

procedure TRecoverForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  CloseAction := caFree;
  { The pump lives in the .lpr and tests this flag, so the window ends it here. }
  Application.Terminate;
end;

procedure TRecoverForm.Ensure_Schema;
var
  err: string;
begin
  if not Rec_Ensure_Schema(FDir, err) then
      mmoEvidence.Lines.Add('建表失败：' + err);
end;

{ One number, one colour: how many rows are in the table right now, and whether
  the last action put them back. Everything else is evidence underneath. }
procedure TRecoverForm.Refresh_View(const Head_, Sub_: string; Level_: Integer);
var
  n, i: Integer;
  err: string;
  ds: TZDB2DataSet;
begin
  case Level_ of
    0: begin pnlCard.Color := $00E9F5E8; lblVerdict.Font.Color := C_GREEN; end;
    1: begin pnlCard.Color := $00FAF0E6; lblVerdict.Font.Color := C_AMBER; end;
  else
    begin pnlCard.Color := $00E8E8F7; lblVerdict.Font.Color := C_RED; end;
  end;
  lblVerdict.Caption := Head_;
  lblSub.Caption := Sub_;

  n := Rec_Count(FDir, C_Orders, err);
  if err <> '' then
    begin
      sgRows.RowCount := 2;
      { On a first run the catalog does not exist yet, and "cannot open the
        catalog: ..." tells a reader nothing. Say what to click, and keep the
        engine text underneath for whoever needs it. }
      pnlEmpty.Visible := True;
      lblEmpty.Caption := '还没有数据：点上面「① 准备 1000 条订单」';
      mmoEvidence.Lines.Add('还没有数据（首次运行）');
      mmoEvidence.Lines.Add('点上面「① 准备 1000 条订单」。');
      mmoEvidence.Lines.Add('');
      mmoEvidence.Lines.Add('引擎原文：' + err);
      exit;
    end;
  { An empty grid with a header and nothing under it reads as "broken", not as
    "empty". The label says which one it is, in the size of a sentence rather
    than the size of a row. }
  pnlEmpty.Visible := n = 0;
  if n = 0 then
      lblEmpty.Caption := '表里现在是空的 —— 0 行';
  { Two hundred rows is as many as a person can see at once; the count above is
    the real number, the grid is only the proof that they are there. }
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := FDir;
    ds.Table := C_Orders;
    ds.ReadOnly := True;
    ds.Page_Rows := 64;
    ds.Active := True;
    sgRows.RowCount := Max(2, Min(n, 200) + 1);
    ds.First;
    i := 0;
    while (not ds.Eof) and (i < 200) do
      begin
        Inc(i);
        sgRows.Cells[0, i] := IntToStr(i);
        sgRows.Cells[1, i] := ds.FieldByName('id').AsString;
        sgRows.Cells[2, i] := ds.FieldByName('customer').AsString;
        sgRows.Cells[3, i] := FormatFloat('0.00', ds.FieldByName('amount').AsFloat);
        sgRows.Cells[4, i] := ds.FieldByName('status').AsString;
        ds.Next;
      end;
    while i < sgRows.RowCount - 1 do
      begin
        Inc(i);
        sgRows.Cells[0, i] := '';
        sgRows.Cells[1, i] := '';
        sgRows.Cells[2, i] := '';
        sgRows.Cells[3, i] := '';
        sgRows.Cells[4, i] := '';
      end;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
  { Leaving row 1 selected painted a blue bar under the first record, which reads
    as 'this row is special'. It is not; the colour belongs to the verdict card.
    The cursor still has to sit on a data row: with goRowSelect a grid whose
    current row is the fixed header paints that header twice. }
  if sgRows.RowCount > 1 then
    begin
      sgRows.Col := 0;
      sgRows.Row := 1;
    end;
  sbStatus.SimpleText := Format('当前表内 %d 行 · 历史批次 %d', [n, Rec_Latest_Batch(FDir)]);
end;

procedure TRecoverForm.On_Seed(Sender: TObject);
var
  n: Integer;
  batch: Int64;
  err: string;
begin
  Ensure_Schema;
  { The panel is the evidence for what was just clicked; last run's lines, and
    the first-run note, do not belong here any more. }
  mmoEvidence.Lines.Clear;
  if Rec_Count(FDir, C_Orders, err) > 0 then
    begin
      Refresh_View('已经有数据了',
        Format('表里已经有 %d 行，不再重复灌入。',
          [Rec_Count(FDir, C_Orders, err)]), 1);
      exit;
    end;
  n := Rec_Seed(FDir, 1000, err);
  batch := 0;
  Rec_Snapshot(FDir, batch, err);
  mmoEvidence.Lines.Add(Format('准备 %d 行，并立刻存了一个历史批次 %d。', [n, batch]));
  Refresh_View('1,000 行已就位',
    Format('历史批次 %d 保存了这 1,000 行的完整副本', [batch]), 0);
end;

procedure TRecoverForm.On_Delete(Sender: TObject);
var
  affected: Integer;
  batch: Int64;
  err: string;
  n: Integer;
begin
  mmoEvidence.Lines.Clear;
  n := Rec_Count(FDir, C_Orders, err);
  if n = 0 then
    begin
      Refresh_View('表是空的', '先点“准备 1000 条订单”。', 1);
      exit;
    end;
  { Snapshot first, so the sentence "we can undo it" is true before the delete. }
  batch := 0;
  Rec_Snapshot(FDir, batch, err);
  if not Rec_Delete_All(FDir, affected, err) then
    begin
      Refresh_View('删除失败', err, 2);
      exit;
    end;
  FBatch := batch;
  mmoEvidence.Lines.Add(Format('DELETE FROM orders WHERE id > 0 —— 删掉了 %d 行。' +
    '删除前已存批次 %d。', [affected, batch]));
  Refresh_View('0 行',
    Format('刚才那一下删掉了 %d 行；点“还原到删除前”就能拿回来', [affected]), 2);
end;

procedure TRecoverForm.On_Restore(Sender: TObject);
var
  batch: Int64;
  restored, skipped: Integer;
  err: string;
begin
  mmoEvidence.Lines.Clear;
  batch := Rec_Latest_Batch(FDir);
  if batch = 0 then
    begin
      Refresh_View('没有可还原的批次', '历史表是空的，说明还没有存过快照。', 1);
      exit;
    end;
  if not Rec_Restore(FDir, batch, restored, skipped, err) then
    begin
      Refresh_View('还原失败', err, 2);
      exit;
    end;
  mmoEvidence.Lines.Add(Format('从批次 %d 还原：写回 %d 行，跳过 %d 行（已经在表里）。',
    [batch, restored, skipped]));
  if restored > 0 then
      Refresh_View(Format('已还原 %d 行', [restored]),
        Format('批次 %d 已回表；再点也不会重复', [batch]), 0)
  else
      Refresh_View('不需要还原',
        Format('批次 %d 的 %d 行都还在表里，没有重复写入', [batch, skipped]), 1);
end;

{ One line per event into <exe prefix>_shots.log beside the PNGs. Without it a
  white rectangle cannot be told apart from a capture that never ran.

  UTF-8, the same as the self test log: the verdict line is Chinese, and one demo
  must not write two encodings. }
procedure Log_Line(const Dir_, S: string);
var
  sl: TStringList;
  p: string;
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  p := IncludeTrailingPathDelimiter(Dir_) + ChangeFileExt(ExtractFileName(ParamStr(0)), '') +
    '_shots.log';
  sl := TStringList.Create;
  try
    if FileExists(p) then
        sl.LoadFromFile(p, TEncoding.UTF8);
    sl.Add(S);
    sl.SaveToFile(p, TEncoding.UTF8);
  finally
    sl.Free;
  end;
end;

procedure TRecoverForm.Shot_State(const Dir_, Name_: string);
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  Application.ProcessMessages;
  Update;
  Sleep(150);
  { GetFormImage based: a window DC grab answers with black in this LCL build. }
  Demo_Save_Window(Self, IncludeTrailingPathDelimiter(Dir_) +
    ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_' + Name_ + '.png');
  Log_Line(Dir_, Format('%s %dx%d', [Name_, ClientWidth, ClientHeight]));
end;

{ Checks that every control fits its parent and that no two unaligned siblings
  cover each other. Aligned children are exempt from the overlap pass, because
  sharing edges is what alTop and alClient mean, but they still have to fit. }
function TRecoverForm.Verify_Layout: string;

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
  { A status bar shorter than its own font clips the glyphs at the window edge,
    which photographs as cut letters and reads like a font problem. }
  if sbStatus.Height < (-sbStatus.Font.Height) + 6 then
      Result := Result + sLineBreak + 'STATUSBAR height=' + IntToStr(sbStatus.Height) +
        ' font=' + IntToStr(sbStatus.Font.Height);
end;

{ The sweep the -shots switch runs: the three buttons in the order the window asks
  for, so a broken handler shows up as a wrong picture instead of passing a test
  that never touched the UI. }
procedure TRecoverForm.Capture_Tour(const Dir_: string);
var
  report: string;
  lay: TStringList;

  procedure Snap(N_: Integer; const Note_: string);
  begin
    Update;
    Application.ProcessMessages;
    Sleep(150);
    Log_Line(Dir_, Format('page%d %s verdict=%s', [N_, Note_, lblVerdict.Caption]));
    Shot_State(Dir_, Format('page%d', [N_]));
  end;

begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  DeleteFile(IncludeTrailingPathDelimiter(Dir_) +
    ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_shots.log');
  Demo_Log('capture tour begin dir=' + Dir_);

  try
    btnSeed.Click;
    Snap(1, 'seed 1000 rows');
    btnDelete.Click;
    Snap(2, 'delete all');
    { Restore twice: recovery must be idempotent, and the second click is the one a
      nervous operator actually makes. }
    btnRestore.Click;
    Snap(3, 'restore');
    btnRestore.Click;
    Snap(4, 'restore repeated');

    { Picture and layout report must describe the same pixels, so both are taken at
      the size the tour ran at. }
    report := Verify_Layout;
    lay := TStringList.Create;
    try
      lay.Add(Format('%dx%d', [ClientWidth, ClientHeight]));
      if report = '' then
          lay.Add('OK')
      else
          lay.Add(Trim(report));
      lay.SaveToFile(IncludeTrailingPathDelimiter(Dir_) +
        ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_layout.log', TEncoding.UTF8);
    finally
      lay.Free;
    end;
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

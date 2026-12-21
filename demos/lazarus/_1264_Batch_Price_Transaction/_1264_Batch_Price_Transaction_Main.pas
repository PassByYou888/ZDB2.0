unit _1264_Batch_Price_Transaction_Main;

{ ZDB2 demo 1264: a batch price update that must be all-or-nothing.

  Lazarus/FPC port of S:\ZDB2_Demo\_1264_Batch_Price_Transaction\PriceMain.pas.

  The scenario is the one that ruins a product catalogue: a spreadsheet of forty
  price changes where three rows are wrong. Applying the file row by row leaves
  thirty-seven prices moved and no way to tell which, so the demo does what
  MySQL and PostgreSQL force you to do: run the whole file inside one
  transaction, and roll the whole file back the moment a row is refused.

  Port notes against the Delphi build
  -----------------------------------
    * TZDB2Trans has no transaction log under it - writes are applied at once and
      the inverse is journaled, then replayed backwards on rollback. Verified on
      FPC by Temp\probe\probe_trans.pas before this form was written: 40 updates
      rolled back leave every price as it was, committed ones persist.
    * Variant to Double/Int64 has to go through a local variable. `Double(vals[2])`
      is a Delphi typecast that FPC rejects; an assignment converts the same way.
    * Delphi's inline `for var i :=` does not exist in FPC 3.2.2: the loop
      variables are declared at the top of each routine.
    * TDirectory.Delete -> Kit.Demo_Delete_Tree; CreateNew -> Application.CreateForm.
    * The BitBlt/PrintWindow capture became Kit.Demo_Save_Window: a window DC grab
      comes back black in this LCL build (proved on 1251, 1265, 1270).
    * VCL AlignWithMargins became LCL BorderSpacing.Around.
    * Constraints.MinWidth/MinHeight in the source .dfm (1036x759) were larger
      than the design size (1020x720), so the form could never be shown at its
      designed size. Set to 1000x700, which is a minimum a user can actually see;
      nothing else about the layout changed. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math, StrUtils,
  Forms, Controls, StdCtrls, ExtCtrls, Grids, ComCtrls, Graphics, LCLIntf, LCLType,
  Z.Core, Z.UnicodeMixedLib, Z.PascalStrings,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL, Z.ZDB2.DataSet.Trans,
  ZDB2Demo.Kit, Z.Busy;

type
  TProductRow = record
    Row_Id: Int64;
    Sku: string;
    Name_: string;
    Price: Double;
    Stock: Int64;
  end;
  TProducts = array of TProductRow;

  TChangeRow = record
    Line_No: Integer;
    Sku: string;
    Name_: string;
    Old_Price: Double;
    New_Price: Double;
    Verdict: string;
  end;
  TChanges = array of TChangeRow;

const
  C_Products = 'products';
  C_Rows = 40;
  { A rise of more than fifty percent in one batch is treated as a typo, which is
    the rule most price books actually use. }
  C_Max_Rise = 1.5;
  { Everything this demo leaves on disk is named after the exe, so the folder it
    runs in says which demo made the files and a copy of the exe carries its own
    state with it. }
  CS_File_Prefix = '_1264_Batch_Price_Transaction';
  CS_Data_Folder = CS_File_Prefix + '_data';

{ Schema, seeding and reading ------------------------------------------------- }

function Price_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
function Price_Seed(const Dir_: string; out Err_: string): Integer;
function Price_Read_Products(const Dir_: string; out Rows_: TProducts;
  out Err_: string): Boolean;
function Price_Find(const Rows_: TProducts; const Sku_: string;
  out Index_: Integer): Boolean;

{ The change file and its rules ----------------------------------------------- }

function Price_Build_List(const Rows_: TProducts): TChanges;
{ Fills Verdict for every row; Bad_ is how many rows carry a reason. }
function Price_Validate(const List_: TChanges; const Rows_: TProducts;
  out Bad_: Integer): TChanges;
function Price_Apply(const Dir_: string; Strict_: Boolean;
  out Applied_, Skipped_: Integer; out Msg_: string): Boolean;

{ Console entry used by the .lpr for -selftest. }
function Price_Self_Test(const Dir_: string): Integer;
{ The data root of this exe: <exe folder>\<prefix>_data. }
function Price_Data_Root: string;

type
  TPriceForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnSeed: TButton;
    btnStrict: TButton;
    btnLoose: TButton;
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
    procedure On_Seed(Sender: TObject);
    procedure On_Strict(Sender: TObject);
    procedure On_Loose(Sender: TObject);
  private
    FDir: string;
    FAdjusting: Boolean;
    { Shown_ may be nil: the reader then gets the plan re-validated against the
      live table. A handler passes the plan it just executed, so the grid does not
      quietly disagree with the memo next to it. }
    procedure Refresh_View(const Head_, Sub_: string; Level_: Integer;
      const Detail_: TStrings; const Shown_: TChanges);
  public
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  PriceForm: TPriceForm;

const
  C_GREEN = TColor($00308C2E);
  C_AMBER = TColor($002080C0);
  C_RED = TColor($002020C8);

implementation

{$R *.lfm}

function Money(V: Double): string;
begin
  Result := FormatFloat('0.00', V);
end;

{ SKU numbers are three digits wide. Delphi's Format does not spell that as
  %03d, so the padding is done here once. }
function Pad3(N: Integer): string;
begin
  Result := IntToStr(N);
  while Length(Result) < 3 do
      Result := '0' + Result;
end;

function Sku_Of(Index_: Integer): string;
begin
  Result := 'SKU-' + Pad3(Index_ + 1);
end;

{ Base price of product i, chosen so every value is distinct and the self test
  can state exact numbers. }
function Base_Of(Index_: Integer): Double;
begin
  Result := 11.0 + Index_;
end;

function Kind_Of(Index_: Integer): string;
const
  Kinds: array[0..9] of string = ('保温杯', '玻璃杯', '陶瓷碗', '不锈钢锅',
    '竹砧板', '硅胶铲', '抽纸', '洗衣液', '垃圾袋', '保鲜盒');
  Specs: array[0..3] of string = ('S', 'M', 'L', 'XL');
begin
  Result := Kinds[Index_ mod 10] + ' ' + Specs[Index_ div 10];
end;

function Price_Data_Root: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
    CS_Data_Folder;
end;

{ ---------------------------------------------------------------- database }

function Price_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
begin
  Result := False;
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  { FPC will not convert an AnsiString into U_String implicitly in this direction. }
  sess := TZDB2SQLSession.Create(U_String(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    { CREATE TABLE on an existing table fails with "already exists"; that is a
      success for a demo that has to survive a second start. }
    if not sess.Execute('CREATE TABLE ' + C_Products + ' (sku STRING, name STRING, ' +
      'price DOUBLE, stock BIGINT)', res) then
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

function Price_Seed(const Dir_: string; out Err_: string): Integer;
var
  ds: TZDB2DataSet;
  i: Integer;
begin
  Result := 0;
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Products;
    ds.Active := True;
    { Seeding is refused on a table that already has rows: appending forty more
      on every click would turn a fixed scenario into a moving one. The count is a
      plain walk of the cursor because RecordCount is not guaranteed on a dataset
      that streams from disk. }
    i := 0;
    ds.First;
    while not ds.Eof do
      begin
        Inc(i);
        ds.Next;
      end;
    if i > 0 then
      begin
        Err_ := Format('the table already holds %d rows', [i]);
        exit;
      end;
    ds.DisableControls;
    try
      for i := 0 to C_Rows - 1 do
        begin
          ds.Append;
          ds.FieldByName('sku').AsString := Sku_Of(i);
          ds.FieldByName('name').AsString := Kind_Of(i);
          ds.FieldByName('price').AsFloat := Base_Of(i);
          ds.FieldByName('stock').AsLargeInt := 50 + i * 7;
          ds.Post;
          Inc(Result);
        end;
    finally
      ds.EnableControls;
    end;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
end;

function Price_Read_Products(const Dir_: string; out Rows_: TProducts;
  out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  n: Integer;
begin
  Result := False;
  Err_ := '';
  SetLength(Rows_, 0);
  if not DirectoryExists(Dir_) then
    begin
      Err_ := 'no database folder yet';
      exit;
    end;
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Products;
    { A reader, opened as one: nothing here may write, and the transaction layer
      needs the folder to itself when it does write. }
    ds.ReadOnly := True;
    { Opening a table that has not been created yet raises, and on the first start
      of the demo that is a normal state, not an error to show as a crash dialog. }
    try
      ds.Active := True;
    except
      on E: Exception do
        begin
          Err_ := E.Message;
          exit;
        end;
    end;
    { A capacity guess only; the array grows below if the guess is short or zero. }
    if ds.RecordCount > 0 then
        SetLength(Rows_, ds.RecordCount)
    else
        SetLength(Rows_, 0);
    n := 0;
    ds.First;
    while not ds.Eof do
      begin
        if n >= Length(Rows_) then
            SetLength(Rows_, n + 16);
        Rows_[n].Sku := ds.FieldByName('sku').AsString;
        Rows_[n].Name_ := ds.FieldByName('name').AsString;
        Rows_[n].Price := ds.FieldByName('price').AsFloat;
        Rows_[n].Stock := ds.FieldByName('stock').AsLargeInt;
        Inc(n);
        ds.Next;
      end;
    SetLength(Rows_, n);
    Result := True;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
end;

function Price_Find(const Rows_: TProducts; const Sku_: string;
  out Index_: Integer): Boolean;
var
  i: Integer;
begin
  Index_ := -1;
  { Case insensitive on purpose: the file may carry "sku-007" and that is the
    same catalogue entry, not a missing one. }
  for i := 0 to Length(Rows_) - 1 do
    if SameText(Rows_[i].Sku, Sku_) then
      begin
        Index_ := i;
        Break;
      end;
  Result := Index_ >= 0;
end;

{ ------------------------------------------------------------- change file }

{ Forty rows, one per product. Three of them are the kinds of mistake a real
  file carries: a SKU that is not in the catalogue, a negative price, and a
  decimal point in the wrong place. }
function Price_Build_List(const Rows_: TProducts): TChanges;
var
  i: Integer;
begin
  { Rows_ is deliberately unused: the file is a fixed artefact, priced off the
    seed catalogue. FPC accepts nil for the open array when the caller has no
    table handy. }
  Result := nil;
  SetLength(Result, C_Rows);
  for i := 0 to C_Rows - 1 do
    begin
      Result[i].Line_No := i + 1;
      Result[i].Sku := Sku_Of(i);
      Result[i].Name_ := Kind_Of(i);
      { A change file that recomputed itself from the live table would raise every
        price another five percent on the second click while still calling itself
        the same file. Validation below replaces Old_Price with what storage
        actually holds, so the grid always shows the real old price next to the
        file's new one. }
      Result[i].Old_Price := Base_Of(i);
      Result[i].New_Price := Round(Result[i].Old_Price * 1.05 * 100) / 100;
      Result[i].Verdict := '';
    end;
  { Line 30: the SKU does not exist. }
  Result[29].Sku := 'SKU-999';
  Result[29].Name_ := '(清单里的错行)';
  Result[29].New_Price := 42.0;
  { Line 35: a negative price. }
  Result[34].New_Price := -5.0;
  { Line 40: a price that jumped five times, which no batch should accept. }
  Result[39].New_Price := Round(Result[39].Old_Price * 5 * 100) / 100;
end;

function Price_Validate(const List_: TChanges; const Rows_: TProducts;
  out Bad_: Integer): TChanges;
var
  i, idx: Integer;
  cur: Double;
begin
  Result := Copy(List_);
  Bad_ := 0;
  for i := 0 to Length(Result) - 1 do
    begin
      Result[i].Verdict := '';
      if not Price_Find(Rows_, Result[i].Sku, idx) then
          Result[i].Verdict := '表里没有这个 SKU'
      else
        begin
          cur := Rows_[idx].Price;
          Result[i].Old_Price := cur;
          if Result[i].New_Price <= 0 then
              Result[i].Verdict := '价格必须大于 0'
          else if Result[i].New_Price > cur * C_Max_Rise then
              Result[i].Verdict := Format('涨幅超过 %d%% 上限',
                [Round((C_Max_Rise - 1) * 100)]);
        end;
      if Result[i].Verdict <> '' then
          Inc(Bad_);
    end;
end;

{ Applies the file inside one transaction.

  Strict: the first refused row rolls back every write made before it, so the
  catalogue is exactly as it was.
  Loose: refused rows are skipped and the rest is committed, which is what a
  careful operator does after reading the report.

  The lookup is built from the table itself, not from the file, because both the
  row id and the current price must come from storage: a file that disagrees
  with the table must be refused, not trusted. }
function Price_Apply(const Dir_: string; Strict_: Boolean;
  out Applied_, Skipped_: Integer; out Msg_: string): Boolean;
var
  tr: TZDB2Trans;
  tab: TZDB2Table;
  ids: TZDB2RowIDArray;
  vals: TZDB2ValueArray;
  list: TChanges;
  products: TProducts;
  err: string;
  i, n, id_count, idx: Integer;
  row_id: Int64;
  old_price, price: Double;
  stock: Int64;
  verdict, customer_text, name_text: string;
begin
  Result := False;
  Applied_ := 0;
  Skipped_ := 0;
  Msg_ := '';
  tr := TZDB2Trans.Create(U_String(Dir_));
  try
    if not tr.Open(err) then
      begin
        Msg_ := err;
        exit;
      end;
    if not tr.Table_Of(C_Products, tab, err) then
      begin
        Msg_ := err;
        exit;
      end;

    { Read the table once into memory: sku, row id and current price. }
    id_count := tab.Get_IDs(ids, False);
    SetLength(products, id_count);
    n := 0;
    for i := 0 to id_count - 1 do
      if tr.Read(C_Products, ids[i], vals, err) then
        begin
          { Variant to native via assignment: an explicit typecast is a Delphi
            spelling that FPC rejects, and the conversion is identical. }
          customer_text := VarToStr(vals[0]);
          name_text := VarToStr(vals[1]);
          price := vals[2];
          stock := vals[3];
          products[n].Row_Id := ids[i];
          products[n].Sku := customer_text;
          products[n].Name_ := name_text;
          products[n].Price := price;
          products[n].Stock := stock;
          Inc(n);
        end;
    SetLength(products, n);

    list := Price_Build_List(nil);
    if not tr.Begin_Trans(err) then
      begin
        Msg_ := err;
        exit;
      end;

    for i := 0 to Length(list) - 1 do
      begin
        { Validate against the live table, not against the file's own opinion. }
        verdict := '';
        if not Price_Find(products, list[i].Sku, idx) then
          begin
            verdict := '表里没有这个 SKU';
            row_id := 0;
            old_price := 0;
          end
        else
          begin
            row_id := products[idx].Row_Id;
            old_price := products[idx].Price;
            if list[i].New_Price <= 0 then
                verdict := '价格必须大于 0'
            else if list[i].New_Price > old_price * C_Max_Rise then
                verdict := Format('涨幅超过 %d%% 上限',
                  [Round((C_Max_Rise - 1) * 100)]);
          end;

        if verdict <> '' then
          begin
            if Strict_ then
              begin
                { The rollback is the point of the demo: report how many writes
                  were already made and undone, not just that a row failed. }
                tr.Rollback(err);
                Msg_ := Format('第 %d 行（%s）不合法：%s；已经写入的 %d 行全部回滚',
                  [list[i].Line_No, list[i].Sku, verdict, Applied_]);
                Applied_ := 0;
                Result := True;
                exit;
              end;
            Inc(Skipped_);
            Continue;
          end;

        if not tr.Read(C_Products, row_id, vals, err) then
          begin
            tr.Rollback(err);
            Msg_ := '读不到第 ' + IntToStr(row_id) + ' 行：' + err;
            exit;
          end;
        { Only the price column changes; every other column is written back the
          value it already had, so a transaction cannot quietly reformat a row. }
        vals[2] := list[i].New_Price;
        if not tr.Update(C_Products, row_id, vals, err) then
          begin
            tr.Rollback(err);
            Msg_ := '写第 ' + IntToStr(row_id) + ' 行失败：' + err;
            exit;
          end;
        products[idx].Price := list[i].New_Price;
        Inc(Applied_);
      end;

    if not tr.Commit(err) then
      begin
        Msg_ := err;
        exit;
      end;
    Result := True;
  finally
    tr.Close;
    DisposeObject(tr);
  end;
end;

{ ------------------------------------------------------------------ selftest }

function Price_Self_Test(const Dir_: string): Integer;
var
  log: TStringList;
  fails: Integer;

  procedure Check(const Name_: string; Ok_: Boolean; const Info_: string);
  begin
    if Ok_ then
        log.Add('PASS ' + Name_ + ' :: ' + Info_)
    else
      begin
        log.Add('FAIL ' + Name_ + ' :: ' + Info_);
        Inc(fails);
      end;
  end;

  function Price_Of(const Rows_: TProducts; const Sku_: string): Double;
  var
    i: Integer;
  begin
    Result := -1;
    if Price_Find(Rows_, Sku_, i) then
        Result := Rows_[i].Price;
  end;

var
  err, msg: string;
  r: TProducts;
  list: TChanges;
  n, bad, applied, skipped: Integer;
  ok: Boolean;
begin
  fails := 0;
  log := TStringList.Create;
  try
    log.Add('self test :: ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    { FPC has no TDirectory.Delete; the Kit walks the tree. A share that refuses
      to drop the folder is not a reason to abort the run: the schema below is
      idempotent and the seed refuses a non-empty table, so the report states the
      real state either way. }
    try
      Demo_Delete_Tree(Dir_);
    except
      on E: Exception do
          log.Add('note: could not clear the data folder: ' + E.Message);
    end;

    ok := Price_Ensure_Schema(Dir_, err);
    Check('schema created', ok, err);

    n := Price_Seed(Dir_, err);
    Check('seeded 40 products', n = C_Rows, Format('seeded=%d %s', [n, err]));

    ok := Price_Read_Products(Dir_, r, err);
    Check('read 40 products', ok and (Length(r) = C_Rows),
      Format('rows=%d %s', [Length(r), err]));

    list := Price_Validate(Price_Build_List(r), r, bad);
    Check('change file has 40 rows', Length(list) = C_Rows,
      Format('rows=%d', [Length(list)]));
    Check('change file has 3 bad rows', bad = 3, Format('bad=%d', [bad]));
    Check('line 30 is the unknown sku',
      (list[29].Verdict = '表里没有这个 SKU'), list[29].Verdict);

    { Strict: stops at line 30, so 29 rows were written and then undone. }
    ok := Price_Apply(Dir_, True, applied, skipped, msg);
    Check('strict apply reports the stop', ok and (applied = 0) and
      (Pos('第 30 行', msg) > 0), Format('applied=%d skipped=%d %s',
      [applied, skipped, msg]));

    ok := Price_Read_Products(Dir_, r, err);
    Check('strict changed nothing', ok and (Abs(Price_Of(r, 'SKU-001') - 11.0) < 0.001),
      Format('SKU-001=%s %s', [Money(Price_Of(r, 'SKU-001')), err]));

    { Loose: skips the three bad rows and commits the rest. }
    ok := Price_Apply(Dir_, False, applied, skipped, msg);
    Check('loose applied 37 rows', ok and (applied = 37),
      Format('applied=%d %s', [applied, msg]));
    Check('loose skipped 3 rows', skipped = 3, Format('skipped=%d', [skipped]));

    ok := Price_Read_Products(Dir_, r, err);
    Check('SKU-001 now 11.55',
      ok and (Abs(Price_Of(r, 'SKU-001') - 11.55) < 0.001),
      Format('SKU-001=%s', [Money(Price_Of(r, 'SKU-001'))]));
    Check('SKU-030 untouched', Abs(Price_Of(r, 'SKU-030') - 40.0) < 0.001,
      Format('SKU-030=%s', [Money(Price_Of(r, 'SKU-030'))]));
    Check('SKU-035 untouched', Abs(Price_Of(r, 'SKU-035') - 45.0) < 0.001,
      Format('SKU-035=%s', [Money(Price_Of(r, 'SKU-035'))]));
    Check('SKU-040 untouched', Abs(Price_Of(r, 'SKU-040') - 50.0) < 0.001,
      Format('SKU-040=%s', [Money(Price_Of(r, 'SKU-040'))]));

    { Re-applying the same file must not move a single price further. }
    ok := Price_Apply(Dir_, False, applied, skipped, msg);
    ok := ok and Price_Read_Products(Dir_, r, err);
    Check('second loose run keeps 11.55',
      ok and (Abs(Price_Of(r, 'SKU-001') - 11.55) < 0.001),
      Format('applied=%d SKU-001=%s', [applied, Money(Price_Of(r, 'SKU-001'))]));
    Check('second loose run still skips 3', skipped = 3,
      Format('skipped=%d', [skipped]));

    log.Add(Format('RESULT=%s fails=%d', [IfThen(fails = 0, 'PASS', 'FAIL'), fails]));
    { Beside the exe, not inside the folder this test just wiped. }
    log.SaveToFile(Demo_File('selftest', '.log'), TEncoding.UTF8);
    { No WriteLn here: this is a GUI subsystem binary, there is no console, and
      the attempt raises EInOutError 105 that then surfaces as a crash dialog on
      an unattended run. The log file is the report. }
  finally
    log.Free;
  end;
  Result := fails;
end;

{ --------------------------------------------------------------------- form }

procedure TPriceForm.FormCreate(Sender: TObject);
begin
  FDir := Price_Data_Root;
  sgRows.Cells[0, 0] := '序号';
  sgRows.Cells[1, 0] := 'SKU';
  sgRows.Cells[2, 0] := '商品';
  sgRows.Cells[3, 0] := '原价';
  sgRows.Cells[4, 0] := '新价';
  sgRows.Cells[5, 0] := '校验';
  Refresh_View('等待操作', '点「① 准备商品与改价清单」。', 0, nil, nil);
  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

procedure TPriceForm.FormResize(Sender: TObject);
const
  { Widths from the widest value each column shows: a three digit line number, a
    nine character SKU, a price with two decimals, and the longest refusal text.
    Only the product name column grows with the window. }
  COrder = 52;
  CSku = 96;
  CPrice = 84;
  CVerdict = 150;
var
  rest: Integer;
begin
  { A column width change fires another resize notification; without this flag
    the two bounce off each other until the stack ends. }
  if FAdjusting or (sgRows = nil) or (sgRows.ColCount < 6) then
      exit;
  FAdjusting := True;
  try
    rest := sgRows.ClientWidth - COrder - CSku - CPrice * 2 - CVerdict - 12;
    if rest < 120 then
        rest := 120;
    sgRows.ColWidths[0] := COrder;
    sgRows.ColWidths[1] := CSku;
    sgRows.ColWidths[2] := rest;
    sgRows.ColWidths[3] := CPrice;
    sgRows.ColWidths[4] := CPrice;
    sgRows.ColWidths[5] := CVerdict;
  finally
    FAdjusting := False;
  end;
end;

procedure TPriceForm.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  CloseAction := caFree;
  { Closing the last form has to end the message loop the .lpr runs, and a plain
    exit from here would leave that loop spinning. }
  Application.Terminate;
end;

{ One screen holds the whole story: the file on the left with a verdict per row,
  the outcome of the last action on the right. }
procedure TPriceForm.Refresh_View(const Head_, Sub_: string; Level_: Integer;
  const Detail_: TStrings; const Shown_: TChanges);
var
  rows: TProducts;
  list: TChanges;
  err: string;
  i, bad, total, n_changed: Integer;
  r: Integer;
begin
  case Level_ of
    0: begin pnlCard.Color := $00E9F5E8; lblVerdict.Font.Color := C_GREEN; end;
    1: begin pnlCard.Color := $00FAF0E6; lblVerdict.Font.Color := C_AMBER; end;
  else
    begin pnlCard.Color := $00E8E8F7; lblVerdict.Font.Color := C_RED; end;
  end;
  lblVerdict.Caption := Head_;
  lblSub.Caption := Sub_;
  mmoDetail.Lines.Clear;
  if Detail_ <> nil then
      mmoDetail.Lines.Assign(Detail_);

  if not Price_Read_Products(FDir, rows, err) then
    begin
      sgRows.RowCount := 2;
      pnlEmpty.Visible := True;
      lblEmpty.Caption := '读不到商品表：' + err;
      exit;
    end;
  total := Length(rows);
  if total = 0 then
    begin
      sgRows.RowCount := 2;
      pnlEmpty.Visible := True;
      lblEmpty.Caption := '还没有商品，点「① 准备商品与改价清单」';
      sbStatus.SimpleText := '商品 0 · 清单 0 · 不合法 0 · 已改 0 · 数据在 ' +
        CS_Data_Folder;
      exit;
    end;
  pnlEmpty.Visible := False;

  { Shown_ lets a handler show the plan it just executed: re-validating after a
    commit would turn every skipped row into "正常" and contradict the memo. }
  if Shown_ = nil then
      list := Price_Validate(Price_Build_List(rows), rows, bad)
  else
    begin
      list := Shown_;
      bad := 0;
      for i := 0 to Length(list) - 1 do
        if list[i].Verdict <> '' then
            Inc(bad);
    end;
  sgRows.RowCount := Max(2, Length(list) + 1);
  n_changed := 0;
  for i := 0 to total - 1 do
    if Abs(rows[i].Price - Base_Of(i)) > 0.001 then
        Inc(n_changed);
  for i := 0 to Length(list) - 1 do
    begin
      r := i + 1;
      sgRows.Cells[0, r] := IntToStr(list[i].Line_No);
      sgRows.Cells[1, r] := list[i].Sku;
      sgRows.Cells[2, r] := list[i].Name_;
      sgRows.Cells[3, r] := Money(list[i].Old_Price);
      sgRows.Cells[4, r] := Money(list[i].New_Price);
      if list[i].Verdict = '' then
          sgRows.Cells[5, r] := '正常'
      else
          sgRows.Cells[5, r] := list[i].Verdict;
    end;
  { A vertical scrollbar narrows the client area: refit the columns so the plan
    never hides behind a horizontal scrollbar. }
  FormResize(nil);

  { Leave the cursor on the first data row instead of clearing it. With goRowSelect
    a grid whose current row is the fixed header paints that header a second time
    at the top of the data area, and row -1 breaks the same paint. }
  if sgRows.RowCount > 1 then
    begin
      sgRows.Col := 0;
      sgRows.Row := 1;
    end;
  sbStatus.SimpleText := Format('商品 %d · 清单 %d · 不合法 %d · 已改 %d · 数据在 %s',
    [total, Length(list), bad, n_changed, CS_Data_Folder]);
end;

procedure TPriceForm.On_Seed(Sender: TObject);
var
  err: string;
  n, bad, i: Integer;
  detail: TStringList;
  rows: TProducts;
  list: TChanges;
begin
  if not Price_Ensure_Schema(FDir, err) then
    begin
      Refresh_View('建表失败', err, 2, nil, nil);
      exit;
    end;
  n := Price_Seed(FDir, err);
  detail := TStringList.Create;
  try
    if n = 0 then
      begin
        { Already seeded: say so instead of inventing a second catalogue. }
        Price_Read_Products(FDir, rows, err);
        list := Price_Validate(Price_Build_List(rows), rows, bad);
        detail.Add(Format('表里已经有 %d 条商品，没有再灌一遍。', [Length(rows)]));
        detail.Add(Format('改价清单 %d 行，其中 %d 行不合法：', [Length(list), bad]));
        for i := 0 to Length(list) - 1 do
          if list[i].Verdict <> '' then
              detail.Add(Format('  第 %d 行 %s —— %s',
                [list[i].Line_No, list[i].Sku, list[i].Verdict]));
        Refresh_View(Format('商品 %d 条，清单 %d 行', [Length(rows), Length(list)]),
          '想从头演示：关掉窗口，删掉 ' + CS_Data_Folder + ' 文件夹，再打开。',
          1, detail, nil);
        exit;
      end;
    Price_Read_Products(FDir, rows, err);
    list := Price_Validate(Price_Build_List(rows), rows, bad);
    detail.Add(Format('商品 %d 条，改价清单 %d 行。', [Length(rows), Length(list)]));
    detail.Add(Format('其中 %d 行故意写坏，用来演示“整批回滚”：', [bad]));
    for i := 0 to Length(list) - 1 do
      if list[i].Verdict <> '' then
          detail.Add(Format('  第 %d 行 %s —— %s',
            [list[i].Line_No, list[i].Sku, list[i].Verdict]));
    Refresh_View(Format('%d 条商品 + %d 行改价', [n, Length(list)]),
      '先点「② 整批提交」，看它怎么在坏行处整体回滚。', 1, detail, nil);
  finally
    detail.Free;
  end;
end;

procedure TPriceForm.On_Strict(Sender: TObject);
var
  applied, skipped: Integer;
  msg: string;
  detail: TStringList;
begin
  detail := TStringList.Create;
  try
    detail.Add('规则：SKU 必须存在、价格必须大于 0、涨幅不超过 50%。');
    detail.Add('严格模式遇到第一条不合法就回滚整批，一条都不落地。');
    if Price_Apply(FDir, True, applied, skipped, msg) then
      begin
        if applied = 0 then
          begin
            detail.Add('');
            detail.Add(msg);
            Refresh_View('已整批回滚：0 行生效',
              '表里 40 条价格一条没变，可以放心改完清单再来。', 1, detail, nil);
          end
        else
          begin
            detail.Add('');
            detail.Add(Format('提交了 %d 行。', [applied]));
            Refresh_View(Format('已提交 %d 行', [applied]),
              '整批都合法，事务一次性落地。', 0, detail, nil);
          end;
      end
    else
      begin
        detail.Add('');
        detail.Add(msg);
        Refresh_View('提交失败', '事务层报错，详见右侧。', 2, detail, nil);
      end;
  finally
    detail.Free;
  end;
end;

procedure TPriceForm.On_Loose(Sender: TObject);
var
  applied, skipped: Integer;
  msg, err, sub: string;
  detail: TStringList;
  rows, after_: TProducts;
  list: TChanges;
  bad, i, moved, k: Integer;
begin
  detail := TStringList.Create;
  try
    { Validate before the commit: afterwards the prices already moved, so the
      reasons would no longer describe the file the reader is looking at. }
    bad := 0;
    SetLength(rows, 0);
    SetLength(list, 0);
    if Price_Read_Products(FDir, rows, err) then
        list := Price_Validate(Price_Build_List(rows), rows, bad);
    if Price_Apply(FDir, False, applied, skipped, msg) then
      begin
        detail.Add(Format('跳过 %d 行不合法，提交 %d 行。', [skipped, applied]));
        detail.Add('被跳过的商品仍是原价，原因在这里：');
        if msg <> '' then
            detail.Add(msg);
        if bad > 0 then
          begin
            detail.Add('');
            for i := 0 to Length(list) - 1 do
              if list[i].Verdict <> '' then
                  detail.Add(Format('  第 %d 行 %s —— %s',
                    [list[i].Line_No, list[i].Sku, list[i].Verdict]));
          end;
        { The file is fixed, so a second click rewrites the same numbers. Say that
          out loud instead of reporting "committed 37" twice and letting the reader
          wonder whether prices rose again. }
        moved := 0;
        sub := '好行生效，坏行留给人工复核。';
        if (Length(rows) > 0) and Price_Read_Products(FDir, after_, err) then
          begin
            for k := 0 to High(rows) do
              if (k <= High(after_)) and
                (Abs(rows[k].Price - after_[k].Price) > 0.001) then
                  Inc(moved);
            if moved = 0 then
                sub := '这份清单已经生效过，价格一条没动：重复提交不会二次加价。'
            else
                sub := Format('%d 条价格变成新价，坏行留给人工复核。', [moved]);
          end;
        Refresh_View(Format('已提交 %d 行，跳过 %d 行', [applied, skipped]),
          sub, 0, detail, list);
      end
    else
      begin
        detail.Add('');
        detail.Add(msg);
        Refresh_View('提交失败', '事务层报错，详见右侧。', 2, detail, nil);
      end;
  finally
    detail.Free;
  end;
end;

{ ------------------------------------------------------------- test rig }

{ One line per event into <exe prefix>_shots.log beside the PNGs: a white
  rectangle cannot be told apart from a capture that never ran without it. }
procedure Log_Line(const Dir_, Text_: string);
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

procedure Shot_State(Form_: TForm; const Dir_, Name_: string);
begin
  ForceDirectories(Dir_);
  Application.ProcessMessages;
  Form_.Update;
  Sleep(150);
  Demo_Save_Window(Form_, IncludeTrailingPathDelimiter(Dir_) +
    ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_' + Name_ + '.png');
  Log_Line(Dir_, Format('%s %dx%d', [Name_, Form_.ClientWidth, Form_.ClientHeight]));
end;

{ Walks the control tree and reports anything a user would call broken: a child
  that pokes outside its parent's client area, two free-floating children drawn
  on top of each other, or a status bar too short for its own font. Aligned
  children are skipped for the overlap test because alignment is exactly how
  they are meant to share the area. }
function TPriceForm.Verify_Layout: string;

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
        if not c.Visible then
            Continue;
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
        if (not c.Visible) or (c.Align <> alNone) then
            Continue;
        for j := i + 1 to P.ControlCount - 1 do
          begin
            d := P.Controls[j];
            if (not d.Visible) or (d.Align <> alNone) then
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
  if sbStatus.Height < (-sbStatus.Font.Height) + 6 then
      Result := Result + sLineBreak + 'STATUSBAR height=' + IntToStr(sbStatus.Height) +
        ' font=' + IntToStr(sbStatus.Font.Height);
end;

{ Clicks the three buttons in the order the header tells the reader to, taking a
  picture of each state. Nothing here is a private hook: these are the same
  OnClick handlers a mouse would reach. }
procedure TPriceForm.Capture_Tour(const Dir_: string);
var
  s: TStringList;
  p, prefix: string;
begin
  ForceDirectories(Dir_);
  prefix := ChangeFileExt(ExtractFileName(ParamStr(0)), '');
  DeleteFile(IncludeTrailingPathDelimiter(Dir_) + prefix + '_shots.log');
  Log_Line(Dir_, Format('tour start %dx%d', [ClientWidth, ClientHeight]));

  Shot_State(Self, Dir_, 'page1_ready');
  Log_Line(Dir_, 'page1 ' + lblVerdict.Caption);

  btnSeed.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Self, Dir_, 'page2_seeded');
  Log_Line(Dir_, 'page2 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnStrict.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Self, Dir_, 'page3_strict_rollback');
  Log_Line(Dir_, 'page3 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnLoose.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Self, Dir_, 'page4_loose_commit');
  Log_Line(Dir_, 'page4 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnLoose.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Self, Dir_, 'page5_loose_again');
  Log_Line(Dir_, 'page5 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  p := IncludeTrailingPathDelimiter(Dir_) + prefix + '_layout.log';
  s := TStringList.Create;
  try
    s.Add(Format('%dx%d', [ClientWidth, ClientHeight]));
    if Verify_Layout = '' then
        s.Add('OK')
    else
        s.Add(Trim(Verify_Layout));
    s.SaveToFile(p, TEncoding.UTF8);
  finally
    s.Free;
  end;
  Log_Line(Dir_, 'tour done');
  Demo_Log('capture tour done dir=' + Dir_);
end;

end.

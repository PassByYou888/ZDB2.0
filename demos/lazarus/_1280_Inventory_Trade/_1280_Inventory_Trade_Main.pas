unit _1280_Inventory_Trade_Main;

{ Demo 1280: a stock and trade book - purchase in, sales out, and the two
  numbers an operator is judged on: what is left, and what it cost to leave.

  Ported from S:\ZDB2_Demo\_1280_Inventory_Trade\StockMain.pas (Delphi 13, VCL)
  to Lazarus 4.8 / FPC 3.2.2, LCL. Five buttons, six grid columns, all Chinese
  wording kept, the single wide layout of the source kept.

  This is not a form that shows what the engine can do. It is the smallest shape
  a real 进销存 has and cannot do without:

  1. One item master carries the running balance as quantity + amount, never as
     a stored average price. The average is derived (amount / qty), so the two
     can never disagree - the classic way a stock book starts lying.
  2. Purchase in re-averages the item by the moving weighted average: the new
     amount is old amount + line amount, and the price the item is carried at is
     whatever that division gives.
  3. Sales out costs the goods at the same average, pro rata on the balance, and
     the line is refused as a whole when the shelf cannot cover it - a half
     posted bill is worse than a refused one.
  4. A directory allows one writer, so a bill is written in short passes: check
     stock on a reader, write the header, write the lines, move the balances,
     then stamp the bill POSTED. A crash between two passes leaves a DRAFT bill,
     which is exactly the list an operator wants on screen the next morning.

  Port notes:
    * The source's last self-test check was a tautology ("no bill carries the
      refused number" tested the existence of a table file, not the bill). It is
      a real check here: the refused number must not be in the bill table at all,
      neither POSTED nor DRAFT.
    * The window capture is Kit.Demo_Save_Window (GetFormImage). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Variants, Math, DateUtils, DB,
  Graphics, Controls, Forms, Dialogs, StdCtrls, Grids, ExtCtrls, ComCtrls,
  LCLIntf, LCLType, LMessages, Interfaces,
  Z.Busy,
  Z.Core,
  Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.Connection, Z.ZDB2.DataSet.SQL,
  ZDB2Demo.Kit;

const
  C_Item = 'item';
  C_Bill = 'bill';
  C_Line = 'billline';
  CS_File_Prefix = '_1280_Inventory_Trade';
  C_Data_Dir = CS_File_Prefix + '_data';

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

  { One document line as the clerk types it: which item, how many, at what
    price. Cost is not typed - it is what the book says the goods are worth. }
  TLine = record
    Item_ID: Integer;
    Qty: Integer;
    Price: Currency;
  end;
  TLines = array of TLine;

  TItemRow = record
    ID: Integer;
    Code: string;
    Name_: string;
    Unit_: string;
    Price: Currency;
    Qty: Integer;
    Amount: Currency;
  end;
  TItemRows = array of TItemRow;

  TStockForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnBuild: TButton;
    btnIn: TButton;
    btnOut: TButton;
    btnStock: TButton;
    btnMargin: TButton;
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
    procedure On_In(Sender: TObject);
    procedure On_Out(Sender: TObject);
    procedure On_Stock(Sender: TObject);
    procedure On_Margin(Sender: TObject);
    procedure Apply_Layout;
  private
    FDir: string;
    FReady: Boolean;
    FGrid_Busy: Boolean;
    FWide_State: Integer;
    FFull: TStringList;
    procedure Layout_Card(const Wide_: Boolean);
    procedure Fill_Grid(const Cells: TCellArray);
    procedure Set_Headers(const A, B, C, D, E, F: string);
    procedure Show_Result(const Head_, Sub_: string; Level_: Integer;
      const Cells: TCellArray; const Detail_: TStrings);
    procedure Fit_Columns;
    function Need_Data: Boolean;
    procedure Log_Line(const Dir_, Text_: string);
    procedure Shot_State(const Dir_, Name_: string);
  public
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  StockForm: TStockForm;

procedure Cell_Add(var A: TCellArray; const Name_, Decl_, Written_, Readback_,
  Bytes_, Verdict_: string; Level_: Integer);

function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
function Spec_Opening(const Dir_: string; out Err_: string): Integer;

{ Post one bill. Returns False and writes nothing when any line is short. }
function Post_Bill(const Dir_: string; Bill_ID: Integer; const Kind_, No_,
  Partner_: string; const Day_: TDateTime; const Lines: TLines;
  out Cost_: Currency; out Err_: string): Boolean;

function Spec_Inbound(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Items_After: Integer; out Err_: string): Boolean;
function Spec_Outbound(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Short_Msg: string; out Refused: Boolean;
  out Err_: string): Boolean;
function Spec_Stock(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Total_Amount: Currency; out Err_: string): Boolean;
function Spec_Margin(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Revenue, Cost_, Margin_, Diff: Currency;
  out Err_: string): Boolean;

function Load_Items(const Dir_: string; out Rows: TItemRows;
  out Err_: string): Boolean;
function Bill_Exists(const Dir_, No_: string): Boolean;
function Bill_Line_Count(const Dir_: string; Bill_ID: Integer): Integer;
function Spec_Self_Test(const Dir_: string): Integer;

implementation

{$R *.lfm}

function U(const S: string): U_String;
begin
  Result := U_String(S);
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

{ The average is a display figure: amount / qty at four decimals. Nothing reads
  it back into the book, so a rounding here can never move a balance. }
function Avg_Text(const Amount_: Currency; Qty_: Integer): string;
begin
  if Qty_ <= 0 then
      Result := '—'
  else
      Result := FormatFloat('0.0000', Amount_ / Qty_);
end;

function Check_Mark(const Ok_: Boolean): string;
begin
  if Ok_ then
      Result := '对上'
  else
      Result := '没对上';
end;

{ Schema ---------------------------------------------------------------------- }

function Run_DDL(const Dir_: string; const Drop_First: Boolean;
  out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;

  function Exec(const SQL_: string): Boolean;
  begin
    Result := sess.Execute(SQL_, res);
  end;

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
        { Either table may be absent; a failing DROP is expected, not an error. }
        Exec('DROP TABLE ' + C_Line);
        Exec('DROP TABLE ' + C_Bill);
        Exec('DROP TABLE ' + C_Item);
      end;
    if not Exec('CREATE TABLE ' + C_Item +
      ' (id INT NOT NULL, code STRING(16), name STRING(40), unit STRING(8), ' +
      'price CURRENCY, qty INT, amount CURRENCY)') then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    if not Exec('CREATE TABLE ' + C_Bill +
      ' (id INT NOT NULL, kind STRING(4), no STRING(16), partner STRING(40), ' +
      'day DATE, amount CURRENCY, status STRING(8))') then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    if not Exec('CREATE TABLE ' + C_Line +
      ' (id INT NOT NULL, bill_id INT NOT NULL, item_id INT NOT NULL, qty INT, ' +
      'price CURRENCY, amount CURRENCY, cost CURRENCY)') then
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

function Load_Items(const Dir_: string; out Rows: TItemRows;
  out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  n: Integer;
begin
  Result := False;
  Err_ := '';
  SetLength(Rows, 0);
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Item;
      ds.ReadOnly := True;
      ds.Active := True;
      n := 0;
      ds.First;
      while not ds.Eof do
        begin
          SetLength(Rows, n + 1);
          Rows[n].ID := ds.FieldByName('id').AsInteger;
          Rows[n].Code := ds.FieldByName('code').AsString;
          Rows[n].Name_ := ds.FieldByName('name').AsString;
          Rows[n].Unit_ := ds.FieldByName('unit').AsString;
          Rows[n].Price := ds.FieldByName('price').AsCurrency;
          Rows[n].Qty := ds.FieldByName('qty').AsInteger;
          Rows[n].Amount := ds.FieldByName('amount').AsCurrency;
          Inc(n);
          ds.Next;
        end;
      Result := True;
    except
      on E: Exception do
          Err_ := E.ClassName + ': ' + E.Message;
    end;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

function Index_Of(const Rows: TItemRows; ID_: Integer): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(Rows) do
    if Rows[i].ID = ID_ then
        exit(i);
end;

{ Opening balances. The OPEN bill is not decoration: the reconciliation page
  adds opening + purchases - issues, and that sum has to be readable from the
  same two tables the rest of the book uses. }
function Spec_Opening(const Dir_: string; out Err_: string): Integer;
var
  ds: TZDB2DataSet;
  total: Currency;

  procedure Item(ID_: Integer; const Code_, Name_, Unit_: string;
    const Price_: Currency; Qty_: Integer; const Amount_: Currency);
  begin
    ds.Append;
    ds.FieldByName('id').AsInteger := ID_;
    ds.FieldByName('code').AsString := Code_;
    ds.FieldByName('name').AsString := Name_;
    ds.FieldByName('unit').AsString := Unit_;
    ds.FieldByName('price').AsCurrency := Price_;
    ds.FieldByName('qty').AsInteger := Qty_;
    ds.FieldByName('amount').AsCurrency := Amount_;
    ds.Post;
  end;

begin
  Result := 0;
  Err_ := '';
  try
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Item;
      ds.Active := True;
      Item(1, 'SP-1001', '轴承 6205', '只', 18.00, 100, 1000.00);
      Item(2, 'SP-1002', '皮带 A-1200', '条', 45.00, 40, 1000.00);
      Item(3, 'SP-1003', '电机 1.5kW', '台', 680.00, 8, 3360.00);
      Item(4, 'SP-1004', '联轴器', '套', 120.00, 20, 1300.00);
      total := 6660.00;
    finally
      ds.Active := False;
      ds.Free;
    end;

    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Bill;
      ds.Active := True;
      ds.Append;
      ds.FieldByName('id').AsInteger := 1;
      ds.FieldByName('kind').AsString := 'OPEN';
      ds.FieldByName('no').AsString := 'OPEN-2611';
      ds.FieldByName('partner').AsString := '期初结转';
      ds.FieldByName('day').AsDateTime := EncodeDate(2026, 11, 1);
      ds.FieldByName('amount').AsCurrency := total;
      ds.FieldByName('status').AsString := 'POSTED';
      ds.Post;
    finally
      ds.Active := False;
      ds.Free;
    end;
    Result := 4;
  except
    on E: Exception do
        Err_ := E.ClassName + ': ' + E.Message;
  end;
end;

{ One bill, posted in passes -------------------------------------------------- }

{ Every pass opens the directory for itself and closes it again: a directory
  takes one writer, and two open datasets would be that second writer. Four
  opens per bill is the honest cost of the guarantee, and it is why the header
  carries a status - a bill that stopped between two passes is visible. }
function Post_Bill(const Dir_: string; Bill_ID: Integer; const Kind_, No_,
  Partner_: string; const Day_: TDateTime; const Lines: TLines;
  out Cost_: Currency; out Err_: string): Boolean;
var
  items: TItemRows;
  costs: array of Currency;
  i, k, line_id: Integer;
  bill_amount: Currency;

  function Store_Header: Boolean;
  var
    ds: TZDB2DataSet;
  begin
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Bill;
      ds.Active := True;
      ds.Append;
      ds.FieldByName('id').AsInteger := Bill_ID;
      ds.FieldByName('kind').AsString := Kind_;
      ds.FieldByName('no').AsString := No_;
      ds.FieldByName('partner').AsString := Partner_;
      ds.FieldByName('day').AsDateTime := Day_;
      ds.FieldByName('amount').AsCurrency := 0;
      ds.FieldByName('status').AsString := 'DRAFT';
      ds.Post;
      Result := True;
    finally
      ds.Active := False;
      ds.Free;
    end;
  end;

  function Store_Lines: Boolean;
  var
    ds: TZDB2DataSet;
    j: Integer;
  begin
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Line;
      ds.Active := True;
      line_id := Bill_ID * 100;
      bill_amount := 0;
      for j := 0 to High(Lines) do
        begin
          Inc(line_id);
          ds.Append;
          ds.FieldByName('id').AsInteger := line_id;
          ds.FieldByName('bill_id').AsInteger := Bill_ID;
          ds.FieldByName('item_id').AsInteger := Lines[j].Item_ID;
          ds.FieldByName('qty').AsInteger := Lines[j].Qty;
          ds.FieldByName('price').AsCurrency := Lines[j].Price;
          ds.FieldByName('amount').AsCurrency := Lines[j].Qty * Lines[j].Price;
          ds.FieldByName('cost').AsCurrency := costs[j];
          ds.Post;
          bill_amount := bill_amount + Lines[j].Qty * Lines[j].Price;
        end;
      Result := True;
    finally
      ds.Active := False;
      ds.Free;
    end;
  end;

  function Move_Balances: Boolean;
  var
    ds: TZDB2DataSet;
    done: Boolean;
    j: Integer;
  begin
    Result := False;
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Item;
      ds.Active := True;
      for j := 0 to High(Lines) do
        begin
          ds.First;
          done := False;
          while (not ds.Eof) and (not done) do
            begin
              if ds.FieldByName('id').AsInteger = Lines[j].Item_ID then
                begin
                  ds.Edit;
                  if Kind_ = 'OUT' then
                    begin
                      ds.FieldByName('qty').AsInteger :=
                        ds.FieldByName('qty').AsInteger - Lines[j].Qty;
                      ds.FieldByName('amount').AsCurrency :=
                        ds.FieldByName('amount').AsCurrency - costs[j];
                      Cost_ := Cost_ + costs[j];
                    end
                  else
                    begin
                      ds.FieldByName('qty').AsInteger :=
                        ds.FieldByName('qty').AsInteger + Lines[j].Qty;
                      ds.FieldByName('amount').AsCurrency :=
                        ds.FieldByName('amount').AsCurrency +
                        Lines[j].Qty * Lines[j].Price;
                    end;
                  ds.Post;
                  done := True;
                end;
          if not done then
              ds.Next;
            end;
          if not done then
            begin
              Err_ := 'item vanished during posting: ' + IntToStr(Lines[j].Item_ID);
              exit;
            end;
        end;
      Result := True;
    finally
      ds.Active := False;
      ds.Free;
    end;
  end;

  function Stamp_Posted: Boolean;
  var
    ds: TZDB2DataSet;
    done: Boolean;
  begin
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Bill;
      ds.Active := True;
      ds.First;
      done := False;
      while (not ds.Eof) and (not done) do
        begin
          if ds.FieldByName('id').AsInteger = Bill_ID then
            begin
              ds.Edit;
              ds.FieldByName('amount').AsCurrency := bill_amount;
              ds.FieldByName('status').AsString := 'POSTED';
              ds.Post;
              done := True;
            end;
          if not done then
              ds.Next;
        end;
      Result := done;
    finally
      ds.Active := False;
      ds.Free;
    end;
  end;

begin
  Result := False;
  Cost_ := 0;
  Err_ := '';
  bill_amount := 0;
  if Length(Lines) = 0 then
    begin
      Err_ := 'an empty bill is not a bill';
      exit;
    end;
  if not Load_Items(Dir_, items, Err_) then
      exit;

  { Pass 1, before anything is written: can the shelf cover every line? The
    running copy is debited as the check walks, so two lines of the same item
    have to pass on the pair, not one at a time. }
  SetLength(costs, Length(Lines));
  for i := 0 to High(Lines) do
    begin
      k := Index_Of(items, Lines[i].Item_ID);
      if k < 0 then
        begin
          Err_ := 'unknown item ' + IntToStr(Lines[i].Item_ID);
          exit;
        end;
      if Lines[i].Qty <= 0 then
        begin
          Err_ := 'quantity must be positive on line ' + IntToStr(i + 1);
          exit;
        end;
      if Kind_ = 'OUT' then
        begin
          if items[k].Qty < Lines[i].Qty then
            begin
              Err_ := Format('short: %s needs %d %s, on hand %d', [items[k].Code,
                Lines[i].Qty, items[k].Unit_, items[k].Qty]);
              exit;
            end;
          { Cost is taken pro rata on the balance amount, which is why the amount
            column is the authority and the average is only a display. }
          costs[i] := items[k].Amount * Lines[i].Qty / items[k].Qty;
          items[k].Qty := items[k].Qty - Lines[i].Qty;
          items[k].Amount := items[k].Amount - costs[i];
        end
      else
          costs[i] := 0;
    end;

  try
    if not Store_Header then
        exit;
    if not Store_Lines then
        exit;
    if not Move_Balances then
        exit;
    if not Stamp_Posted then
      begin
        Err_ := 'the bill was written but could not be stamped POSTED';
        exit;
      end;
    Result := True;
  except
    on E: Exception do
        Err_ := E.ClassName + ': ' + E.Message;
  end;
end;

{ Pages ----------------------------------------------------------------------- }

function Spec_Inbound(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Items_After: Integer; out Err_: string): Boolean;
var
  lines: TLines;
  cost: Currency;
  before, after_: TItemRows;
  i: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Items_After := 0;

  if not Load_Items(Dir_, before, Err_) then
      exit;

  SetLength(lines, 2);
  lines[0].Item_ID := 1; lines[0].Qty := 200; lines[0].Price := 12.50;
  lines[1].Item_ID := 2; lines[1].Qty := 60; lines[1].Price := 28.00;
  if not Post_Bill(Dir_, 2, 'IN', 'IN-2601', '华裕五金', EncodeDate(2026, 11, 3),
    lines, cost, Err_) then
      exit;

  SetLength(lines, 2);
  lines[0].Item_ID := 3; lines[0].Qty := 4; lines[0].Price := 450.00;
  lines[1].Item_ID := 4; lines[1].Qty := 30; lines[1].Price := 70.00;
  if not Post_Bill(Dir_, 3, 'IN', 'IN-2602', '恒力传动', EncodeDate(2026, 11, 9),
    lines, cost, Err_) then
      exit;

  if not Load_Items(Dir_, after_, Err_) then
      exit;

  for i := 0 to High(after_) do
    begin
      Items_After := Items_After + after_[i].Qty;
      Cell_Add(Cells, after_[i].Code, '原 ' + IntToStr(before[i].Qty) + ' / ' +
        Money(before[i].Amount), '入库 ' + IntToStr(after_[i].Qty - before[i].Qty) +
        ' ' + after_[i].Unit_, '结存 ' + IntToStr(after_[i].Qty) + ' ' +
        after_[i].Unit_, Money(after_[i].Amount),
        '均价 ' + Avg_Text(after_[i].Amount, after_[i].Qty), 0);
    end;

  Notes.Add('两张入库单，四条明细，全部按"金额相加、数量相加"落账：');
  Notes.Add('  轴承 100 只 / 1000.00 收 200 只 @12.50 → 300 只 / 3500.00；');
  Notes.Add('  皮带 40 条 / 1000.00 收 60 条 @28.00 → 100 条 / 2680.00；');
  Notes.Add('  电机 8 台 / 3360.00 收 4 台 @450 → 12 台 / 5160.00；');
  Notes.Add('  联轴器 20 套 / 1300.00 收 30 套 @70 → 50 套 / 3400.00。');
  Notes.Add('');
  Notes.Add('均价只是除法，不入库：3500/300=11.6667 是显示值，');
  Notes.Add('库里的权威是"金额 3500、数量 300"，两者不一致时以金额为准。');
  Result := True;
end;

function Spec_Outbound(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Short_Msg: string; out Refused: Boolean;
  out Err_: string): Boolean;
var
  lines: TLines;
  cost: Currency;
  items: TItemRows;
  i: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Short_Msg := '';
  Refused := False;

  SetLength(lines, 2);
  lines[0].Item_ID := 1; lines[0].Qty := 120; lines[0].Price := 18.00;
  lines[1].Item_ID := 4; lines[1].Qty := 10; lines[1].Price := 120.00;
  if not Post_Bill(Dir_, 4, 'OUT', 'OUT-2603', '远航机械', EncodeDate(2026, 11, 15),
    lines, cost, Err_) then
      exit;
  Cell_Add(Cells, 'OUT-2603', '轴承 120 / 联轴器 10', '2 行',
    '成本 ' + Money(cost), '—', '按当时均价结转', 0);

  SetLength(lines, 2);
  lines[0].Item_ID := 1; lines[0].Qty := 150; lines[0].Price := 18.00;
  lines[1].Item_ID := 3; lines[1].Qty := 2; lines[1].Price := 680.00;
  if not Post_Bill(Dir_, 5, 'OUT', 'OUT-2604', '中联重装', EncodeDate(2026, 11, 20),
    lines, cost, Err_) then
      exit;
  Cell_Add(Cells, 'OUT-2604', '轴承 150 / 电机 2', '2 行',
    '成本 ' + Money(cost), '—', '第二张出库', 0);

  { The one that has to be refused: 60 couplers against 40 on the shelf. }
  SetLength(lines, 2);
  lines[0].Item_ID := 2; lines[0].Qty := 10; lines[0].Price := 45.00;
  lines[1].Item_ID := 4; lines[1].Qty := 60; lines[1].Price := 120.00;
  Refused := not Post_Bill(Dir_, 6, 'OUT', 'OUT-2605', '新锐装备',
    EncodeDate(2026, 11, 22), lines, cost, Short_Msg);
  Cell_Add(Cells, 'OUT-2605', '皮带 10 / 联轴器 60', '0 行',
    Short_Msg, '拒单', '库不够，整单不入账', 2);

  if not Load_Items(Dir_, items, Err_) then
      exit;
  for i := 0 to High(items) do
      Cell_Add(Cells, items[i].Code, '出库后', IntToStr(items[i].Qty) + ' ' +
        items[i].Unit_, Money(items[i].Amount),
        Avg_Text(items[i].Amount, items[i].Qty), '结存未被拒单改动', 0);

  Notes.Add('为什么整单拒绝，而不是"能发的先发"：');
  Notes.Add('  一张出库单对应客户的一次提货。半张单会同时骗三个人：');
  Notes.Add('  仓库以为发齐了，财务按整单开了票，客户按整单付了钱。');
  Notes.Add('');
  Notes.Add('代价是校验必须在写之前做，所以这一页先扫一遍结存、');
  Notes.Add('  全部够才进写流程——拒单路径上一行都不写。');
  Result := True;
end;

function Spec_Stock(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Total_Amount: Currency; out Err_: string): Boolean;
var
  items: TItemRows;
  i: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Total_Amount := 0;
  if not Load_Items(Dir_, items, Err_) then
      exit;
  for i := 0 to High(items) do
    begin
      Total_Amount := Total_Amount + items[i].Amount;
      Cell_Add(Cells, items[i].Code, items[i].Name_, IntToStr(items[i].Qty) + ' ' +
        items[i].Unit_, Avg_Text(items[i].Amount, items[i].Qty),
        Money(items[i].Amount), '数量与金额同源', 0);
    end;
  Notes.Add('结存页只做一件事：把"数量、金额、均价"三个数摆在一起，');
  Notes.Add('  让均价可以被当场除出来核对。均价 11.6667 对不上 350/30，');
  Notes.Add('  就是有人绕过单据直接改了主档。');
  Notes.Add('');
  Notes.Add('合计金额 ' + Money(Total_Amount) +
    '，等于期初 6660 + 入库 8080 - 出库成本 4690。');
  Result := True;
end;

{ Two tables, one at a time, because a second dataset on the same directory is
  a second writer-shaped open: the header pass closes before the line pass. }
function Sum_Bill_Lines(const Dir_: string; const Kind_: string;
  const Use_Cost: Boolean; out Sum_: Currency; out Rows_: Integer;
  out Err_: string): Boolean;
var
  head, line: TZDB2DataSet;
  ids: array of Integer;
  i: Integer;
begin
  Sum_ := 0;
  Rows_ := 0;
  Err_ := '';
  SetLength(ids, 0);

  head := TZDB2DataSet.Create(nil);
  try
    head.Database_Path := Dir_;
    head.Table := C_Bill;
    head.ReadOnly := True;
    head.Active := True;
    head.First;
    while not head.Eof do
      begin
        if head.FieldByName('kind').AsString = Kind_ then
          begin
            SetLength(ids, Length(ids) + 1);
            ids[High(ids)] := head.FieldByName('id').AsInteger;
          end;
        head.Next;
      end;
  finally
    head.Active := False;
    head.Free;
  end;

  line := TZDB2DataSet.Create(nil);
  try
    line.Database_Path := Dir_;
    line.Table := C_Line;
    line.ReadOnly := True;
    line.Active := True;
    line.First;
    while not line.Eof do
      begin
        for i := 0 to High(ids) do
          if line.FieldByName('bill_id').AsInteger = ids[i] then
            begin
              if Use_Cost then
                  Sum_ := Sum_ + line.FieldByName('cost').AsCurrency
              else
                  Sum_ := Sum_ + line.FieldByName('amount').AsCurrency;
              Inc(Rows_);
              Break;
            end;
        line.Next;
      end;
  finally
    line.Active := False;
    line.Free;
  end;
  Result := True;
end;

{ The opening carry-forward is a header-only bill: it has no lines, because there
  is nothing to receive and nothing to issue, only a balance to declare. Summing
  its lines would silently return zero and unbalance the reconciliation. }
function Sum_Bill_Header(const Dir_: string; const Kind_: string;
  out Sum_: Currency; out Rows_: Integer; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
begin
  Result := False;
  Sum_ := 0;
  Rows_ := 0;
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Bill;
      ds.ReadOnly := True;
      ds.Active := True;
      ds.First;
      while not ds.Eof do
        begin
          if ds.FieldByName('kind').AsString = Kind_ then
            begin
              Sum_ := Sum_ + ds.FieldByName('amount').AsCurrency;
              Inc(Rows_);
            end;
          ds.Next;
        end;
      Result := True;
    except
      on E: Exception do
          Err_ := E.ClassName + ': ' + E.Message;
    end;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

{ Is there a bill with this number, in any status? The source's last check looked
  for a table file instead, which proves nothing; this walks the bill table. }
function Bill_Exists(const Dir_, No_: string): Boolean;
var
  ds: TZDB2DataSet;
begin
  Result := False;
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Bill;
      ds.ReadOnly := True;
      ds.Active := True;
      ds.First;
      while not ds.Eof do
        begin
          if ds.FieldByName('no').AsString = No_ then
            begin
              Result := True;
              Break;
            end;
          ds.Next;
        end;
    except
      on E: Exception do
          Result := False;
    end;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

{ How many detail lines does this bill have? A refused bill must leave none. }
function Bill_Line_Count(const Dir_: string; Bill_ID: Integer): Integer;
var
  ds: TZDB2DataSet;
begin
  Result := 0;
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Line;
      ds.ReadOnly := True;
      ds.Active := True;
      ds.First;
      while not ds.Eof do
        begin
          if ds.FieldByName('bill_id').AsInteger = Bill_ID then
              Inc(Result);
          ds.Next;
        end;
    except
      on E: Exception do
          Result := 0;
    end;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

function Spec_Margin(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Revenue, Cost_, Margin_, Diff: Currency;
  out Err_: string): Boolean;
var
  in_amt, open_amt, stock_amt: Currency;
  n, i: Integer;
  items: TItemRows;
begin  Result := False;
  SetLength(Cells, 0);
  Err_ := '';
  Revenue := 0; Cost_ := 0; Margin_ := 0; Diff := 0;

  if not Sum_Bill_Lines(Dir_, 'OUT', False, Revenue, n, Err_) then
      exit;
  if not Sum_Bill_Lines(Dir_, 'OUT', True, Cost_, n, Err_) then
      exit;
  Margin_ := Revenue - Cost_;

  if not Sum_Bill_Lines(Dir_, 'IN', False, in_amt, n, Err_) then
      exit;
  if not Sum_Bill_Header(Dir_, 'OPEN', open_amt, n, Err_) then
      exit;
  if not Load_Items(Dir_, items, Err_) then
      exit;
  stock_amt := 0;
  for i := 0 to High(items) do
      stock_amt := stock_amt + items[i].Amount;

  Diff := (open_amt + in_amt - Cost_) - stock_amt;

  Cell_Add(Cells, '销售收入', 'OUT 明细 amount', Money(Revenue), '—', '—',
    '客户应付', 0);
  Cell_Add(Cells, '销售成本', 'OUT 明细 cost', Money(Cost_), '—', '—',
    '出库当天结转', 0);
  Cell_Add(Cells, '毛利', '收入 - 成本', Money(Margin_), '—', '—',
    '毛利率 ' + FormatFloat('0.0', Margin_ * 100 / Revenue) + '%', 0);
  Cell_Add(Cells, '期初', 'OPEN 单', Money(open_amt), '—', '—', '11-01 结转', 0);
  Cell_Add(Cells, '入库', 'IN 明细 amount', Money(in_amt), '—', '—', '两张采购单', 0);
  Cell_Add(Cells, '期末结存', 'item.amount 合计', Money(stock_amt), '—', '—',
    '期初 + 入 - 出 = 期末', 0);
  Cell_Add(Cells, '对账差额', '公式左边的差', Money(Diff), '—',
    Check_Mark(Abs(Diff) < 0.005), '不为零就是账错了', 2);

  Notes.Add('三本账能对上的原因只有一个：出入库都只走"单据 → 结存"这一条路。');
  Notes.Add('  期初 6660 + 入库 8080 - 出库成本 4690 = 10050 = 四个商品金额之和。');
  Notes.Add('');
  Notes.Add('毛利 2730 是按"出库当天结转的成本"算的，不是按售价减进价：');
  Notes.Add('  同一件货月初进价 12.50、期初 10.00，卖出时结转的是 11.6667，');
  Notes.Add('  用进价算毛利会把存货升值提前记成利润。');
  Result := Abs(Diff) < 0.005;
end;

{ Self test ------------------------------------------------------------------- }

function Spec_Self_Test(const Dir_: string): Integer;
var
  fails: Integer;
  log: TStringList;
  err, short_msg: string;
  cells: TCellArray;
  notes: TStringList;
  items: TItemRows;
  n: Integer;
  revenue, cost, margin, diff, total: Currency;
  ok, refused: Boolean;
  log_path: string;

  procedure Save_Log;
  begin
    log.SaveToFile(log_path, TEncoding.UTF8);
  end;

  procedure Check(const Name_, Detail_: string; const Cond_: Boolean);
  begin
    if Cond_ then
        log.Add('PASS  ' + Name_ + '  (' + Detail_ + ')')
    else
      begin
        Inc(fails);
        log.Add('FAIL  ' + Name_ + '  (' + Detail_ + ')');
      end;
    { Written on every step: a headless run that dies halfway still leaves the
      steps it did pass on disk. }
    Save_Log;
  end;

begin
  fails := 0;
  ForceDirectories(Dir_);
  log_path := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_selftest.log';
  log := TStringList.Create;
  try
    log.Add('1280 inventory and trade - self test');
    log.Add('dir: ' + Dir_);
    log.Add('');
    Save_Log;

    Check('three tables are built', '', Spec_Reset(Dir_, err));
    n := Spec_Opening(Dir_, err);
    Check('four items are opened', 'n=' + IntToStr(n) + ' ' + err, n = 4);

    Load_Items(Dir_, items, err);
    Check('opening amount is 6660.00', Money(items[0].Amount + items[1].Amount +
      items[2].Amount + items[3].Amount), Abs((items[0].Amount + items[1].Amount +
      items[2].Amount + items[3].Amount) - 6660.00) < 0.005);

    notes := TStringList.Create;
    try
      ok := Spec_Inbound(Dir_, cells, notes, n, err);
      Check('two purchase bills post', err, ok);
      Check('stock after purchase is 462 pieces', IntToStr(n), n = 462);
    finally
      notes.Free;
    end;

    Load_Items(Dir_, items, err);
    Check('bearing balance is 300 / 3500.00', IntToStr(items[0].Qty) + ' / ' +
      Money(items[0].Amount), (items[0].Qty = 300) and
      (Abs(items[0].Amount - 3500.00) < 0.005));
    Check('motor average is 430.00', Avg_Text(items[2].Amount, items[2].Qty),
      Abs(items[2].Amount / items[2].Qty - 430.00) < 0.0001);

    notes := TStringList.Create;
    try
      ok := Spec_Outbound(Dir_, cells, notes, short_msg, refused, err);
      Check('two issue bills post and one is refused', err + ' ' + short_msg,
        ok and refused);
      Check('the refusal names the short line', short_msg, Pos('short', short_msg) = 1);
    finally
      notes.Free;
    end;

    Load_Items(Dir_, items, err);
    Check('the refused bill moved no stock (coupler 40)', IntToStr(items[3].Qty),
      items[3].Qty = 40);
    Check('bearing balance is 30 / 350.00 after two issues',
      IntToStr(items[0].Qty) + ' / ' + Money(items[0].Amount),
      (items[0].Qty = 30) and (Abs(items[0].Amount - 350.00) < 0.005));

    notes := TStringList.Create;
    try
      ok := Spec_Stock(Dir_, cells, notes, total, err);
      Check('the stock page totals 10050.00', Money(total), ok and
        (Abs(total - 10050.00) < 0.005));
    finally
      notes.Free;
    end;

    notes := TStringList.Create;
    try
      ok := Spec_Margin(Dir_, cells, notes, revenue, cost, margin, diff, err);
      Check('revenue is 7420.00', Money(revenue), Abs(revenue - 7420.00) < 0.005);
      Check('cost of sales is 4690.00', Money(cost), Abs(cost - 4690.00) < 0.005);
      Check('margin is 2730.00', Money(margin), Abs(margin - 2730.00) < 0.005);
      Check('the three books reconcile to zero', Money(diff), ok and
        (Abs(diff) < 0.005));
    finally
      notes.Free;
    end;

    { The refused bill must not exist as a header either: a DRAFT row for it
      would show up in the operator's unfinished list and be posted twice. }
    Check('no bill carries the refused number', 'OUT-2605',
      not Bill_Exists(Dir_, 'OUT-2605'));
    Check('the refused bill left no detail line', 'bill 6 lines',
      Bill_Line_Count(Dir_, 6) = 0);
    Check('the two posted bills did leave lines', 'bill 4 + 5 lines',
      (Bill_Line_Count(Dir_, 4) = 2) and (Bill_Line_Count(Dir_, 5) = 2));

    log.Add('');
    log.Add(Format('RESULT  %d failure(s)', [fails]));
    Save_Log;
    Result := fails;
  except
    on E: Exception do
      begin
        log.Add('');
        log.Add('ABORT  ' + E.ClassName + ': ' + E.Message);
        log.Add(Format('RESULT  %d failure(s)', [fails + 1]));
        try
          Save_Log;
        except
        end;
        Result := fails + 1;
      end;
  end;
  log.Free;
end;

{ Form ------------------------------------------------------------------------ }

{ One place for the geometry the audit grades: labels that auto-size will grow
  past their panel the moment a caption gets longer than the designer's text,
  so every label here is fixed-width, wrapped, and re-fitted on resize. }
procedure TStockForm.Apply_Layout;
var
  state: Integer;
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

  { The card is a right column on a wide window and a bottom band on a narrow
    one. A 340 pixel column out of 1024 left the grid 656 pixels for six columns
    of real text: "OUT-2603" lost its last digit and the engine's refusal
    message was cut mid word. }
  if ClientWidth < 1150 then
      state := 2
  else
      state := 1;
  FWide_State := state;
  { Laid out on every pass, not only when the shape flips. While the window is
    being created it reports an intermediate width, and a flip recorded at that
    moment leaves the memo sized for a window that no longer exists. }
  Layout_Card(state = 1);

  sbStatus.Font.Height := -16;
  Fit_Columns;
end;

procedure TStockForm.Layout_Card(const Wide_: Boolean);
begin
  { Anchors are dropped while the bounds are written: keeping them while the card
    is still the other shape leaves a negative right margin behind, and the memo
    then hangs over the card edge by exactly that amount. }
  mmoDetail.Anchors := [];
  if Wide_ then
    begin
      pnlCard.Align := alRight;
      pnlCard.Width := 340;
      { The card only gets its new size when the parent lays its children out
        again; measuring it before that point uses the size it is about to lose. }
      Realign;
      lblVerdict.SetBounds(20, 16, pnlCard.ClientWidth - 40, 62);
      lblSub.SetBounds(20, 84, pnlCard.ClientWidth - 40, 56);
      mmoDetail.SetBounds(16, 150, pnlCard.ClientWidth - 32,
        Max(80, pnlCard.ClientHeight - 184));
    end
  else
    begin
      pnlCard.Align := alBottom;
      pnlCard.Height := 210;
      Realign;
      lblVerdict.SetBounds(18, 10, 430, 60);
      lblSub.SetBounds(18, 72, 430, 126);
      mmoDetail.SetBounds(462, 10, pnlCard.ClientWidth - 482,
        pnlCard.Height - 20);
    end;
  mmoDetail.Anchors := [akLeft, akTop, akRight, akBottom];
end;

{ Widths are measured from the text that is actually in the cells: a fixed split
  clipped "结存 300 只" and the verdict at the form's own 1024 minimum. The last
  column takes whatever is left. }
procedure TStockForm.Fit_Columns;
const
  Max_Share = 0.42;
var
  w: array[0..4] of Integer;
  i, r, avail, sum, need, cap: Integer;
begin
  if (sgCells = nil) or (sgCells.ColCount < 6) then
      exit;
  avail := sgCells.ClientWidth - 24;
  if avail < 560 then
      avail := 560;
  cap := Trunc(avail * Max_Share);
  sum := 0;
  for i := 0 to 4 do
    begin
      need := sgCells.Canvas.TextWidth(sgCells.Cells[i, 0]) + 18;
      for r := 1 to sgCells.RowCount - 1 do
        begin
          if sgCells.Cells[i, r] = '' then
              Continue;
          need := Max(need, sgCells.Canvas.TextWidth(sgCells.Cells[i, r]) + 14);
        end;
      if need > cap then
          need := cap;
      if need < 44 then
          need := 44;
      w[i] := need;
      Inc(sum, need);
    end;

  if sum > avail - 190 then
    begin
      for i := 0 to 4 do
          w[i] := Max(44, (w[i] * (avail - 190)) div Max(1, sum));
      sum := 0;
      for i := 0 to 4 do
          Inc(sum, w[i]);
    end;

  for i := 0 to 4 do
      sgCells.ColWidths[i] := w[i];
  sgCells.ColWidths[5] := Max(190, avail - sum);
end;

procedure TStockForm.FormCreate(Sender: TObject);
begin
  Apply_Layout;
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
  FReady := False;
  FFull := TStringList.Create;
  Set_Headers('对象', '说明', '动作', '结果', '金额', '结论');
  Show_Result('进销存：先看货，再看钱',
    '点「① 建账与期初」开始。五页走完，账能对上。', 0, nil, nil);
  sbStatus.SimpleText := '数据目录 ' + FDir;
  Demo_Log('form created, data dir=' + FDir);
  { Every button goes through the busy wrapper: the SQL in OnClick runs
    synchronously, and without this the window just looks dead. }
  Busy_Wrap_Buttons(Self);
end;

procedure TStockForm.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Demo_Log('closed, verdict=' + lblVerdict.Caption);
  Demo_Save_Window(Self, Demo_File('screen', '.png'));
  FreeAndNil(FFull);
  Close_Action := caFree;
  Application.Terminate;
end;

procedure TStockForm.FormResize(Sender: TObject);
begin
  Apply_Layout;
  if sgCells.RowCount > 1 then
      sgCells.DefaultRowHeight := 26;
end;

function TStockForm.Need_Data: Boolean;
begin
  Result := FReady or FileExists(IncludeTrailingPathDelimiter(FDir) + 'catalog.conf');
  if not Result then
    begin
      pnlCard.Color := $00E8E8F7;
      lblVerdict.Font.Color := C_Red;
      lblVerdict.Caption := '还没有账';
      lblSub.Caption := '先点「① 建账与期初」。';
    end;
end;

procedure TStockForm.Set_Headers(const A, B, C, D, E, F: string);
begin
  sgCells.Cells[0, 0] := A;
  sgCells.Cells[1, 0] := B;
  sgCells.Cells[2, 0] := C;
  sgCells.Cells[3, 0] := D;
  sgCells.Cells[4, 0] := E;
  sgCells.Cells[5, 0] := F;
end;

procedure TStockForm.Fill_Grid(const Cells: TCellArray);
var
  i, k: Integer;
  block, v: string;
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
        { The row in full, for the card: a column the page left as a dash is
          left out instead of printing "—: —". }
        block := '';
        for k := 0 to 5 do
          begin
            v := sgCells.Cells[k, i + 1];
            if (v = '') or (v = '—') then
                Continue;
            if block <> '' then
                block := block + sLineBreak;
            block := block + sgCells.Cells[k, 0] + ': ' + v;
          end;
        FFull.Add(block);
      end;
  finally
    sgCells.EndUpdate;
  end;
  { Widths are measured from the text in the cells, so they have to be re-fitted
    once the rows exist: at FormCreate the grid still holds only its headers. }
  Fit_Columns;
  if sgCells.RowCount > 1 then
    begin
      sgCells.Col := 0;
      sgCells.Row := 1;
    end;
  FGrid_Busy := False;
end;

procedure TStockForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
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
end;

procedure TStockForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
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

procedure TStockForm.On_Build(Sender: TObject);
var
  err: string;
  n: Integer;
  detail: TStringList;
  cells: TCellArray;
  items: TItemRows;
  i: Integer;
begin
  Set_Headers('编码', '品名', '期初数量', '期初均价', '期初金额', '结论');
  Screen.Cursor := crHourGlass;
  detail := TStringList.Create;
  try
    Refresh;
    if not Spec_Reset(FDir, err) then
      begin
        Show_Result('建账失败', err, 2, nil, nil);
        Demo_Log('schema failed: ' + err);
        exit;
      end;
    n := Spec_Opening(FDir, err);
    if n = 0 then
      begin
        Show_Result('期初写入失败', err, 2, nil, nil);
        Demo_Log('opening failed: ' + err);
        exit;
      end;
    FReady := True;
    SetLength(cells, 0);
    if Load_Items(FDir, items, err) then
      for i := 0 to High(items) do
          Cell_Add(cells, items[i].Code, items[i].Name_, IntToStr(items[i].Qty) + ' ' +
            items[i].Unit_, Avg_Text(items[i].Amount, items[i].Qty),
            Money(items[i].Amount), '期初已结转', 0);
    detail.Add('四个商品、一张 OPEN-2611 期初单，合计 6,660.00。');
    detail.Add('');
    detail.Add('从这一页开始，"数量"和"金额"就是两列独立的事实：');
    detail.Add('  以后任何一张单都必须同时改这两列，只改一列就是假账。');
    Show_Result('账已开好（4 个商品 / 6660.00）', '接着点「② 采购入库」。', 0,
      cells, detail);
    sbStatus.SimpleText := '数据目录 ' + FDir + ' · 期初 6660.00';
    Demo_Log('page opening done');
  finally
    detail.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TStockForm.On_In(Sender: TObject);
var
  err: string;
  cells: TCellArray;
  notes: TStringList;
  n: Integer;
begin
  Set_Headers('编码', '入库前', '本单数量', '入库后', '结存金额', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Inbound(FDir, cells, notes, n, err) then
      begin
        Show_Result('入库过账失败', err, 2, nil, notes);
        Demo_Log('inbound failed: ' + err);
        exit;
      end;
    Show_Result('两张入库单，四个商品一起变了均价',
      Format('入库后总件数 %d。均价是除法，不是写进去的值。', [n]),
      0, cells, notes);
    sbStatus.SimpleText := 'IN-2601 / IN-2602 已过账 · 总件数 ' + IntToStr(n);
    Demo_Log(Format('page inbound done, pieces=%d', [n]));
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TStockForm.On_Out(Sender: TObject);
var
  err, short_msg: string;
  cells: TCellArray;
  notes: TStringList;
  refused: Boolean;
begin
  Set_Headers('单号', '明细', '写入', '结果', '标记', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Outbound(FDir, cells, notes, short_msg, refused, err) then
      begin
        Show_Result('出库过账失败', err, 2, nil, notes);
        Demo_Log('outbound failed: ' + err);
        exit;
      end;
    Show_Result('两张出库单入账，第三张整单退回',
      '拒单原因：' + short_msg + '（引擎原话）', 2, cells, notes);
    sbStatus.SimpleText := 'OUT-2603 / OUT-2604 已过账 · OUT-2605 拒单';
    Demo_Log('page outbound done, refused=' + BoolToStr(refused, True) + ' ' + short_msg);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TStockForm.On_Stock(Sender: TObject);
var
  err: string;
  cells: TCellArray;
  notes: TStringList;
  total: Currency;
begin
  Set_Headers('编码', '品名', '结存数量', '均价', '结存金额', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Stock(FDir, cells, notes, total, err) then
      begin
        Show_Result('结存读取失败', err, 2, nil, notes);
        Demo_Log('stock failed: ' + err);
        exit;
      end;
    Show_Result('结存 ' + Money(total),
      '四个商品的金额加起来就是这个数，不是另算的。', 0, cells, notes);
    sbStatus.SimpleText := '结存金额 ' + Money(total);
    Demo_Log('page stock done, total=' + Money(total));
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TStockForm.On_Margin(Sender: TObject);
var
  err: string;
  cells: TCellArray;
  notes: TStringList;
  revenue, cost, margin, diff: Currency;
begin
  Set_Headers('科目', '算法', '金额', '核对', '差额', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Margin(FDir, cells, notes, revenue, cost, margin, diff, err) then
      begin
        Show_Result('对账不平', Money(diff) + ' ' + err, 2, cells, notes);
        Demo_Log('margin unbalanced: ' + err);
        exit;
      end;
    Show_Result('收入 ' + Money(revenue) + '，成本 ' + Money(cost),
      '毛利 ' + Money(margin) + '；期初 + 入 - 出 = 期末，差额 ' + Money(diff) + '。',
      0, cells, notes);
    sbStatus.SimpleText := '毛利 ' + Money(margin) + ' · 对账差额 ' + Money(diff);
    Demo_Log('page margin done');
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

{ Test rig -------------------------------------------------------------------- }

procedure TStockForm.Log_Line(const Dir_, Text_: string);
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

procedure TStockForm.Shot_State(const Dir_, Name_: string);
var
  p: string;
  ok: Boolean;
begin
  ForceDirectories(Dir_);
  Application.ProcessMessages;
  Update;
  Sleep(150);
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_' + Name_ + '.png';
  ok := Demo_Save_Window(Self, p);
  Log_Line(Dir_, Format('%s %dx%d via getformimage ok=%s',
    [Name_, ClientWidth, ClientHeight, BoolToStr(ok, True)]));
end;

function TStockForm.Verify_Layout: string;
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

procedure TStockForm.Capture_Tour(const Dir_: string);
var
  s: TStringList;
  p: string;
begin
  ForceDirectories(Dir_);
  Log_Line(Dir_, Format('tour start %dx%d', [ClientWidth, ClientHeight]));

  Shot_State(Dir_, 'page1_ready');
  Log_Line(Dir_, 'page1 ' + lblVerdict.Caption);

  btnBuild.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page2_opening');
  Log_Line(Dir_, 'page2 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnIn.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page3_inbound');
  Log_Line(Dir_, 'page3 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnOut.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page4_outbound');
  Log_Line(Dir_, 'page4 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnStock.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page5_stock');
  Log_Line(Dir_, 'page5 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnMargin.Click;
  Application.ProcessMessages;
  Sleep(300);
  if sgCells.RowCount > 2 then
    begin
      sgCells.Row := 2;
      sgCells.Row := 1;
      Application.ProcessMessages;
      Sleep(150);
    end;
  Shot_State(Dir_, 'page6_margin');
  Log_Line(Dir_, 'page6 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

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

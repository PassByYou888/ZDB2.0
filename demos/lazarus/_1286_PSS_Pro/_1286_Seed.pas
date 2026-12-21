unit _1286_Seed;

{ Two months of running business, written straight into an empty book.

  Why a seeder and not a "sample data" screen
  -------------------------------------------
  A trading system is only believable with history in it: stock that has been
  bought and sold, a ledger with a month of movements, partners with money owed
  in both directions. Typing that by hand takes an afternoon; leaving the book
  empty makes every report look broken.

  This unit writes that history the way the engine would, not around it:

    * every document is posted (st = 1) and carries the cost frozen at the
      moment it moved, so a later reversal and a margin report read the same
      number the counter wrote;
    * stock is per item per warehouse, valued at average cost, and follows the
      same arithmetic Post_Doc uses;
    * the ledger holds one row per movement, so the stock card and the balance
      can be proved against each other;
    * purchase raises what we owe a supplier, sale raises what a customer owes
      us, and the settlement rows bring those balances down.

  Why the rows are queued instead of executed one statement at a time: the SQL
  session flushes on every statement, and two months of tickets that way is
  measured in minutes. The table layer has a bulk path that queues every row and
  publishes the queue once, so the whole book goes in in a couple of seconds.

  The seed refuses a book that already has documents. The window offers to clear
  the book first, because regenerating on top of history would double the stock
  and the balances. }

{$mode objfpc}{$H+}


interface

uses
  SysUtils, Classes, Math, Variants;

type
  { Progress line for the wait gate; the seeder never touches the UI itself.
    A method pointer, not an anonymous function: FPC 3.2 only has the latter in
    Delphi mode, and every caller here is a form. }
  TSeed_Note = procedure(const S: string) of object;

{ Writes Days days of business ending today into Dir_, which must be empty of
  documents. Returns False with Err_ set when the book is not usable. }
function Seed_Two_Months(const Dir_: string; const Days: Integer;
  const ANote: TSeed_Note; out Msg_, Err_: string): Boolean;

{ Removes every row from every table of the book, keeping the schema. Used when
  the operator asks to regenerate the demonstration data. }
function Clear_Book(const Dir_: string; out Err_: string): Boolean;

{ Counts what is in the book, for the headless check and for the status bar. }
function Seed_Count(const Dir_: string; out Items_, Partners_, Docs_, Lines_,
  Ledgers_, Settles_: Integer; out Stock_Value: Double; out Err_: string): Boolean;

implementation

uses
  Z.PascalStrings,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  _1286_Core;

const
  { Two shelves: goods are bought into the main store and sold from the shop. }
  WH_MAIN = 1;
  WH_SHOP = 2;

type
  TSeed_Item = record
    Id: Int64;
    Code, Name_, Unit_, Cate, Barcode: string;
    Cost, Price, Low: Double;
  end;

  TSeed_Wh = record
    Id: Int64;
    Code, Name_, Keeper: string;
  end;

  TSeed_Partner = record
    Id: Int64;
    Code, Kind_, Name_, Contact, Phone: string;
    Bal: Double;
  end;

  TRow = TZDB2ValueArray;
  TRowArray = array of TRow;

var
  FItems: array of TSeed_Item;
  FWhs: array of TSeed_Wh;
  FPartners: array of TSeed_Partner;
  FStock: array of TStock;

  { The book is built in memory and published table by table at the end. }
  RItem, RWh, RPartner, RDoc, RLine, RStock, RLedger, RSettle: TRowArray;

  FNext_Doc, FNext_Line, FNext_Stock, FNext_Ledger, FNext_Settle: Int64;
  FNo: array[0..3] of Integer;
  GNote: TSeed_Note;

{ Low level ------------------------------------------------------------ }

procedure Note(const S: string);
begin
  if Assigned(GNote) then
      GNote(S);
end;

function Rnd(N: Integer): Integer;
begin
  if N <= 1 then
      Result := 1
  else
      Result := 1 + Random(N);
end;

function Rnd_Money(const A, B: Double): Double;
begin
  Result := R2(A + Random * (B - A));
end;

var
  GTrace: string = '';

procedure Mark(const S: string);
begin
  if GTrace = '' then
      exit;
  try
    Append_Line(GTrace, S);
  except
  end;
end;

function V(const Values: array of Variant): TRow;
var
  i: Integer;
begin
  SetLength(Result, Length(Values));
  for i := 0 to Length(Values) - 1 do
      Result[i] := Values[i];
end;

procedure Add_Row(var Arr: TRowArray; const Row_: TRow);
begin
  SetLength(Arr, Length(Arr) + 1);
  Arr[Length(Arr) - 1] := Row_;
end;

{ Publishes one table: queue every row, then flush the queue once. }
function Write_Table(const Dir_, Table_: string; const Rows_: TRowArray;
  out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  i, n: Integer;
  err: string;
begin
  Result := False;
  Err_ := '';
  if Length(Rows_) = 0 then
      exit(True);
  Mark('table ' + Table_ + ' rows=' + IntToStr(Length(Rows_)));
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Dir := Dir_;
    ds.Table_Name := Table_;
    ds.Open;
    Mark('  opened ' + Table_);
    if not ds.Begin_Bulk_Insert(err) then
      begin
        Err_ := Table_ + ' begin: ' + err;
        exit;
      end;
    for i := 0 to Length(Rows_) - 1 do
      if not ds.Bulk_Insert(Rows_[i], err) then
        begin
          Err_ := Format('%s row %d: %s', [Table_, i, err]);
          exit;
        end;
    Mark('  queued ' + Table_);
    if not ds.End_Bulk_Insert(n, err) then
      begin
        Err_ := Table_ + ' end: ' + err;
        exit;
      end;
  finally
    ds.Free;
  end;
  Result := True;
end;

{ Stock in memory ------------------------------------------------------ }

function Stock_Idx(const Item_Id, Wh_Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(FStock) - 1 do
    if (FStock[i].Item_Id = Item_Id) and (FStock[i].Wh_Id = Wh_Id) then
        exit(i);
end;

function Stock_Qty(const Item_Id, Wh_Id: Int64): Double;
var
  k: Integer;
begin
  k := Stock_Idx(Item_Id, Wh_Id);
  if k < 0 then
      Result := 0
  else
      Result := FStock[k].Qty;
end;

function Stock_Avg(const Item_Id, Wh_Id: Int64): Double;
var
  k: Integer;
begin
  k := Stock_Idx(Item_Id, Wh_Id);
  if (k < 0) or (FStock[k].Qty <= 0.0001) then
      Result := 0
  else
      Result := FStock[k].Value / FStock[k].Qty;
end;

{ One movement on one shelf: quantity and money move together, and a shelf
  counted down to zero carries no money, exactly as Post_Doc does it. }
procedure Apply_Stock(const Item_Id, Wh_Id: Int64; const DQty, DVal: Double);
var
  k: Integer;
  q, v: Double;
begin
  k := Stock_Idx(Item_Id, Wh_Id);
  if k < 0 then
    begin
      SetLength(FStock, Length(FStock) + 1);
      k := Length(FStock) - 1;
      FStock[k].Id := FNext_Stock;
      FStock[k].Item_Id := Item_Id;
      FStock[k].Wh_Id := Wh_Id;
      FStock[k].Qty := 0;
      FStock[k].Value := 0;
      Inc(FNext_Stock);
    end;
  q := FStock[k].Qty + DQty;
  v := R2(FStock[k].Value + DVal);
  if Abs(q) < 0.0001 then
    begin
      q := 0;
      v := 0;
    end;
  FStock[k].Qty := q;
  FStock[k].Value := v;
end;

{ Master data ---------------------------------------------------------- }

procedure Add_Item(const Code, Name_, Unit_, Cate, Barcode: string;
  const Cost, Price, Low: Double);
var
  k: Integer;
begin
  SetLength(FItems, Length(FItems) + 1);
  k := Length(FItems) - 1;
  FItems[k].Id := k + 1;
  FItems[k].Code := Code;
  FItems[k].Name_ := Name_;
  FItems[k].Unit_ := Unit_;
  FItems[k].Cate := Cate;
  FItems[k].Barcode := Barcode;
  FItems[k].Cost := Cost;
  FItems[k].Price := Price;
  FItems[k].Low := Low;
end;

procedure Add_Wh(const Code, Name_, Keeper: string);
var
  k: Integer;
begin
  SetLength(FWhs, Length(FWhs) + 1);
  k := Length(FWhs) - 1;
  FWhs[k].Id := k + 1;
  FWhs[k].Code := Code;
  FWhs[k].Name_ := Name_;
  FWhs[k].Keeper := Keeper;
end;

procedure Add_Partner(const Kind_, Code, Name_, Contact, Phone: string);
var
  k: Integer;
begin
  SetLength(FPartners, Length(FPartners) + 1);
  k := Length(FPartners) - 1;
  FPartners[k].Id := k + 1;
  FPartners[k].Kind_ := Kind_;
  FPartners[k].Code := Code;
  FPartners[k].Name_ := Name_;
  FPartners[k].Contact := Contact;
  FPartners[k].Phone := Phone;
  FPartners[k].Bal := 0;
end;

function Partner_Idx(const Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(FPartners) - 1 do
    if FPartners[i].Id = Id then
        exit(i);
end;

{ Catalogues ----------------------------------------------------------- }

procedure Fill_Catalogue;
begin
  SetLength(FItems, 0);
  SetLength(FWhs, 0);
  SetLength(FPartners, 0);

  Add_Wh('WH01', '主仓库', '王强');
  Add_Wh('WH02', '门店仓', '李敏');

  { Code, name, unit, category, barcode, purchase cost, sale price, low water }
  Add_Item('SP001', '农夫山泉 550ml', '瓶', '饮料', '6921168509256', 1.15, 2.00, 120);
  Add_Item('SP002', '可口可乐 330ml', '罐', '饮料', '6928804011155', 2.05, 3.50, 96);
  Add_Item('SP003', '伊利纯牛奶 250ml', '盒', '乳品', '6907992500117', 3.10, 5.00, 80);
  Add_Item('SP004', '陈克明挂面 900g', '袋', '粮油', '6927904100269', 6.40, 9.90, 40);
  Add_Item('SP005', '东北大米 5kg', '袋', '粮油', '6948960100017', 31.50, 45.00, 30);
  Add_Item('SP006', '金龙鱼调和油 5L', '桶', '粮油', '6902088700127', 54.00, 79.90, 24);
  Add_Item('SP007', '蓝月亮洗衣液 2kg', '瓶', '日化', '6902022138517', 18.60, 29.90, 36);
  Add_Item('SP008', '维达抽纸 3层6包', '提', '日化', '6901236343627', 11.80, 19.90, 48);
  Add_Item('SP009', '云南白药牙膏 120g', '支', '日化', '6901236343696', 7.40, 12.50, 40);
  Add_Item('SP010', '潘婷洗发水 400ml', '瓶', '日化', '6903148081263', 24.50, 39.90, 24);
  Add_Item('SP011', '南孚电池 5号4粒', '板', '日用', '6924412200166', 4.10, 7.50, 60);
  Add_Item('SP012', '康师傅红烧牛肉面 24入', '箱', '食品', '6920152400331', 37.00, 55.00, 20);
  Add_Item('SP013', '双汇火腿肠 10支', '袋', '食品', '6902890022114', 8.90, 14.00, 36);
  Add_Item('SP014', '海天生抽 500ml', '瓶', '调味', '6902265114369', 6.70, 10.50, 48);
  Add_Item('SP015', '保宁醋 500ml', '瓶', '调味', '6901234567221', 4.40, 7.50, 48);
  Add_Item('SP016', '白砂糖 1kg', '袋', '调味', '6921234500123', 5.10, 8.00, 40);
  Add_Item('SP017', '香满园面粉 5kg', '袋', '粮油', '6956789100112', 20.50, 29.90, 24);
  Add_Item('SP018', '鲜鸡蛋', '斤', '生鲜', '2000000000018', 4.50, 6.50, 60);
  Add_Item('SP019', '红富士苹果', '斤', '生鲜', '2000000000019', 3.10, 5.80, 80);
  Add_Item('SP020', '香蕉', '斤', '生鲜', '2000000000020', 2.70, 4.50, 80);
  Add_Item('SP021', '洁柔卷纸 10卷', '提', '日化', '6922868284225', 8.80, 14.90, 40);
  Add_Item('SP022', '立白洗洁精 1.5kg', '瓶', '日化', '6920174700020', 6.80, 11.50, 36);
  Add_Item('SP023', '雀巢速溶咖啡 15条', '盒', '饮品', '6917878030623', 21.00, 34.00, 24);
  Add_Item('SP024', '竹叶青茶叶 100g', '盒', '饮品', '6934567800019', 34.00, 58.00, 12);

  Add_Partner('S', 'GYS001', '成都蓉城食品批发部', '张伟', '028-85551201');
  Add_Partner('S', 'GYS002', '川西日化供应站', '刘芳', '028-85551202');
  Add_Partner('S', 'GYS003', '龙泉驿粮油贸易', '陈刚', '028-85551203');
  Add_Partner('S', 'GYS004', '高新饮料经销部', '赵磊', '028-85551204');
  Add_Partner('S', 'GYS005', '天府百货供应链', '周敏', '028-85551205');
  Add_Partner('S', 'GYS006', '青白江果蔬合作社', '杨军', '028-85551206');

  Add_Partner('C', 'KH001', '春熙路便利店', '何静', '13908001001');
  Add_Partner('C', 'KH002', '锦江小超', '罗勇', '13908001002');
  Add_Partner('C', 'KH003', '武侯社区店', '王丽', '13908001003');
  Add_Partner('C', 'KH004', '成华便利', '李涛', '13908001004');
  Add_Partner('C', 'KH005', '天府三街店', '张倩', '13908001005');
  Add_Partner('C', 'KH006', '犀浦店', '刘洋', '13908001006');
  Add_Partner('C', 'KH007', '温江店', '陈静', '13908001007');
  Add_Partner('C', 'KH008', '双流店', '黄鹏', '13908001008');
  Add_Partner('C', 'KH009', '新都店', '吴霞', '13908001009');
  Add_Partner('C', 'KH010', '郫都店', '徐波', '13908001010');
end;

procedure Queue_Catalogue;
var
  i: Integer;
begin
  SetLength(RItem, 0);
  SetLength(RWh, 0);

  for i := 0 to Length(FWhs) - 1 do
    Add_Row(RWh, V([FWhs[i].Id, FWhs[i].Code, FWhs[i].Name_, FWhs[i].Keeper,
      '成都仓 ' + IntToStr(i + 1) + ' 号库区', 1]));

  for i := 0 to Length(FItems) - 1 do
    Add_Row(RItem, V([FItems[i].Id, FItems[i].Code, FItems[i].Name_, '标准装',
      FItems[i].Unit_, FItems[i].Cate, FItems[i].Barcode,
      R2(FItems[i].Price), R2(FItems[i].Low), 1, '演示数据']));
end;

{ Documents ------------------------------------------------------------ }

function Next_No(const Kidx: Integer): string;
const
  PREFIX: array[0..3] of string = ('RK', 'CK', 'DB', 'PD');
begin
  Inc(FNo[Kidx]);
  Result := PREFIX[Kidx] + Format('%.4d', [FNo[Kidx]]);
end;

function Kind_Slot(const Kind_: string): Integer;
begin
  if Kind_ = DK_In then
      Result := 0
  else if Kind_ = DK_Out then
      Result := 1
  else if Kind_ = DK_Move then
      Result := 2
  else
      Result := 3;
end;

procedure Queue_Ledger(const Day_, No_, Kind_, Partner: string;
  const Item_Id, Wh_Id: Int64; const Qty_In, Qty_Out, Unit_Cost: Double);
begin
  Add_Row(RLedger, V([FNext_Ledger, Day_, No_, Kind_, Item_Id, Wh_Id,
    R2(Qty_In), R2(Qty_Out), R2(Unit_Cost), R2((Qty_In + Qty_Out) * Unit_Cost),
    Partner, 0]));
  Inc(FNext_Ledger);
end;

{ A document is queued already posted: a draft has no history value, and the
  point of the seed is history every report can aggregate. }
function Write_Doc(const Kind_, Day_: string; const Wh_Id, To_Wh_Id,
  Partner_Id: Int64; const Partner, Note_: string;
  const Lines_: TDraftArray): Boolean;
var
  i: Integer;
  doc_id, line_id: Int64;
  no_s, kind_s: string;
  amount, qt, cost, have, delta, price: Double;
begin
  Result := True;
  if Length(Lines_) = 0 then
      exit;
  kind_s := Kind_;
  no_s := Next_No(Kind_Slot(Kind_));

  amount := 0;
  if Kind_ <> DK_Adjust then
    for i := 0 to Length(Lines_) - 1 do
        amount := amount + Lines_[i].Qty * Lines_[i].Price;
  amount := R2(amount);

  doc_id := FNext_Doc;
  Inc(FNext_Doc);
  Add_Row(RDoc, V([doc_id, no_s, kind_s, Wh_Id, To_Wh_Id, Partner_Id, Partner,
    Day_, Note_, amount, 1, 0, 0, 0, '演示']));

  line_id := FNext_Line;
  for i := 0 to Length(Lines_) - 1 do
    begin
      price := Lines_[i].Price;
      cost := 0;
      qt := Lines_[i].Qty;

      if Kind_ = DK_In then
        begin
          cost := price;
          Queue_Ledger(Day_, no_s, kind_s, Partner, Lines_[i].Item_Id, Wh_Id,
            qt, 0, cost);
          Apply_Stock(Lines_[i].Item_Id, Wh_Id, qt, R2(qt * cost));
        end
      else if Kind_ = DK_Out then
        begin
          cost := Stock_Avg(Lines_[i].Item_Id, Wh_Id);
          if cost <= 0 then
              cost := price * 0.72;
          Queue_Ledger(Day_, no_s, kind_s, Partner, Lines_[i].Item_Id, Wh_Id,
            0, qt, cost);
          Apply_Stock(Lines_[i].Item_Id, Wh_Id, -qt, -R2(qt * cost));
        end
      else if Kind_ = DK_Move then
        begin
          cost := Stock_Avg(Lines_[i].Item_Id, Wh_Id);
          if cost <= 0 then
              cost := price;
          Queue_Ledger(Day_, no_s, kind_s, '', Lines_[i].Item_Id, Wh_Id, 0, qt, cost);
          Apply_Stock(Lines_[i].Item_Id, Wh_Id, -qt, -R2(qt * cost));
          Queue_Ledger(Day_, no_s, kind_s, '', Lines_[i].Item_Id, To_Wh_Id, qt, 0, cost);
          Apply_Stock(Lines_[i].Item_Id, To_Wh_Id, qt, R2(qt * cost));
        end
      else
        begin
          { Stocktake: the line carries the counted quantity. }
          have := Stock_Qty(Lines_[i].Item_Id, Wh_Id);
          delta := qt - have;
          if Abs(delta) < 0.0001 then
              Continue;
          cost := Stock_Avg(Lines_[i].Item_Id, Wh_Id);
          if cost <= 0 then
              cost := price;
          if delta > 0 then
            begin
              Queue_Ledger(Day_, no_s, kind_s, '', Lines_[i].Item_Id, Wh_Id,
                delta, 0, cost);
              Apply_Stock(Lines_[i].Item_Id, Wh_Id, delta, R2(delta * cost));
            end
          else
            begin
              Queue_Ledger(Day_, no_s, kind_s, '', Lines_[i].Item_Id, Wh_Id,
                0, -delta, cost);
              Apply_Stock(Lines_[i].Item_Id, Wh_Id, delta, R2(delta * cost));
            end;
          qt := Abs(delta);
        end;

      Add_Row(RLine, V([line_id, doc_id, Lines_[i].Item_Id, R2(qt), R2(price),
        R2(qt * price), R2(cost)]));
      Inc(line_id);
    end;
  FNext_Line := line_id;

  { What is owed follows the paper: goods in raise the payable to a supplier,
    goods out raise the receivable from a customer. }
  if (Kind_ = DK_In) or (Kind_ = DK_Out) then
    begin
      i := Partner_Idx(Partner_Id);
      if i >= 0 then
          FPartners[i].Bal := R2(FPartners[i].Bal + amount);
    end;
end;

{ Money ---------------------------------------------------------------- }

procedure Queue_Settle(const Day_: string; var P: TSeed_Partner;
  const Is_Receive: Boolean; const Amount: Double);
var
  no, kind: string;
begin
  if Amount <= 0.5 then
      exit;
  if Is_Receive then
    begin
      kind := SK_Receive;
      no := 'SK' + Format('%.4d', [FNext_Settle]);
    end
  else
    begin
      kind := SK_Pay;
      no := 'FK' + Format('%.4d', [FNext_Settle]);
    end;
  Add_Row(RSettle, V([FNext_Settle, no, kind, P.Id, P.Name_, Day_,
    R2(Amount), '演示数据', 1, '出纳']));
  Inc(FNext_Settle);
  P.Bal := R2(P.Bal - Amount);
end;

{ The two months ------------------------------------------------------- }

{ How much of one product the draft already holds. A ticket has to be clamped
  against the shelf minus its own earlier lines, or two lines of the same product
  sell the same units twice and the shelf ends below zero. }
function Draft_Qty(const A: TDraftArray; Item_Id: Int64): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(A) - 1 do
    if A[i].Item_Id = Item_Id then
        Result := Result + A[i].Qty;
end;

function Seed_Two_Months(const Dir_: string; const Days: Integer;
  const ANote: TSeed_Note; out Msg_, Err_: string): Boolean;
var
  B: TBook;
  i, d, n, k, pi: Integer;
  day_s: string;
  draft: TDraftArray;
  cqt: Double;
  doc_count: Integer;
  sale_wh: Int64;
  from_day: TDateTime;

  { One sales ticket: a few lines picked at random, priced at list. The quantity
    is clamped to what the shelf really holds, because a seed that sells stock it
    never bought leaves a negative shelf behind - the one thing a stock system
    must never show.

    The clamp has to count what this same ticket already took: two lines of the
    same product used to be clamped against the same untouched shelf, so a ticket
    of 6 + 5 against a shelf of 6 drove it to -5. That was a defect of the
    Delphi original and is fixed here. }
  function Make_Sale(const Day_: string): Boolean;
  var
    m, j, it, c: Integer;
    lines: TDraftArray;
    avail, q: Double;
  begin
    Result := True;
    c := 6 + Rnd(Length(FPartners) - 6);
    if c > Length(FPartners) then
        c := Length(FPartners);
    SetLength(lines, 0);
    m := 1 + Rnd(4);
    for j := 0 to m - 1 do
      begin
        it := Rnd(Length(FItems));
        avail := Stock_Qty(FItems[it - 1].Id, sale_wh) -
          Draft_Qty(lines, FItems[it - 1].Id);
        if avail < 1 then
            Continue;
        q := 1 + Rnd(8);
        if q > avail then
            q := Int(avail);
        if q < 1 then
            Continue;
        SetLength(lines, Length(lines) + 1);
        lines[Length(lines) - 1].Item_Id := FItems[it - 1].Id;
        lines[Length(lines) - 1].Qty := q;
        lines[Length(lines) - 1].Price := FItems[it - 1].Price;
      end;
    if Length(lines) = 0 then
        exit;
    Result := Write_Doc(DK_Out, Day_, sale_wh, 0, FPartners[c - 1].Id,
      FPartners[c - 1].Name_, '销售出库', lines);
  end;

  { One purchase: covers the shop for the next few days. }
  function Make_Buy(const Day_: string): Boolean;
  var
    j, it, s: Integer;
    lines: TDraftArray;
  begin
    Result := True;
    s := 1 + Rnd(6);
    SetLength(lines, 0);
    for j := 0 to 3 + Rnd(3) do
      begin
        it := Rnd(Length(FItems));
        SetLength(lines, Length(lines) + 1);
        lines[Length(lines) - 1].Item_Id := FItems[it - 1].Id;
        lines[Length(lines) - 1].Qty := 20 + Rnd(60);
        lines[Length(lines) - 1].Price := Rnd_Money(FItems[it - 1].Cost * 0.97,
          FItems[it - 1].Cost * 1.03);
      end;
    Result := Write_Doc(DK_In, Day_, WH_MAIN, 0, FPartners[s - 1].Id,
      FPartners[s - 1].Name_, '采购入库', lines);
  end;

begin
  Result := False;
  Msg_ := '';
  Err_ := '';
  GNote := ANote;

  RandSeed := 20261209;

  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  if Length(B.Docs) > 0 then
    begin
      Err_ := Format('账套里已有 %d 张单据；演示数据只能写进空账套', [Length(B.Docs)]);
      exit;
    end;

  { The SQL session holds the folder's only catalog writer, and the bulk path
    needs it. Close before queueing, reopen after publishing. }
  GTrace := GetEnvironmentVariable('ZDB2_SEED_TRACE');
  Mark('seed start ' + Dir_);
  Book_Session_Close;
  Mark('session closed');

  Fill_Catalogue;
  Queue_Catalogue;
  SetLength(RDoc, 0);
  SetLength(RLine, 0);
  SetLength(RLedger, 0);
  SetLength(RSettle, 0);
  SetLength(FStock, 0);
  FNext_Doc := 1;
  FNext_Line := 1;
  FNext_Stock := 1;
  FNext_Ledger := 1;
  FNext_Settle := 1;
  FillChar(FNo, SizeOf(FNo), 0);

  sale_wh := WH_SHOP;
  from_day := Now;
  Mark('catalogue queued items=' + IntToStr(Length(RItem)));

  { A full opening purchase: every product, so the shop starts with an
    assortment instead of three lonely lines. }
  SetLength(draft, 0);
  for i := 0 to Length(FItems) - 1 do
    begin
      SetLength(draft, Length(draft) + 1);
      draft[Length(draft) - 1].Item_Id := FItems[i].Id;
      draft[Length(draft) - 1].Qty := 60 + Rnd(80);
      draft[Length(draft) - 1].Price := FItems[i].Cost;
    end;
  Write_Doc(DK_In, FormatDateTime('yyyy-mm-dd', from_day - Days - 3), WH_MAIN, 0,
    FPartners[0].Id, FPartners[0].Name_, '期初采购', draft);

  { Half of it goes to the shop, again clamped to what the store really has. }
  SetLength(draft, 0);
  for i := 0 to Length(FItems) - 1 do
    begin
      cqt := Stock_Qty(FItems[i].Id, WH_MAIN);
      if cqt < 1 then
          Continue;
      SetLength(draft, Length(draft) + 1);
      draft[Length(draft) - 1].Item_Id := FItems[i].Id;
      draft[Length(draft) - 1].Qty := Min(Int(cqt / 2), 30 + Rnd(40));
      draft[Length(draft) - 1].Price := FItems[i].Cost;
    end;
  Write_Doc(DK_Move, FormatDateTime('yyyy-mm-dd', from_day - Days - 2),
    WH_MAIN, WH_SHOP, 0, '', '期初拨付门店', draft);

  Mark('opening done docs=' + IntToStr(Length(RDoc)));
  doc_count := 2;
  for d := 0 to Days - 1 do
    begin
      Mark('day ' + IntToStr(d));
      day_s := FormatDateTime('yyyy-mm-dd', from_day - Days + 1 + d);

      if (d mod 3) = 0 then
        begin
          Make_Buy(day_s);
          Inc(doc_count);

          { With every purchase, part of it goes to the shop shelves, clamped to
            what the store holds so a refill can never go below zero. }
          SetLength(draft, 0);
          for k := 0 to 5 do
            begin
              i := Rnd(Length(FItems));
              cqt := Stock_Qty(FItems[i - 1].Id, WH_MAIN);
              if cqt < 1 then
                  Continue;
              SetLength(draft, Length(draft) + 1);
              draft[Length(draft) - 1].Item_Id := FItems[i - 1].Id;
              draft[Length(draft) - 1].Qty := Min(Int(cqt), 15 + Rnd(25));
              draft[Length(draft) - 1].Price := FItems[i - 1].Cost;
            end;
          Write_Doc(DK_Move, day_s, WH_MAIN, WH_SHOP, 0, '', '门店补货', draft);
          Inc(doc_count);
        end;

      n := 2 + Rnd(3);
      for k := 0 to n - 1 do
        begin
          Make_Sale(day_s);
          Inc(doc_count);
        end;

      if (d = 30) or (d = Days - 1) then
        begin
          SetLength(draft, 0);
          for k := 0 to 4 do
            begin
              i := Rnd(Length(FItems));
              cqt := Stock_Qty(FItems[i - 1].Id, WH_SHOP);
              if cqt <= 0 then
                  Continue;
              SetLength(draft, Length(draft) + 1);
              draft[Length(draft) - 1].Item_Id := FItems[i - 1].Id;
              draft[Length(draft) - 1].Qty := Max(0, cqt - 1 - Rnd(2));
              draft[Length(draft) - 1].Price := FItems[i - 1].Cost;
            end;
          Write_Doc(DK_Adjust, day_s, WH_SHOP, 0, 0, '', '月度盘点', draft);
        end;

      if ((d + 1) mod 10) = 0 then
        for pi := 0 to Length(FPartners) - 1 do
          begin
            if FPartners[pi].Bal <= 200 then
                Continue;
            if FPartners[pi].Kind_ = 'C' then
                Queue_Settle(day_s, FPartners[pi], True, R2(FPartners[pi].Bal * 0.65))
            else
                Queue_Settle(day_s, FPartners[pi], False, R2(FPartners[pi].Bal * 0.7));
          end;

      if (d mod 5) = 0 then
          Note(Format('正在生成第 %d / %d 天：已写入 %d 张单据…', [d + 1, Days, doc_count]));
    end;

  { Stock and balances are published once, with their final values. }
  SetLength(RStock, 0);
  for i := 0 to Length(FStock) - 1 do
      Add_Row(RStock, V([FStock[i].Id, FStock[i].Item_Id, FStock[i].Wh_Id,
        R2(FStock[i].Qty), R2(FStock[i].Value)]));

  SetLength(RPartner, 0);
  for i := 0 to Length(FPartners) - 1 do
      Add_Row(RPartner, V([FPartners[i].Id, FPartners[i].Code, FPartners[i].Kind_,
        FPartners[i].Name_, FPartners[i].Contact, FPartners[i].Phone,
        '成都市', R2(FPartners[i].Bal)]));

  Note('正在写入账套：档案、单据、明细、台账、库存…');
  if not Write_Table(Dir_, C_Wh, RWh, Err_) then
      exit;
  if not Write_Table(Dir_, C_Item, RItem, Err_) then
      exit;
  if not Write_Table(Dir_, C_Partner, RPartner, Err_) then
      exit;
  if not Write_Table(Dir_, C_Doc, RDoc, Err_) then
      exit;
  if not Write_Table(Dir_, C_Line, RLine, Err_) then
      exit;
  if not Write_Table(Dir_, C_Stock, RStock, Err_) then
      exit;
  if not Write_Table(Dir_, C_Ledger, RLedger, Err_) then
      exit;
  if not Write_Table(Dir_, C_Settle, RSettle, Err_) then
      exit;

  Msg_ := Format('%d 天业务已生成：商品 %d 种、往来单位 %d 家、单据 %d 张',
    [Days, Length(FItems), Length(FPartners), doc_count]);
  GNote := nil;
  Result := True;
end;

{ Housekeeping --------------------------------------------------------- }

function Clear_Book(const Dir_: string; out Err_: string): Boolean;
const
  TABLES: array[0..7] of string = (C_Item, C_Wh, C_Partner, C_Doc, C_Line,
    C_Stock, C_Ledger, C_Settle);
var
  i: Integer;
  msg: string;
  n: Integer;
begin
  Result := False;
  Err_ := '';
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  for i := Low(TABLES) to High(TABLES) do
    if not Run_SQL(Dir_, 'DELETE FROM ' + TABLES[i] + ' WHERE 1 = 1', msg, n) then
      begin
        Err_ := TABLES[i] + ' -> ' + msg;
        exit;
      end;
  Book_Session_Close;
  Result := True;
end;

function Seed_Count(const Dir_: string; out Items_, Partners_, Docs_, Lines_,
  Ledgers_, Settles_: Integer; out Stock_Value: Double; out Err_: string): Boolean;
var
  B: TBook;
  i: Integer;
begin
  Result := False;
  Items_ := 0;
  Partners_ := 0;
  Docs_ := 0;
  Lines_ := 0;
  Ledgers_ := 0;
  Settles_ := 0;
  Stock_Value := 0;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  Items_ := Length(B.Items);
  Partners_ := Length(B.Partners);
  Docs_ := Length(B.Docs);
  Lines_ := Length(B.Lines);
  Ledgers_ := Length(B.Ledgers);
  Settles_ := Length(B.Settles);
  for i := 0 to Length(B.Stocks) - 1 do
      Stock_Value := Stock_Value + B.Stocks[i].Value;
  Stock_Value := R2(Stock_Value);
  Result := True;
end;

end.
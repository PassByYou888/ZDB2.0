unit _1288_Seed;
{ Two months of shop traffic for the supermarket demo book.

  Same reason as the trading and production seeders: the POS API reloads the book
  and re-checks the schema on every bill, which is right for a till and hopeless
  for two hundred bills. The rows are assembled in memory and published once per
  table through the dataset bulk path.

  What the history contains:
    * 30 shelf products with barcodes, categories and prices;
    * 20 members with cards, levels, points and stored value;
    * four live offers, six shelves and a slot map with refill bands;
    * one cashier shift per day, closed, with the drawer totals the payment rows
      actually add up to;
    * four bills a day for two months, each posted as a CK document from the shop
      warehouse, with its tender rows and its stock movement;
    * a weekly purchase into the back room and a transfer to the shop floor when
      the shelf runs thin, so 补货清单 has something to say on an old book. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Math, Variants;

type
  { A note callback the caller can leave out. FPC 3.2 only allows the
    "reference to procedure" form in Delphi mode, so the portable shape is a
    method pointer, and Say() checks it before calling. }
  TSeed_Note = procedure(const S: string) of object;

function Seed_Two_Months(const Dir_: string; Days: Integer; const ANote: TSeed_Note;
  out Msg_, Err_: string): Boolean;

function Clear_Book(const Dir_: string; out Err_: string): Boolean;

function Seed_Count(const Dir_: string; out Items_, Docs_, Bills_, Members_,
  Slots_: Integer; out Sales_: Double; out Err_: string): Boolean;

implementation

uses
  Z.PascalStrings,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  _1288_Core, _1288_Pos_Core;

type
  TRow = TZDB2ValueArray;
  TRowArray = array of TRow;

  TItemDef = record
    Code, Name_, Spec, Unit_, Cate, Bar: string;
    Price, Cost, Low: Double;
  end;

const
  N_ITEMS = 29;
  SHOPS = 0;
  BACK = 1;

var
  Defs: array[0..N_ITEMS] of TItemDef;
  Qty_Acc: array[0..N_ITEMS, 0..1] of Double;
  Val_Acc: array[0..N_ITEMS, 0..1] of Double;

function R2(X: Double): Double;
begin
  Result := Round(X * 100) / 100;
end;

function Das(const DT: TDateTime): string;
begin
  Result := FormatDateTime('yyyy-mm-dd', DT);
end;

function YM(const DT: TDateTime): string;
begin
  Result := FormatDateTime('yyyymm', DT);
end;

function Pad4(N: Integer): string;
begin
  Result := Format('%.4d', [N]);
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

procedure Say(const ANote: TSeed_Note; const S: string);
begin
  if Assigned(ANote) then
      ANote(S);
end;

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
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Dir := Dir_;
    ds.Table_Name := Table_;
    ds.Open;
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

function Clear_Book(const Dir_: string; out Err_: string): Boolean;
const
  Tables: array[0..15] of string = (
    C_Item, C_Wh, C_Partner, C_Doc, C_Line, C_Stock, C_Ledger, C_Settle,
    C_Member, C_Promo, C_Shelf, C_Slot, C_Pay, C_Shift, C_Park, C_ParkLine);
var
  i: Integer;
  msg: string;
  n: Integer;
begin
  Result := False;
  Err_ := '';
  if not Ensure_Retail_Schema(Dir_, Err_) then
      exit;
  for i := 0 to High(Tables) do
    if not Run_SQL(Dir_, 'DELETE FROM ' + Tables[i] + ' WHERE 1 = 1', msg, n) then
      begin
        Err_ := Tables[i] + ' -> ' + msg;
        exit;
      end;
  Book_Session_Close;
  Result := True;
end;

procedure Init_Defs;
begin
  Defs[0].Code := 'SP001'; Defs[0].Name_ := '农夫山泉 550ml'; Defs[0].Unit_ := '瓶';
  Defs[0].Cate := '饮料'; Defs[0].Bar := '6921168509256';
  Defs[0].Price := 2; Defs[0].Cost := 1.1; Defs[0].Low := 24;

  Defs[1].Code := 'SP002'; Defs[1].Name_ := '可口可乐 330ml'; Defs[1].Unit_ := '罐';
  Defs[1].Cate := '饮料'; Defs[1].Bar := '6928804011133';
  Defs[1].Price := 3; Defs[1].Cost := 1.9; Defs[1].Low := 24;

  Defs[2].Code := 'SP003'; Defs[2].Name_ := '金龙鱼调和油 5L'; Defs[2].Unit_ := '桶';
  Defs[2].Cate := '粮油'; Defs[2].Bar := '6924187821234';
  Defs[2].Price := 69.9; Defs[2].Cost := 58; Defs[2].Low := 6;

  Defs[3].Code := 'SP004'; Defs[3].Name_ := '五常大米 5kg'; Defs[3].Unit_ := '袋';
  Defs[3].Cate := '粮油'; Defs[3].Bar := '6925890123456';
  Defs[3].Price := 49.9; Defs[3].Cost := 41; Defs[3].Low := 8;

  Defs[4].Code := 'SP005'; Defs[4].Name_ := '海天酱油 500ml'; Defs[4].Unit_ := '瓶';
  Defs[4].Cate := '调味'; Defs[4].Bar := '6921345678901';
  Defs[4].Price := 12.8; Defs[4].Cost := 9.5; Defs[4].Low := 12;

  Defs[5].Code := 'SP006'; Defs[5].Name_ := '康师傅红烧牛肉面'; Defs[5].Unit_ := '袋';
  Defs[5].Cate := '方便食品'; Defs[5].Bar := '6920152436789';
  Defs[5].Price := 4.5; Defs[5].Cost := 3.3; Defs[5].Low := 40;

  Defs[6].Code := 'SP007'; Defs[6].Name_ := '伊利纯牛奶 250ml'; Defs[6].Unit_ := '盒';
  Defs[6].Cate := '乳品'; Defs[6].Bar := '6923644212345';
  Defs[6].Price := 3.5; Defs[6].Cost := 2.6; Defs[6].Low := 36;

  Defs[7].Code := 'SP008'; Defs[7].Name_ := '蒙牛酸奶 100g'; Defs[7].Unit_ := '盒';
  Defs[7].Cate := '乳品'; Defs[7].Bar := '6923644334455';
  Defs[7].Price := 2.8; Defs[7].Cost := 2; Defs[7].Low := 30;

  Defs[8].Code := 'SP009'; Defs[8].Name_ := '双汇火腿肠'; Defs[8].Unit_ := '根';
  Defs[8].Cate := '熟食'; Defs[8].Bar := '6923456789123';
  Defs[8].Price := 1.5; Defs[8].Cost := 1; Defs[8].Low := 50;

  Defs[9].Code := 'SP010'; Defs[9].Name_ := '乐事薯片 70g'; Defs[9].Unit_ := '袋';
  Defs[9].Cate := '休闲'; Defs[9].Bar := '6924743911111';
  Defs[9].Price := 6.5; Defs[9].Cost := 4.8; Defs[9].Low := 20;

  Defs[10].Code := 'SP011'; Defs[10].Name_ := '奥利奥饼干'; Defs[10].Unit_ := '盒';
  Defs[10].Cate := '休闲'; Defs[10].Bar := '6923450612345';
  Defs[10].Price := 9.9; Defs[10].Cost := 7.4; Defs[10].Low := 18;

  Defs[11].Code := 'SP012'; Defs[11].Name_ := '德芙巧克力 43g'; Defs[11].Unit_ := '块';
  Defs[11].Cate := '休闲'; Defs[11].Bar := '6923450998765';
  Defs[11].Price := 8; Defs[11].Cost := 6; Defs[11].Low := 15;

  Defs[12].Code := 'SP013'; Defs[12].Name_ := '清风抽纸 3包'; Defs[12].Unit_ := '提';
  Defs[12].Cate := '日用'; Defs[12].Bar := '6922345678901';
  Defs[12].Price := 15.9; Defs[12].Cost := 11.5; Defs[12].Low := 12;

  Defs[13].Code := 'SP014'; Defs[13].Name_ := '维达卷纸 10卷'; Defs[13].Unit_ := '提';
  Defs[13].Cate := '日用'; Defs[13].Bar := '6922345678912';
  Defs[13].Price := 22.9; Defs[13].Cost := 17; Defs[13].Low := 10;

  Defs[14].Code := 'SP015'; Defs[14].Name_ := '雕牌洗衣粉 1kg'; Defs[14].Unit_ := '袋';
  Defs[14].Cate := '日用'; Defs[14].Bar := '6923450123456';
  Defs[14].Price := 11.5; Defs[14].Cost := 8.6; Defs[14].Low := 12;

  Defs[15].Code := 'SP016'; Defs[15].Name_ := '舒肤佳香皂'; Defs[15].Unit_ := '块';
  Defs[15].Cate := '洗化'; Defs[15].Bar := '6903148112222';
  Defs[15].Price := 5.5; Defs[15].Cost := 3.9; Defs[15].Low := 20;

  Defs[16].Code := 'SP017'; Defs[16].Name_ := '高露洁牙膏 120g'; Defs[16].Unit_ := '支';
  Defs[16].Cate := '洗化'; Defs[16].Bar := '6903148222333';
  Defs[16].Price := 12.9; Defs[16].Cost := 9.2; Defs[16].Low := 15;

  Defs[17].Code := 'SP018'; Defs[17].Name_ := '六神花露水'; Defs[17].Unit_ := '瓶';
  Defs[17].Cate := '洗化'; Defs[17].Bar := '6903148333444';
  Defs[17].Price := 14.8; Defs[17].Cost := 10.5; Defs[17].Low := 10;

  Defs[18].Code := 'SP019'; Defs[18].Name_ := '鸡蛋 10枚'; Defs[18].Unit_ := '盒';
  Defs[18].Cate := '生鲜'; Defs[18].Bar := '2000000000019';
  Defs[18].Price := 9.9; Defs[18].Cost := 7.2; Defs[18].Low := 15;

  Defs[19].Code := 'SP020'; Defs[19].Name_ := '土豆 500g'; Defs[19].Unit_ := '份';
  Defs[19].Cate := '生鲜'; Defs[19].Bar := '2000000000026';
  Defs[19].Price := 3.2; Defs[19].Cost := 1.9; Defs[19].Low := 20;

  Defs[20].Code := 'SP021'; Defs[20].Name_ := '苹果 500g'; Defs[20].Unit_ := '份';
  Defs[20].Cate := '生鲜'; Defs[20].Bar := '2000000000033';
  Defs[20].Price := 6.8; Defs[20].Cost := 4.5; Defs[20].Low := 15;

  Defs[21].Code := 'SP022'; Defs[21].Name_ := '青岛啤酒 500ml'; Defs[21].Unit_ := '罐';
  Defs[21].Cate := '酒类'; Defs[21].Bar := '6901035600011';
  Defs[21].Price := 5.5; Defs[21].Cost := 4.1; Defs[21].Low := 24;

  Defs[22].Code := 'SP023'; Defs[22].Name_ := '鲜橙多 1L'; Defs[22].Unit_ := '瓶';
  Defs[22].Cate := '饮料'; Defs[22].Bar := '6921168509263';
  Defs[22].Price := 6.5; Defs[22].Cost := 4.6; Defs[22].Low := 12;

  Defs[23].Code := 'SP024'; Defs[23].Name_ := '红牛 250ml'; Defs[23].Unit_ := '罐';
  Defs[23].Cate := '饮料'; Defs[23].Bar := '6920202888883';
  Defs[23].Price := 6; Defs[23].Cost := 4.5; Defs[23].Low := 18;

  Defs[24].Code := 'SP025'; Defs[24].Name_ := '士力架 51g'; Defs[24].Unit_ := '块';
  Defs[24].Cate := '休闲'; Defs[24].Bar := '6923450888777';
  Defs[24].Price := 5; Defs[24].Cost := 3.6; Defs[24].Low := 20;

  Defs[25].Code := 'SP026'; Defs[25].Name_ := '速溶咖啡 15条'; Defs[25].Unit_ := '盒';
  Defs[25].Cate := '饮料'; Defs[25].Bar := '6923450666888';
  Defs[25].Price := 19.9; Defs[25].Cost := 14.8; Defs[25].Low := 10;

  Defs[26].Code := 'SP027'; Defs[26].Name_ := '挂面 1kg'; Defs[26].Unit_ := '袋';
  Defs[26].Cate := '粮油'; Defs[26].Bar := '6925890777888';
  Defs[26].Price := 7.9; Defs[26].Cost := 5.8; Defs[26].Low := 15;

  Defs[27].Code := 'SP028'; Defs[27].Name_ := '洗洁精 500g'; Defs[27].Unit_ := '瓶';
  Defs[27].Cate := '日用'; Defs[27].Bar := '6923450555666';
  Defs[27].Price := 9.9; Defs[27].Cost := 7; Defs[27].Low := 12;

  Defs[28].Code := 'SP029'; Defs[28].Name_ := '垃圾袋 30只'; Defs[28].Unit_ := '卷';
  Defs[28].Cate := '日用'; Defs[28].Bar := '6923450444555';
  Defs[28].Price := 8.5; Defs[28].Cost := 5.9; Defs[28].Low := 15;

  Defs[29].Code := 'SP030'; Defs[29].Name_ := '一次性纸杯 50只'; Defs[29].Unit_ := '包';
  Defs[29].Cate := '日用'; Defs[29].Bar := '6923450333444';
  Defs[29].Price := 10.9; Defs[29].Cost := 7.8; Defs[29].Low := 10;
end;

procedure Move(var Led: TRowArray; var N_: Integer;
  Item: Integer; Wh_Id: Int64; const Day_, No_, Kind_, Partner_: string;
  QIn, QOut, UC, Amount: Double; Red: Integer);
var
  slot: Integer;
begin
  Add_Row(Led, V([Int64(N_ + 1), Day_, No_, Kind_, Int64(Item + 1), Int64(Wh_Id),
    QIn, QOut, UC, Amount, Partner_, Red]));
  Inc(N_);
  if Wh_Id = 1 then slot := SHOPS else slot := BACK;
  Qty_Acc[Item, slot] := Qty_Acc[Item, slot] + QIn - QOut;
  { Outgoing rows carry value out with them; signing every row positive is how a
    shelf ends up worth more after a sale than before it. }
  if QIn > 0 then
      Val_Acc[Item, slot] := Val_Acc[Item, slot] + Amount
  else
      Val_Acc[Item, slot] := Val_Acc[Item, slot] - Amount;
end;

function Build_Book(const Dir_: string; Days: Integer; const ANote: TSeed_Note;
  out Msg_, Err_: string): Boolean;
var
  RItem, RWh, RPartner, RDoc, RLine, RStock, RLedger, RMember, RPromo,
    RShelf, RSlot, RPay, RShift, RPark, RParkLine: TRowArray;
  n_item, n_wh, n_partner, n_doc, n_line, n_stock, n_ledger, n_member,
    n_promo, n_shelf, n_slot, n_pay, n_shift, n_park, n_parkline: Integer;
  i, k, d, b, ln: Integer;
  q: Double;
  cnt: Integer;
  ym: string;
  doc_seq, bill_seq, rk_seq, db_seq, shift_seq, pay_seq, park_seq: Integer;
  day_s, no_s, rk_no, db_no, shift_no: string;
  doc_id, wh_store, wh_back, walkin_id: Int64;
  bill_total, bill_cost, paid, chg: Double;
  pick: array[0..6] of Integer;
  pick_qty: array[0..6] of Double;
  pick_n: Integer;
  cash_s, card_s, mob_s, bal_s, sales_s: Double;
  member_id: Int64;
  member_n: Integer;
  line_price: Double;
  line_cnt: Integer;
  rnd: Integer;
  ok: Boolean;

  function Cost_Of(Item: Integer): Double;
  begin
    Result := Defs[Item].Cost;
  end;

begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  Init_Defs;

  n_item := 0; n_wh := 0; n_partner := 0; n_doc := 0; n_line := 0;
  n_stock := 0; n_ledger := 0; n_member := 0; n_promo := 0; n_shelf := 0;
  n_slot := 0; n_pay := 0; n_shift := 0; n_park := 0; n_parkline := 0;
  doc_seq := 0; bill_seq := 0; rk_seq := 0; db_seq := 0; shift_seq := 0;
  pay_seq := 0; park_seq := 0;
  ym := '';

  for i := 0 to N_ITEMS do
    for k := 0 to 1 do
      begin
        Qty_Acc[i, k] := 0;
        Val_Acc[i, k] := 0;
      end;

  Say(ANote, '正在建立商品档案…');
  for i := 0 to N_ITEMS do
    begin
      Inc(n_item);
      Add_Row(RItem, V([Int64(n_item), Defs[i].Code, Defs[i].Name_, Defs[i].Spec,
        Defs[i].Unit_, Defs[i].Cate, Defs[i].Bar, Defs[i].Price, Defs[i].Low,
        1, '']));
    end;

  { The shop floor is id 1 so the projection below can tell it apart from the
    back room; the stock card does not care, the refill list does. }
  wh_store := 1;
  wh_back := 2;
  Add_Row(RWh, V([Int64(wh_store), CS_Shop_Code, '门店卖场', '张敏', '1 楼卖场', 1]));
  Add_Row(RWh, V([Int64(wh_back), 'WH01', '后仓', '李伟', '1 楼后仓', 1]));
  n_wh := 2;

  Add_Row(RPartner, V([Int64(1), 'SUP001', 'S', '成都食品配送中心', '王经理',
    '028-88880001', '成都双流', 0.0]));
  Add_Row(RPartner, V([Int64(2), 'SUP002', 'S', '西南日化批发', '刘经理',
    '028-88880002', '成都新都', 0.0]));
  Add_Row(RPartner, V([Int64(3), CS_Walkin_Code, 'C', '散客', '', '', '', 0.0]));
  n_partner := 3;
  walkin_id := 3;

  Say(ANote, '正在建立会员、促销与货架…');
  for i := 0 to 19 do
    begin
      Inc(n_member);
      // The member discount column is a percentage: 100 means full price, 95 means
      // pay 95 %. The seed used to store 0.95 here (a fraction), which the grid
      // printed as "0.10折" and the till applied as 0.95 / 100 = under 1 % of the
      // price, so a gold-card member bought a 6 yuan item for 6 fen.
      if i < 6 then
        begin
          Add_Row(RMember, V([Int64(n_member), 'M' + Pad4(n_member),
            '会员' + IntToStr(i + 1), '1380000' + Pad4(i + 1), '金卡', 95.0,
            120.0 + i * 30, 200.0 + i * 50, Das(Date - 90 + i * 3), 1, '']));
        end
      else if i < 14 then
        begin
          Add_Row(RMember, V([Int64(n_member), 'M' + Pad4(n_member),
            '会员' + IntToStr(i + 1), '1390000' + Pad4(i + 1), '银卡', 97.0,
            40.0 + i * 10, 80.0 + i * 20, Das(Date - 80 + i), 1, '']));
        end
      else
        begin
          Add_Row(RMember, V([Int64(n_member), 'M' + Pad4(n_member),
            '会员' + IntToStr(i + 1), '1370000' + Pad4(i + 1), '普通', 100.0,
            5.0 + i, 0.0, Das(Date - 60 + i), 1, '']));
        end;
    end;

  Inc(n_promo);
  Add_Row(RPromo, V([Int64(n_promo), '会员价·矿泉水', PK_Member, PT_Item,
    'SP001', 1.5, 0.0, 0.0, Das(Date - Days), Das(Date + 30), '00:00', '23:59',
    1, 1, '']));
  Inc(n_promo);
  { 折扣率是百分数：90 才是九折。这里曾经写成 0.9，被引擎按 0.9% 执行，
    货架上 2.00 的矿泉水结出 0.02 的价。 }
  Add_Row(RPromo, V([Int64(n_promo), '饮料九折', PK_Disc, PT_Cate, '饮料',
    90.0, 0.0, 0.0, Das(Date - Days), Das(Date + 30), '00:00', '23:59', 0, 1, '']));
  Inc(n_promo);
  Add_Row(RPromo, V([Int64(n_promo), '满 99 减 10', PK_Basket, PT_All, '',
    10.0, 99.0, 0.0, Das(Date - Days), Das(Date + 30), '00:00', '23:59', 0, 1, '']));
  Inc(n_promo);
  Add_Row(RPromo, V([Int64(n_promo), '薯片特价', PK_Price, PT_Item, 'SP010',
    5.5, 0.0, 2.0, Das(Date - Days), Das(Date + 30), '00:00', '23:59', 0, 1, '']));

  for i := 0 to 5 do
    begin
      Inc(n_shelf);
      Add_Row(RShelf, V([Int64(n_shelf), 'A0' + IntToStr(i + 1),
        '货架 A0' + IntToStr(i + 1), 'A 区', 'A 区 ' + IntToStr(i + 1) + ' 排', 1]));
    end;

  for i := 0 to N_ITEMS do
    begin
      Inc(n_slot);
      Add_Row(RSlot, V([Int64(n_slot), Int64((i mod 6) + 1), Int64(i + 1),
        3.0, Defs[i].Low, Defs[i].Low * 2.5, i mod 20 + 1, '']));
    end;

  { Opening shelf and back-room stock, bought at cost. }
  for i := 0 to N_ITEMS do
    begin
      q := Defs[i].Low * 1.2;
      Move(RLedger, n_ledger, i, wh_store, Das(Date - Days - 2), 'OPEN', DK_Adjust,
        '期初', q, 0, Defs[i].Cost, R2(q * Defs[i].Cost), 0);
      q := Defs[i].Low * 3;
      Move(RLedger, n_ledger, i, wh_back, Das(Date - Days - 2), 'OPEN', DK_Adjust,
        '期初', q, 0, Defs[i].Cost, R2(q * Defs[i].Cost), 0);
    end;

  Say(ANote, '正在生成收银流水…');

  for d := 0 to Days - 1 do
    begin
      day_s := Das(Date - Days + 1 + d);
      if Copy(day_s, 1, 7) <> Copy(ym, 1, 4) + '-' + Copy(ym, 5, 2) then
        begin
          ym := Copy(day_s, 1, 4) + Copy(day_s, 6, 2);
          bill_seq := 0;
          rk_seq := 0;
          db_seq := 0;
        end;

      { Shift: one per day, opened in the morning and closed in the evening. }
      cash_s := 0;
      card_s := 0;
      mob_s := 0;
      bal_s := 0;
      sales_s := 0;
      line_cnt := 0;
      Inc(n_shift);
      Inc(shift_seq);
      shift_no := 'S' + ym + Pad4(shift_seq);

      for b := 0 to 5 do
        begin
          Inc(n_doc);
          doc_id := n_doc;
          Inc(bill_seq);
          no_s := 'CK' + ym + Pad4(bill_seq);

          { One bill in three is a card holder, and the card price is what the
            offer desk would have charged. }
          member_id := 0;
          if Random(3) = 0 then
              member_id := 1 + Random(14);

          pick_n := 0;
          cnt := 2 + Random(5);
          for k := 0 to cnt - 1 do
            if pick_n <= High(pick) then
              begin
                pick[pick_n] := Random(N_ITEMS + 1);
                pick_qty[pick_n] := 1 + Random(4);
                Inc(pick_n);
              end;

          { Trim anything the shelf cannot cover, so no bill sells thin air. }
          ln := 0;
          bill_total := 0;
          bill_cost := 0;
          for k := 0 to pick_n - 1 do
            begin
              if Qty_Acc[pick[k], SHOPS] + 0.0001 < pick_qty[k] then
                  Continue;
              if member_id > 0 then
                  line_price := R2(Defs[pick[k]].Price * 0.95)
              else
                  line_price := Defs[pick[k]].Price;
              Inc(n_line);
              Add_Row(RLine, V([Int64(n_line), Int64(doc_id), Int64(pick[k] + 1),
                pick_qty[k], line_price,
                R2(pick_qty[k] * line_price),
                R2(pick_qty[k] * Cost_Of(pick[k]))]));
              bill_total := bill_total + R2(pick_qty[k] * line_price);
              bill_cost := bill_cost + R2(pick_qty[k] * Cost_Of(pick[k]));
              Move(RLedger, n_ledger, pick[k], wh_store, day_s, no_s, DK_Out,
                '散客', 0, pick_qty[k], Cost_Of(pick[k]),
                R2(pick_qty[k] * Cost_Of(pick[k])), 0);
              Inc(ln);
            end;
          bill_total := R2(bill_total);
          bill_cost := R2(bill_cost);

          if ln = 0 then
            begin
              { Nothing was sellable at this moment; drop the empty bill instead
                of posting a zero document. }
              Dec(n_doc);
              Dec(bill_seq);
              Continue;
            end;


          Add_Row(RDoc, V([Int64(doc_id), no_s, DK_Out, Int64(wh_store),
            Int64(0), Int64(walkin_id), '散客', day_s, 'POS 收银',
            bill_total, 1, 0, 0, Int64(0), '收银员 张敏']));

          { The tender mix of a neighbourhood shop: mostly cash, then card, and
            a fifth of the bills on a phone. }
          rnd := Random(10);
          Inc(n_pay);
          if rnd < 6 then
            begin
              Add_Row(RPay, V([Int64(n_pay), Int64(doc_id), no_s, day_s,
                PM_Cash, bill_total, 0.0, '', Int64(n_shift), 1]));
              cash_s := cash_s + bill_total;
            end
          else if rnd < 8 then
            begin
              Add_Row(RPay, V([Int64(n_pay), Int64(doc_id), no_s, day_s,
                PM_Card, bill_total, 0.0, '', Int64(n_shift), 1]));
              card_s := card_s + bill_total;
            end
          else if rnd < 9 then
            begin
              Add_Row(RPay, V([Int64(n_pay), Int64(doc_id), no_s, day_s,
                PM_Wech, bill_total, 0.0, '', Int64(n_shift), 1]));
              mob_s := mob_s + bill_total;
            end
          else
            begin
              Add_Row(RPay, V([Int64(n_pay), Int64(doc_id), no_s, day_s,
                PM_Alip, bill_total, 0.0, '', Int64(n_shift), 1]));
              mob_s := mob_s + bill_total;
            end;

          sales_s := sales_s + bill_total;
          Inc(line_cnt);
        end;

      Add_Row(RShift, V([Int64(n_shift), shift_no, '收银员 张敏', day_s,
        '08:00', '22:00', 500.0, R2(500 + cash_s), R2(sales_s), line_cnt,
        R2(cash_s), R2(card_s), R2(mob_s), R2(bal_s), 0.0, 0.0, ST_Closed, '']));

      { Every third day a delivery arrives at the back room, and the shop floor
        is topped up from it. }
      if ((d mod 3) = 0) and (d < Days - 1) then
        begin
          Inc(n_doc);
          Inc(db_seq);
          db_no := DK_Move + ym + Pad4(db_seq);
          Add_Row(RDoc, V([Int64(n_doc), db_no, DK_Move, Int64(wh_back),
            Int64(wh_store), Int64(0), '', day_s, '后仓补货', 0.0, 1, 0, 0,
            Int64(0), '理货员 李伟']));
          for i := 0 to N_ITEMS do
            if Qty_Acc[i, SHOPS] < Defs[i].Low then
              begin
                { Only the gap up to twice the floor: a refill that always moves
                  a fixed case overstocks the shelf and empties the back room. }
                q := Defs[i].Low * 2 - Qty_Acc[i, SHOPS];
                if Qty_Acc[i, BACK] + 0.001 < q then
                    q := Qty_Acc[i, BACK];
                if q <= 0 then
                    Continue;
                Move(RLedger, n_ledger, i, wh_back, day_s, db_no, DK_Move,
                  '', 0, q, Defs[i].Cost, R2(q * Defs[i].Cost), 0);
                Move(RLedger, n_ledger, i, wh_store, day_s, db_no, DK_Move,
                  '', q, 0, Defs[i].Cost, R2(q * Defs[i].Cost), 0);
              end;
        end;

      if (d mod 7) = 0 then
        begin
          Inc(n_doc);
          Inc(rk_seq);
          rk_no := DK_In + ym + Pad4(rk_seq);
          Add_Row(RDoc, V([Int64(n_doc), rk_no, DK_In, Int64(wh_back),
            Int64(0), Int64(1 + (d div 7) mod 2), '成都食品配送中心', day_s,
            '常规进货', 0.0, 1, 0, 0, Int64(0), '采购 王芳']));
          bill_total := 0;
          for i := 0 to N_ITEMS do
            begin
              { Only what the back room is actually short of: a shop that buys a
                pallet of everything every week ends up with a warehouse it cannot
                sell and a stock value nobody believes. }
              if Qty_Acc[i, BACK] > Defs[i].Low * 2 then
                  Continue;
              q := Defs[i].Low * 4;
              Inc(n_line);
              Add_Row(RLine, V([Int64(n_line), Int64(n_doc), Int64(i + 1), q,
                Defs[i].Cost, R2(q * Defs[i].Cost), R2(q * Defs[i].Cost)]));
              bill_total := bill_total + R2(q * Defs[i].Cost);
              Move(RLedger, n_ledger, i, wh_back, day_s, rk_no, DK_In, '供应商',
                q, 0, Defs[i].Cost, R2(q * Defs[i].Cost), 0);
            end;
          { The document amount is written after its lines are known. }
          RDoc[Length(RDoc) - 1] := V([Int64(n_doc), rk_no, DK_In,
            Int64(wh_back), Int64(0), Int64(1 + (d div 7) mod 2),
            '成都食品配送中心', day_s, '常规进货', R2(bill_total), 1, 0, 0,
            Int64(0), '采购 王芳']);
        end;
    end;

  { A couple of parked baskets, so the till's 暂存 list is not empty either. }
  for i := 0 to 1 do
    begin
      Inc(n_park);
      Inc(park_seq);
      Add_Row(RPark, V([Int64(n_park), 'P' + Pad4(park_seq), Das(Date - i),
        '收银员 张敏', Int64(0), R2(Defs[i].Price * 2), '顾客取钱', 0]));
      Inc(n_parkline);
      Add_Row(RParkLine, V([Int64(n_parkline), Int64(n_park), Int64(i + 1),
        2.0, Defs[i].Price]));
    end;

  Say(ANote, '正在写入账套…');
  for i := 0 to N_ITEMS do
    for k := 0 to 1 do
      begin
        if (Abs(Qty_Acc[i, k]) < 0.0001) and (Abs(Val_Acc[i, k]) < 0.005) then
            Continue;
        Inc(n_stock);
        if k = SHOPS then
            Add_Row(RStock, V([Int64(n_stock), Int64(i + 1), Int64(wh_store),
              R2(Qty_Acc[i, k]), R2(Val_Acc[i, k])]))
        else
            Add_Row(RStock, V([Int64(n_stock), Int64(i + 1), Int64(wh_back),
              R2(Qty_Acc[i, k]), R2(Val_Acc[i, k])]));
      end;

  if not Write_Table(Dir_, C_Item, RItem, Err_) then exit;
  if not Write_Table(Dir_, C_Wh, RWh, Err_) then exit;
  if not Write_Table(Dir_, C_Partner, RPartner, Err_) then exit;
  if not Write_Table(Dir_, C_Doc, RDoc, Err_) then exit;
  if not Write_Table(Dir_, C_Line, RLine, Err_) then exit;
  if not Write_Table(Dir_, C_Stock, RStock, Err_) then exit;
  if not Write_Table(Dir_, C_Ledger, RLedger, Err_) then exit;
  if not Write_Table(Dir_, C_Member, RMember, Err_) then exit;
  if not Write_Table(Dir_, C_Promo, RPromo, Err_) then exit;
  if not Write_Table(Dir_, C_Shelf, RShelf, Err_) then exit;
  if not Write_Table(Dir_, C_Slot, RSlot, Err_) then exit;
  if not Write_Table(Dir_, C_Pay, RPay, Err_) then exit;
  if not Write_Table(Dir_, C_Shift, RShift, Err_) then exit;
  if not Write_Table(Dir_, C_Park, RPark, Err_) then exit;
  if not Write_Table(Dir_, C_ParkLine, RParkLine, Err_) then exit;

  Msg_ := Format('%d 个商品、%d 张单据（其中 %d 单收银）、%d 位会员、%d 个货位',
    [n_item, n_doc, n_pay, n_member, n_slot]);
  Result := True;
end;

function Seed_Two_Months(const Dir_: string; Days: Integer; const ANote: TSeed_Note;
  out Msg_, Err_: string): Boolean;
var
  B: TBook;
begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  if Days < 7 then
      Days := 7;

  if not Ensure_Retail_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  if Length(B.Docs) > 0 then
    begin
      Err_ := '账套里已有 ' + IntToStr(Length(B.Docs)) + ' 张单据，请先清空';
      exit;
    end;
  if Length(B.Items) > 0 then
    begin
      Err_ := '账套里已有商品档案，请先清空';
      exit;
    end;

  Book_Session_Close;
  Randomize;
  try
    Result := Build_Book(Dir_, Days, ANote, Msg_, Err_);
  except
    on E: Exception do
      begin
        Err_ := E.Message;
        Result := False;
      end;
  end;
  Book_Session_Close;
end;

function Seed_Count(const Dir_: string; out Items_, Docs_, Bills_, Members_,
  Slots_: Integer; out Sales_: Double; out Err_: string): Boolean;
var
  B: TBook;
  R: TRet;
  i: Integer;
begin
  Result := False;
  Items_ := 0;
  Docs_ := 0;
  Bills_ := 0;
  Members_ := 0;
  Slots_ := 0;
  Sales_ := 0;
  if not Ensure_Retail_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  if not Load_Retail(Dir_, R, Err_) then
      exit;
  Items_ := Length(B.Items);
  Docs_ := Length(B.Docs);
  Bills_ := Length(R.Pays);
  Members_ := Length(R.Members);
  Slots_ := Length(R.Slots);
  for i := 0 to Length(R.Pays) - 1 do
      Sales_ := Sales_ + R.Pays[i].Amount;
  Sales_ := R2(Sales_);
  Result := True;
end;

end.

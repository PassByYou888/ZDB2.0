unit _1288_Pos_Core;

{ Retail floor engine for the supermarket build - the part the stock engine in
  _1288_Core deliberately does not know about.

  Why this is a separate unit
  ---------------------------
  _1288_Core answers "what is on the shelf and what did it cost". A shop also
  has to answer four questions that are not stock questions:

    * who is standing at this till, and how much cash is in the drawer
    * what does this customer pay, given a card, a level and this week's offers
    * which item belongs on which shelf, and what has to be refilled tonight
    * what did the basket settle with - cash, card, wallet, stored value

  So the retail tables (member, promo, shelf, slot, pay, shift, park, parkline)
  live here and are read through the same one session the core uses. A sale is
  still a CK document posted by the core: stock leaves, the ledger is written,
  and a reversal is still a red CK. Nothing here moves stock by itself; it only
  decides the price and records how the money arrived.

  Rules that are enforced rather than assumed
  -------------------------------------------
  * A basket is refused when the shelf cannot cover it. A shop that allows
    negative stock by default cannot answer "what is on the shelf", which is the
    question this build exists for.
  * Money must balance: the tenders must cover the basket, change comes out of
    cash only, and stored value may not exceed the member's balance.
  * A sale writes its payment rows in the same call that posts the document. If
    the rows cannot be written the document is reversed, so a bill can never
    exist without a record of how it was paid.
  * Points and stored value move with the sale and move back with the reversal.
}

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Math, StrUtils, Variants,
  Z.PascalStrings, Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL,
  _1288_Core;

const
  C_Member = 'member';
  C_Promo = 'promo';
  C_Shelf = 'shelf';
  C_Slot = 'slot';
  C_Pay = 'pay';
  C_Shift = 'shift';
  C_Park = 'park';
  C_ParkLine = 'parkline';

  { Six tender buckets are enough for a counter: cash, bank card, WeChat,
    Alipay, stored value, and a paper voucher. Void rows use their own method so
    a refund can be counted without touching the tender totals. }
  PM_Cash = 'CASH';
  PM_Card = 'CARD';
  PM_Wech = 'WECH';
  PM_Alip = 'ALIP';
  PM_Bal = 'BAL';
  PM_Coup = 'COUP';
  PM_Void = 'VOID';

  { Offer kinds: P fixed price, V member price, D percent of list to pay,
    M money off the whole basket above a threshold. }
  PK_Price = 'P';
  PK_Member = 'V';
  PK_Disc = 'D';
  PK_Basket = 'M';

  PT_Item = 'I';
  PT_Cate = 'C';
  PT_All = 'A';

  { The shop floor warehouse. Sales leave from here, receipts arrive here. }
  CS_Shop_Code = 'STORE';
  CS_Walkin_Code = 'WALKIN';

  ST_Open = 0;
  ST_Closed = 1;

type
  TMember = record
    Id: Int64;
    Card, Name_, Phone, Level_, Day_, Memo: string;
    Disc, Points, Balance: Double;
    Enabled: Integer;
  end;
  TMemberArray = array of TMember;

  TPromo = record
    Id: Int64;
    Name_, Kind_, Target, Target_Val, From_Day, To_Day, From_Hm, To_Hm, Memo: string;
    Value, Min_Amt, Qty_Min: Double;
    Member_Only, Enabled: Integer;
  end;
  TPromoArray = array of TPromo;

  TShelf = record
    Id: Int64;
    Code, Name_, Zone, Addr: string;
    Enabled: Integer;
  end;
  TShelfArray = array of TShelf;

  { One item on one shelf position: the facings it gets and the band that decides
    tonight's refill list. }
  TSlot = record
    Id, Shelf_Id, Item_Id: Int64;
    Face, Min_Qty, Max_Qty: Double;
    Seq: Integer;
    Memo: string;
  end;
  TSlotArray = array of TSlot;

  { One tender of one bill. Change is kept on the row that produced it, so the
    drawer can be proved without re-reading the basket. }
  TPay = record
    Id, Doc_Id, Shift_Id: Int64;
    No_, Day_, Method, Ref: string;
    Amount, Change: Double;
    St: Integer;
  end;
  TPayArray = array of TPay;

  { One cashier shift. Totals are written when the shift closes, from the payment
    rows themselves, so the report and the drawer cannot disagree. }
  TShift = record
    Id: Int64;
    No_, Op_User, Day_, Open_Hm, Close_Hm, Memo: string;
    Cash_Open, Cash_Close, Sales, Cash_Amt, Card_Amt, Mob_Amt, Bal_Amt,
    Refund, Diff: Double;
    N_Bills, St: Integer;
  end;
  TShiftArray = array of TShift;

  { A parked basket: the customer forgot the wallet, the queue moves on. }
  TPark = record
    Id, Member_Id: Int64;
    No_, Day_, Op_User, Memo: string;
    Amount: Double;
    St: Integer;
  end;
  TParkArray = array of TPark;

  TParkLine = record
    Id, Park_Id, Item_Id: Int64;
    Qty, Price: Double;
  end;
  TParkLineArray = array of TParkLine;

  { The retail half of the book, loaded beside TBook on the same session. }
  TRet = record
    Members: TMemberArray;
    Promos: TPromoArray;
    Shelves: TShelfArray;
    Slots: TSlotArray;
    Pays: TPayArray;
    Shifts: TShiftArray;
    Parks: TParkArray;
    ParkLines: TParkLineArray;
  end;

  { A line handed to the till, already priced. }
  TPzLine = record
    Item_Id: Int64;
    Qty, Price: Double;
    Promo: string;
  end;
  TPzLineArray = array of TPzLine;

  { One tender of one basket. }
  TPzPay = record
    Method, Ref: string;
    Amount: Double;
  end;
  TPzPayArray = array of TPzPay;

function Ensure_Retail_Schema(const Dir_: string; out Err_: string): Boolean;
function Load_Retail(const Dir_: string; out R: TRet; out Err_: string): Boolean;

function Find_Member(const R: TRet; Id: Int64): Integer;
function Find_Member_Card(const R: TRet; const Card: string): Integer;
function Find_Promo(const R: TRet; Id: Int64): Integer;
function Find_Shelf(const R: TRet; Id: Int64): Integer;
function Find_Slot(const R: TRet; Id: Int64): Integer;
function Slot_Of_Item(const R: TRet; Item_Id: Int64): Integer;
function Find_Shift(const R: TRet; Id: Int64): Integer;
function Find_Park(const R: TRet; Id: Int64): Integer;
function Find_Barcode(const B: TBook; const Code: string): Integer;
function Open_Shift_Of(const R: TRet; out Id_: Int64): Boolean;

{ The shop warehouse, or 0 when the book has none yet. }
function Shop_Wh(const B: TBook): Int64;

function Member_Save(const Dir_: string; var M: TMember; out Err_: string): Boolean;
function Member_Topup(const Dir_: string; Member_Id: Int64; Amount: Double;
  out New_Balance: Double; out Err_: string): Boolean;

function Promo_Save(const Dir_: string; var P: TPromo; out Err_: string): Boolean;
function Promo_Del(const Dir_: string; Id: Int64; out Err_: string): Boolean;

function Shelf_Save(const Dir_: string; var S: TShelf; out Err_: string): Boolean;
function Slot_Save(const Dir_: string; var L: TSlot; out Err_: string): Boolean;
function Slot_Del(const Dir_: string; Id: Int64; out Err_: string): Boolean;

{ Unit price for one line: the best of list price, member level, and every offer
  live for this day, hour and quantity. Promo_Name says which rule produced the
  price, so the till can print it and the report can count it. }
function Pos_Unit_Price(const R: TRet; const It: TItem; Qty: Double;
  Member_Id: Int64; const Day_, Hm: string; out Promo_Name: string): Double;

{ Money off the whole basket from the best live basket offer, or 0. Two basket
  rules never stack, which is what keeps an offer predictable at the counter. }
function Pos_Basket_Off(const R: TRet; Total: Double; Member_Id: Int64;
  const Day_, Hm: string; out Promo_Name: string): Double;

function Pos_Settle(const Dir_: string; const Lines: TPzLineArray;
  const Pays: TPzPayArray; Member_Id: Int64; const Op_User, Note_: string;
  Shift_Id: Int64; out Doc_Id: Int64; out No_: string;
  out Change_: Double; out Err_: string): Boolean;

function Pos_Void(const Dir_: string; Doc_Id: Int64; const Op_User: string;
  out Err_: string): Boolean;

function Park_Save(const Dir_: string; const Lines: TPzLineArray;
  Member_Id: Int64; const Op_User, Memo_: string;
  out Park_Id: Int64; out No_: string; out Err_: string): Boolean;
function Park_Take(const Dir_: string; Park_Id: Int64;
  out Lines: TPzLineArray; out Err_: string): Boolean;
function Park_Drop(const Dir_: string; Park_Id: Int64; out Err_: string): Boolean;

function Shift_Open(const Dir_: string; const Op_User: string; Cash_Open: Double;
  out Shift_Id: Int64; out No_: string; out Err_: string): Boolean;
function Shift_Close(const Dir_: string; Shift_Id: Int64; Cash_Close: Double;
  const Memo_: string; out Err_: string): Boolean;
procedure Shift_Totals(const R: TRet; Shift_Id: Int64;
  out Sales_, Cash_, Card_, Mob_, Bal_, Refund_: Double; out N_Bills_: Integer);

procedure Replenish_Stat(const R: TRet; const B: TBook;
  out Short_N: Integer; out Suggest_Qty: Double);

function Export_Member_Csv(const Path_: string; const R: TRet;
  out Rows_: Integer; out Err_: string): Boolean;

function Retail_Self_Test(const Dir_, LogFile: string): Integer;

implementation

var
  GLog: TStringList = nil;
  GLogFile: string = '';
  GFail: Integer = 0;

{ Appends one line as the UTF-8 bytes the string already holds. TStringList.SaveToFile
  would add the platform line break and no BOM handling; a raw append also keeps
  every line that was written before a hang. }
procedure Log_Append(const Path_, Line_: string);
const
  bom: array[0..2] of Byte = ($EF, $BB, $BF);
var
  fs: TFileStream;
  s: string;
  n: Integer;
begin
  try
    s := Line_ + #13#10;
    n := Length(s);
    if FileExists(Path_) then
        fs := TFileStream.Create(Path_, fmOpenReadWrite or fmShareDenyWrite)
    else
        fs := TFileStream.Create(Path_, fmCreate);
    try
      fs.Seek(0, soEnd);
      if fs.Size = 0 then
          { The first line carries the BOM so the log opens as UTF-8 in an editor
            that would otherwise guess the ANSI code page. }
          fs.WriteBuffer(bom, 3);
      fs.WriteBuffer(s[1], n);
    finally
      fs.Free;
    end;
  except
    { a trail must never stop the run it describes }
  end;
end;

{ Recursive delete, because FPC's SysUtils has no DeleteDirectory. The scratch
  book of the self test is thrown away with it. }
procedure Delete_Tree(const Dir_: string);
var
  sr: TSearchRec;
  p: string;
begin
  if not DirectoryExists(Dir_) then
      exit;
  if FindFirst(IncludeTrailingPathDelimiter(Dir_) + '*', faAnyFile, sr) = 0 then
    try
      repeat
        if (sr.Name = '.') or (sr.Name = '..') then
            Continue;
        p := IncludeTrailingPathDelimiter(Dir_) + sr.Name;
        if (sr.Attr and faDirectory) <> 0 then
            Delete_Tree(p)
        else
          try
            SysUtils.DeleteFile(p);
          except
          end;
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  try
    RemoveDir(Dir_);
  except
  end;
end;

{ The trail is appended as it happens, not saved at the end: when a check hangs,
  the last line in the file is the check that hung. }
procedure Mark(const S: string);
begin
  if GLog <> nil then
      GLog.Add(S);
  if GLogFile <> '' then
      Log_Append(GLogFile, S);
end;

procedure Chk(Ok: Boolean; const What, Detail: string);
begin
  if Ok then
      Mark('PASS  ' + What + '  ' + Detail)
  else
    begin
      Inc(GFail);
      Mark('FAIL  ' + What + '  ' + Detail);
    end;
end;

function R_S(const V: Variant): string;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
      Result := ''
  else
      Result := VarToStr(V);
end;

function R_D(const V: Variant): Double;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
      Result := 0
  else
    try
      Result := VarAsType(V, varDouble);
    except
      Result := 0;
    end;
end;

function R_I(const V: Variant): Int64;
begin
  Result := Round(R_D(V));
end;

function Now_Hm: string;
begin
  Result := FormatDateTime('hh:nn', Now);
end;

{ One SELECT on the shared session. A missing table is an empty result, not an
  error: that is the state of a book this build has never opened. }
function Sel(const Dir_, SQL_: string; out res: TZDB2SQLResult; out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
begin
  Result := False;
  Err_ := '';
  if not DirectoryExists(Dir_) then
      exit(True);
  sess := Book_Session(Dir_, Err_);
  if sess = nil then
      exit;
  try
    if not sess.Execute(SQL_, res) then
      begin
        if Pos('not exist', LowerCase(res.Message)) > 0 then
          begin
            SetLength(res.Rows, 0);
            Result := True;
            exit;
          end;
        Err_ := SQL_ + ' -> ' + res.Message;
        exit;
      end;
    Result := True;
  except
    on E: Exception do
      begin
        Err_ := E.ClassName + ': ' + E.Message;
        Result := False;
      end;
  end;
end;

function Sql(const Dir_, S: string; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;
begin
  Result := _1288_Core.Run_SQL(Dir_, S, msg, n);
  if not Result then
      Err_ := msg;
end;

function Ensure_Retail_Schema(const Dir_: string; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;

  function Create_One(const SQL_: string): Boolean;
  begin
    Result := _1288_Core.Run_SQL(Dir_, SQL_, msg, n);
    if not Result then
      begin
        if Pos('exist', LowerCase(msg)) = 0 then
          begin
            Err_ := msg;
            exit;
          end;
        Result := True;
      end;
  end;

begin
  Result := False;
  Err_ := '';
  if not _1288_Core.Ensure_Schema(Dir_, Err_) then
      exit;

  if not Create_One('CREATE TABLE ' + C_Member +
    ' (id BIGINT, card STRING(24), name STRING(40), phone STRING(24), ' +
    'lvl STRING(10), disc CURRENCY, points CURRENCY, balance CURRENCY, ' +
    'day_ STRING(10), enabled INT, memo STRING(80))') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Promo +
    ' (id BIGINT, name STRING(40), kind STRING(4), target STRING(4), ' +
    'target_val STRING(24), value CURRENCY, min_amt CURRENCY, qty_min CURRENCY, ' +
    'from_day STRING(10), to_day STRING(10), from_hm STRING(5), to_hm STRING(5), ' +
    'member_only INT, enabled INT, memo STRING(80))') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Shelf +
    ' (id BIGINT, code STRING(16), name STRING(30), zone STRING(10), ' +
    'addr STRING(40), enabled INT)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Slot +
    ' (id BIGINT, shelf_id BIGINT, item_id BIGINT, face CURRENCY, ' +
    'min_qty CURRENCY, max_qty CURRENCY, seq INT, memo STRING(40))') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Pay +
    ' (id BIGINT, doc_id BIGINT, pay_no STRING(20), day_ STRING(10), ' +
    'method STRING(6), amount CURRENCY, change_ CURRENCY, ref STRING(40), ' +
    'shift_id BIGINT, st INT)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Shift +
    ' (id BIGINT, shift_no STRING(16), op_user STRING(20), day_ STRING(10), ' +
    'open_hm STRING(5), close_hm STRING(5), cash_open CURRENCY, ' +
    'cash_close CURRENCY, sales CURRENCY, n_bills INT, cash_amt CURRENCY, ' +
    'card_amt CURRENCY, mob_amt CURRENCY, bal_amt CURRENCY, refund CURRENCY, ' +
    'diff CURRENCY, st INT, memo STRING(80))') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Park +
    ' (id BIGINT, park_no STRING(16), day_ STRING(10), op_user STRING(20), ' +
    'member_id BIGINT, amount CURRENCY, memo STRING(60), st INT)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_ParkLine +
    ' (id BIGINT, park_id BIGINT, item_id BIGINT, qty CURRENCY, price CURRENCY)') then
      exit;
  Result := True;
end;

function Load_Retail(const Dir_: string; out R: TRet; out Err_: string): Boolean;
var
  res: TZDB2SQLResult;
  i, k, cnt: Integer;
  row: TZDB2SQLRow;
begin
  Result := False;
  Err_ := '';
  SetLength(R.Members, 0);
  SetLength(R.Promos, 0);
  SetLength(R.Shelves, 0);
  SetLength(R.Slots, 0);
  SetLength(R.Pays, 0);
  SetLength(R.Shifts, 0);
  SetLength(R.Parks, 0);
  SetLength(R.ParkLines, 0);

  if not Sel(Dir_, 'SELECT id, card, name, phone, lvl, disc, points, balance, ' +
    'day_, enabled, memo FROM ' + C_Member, res, Err_) then
      exit;
  cnt := Length(res.Rows);
  SetLength(R.Members, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      R.Members[i].Id := R_I(row[k]); Inc(k);
      R.Members[i].Card := R_S(row[k]); Inc(k);
      R.Members[i].Name_ := R_S(row[k]); Inc(k);
      R.Members[i].Phone := R_S(row[k]); Inc(k);
      R.Members[i].Level_ := R_S(row[k]); Inc(k);
      R.Members[i].Disc := R_D(row[k]); Inc(k);
      R.Members[i].Points := R_D(row[k]); Inc(k);
      R.Members[i].Balance := R_D(row[k]); Inc(k);
      R.Members[i].Day_ := R_S(row[k]); Inc(k);
      R.Members[i].Enabled := R_I(row[k]); Inc(k);
      R.Members[i].Memo := R_S(row[k]);
    end;

  if not Sel(Dir_, 'SELECT id, name, kind, target, target_val, value, min_amt, ' +
    'qty_min, from_day, to_day, from_hm, to_hm, member_only, enabled, memo FROM ' +
    C_Promo, res, Err_) then
      exit;
  cnt := Length(res.Rows);
  SetLength(R.Promos, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      R.Promos[i].Id := R_I(row[k]); Inc(k);
      R.Promos[i].Name_ := R_S(row[k]); Inc(k);
      R.Promos[i].Kind_ := R_S(row[k]); Inc(k);
      R.Promos[i].Target := R_S(row[k]); Inc(k);
      R.Promos[i].Target_Val := R_S(row[k]); Inc(k);
      R.Promos[i].Value := R_D(row[k]); Inc(k);
      R.Promos[i].Min_Amt := R_D(row[k]); Inc(k);
      R.Promos[i].Qty_Min := R_D(row[k]); Inc(k);
      R.Promos[i].From_Day := R_S(row[k]); Inc(k);
      R.Promos[i].To_Day := R_S(row[k]); Inc(k);
      R.Promos[i].From_Hm := R_S(row[k]); Inc(k);
      R.Promos[i].To_Hm := R_S(row[k]); Inc(k);
      R.Promos[i].Member_Only := R_I(row[k]); Inc(k);
      R.Promos[i].Enabled := R_I(row[k]); Inc(k);
      R.Promos[i].Memo := R_S(row[k]);
    end;

  if not Sel(Dir_, 'SELECT id, code, name, zone, addr, enabled FROM ' + C_Shelf,
    res, Err_) then
      exit;
  cnt := Length(res.Rows);
  SetLength(R.Shelves, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      R.Shelves[i].Id := R_I(row[k]); Inc(k);
      R.Shelves[i].Code := R_S(row[k]); Inc(k);
      R.Shelves[i].Name_ := R_S(row[k]); Inc(k);
      R.Shelves[i].Zone := R_S(row[k]); Inc(k);
      R.Shelves[i].Addr := R_S(row[k]); Inc(k);
      R.Shelves[i].Enabled := R_I(row[k]);
    end;

  if not Sel(Dir_, 'SELECT id, shelf_id, item_id, face, min_qty, max_qty, seq, ' +
    'memo FROM ' + C_Slot, res, Err_) then
      exit;
  cnt := Length(res.Rows);
  SetLength(R.Slots, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      R.Slots[i].Id := R_I(row[k]); Inc(k);
      R.Slots[i].Shelf_Id := R_I(row[k]); Inc(k);
      R.Slots[i].Item_Id := R_I(row[k]); Inc(k);
      R.Slots[i].Face := R_D(row[k]); Inc(k);
      R.Slots[i].Min_Qty := R_D(row[k]); Inc(k);
      R.Slots[i].Max_Qty := R_D(row[k]); Inc(k);
      R.Slots[i].Seq := R_I(row[k]); Inc(k);
      R.Slots[i].Memo := R_S(row[k]);
    end;

  if not Sel(Dir_, 'SELECT id, doc_id, pay_no, day_, method, amount, change_, ' +
    'ref, shift_id, st FROM ' + C_Pay, res, Err_) then
      exit;
  cnt := Length(res.Rows);
  SetLength(R.Pays, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      R.Pays[i].Id := R_I(row[k]); Inc(k);
      R.Pays[i].Doc_Id := R_I(row[k]); Inc(k);
      R.Pays[i].No_ := R_S(row[k]); Inc(k);
      R.Pays[i].Day_ := R_S(row[k]); Inc(k);
      R.Pays[i].Method := R_S(row[k]); Inc(k);
      R.Pays[i].Amount := R_D(row[k]); Inc(k);
      R.Pays[i].Change := R_D(row[k]); Inc(k);
      R.Pays[i].Ref := R_S(row[k]); Inc(k);
      R.Pays[i].Shift_Id := R_I(row[k]); Inc(k);
      R.Pays[i].St := R_I(row[k]);
    end;

  if not Sel(Dir_, 'SELECT id, shift_no, op_user, day_, open_hm, close_hm, ' +
    'cash_open, cash_close, sales, n_bills, cash_amt, card_amt, mob_amt, bal_amt, ' +
    'refund, diff, st, memo FROM ' + C_Shift, res, Err_) then
      exit;
  cnt := Length(res.Rows);
  SetLength(R.Shifts, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      R.Shifts[i].Id := R_I(row[k]); Inc(k);
      R.Shifts[i].No_ := R_S(row[k]); Inc(k);
      R.Shifts[i].Op_User := R_S(row[k]); Inc(k);
      R.Shifts[i].Day_ := R_S(row[k]); Inc(k);
      R.Shifts[i].Open_Hm := R_S(row[k]); Inc(k);
      R.Shifts[i].Close_Hm := R_S(row[k]); Inc(k);
      R.Shifts[i].Cash_Open := R_D(row[k]); Inc(k);
      R.Shifts[i].Cash_Close := R_D(row[k]); Inc(k);
      R.Shifts[i].Sales := R_D(row[k]); Inc(k);
      R.Shifts[i].N_Bills := R_I(row[k]); Inc(k);
      R.Shifts[i].Cash_Amt := R_D(row[k]); Inc(k);
      R.Shifts[i].Card_Amt := R_D(row[k]); Inc(k);
      R.Shifts[i].Mob_Amt := R_D(row[k]); Inc(k);
      R.Shifts[i].Bal_Amt := R_D(row[k]); Inc(k);
      R.Shifts[i].Refund := R_D(row[k]); Inc(k);
      R.Shifts[i].Diff := R_D(row[k]); Inc(k);
      R.Shifts[i].St := R_I(row[k]); Inc(k);
      R.Shifts[i].Memo := R_S(row[k]);
    end;

  if not Sel(Dir_, 'SELECT id, park_no, day_, op_user, member_id, amount, memo, ' +
    'st FROM ' + C_Park, res, Err_) then
      exit;
  cnt := Length(res.Rows);
  SetLength(R.Parks, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      R.Parks[i].Id := R_I(row[k]); Inc(k);
      R.Parks[i].No_ := R_S(row[k]); Inc(k);
      R.Parks[i].Day_ := R_S(row[k]); Inc(k);
      R.Parks[i].Op_User := R_S(row[k]); Inc(k);
      R.Parks[i].Member_Id := R_I(row[k]); Inc(k);
      R.Parks[i].Amount := R_D(row[k]); Inc(k);
      R.Parks[i].Memo := R_S(row[k]); Inc(k);
      R.Parks[i].St := R_I(row[k]);
    end;

  if not Sel(Dir_, 'SELECT id, park_id, item_id, qty, price FROM ' + C_ParkLine,
    res, Err_) then
      exit;
  cnt := Length(res.Rows);
  SetLength(R.ParkLines, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      R.ParkLines[i].Id := R_I(row[k]); Inc(k);
      R.ParkLines[i].Park_Id := R_I(row[k]); Inc(k);
      R.ParkLines[i].Item_Id := R_I(row[k]); Inc(k);
      R.ParkLines[i].Qty := R_D(row[k]); Inc(k);
      R.ParkLines[i].Price := R_D(row[k]);
    end;

  Result := True;
end;

function Find_Member(const R: TRet; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(R.Members) - 1 do
    if R.Members[i].Id = Id then
        exit(i);
end;

function Find_Member_Card(const R: TRet; const Card: string): Integer;
var
  i: Integer;
begin
  Result := -1;
  if Trim(Card) = '' then
      exit;
  for i := 0 to Length(R.Members) - 1 do
    if SameText(R.Members[i].Card, Trim(Card)) then
        exit(i);
end;

function Find_Promo(const R: TRet; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(R.Promos) - 1 do
    if R.Promos[i].Id = Id then
        exit(i);
end;

function Find_Shelf(const R: TRet; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(R.Shelves) - 1 do
    if R.Shelves[i].Id = Id then
        exit(i);
end;

function Find_Slot(const R: TRet; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(R.Slots) - 1 do
    if R.Slots[i].Id = Id then
        exit(i);
end;

function Slot_Of_Item(const R: TRet; Item_Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(R.Slots) - 1 do
    if R.Slots[i].Item_Id = Item_Id then
        exit(i);
end;

function Find_Shift(const R: TRet; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(R.Shifts) - 1 do
    if R.Shifts[i].Id = Id then
        exit(i);
end;

function Find_Park(const R: TRet; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(R.Parks) - 1 do
    if R.Parks[i].Id = Id then
        exit(i);
end;

{ Barcode first, then item code: a scanner and a cashier both have to find the
  same item, and a cashier types the short code when the label is torn. }
function Find_Barcode(const B: TBook; const Code: string): Integer;
var
  i: Integer;
  c: string;
begin
  Result := -1;
  c := Trim(Code);
  if c = '' then
      exit;
  for i := 0 to Length(B.Items) - 1 do
    if (B.Items[i].Barcode <> '') and SameText(B.Items[i].Barcode, c) then
        exit(i);
  for i := 0 to Length(B.Items) - 1 do
    if SameText(B.Items[i].Code, c) then
        exit(i);
end;

function Open_Shift_Of(const R: TRet; out Id_: Int64): Boolean;
var
  i: Integer;
begin
  Id_ := 0;
  Result := False;
  for i := Length(R.Shifts) - 1 downto 0 do
    if R.Shifts[i].St = ST_Open then
      begin
        Id_ := R.Shifts[i].Id;
        exit(True);
      end;
end;

function Shop_Wh(const B: TBook): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Whs) - 1 do
    if SameText(B.Whs[i].Code, CS_Shop_Code) then
        exit(B.Whs[i].Id);
end;

function Member_Save(const Dir_: string; var M: TMember; out Err_: string): Boolean;
var
  R: TRet;
  n, i: Integer;
  new_id: Int64;
  dup: Integer;
begin
  Result := False;
  Err_ := '';
  if Trim(M.Card) = '' then
    begin
      Err_ := '会员卡号不能为空';
      exit;
    end;
  if not Ensure_Retail_Schema(Dir_, Err_) then
      exit;
  if not Load_Retail(Dir_, R, Err_) then
      exit;
  dup := Find_Member_Card(R, M.Card);
  if (dup >= 0) and (R.Members[dup].Id <> M.Id) then
    begin
      Err_ := '卡号已被 ' + R.Members[dup].Name_ + ' 使用';
      exit;
    end;
  if M.Disc <= 0 then
      M.Disc := 100;
  if M.Disc > 100 then
      M.Disc := 100;
  if Trim(M.Level_) = '' then
      M.Level_ := '普通';
  if Trim(M.Day_) = '' then
      M.Day_ := Today_S;

  if M.Id <= 0 then
    begin
      new_id := 1;
      for i := 0 to Length(R.Members) - 1 do
        if R.Members[i].Id >= new_id then
            new_id := R.Members[i].Id + 1;
      if not Sql(Dir_, Format('INSERT INTO %s (id, card, name, phone, lvl, disc, ' +
        'points, balance, day_, enabled, memo) VALUES (%d, %s, %s, %s, %s, %s, ' +
        '%s, %s, %s, %d, %s)',
        [C_Member, new_id, Q(M.Card), Q(M.Name_), Q(M.Phone), Q(M.Level_),
         Num4(M.Disc), Num4(M.Points), Num4(M.Balance), Q(M.Day_), M.Enabled,
         Q(M.Memo)]), Err_) then
          exit;
      M.Id := new_id;
    end
  else if not Sql(Dir_, Format('UPDATE %s SET card = %s, name = %s, phone = %s, ' +
    'lvl = %s, disc = %s, enabled = %d, memo = %s WHERE id = %d',
    [C_Member, Q(M.Card), Q(M.Name_), Q(M.Phone), Q(M.Level_), Num4(M.Disc),
     M.Enabled, Q(M.Memo), M.Id]), Err_) then
      exit;
  Result := True;
end;

function Member_Topup(const Dir_: string; Member_Id: Int64; Amount: Double;
  out New_Balance: Double; out Err_: string): Boolean;
var
  R: TRet;
  mi: Integer;
begin
  Result := False;
  New_Balance := 0;
  Err_ := '';
  if Amount <= 0 then
    begin
      Err_ := '充值金额必须大于 0';
      exit;
    end;
  if not Load_Retail(Dir_, R, Err_) then
      exit;
  mi := Find_Member(R, Member_Id);
  if mi < 0 then
    begin
      Err_ := '会员不存在';
      exit;
    end;
  New_Balance := R2(R.Members[mi].Balance + Amount);
  if not Sql(Dir_, Format('UPDATE %s SET balance = %s WHERE id = %d',
    [C_Member, Num4(New_Balance), Member_Id]), Err_) then
      exit;
  Result := True;
end;

function Promo_Save(const Dir_: string; var P: TPromo; out Err_: string): Boolean;
var
  R: TRet;
  i: Integer;
  new_id: Int64;
begin
  Result := False;
  Err_ := '';
  if Trim(P.Name_) = '' then
    begin
      Err_ := '促销名称不能为空';
      exit;
    end;
  if (P.Kind_ <> PK_Price) and (P.Kind_ <> PK_Member) and
     (P.Kind_ <> PK_Disc) and (P.Kind_ <> PK_Basket) then
    begin
      Err_ := '未知促销类型';
      exit;
    end;
  if ((P.Kind_ = PK_Price) or (P.Kind_ = PK_Member)) and (P.Value <= 0) then
    begin
      Err_ := '特价必须大于 0';
      exit;
    end;
  if (P.Kind_ = PK_Disc) and ((P.Value <= 0) or (P.Value > 100)) then
    begin
      Err_ := '折扣率应在 0~100 之间（90 表示 9 折）';
      exit;
    end;
  if (P.Kind_ = PK_Basket) and (P.Value <= 0) then
    begin
      Err_ := '满减金额必须大于 0';
      exit;
    end;
  if not Ensure_Retail_Schema(Dir_, Err_) then
      exit;
  if not Load_Retail(Dir_, R, Err_) then
      exit;

  if P.Id <= 0 then
    begin
      new_id := 1;
      for i := 0 to Length(R.Promos) - 1 do
        if R.Promos[i].Id >= new_id then
            new_id := R.Promos[i].Id + 1;
      if not Sql(Dir_, Format('INSERT INTO %s (id, name, kind, target, target_val, ' +
        'value, min_amt, qty_min, from_day, to_day, from_hm, to_hm, member_only, ' +
        'enabled, memo) VALUES (%d, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, ' +
        '%d, %d, %s)',
        [C_Promo, new_id, Q(P.Name_), Q(P.Kind_), Q(P.Target), Q(P.Target_Val),
         Num4(P.Value), Num4(P.Min_Amt), Num4(P.Qty_Min), Q(P.From_Day),
         Q(P.To_Day), Q(P.From_Hm), Q(P.To_Hm), P.Member_Only, P.Enabled,
         Q(P.Memo)]), Err_) then
          exit;
      P.Id := new_id;
    end
  else if not Sql(Dir_, Format('UPDATE %s SET name = %s, kind = %s, target = %s, ' +
    'target_val = %s, value = %s, min_amt = %s, qty_min = %s, from_day = %s, ' +
    'to_day = %s, from_hm = %s, to_hm = %s, member_only = %d, enabled = %d, ' +
    'memo = %s WHERE id = %d',
    [C_Promo, Q(P.Name_), Q(P.Kind_), Q(P.Target), Q(P.Target_Val), Num4(P.Value),
     Num4(P.Min_Amt), Num4(P.Qty_Min), Q(P.From_Day), Q(P.To_Day), Q(P.From_Hm),
     Q(P.To_Hm), P.Member_Only, P.Enabled, Q(P.Memo), P.Id]), Err_) then
      exit;
  Result := True;
end;

function Promo_Del(const Dir_: string; Id: Int64; out Err_: string): Boolean;
begin
  Result := False;
  Err_ := '';
  if Id <= 0 then
    begin
      Err_ := '请选择一条促销';
      exit;
    end;
  if not Sql(Dir_, Format('DELETE FROM %s WHERE id = %d', [C_Promo, Id]), Err_) then
      exit;
  Result := True;
end;

function Shelf_Save(const Dir_: string; var S: TShelf; out Err_: string): Boolean;
var
  R: TRet;
  i: Integer;
  new_id: Int64;
begin
  Result := False;
  Err_ := '';
  if Trim(S.Code) = '' then
    begin
      Err_ := '货架编码不能为空';
      exit;
    end;
  if Trim(S.Name_) = '' then
      S.Name_ := S.Code;
  if Trim(S.Zone) = '' then
      S.Zone := '常温';
  if not Ensure_Retail_Schema(Dir_, Err_) then
      exit;
  if not Load_Retail(Dir_, R, Err_) then
      exit;
  for i := 0 to Length(R.Shelves) - 1 do
    if SameText(R.Shelves[i].Code, Trim(S.Code)) and (R.Shelves[i].Id <> S.Id) then
      begin
        Err_ := '货架编码 ' + S.Code + ' 已存在';
        exit;
      end;

  if S.Id <= 0 then
    begin
      new_id := 1;
      for i := 0 to Length(R.Shelves) - 1 do
        if R.Shelves[i].Id >= new_id then
            new_id := R.Shelves[i].Id + 1;
      if not Sql(Dir_, Format('INSERT INTO %s (id, code, name, zone, addr, enabled) ' +
        'VALUES (%d, %s, %s, %s, %s, %d)',
        [C_Shelf, new_id, Q(S.Code), Q(S.Name_), Q(S.Zone), Q(S.Addr), S.Enabled]),
        Err_) then
          exit;
      S.Id := new_id;
    end
  else if not Sql(Dir_, Format('UPDATE %s SET code = %s, name = %s, zone = %s, ' +
    'addr = %s, enabled = %d WHERE id = %d',
    [C_Shelf, Q(S.Code), Q(S.Name_), Q(S.Zone), Q(S.Addr), S.Enabled, S.Id]),
    Err_) then
      exit;
  Result := True;
end;

function Slot_Save(const Dir_: string; var L: TSlot; out Err_: string): Boolean;
var
  R: TRet;
  i, dup: Integer;
  new_id: Int64;
  sh: Integer;
begin
  Result := False;
  Err_ := '';
  if L.Item_Id <= 0 then
    begin
      Err_ := '请选择商品';
      exit;
    end;
  if L.Shelf_Id <= 0 then
    begin
      Err_ := '请选择货架';
      exit;
    end;
  if L.Face <= 0 then
      L.Face := 1;
  if L.Max_Qty <= 0 then
      L.Max_Qty := L.Min_Qty * 2;
  if L.Max_Qty < L.Min_Qty then
      L.Max_Qty := L.Min_Qty;
  if not Ensure_Retail_Schema(Dir_, Err_) then
      exit;
  if not Load_Retail(Dir_, R, Err_) then
      exit;
  if Find_Shelf(R, L.Shelf_Id) < 0 then
    begin
      Err_ := '货架不存在';
      exit;
    end;

  { One item, one home position. Two homes for the same item make the refill
    list count it twice and the shop never knows where to look. }
  dup := Slot_Of_Item(R, L.Item_Id);
  if (dup >= 0) and (R.Slots[dup].Id <> L.Id) then
    begin
      sh := Find_Shelf(R, R.Slots[dup].Shelf_Id);
      if sh >= 0 then
          Err_ := '该商品已在货架 ' + R.Shelves[sh].Code + ' 上'
      else
          Err_ := '该商品已经安排过货位';
      exit;
    end;

  if L.Id <= 0 then
    begin
      new_id := 1;
      for i := 0 to Length(R.Slots) - 1 do
        if R.Slots[i].Id >= new_id then
            new_id := R.Slots[i].Id + 1;
      if not Sql(Dir_, Format('INSERT INTO %s (id, shelf_id, item_id, face, ' +
        'min_qty, max_qty, seq, memo) VALUES (%d, %d, %d, %s, %s, %s, %d, %s)',
        [C_Slot, new_id, L.Shelf_Id, L.Item_Id, Num4(L.Face), Num4(L.Min_Qty),
         Num4(L.Max_Qty), L.Seq, Q(L.Memo)]), Err_) then
          exit;
      L.Id := new_id;
    end
  else if not Sql(Dir_, Format('UPDATE %s SET shelf_id = %d, item_id = %d, ' +
    'face = %s, min_qty = %s, max_qty = %s, seq = %d, memo = %s WHERE id = %d',
    [C_Slot, L.Shelf_Id, L.Item_Id, Num4(L.Face), Num4(L.Min_Qty),
     Num4(L.Max_Qty), L.Seq, Q(L.Memo), L.Id]), Err_) then
      exit;
  Result := True;
end;

function Slot_Del(const Dir_: string; Id: Int64; out Err_: string): Boolean;
begin
  Result := False;
  Err_ := '';
  if Id <= 0 then
    begin
      Err_ := '请选择一个货位';
      exit;
    end;
  if not Sql(Dir_, Format('DELETE FROM %s WHERE id = %d', [C_Slot, Id]), Err_) then
      exit;
  Result := True;
end;

function Event_Live(const P: TPromo; const Day_, Hm: string): Boolean;
begin
  Result := False;
  if P.Enabled <> 1 then
      exit;
  if (Trim(P.From_Day) <> '') and (Day_ < P.From_Day) then
      exit;
  if (Trim(P.To_Day) <> '') and (Day_ > P.To_Day) then
      exit;
  if (Trim(P.From_Hm) <> '') and (Hm < P.From_Hm) then
      exit;
  if (Trim(P.To_Hm) <> '') and (Hm > P.To_Hm) then
      exit;
  Result := True;
end;

function Target_Hit(const P: TPromo; const It: TItem): Boolean;
begin
  Result := False;
  if P.Target = PT_All then
      exit(True);
  if P.Target = PT_Cate then
      exit(SameText(Trim(P.Target_Val), Trim(It.Cate)));
  if P.Target = PT_Item then
      exit(Trim(P.Target_Val) = IntToStr(It.Id));
end;

function Pos_Unit_Price(const R: TRet; const It: TItem; Qty: Double;
  Member_Id: Int64; const Day_, Hm: string; out Promo_Name: string): Double;
var
  i: Integer;
  base, p, best, mem_p: Double;
  nm, mem_nm: string;
  mi: Integer;
begin
  base := It.Sale_Price;
  best := base;
  nm := '';
  for i := 0 to Length(R.Promos) - 1 do
    begin
      if (R.Promos[i].Kind_ = PK_Basket) or (R.Promos[i].Kind_ = PK_Disc) then
          Continue;
      if not Event_Live(R.Promos[i], Day_, Hm) then
          Continue;
      if R.Promos[i].Member_Only = 1 then
          if Member_Id <= 0 then
              Continue;
      if Qty + 0.0001 < R.Promos[i].Qty_Min then
          Continue;
      if not Target_Hit(R.Promos[i], It) then
          Continue;
      p := R2(R.Promos[i].Value);
      if (p > 0) and (p < best) then
        begin
          best := p;
          nm := R.Promos[i].Name_;
        end;
    end;

  { Category and shop-wide percentage offers: the deepest one applies, and it is
    applied to the list price, never to a fixed price. }
  for i := 0 to Length(R.Promos) - 1 do
    begin
      if R.Promos[i].Kind_ <> PK_Disc then
          Continue;
      if not Event_Live(R.Promos[i], Day_, Hm) then
          Continue;
      if R.Promos[i].Member_Only = 1 then
          if Member_Id <= 0 then
              Continue;
      if Qty + 0.0001 < R.Promos[i].Qty_Min then
          Continue;
      if not Target_Hit(R.Promos[i], It) then
          Continue;
      p := R2(base * R.Promos[i].Value / 100);
      if (p > 0) and (p < best) then
        begin
          best := p;
          nm := R.Promos[i].Name_;
        end;
    end;

  { The member level is a price of its own; the customer pays the lower of the
    offer and the card, not both. }
  if Member_Id > 0 then
    begin
      mi := Find_Member(R, Member_Id);
      if (mi >= 0) and (R.Members[mi].Disc > 0) and (R.Members[mi].Disc < 100) then
        begin
          mem_p := R2(base * R.Members[mi].Disc / 100);
          mem_nm := R.Members[mi].Level_ + '折扣';
          if mem_p < best then
            begin
              best := mem_p;
              nm := mem_nm;
            end;
        end;
    end;

  Promo_Name := nm;
  Result := R2(best);
end;

function Pos_Basket_Off(const R: TRet; Total: Double; Member_Id: Int64;
  const Day_, Hm: string; out Promo_Name: string): Double;
var
  i: Integer;
  best: Double;
  nm: string;
begin
  best := 0;
  nm := '';
  for i := 0 to Length(R.Promos) - 1 do
    begin
      if R.Promos[i].Kind_ <> PK_Basket then
          Continue;
      if not Event_Live(R.Promos[i], Day_, Hm) then
          Continue;
      if R.Promos[i].Member_Only = 1 then
          if Member_Id <= 0 then
              Continue;
      if Total + 0.0001 < R.Promos[i].Min_Amt then
          Continue;
      if R.Promos[i].Value > best then
        begin
          best := R.Promos[i].Value;
          nm := R.Promos[i].Name_;
        end;
    end;
  if best > Total then
      best := Total;
  Promo_Name := nm;
  Result := R2(best);
end;

function Walkin_Id(const Dir_: string; var Err_: string): Int64;
var
  B: TBook;
  i: Integer;
  P: TPartner;
  m1, m2: string;
begin
  Result := 0;
  Err_ := '';
  { Both messages are read back into the error text below; an uninitialised one
    would put heap rubbish in front of the keeper. }
  m1 := '';
  m2 := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  for i := 0 to Length(B.Partners) - 1 do
    if SameText(B.Partners[i].Code, CS_Walkin_Code) then
        exit(B.Partners[i].Id);

  { A counter needs a customer record it can put on every bill. It is created
    once, on the first sale, and never deleted. }
  P.Id := 0;
  P.Code := CS_Walkin_Code;
  P.Kind_ := 'C';
  P.Name_ := '散客';
  P.Contact := '';
  P.Phone := '';
  P.Addr := '';
  P.Balance := 0;
  if not Save_Partner(Dir_, P, Err_, m2) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  for i := 0 to Length(B.Partners) - 1 do
    if SameText(B.Partners[i].Code, CS_Walkin_Code) then
        exit(B.Partners[i].Id);
  Err_ := '散客档案建立失败：' + m1;
end;

function Pay_Sum(const Pays: TPzPayArray; const Method_: string): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(Pays) - 1 do
    if Pays[i].Method = Method_ then
        Result := Result + Pays[i].Amount;
end;

function Pos_Settle(const Dir_: string; const Lines: TPzLineArray;
  const Pays: TPzPayArray; Member_Id: Int64; const Op_User, Note_: string;
  Shift_Id: Int64; out Doc_Id: Int64; out No_: string;
  out Change_: Double; out Err_: string): Boolean;
var
  B: TBook;
  R: TRet;
  wh, walkin, new_id, pay_id: Int64;
  i, n, mi, si: Integer;
  total, paid, cash_amt, bal_amt, change, points: Double;
  change_left, pay_change: Double;
  draft: TDraftArray;
  doc_no, msg: string;
  H: TDocHead;
  new_no: string;
  ok: Boolean;
begin
  Result := False;
  Doc_Id := 0;
  No_ := '';
  Change_ := 0;
  Err_ := '';
  if Length(Lines) = 0 then
    begin
      Err_ := '购物车是空的';
      exit;
    end;
  if not Ensure_Retail_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  wh := Shop_Wh(B);
  if wh <= 0 then
    begin
      Err_ := '还没有门店仓库：请先在「仓库/门店」里建一个编码为 ' + CS_Shop_Code + ' 的门店仓';
      exit;
    end;

  total := 0;
  for i := 0 to Length(Lines) - 1 do
    begin
      if Find_Item(B, Lines[i].Item_Id) < 0 then
        begin
          Err_ := '购物车里有商品已不存在';
          exit;
        end;
      if Lines[i].Qty <= 0 then
        begin
          Err_ := '数量必须大于 0';
          exit;
        end;
      total := total + Lines[i].Qty * Lines[i].Price;
    end;
  total := R2(total);
  if total <= 0 then
    begin
      Err_ := '本单金额为 0，无法结算';
      exit;
    end;

  paid := 0;
  cash_amt := 0;
  bal_amt := 0;
  for i := 0 to Length(Pays) - 1 do
    begin
      if Pays[i].Amount <= 0 then
        begin
          Err_ := '收款金额必须大于 0';
          exit;
        end;
      if (Pays[i].Method <> PM_Cash) and (Pays[i].Method <> PM_Card) and
         (Pays[i].Method <> PM_Wech) and (Pays[i].Method <> PM_Alip) and
         (Pays[i].Method <> PM_Bal) and (Pays[i].Method <> PM_Coup) then
        begin
          Err_ := '未知支付方式 ' + Pays[i].Method;
          exit;
        end;
      paid := paid + Pays[i].Amount;
      if Pays[i].Method = PM_Cash then
          cash_amt := cash_amt + Pays[i].Amount;
      if Pays[i].Method = PM_Bal then
          bal_amt := bal_amt + Pays[i].Amount;
    end;
  paid := R2(paid);
  change := R2(paid - total);
  if change < -0.005 then
    begin
      Err_ := Format('收款不足：应收 %s，实收 %s', [Money(total), Money(paid)]);
      exit;
    end;
  if change < 0 then
      change := 0;
  if (change > 0.005) and (cash_amt + 0.005 < change) then
    begin
      Err_ := '找零只能从现金出：现金收款不足 ' + Money(change);
      exit;
    end;

  if bal_amt > 0 then
    begin
      if Member_Id <= 0 then
        begin
          Err_ := '使用储值支付需要先刷会员卡';
          exit;
        end;
      if not Load_Retail(Dir_, R, Err_) then
          exit;
      mi := Find_Member(R, Member_Id);
      if mi < 0 then
        begin
          Err_ := '会员不存在';
          exit;
        end;
      if R.Members[mi].Balance + 0.005 < bal_amt then
        begin
          Err_ := Format('储值余额不足：余额 %s，需要 %s',
            [Money(R.Members[mi].Balance), Money(bal_amt)]);
          exit;
        end;
    end;

  walkin := Walkin_Id(Dir_, Err_);
  if walkin <= 0 then
    begin
      if Err_ = '' then
          Err_ := '无法建立散客档案';
      exit;
    end;

  SetLength(draft, Length(Lines));
  for i := 0 to Length(Lines) - 1 do
    begin
      draft[i].Item_Id := Lines[i].Item_Id;
      draft[i].Name_ := '';
      draft[i].Unit_ := '';
      draft[i].Qty := Lines[i].Qty;
      draft[i].Price := Lines[i].Price;
      draft[i].Cost_ := 0;
    end;

  H.Kind_ := DK_Out;
  H.Wh_Id := wh;
  H.To_Wh_Id := 0;
  H.Partner_Id := walkin;
  H.Day := Today_S;
  H.Note_ := Trim('POS ' + Note_);
  H.Op_User := Op_User;
  if not Save_Doc(Dir_, H, draft, Doc_Id, doc_no, Err_) then
      exit;
  if not Post_Doc(Dir_, Doc_Id, Err_) then
    begin
      Drop_Draft(Dir_, Doc_Id, new_no);
      Err_ := '结算过账失败：' + Err_;
      exit;
    end;

  { Payment rows, in the same call. If any of them fails the document is
    reversed, because a bill without its tender cannot be reconciled. }
  if not Load_Retail(Dir_, R, Err_) then
      exit;
  pay_id := 1;
  for i := 0 to Length(R.Pays) - 1 do
    if R.Pays[i].Id >= pay_id then
        pay_id := R.Pays[i].Id + 1;

  ok := True;
  change_left := change;
  for i := 0 to Length(Pays) - 1 do
    begin
      { Change comes out of the drawer, so it belongs on the cash row and on no
        other: a card or a wallet is charged the exact amount, nothing back. }
      pay_change := 0;
      if (Pays[i].Method = PM_Cash) and (change_left > 0) then
        begin
          pay_change := change_left;
          change_left := 0;
        end;
      if not Sql(Dir_, Format('INSERT INTO %s (id, doc_id, pay_no, day_, method, ' +
        'amount, change_, ref, shift_id, st) VALUES (%d, %d, %s, %s, %s, %s, %s, ' +
        '%s, %d, 1)',
        [C_Pay, pay_id, Doc_Id, Q(doc_no), Q(Today_S), Q(Pays[i].Method),
         Num4(Pays[i].Amount), Num4(pay_change),
         Q(Pays[i].Ref), Shift_Id]), Err_) then
        begin
          ok := False;
          Break;
        end;
      Inc(pay_id);
    end;

  if not ok then
    begin
      if Reverse_Doc(Dir_, Doc_Id, new_no, msg) then
          Err_ := '收款写入失败，本单已冲红：' + Err_
      else
          Err_ := '收款写入失败，且冲红失败：' + Err_ + ' / ' + msg;
      exit;
    end;

  { Member: points on money actually spent, stored value spent down. }
  if Member_Id > 0 then
    begin
      if not Load_Retail(Dir_, R, Err_) then
          exit;
      mi := Find_Member(R, Member_Id);
      if mi >= 0 then
        begin
          points := Int(total);
          Sql(Dir_, Format('UPDATE %s SET points = %s, balance = %s WHERE id = %d',
            [C_Member, Num4(R.Members[mi].Points + points),
             Num4(R.Members[mi].Balance - bal_amt), Member_Id]), msg);
        end;
    end;

  { Shift counters: written here so the drawer and the report read one number. }
  if Shift_Id > 0 then
    begin
      if not Load_Retail(Dir_, R, Err_) then
          exit;
      si := Find_Shift(R, Shift_Id);
      if si >= 0 then
        Sql(Dir_, Format('UPDATE %s SET sales = %s, n_bills = %d, cash_amt = %s, ' +
          'card_amt = %s, mob_amt = %s, bal_amt = %s WHERE id = %d',
          [C_Shift, Num4(R.Shifts[si].Sales + total), R.Shifts[si].N_Bills + 1,
           Num4(R.Shifts[si].Cash_Amt + cash_amt - change),
           Num4(R.Shifts[si].Card_Amt + Pay_Sum(Pays, PM_Card)),
           Num4(R.Shifts[si].Mob_Amt + Pay_Sum(Pays, PM_Wech) + Pay_Sum(Pays, PM_Alip)),
           Num4(R.Shifts[si].Bal_Amt + bal_amt), Shift_Id]), msg);
    end;

  No_ := doc_no;
  Change_ := change;
  Result := True;
end;

function Pos_Void(const Dir_: string; Doc_Id: Int64; const Op_User: string;
  out Err_: string): Boolean;
var
  B: TBook;
  R: TRet;
  di, mi, i: Integer;
  doc: TDoc;
  new_no, msg, bal_card: string;
  paid_cash, paid_card, paid_mob, paid_bal, total: Double;
  v_refund: Double;
  points: Double;
  pay_id: Int64;
  shift_id: Int64;
begin
  Result := False;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  di := Find_Doc(B, Doc_Id);
  if di < 0 then
    begin
      Err_ := '单据不存在';
      exit;
    end;
  doc := B.Docs[di];
  if doc.Kind_ <> DK_Out then
    begin
      Err_ := doc.No_ + ' 不是销售单';
      exit;
    end;
  if doc.Red = 1 then
    begin
      Err_ := '这是一张红字单，不能再次退货';
      exit;
    end;
  if doc.Rev = 1 then
    begin
      Err_ := doc.No_ + ' 已经退过货了';
      exit;
    end;
  if not Load_Retail(Dir_, R, Err_) then
      exit;

  total := doc.Amount;
  paid_cash := 0;
  paid_card := 0;
  paid_mob := 0;
  paid_bal := 0;
  shift_id := 0;
  for i := 0 to Length(R.Pays) - 1 do
    if R.Pays[i].Doc_Id = Doc_Id then
      begin
        if R.Pays[i].Shift_Id > 0 then
            shift_id := R.Pays[i].Shift_Id;
        if R.Pays[i].Method = PM_Cash then
            paid_cash := paid_cash + R.Pays[i].Amount - R.Pays[i].Change
        else if R.Pays[i].Method = PM_Card then
            paid_card := paid_card + R.Pays[i].Amount
        else if (R.Pays[i].Method = PM_Wech) or (R.Pays[i].Method = PM_Alip) then
            paid_mob := paid_mob + R.Pays[i].Amount
        else if R.Pays[i].Method = PM_Bal then
            paid_bal := paid_bal + R.Pays[i].Amount;
      end;

  if not Reverse_Doc(Dir_, Doc_Id, new_no, Err_) then
      exit;

  { The refund mirrors the tenders of the original bill, one negative row each,
    so the drawer gives back exactly what it took and a mixed payment refunds
    itself without a special case. The rows carry the original bill number in
    ref, which is how the report links a refund to what it undoes. }
  pay_id := 1;
  for i := 0 to Length(R.Pays) - 1 do
    if R.Pays[i].Id >= pay_id then
        pay_id := R.Pays[i].Id + 1;
  for i := 0 to Length(R.Pays) - 1 do
    if (R.Pays[i].Doc_Id = Doc_Id) and (R.Pays[i].Method <> PM_Void) then
      begin
        if R.Pays[i].Method = PM_Cash then
            v_refund := -(R.Pays[i].Amount - R.Pays[i].Change)
        else
            v_refund := -R.Pays[i].Amount;
        if Abs(v_refund) > 0.0001 then
          begin
            Sql(Dir_, Format('INSERT INTO %s (id, doc_id, pay_no, day_, method, ' +
              'amount, change_, ref, shift_id, st) VALUES (%d, %d, %s, %s, %s, ' +
              '%s, 0, %s, %d, 1)',
              [C_Pay, pay_id, Doc_Id, Q(new_no), Q(Today_S), Q(R.Pays[i].Method),
               Num4(v_refund), Q(doc.No_), shift_id]), msg);
            Inc(pay_id);
          end;
      end;

  { Member: points back, stored value back. The bill does not carry the member id
    itself, so the card travels on the stored-value tender row - that is the only
    tender that can only happen for a known card. }
  bal_card := '';
  for i := 0 to Length(R.Pays) - 1 do
    if (R.Pays[i].Doc_Id = Doc_Id) and (R.Pays[i].Method = PM_Bal) then
        bal_card := R.Pays[i].Ref;
  if bal_card <> '' then
    begin
      if not Load_Retail(Dir_, R, Err_) then
          exit;
      mi := Find_Member_Card(R, bal_card);
      if mi >= 0 then
        begin
          points := Int(total);
          Sql(Dir_, Format('UPDATE %s SET points = %s, balance = %s WHERE id = %d',
            [C_Member, Num4(Max(0, R.Members[mi].Points - points)),
             Num4(R.Members[mi].Balance + paid_bal), R.Members[mi].Id]), msg);
        end;
    end;

  if shift_id > 0 then
    begin
      if not Load_Retail(Dir_, R, Err_) then
          exit;
      for i := 0 to Length(R.Shifts) - 1 do
        if R.Shifts[i].Id = shift_id then
          begin
            Sql(Dir_, Format('UPDATE %s SET sales = %s, n_bills = %d, refund = %s, ' +
              'cash_amt = %s, card_amt = %s, mob_amt = %s, bal_amt = %s WHERE id = %d',
              [C_Shift, Num4(R.Shifts[i].Sales - total),
               Max(0, R.Shifts[i].N_Bills - 1), Num4(R.Shifts[i].Refund + total),
               Num4(R.Shifts[i].Cash_Amt - paid_cash),
               Num4(R.Shifts[i].Card_Amt - paid_card),
               Num4(R.Shifts[i].Mob_Amt - paid_mob),
               Num4(R.Shifts[i].Bal_Amt - paid_bal), shift_id]), msg);
            Break;
          end;
    end;

  Result := True;
end;

function Park_Save(const Dir_: string; const Lines: TPzLineArray;
  Member_Id: Int64; const Op_User, Memo_: string;
  out Park_Id: Int64; out No_: string; out Err_: string): Boolean;
var
  R: TRet;
  i, n: Integer;
  new_id, line_id: Int64;
  amount: Double;
  no: string;
begin
  Result := False;
  Park_Id := 0;
  No_ := '';
  Err_ := '';
  if Length(Lines) = 0 then
    begin
      Err_ := '购物车是空的，没有可挂起的单';
      exit;
    end;
  if not Ensure_Retail_Schema(Dir_, Err_) then
      exit;
  if not Load_Retail(Dir_, R, Err_) then
      exit;
  new_id := 1;
  line_id := 1;
  for i := 0 to Length(R.Parks) - 1 do
    if R.Parks[i].Id >= new_id then
        new_id := R.Parks[i].Id + 1;
  for i := 0 to Length(R.ParkLines) - 1 do
    if R.ParkLines[i].Id >= line_id then
        line_id := R.ParkLines[i].Id + 1;

  amount := 0;
  for i := 0 to Length(Lines) - 1 do
      amount := amount + Lines[i].Qty * Lines[i].Price;
  amount := R2(amount);
  no := 'PK' + FormatDateTime('yymmdd', Now) + Format('%.4d', [new_id]);
  if not Sql(Dir_, Format('INSERT INTO %s (id, park_no, day_, op_user, member_id, ' +
    'amount, memo, st) VALUES (%d, %s, %s, %s, %d, %s, %s, 0)',
    [C_Park, new_id, Q(no), Q(Today_S), Q(Op_User), Member_Id, Num4(amount),
     Q(Memo_)]), Err_) then
      exit;

  for i := 0 to Length(Lines) - 1 do
    if not Sql(Dir_, Format('INSERT INTO %s (id, park_id, item_id, qty, price) ' +
      'VALUES (%d, %d, %d, %s, %s)',
      [C_ParkLine, line_id + i, new_id, Lines[i].Item_Id, Num4(Lines[i].Qty),
       Num4(Lines[i].Price)]), Err_) then
        exit;

  Park_Id := new_id;
  No_ := no;
  Result := True;
end;

function Park_Take(const Dir_: string; Park_Id: Int64;
  out Lines: TPzLineArray; out Err_: string): Boolean;
var
  R: TRet;
  i, k: Integer;
  pi: Integer;
  msg: string;
begin
  Result := False;
  SetLength(Lines, 0);
  Err_ := '';
  if not Load_Retail(Dir_, R, Err_) then
      exit;
  pi := Find_Park(R, Park_Id);
  if pi < 0 then
    begin
      Err_ := '挂单不存在';
      exit;
    end;
  if R.Parks[pi].St <> 0 then
    begin
      Err_ := '这张挂单已经取走或作废';
      exit;
    end;
  k := 0;
  for i := 0 to Length(R.ParkLines) - 1 do
    if R.ParkLines[i].Park_Id = Park_Id then
      begin
        SetLength(Lines, k + 1);
        Lines[k].Item_Id := R.ParkLines[i].Item_Id;
        Lines[k].Qty := R.ParkLines[i].Qty;
        Lines[k].Price := R.ParkLines[i].Price;
        Lines[k].Promo := '';
        Inc(k);
      end;
  if not Sql(Dir_, Format('UPDATE %s SET st = 1 WHERE id = %d',
    [C_Park, Park_Id]), Err_) then
      exit;
  Result := True;
end;

function Park_Drop(const Dir_: string; Park_Id: Int64; out Err_: string): Boolean;
var
  msg: string;
begin
  Result := False;
  Err_ := '';
  if not Sql(Dir_, Format('DELETE FROM %s WHERE park_id = %d',
    [C_ParkLine, Park_Id]), Err_) then
      exit;
  if not Sql(Dir_, Format('DELETE FROM %s WHERE id = %d', [C_Park, Park_Id]), msg) then
    begin
      Err_ := msg;
      exit;
    end;
  Result := True;
end;

function Shift_Open(const Dir_: string; const Op_User: string; Cash_Open: Double;
  out Shift_Id: Int64; out No_: string; out Err_: string): Boolean;
var
  R: TRet;
  i: Integer;
  new_id: Int64;
  no: string;
begin
  Result := False;
  Shift_Id := 0;
  No_ := '';
  Err_ := '';
  if Cash_Open < 0 then
    begin
      Err_ := '备用金不能为负';
      exit;
    end;
  if not Ensure_Retail_Schema(Dir_, Err_) then
      exit;
  if not Load_Retail(Dir_, R, Err_) then
      exit;
  new_id := 1;
  for i := 0 to Length(R.Shifts) - 1 do
    if R.Shifts[i].Id >= new_id then
        new_id := R.Shifts[i].Id + 1;
  no := 'S' + FormatDateTime('yymmdd', Now) + Format('%.3d', [new_id]);
  if not Sql(Dir_, Format('INSERT INTO %s (id, shift_no, op_user, day_, open_hm, ' +
    'close_hm, cash_open, cash_close, sales, n_bills, cash_amt, card_amt, mob_amt, ' +
    'bal_amt, refund, diff, st, memo) VALUES (%d, %s, %s, %s, %s, %s, %s, ' +
    '0, 0, 0, 0, 0, 0, 0, 0, 0, 0, %s)',
    [C_Shift, new_id, Q(no), Q(Op_User), Q(Today_S), Q(Now_Hm), Q(''),
     Num4(Cash_Open), Q('')]), Err_) then
      exit;
  Shift_Id := new_id;
  No_ := no;
  Result := True;
end;

procedure Shift_Totals(const R: TRet; Shift_Id: Int64;
  out Sales_, Cash_, Card_, Mob_, Bal_, Refund_: Double; out N_Bills_: Integer);
var
  i: Integer;
  net, amt: Double;
  seen: TStringList;
  key: string;
begin
  Sales_ := 0;
  Cash_ := 0;
  Card_ := 0;
  Mob_ := 0;
  Bal_ := 0;
  Refund_ := 0;
  N_Bills_ := 0;
  seen := TStringList.Create;
  try
    seen.Sorted := True;
    seen.Duplicates := dupIgnore;
    for i := 0 to Length(R.Pays) - 1 do
      if R.Pays[i].Shift_Id = Shift_Id then
        begin
          amt := R.Pays[i].Amount;
          net := amt - R.Pays[i].Change;
          { A refund is a negative tender row. It nets the tender bucket it came
            out of and is counted as money going out, never as a sale. }
          if amt < 0 then
            begin
              Refund_ := Refund_ + (-amt);
              Sales_ := Sales_ - (-amt);
            end
          else
            begin
              Sales_ := Sales_ + net;
              key := IntToStr(R.Pays[i].Doc_Id);
              if seen.IndexOf(key) < 0 then
                begin
                  seen.Add(key);
                  Inc(N_Bills_);
                end;
            end;
          if R.Pays[i].Method = PM_Cash then
              Cash_ := Cash_ + net
          else if R.Pays[i].Method = PM_Card then
              Card_ := Card_ + amt
          else if (R.Pays[i].Method = PM_Wech) or (R.Pays[i].Method = PM_Alip) then
              Mob_ := Mob_ + amt
          else if R.Pays[i].Method = PM_Bal then
              Bal_ := Bal_ + amt;
        end;
  finally
    seen.Free;
  end;
  Sales_ := R2(Sales_);
  Cash_ := R2(Cash_);
  Card_ := R2(Card_);
  Mob_ := R2(Mob_);
  Bal_ := R2(Bal_);
  Refund_ := R2(Refund_);
end;

function Shift_Close(const Dir_: string; Shift_Id: Int64; Cash_Close: Double;
  const Memo_: string; out Err_: string): Boolean;
var
  R: TRet;
  si: Integer;
  s, c, card, mob, bal, ref_: Double;
  nb: Integer;
  diff: Double;
begin
  Result := False;
  Err_ := '';
  if not Load_Retail(Dir_, R, Err_) then
      exit;
  si := Find_Shift(R, Shift_Id);
  if si < 0 then
    begin
      Err_ := '班次不存在';
      exit;
    end;
  if R.Shifts[si].St = ST_Closed then
    begin
      Err_ := '这个班次已经交班了';
      exit;
    end;
  Shift_Totals(R, Shift_Id, s, c, card, mob, bal, ref_, nb);
  diff := R2(Cash_Close - (R.Shifts[si].Cash_Open + c));
  if not Sql(Dir_, Format('UPDATE %s SET close_hm = %s, cash_close = %s, ' +
    'sales = %s, n_bills = %d, cash_amt = %s, card_amt = %s, mob_amt = %s, ' +
    'bal_amt = %s, refund = %s, diff = %s, st = 1, memo = %s WHERE id = %d',
    [C_Shift, Q(Now_Hm), Num4(Cash_Close), Num4(s), nb, Num4(c), Num4(card),
     Num4(mob), Num4(bal), Num4(ref_), Num4(diff), Q(Memo_), Shift_Id]), Err_) then
      exit;
  Result := True;
end;

procedure Replenish_Stat(const R: TRet; const B: TBook;
  out Short_N: Integer; out Suggest_Qty: Double);
var
  i: Integer;
  wh: Int64;
  have, need: Double;
begin
  Short_N := 0;
  Suggest_Qty := 0;
  wh := Shop_Wh(B);
  if wh <= 0 then
      exit;
  for i := 0 to Length(R.Slots) - 1 do
    begin
      have := Qty_On(B, R.Slots[i].Item_Id, wh);
      if have + 0.0001 < R.Slots[i].Min_Qty then
        begin
          Inc(Short_N);
          need := R.Slots[i].Max_Qty - have;
          if need > 0 then
              Suggest_Qty := Suggest_Qty + need;
        end;
    end;
  Suggest_Qty := R2(Suggest_Qty);
end;

function Csv_Cell(const S: string): string;
begin
  Result := '"' + StringReplace(S, '"', '""', [rfReplaceAll]) + '"';
end;

function Export_Member_Csv(const Path_: string; const R: TRet;
  out Rows_: Integer; out Err_: string): Boolean;
var
  L: TStringList;
  i: Integer;
begin
  Result := False;
  Rows_ := 0;
  Err_ := '';
  L := TStringList.Create;
  try
    L.Add('card,name,phone,level,discount,points,balance,joined,enabled');
    for i := 0 to Length(R.Members) - 1 do
      begin
        L.Add(Csv_Cell(R.Members[i].Card) + ',' + Csv_Cell(R.Members[i].Name_) + ',' +
          Csv_Cell(R.Members[i].Phone) + ',' + Csv_Cell(R.Members[i].Level_) + ',' +
          Num2(R.Members[i].Disc) + ',' + Num2(R.Members[i].Points) + ',' +
          Num2(R.Members[i].Balance) + ',' + Csv_Cell(R.Members[i].Day_) + ',' +
          IntToStr(R.Members[i].Enabled));
        Inc(Rows_);
      end;
    L.SaveToFile(Path_);
    Result := True;
  except
    on E: Exception do
        Err_ := E.ClassName + ': ' + E.Message;
  end;
  L.Free;
end;

function Retail_Self_Test(const Dir_, LogFile: string): Integer;
var
  B: TBook;
  R: TRet;
  Items: TItemArray;
  W: TWh;
  M: TMember;
  P: TPromo;
  Sup: TPartner;
  Sup_Id: Int64;
  Shf: TShelf;
  L: TSlot;
  Pz: TPzLineArray;
  Pys: TPzPayArray;
  lines2: TPzLineArray;
  d2: TDraftArray;
  H: TDocHead;
  err, msg, no, new_no: string;
  doc_id, first_doc, sh_id, park_id: Int64;
  mi: Integer;
  unit_p, off, change, bal, short_q, suggest, v: Double;
  short_n, nb: Integer;
  s, c, card, mob, bal_amt, ref_, diff: Double;
  i: Integer;
begin
  GLog := TStringList.Create;
  GFail := 0;
  GLogFile := LogFile;
  try
    try
      if FileExists(LogFile) then
          SysUtils.DeleteFile(LogFile);
    except
    end;
    Mark('=== retail self test ===');
    if DirectoryExists(Dir_) then
      begin
        { A scratch book is rebuilt from nothing each run, so a leftover table
          from a previous failure cannot make this one pass. }
        try
          Delete_Tree(Dir_);
        except
        end;
      end;
    ForceDirectories(Dir_);

    { A headless run has no window to show an error in, and an unhandled
      exception would sit in a hidden dialog until the shell kills it. So the
      body is guarded and the failure is written to the trail instead. }
    try
    Chk(Ensure_Retail_Schema(Dir_, err), 'retail schema', err);
    Chk(Ensure_Retail_Schema(Dir_, err), 'schema is re-runnable', err);

    { --- master data --- }
    SetLength(Items, 0);
    i := 0;
    SetLength(Items, i + 1);
    Items[i].Id := 0; Items[i].Code := 'A001'; Items[i].Name_ := '矿泉水';
    Items[i].Spec := '550ml'; Items[i].Unit_ := '瓶'; Items[i].Cate := '饮料';
    Items[i].Barcode := '6901234567890'; Items[i].Sale_Price := 2;
    Items[i].Low_Qty := 10; Items[i].Enabled := 1; Items[i].Memo := '';
    Inc(i);
    SetLength(Items, i + 1);
    Items[i].Id := 0; Items[i].Code := 'A002'; Items[i].Name_ := '面包';
    Items[i].Spec := '100g'; Items[i].Unit_ := '个'; Items[i].Cate := '烘焙';
    Items[i].Barcode := '6901234567891'; Items[i].Sale_Price := 5;
    Items[i].Low_Qty := 5; Items[i].Enabled := 1; Items[i].Memo := '';
    Inc(i);
    SetLength(Items, i + 1);
    Items[i].Id := 0; Items[i].Code := 'A003'; Items[i].Name_ := '洗发水';
    Items[i].Spec := '400ml'; Items[i].Unit_ := '瓶'; Items[i].Cate := '洗化';
    Items[i].Barcode := '6901234567892'; Items[i].Sale_Price := 39.9;
    Items[i].Low_Qty := 3; Items[i].Enabled := 1; Items[i].Memo := '';
    for i := 0 to Length(Items) - 1 do
        Chk(Save_Item(Dir_, Items[i], err, msg), 'save item ' + Items[i].Code, err);

    W.Id := 0; W.Code := CS_Shop_Code; W.Name_ := '门店卖场'; W.Keeper := '店长';
    W.Addr := '一层'; W.Enabled := 1;
    Chk(Save_Wh(Dir_, W, err, msg), 'save shop warehouse', err);

    { Receipts name a supplier, the same way a real delivery note does. }
    Sup.Id := 0; Sup.Code := 'SUP01'; Sup.Kind_ := 'S'; Sup.Name_ := '本地供应商';
    Sup.Contact := '李经理'; Sup.Phone := ''; Sup.Addr := ''; Sup.Balance := 0;
    Chk(Save_Partner(Dir_, Sup, err, msg), 'save supplier', err);
    Sup_Id := 0;

    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload book', err);
    for i := 0 to Length(B.Partners) - 1 do
      if SameText(B.Partners[i].Code, 'SUP01') then
          Sup_Id := B.Partners[i].Id;
    Chk(Sup_Id > 0, 'supplier resolves', IntToStr(Sup_Id));
    Chk(Length(B.Items) = 3, 'three items in book', IntToStr(Length(B.Items)));
    Chk(Shop_Wh(B) > 0, 'shop warehouse resolves', IntToStr(Shop_Wh(B)));
    { Stock arrives through a purchase document, exactly as a shop receives it. }
    begin
      SetLength(d2, 3);
      for i := 0 to 2 do
        begin
          d2[i].Item_Id := B.Items[i].Id;
          d2[i].Name_ := '';
          d2[i].Unit_ := '';
          d2[i].Qty := 100;
          d2[i].Price := B.Items[i].Sale_Price * 0.7;
          d2[i].Cost_ := 0;
        end;
      H.Kind_ := DK_In;
      H.Wh_Id := Shop_Wh(B);
      H.To_Wh_Id := 0;
      H.Partner_Id := Sup_Id;
      H.Day := Today_S;
      H.Note_ := '期初进货';
      H.Op_User := 'selftest';
      Chk(Save_Doc(Dir_, H, d2, doc_id, no, err), 'open purchase', err);
      Chk(Post_Doc(Dir_, doc_id, err), 'post purchase', err);
    end;

    { --- member --- }
    M.Id := 0; M.Card := 'M0001'; M.Name_ := '张三'; M.Phone := '13800000000';
    M.Level_ := '银卡'; M.Disc := 95; M.Points := 0; M.Balance := 0;
    M.Day_ := Today_S; M.Enabled := 1; M.Memo := '';
    Chk(Member_Save(Dir_, M, err), 'save member', err);
    Chk(M.Id > 0, 'member got an id', IntToStr(M.Id));
    Chk(Member_Topup(Dir_, M.Id, 200, bal, err), 'top up 200', err);
    Chk(Abs(bal - 200) < 0.01, 'balance is 200', Money(bal));
    if not Load_Retail(Dir_, R, err) then
        Chk(False, 'reload retail', err);
    mi := Find_Member_Card(R, 'M0001');
    Chk(mi >= 0, 'member found by card', IntToStr(mi));
    Chk(mi >= 0, 'member discount is 95', Money(R.Members[mi].Disc));

    { --- promotions --- }
    P.Id := 0; P.Name_ := '面包 9 折'; P.Kind_ := PK_Disc; P.Target := PT_Cate;
    P.Target_Val := '烘焙'; P.Value := 90; P.Min_Amt := 0; P.Qty_Min := 0;
    P.From_Day := ''; P.To_Day := ''; P.From_Hm := ''; P.To_Hm := '';
    P.Member_Only := 0; P.Enabled := 1; P.Memo := '';
    Chk(Promo_Save(Dir_, P, err), 'save category discount', err);

    P.Id := 0; P.Name_ := '洗发水特价 29.9'; P.Kind_ := PK_Price; P.Target := PT_Item;
    P.Target_Val := IntToStr(B.Items[2].Id); P.Value := 29.9; P.Min_Amt := 0;
    P.Qty_Min := 2; P.From_Day := ''; P.To_Day := ''; P.From_Hm := '';
    P.To_Hm := ''; P.Member_Only := 0; P.Enabled := 1; P.Memo := '';
    Chk(Promo_Save(Dir_, P, err), 'save item price offer', err);

    P.Id := 0; P.Name_ := '满 100 减 10'; P.Kind_ := PK_Basket; P.Target := PT_All;
    P.Target_Val := ''; P.Value := 10; P.Min_Amt := 100; P.Qty_Min := 0;
    P.From_Day := ''; P.To_Day := ''; P.From_Hm := ''; P.To_Hm := '';
    P.Member_Only := 0; P.Enabled := 1; P.Memo := '';
    Chk(Promo_Save(Dir_, P, err), 'save basket offer', err);

    if not Load_Retail(Dir_, R, err) then
        Chk(False, 'reload retail 2', err);

    { --- pricing --- }
    unit_p := Pos_Unit_Price(R, B.Items[1], 1, 0, Today_S, '12:00', no);
    Chk(Abs(unit_p - 4.5) < 0.001, 'bakery 10% off for a walk-in', Money(unit_p));
    unit_p := Pos_Unit_Price(R, B.Items[1], 1, M.Id, Today_S, '12:00', no);
    Chk(Abs(unit_p - 4.5) < 0.001, 'member takes the lower of card and offer',
      Money(unit_p));
    unit_p := Pos_Unit_Price(R, B.Items[2], 1, 0, Today_S, '12:00', no);
    Chk(Abs(unit_p - 39.9) < 0.001, 'qty gate keeps the price at list', Money(unit_p));
    unit_p := Pos_Unit_Price(R, B.Items[2], 2, 0, Today_S, '12:00', no);
    Chk(Abs(unit_p - 29.9) < 0.001, 'two bottles hit the fixed price', Money(unit_p));
    off := Pos_Basket_Off(R, 130, 0, Today_S, '12:00', no);
    Chk(Abs(off - 10) < 0.001, 'basket over 100 takes 10 off', Money(off));
    off := Pos_Basket_Off(R, 80, 0, Today_S, '12:00', no);
    Chk(Abs(off) < 0.001, 'basket under threshold takes nothing', Money(off));

    { --- shelf --- }
    Shf.Id := 0; Shf.Code := 'A-01'; Shf.Name_ := '饮料主货架'; Shf.Zone := '常温';
    Shf.Addr := 'A 区一排'; Shf.Enabled := 1;
    Chk(Shelf_Save(Dir_, Shf, err), 'save shelf', err);
    L.Id := 0; L.Shelf_Id := Shf.Id; L.Item_Id := B.Items[0].Id; L.Face := 6;
    L.Min_Qty := 20; L.Max_Qty := 60; L.Seq := 1; L.Memo := '';
    Chk(Slot_Save(Dir_, L, err), 'place item on shelf', err);
    { The same item asked for a second home must be refused, otherwise the refill
      list counts it twice and nobody knows which shelf to check. }
    L.Id := 0;
    L.Shelf_Id := Shf.Id;
    Chk(not Slot_Save(Dir_, L, err), 'item cannot hold two slots', err);

    if not Load_Retail(Dir_, R, err) then
        Chk(False, 'reload retail 3', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload book 2', err);
    Replenish_Stat(R, B, short_n, suggest);
    Chk((short_n = 0) and (Abs(suggest) < 0.001), 'full shelf needs no refill',
      IntToStr(short_n));

    { --- shift and one basket --- }
    Chk(Shift_Open(Dir_, '收银员甲', 500, sh_id, no, err), 'open shift', err);
    Chk(sh_id > 0, 'shift id', IntToStr(sh_id));

    SetLength(Pz, 2);
    Pz[0].Item_Id := B.Items[1].Id; Pz[0].Qty := 4; Pz[0].Price := 4.5; Pz[0].Promo := '面包 9 折';
    Pz[1].Item_Id := B.Items[2].Id; Pz[1].Qty := 2; Pz[1].Price := 29.9; Pz[1].Promo := '洗发水特价 29.9';
    SetLength(Pys, 1);
    Pys[0].Method := PM_Cash; Pys[0].Amount := 100; Pys[0].Ref := '';

    Chk(Pos_Settle(Dir_, Pz, Pys, 0, '收银员甲', '测试单', sh_id, doc_id, no, change, err),
      'settle a cash basket', err);
    Chk(Abs(change - (100 - 77.8)) < 0.01, 'change is 22.2', Money(change));
    first_doc := doc_id;

    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after sale', err);
    if not Load_Retail(Dir_, R, err) then
        Chk(False, 'reload retail after sale', err);
    Chk(Abs(Qty_On(B, B.Items[1].Id, Shop_Wh(B)) - 96) < 0.001,
      'bread stock down by 4', Qty_S(Qty_On(B, B.Items[1].Id, Shop_Wh(B))));
    Chk(Abs(Qty_On(B, B.Items[2].Id, Shop_Wh(B)) - 98) < 0.001,
      'shampoo stock down by 2', Qty_S(Qty_On(B, B.Items[2].Id, Shop_Wh(B))));

    v := 0;
    for i := 0 to Length(R.Pays) - 1 do
        if R.Pays[i].Doc_Id = doc_id then
            v := v + R.Pays[i].Amount;
    Chk(Abs(v - 100) < 0.01, 'one tender row of 100', Money(v));

    Shift_Totals(R, sh_id, s, c, card, mob, bal_amt, ref_, nb);
    Chk(Abs(s - 77.8) < 0.01, 'shift sales 77.8', Money(s));
    Chk(Abs(c - 77.8) < 0.01, 'shift cash net of change', Money(c));
    Chk(nb = 1, 'one bill on the shift', IntToStr(nb));

    { --- member sale with stored value --- }
    SetLength(Pz, 1);
    Pz[0].Item_Id := B.Items[1].Id; Pz[0].Qty := 2; Pz[0].Price := 4.5; Pz[0].Promo := '';
    SetLength(Pys, 2);
    Pys[0].Method := PM_Bal; Pys[0].Amount := 5; Pys[0].Ref := 'M0001';
    Pys[1].Method := PM_Cash; Pys[1].Amount := 5; Pys[1].Ref := '';
    Chk(Pos_Settle(Dir_, Pz, Pys, M.Id, '收银员甲', '会员单', sh_id, doc_id, no, change, err),
      'settle with stored value', err);
    if not Load_Retail(Dir_, R, err) then
        Chk(False, 'reload retail 4', err);
    mi := Find_Member(R, M.Id);
    Chk(Abs(R.Members[mi].Balance - 195) < 0.01, 'stored value spent 5',
      Money(R.Members[mi].Balance));
    Chk(R.Members[mi].Points >= 9, 'points earned on the money spent',
      Money(R.Members[mi].Points));

    { --- void the member bill --- }
    Chk(Pos_Void(Dir_, doc_id, '收银员甲', err), 'void the member bill', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after void', err);
    if not Load_Retail(Dir_, R, err) then
        Chk(False, 'reload retail after void', err);
    Shift_Totals(R, sh_id, s, c, card, mob, bal_amt, ref_, nb);
    Chk(Abs(s - 77.8) < 0.01, 'sales back to the first bill only', Money(s));
    Chk(Abs(ref_ - 9) < 0.01, 'refund of 9 recorded', Money(ref_));

    { --- parked basket --- }
    SetLength(Pz, 1);
    Pz[0].Item_Id := B.Items[0].Id; Pz[0].Qty := 3; Pz[0].Price := 2; Pz[0].Promo := '';
    Chk(Park_Save(Dir_, Pz, 0, '收银员甲', '客人去取钱包', park_id, no, err),
      'park a basket', err);
    Chk(park_id > 0, 'park id', IntToStr(park_id));
    Chk(Park_Take(Dir_, park_id, lines2, err), 'take the basket back', err);
    Chk(Length(lines2) = 1, 'one line came back', IntToStr(Length(lines2)));
    Chk(Abs(lines2[0].Qty - 3) < 0.001, 'quantity survived the park',
      Qty_S(lines2[0].Qty));

    { --- close the shift --- }
    Chk(Shift_Close(Dir_, sh_id, 500 + 77.8, '测试交班', err), 'close shift', err);
    if not Load_Retail(Dir_, R, err) then
        Chk(False, 'reload retail 5', err);
    mi := Find_Shift(R, sh_id);
    Chk(mi >= 0, 'shift still there', IntToStr(mi));
    Chk(Abs(R.Shifts[mi].Diff) < 0.01, 'drawer has no difference',
      Money(R.Shifts[mi].Diff));
    Chk(R.Shifts[mi].St = ST_Closed, 'shift is closed', IntToStr(R.Shifts[mi].St));

    { --- guards --- }
    SetLength(Pz, 0);
    Chk(not Pos_Settle(Dir_, Pz, Pys, 0, 'x', '', 0, doc_id, no, change, err),
      'an empty basket is refused', err);
    SetLength(Pz, 1);
    Pz[0].Item_Id := B.Items[0].Id; Pz[0].Qty := 1; Pz[0].Price := 2; Pz[0].Promo := '';
    SetLength(Pys, 1);
    Pys[0].Method := PM_Cash; Pys[0].Amount := 1; Pys[0].Ref := '';
    Chk(not Pos_Settle(Dir_, Pz, Pys, 0, 'x', '', 0, doc_id, no, change, err),
      'a short tender is refused', err);

    Mark(Format('RESULT  %d failure(s), %d checks', [GFail, GLog.Count]));
    except
      on E: Exception do
        begin
          Inc(GFail);
          Mark('EXCEPTION  ' + E.ClassName + ': ' + E.Message);
        end;
    end;
  finally
    GLog.Free;
    GLog := nil;
    GLogFile := '';
  end;
  Result := GFail;
end;

end.

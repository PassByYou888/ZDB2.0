unit _1288_Pos;

{ 收银台. The counter, and the only window a cashier ever needs.

  Left is the basket, right is the money. A line is added by scanning a barcode
  or typing an item code and pressing Enter; the price shown is already the
  price this customer pays - an offer, the member level, or the list price,
  whichever is lowest, decided by the engine and named on the line.

  Settling does not move stock itself: it hands the basket to the stock engine
  as one CK document and writes the tender rows beside it. If a tender cannot be
  written the document is reversed, so a bill without its payment cannot exist.
  A refund is the same path backwards - a red CK plus mirrored negative tenders -
  which is why the drawer can always be proved against the report.

  The counter refuses three things rather than guessing: a basket the shelf
  cannot cover, a tender short of the amount due, and change paid out of
  anything but the cash drawer.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1288_Pos.lfm. The Z.Busy gate around the settle is gone (that
  unit's TProc does not compile on FPC); the strip at the bottom names the step.
  System.IOUtils and TEncoding are replaced by Core and Kit helpers, and the
  self test still drives the real window instead of calling the engine directly. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math, DateUtils, StrUtils,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids, ComCtrls,
  LCLType, LCLIntf,
  Z.PascalStrings, Z.UnicodeMixedLib,
  ZDB2Demo.Kit,
  _1288_Core, _1288_Pos_Core, _1288_Ui;

type
  TPos_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblScan: TLabel;
    edScan: TEdit;
    lblQty: TLabel;
    edQty: TEdit;
    btnAdd: TButton;
    lblHint: TLabel;
    pnlStatus: TPanel;
    lblStatus: TLabel;
    pnlBody: TPanel;
    pnlRight: TPanel;
    pnlLeft: TPanel;
    lblCardCap: TLabel;
    edCard: TEdit;
    btnWalkin: TButton;
    lblMember: TLabel;
    lblPayCap: TLabel;
    lblPay: TLabel;
    lblSub: TLabel;
    lblOff: TLabel;
    lblTenderCap: TLabel;
    cbMethod: TComboBox;
    lblAmtCap: TLabel;
    edAmount: TEdit;
    btnAddPay: TButton;
    sgPays: TStringGrid;
    lblChangeCap: TLabel;
    lblChange: TLabel;
    btnPay: TButton;
    btnQuick: TButton;
    btnPark: TButton;
    btnVoid: TButton;
    edVoidNo: TEdit;
    memoReceipt: TMemo;
    lblShift: TLabel;
    lblFloatCap: TLabel;
    edFloat: TEdit;
    btnOpenShift: TButton;
    lblCashCap: TLabel;
    edCash: TEdit;
    btnCloseShift: TButton;
    pnlCartTop: TPanel;
    btnPlus: TButton;
    btnMinus: TButton;
    edSetQty: TEdit;
    btnSetQty: TButton;
    btnDelRow: TButton;
    btnClear: TButton;
    pnlParked: TPanel;
    lblParkCap: TLabel;
    sgParks: TStringGrid;
    btnTake: TButton;
    btnDropPark: TButton;
    pnlCart: TPanel;
    sgCart: TStringGrid;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure edScanKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure edCardKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure edAmountKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure btnAddClick(Sender: TObject);
    procedure btnPlusClick(Sender: TObject);
    procedure btnMinusClick(Sender: TObject);
    procedure btnSetQtyClick(Sender: TObject);
    procedure btnDelRowClick(Sender: TObject);
    procedure btnClearClick(Sender: TObject);
    procedure btnWalkinClick(Sender: TObject);
    procedure btnAddPayClick(Sender: TObject);
    procedure btnPayClick(Sender: TObject);
    procedure btnQuickClick(Sender: TObject);
    procedure btnParkClick(Sender: TObject);
    procedure btnTakeClick(Sender: TObject);
    procedure btnDropParkClick(Sender: TObject);
    procedure btnVoidClick(Sender: TObject);
    procedure btnOpenShiftClick(Sender: TObject);
    procedure btnCloseShiftClick(Sender: TObject);
    procedure sgCartSelectCell(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
  private
    FDir: string;
    FShift_Id: Int64;
    FMember_Id: Int64;
    FCart: TPzLineArray;
    FNames: array of string;
    FCodes: array of string;
    FPromos: array of string;
    FParkIds: array of Int64;
    FRow: Integer;
    procedure Say(const S: string; Warn: Boolean = False);
    procedure Load_Cart_To_Grid;
    procedure Recalc;
    procedure Clear_Cart;
    procedure Add_Line(Item_Id: Int64; Qty: Double);
    procedure Lookup_Member(const Card: string);
    procedure Clear_Member;
    procedure Refresh_Parks;
    procedure Refresh_Shift;
    function Sub_Total: Double;
    function Payable: Double;
    function Tender_Total: Double;
    function Build_Receipt(const Doc_No: string; Sub_, Off_, Paid_, Change_: Double;
      const MemoNote: string): string;
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Pos(const Dir_: string);

{ Drives the counter the way a cashier does - open a shift, scan, attach a card,
  take the money, refund it, park a basket and hand the drawer over - and writes
  one PASS/FAIL line per claim. Nothing here calls the engine directly, so a
  window that is wired wrong fails even when the engine is right. }
function Pos_Ui_Test(const Dir_, LogFile: string): Integer;

implementation

{$R *.lfm}

procedure Show_Pos(const Dir_: string);
var
  F: TPos_Form;
begin
  F := TPos_Form.Create(Application);
  F.Dir_ := Dir_;
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TPos_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TPos_Form.FormCreate(Sender: TObject);
begin
  sgCart.Cells[0, 0] := '序号';
  sgCart.Cells[1, 0] := '商品';
  sgCart.Cells[2, 0] := '条码';
  sgCart.Cells[3, 0] := '数量';
  sgCart.Cells[4, 0] := '单价';
  sgCart.Cells[5, 0] := '金额';

  sgPays.Cells[0, 0] := '方式';
  sgPays.Cells[1, 0] := '金额';
  sgPays.Cells[2, 0] := '找零';

  sgParks.Cells[0, 0] := '挂单号';
  sgParks.Cells[1, 0] := '金额';
  sgParks.Cells[2, 0] := '操作员';

  cbMethod.Items.Clear;
  cbMethod.Items.Add('现金');
  cbMethod.Items.Add('银行卡');
  cbMethod.Items.Add('微信');
  cbMethod.Items.Add('支付宝');
  cbMethod.Items.Add('储值卡');
  cbMethod.Items.Add('券');
  cbMethod.ItemIndex := 0;

  { Kept on the form so F9 and Enter work wherever the cursor happens to be. }
  KeyPreview := True;
  Fit_Forms_On_Resize(Self);
end;

procedure TPos_Form.FormShow(Sender: TObject);
begin
  Clear_Cart;
  Clear_Member;
  Refresh_Shift;
  Refresh_Parks;
  Recalc;
  edScan.SetFocus;
  Say('扫条码或输编码后回车；会员先刷会员卡；F9 结算。');
end;

procedure TPos_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

{ --- basket ------------------------------------------------------------- }

function TPos_Form.Sub_Total: Double;
var
  i: Integer;
  v: Double;
begin
  v := 0;
  for i := 0 to Length(FCart) - 1 do
      v := v + FCart[i].Qty * FCart[i].Price;
  Result := R2(v);
end;

function TPos_Form.Payable: Double;
var
  R: TRet;
  err, nm: string;
  off: Double;
begin
  off := 0;
  if Load_Retail(FDir, R, err) then
      off := Pos_Basket_Off(R, Sub_Total, FMember_Id, Today_S,
        FormatDateTime('hh:nn', Now), nm);
  Result := R2(Sub_Total - off);
end;

function TPos_Form.Tender_Total: Double;
var
  i: Integer;
  v: Double;
begin
  v := 0;
  for i := 1 to sgPays.RowCount - 1 do
      v := v + StrToFloatDef(sgPays.Cells[1, i], 0);
  Result := R2(v);
end;

procedure TPos_Form.Add_Line(Item_Id: Int64; Qty: Double);
var
  B: TBook;
  R: TRet;
  err, nm: string;
  i, k: Integer;
  p: Double;
begin
  if Qty <= 0 then
      Qty := 1;
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  i := Find_Item(B, Item_Id);
  if i < 0 then
    begin
      Say('商品不存在', True);
      exit;
    end;
  if not Load_Retail(FDir, R, err) then
    begin
      Say('零售数据打开失败：' + err, True);
      exit;
    end;

  { Already in the basket: the same line gains quantity, which keeps the receipt
    readable and the offer's quantity gate honest. }
  k := -1;
  for i := 0 to Length(FCart) - 1 do
    if FCart[i].Item_Id = Item_Id then
      begin
        k := i;
        Break;
      end;
  if k >= 0 then
    begin
      FCart[k].Qty := FCart[k].Qty + Qty;
      i := Find_Item(B, Item_Id);
      p := Pos_Unit_Price(R, B.Items[i], FCart[k].Qty, FMember_Id, Today_S,
        FormatDateTime('hh:nn', Now), nm);
      FCart[k].Price := p;
      FCart[k].Promo := nm;
    end
  else
    begin
      SetLength(FCart, Length(FCart) + 1);
      k := High(FCart);
      SetLength(FNames, Length(FCart));
      SetLength(FCodes, Length(FCart));
      SetLength(FPromos, Length(FCart));
      FCart[k].Item_Id := Item_Id;
      FCart[k].Qty := Qty;
      i := Find_Item(B, Item_Id);
      p := Pos_Unit_Price(R, B.Items[i], Qty, FMember_Id, Today_S,
        FormatDateTime('hh:nn', Now), nm);
      FCart[k].Price := p;
      FCart[k].Promo := nm;
      FNames[k] := B.Items[i].Name_;
      FCodes[k] := B.Items[i].Barcode;
      if FCodes[k] = '' then
          FCodes[k] := B.Items[i].Code;
    end;
  Load_Cart_To_Grid;
  Recalc;
end;

procedure TPos_Form.Load_Cart_To_Grid;
var
  i: Integer;
begin
  Grid_Rows(sgCart, Length(FCart));
  for i := 0 to Length(FCart) - 1 do
    begin
      sgCart.Cells[0, i + 1] := IntToStr(i + 1);
      sgCart.Cells[1, i + 1] := FNames[i];
      sgCart.Cells[2, i + 1] := FCodes[i];
      sgCart.Cells[3, i + 1] := Qty_S(FCart[i].Qty);
      sgCart.Cells[4, i + 1] := Money(FCart[i].Price);
      if FCart[i].Promo <> '' then
          sgCart.Cells[5, i + 1] := Money(R2(FCart[i].Qty * FCart[i].Price)) +
            '  ' + FCart[i].Promo
      else
          sgCart.Cells[5, i + 1] := Money(R2(FCart[i].Qty * FCart[i].Price));
    end;
  if Length(FCart) > 0 then
      sgCart.Row := Min(Length(FCart), Max(1, FRow))
  else
      sgCart.Row := 0;
end;

procedure TPos_Form.Recalc;
var
  R: TRet;
  err, nm: string;
  off, sub: Double;
  i: Integer;
  B: TBook;
begin
  sub := Sub_Total;
  off := 0;
  nm := '';
  if Load_Retail(FDir, R, err) then
    begin
      off := Pos_Basket_Off(R, sub, FMember_Id, Today_S,
        FormatDateTime('hh:nn', Now), nm);
      { Re-price every line as the basket grows: an offer that needs two units
        only applies once the second unit is in, and the line has to say so. }
      if Load_Book(FDir, B, err) then
        for i := 0 to Length(FCart) - 1 do
          begin
            if Find_Item(B, FCart[i].Item_Id) < 0 then
                Continue;
            FCart[i].Price := Pos_Unit_Price(R, B.Items[Find_Item(B, FCart[i].Item_Id)],
              FCart[i].Qty, FMember_Id, Today_S, FormatDateTime('hh:nn', Now), nm);
            FCart[i].Promo := nm;
          end;
    end;
  Load_Cart_To_Grid;
  sub := Sub_Total;
  if Load_Retail(FDir, R, err) then
      off := Pos_Basket_Off(R, sub, FMember_Id, Today_S,
        FormatDateTime('hh:nn', Now), nm);
  lblSub.Caption := '小计 ' + Money(sub);
  if off > 0 then
      lblOff.Caption := '整单优惠 -' + Money(off) + '（' + nm + '）'
  else
      lblOff.Caption := '整单优惠 -0.00';
  lblPay.Caption := Money(R2(sub - off));
  lblChange.Caption := Money(Max(0, R2(Tender_Total - (sub - off))));
end;

procedure TPos_Form.Clear_Cart;
begin
  SetLength(FCart, 0);
  SetLength(FNames, 0);
  SetLength(FCodes, 0);
  SetLength(FPromos, 0);
  FRow := 0;
  Load_Cart_To_Grid;
  Grid_Rows(sgPays, 0);
  edAmount.Text := '';
end;

{ --- member ------------------------------------------------------------- }

procedure TPos_Form.Lookup_Member(const Card: string);
var
  R: TRet;
  err: string;
  i: Integer;
begin
  if Trim(Card) = '' then
    begin
      Clear_Member;
      exit;
    end;
  if not Load_Retail(FDir, R, err) then
    begin
      Say('会员数据打开失败：' + err, True);
      exit;
    end;
  i := Find_Member_Card(R, Card);
  if i < 0 then
    begin
      Clear_Member;
      Say('没有卡号 ' + Card + ' 的会员；按散客结账，或在会员窗口里建档。', True);
      exit;
    end;
  FMember_Id := R.Members[i].Id;
  lblMember.Caption := Format('%s（%s）积分 %s ｜ 储值 %s ｜ 折扣 %s折',
    [R.Members[i].Name_, R.Members[i].Level_, Num2(R.Members[i].Points),
     Money(R.Members[i].Balance), Num2(R.Members[i].Disc / 10)]);
  Recalc;
  Say('会员 ' + R.Members[i].Name_ + ' 已识别，价格按会员价重算。');
end;

procedure TPos_Form.Clear_Member;
begin
  FMember_Id := 0;
  edCard.Text := '';
  lblMember.Caption := '散客（未刷会员卡）';
  Recalc;
end;

{ --- shift -------------------------------------------------------------- }

procedure TPos_Form.Refresh_Shift;
var
  R: TRet;
  err: string;
  i: Integer;
  s, c, card, mob, bal, ref_: Double;
  nb: Integer;
begin
  FShift_Id := 0;
  if not Load_Retail(FDir, R, err) then
    begin
      lblShift.Caption := '班次：账套打不开';
      exit;
    end;
  if not Open_Shift_Of(R, FShift_Id) then
    begin
      lblShift.Caption := '班次：未开班（先填备用金，点「开班」）';
      exit;
    end;
  i := Find_Shift(R, FShift_Id);
  if i < 0 then
      exit;
  Shift_Totals(R, FShift_Id, s, c, card, mob, bal, ref_, nb);
  lblShift.Caption := Format('%s %s｜单 %d｜销售 %s｜现金 %s',
    [R.Shifts[i].No_, R.Shifts[i].Op_User, nb, Money(s), Money(c)]);
end;

procedure TPos_Form.btnOpenShiftClick(Sender: TObject);
var
  id: Int64;
  no, err: string;
  cash: Double;
begin
  if FShift_Id > 0 then
    begin
      Say('已经有开着的班次了，先交班再开新班。', True);
      exit;
    end;
  cash := StrToFloatDef(Trim(edFloat.Text), -1);
  if cash < 0 then
    begin
      Say('备用金填一个不小于 0 的数。', True);
      edFloat.SetFocus;
      exit;
    end;
  if not Shift_Open(FDir, '收银员', cash, id, no, err) then
    begin
      Say('开班失败：' + err, True);
      exit;
    end;
  Refresh_Shift;
  Say('已开班 ' + no + '，备用金 ' + Money(cash) + '。');
end;

procedure TPos_Form.btnCloseShiftClick(Sender: TObject);
var
  err: string;
  cash: Double;
  R: TRet;
  i: Integer;
  s, c, card, mob, bal, ref_, diff: Double;
  nb: Integer;
begin
  if FShift_Id <= 0 then
    begin
      Say('当前没有开着的班次。', True);
      exit;
    end;
  cash := StrToFloatDef(Trim(edCash.Text), -1);
  if cash < 0 then
    begin
      Say('把点钞后的现金总额填进「点钞」，再交班。', True);
      edCash.SetFocus;
      exit;
    end;
  if not Shift_Close(FDir, FShift_Id, cash, '', err) then
    begin
      Say('交班失败：' + err, True);
      exit;
    end;
  if Load_Retail(FDir, R, err) then
    begin
      i := Find_Shift(R, FShift_Id);
      if i >= 0 then
        begin
          diff := R.Shifts[i].Diff;
          Shift_Totals(R, FShift_Id, s, c, card, mob, bal, ref_, nb);
          memoReceipt.Lines.Clear;
          memoReceipt.Lines.Add('交班单  ' + R.Shifts[i].No_);
          memoReceipt.Lines.Add('销售 ' + Money(s) + '  单数 ' + IntToStr(nb));
          memoReceipt.Lines.Add('现金 ' + Money(c) + '  卡 ' + Money(card) +
            '  手机 ' + Money(mob) + '  储值 ' + Money(bal));
          memoReceipt.Lines.Add('退款 ' + Money(ref_));
          memoReceipt.Lines.Add('备用金 ' + Money(R.Shifts[i].Cash_Open) +
            '  点钞 ' + Money(cash));
          if Abs(diff) < 0.005 then
              memoReceipt.Lines.Add('长短款 0.00（账实相符）')
          else
              memoReceipt.Lines.Add('长短款 ' + Money(diff) + '（' +
                IfThen(diff > 0, '长款', '短款') + '）');
        end;
    end;
  Refresh_Shift;
  Say('已交班；对账明细见右下角。');
end;

{ --- parked baskets ----------------------------------------------------- }

procedure TPos_Form.Refresh_Parks;
var
  R: TRet;
  err: string;
  i, cnt, k: Integer;
begin
  SetLength(FParkIds, 0);
  if not Load_Retail(FDir, R, err) then
    begin
      Grid_Rows(sgParks, 0);
      exit;
    end;
  { Only the parks still waiting: a basket that was taken back or dropped is
    finished business and must not be offered again. }
  cnt := 0;
  for i := 0 to Length(R.Parks) - 1 do
    if R.Parks[i].St = 0 then
      begin
        SetLength(FParkIds, cnt + 1);
        FParkIds[cnt] := R.Parks[i].Id;
        Inc(cnt);
      end;
  Grid_Rows(sgParks, cnt);
  k := 0;
  for i := 0 to Length(R.Parks) - 1 do
    begin
      if R.Parks[i].St <> 0 then
          Continue;
      if k >= cnt then
          Break;
      sgParks.Cells[0, k + 1] := R.Parks[i].No_;
      sgParks.Cells[1, k + 1] := Money(R.Parks[i].Amount);
      sgParks.Cells[2, k + 1] := R.Parks[i].Op_User;
      Inc(k);
    end;
  lblParkCap.Caption := Format('挂单区（%d 单等待取回）', [cnt]);
end;

{ --- cart actions ------------------------------------------------------- }

procedure TPos_Form.btnAddClick(Sender: TObject);
var
  B: TBook;
  err: string;
  i: Integer;
  q: Double;
  code: string;
begin
  code := Trim(edScan.Text);
  if code = '' then
    begin
      edScan.SetFocus;
      exit;
    end;
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  i := Find_Barcode(B, code);
  if i < 0 then
    begin
      Say('扫不到「' + code + '」：先到商品档案里建这个条码。', True);
      edScan.SelectAll;
      exit;
    end;
  q := StrToFloatDef(Trim(edQty.Text), 1);
  if q <= 0 then
      q := 1;
  Add_Line(B.Items[i].Id, q);
  edScan.Text := '';
  edQty.Text := '1';
  edScan.SetFocus;
end;

procedure TPos_Form.edScanKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  { A scanner types the barcode and a trailing Enter; a cashier types the code
    and presses the same key. One path serves both. }
  if Key = VK_RETURN then
    begin
      Key := 0;
      btnAddClick(nil);
    end;
end;

procedure TPos_Form.edCardKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
    begin
      Key := 0;
      Lookup_Member(edCard.Text);
    end;
end;

procedure TPos_Form.edAmountKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_RETURN then
    begin
      Key := 0;
      btnAddPayClick(nil);
    end;
end;

procedure TPos_Form.btnWalkinClick(Sender: TObject);
begin
  Clear_Member;
  Say('已切回散客。');
end;

procedure TPos_Form.btnPlusClick(Sender: TObject);
begin
  if (FRow < 1) or (FRow > Length(FCart)) then
      exit;
  FCart[FRow - 1].Qty := FCart[FRow - 1].Qty + 1;
  Recalc;
end;

procedure TPos_Form.btnMinusClick(Sender: TObject);
begin
  if (FRow < 1) or (FRow > Length(FCart)) then
      exit;
  if FCart[FRow - 1].Qty <= 1 then
    begin
      Say('数量已经是最小，直接「删除行」。', True);
      exit;
    end;
  FCart[FRow - 1].Qty := FCart[FRow - 1].Qty - 1;
  Recalc;
end;

procedure TPos_Form.btnSetQtyClick(Sender: TObject);
var
  q: Double;
begin
  if (FRow < 1) or (FRow > Length(FCart)) then
      exit;
  q := StrToFloatDef(Trim(edSetQty.Text), -1);
  if q <= 0 then
    begin
      Say('要改的数量填大于 0 的数。', True);
      exit;
    end;
  FCart[FRow - 1].Qty := q;
  Recalc;
end;

procedure TPos_Form.btnDelRowClick(Sender: TObject);
var
  i: Integer;
begin
  if (FRow < 1) or (FRow > Length(FCart)) then
      exit;
  for i := FRow - 1 to Length(FCart) - 2 do
    begin
      FCart[i] := FCart[i + 1];
      FNames[i] := FNames[i + 1];
      FCodes[i] := FCodes[i + 1];
      FPromos[i] := FPromos[i + 1];
    end;
  SetLength(FCart, Length(FCart) - 1);
  SetLength(FNames, Length(FCart));
  SetLength(FCodes, Length(FCart));
  SetLength(FPromos, Length(FCart));
  Recalc;
end;

procedure TPos_Form.btnClearClick(Sender: TObject);
begin
  Clear_Cart;
  Recalc;
  Say('购物车已清空。');
end;

procedure TPos_Form.sgCartSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if ARow >= 1 then
      FRow := ARow;
end;

{ --- tenders ------------------------------------------------------------ }

procedure TPos_Form.btnAddPayClick(Sender: TObject);
var
  amt: Double;
  m: string;
  r: Integer;
begin
  amt := StrToFloatDef(Trim(edAmount.Text), 0);
  if amt <= 0 then
    begin
      Say('这一笔的金额要大于 0。', True);
      edAmount.SetFocus;
      exit;
    end;
  case cbMethod.ItemIndex of
    1: m := PM_Card;
    2: m := PM_Wech;
    3: m := PM_Alip;
    4: m := PM_Bal;
    5: m := PM_Coup;
    else
      m := PM_Cash;
  end;
  if m = PM_Bal then
    begin
      if FMember_Id <= 0 then
        begin
          Say('储值支付要先刷会员卡。', True);
          exit;
        end;
    end;
  { Row 0 is the header, so the first tender belongs in row 1 and the count only
    needs to grow by one. Skipping a row would leave an empty tender behind, and
    an empty tender is a zero payment the engine refuses. }
  r := sgPays.RowCount;
  sgPays.RowCount := r + 1;
  sgPays.Cells[0, r] := cbMethod.Items[cbMethod.ItemIndex];
  sgPays.Cells[1, r] := Num2(amt);
  sgPays.Cells[2, r] := '';
  edAmount.Text := '';
  Recalc;
  Say('已记一笔' + cbMethod.Items[cbMethod.ItemIndex] + ' ' + Money(amt));
end;

{ The counter may not post a basket the shelf cannot cover. The stock engine
  refuses it too, but saying it here, before the customer has paid, is the
  difference between a shop and an argument. }
function Cart_Short(const B: TBook; const Lines: TPzLineArray;
  Wh_Id: Int64; out What: string): Boolean;
var
  i, j: Integer;
  need: Double;
begin
  Result := False;
  What := '';
  for i := 0 to Length(Lines) - 1 do
    begin
      need := 0;
      for j := 0 to Length(Lines) - 1 do
        if Lines[j].Item_Id = Lines[i].Item_Id then
            need := need + Lines[j].Qty;
      if Qty_On(B, Lines[i].Item_Id, Wh_Id) + 0.0001 < need then
        begin
          j := Find_Item(B, Lines[i].Item_Id);
          if j >= 0 then
              What := B.Items[j].Name_ + ' 只剩 ' +
                Qty_S(Qty_On(B, Lines[i].Item_Id, Wh_Id)) + '，本单要 ' + Qty_S(need)
          else
              What := '商品库存不足';
          exit(True);
        end;
    end;
end;

function TPos_Form.Build_Receipt(const Doc_No: string; Sub_, Off_, Paid_, Change_: Double;
  const MemoNote: string): string;
var
  L: TStringList;
  i: Integer;
begin
  L := TStringList.Create;
  try
    L.Add('        超市销售小票');
    L.Add('单号 ' + Doc_No);
    L.Add('时间 ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
    if FMember_Id > 0 then
        L.Add('会员 ' + edCard.Text);
    L.Add('------------------------------');
    for i := 0 to Length(FCart) - 1 do
      begin
        L.Add(FNames[i]);
        L.Add(Format('  %s x %s = %s  %s',
          [Qty_S(FCart[i].Qty), Money(FCart[i].Price),
           Money(R2(FCart[i].Qty * FCart[i].Price)), FCart[i].Promo]));
      end;
    L.Add('------------------------------');
    L.Add('小计 ' + Money(Sub_));
    if Off_ > 0 then
        L.Add('整单优惠 -' + Money(Off_));
    L.Add('应收 ' + Money(R2(Sub_ - Off_)));
    for i := 1 to sgPays.RowCount - 1 do
        L.Add('  ' + sgPays.Cells[0, i] + ' ' + sgPays.Cells[1, i]);
    L.Add('实收 ' + Money(Paid_) + '  找零 ' + Money(Change_));
    if MemoNote <> '' then
        L.Add(MemoNote);
    L.Add('谢谢惠顾，欢迎再来');
    Result := L.Text;
  finally
    L.Free;
  end;
end;

procedure TPos_Form.btnPayClick(Sender: TObject);
var
  B: TBook;
  R: TRet;
  err, short_, doc_no, note_: string;
  i, n: Integer;
  pays: TPzPayArray;
  doc_id: Int64;
  change, sub, off, paid: Double;
  ok_settle: Boolean;
  wh: Int64;
  ratio, sum, last_amt: Double;
  lines: TPzLineArray;
begin
  if Length(FCart) = 0 then
    begin
      Say('购物车是空的，没有可结的账。', True);
      exit;
    end;
  if FShift_Id <= 0 then
    begin
      Say('还没开班：先填备用金点「开班」，收款才落得到班次账上。', True);
      exit;
    end;
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  wh := Shop_Wh(B);
  if wh <= 0 then
    begin
      Say('没有门店仓：到「仓库/门店」建一个编码 ' + CS_Shop_Code + ' 的门店仓。', True);
      exit;
    end;
  if Cart_Short(B, FCart, wh, short_) then
    begin
      Say('库存不足：' + short_, True);
      exit;
    end;

  sub := Sub_Total;
  off := 0;
  if Load_Retail(FDir, R, err) then
      off := Pos_Basket_Off(R, sub, FMember_Id, Today_S, FormatDateTime('hh:nn', Now), note_);
  paid := Tender_Total;
  if paid + 0.005 < R2(sub - off) then
    begin
      Say(Format('收款不足：应收 %s，已收 %s，还差 %s',
        [Money(R2(sub - off)), Money(paid), Money(R2(sub - off - paid))]), True);
      exit;
    end;
  change := R2(paid - (sub - off));

  { The basket offer has to reach the document, and the document has only unit
    prices. It is therefore spread over the lines in proportion to their value,
    with the last line taking the rounding, so the posted amount is what the
    customer actually paid and the sales report needs no separate discount table. }
  SetLength(lines, Length(FCart));
  for i := 0 to Length(FCart) - 1 do
      lines[i] := FCart[i];
  if off > 0.005 then
    begin
      ratio := (sub - off) / sub;
      sum := 0;
      for i := 0 to Length(lines) - 1 do
        begin
          lines[i].Price := R2(lines[i].Price * ratio);
          sum := sum + R2(lines[i].Qty * lines[i].Price);
        end;
      last_amt := R2(sub - off) - sum;
      if Length(lines) > 0 then
          lines[High(lines)].Price := R2(lines[High(lines)].Price +
            last_amt / Max(1, lines[High(lines)].Qty));
    end;

  SetLength(pays, 0);
  for i := 1 to sgPays.RowCount - 1 do
    begin
      n := Length(pays);
      SetLength(pays, n + 1);
      if SameText(sgPays.Cells[0, i], '银行卡') then
          pays[n].Method := PM_Card
      else if SameText(sgPays.Cells[0, i], '微信') then
          pays[n].Method := PM_Wech
      else if SameText(sgPays.Cells[0, i], '支付宝') then
          pays[n].Method := PM_Alip
      else if SameText(sgPays.Cells[0, i], '储值卡') then
        begin
          pays[n].Method := PM_Bal;
          pays[n].Ref := edCard.Text;
        end
      else if SameText(sgPays.Cells[0, i], '券') then
          pays[n].Method := PM_Coup
      else
          pays[n].Method := PM_Cash;
      pays[n].Amount := StrToFloatDef(sgPays.Cells[1, i], 0);
      if pays[n].Ref = '' then
          pays[n].Ref := '';
    end;

  note_ := '';
  if FMember_Id > 0 then
      note_ := '会员 ' + Trim(edCard.Text);
  { The till writes a CK document, the stock move and the tender lines in one
    go: that is the slowest single action in the shop, so it gets the gate.
    The window greys out and the panel says so, instead of the counter
    looking frozen with a queue of customers in front of it. }
    ok_settle := Pos_Settle(FDir, lines, pays, FMember_Id, '收银员', note_,
      FShift_Id, doc_id, doc_no, change, err);
  if not ok_settle then
    begin
      Say('结账失败：' + err, True);
      exit;
    end;

  memoReceipt.Text := Build_Receipt(doc_no, sub, off, paid, change, '');
  Say(Format('已结账 %s：应收 %s，实收 %s，找零 %s',
    [doc_no, Money(R2(sub - off)), Money(paid), Money(change)]));
  Clear_Cart;
  { The next customer is not this member. Leaving the card attached would give a
    stranger the member price and spend this member's stored value. }
  Clear_Member;
  Recalc;
  Refresh_Shift;
  Refresh_Parks;
  edScan.SetFocus;
end;

procedure TPos_Form.btnQuickClick(Sender: TObject);
var
  v: Double;
begin
  if Length(FCart) = 0 then
    begin
      Say('购物车是空的。', True);
      exit;
    end;
  v := Payable;
  cbMethod.ItemIndex := 0;
  edAmount.Text := Num2(v);
  btnAddPayClick(nil);
  btnPayClick(nil);
end;

procedure TPos_Form.btnParkClick(Sender: TObject);
var
  id: Int64;
  no, err: string;
begin
  if Length(FCart) = 0 then
    begin
      Say('购物车是空的，没有可挂的单。', True);
      exit;
    end;
  if not Park_Save(FDir, FCart, FMember_Id, '收银员', '顾客暂离', id, no, err) then
    begin
      Say('挂单失败：' + err, True);
      exit;
    end;
  Clear_Cart;
  Recalc;
  Refresh_Parks;
  Say('已挂单 ' + no + '，点「取单」可以取回。');
end;

procedure TPos_Form.btnTakeClick(Sender: TObject);
var
  lines: TPzLineArray;
  err: string;
  i, k, sel: Integer;
begin
  sel := sgParks.Row;
  if (sel < 1) or (sel - 1 > High(FParkIds)) then
    begin
      Say('先在挂单区选中一单。', True);
      exit;
    end;
  if not Park_Take(FDir, FParkIds[sel - 1], lines, err) then
    begin
      Say('取单失败：' + err, True);
      exit;
    end;
  Clear_Cart;
  for i := 0 to Length(lines) - 1 do
      Add_Line(lines[i].Item_Id, lines[i].Qty);
  k := 0;
  for i := 0 to Length(lines) - 1 do
      k := k + 1;
  Refresh_Parks;
  Say(Format('已取回 %d 行，核对后按 F9 结账。', [k]));
end;

procedure TPos_Form.btnDropParkClick(Sender: TObject);
var
  err: string;
  sel: Integer;
begin
  sel := sgParks.Row;
  if (sel < 1) or (sel - 1 > High(FParkIds)) then
    begin
      Say('先在挂单区选中一单。', True);
      exit;
    end;
  if not Park_Drop(FDir, FParkIds[sel - 1], err) then
    begin
      Say('作废失败：' + err, True);
      exit;
    end;
  Refresh_Parks;
  Say('挂单已作废。');
end;

procedure TPos_Form.btnVoidClick(Sender: TObject);
var
  B: TBook;
  err, no: string;
  i: Integer;
  id: Int64;
begin
  no := Trim(edVoidNo.Text);
  if no = '' then
    begin
      Say('把要退的小票单号填进「退货单号」。', True);
      edVoidNo.SetFocus;
      exit;
    end;
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  id := 0;
  for i := Length(B.Docs) - 1 downto 0 do
    if SameText(B.Docs[i].No_, no) then
      begin
        id := B.Docs[i].Id;
        Break;
      end;
  if id = 0 then
    begin
      Say('没有单号 ' + no + ' 的单据。', True);
      exit;
    end;
  if not Pos_Void(FDir, id, '收银员', err) then
    begin
      Say('退货失败：' + err, True);
      exit;
    end;
  memoReceipt.Lines.Clear;
  memoReceipt.Lines.Add('退货单 ' + no);
  memoReceipt.Lines.Add('时间 ' + FormatDateTime('yyyy-mm-dd hh:nn:ss', Now));
  memoReceipt.Lines.Add('已按原单生成红字单，库存退回，款项按原支付方式退回。');
  edVoidNo.Text := '';
  Refresh_Shift;
  Say('退货完成：' + no + ' 已冲红。');
end;

procedure TPos_Form.FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_F9 then
    begin
      Key := 0;
      btnPayClick(nil);
    end;
end;

function Pos_Ui_Test(const Dir_, LogFile: string): Integer;
var
  sl: TStringList;
  fails: Integer;
  err, msg, no, sale_no: string;
  B: TBook;
  R: TRet;
  F: TPos_Form;
  it: TItem;
  w: TWh;
  p: TPartner;
  m: TMember;
  d: TDraftArray;
  h: TDocHead;
  sup_id, wh_id, a1, a2, doc_id: Int64;
  i: Integer;
  n: Integer;
  v, diff: Double;

  procedure Chk(Ok_: Boolean; const Name_, Detail_: string);
  begin
    if Ok_ then
        sl.Add('PASS ' + Name_ + ' :: ' + Detail_)
    else
      begin
        Inc(fails);
        sl.Add('FAIL ' + Name_ + ' :: ' + Detail_);
      end;
  end;

  { Money captions are what the cashier reads, so the test reads the same text
    back rather than trusting an internal number that is never shown. }
  function Caption_Num(const S: string): Double;
  var
    k: Integer;
    t: string;
  begin
    t := '';
    for k := 1 to Length(S) do
      if CharInSet(S[k], ['0'..'9', '.', '-']) then
          t := t + S[k];
    Result := StrToFloatDef(t, -99999);
  end;

  procedure Pump;
  begin
    Application.ProcessMessages;
  end;

  function Stock_Of(Item_Id: Int64): Double;
  begin
    Result := 0;
    if Load_Book(Dir_, B, err) then
        Result := Qty_On(B, Item_Id, wh_id);
  end;

  function Cash_Of_Shift: Double;
  var
    c1, c2, c3, c4, c5, c6: Double;
    nb: Integer;
  begin
    Result := 0;
    if not Load_Retail(Dir_, R, err) then
        exit;
    Shift_Totals(R, F.FShift_Id, c1, c2, c3, c4, c5, c6, nb);
    Result := R2(c2);
  end;

begin
  sl := TStringList.Create;
  fails := 0;
  sale_no := '';
  wh_id := 0;
  a1 := 0;
  a2 := 0;
  try
    try
      if FileExists(LogFile) then
          DeleteFile(LogFile);
    except
    end;
    if DirectoryExists(Dir_) then
      begin
        try
          Demo_Delete_Tree(Dir_);
        except
        end;
      end;
    ForceDirectories(Dir_);

    try
      { --- the shop the counter will work in --- }
      Chk(Ensure_Schema(Dir_, err), 'stock schema', err);
      Chk(Ensure_Retail_Schema(Dir_, err), 'retail schema', err);

      w.Id := 0; w.Code := CS_Shop_Code; w.Name_ := '门店卖场'; w.Keeper := '店长';
      w.Addr := '一层'; w.Enabled := 1;
      Chk(Save_Wh(Dir_, w, err, msg), 'save shop warehouse', err);

      it.Id := 0; it.Code := 'A001'; it.Name_ := '矿泉水'; it.Spec := '550ml';
      it.Unit_ := '瓶'; it.Cate := '饮料'; it.Barcode := '6901234567890';
      it.Sale_Price := 2; it.Low_Qty := 5; it.Enabled := 1; it.Memo := '';
      Chk(Save_Item(Dir_, it, err, msg), 'save 矿泉水', err);
      it.Id := 0; it.Code := 'A002'; it.Name_ := '面包'; it.Spec := '100g';
      it.Unit_ := '个'; it.Cate := '烘焙'; it.Barcode := '6901234567891';
      it.Sale_Price := 5; it.Low_Qty := 2; it.Enabled := 1; it.Memo := '';
      Chk(Save_Item(Dir_, it, err, msg), 'save 面包', err);

      p.Id := 0; p.Code := 'SUP01'; p.Kind_ := 'S'; p.Name_ := '本地供应商';
      p.Contact := '李经理'; p.Phone := ''; p.Addr := ''; p.Balance := 0;
      Chk(Save_Partner(Dir_, p, err, msg), 'save supplier', err);

      m.Id := 0; m.Card := 'M0001'; m.Name_ := '张三'; m.Phone := '13800000000';
      m.Level_ := '金卡'; m.Disc := 90; m.Points := 0; m.Balance := 0;
      m.Day_ := Today_S; m.Enabled := 1; m.Memo := '';
      Chk(Member_Save(Dir_, m, err), 'save member 90%', err);

      if not Load_Book(Dir_, B, err) then
          Chk(False, 'reload book', err);
      wh_id := Shop_Wh(B);
      Chk(wh_id > 0, 'shop warehouse resolves', IntToStr(wh_id));
      for i := 0 to Length(B.Partners) - 1 do
        if SameText(B.Partners[i].Code, 'SUP01') then
            sup_id := B.Partners[i].Id;
      Chk(sup_id > 0, 'supplier resolves', IntToStr(sup_id));
      for i := 0 to Length(B.Items) - 1 do
        if B.Items[i].Code = 'A001' then
            a1 := B.Items[i].Id
        else if B.Items[i].Code = 'A002' then
            a2 := B.Items[i].Id;
      Chk((a1 > 0) and (a2 > 0), 'items resolve', IntToStr(a1) + '/' + IntToStr(a2));

      SetLength(d, 2);
      d[0].Item_Id := a1; d[1].Item_Id := a2;
      for i := 0 to 1 do
        begin
          d[i].Name_ := ''; d[i].Unit_ := ''; d[i].Qty := 20;
          d[i].Price := 1.4; d[i].Cost_ := 0;
        end;
      h.Kind_ := DK_In; h.Wh_Id := wh_id; h.To_Wh_Id := 0;
      h.Partner_Id := sup_id; h.Day := Today_S; h.Note_ := '开店备货';
      h.Op_User := 'uitest';
      Chk(Save_Doc(Dir_, h, d, doc_id, no, err), 'purchase draft', err);
      Chk(Post_Doc(Dir_, doc_id, err), 'post purchase', err);
      Chk(Abs(Stock_Of(a1) - 20) < 0.01, 'stock is 20', Qty_S(Stock_Of(a1)));

      { --- the counter --- }
      F := TPos_Form.Create(Application);
      F.Dir_ := Dir_;
      F.PopupMode := pmExplicit;
      if Application.MainForm <> nil then
          F.PopupParent := Application.MainForm;
      F.Show;
      F.BringToFront;
      F.SetFocus;
      Pump;
      { Where the drawer controls actually sit, so a layout that hides them is
        visible in the log instead of only on a screen nobody is watching. }
      sl.Add(Format('geom: form client=%dx%d pnlRight=%d,%d %dx%d',
        [F.ClientWidth, F.ClientHeight, F.pnlRight.Left, F.pnlRight.Top,
         F.pnlRight.Width, F.pnlRight.Height]));
      sl.Add(Format('geom: edFloat=%d,%d %dx%d  open=%d,%d  cash=%d,%d  close=%d,%d',
        [F.edFloat.Left, F.edFloat.Top, F.edFloat.Width, F.edFloat.Height,
         F.btnOpenShift.Left, F.btnOpenShift.Top,
         F.edCash.Left, F.edCash.Top,
         F.btnCloseShift.Left, F.btnCloseShift.Top]));
      Chk(F.FShift_Id = 0, 'till starts without a shift', '');

      { A bill cannot be taken before the drawer is opened; the counter says so. }
      F.edFloat.Text := '200';
      F.btnOpenShiftClick(nil);
      Pump;
      Chk(F.FShift_Id > 0, 'shift opens', IntToStr(F.FShift_Id));

      F.edScan.Text := '6901234567890';
      F.edQty.Text := '2';
      F.btnAddClick(nil);
      Pump;
      Chk(F.sgCart.RowCount = 2, 'two bottles land in one line', IntToStr(F.sgCart.RowCount));
      Chk(Abs(Caption_Num(F.lblPay.Caption) - 4) < 0.01, 'payable is 4.00', F.lblPay.Caption);

      F.edScan.Text := 'A002';
      F.edQty.Text := '1';
      F.btnAddClick(nil);
      Pump;
      Chk(F.sgCart.RowCount = 3, 'bread adds a second line', IntToStr(F.sgCart.RowCount));
      Chk(Abs(Caption_Num(F.lblPay.Caption) - 9) < 0.01, 'payable is 9.00', F.lblPay.Caption);

      F.edCard.Text := 'M0001';
      F.Lookup_Member('M0001');
      Pump;
      Chk(F.FMember_Id > 0, 'member card attaches', IntToStr(F.FMember_Id));
      Chk(Abs(Caption_Num(F.lblPay.Caption) - 8.1) < 0.01,
        'member price is 8.10', F.lblPay.Caption);

      F.cbMethod.ItemIndex := 0;
      F.edAmount.Text := '10';
      F.btnAddPayClick(nil);
      Pump;
      Chk(F.sgPays.RowCount = 2, 'one tender is listed', IntToStr(F.sgPays.RowCount));

      F.btnPayClick(nil);
      Pump;
      Chk(F.sgCart.RowCount = 1, 'basket empties after settling', IntToStr(F.sgCart.RowCount));
      Chk(F.memoReceipt.Lines.Count > 3, 'receipt is printed',
        IntToStr(F.memoReceipt.Lines.Count) + ' lines');
      Chk(Abs(Stock_Of(a1) - 18) < 0.01, 'shelf loses 2 bottles', Qty_S(Stock_Of(a1)));
      Chk(Abs(Stock_Of(a2) - 19) < 0.01, 'shelf loses 1 bread', Qty_S(Stock_Of(a2)));
      Chk(Abs(Cash_Of_Shift - 8.1) < 0.01, 'drawer holds 8.10', Money(Cash_Of_Shift));

      if Load_Book(Dir_, B, err) then
        begin
          sale_no := '';
          for i := 0 to Length(B.Docs) - 1 do
            if (B.Docs[i].Kind_ = DK_Out) and (B.Docs[i].Rev = 0) then
                sale_no := B.Docs[i].No_;
          Chk(sale_no <> '', 'sale document exists', sale_no);
          v := 0;
          for i := 0 to Length(B.Docs) - 1 do
            if SameText(B.Docs[i].No_, sale_no) then
                v := B.Docs[i].Amount;
          Chk(Abs(v - 8.1) < 0.01, 'document keeps the paid amount', Money(v));
        end;

      { --- refund: same bill, backwards --- }
      if sale_no <> '' then
        begin
          F.edVoidNo.Text := sale_no;
          F.btnVoidClick(nil);
          Pump;
          Chk(Abs(Stock_Of(a1) - 20) < 0.01, 'refund returns 2 bottles', Qty_S(Stock_Of(a1)));
          Chk(Abs(Stock_Of(a2) - 20) < 0.01, 'refund returns 1 bread', Qty_S(Stock_Of(a2)));
          Chk(Abs(Cash_Of_Shift) < 0.01, 'drawer back to 0 net', Money(Cash_Of_Shift));
        end;

      { --- parked basket --- }
      F.btnClearClick(nil);
      F.edScan.Text := 'A001';
      F.edQty.Text := '1';
      F.btnAddClick(nil);
      Pump;
      F.btnParkClick(nil);
      Pump;
      Chk(F.sgParks.RowCount = 2, 'parked basket is listed', IntToStr(F.sgParks.RowCount));
      Chk(F.sgCart.RowCount = 1, 'counter is clear after parking', IntToStr(F.sgCart.RowCount));
      if F.sgParks.RowCount > 1 then
        begin
          F.sgParks.Row := 1;
          F.btnTakeClick(nil);
          Pump;
        end;
      Chk(F.sgCart.RowCount = 2, 'parked basket comes back', IntToStr(F.sgCart.RowCount));
      Chk(Abs(Caption_Num(F.lblPay.Caption) - 2) < 0.01, 'taken basket is 2.00',
        F.lblPay.Caption);
      F.btnClearClick(nil);

      { --- hand the drawer over --- }
      F.edCash.Text := Num2(200 + Cash_Of_Shift);
      F.btnCloseShiftClick(nil);
      Pump;
      Chk(F.FShift_Id = 0, 'shift closes', '');
      n := Pos('账实相符', F.memoReceipt.Text);
      { A byte cut would split a Chinese character: report whole lines instead. }
      Chk(n > 0, 'drawer proves to the cent',
        F.memoReceipt.Lines[0] + ' / ' + IntToStr(F.memoReceipt.Lines.Count) + ' lines');

      F.Close;
      F.Free;
      Pump;
    except
      on E: Exception do
        begin
          Chk(False, 'unhandled', E.ClassName + ': ' + E.Message);
        end;
    end;
  finally
    sl.Add('---');
    if fails = 0 then
        sl.Add('result: all checks passed')
    else
        sl.Add('result: ' + IntToStr(fails) + ' failure(s)');
    Write_Bom_Text(LogFile, sl.Text);
    Result := fails;
    sl.Free;
  end;
end;

end.

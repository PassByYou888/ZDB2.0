unit _1288_Shelf;

{ 货架与陈列. Which item lives where, how many facings it gets, and the band
  that decides tonight's refill list.

  A supermarket is not a warehouse: the same item cannot sit in two places
  without someone counting it twice, so the engine allows one slot per item and
  this window says which shelf already owns it when a clerk tries to add another.

  The refill list is computed, not typed: a slot is short when the shop floor
  stock is below its floor, and the suggested quantity is what it takes to reach
  the ceiling. Nothing is ordered from here - the list is what the buyer takes to
  the supplier.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1288_Shelf.lfm. The Z.Busy gate around the list rebuild is gone (that
  unit's TProc does not compile on FPC); the strip at the bottom names the step.
  System.IOUtils and TEncoding are replaced by Core and Kit helpers, and the
  self test still drives the real window instead of calling the engine directly. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  ZDB2Demo.Kit,
  _1288_Core, _1288_Pos_Core, _1288_Ui;

type
  TShelf_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblNote: TLabel;
    edSearch: TEdit;
    btnRefill: TButton;
    btnClose: TButton;
    pnlRight: TPanel;
    lblShelfCap: TLabel;
    lblCode: TLabel;
    edCode: TEdit;
    lblName: TLabel;
    edName: TEdit;
    lblZone: TLabel;
    edZone: TEdit;
    lblAddr: TLabel;
    edAddr: TEdit;
    btnSaveShelf: TButton;
    lblSlotCap: TLabel;
    lblItemCode: TLabel;
    edItemCode: TEdit;
    lblFace: TLabel;
    edFace: TEdit;
    lblMin: TLabel;
    edMin: TEdit;
    lblMax: TLabel;
    edMax: TEdit;
    btnSaveSlot: TButton;
    btnDelSlot: TButton;
    memo: TMemo;
    pnlGrid: TPanel;
    sgSlots: TStringGrid;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure btnSaveShelfClick(Sender: TObject);
    procedure btnSaveSlotClick(Sender: TObject);
    procedure btnDelSlotClick(Sender: TObject);
    procedure btnRefillClick(Sender: TObject);
    procedure edSearchChange(Sender: TObject);
    procedure sgSlotsSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
  private
    FDir: string;
    FShelf_Id: Int64;
    FSlot_Id: Int64;
    FIds: array of Int64;
    procedure Say(const S: string; Warn: Boolean = False);
    procedure Refresh_List;
    procedure Load_Slot(Row: Integer);
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Shelf(const Dir_: string);

implementation

{$R *.lfm}

procedure Show_Shelf(const Dir_: string);
var
  F: TShelf_Form;
begin
  F := TShelf_Form.Create(Application);
  F.Dir_ := Dir_;
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TShelf_Form.Say(const S: string; Warn: Boolean);
begin
  { The memo doubles as the status line and the refill list, so a warning that
    scrolls away is still there when the clerk looks again. }
  if Warn then
      memo.Lines.Add('！' + S)
  else
      memo.Lines.Add(S);
  memo.SelStart := memo.GetTextLen;
  memo.SelLength := 0;
end;

procedure TShelf_Form.FormCreate(Sender: TObject);
begin
  sgSlots.Cells[0, 0] := '货架';
  sgSlots.Cells[1, 0] := '商品';
  sgSlots.Cells[2, 0] := '排面';
  sgSlots.Cells[3, 0] := '下限';
  sgSlots.Cells[4, 0] := '上限';
  sgSlots.Cells[5, 0] := '现存';
  sgSlots.Cells[6, 0] := '状态';
  Fit_Forms_On_Resize(Self);
end;

procedure TShelf_Form.FormShow(Sender: TObject);
begin
  Refresh_List;
  Say('左边选一个货位看商品；右边上半是货架档案，下半是把商品放上货架。');
end;

procedure TShelf_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TShelf_Form.Refresh_List;
var
  R: TRet;
  B: TBook;
  err, key, shelf_code, item_name: string;
  i, rows, si, ii, slot_i: Integer;
  have: Double;
  wh: Int64;
begin
  if not Load_Retail(FDir, R, err) then
    begin
      Say('零售数据打开失败：' + err, True);
      exit;
    end;
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  wh := Shop_Wh(B);
  key := Trim(edSearch.Text);
  SetLength(FIds, 0);
  rows := 0;
  for i := 0 to Length(R.Slots) - 1 do
    begin
      si := Find_Shelf(R, R.Slots[i].Shelf_Id);
      ii := Find_Item(B, R.Slots[i].Item_Id);
      if ii < 0 then
          Continue;
      shelf_code := '';
      if si >= 0 then
          shelf_code := R.Shelves[si].Code;
      if (key <> '') and
         (Pos(key, shelf_code) = 0) and
         (Pos(key, B.Items[ii].Code) = 0) and
         (Pos(key, B.Items[ii].Name_) = 0) then
          Continue;
      SetLength(FIds, rows + 1);
      FIds[rows] := R.Slots[i].Id;
      Inc(rows);
    end;
  Grid_Rows(sgSlots, rows);
  for i := 0 to rows - 1 do
    begin
      slot_i := Find_Slot(R, FIds[i]);
      if slot_i < 0 then
          Continue;
      si := Find_Shelf(R, R.Slots[slot_i].Shelf_Id);
      ii := Find_Item(B, R.Slots[slot_i].Item_Id);
      if si >= 0 then
          sgSlots.Cells[0, i + 1] := R.Shelves[si].Code
      else
          sgSlots.Cells[0, i + 1] := '?';
      if ii >= 0 then
          item_name := B.Items[ii].Name_
      else
          item_name := '（商品已删）';
      sgSlots.Cells[1, i + 1] := item_name;
      sgSlots.Cells[2, i + 1] := Qty_S(R.Slots[slot_i].Face);
      sgSlots.Cells[3, i + 1] := Qty_S(R.Slots[slot_i].Min_Qty);
      sgSlots.Cells[4, i + 1] := Qty_S(R.Slots[slot_i].Max_Qty);
      have := 0;
      if (ii >= 0) and (wh > 0) then
          have := Qty_On(B, R.Slots[slot_i].Item_Id, wh);
      sgSlots.Cells[5, i + 1] := Qty_S(have);
      if have + 0.0001 < R.Slots[slot_i].Min_Qty then
          sgSlots.Cells[6, i + 1] := '需补货'
      else
          sgSlots.Cells[6, i + 1] := '充足';
    end;
end;

procedure TShelf_Form.Load_Slot(Row: Integer);
var
  R: TRet;
  B: TBook;
  err: string;
  slot_i, item_i, shelf_i: Integer;
begin
  if (Row < 1) or (Row - 1 > High(FIds)) then
      exit;
  if not Load_Retail(FDir, R, err) then
      exit;
  slot_i := Find_Slot(R, FIds[Row - 1]);
  if slot_i < 0 then
      exit;
  FSlot_Id := R.Slots[slot_i].Id;
  FShelf_Id := R.Slots[slot_i].Shelf_Id;
  shelf_i := Find_Shelf(R, FShelf_Id);
  if shelf_i >= 0 then
    begin
      edCode.Text := R.Shelves[shelf_i].Code;
      edName.Text := R.Shelves[shelf_i].Name_;
      edZone.Text := R.Shelves[shelf_i].Zone;
      edAddr.Text := R.Shelves[shelf_i].Addr;
    end;
  if Load_Book(FDir, B, err) then
    begin
      item_i := Find_Item(B, R.Slots[slot_i].Item_Id);
      if item_i >= 0 then
          edItemCode.Text := B.Items[item_i].Code;
    end;
  edFace.Text := Qty_S(R.Slots[slot_i].Face);
  edMin.Text := Qty_S(R.Slots[slot_i].Min_Qty);
  edMax.Text := Qty_S(R.Slots[slot_i].Max_Qty);
end;

procedure TShelf_Form.sgSlotsSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  Load_Slot(ARow);
end;

procedure TShelf_Form.btnSaveShelfClick(Sender: TObject);
var
  S: TShelf;
  err: string;
begin
  S.Id := FShelf_Id;
  S.Code := Trim(edCode.Text);
  S.Name_ := Trim(edName.Text);
  S.Zone := Trim(edZone.Text);
  S.Addr := Trim(edAddr.Text);
  S.Enabled := 1;
  if not Shelf_Save(FDir, S, err) then
    begin
      Say('货架保存失败：' + err, True);
      exit;
    end;
  FShelf_Id := S.Id;
  Say('货架 ' + S.Code + ' 已保存。');
  Refresh_List;
end;

procedure TShelf_Form.btnSaveSlotClick(Sender: TObject);
var
  B: TBook;
  L: TSlot;
  err: string;
  item_i: Integer;
begin
  if FShelf_Id <= 0 then
    begin
      { A slot needs a shelf: saving the shelf first is the step a clerk forgets,
        so the window does it for them instead of refusing. }
      btnSaveShelfClick(nil);
    end;
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  item_i := Find_Barcode(B, Trim(edItemCode.Text));
  if item_i < 0 then
    begin
      Say('找不到商品「' + Trim(edItemCode.Text) + '」：填商品编码或条码。', True);
      exit;
    end;
  L.Id := FSlot_Id;
  L.Shelf_Id := FShelf_Id;
  L.Item_Id := B.Items[item_i].Id;
  L.Face := StrToFloatDef(Trim(edFace.Text), 1);
  L.Min_Qty := StrToFloatDef(Trim(edMin.Text), 0);
  L.Max_Qty := StrToFloatDef(Trim(edMax.Text), L.Min_Qty * 2);
  L.Seq := 0;
  L.Memo := '';
  if not Slot_Save(FDir, L, err) then
    begin
      Say('货位上架失败：' + err, True);
      exit;
    end;
  FSlot_Id := L.Id;
  Say(Format('%s 已放到货架 %s，排面 %s，下限 %s。',
    [B.Items[item_i].Name_, Trim(edCode.Text), Qty_S(L.Face), Qty_S(L.Min_Qty)]));
  Refresh_List;
end;

procedure TShelf_Form.btnDelSlotClick(Sender: TObject);
var
  err: string;
begin
  if FSlot_Id <= 0 then
    begin
      Say('先在左边选中一个货位。', True);
      exit;
    end;
  if not Slot_Del(FDir, FSlot_Id, err) then
    begin
      Say('撤位失败：' + err, True);
      exit;
    end;
  FSlot_Id := 0;
  Say('货位已撤下，商品不再出现在补货清单里。');
  Refresh_List;
end;

procedure TShelf_Form.btnRefillClick(Sender: TObject);
var
  R: TRet;
  B: TBook;
  err: string;
  i, shelf_i, item_i: Integer;
  have, need: Double;
  n: Integer;
  wh: Int64;
begin
  if not Load_Retail(FDir, R, err) then
      exit;
  if not Load_Book(FDir, B, err) then
      exit;
  wh := Shop_Wh(B);
  n := 0;
  need := 0;
  Say('--- 今晚补货清单（' + Today_S + '）---');
  for i := 0 to Length(R.Slots) - 1 do
    begin
      have := 0;
      if wh > 0 then
          have := Qty_On(B, R.Slots[i].Item_Id, wh);
      if have + 0.0001 >= R.Slots[i].Min_Qty then
          Continue;
      item_i := Find_Item(B, R.Slots[i].Item_Id);
      shelf_i := Find_Shelf(R, R.Slots[i].Shelf_Id);
      Inc(n);
      if (item_i >= 0) and (shelf_i >= 0) then
        begin
          need := R.Slots[i].Max_Qty - have;
          Say(Format('%s  %s  现存 %s  下限 %s  建议补 %s',
            [R.Shelves[shelf_i].Code, B.Items[item_i].Name_, Qty_S(have),
             Qty_S(R.Slots[i].Min_Qty), Qty_S(need)]));
        end;
    end;
  if n = 0 then
      Say('所有货位都在下限之上，今晚不用补。')
  else
      Say(Format('共 %d 个货位需要补货。', [n]));
end;

procedure TShelf_Form.edSearchChange(Sender: TObject);
begin
  Refresh_List;
end;

end.

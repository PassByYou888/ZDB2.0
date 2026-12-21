unit _1288_Promo;

{ 促销. The offers a shop runs, and the rules the price engine applies to them.

  Four kinds, because those are the four a supermarket actually runs: a fixed
  price on an item, a member-only price, a percentage off a category, and money
  off the whole basket above a threshold.

  Two rules, deliberately: an item takes its best single offer (offers never
  stack), and the whole basket takes its best single basket offer. A shop that
  stacks offers ends up with a price nobody agreed to, and the till cannot
  explain it to the customer.

  A time window is part of the offer, not a separate schedule: from_day/to_day
  and from_hm/to_hm are read as a range, and an empty end means "still running".

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1288_Promo.lfm. The Z.Busy gate around the list rebuild is gone (that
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
  TPromo_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    btnNew: TButton;
    btnSave: TButton;
    btnDel: TButton;
    btnClose: TButton;
    pnlEdit: TPanel;
    lblName: TLabel;
    edName: TEdit;
    lblKind: TLabel;
    cbKind: TComboBox;
    lblTarget: TLabel;
    cbTarget: TComboBox;
    lblTargetVal: TLabel;
    edTargetVal: TEdit;
    lblValue: TLabel;
    edValue: TEdit;
    lblValueHint: TLabel;
    lblMin: TLabel;
    edMin: TEdit;
    lblQtyMin: TLabel;
    edQtyMin: TEdit;
    lblFrom: TLabel;
    edFrom: TEdit;
    lblTo: TLabel;
    edTo: TEdit;
    lblHm: TLabel;
    edFromHm: TEdit;
    lblHmTo: TLabel;
    edToHm: TEdit;
    cbMemberOnly: TCheckBox;
    cbEnabled: TCheckBox;
    lblMemo: TLabel;
    edMemo: TEdit;
    lblStatus: TLabel;
    pnlGrid: TPanel;
    sg: TStringGrid;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnDelClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
    procedure sgSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure cbKindChange(Sender: TObject);
  private
    FDir: string;
    FCur_Id: Int64;
    FIds: array of Int64;
    procedure Say(const S: string; Warn: Boolean = False);
    procedure Refresh_List;
    procedure Clear_Edit;
    procedure Load_To_Edit(Id: Int64);
    function Kind_Code: string;
    function Target_Code: string;
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Promos(const Dir_: string);

implementation

{$R *.lfm}

procedure Show_Promos(const Dir_: string);
var
  F: TPromo_Form;
begin
  F := TPromo_Form.Create(Application);
  F.Dir_ := Dir_;
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TPromo_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TPromo_Form.FormCreate(Sender: TObject);
begin
  sg.Cells[0, 0] := '名称';
  sg.Cells[1, 0] := '类型';
  sg.Cells[2, 0] := '范围';
  sg.Cells[3, 0] := '对象';
  sg.Cells[4, 0] := '数值';
  sg.Cells[5, 0] := '门槛';
  sg.Cells[6, 0] := '起止';
  sg.Cells[7, 0] := '会员';
  sg.Cells[8, 0] := '状态';
  cbKind.Items.Clear;
  cbKind.Items.Add('特价');
  cbKind.Items.Add('会员价');
  cbKind.Items.Add('折扣率');
  cbKind.Items.Add('满减');
  cbKind.ItemIndex := 0;
  cbTarget.Items.Clear;
  cbTarget.Items.Add('单品');
  cbTarget.Items.Add('品类');
  cbTarget.Items.Add('全场');
  cbTarget.ItemIndex := 2;
  Fit_Forms_On_Resize(Self);
end;

procedure TPromo_Form.FormShow(Sender: TObject);
begin
  Clear_Edit;
  Refresh_List;
  Say('点「新增」建一条促销；单品填商品编码，品类填分类名，全场不用填对象。');
end;

procedure TPromo_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

function TPromo_Form.Kind_Code: string;
begin
  case cbKind.ItemIndex of
    1: Result := PK_Member;
    2: Result := PK_Disc;
    3: Result := PK_Basket;
    else
      Result := PK_Price;
  end;
end;

function TPromo_Form.Target_Code: string;
begin
  case cbTarget.ItemIndex of
    0: Result := PT_Item;
    1: Result := PT_Cate;
    else
      Result := PT_All;
  end;
end;

function Kind_Text(const K: string): string;
begin
  if K = PK_Member then
      Result := '会员价'
  else if K = PK_Disc then
      Result := '折扣率'
  else if K = PK_Basket then
      Result := '满减'
  else
      Result := '特价';
end;

function Target_Text(const T: string): string;
begin
  if T = PT_Item then
      Result := '单品'
  else if T = PT_Cate then
      Result := '品类'
  else
      Result := '全场';
end;

procedure TPromo_Form.Refresh_List;
var
  R: TRet;
  err: string;
  i, enabled_n: Integer;
  span: string;
begin
  if not Load_Retail(FDir, R, err) then
    begin
      Say('促销数据打开失败：' + err, True);
      exit;
    end;
  Grid_Rows(sg, Length(R.Promos));
  enabled_n := 0;
  for i := 0 to Length(R.Promos) - 1 do
    begin
      SetLength(FIds, Length(R.Promos));
      FIds[i] := R.Promos[i].Id;
      if R.Promos[i].Enabled = 1 then
          Inc(enabled_n);
      sg.Cells[0, i + 1] := R.Promos[i].Name_;
      sg.Cells[1, i + 1] := Kind_Text(R.Promos[i].Kind_);
      sg.Cells[2, i + 1] := Target_Text(R.Promos[i].Target);
      sg.Cells[3, i + 1] := R.Promos[i].Target_Val;
      if R.Promos[i].Kind_ = PK_Disc then
          sg.Cells[4, i + 1] := Num2(R.Promos[i].Value) + '%'
      else
          sg.Cells[4, i + 1] := Money(R.Promos[i].Value);
      if R.Promos[i].Min_Amt > 0 then
          sg.Cells[5, i + 1] := '满' + Money(R.Promos[i].Min_Amt)
      else if R.Promos[i].Qty_Min > 0 then
          sg.Cells[5, i + 1] := '满' + Qty_S(R.Promos[i].Qty_Min) + '件'
      else
          sg.Cells[5, i + 1] := '';
      span := R.Promos[i].From_Day;
      if span = '' then
          span := '即日起';
      if R.Promos[i].To_Day <> '' then
          span := span + '~' + R.Promos[i].To_Day;
      sg.Cells[6, i + 1] := span;
      if R.Promos[i].Member_Only = 1 then
          sg.Cells[7, i + 1] := '仅会员'
      else
          sg.Cells[7, i + 1] := '全部';
      if R.Promos[i].Enabled = 1 then
          sg.Cells[8, i + 1] := '生效'
      else
          sg.Cells[8, i + 1] := '停用';
    end;
  Say(Format('共 %d 条促销，其中生效 %d 条。', [Length(R.Promos), enabled_n]));
end;

procedure TPromo_Form.Clear_Edit;
begin
  FCur_Id := 0;
  edName.Text := '';
  cbKind.ItemIndex := 0;
  cbTarget.ItemIndex := 2;
  edTargetVal.Text := '';
  edValue.Text := '';
  edMin.Text := '0';
  edQtyMin.Text := '0';
  edFrom.Text := '';
  edTo.Text := '';
  edFromHm.Text := '';
  edToHm.Text := '';
  cbMemberOnly.Checked := False;
  cbEnabled.Checked := True;
  edMemo.Text := '';
  cbKindChange(nil);
  Say('新促销：填名称、类型、数值，再保存。');
end;

procedure TPromo_Form.cbKindChange(Sender: TObject);
begin
  { The meaning of "value" changes with the kind, so the hint changes with it. }
  case cbKind.ItemIndex of
    2: lblValueHint.Caption := '90 表示按 9 折收款';
    3: lblValueHint.Caption := '满额后直接减多少钱';
    1: lblValueHint.Caption := '只有会员享受的这个价';
    else
      lblValueHint.Caption := '一件卖这个价';
  end;
end;

procedure TPromo_Form.Load_To_Edit(Id: Int64);
var
  R: TRet;
  err: string;
  i: Integer;
begin
  if not Load_Retail(FDir, R, err) then
      exit;
  i := Find_Promo(R, Id);
  if i < 0 then
      exit;
  FCur_Id := R.Promos[i].Id;
  edName.Text := R.Promos[i].Name_;
  if R.Promos[i].Kind_ = PK_Member then
      cbKind.ItemIndex := 1
  else if R.Promos[i].Kind_ = PK_Disc then
      cbKind.ItemIndex := 2
  else if R.Promos[i].Kind_ = PK_Basket then
      cbKind.ItemIndex := 3
  else
      cbKind.ItemIndex := 0;
  if R.Promos[i].Target = PT_Item then
      cbTarget.ItemIndex := 0
  else if R.Promos[i].Target = PT_Cate then
      cbTarget.ItemIndex := 1
  else
      cbTarget.ItemIndex := 2;
  edTargetVal.Text := R.Promos[i].Target_Val;
  edValue.Text := Num2(R.Promos[i].Value);
  edMin.Text := Num2(R.Promos[i].Min_Amt);
  edQtyMin.Text := Num2(R.Promos[i].Qty_Min);
  edFrom.Text := R.Promos[i].From_Day;
  edTo.Text := R.Promos[i].To_Day;
  edFromHm.Text := R.Promos[i].From_Hm;
  edToHm.Text := R.Promos[i].To_Hm;
  cbMemberOnly.Checked := R.Promos[i].Member_Only = 1;
  cbEnabled.Checked := R.Promos[i].Enabled = 1;
  edMemo.Text := R.Promos[i].Memo;
  cbKindChange(nil);
  Say('正在看 ' + R.Promos[i].Name_);
end;

procedure TPromo_Form.sgSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if (ARow >= 1) and (ARow - 1 <= High(FIds)) then
      Load_To_Edit(FIds[ARow - 1]);
end;

procedure TPromo_Form.btnNewClick(Sender: TObject);
begin
  Clear_Edit;
  edName.SetFocus;
end;

procedure TPromo_Form.btnSaveClick(Sender: TObject);
var
  P: TPromo;
  B: TBook;
  err: string;
  it: Integer;
begin
  P.Id := FCur_Id;
  P.Name_ := Trim(edName.Text);
  P.Kind_ := Kind_Code;
  P.Target := Target_Code;
  P.Target_Val := Trim(edTargetVal.Text);
  if P.Target = PT_Item then
    begin
      { The engine keys an item offer by id, but a clerk knows the code. It is
        resolved here so the offer survives a code being renamed later. }
      if not Load_Book(FDir, B, err) then
        begin
          Say('账套打开失败：' + err, True);
          exit;
        end;
      it := Find_Barcode(B, P.Target_Val);
      if it < 0 then
        begin
          Say('找不到商品「' + P.Target_Val + '」，单品促销要填商品编码。', True);
          exit;
        end;
      P.Target_Val := IntToStr(B.Items[it].Id);
    end;
  P.Value := StrToFloatDef(Trim(edValue.Text), 0);
  P.Min_Amt := StrToFloatDef(Trim(edMin.Text), 0);
  P.Qty_Min := StrToFloatDef(Trim(edQtyMin.Text), 0);
  P.From_Day := Trim(edFrom.Text);
  P.To_Day := Trim(edTo.Text);
  P.From_Hm := Trim(edFromHm.Text);
  P.To_Hm := Trim(edToHm.Text);
  if cbMemberOnly.Checked then
      P.Member_Only := 1
  else
      P.Member_Only := 0;
  if cbEnabled.Checked then
      P.Enabled := 1
  else
      P.Enabled := 0;
  P.Memo := Trim(edMemo.Text);
  if not Promo_Save(FDir, P, err) then
    begin
      Say('保存失败：' + err, True);
      exit;
    end;
  FCur_Id := P.Id;
  Say('促销「' + P.Name_ + '」已保存。');
  Refresh_List;
end;

procedure TPromo_Form.btnDelClick(Sender: TObject);
var
  err: string;
begin
  if FCur_Id <= 0 then
    begin
      Say('先在左边选中一条促销。', True);
      exit;
    end;
  if not Promo_Del(FDir, FCur_Id, err) then
    begin
      Say('删除失败：' + err, True);
      exit;
    end;
  Clear_Edit;
  Refresh_List;
  Say('促销已删除。');
end;

procedure TPromo_Form.btnCloseClick(Sender: TObject);
begin
  Close;
end;

end.

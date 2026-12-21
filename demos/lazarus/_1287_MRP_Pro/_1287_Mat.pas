unit _1287_Mat;

{ 物料档案 - the material master, the one list every other window points at.

  A material is either made from a recipe, bought from a supplier, or sent out to
  a subcontractor. That single choice decides what planning may do with it:
  a made item must have a BOM before an order can be created, a bought item must
  have a standard cost before anyone can quote a price, and neither can happen by
  accident. So the type and the source are picked from short lists, never typed.

  The standard cost of a made item is written by the roll-up, not by hand. It is
  still shown as an edit box because a bought item's cost *is* typed here, and one
  form for both is less confusing than two nearly identical ones.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL, layout from _1287_Mat.lfm. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TMat_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlList: TPanel;
    sgList: TStringGrid;
    pnlEdit: TPanel;
    lblCode: TLabel;
    edCode: TEdit;
    lblName: TLabel;
    edName: TEdit;
    lblSpec: TLabel;
    edSpec: TEdit;
    lblUnit: TLabel;
    edUnit: TEdit;
    lblKind: TLabel;
    cbKind: TComboBox;
    lblSrc: TLabel;
    cbSrc: TComboBox;
    lblCost: TLabel;
    edCost: TEdit;
    lblLow: TLabel;
    edLow: TEdit;
    lblMemo: TLabel;
    meMemo: TMemo;
    chkEnabled: TCheckBox;
    btnNew: TButton;
    btnSave: TButton;
    btnToggle: TButton;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure sgListSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnToggleClick(Sender: TObject);
  private
    FDir: string;
    FId: Int64;
    FLoaded: Boolean;
    procedure Refresh_List(Keep_Row: Integer = -1);
    procedure Load_Edit(Row_: Integer);
    procedure Clear_Edit;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string read FDir write FDir;
  end;

{ Opens the material master, creating the window the first time it is asked for.
  One instance per process: two copies of the same list would let a save in one
  silently invalidate the selection in the other. }
procedure Show_Mats(const Dir_: string);

var
  Mat_Form: TMat_Form;

implementation

{$R *.lfm}

const
  { Order of the two short lists. The code stored in the book is the SAP-like
    single letter, but the screen never shows that letter to anybody. }
  CS_Kind_Text: array [0 .. 3] of string = ('成品', '半成品', '原材料', '辅料');
  CS_Kind_Code: array [0 .. 3] of string = (MK_FG, MK_SF, MK_RM, MK_AX);
  CS_Src_Text: array [0 .. 2] of string = ('自制', '采购', '委外');
  CS_Src_Code: array [0 .. 2] of string = (MS_MAKE, MS_BUY, MS_OUT);

function Kind_Index(const Code_: string): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(CS_Kind_Code) do
    if CS_Kind_Code[i] = Code_ then
        exit(i);
end;

function Src_Index(const Code_: string): Integer;
var
  i: Integer;
begin
  Result := 1;
  for i := 0 to High(CS_Src_Code) do
    if CS_Src_Code[i] = Code_ then
        exit(i);
end;

procedure Show_Mats(const Dir_: string);
begin
  if Mat_Form = nil then
      Application.CreateForm(TMat_Form, Mat_Form);
  Mat_Form.Dir_ := Dir_;
  Mat_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Mat_Form.PopupParent := Application.MainForm;
  Mat_Form.Show;
  Mat_Form.BringToFront;
  Mat_Form.SetFocus;
end;

procedure TMat_Form.FormCreate(Sender: TObject);
var
  i: Integer;
begin
  FId := 0;
  FLoaded := False;
  for i := 0 to High(CS_Kind_Text) do
      cbKind.Items.Add(CS_Kind_Text[i]);
  cbKind.ItemIndex := 2;
  for i := 0 to High(CS_Src_Text) do
      cbSrc.Items.Add(CS_Src_Text[i]);
  cbSrc.ItemIndex := 1;

  sgList.Cells[0, 0] := '编码';
  sgList.Cells[1, 0] := '名称';
  sgList.Cells[2, 0] := '规格';
  sgList.Cells[3, 0] := '类型';
  sgList.Cells[4, 0] := '来源';
  sgList.Cells[5, 0] := '单位';
  sgList.Cells[6, 0] := '标准成本';
  sgList.Cells[7, 0] := '安全库存';
  sgList.Cells[8, 0] := '状态';

  { Kept to one line: the label is 29 px high at 12 pt, and a longer caption was
    wrapped by the widget set and lost its second line outside the label box. }
  lblHint.Caption := '用途：维护生产物料。点左栏任一行看右侧明细；新增填编码与名称再保存。' +
    '自制件成本由 BOM 卷算，采购件在此填写。';
  Fit_Forms_On_Resize(Self);
end;

procedure TMat_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  if not FLoaded then
    begin
      FLoaded := True;
      Refresh_List;
    end;
end;

procedure TMat_Form.FormDestroy(Sender: TObject);
begin
  Mat_Form := nil;
end;

procedure TMat_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TMat_Form.Refresh_List(Keep_Row: Integer);
var
  B: TBook;
  err: string;
  i, r: Integer;
begin
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;

  sgList.RowCount := 2;
  r := 1;
  for i := 0 to Length(B.Mats) - 1 do
    begin
      sgList.Cells[0, r] := B.Mats[i].Code;
      sgList.Cells[1, r] := B.Mats[i].Name_;
      sgList.Cells[2, r] := B.Mats[i].Spec;
      sgList.Cells[3, r] := CS_Kind_Text[Kind_Index(B.Mats[i].Kind_)];
      sgList.Cells[4, r] := CS_Src_Text[Src_Index(B.Mats[i].Src)];
      sgList.Cells[5, r] := B.Mats[i].Unit_;
      sgList.Cells[6, r] := Money(B.Mats[i].Std_Cost);
      sgList.Cells[7, r] := Qty_S(B.Mats[i].Low_Qty);
      if B.Mats[i].Enabled = 1 then
          sgList.Cells[8, r] := '启用'
      else
          sgList.Cells[8, r] := '停用';
      { The row number is not the record id, so the id rides along in the object
        slot where no user can edit it and no sort can scramble it. }
      sgList.Objects[0, r] := TObject(NativeInt(B.Mats[i].Id));
      Inc(r);
      sgList.RowCount := r + 1;
    end;
  Grid_Rows(sgList, r - 1);

  if (Keep_Row >= 1) and (Keep_Row < sgList.RowCount) then
      sgList.Row := Keep_Row
  else if sgList.RowCount > 1 then
      sgList.Row := 1;
  if sgList.RowCount > 1 then
      Load_Edit(sgList.Row);

  Say(Format('共 %d 个物料。选中一行可编辑，点“新增”开始录入新品种。', [Length(B.Mats)]));
end;

procedure TMat_Form.Load_Edit(Row_: Integer);
var
  B: TBook;
  err: string;
  i, mi: Integer;
  id: Int64;
begin
  if (Row_ < 1) or (Row_ >= sgList.RowCount) then
      exit;
  id := NativeInt(sgList.Objects[0, Row_]);
  FId := id;
  if not Load_Book(FDir, B, err) then
      exit;
  mi := Find_Mat(B, id);
  if mi < 0 then
      exit;
  edCode.Text := B.Mats[mi].Code;
  edName.Text := B.Mats[mi].Name_;
  edSpec.Text := B.Mats[mi].Spec;
  edUnit.Text := B.Mats[mi].Unit_;
  cbKind.ItemIndex := Kind_Index(B.Mats[mi].Kind_);
  cbSrc.ItemIndex := Src_Index(B.Mats[mi].Src);
  edCost.Text := Num4(B.Mats[mi].Std_Cost);
  edLow.Text := Num4(B.Mats[mi].Low_Qty);
  meMemo.Text := B.Mats[mi].Memo;
  chkEnabled.Checked := B.Mats[mi].Enabled = 1;
  { A made item's cost is owned by the roll-up; saying so here stops somebody
    from typing a number that the next roll-up will overwrite without warning. }
  if B.Mats[mi].Src = MS_MAKE then
    begin
      edCost.ReadOnly := True;
      edCost.Color := $00F2F2F2;
    end
  else
    begin
      edCost.ReadOnly := False;
      edCost.Color := clWhite;
    end;
end;

procedure TMat_Form.Clear_Edit;
begin
  FId := 0;
  edCode.Text := '';
  edName.Text := '';
  edSpec.Text := '';
  edUnit.Text := '件';
  cbKind.ItemIndex := 0;
  cbSrc.ItemIndex := 0;
  edCost.Text := '0.0000';
  edLow.Text := '0.0000';
  meMemo.Text := '';
  chkEnabled.Checked := True;
  edCost.ReadOnly := False;
  edCost.Color := clWhite;
  edCode.SetFocus;
end;

procedure TMat_Form.sgListSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if ARow >= 1 then
      Load_Edit(ARow);
end;

procedure TMat_Form.btnNewClick(Sender: TObject);
begin
  Clear_Edit;
  Say('正在新增物料：填好编码与名称后点“保存”。');
end;

procedure TMat_Form.btnSaveClick(Sender: TObject);
var
  m: TMat;
  err, ok: string;
  row: Integer;
begin
  m.Id := FId;
  m.Code := Trim(edCode.Text);
  m.Name_ := Trim(edName.Text);
  m.Spec := Trim(edSpec.Text);
  m.Unit_ := Trim(edUnit.Text);
  if m.Unit_ = '' then
      m.Unit_ := '件';
  m.Kind_ := CS_Kind_Code[Max(0, cbKind.ItemIndex)];
  m.Src := CS_Src_Code[Max(0, cbSrc.ItemIndex)];
  m.Std_Cost := StrToFloatDef(edCost.Text, 0);
  m.Low_Qty := StrToFloatDef(edLow.Text, 0);
  m.Memo := Trim(meMemo.Text);
  if chkEnabled.Checked then
      m.Enabled := 1
  else
      m.Enabled := 0;

  if not Save_Mat(FDir, m, err, ok) then
    begin
      Say(err, True);
      exit;
    end;
  row := sgList.Row;
  Refresh_List(row);
  Say(ok);
end;

procedure TMat_Form.btnToggleClick(Sender: TObject);
var
  err: string;
  id: Int64;
  en: Boolean;
begin
  if FId <= 0 then
    begin
      Say('先选中一个物料。', True);
      exit;
    end;
  id := FId;
  en := not chkEnabled.Checked;
  if not Set_Mat_Enabled(FDir, id, en, err) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_List(sgList.Row);
  if en then
      Say('已启用。')
  else
      Say('已停用：停用后不能再被新订单引用，但历史单据保留。');
end;

end.

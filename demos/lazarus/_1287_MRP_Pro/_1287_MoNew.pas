unit _1287_MoNew;

{ 生产订单录入台 - turning a demand into an order.

  The desk shows what the order will consume before it exists. Pick a product and
  a quantity and the two grids below fill in: what the recipe says per unit,
  scaled to the quantity, next to what the store actually holds, so the shortage
  is visible while the planner is still typing rather than after the order is
  released and the store refuses to hand anything over.

  Creating the order copies the recipe and the routing into it. From that moment
  the order is priced and consumed by its own snapshot, which is why the preview
  is labelled 预计 and the order's own cost is the truth.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL, layout from _1287_MoNew.lfm. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TMoNew_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlForm: TPanel;
    lblMat: TLabel;
    cbMat: TComboBox;
    lblQty: TLabel;
    edQty: TEdit;
    lblDay: TLabel;
    edDay: TEdit;
    lblDue: TLabel;
    edDue: TEdit;
    lblMemo: TLabel;
    edMemo: TEdit;
    btnCreate: TButton;
    lblCostCap: TLabel;
    pnlPreview: TPanel;
    lblCompCap: TLabel;
    sgComp: TStringGrid;
    sgOps: TStringGrid;
    lblOpsCap: TLabel;
    pnlList: TPanel;
    lblListCap: TLabel;
    sgDraft: TStringGrid;
    btnRelease: TButton;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure cbMatChange(Sender: TObject);
    procedure edQtyChange(Sender: TObject);
    procedure btnCreateClick(Sender: TObject);
    procedure btnReleaseClick(Sender: TObject);
    procedure sgDraftSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
  private
    FDir: string;
    FLast_Id: Int64;
    procedure Fill_Mats;
    procedure Refresh_Drafts(Keep_Row: Integer = -1);
    procedure Recalc_Preview;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string write FDir;
  end;

procedure Show_Mo_New(const Dir_: string);

var
  MoNew_Form: TMoNew_Form;

implementation

{$R *.lfm}

procedure Show_Mo_New(const Dir_: string);
begin
  if MoNew_Form = nil then
      Application.CreateForm(TMoNew_Form, MoNew_Form);
  MoNew_Form.Dir_ := Dir_;
  MoNew_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      MoNew_Form.PopupParent := Application.MainForm;
  MoNew_Form.Show;
  MoNew_Form.BringToFront;
  MoNew_Form.SetFocus;
end;

procedure TMoNew_Form.FormCreate(Sender: TObject);
begin
  FLast_Id := 0;
  sgComp.Cells[0, 0] := '组件编码';
  sgComp.Cells[1, 0] := '组件名称';
  sgComp.Cells[2, 0] := '单位用量';
  sgComp.Cells[3, 0] := '损耗%';
  sgComp.Cells[4, 0] := '需求量';
  sgComp.Cells[5, 0] := '库存';
  sgComp.Cells[6, 0] := '缺口';

  sgOps.Cells[0, 0] := '工序号';
  sgOps.Cells[1, 0] := '工序名称';
  sgOps.Cells[2, 0] := '工作中心';
  sgOps.Cells[3, 0] := '计划工时(分)';
  sgOps.Cells[4, 0] := '小时费率';
  sgOps.Cells[5, 0] := '预计人工';

  sgDraft.Cells[0, 0] := '单号';
  sgDraft.Cells[1, 0] := '物料';
  sgDraft.Cells[2, 0] := '数量';
  sgDraft.Cells[3, 0] := '状态';

  { One line by design: the hint label is 29 px high at 12 pt, and a caption that
    needs a second line is clipped instead of growing the label. }
  lblHint.Caption := '用途：下达新生产订单。选成品、填数量，下方即时显示用料、工时与缺料；' +
    '点“建立订单”生成草稿，再选中草稿点“下达”。';
  Fit_Forms_On_Resize(Self);
end;

procedure TMoNew_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  edDay.Text := Today_S;
  edDue.Text := Today_S;
  if edQty.Text = '' then
      edQty.Text := '1';
  Fill_Mats;
  Refresh_Drafts;
  Recalc_Preview;
  { An empty picker that still holds the focus paints as a solid blue block and
    reads like a broken control. Name the state in the box and leave the focus
    on the button that will never refuse a click. }
  if cbMat.Items.Count = 0 then
    begin
      ActiveControl := btnCreate;
    end;
end;

procedure TMoNew_Form.FormDestroy(Sender: TObject);
begin
  MoNew_Form := nil;
end;

procedure TMoNew_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TMoNew_Form.Fill_Mats;
var
  B: TBook;
  err: string;
  i, keep: Integer;
begin
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  keep := cbMat.ItemIndex;
  cbMat.Items.BeginUpdate;
  try
    cbMat.Items.Clear;
    for i := 0 to Length(B.Mats) - 1 do
      if (B.Mats[i].Enabled = 1) and (B.Mats[i].Src = MS_MAKE) then
          cbMat.Items.AddObject(B.Mats[i].Code + '  ' + B.Mats[i].Name_,
            TObject(NativeInt(B.Mats[i].Id)));
  finally
    cbMat.Items.EndUpdate;
  end;
  if (keep >= 0) and (keep < cbMat.Items.Count) then
      cbMat.ItemIndex := keep
  else if cbMat.Items.Count > 0 then
      cbMat.ItemIndex := 0;

  { An empty picker is the first thing a new user meets, and a silent empty
    combo explains nothing. Say which two windows fill it, in the order they
    have to be used. }
  if cbMat.Items.Count = 0 then
    begin
      Say('还没有可生产的成品：先到「物料档案」新建一个来源为“自制”的物料，' +
        '再到「BOM 维护」为它建配方并勾选启用，然后回到本窗口。', True);
      lblCostCap.Caption := '预计成本：尚无可生产成品（先建成品物料与 BOM）';
    end;
end;

procedure TMoNew_Form.Refresh_Drafts(Keep_Row: Integer);
var
  B: TBook;
  err: string;
  i, r, mi: Integer;
begin
  if not Load_Book(FDir, B, err) then
      exit;
  sgDraft.RowCount := 2;
  r := 1;
  { Newest first: the order just created is the one the planner wants to release,
    and scrolling to the bottom to find it would be a daily annoyance. }
  for i := Length(B.Mos) - 1 downto 0 do
    begin
      if B.Mos[i].St <> MO_DRAFT then
          Continue;
      mi := Find_Mat(B, B.Mos[i].Mat_Id);
      sgDraft.Cells[0, r] := B.Mos[i].No_;
      if mi >= 0 then
          sgDraft.Cells[1, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_
      else
          sgDraft.Cells[1, r] := '（物料已删除）';
      sgDraft.Cells[2, r] := Qty_S(B.Mos[i].Qty);
      sgDraft.Cells[3, r] := '草稿';
      sgDraft.Objects[0, r] := TObject(NativeInt(B.Mos[i].Id));
      Inc(r);
      sgDraft.RowCount := r + 1;
    end;
  Grid_Rows(sgDraft, r - 1);
  if (Keep_Row >= 1) and (Keep_Row < sgDraft.RowCount) then
      sgDraft.Row := Keep_Row
  else if sgDraft.RowCount > 1 then
      sgDraft.Row := 1;
  lblListCap.Caption := Format('待下达草稿（%d 单）', [r - 1]);
end;

procedure TMoNew_Form.Recalc_Preview;
var
  B: TBook;
  err: string;
  i, bi, ri, wi, mi: Integer;
  mat_id: Int64;
  qty, scale, need, avail, gap, mat_c, op_c, unit_c, mins, rate: Double;
  r, k: Integer;
begin
  Grid_Rows(sgComp, 0);
  Grid_Rows(sgOps, 0);
  lblCostCap.Caption := '预计成本：—';
  if cbMat.ItemIndex < 0 then
    begin
      { Same guidance as Fill_Mats: this runs last on every show, so it must not
        erase the reason the picker is empty. }
      if cbMat.Items.Count = 0 then
          lblCostCap.Caption := '预计成本：尚无可生产成品（先建成品物料与 BOM）';
      exit;
    end;
  mat_id := NativeInt(cbMat.Items.Objects[cbMat.ItemIndex]);
  qty := StrToFloatDef(edQty.Text, 0);
  if qty <= 0 then
    begin
      lblCostCap.Caption := '预计成本：数量必须大于 0';
      exit;
    end;
  if not Load_Book(FDir, B, err) then
      exit;

  bi := Bom_Of(B, mat_id);
  if bi < 0 then
    begin
      lblCostCap.Caption := '预计成本：该物料还没有启用的 BOM，无法生产';
      exit;
    end;
  scale := qty / B.Boms[bi].Qty;

  { Components, scaled and compared with the shelf. Only RM counts as available:
    stock already in WIP belongs to another order. }
  r := 1;
  for i := 0 to Length(B.Bom_Lines) - 1 do
    if B.Bom_Lines[i].Bom_Id = B.Boms[bi].Id then
      begin
        mi := Find_Mat(B, B.Bom_Lines[i].Mat_Id);
        if mi < 0 then
            Continue;
        need := R2(B.Bom_Lines[i].Qty * (1 + B.Bom_Lines[i].Loss / 100) * scale);
        avail := Qty_On(B, B.Bom_Lines[i].Mat_Id, WH_RM);
        gap := need - avail;
        if gap < 0 then
            gap := 0;
        { LCL's grid refuses a cell outside RowCount instead of growing itself. }
        if sgComp.RowCount <= r then
            sgComp.RowCount := r + 2;
        sgComp.Cells[0, r] := B.Mats[mi].Code;
        sgComp.Cells[1, r] := B.Mats[mi].Name_;
        sgComp.Cells[2, r] := Qty_S(B.Bom_Lines[i].Qty);
        sgComp.Cells[3, r] := Qty_S(B.Bom_Lines[i].Loss);
        sgComp.Cells[4, r] := Qty_S(need);
        sgComp.Cells[5, r] := Qty_S(avail);
        sgComp.Cells[6, r] := Qty_S(gap);
        Inc(r);
        sgComp.RowCount := r + 1;
      end;

  ri := Route_Of(B, mat_id);
  r := 1;
  mins := 0;
  if ri >= 0 then
    for i := 0 to Length(B.Ops) - 1 do
      if B.Ops[i].Route_Id = B.Routes[ri].Id then
        begin
          wi := Find_Wc(B, B.Ops[i].Wc_Id);
          rate := 0;
          if wi >= 0 then
              rate := B.Wcs[wi].Rate;
          mins := B.Ops[i].Setup_Min + B.Ops[i].Run_Min * qty;
          { LCL's grid refuses a cell outside RowCount instead of growing itself. }
          if sgOps.RowCount <= r then
              sgOps.RowCount := r + 2;
          sgOps.Cells[0, r] := IntToStr(B.Ops[i].Seq);
          sgOps.Cells[1, r] := B.Ops[i].Name_;
          if wi >= 0 then
              sgOps.Cells[2, r] := B.Wcs[wi].Code
          else
              sgOps.Cells[2, r] := '?';
          sgOps.Cells[3, r] := Qty_S(mins);
          sgOps.Cells[4, r] := Money(rate);
          sgOps.Cells[5, r] := Money(mins / 60 * rate);
          Inc(r);
          sgOps.RowCount := r + 1;
        end;

  unit_c := Bom_Unit_Cost(B, B.Boms[bi].Id, mat_c, op_c);
  lblCostCap.Caption := Format('预计成本：单位 %s 元（材料 %s + 工序 %s），本单合计 %s 元',
    [Money(unit_c), Money(mat_c), Money(op_c), Money(unit_c * qty)]);

  k := 0;
  for i := 1 to sgComp.RowCount - 1 do
    if StrToFloatDef(sgComp.Cells[6, i], 0) > 0.0001 then
        Inc(k);
  if k > 0 then
      Say(Format('注意：本单有 %d 种物料库存不足，下达后无法全额领料。', [k]), True)
  else
      Say('用料齐套，可直接建立订单并下达。');
end;

procedure TMoNew_Form.cbMatChange(Sender: TObject);
begin
  Recalc_Preview;
end;

procedure TMoNew_Form.edQtyChange(Sender: TObject);
begin
  { Recalculating on every keystroke is cheap here (a few hundred rows at most)
    and it keeps the shortage warning honest while the number is still being
    typed. }
  Recalc_Preview;
end;

procedure TMoNew_Form.btnCreateClick(Sender: TObject);
var
  err, no: string;
  id: Int64;
  qty: Double;
  mat_id: Int64;
  day_, due: string;
begin
  if cbMat.ItemIndex < 0 then
    begin
      Say('先选择要生产的成品。', True);
      exit;
    end;
  mat_id := NativeInt(cbMat.Items.Objects[cbMat.ItemIndex]);
  qty := StrToFloatDef(edQty.Text, 0);
  day_ := Trim(edDay.Text);
  if day_ = '' then
      day_ := Today_S;
  due := Trim(edDue.Text);
  if due = '' then
      due := day_;
  if not Mo_Create(FDir, mat_id, qty, day_, due, MS_MAKE, Trim(edMemo.Text), id, no, err) then
    begin
      Say(err, True);
      exit;
    end;
  FLast_Id := id;
  Refresh_Drafts;
  Refresh_Drafts(sgDraft.Row);
  Say(Format('已建立草稿 %s（内部号 %d）。确认无误后在右侧选中它并点“下达”。', [no, id]));
end;

procedure TMoNew_Form.btnReleaseClick(Sender: TObject);
var
  err: string;
  id: Int64;
  row: Integer;
begin
  if (sgDraft.Row < 1) or (sgDraft.Row >= sgDraft.RowCount) then
    begin
      Say('先在右侧选一张草稿订单。', True);
      exit;
    end;
  id := NativeInt(sgDraft.Objects[0, sgDraft.Row]);
  row := sgDraft.Row;
  Say('正在下达生产订单…');
  if not Mo_Release(FDir, id, err) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_Drafts;
  Say(Format('订单已下达（内部号 %d），车间可以领料了。', [id]));
end;

procedure TMoNew_Form.sgDraftSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
var
  B: TBook;
  err: string;
  mi: Integer;
  id: Int64;
begin
  if ARow < 1 then
      exit;
  id := NativeInt(sgDraft.Objects[0, ARow]);
  if not Load_Book(FDir, B, err) then
      exit;
  mi := Find_Mo(B, id);
  if mi < 0 then
      exit;
  { Selecting a draft shows the quantity it was created with, so the desk can be
    used to check an order before releasing it. }
  edQty.Text := Qty_S(B.Mos[mi].Qty);
  edDue.Text := B.Mos[mi].Due_Day;
  edMemo.Text := B.Mos[mi].Memo;
  Recalc_Preview;
end;

end.

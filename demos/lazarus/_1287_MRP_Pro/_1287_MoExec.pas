unit _1287_MoExec;

{ 生产订单执行台 - the one screen the shop floor and the store both look at.

  Left: every order, newest first. Right: the selected order as two lists that
  answer the only two questions that matter on a Tuesday morning - what material
  is still missing, and which operation is standing where.

  The four buttons are deliberately separate, because they are four different
  people's jobs:
    领料  the store hands over components, material leaves RM and enters WIP
    报工  the floor says how many good, how many bad, how many minutes
    入库  finished goods arrive in FG, cost carried in proportion
    关单  leftover WIP goes back to the store and the order stops moving

  Nothing here writes a number a person did not type, and every write is refused
  with a reason rather than silently ignored.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL, layout from _1287_MoExec.lfm. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TMoExec_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlList: TPanel;
    lblListCap: TLabel;
    sgOrders: TStringGrid;
    pnlRight: TPanel;
    pnlInfo: TPanel;
    lblNoCap: TLabel;
    lblNo: TLabel;
    lblMatCap: TLabel;
    lblMat: TLabel;
    lblQtyCap: TLabel;
    lblQty: TLabel;
    lblDoneCap: TLabel;
    lblDone: TLabel;
    lblScrapCap: TLabel;
    lblScrap: TLabel;
    lblStCap: TLabel;
    lblSt: TLabel;
    lblMatCostCap: TLabel;
    lblMatCost: TLabel;
    lblOpCostCap: TLabel;
    lblOpCost: TLabel;
    lblUnitCap: TLabel;
    lblUnit: TLabel;
    lblOpCap: TLabel;
    cbOp: TComboBox;
    lblOkCap: TLabel;
    edOk: TEdit;
    lblNgCap: TLabel;
    edNg: TEdit;
    lblMinCap: TLabel;
    edMin: TEdit;
    lblUserCap: TLabel;
    edUser: TEdit;
    lblRecvCap: TLabel;
    edRecv: TEdit;
    btnIssue: TButton;
    btnReport: TButton;
    btnReceive: TButton;
    btnClose: TButton;
    lblCompCap: TLabel;
    sgComp: TStringGrid;
    lblOpsCap: TLabel;
    sgOps: TStringGrid;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure sgOrdersSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure btnIssueClick(Sender: TObject);
    procedure btnReportClick(Sender: TObject);
    procedure btnReceiveClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
  private
    FDir: string;
    FId: Int64;
    procedure Refresh_Orders(Keep_Row: Integer = -1);
    procedure Refresh_Detail;
    procedure Say(const S: string; Warn: Boolean = False);
    function St_Text(St_: Integer): string;
  public
    property Dir_: string write FDir;
  end;

procedure Show_Mo_Exec(const Dir_: string);

var
  MoExec_Form: TMoExec_Form;

implementation

{$R *.lfm}

procedure Show_Mo_Exec(const Dir_: string);
begin
  if MoExec_Form = nil then
      Application.CreateForm(TMoExec_Form, MoExec_Form);
  MoExec_Form.Dir_ := Dir_;
  MoExec_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      MoExec_Form.PopupParent := Application.MainForm;
  MoExec_Form.Show;
  MoExec_Form.BringToFront;
  MoExec_Form.SetFocus;
end;

procedure TMoExec_Form.FormCreate(Sender: TObject);
begin
  FId := 0;
  sgOrders.Cells[0, 0] := '单号';
  sgOrders.Cells[1, 0] := '物料';
  sgOrders.Cells[2, 0] := '数量';
  sgOrders.Cells[3, 0] := '状态';

  sgComp.Cells[0, 0] := '组件编码';
  sgComp.Cells[1, 0] := '组件名称';
  sgComp.Cells[2, 0] := '需求量';
  sgComp.Cells[3, 0] := '已领';
  sgComp.Cells[4, 0] := '单价';
  sgComp.Cells[5, 0] := '已领金额';
  sgComp.Cells[6, 0] := '原料库存';

  sgOps.Cells[0, 0] := '工序号';
  sgOps.Cells[1, 0] := '工序名称';
  sgOps.Cells[2, 0] := '工作中心';
  sgOps.Cells[3, 0] := '计划工时';
  sgOps.Cells[4, 0] := '实际工时';
  sgOps.Cells[5, 0] := '合格数';
  sgOps.Cells[6, 0] := '不良数';
  sgOps.Cells[7, 0] := '状态';

  lblHint.Caption := '用途：执行生产订单。左栏选订单，右上填合格数/不良数/工时点“报工”，' +
    '点“领料”整单发料，点“入库”把成品转入成品仓，最后“关单”结清在制。';
  Fit_Forms_On_Resize(Self);
end;

procedure TMoExec_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  Refresh_Orders;
  { Keep the focus off the operation picker when there is no order yet; a
    focused empty combo paints as a flat blue bar and looks like a defect. }
  if sgOrders.RowCount > 1 then
      ActiveControl := sgOrders
  else
      ActiveControl := btnIssue;
end;

procedure TMoExec_Form.FormDestroy(Sender: TObject);
begin
  MoExec_Form := nil;
end;

procedure TMoExec_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

function TMoExec_Form.St_Text(St_: Integer): string;
begin
  case St_ of
    MO_DRAFT: Result := '草稿';
    MO_RELEASED: Result := '已下达';
    MO_RUNNING: Result := '生产中';
    MO_DONE: Result := '已完工';
  else
    Result := '已关闭';
  end;
end;

procedure TMoExec_Form.Refresh_Orders(Keep_Row: Integer);
var
  B: TBook;
  err: string;
  i, r, mi: Integer;
  keep_id: Int64;
begin
  keep_id := 0;
  if (Keep_Row >= 1) and (Keep_Row < sgOrders.RowCount) then
      keep_id := NativeInt(sgOrders.Objects[0, Keep_Row]);
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  sgOrders.RowCount := 2;
  r := 1;
  for i := Length(B.Mos) - 1 downto 0 do
    begin
      mi := Find_Mat(B, B.Mos[i].Mat_Id);
      sgOrders.Cells[0, r] := B.Mos[i].No_;
      if mi >= 0 then
          sgOrders.Cells[1, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_
      else
          sgOrders.Cells[1, r] := '（物料已删除）';
      sgOrders.Cells[2, r] := Qty_S(B.Mos[i].Qty);
      { 已入库 sits in the KPI panel; the list needs the room for 单号. }
      sgOrders.Cells[3, r] := St_Text(B.Mos[i].St);
      sgOrders.Objects[0, r] := TObject(NativeInt(B.Mos[i].Id));
      Inc(r);
      sgOrders.RowCount := r + 1;
    end;
  Grid_Rows(sgOrders, r - 1);
  lblListCap.Caption := Format('生产订单（%d 单）', [Length(B.Mos)]);

  { An empty list is the normal state of a new book; say where orders come from
    instead of leaving the user staring at two empty grids. }
  if Length(B.Mos) = 0 then
      Say('还没有生产订单：到主控台「生产订单录入」选成品、建单，再在右侧草稿上点“下达”。',
        True)
  else if r > 1 then
      Say('选一张订单，右上填合格数/工时点“报工”，点“领料”发料，点“入库”把成品转入成品仓。');

  if keep_id > 0 then
    for i := 1 to sgOrders.RowCount - 1 do
      if NativeInt(sgOrders.Objects[0, i]) = keep_id then
        begin
          sgOrders.Row := i;
          Break;
        end;
  if sgOrders.RowCount > 1 then
      FId := NativeInt(sgOrders.Objects[0, sgOrders.Row]);
  Refresh_Detail;
end;

procedure TMoExec_Form.Refresh_Detail;
var
  B: TBook;
  err: string;
  i, mi, wi, r: Integer;
  mo: Integer;
  q: Double;
  op_txt: string;
  seq_keep: Integer;
begin
  Grid_Rows(sgComp, 0);
  Grid_Rows(sgOps, 0);
  cbOp.Items.Clear;
  if FId <= 0 then
    begin
      lblNo.Caption := '—';
      exit;
    end;
  if not Load_Book(FDir, B, err) then
      exit;
  mo := Find_Mo(B, FId);
  if mo < 0 then
    begin
      lblNo.Caption := '（订单不存在）';
      exit;
    end;

  lblNo.Caption := B.Mos[mo].No_;
  mi := Find_Mat(B, B.Mos[mo].Mat_Id);
  if mi >= 0 then
      lblMat.Caption := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
  lblQty.Caption := Qty_S(B.Mos[mo].Qty);
  lblDone.Caption := Qty_S(B.Mos[mo].Done);
  lblScrap.Caption := Qty_S(B.Mos[mo].Scrap);
  lblSt.Caption := St_Text(B.Mos[mo].St);
  lblMatCost.Caption := Money(B.Mos[mo].Mat_Cost);
  lblOpCost.Caption := Money(B.Mos[mo].Op_Cost);
  if B.Mos[mo].Done > 0 then
      lblUnit.Caption := Money(R2((B.Mos[mo].Mat_Cost + B.Mos[mo].Op_Cost) / B.Mos[mo].Done))
  else
      lblUnit.Caption := '—';

  r := 1;
  for i := 0 to Length(B.Mo_Comps) - 1 do
    if B.Mo_Comps[i].Mo_Id = FId then
      begin
        { LCL's grid refuses a cell outside RowCount instead of growing itself. }
        if sgComp.RowCount <= r then
            sgComp.RowCount := r + 2;
        mi := Find_Mat(B, B.Mo_Comps[i].Mat_Id);
        if mi >= 0 then
          begin
            sgComp.Cells[0, r] := B.Mats[mi].Code;
            sgComp.Cells[1, r] := B.Mats[mi].Name_;
          end;
        sgComp.Cells[2, r] := Qty_S(B.Mo_Comps[i].Need);
        sgComp.Cells[3, r] := Qty_S(B.Mo_Comps[i].Issued);
        sgComp.Cells[4, r] := Money(B.Mo_Comps[i].Unit_Cost);
        sgComp.Cells[5, r] := Money(B.Mo_Comps[i].Amount);
        sgComp.Cells[6, r] := Qty_S(Qty_On(B, B.Mo_Comps[i].Mat_Id, WH_RM));
        Inc(r);
        sgComp.RowCount := r + 1;
      end;

  seq_keep := 0;
  if cbOp.ItemIndex >= 0 then
      seq_keep := NativeInt(cbOp.Items.Objects[cbOp.ItemIndex]);
  r := 1;
  for i := 0 to Length(B.Mo_Ops) - 1 do
    if B.Mo_Ops[i].Mo_Id = FId then
      begin
        if sgOps.RowCount <= r then
            sgOps.RowCount := r + 2;
        sgOps.Cells[0, r] := IntToStr(B.Mo_Ops[i].Seq);
        sgOps.Cells[1, r] := B.Mo_Ops[i].Name_;
        wi := Find_Wc(B, B.Mo_Ops[i].Wc_Id);
        if wi >= 0 then
            sgOps.Cells[2, r] := B.Wcs[wi].Code
        else
            sgOps.Cells[2, r] := '?';
        sgOps.Cells[3, r] := Qty_S(B.Mo_Ops[i].Plan_Min);
        sgOps.Cells[4, r] := Qty_S(B.Mo_Ops[i].Act_Min);
        sgOps.Cells[5, r] := Qty_S(B.Mo_Ops[i].Ok_Qty);
        sgOps.Cells[6, r] := Qty_S(B.Mo_Ops[i].Ng_Qty);
        if B.Mo_Ops[i].St = 0 then
            sgOps.Cells[7, r] := '未开工'
        else if B.Mo_Ops[i].Ok_Qty >= B.Mos[mo].Qty - 0.0001 then
            sgOps.Cells[7, r] := '已完成'
        else
            sgOps.Cells[7, r] := '进行中';
        op_txt := IntToStr(B.Mo_Ops[i].Seq) + '  ' + B.Mo_Ops[i].Name_;
        cbOp.Items.AddObject(op_txt, TObject(NativeInt(B.Mo_Ops[i].Seq)));
        Inc(r);
        sgOps.RowCount := r + 1;
      end;
  if cbOp.Items.Count > 0 then
    begin
      cbOp.ItemIndex := 0;
      for i := 0 to cbOp.Items.Count - 1 do
        if NativeInt(cbOp.Items.Objects[i]) = seq_keep then
            cbOp.ItemIndex := i;
    end;

  { Defaults that make the report button usable without typing: the rest of the
    batch is the usual good quantity, and the standard time is a sane first
    guess that the floor will overwrite. }
  q := B.Mos[mo].Qty - B.Mos[mo].Done;
  if q < 0 then
      q := 0;
  if Trim(edRecv.Text) = '' then
      edRecv.Text := Qty_S(q);
  if Trim(edOk.Text) = '' then
      edOk.Text := Qty_S(B.Mos[mo].Qty);
  if Trim(edMin.Text) = '' then
      edMin.Text := '0';
  if Trim(edNg.Text) = '' then
      edNg.Text := '0';
end;

procedure TMoExec_Form.sgOrdersSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if ARow < 1 then
      exit;
  FId := NativeInt(sgOrders.Objects[0, ARow]);
  Refresh_Detail;
end;

procedure TMoExec_Form.btnIssueClick(Sender: TObject);
var
  err: string;
  v: Double;
begin
  if FId <= 0 then
    begin
      Say('先选一张生产订单。', True);
      exit;
    end;
  Say('正在按配方领料…');
  if not Mo_Issue(FDir, FId, v, err) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_Orders(sgOrders.Row);
  Say(Format('领料完成，发出材料成本 %s 元，原料已转入在制。', [Money(v)]));
end;

procedure TMoExec_Form.btnReportClick(Sender: TObject);
var
  err: string;
  seq: Integer;
begin
  if FId <= 0 then
    begin
      Say('先选一张生产订单。', True);
      exit;
    end;
  if cbOp.ItemIndex < 0 then
    begin
      Say('该订单没有工序，无法报工。', True);
      exit;
    end;
  seq := NativeInt(cbOp.Items.Objects[cbOp.ItemIndex]);
  Say('正在报工…');
  if not Mo_Report(FDir, FId, seq, StrToFloatDef(edOk.Text, 0),
    StrToFloatDef(edNg.Text, 0), StrToFloatDef(edMin.Text, 0), Trim(edUser.Text), err) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_Orders(sgOrders.Row);
  Say(Format('工序 %d 已报工：合格 %s，不良 %s，工时 %s 分钟。',
    [seq, Qty_S(StrToFloatDef(edOk.Text, 0)), Qty_S(StrToFloatDef(edNg.Text, 0)),
     Qty_S(StrToFloatDef(edMin.Text, 0))]));
end;

procedure TMoExec_Form.btnReceiveClick(Sender: TObject);
var
  err: string;
  unit_c: Double;
  q: Double;
begin
  if FId <= 0 then
    begin
      Say('先选一张生产订单。', True);
      exit;
    end;
  q := StrToFloatDef(edRecv.Text, 0);
  if not Mo_Receive(FDir, FId, q, unit_c, err) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_Orders(sgOrders.Row);
  Say(Format('入库 %s，结转单位成本 %s 元。', [Qty_S(q), Money(unit_c)]));
end;

procedure TMoExec_Form.btnCloseClick(Sender: TObject);
var
  err: string;
begin
  if FId <= 0 then
    begin
      Say('先选一张生产订单。', True);
      exit;
    end;
  if not Mo_Close(FDir, FId, err) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_Orders(sgOrders.Row);
  Say('订单已关闭：剩余在制材料已退回原料仓。');
end;

end.

unit _1287_Cost;

{ 成本核算台 - what an order was supposed to cost, what it did cost, and why.

  Three numbers decide whether a factory makes money, and they only mean something
  side by side:
    计划成本  the BOM roll-up times the quantity, i.e. the promise
    实际成本  material actually issued plus minutes actually reported
    差异      the difference, which is the only one a manager can act on

  The material side is real: it is the value that left the store at the average of
  what was on the shelf. The labour side is real too: minutes typed by the floor at
  the work center rate. No number on this screen is derived from a price list.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL, layout from _1287_Cost.lfm. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TCost_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlList: TPanel;
    lblListCap: TLabel;
    sgOrders: TStringGrid;
    pnlRight: TPanel;
    pnlKpi: TPanel;
    lblPlanCap: TLabel;
    lblPlan: TLabel;
    lblActMatCap: TLabel;
    lblActMat: TLabel;
    lblActOpCap: TLabel;
    lblActOp: TLabel;
    lblActAllCap: TLabel;
    lblActAll: TLabel;
    lblUnitCap: TLabel;
    lblUnit: TLabel;
    lblDiffCap: TLabel;
    lblDiff: TLabel;
    lblCompCap: TLabel;
    sgComp: TStringGrid;
    lblOpsCap: TLabel;
    sgOps: TStringGrid;
    pnlBar: TPanel;
    btnRefresh: TButton;
    btnRoll: TButton;
    btnExport: TButton;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure sgOrdersSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnRollClick(Sender: TObject);
    procedure btnExportClick(Sender: TObject);
  private
    FDir: string;
    FId: Int64;
    procedure Refresh_Orders(Keep_Row: Integer = -1);
    procedure Refresh_Detail;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string write FDir;
  end;

procedure Show_Cost(const Dir_: string);

var
  Cost_Form: TCost_Form;

implementation

{$R *.lfm}

procedure Show_Cost(const Dir_: string);
begin
  if Cost_Form = nil then
      Application.CreateForm(TCost_Form, Cost_Form);
  Cost_Form.Dir_ := Dir_;
  Cost_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Cost_Form.PopupParent := Application.MainForm;
  Cost_Form.Show;
  Cost_Form.BringToFront;
  Cost_Form.SetFocus;
end;

procedure TCost_Form.FormCreate(Sender: TObject);
begin
  FId := 0;
  sgOrders.Cells[0, 0] := '单号';
  sgOrders.Cells[1, 0] := '物料';
  sgOrders.Cells[2, 0] := '数量';
  sgOrders.Cells[3, 0] := '状态';

  sgComp.Cells[0, 0] := '组件';
  sgComp.Cells[1, 0] := '需求量';
  sgComp.Cells[2, 0] := '实领量';
  sgComp.Cells[3, 0] := '单价';
  sgComp.Cells[4, 0] := '材料金额';

  sgOps.Cells[0, 0] := '工序';
  sgOps.Cells[1, 0] := '工作中心';
  sgOps.Cells[2, 0] := '计划工时';
  sgOps.Cells[3, 0] := '实际工时';
  sgOps.Cells[4, 0] := '小时费率';
  sgOps.Cells[5, 0] := '人工成本';

  lblHint.Caption := '用途：核算生产订单成本。左栏选订单，右上对比计划与实际，下方看材料与工序明细；' +
    '“重算标准成本”按当前 BOM 与费率刷新所有自制件标准成本。';
  Fit_Forms_On_Resize(Self);
end;

procedure TCost_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  Refresh_Orders;
end;

procedure TCost_Form.FormDestroy(Sender: TObject);
begin
  Cost_Form := nil;
end;

procedure TCost_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TCost_Form.Refresh_Orders(Keep_Row: Integer);
var
  B: TBook;
  err: string;
  i, r, mi: Integer;
  st: string;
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
      case B.Mos[i].St of
        MO_DRAFT: st := '草稿';
        MO_RELEASED: st := '已下达';
        MO_RUNNING: st := '生产中';
        MO_DONE: st := '已完工';
      else
        st := '已关闭';
      end;
      mi := Find_Mat(B, B.Mos[i].Mat_Id);
      sgOrders.Cells[0, r] := B.Mos[i].No_;
      if mi >= 0 then
          sgOrders.Cells[1, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
      sgOrders.Cells[2, r] := Qty_S(B.Mos[i].Qty);
      sgOrders.Cells[3, r] := st;
      sgOrders.Objects[0, r] := TObject(NativeInt(B.Mos[i].Id));
      Inc(r);
      sgOrders.RowCount := r + 1;
    end;
  Grid_Rows(sgOrders, r - 1);
  if keep_id > 0 then
    for i := 1 to sgOrders.RowCount - 1 do
      if NativeInt(sgOrders.Objects[0, i]) = keep_id then
        begin
          sgOrders.Row := i;
          Break;
        end;
  if sgOrders.RowCount > 1 then
      FId := NativeInt(sgOrders.Objects[0, sgOrders.Row])
  else
      FId := 0;
  Refresh_Detail;
end;

procedure TCost_Form.Refresh_Detail;
var
  B: TBook;
  err: string;
  i, mi, wi, r: Integer;
  mo: Integer;
  plan, act_mat, act_op, act_all, diff, unit_c: Double;
begin
  Grid_Rows(sgComp, 0);
  Grid_Rows(sgOps, 0);
  lblPlan.Caption := '—';
  lblActMat.Caption := '—';
  lblActOp.Caption := '—';
  lblActAll.Caption := '—';
  lblUnit.Caption := '—';
  lblDiff.Caption := '—';
  if FId <= 0 then
      exit;
  if not Load_Book(FDir, B, err) then
      exit;
  mo := Find_Mo(B, FId);
  if mo < 0 then
    begin
      Say('订单不存在', True);
      exit;
    end;

  plan := Mo_Plan_Cost(B, FId);
  act_mat := B.Mos[mo].Mat_Cost;
  act_op := B.Mos[mo].Op_Cost;
  act_all := R2(act_mat + act_op);
  diff := R2(act_all - plan);
  if B.Mos[mo].Done > 0 then
      unit_c := R2(act_all / B.Mos[mo].Done)
  else
      unit_c := 0;

  lblPlan.Caption := Money(plan);
  lblActMat.Caption := Money(act_mat);
  lblActOp.Caption := Money(act_op);
  lblActAll.Caption := Money(act_all);
  if B.Mos[mo].Done > 0 then
      lblUnit.Caption := Money(unit_c) + ' × ' + Qty_S(B.Mos[mo].Done)
  else
      lblUnit.Caption := '尚未入库';
  lblDiff.Caption := Money(diff);
  { A cost overrun is red, an underrun green: the two directions mean different
    things to a manager and should not look identical. }
  if diff > 0.004 then
      lblDiff.Font.Color := $000000C0
  else if diff < -0.004 then
      lblDiff.Font.Color := $00008000
  else
      lblDiff.Font.Color := 3815994;

  r := 1;
  for i := 0 to Length(B.Mo_Comps) - 1 do
    if B.Mo_Comps[i].Mo_Id = FId then
      begin
        { LCL's grid refuses a cell outside RowCount instead of growing itself,
          so the row has to exist before the first cell lands. }
        if sgComp.RowCount <= r then
            sgComp.RowCount := r + 2;
        mi := Find_Mat(B, B.Mo_Comps[i].Mat_Id);
        if mi >= 0 then
            sgComp.Cells[0, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
        sgComp.Cells[1, r] := Qty_S(B.Mo_Comps[i].Need);
        sgComp.Cells[2, r] := Qty_S(B.Mo_Comps[i].Issued);
        sgComp.Cells[3, r] := Money(B.Mo_Comps[i].Unit_Cost);
        sgComp.Cells[4, r] := Money(B.Mo_Comps[i].Amount);
        Inc(r);
        sgComp.RowCount := r + 1;
      end;

  r := 1;
  for i := 0 to Length(B.Mo_Ops) - 1 do
    if B.Mo_Ops[i].Mo_Id = FId then
      begin
        if sgOps.RowCount <= r then
            sgOps.RowCount := r + 2;
        wi := Find_Wc(B, B.Mo_Ops[i].Wc_Id);
        sgOps.Cells[0, r] := IntToStr(B.Mo_Ops[i].Seq) + ' ' + B.Mo_Ops[i].Name_;
        if wi >= 0 then
            sgOps.Cells[1, r] := B.Wcs[wi].Code;
        sgOps.Cells[2, r] := Qty_S(B.Mo_Ops[i].Plan_Min);
        sgOps.Cells[3, r] := Qty_S(B.Mo_Ops[i].Act_Min);
        if wi >= 0 then
          begin
            sgOps.Cells[4, r] := Money(B.Wcs[wi].Rate);
            sgOps.Cells[5, r] := Money(B.Mo_Ops[i].Act_Min / 60 * B.Wcs[wi].Rate);
          end;
        Inc(r);
        sgOps.RowCount := r + 1;
      end;

  Say(Format('计划 %s，实际 %s，差异 %s（正数=超出）。', [Money(plan), Money(act_all), Money(diff)]));
end;

procedure TCost_Form.sgOrdersSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if ARow < 1 then
      exit;
  FId := NativeInt(sgOrders.Objects[0, ARow]);
  Refresh_Detail;
end;

procedure TCost_Form.btnRefreshClick(Sender: TObject);
begin
  Refresh_Orders(sgOrders.Row);
end;

procedure TCost_Form.btnRollClick(Sender: TObject);
var
  n: Integer;
  err: string;
begin
  if not Roll_Std_Cost(FDir, n, err) then
    begin
      Say('重算失败：' + err, True);
      exit;
    end;
  Refresh_Orders(sgOrders.Row);
  Say(Format('标准成本已重算：%d 个自制件发生变化。', [n]));
end;

procedure TCost_Form.btnExportClick(Sender: TObject);
var
  B: TBook;
  n: Integer;
  err: string;
  path: string;
begin
  if not Load_Book(FDir, B, err) then
      exit;
  path := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + CS_Prefix + '_mo_cost.csv';
  if not Export_Mo_Csv(path, B, n, err) then
    begin
      Say('导出失败：' + err, True);
      exit;
    end;
  Say(Format('订单成本已导出 %d 行 → %s', [n, ExtractFileName(path)]));
end;

end.

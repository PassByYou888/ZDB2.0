unit _1287_Rep;

{ 报表中心 - five questions, five tabs, all computed from the same book.

    订单进度   how far each order has got
    齐套分析   which orders cannot start because material is missing
    工时统计   plan against actual minutes, per work center
    成本明细   material and labour per order, and the unit cost that came out
    产能负荷   how much of each work center's day is already spoken for

  Every figure is recalculated when the tab is shown, from documents only. A
  report that is cached is a report that lies after the first posting.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL. The original wrapped the
  reload in Z.Busy's card; that unit does not compile on FPC, so the status line
  carries the same "working" message and the reload stays synchronous - five
  grids over this book is a fraction of a second. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids, ComCtrls,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TRep_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    pcRep: TPageControl;
    tsProgress: TTabSheet;
    sgProgress: TStringGrid;
    tsKit: TTabSheet;
    sgKit: TStringGrid;
    tsHours: TTabSheet;
    sgHours: TStringGrid;
    tsCost: TTabSheet;
    sgCost: TStringGrid;
    tsLoad: TTabSheet;
    sgLoad: TStringGrid;
    pnlBar: TPanel;
    btnRefresh: TButton;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
  private
    FDir: string;
    procedure Refresh_All;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string write FDir;
  end;

procedure Show_Reports(const Dir_: string);

var
  Rep_Form: TRep_Form;

implementation

{$R *.lfm}

procedure Show_Reports(const Dir_: string);
begin
  if Rep_Form = nil then
      Application.CreateForm(TRep_Form, Rep_Form);
  Rep_Form.Dir_ := Dir_;
  Rep_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Rep_Form.PopupParent := Application.MainForm;
  Rep_Form.Show;
  Rep_Form.BringToFront;
  Rep_Form.SetFocus;
end;

procedure TRep_Form.FormCreate(Sender: TObject);
begin
  sgProgress.Cells[0, 0] := '单号';
  sgProgress.Cells[1, 0] := '物料';
  sgProgress.Cells[2, 0] := '计划数量';
  sgProgress.Cells[3, 0] := '已入库';
  sgProgress.Cells[4, 0] := '进度%';
  sgProgress.Cells[5, 0] := '状态';
  sgProgress.Cells[6, 0] := '交期';

  sgKit.Cells[0, 0] := '单号';
  sgKit.Cells[1, 0] := '物料';
  sgKit.Cells[2, 0] := '缺料项数';
  sgKit.Cells[3, 0] := '缺口金额';
  sgKit.Cells[4, 0] := '可投产';

  sgHours.Cells[0, 0] := '工作中心';
  sgHours.Cells[1, 0] := '名称';
  sgHours.Cells[2, 0] := '计划工时';
  sgHours.Cells[3, 0] := '实际工时';
  sgHours.Cells[4, 0] := '工时达成率';
  sgHours.Cells[5, 0] := '小时费率';

  sgCost.Cells[0, 0] := '单号';
  sgCost.Cells[1, 0] := '物料';
  sgCost.Cells[2, 0] := '数量';
  sgCost.Cells[3, 0] := '材料成本';
  sgCost.Cells[4, 0] := '人工成本';
  sgCost.Cells[5, 0] := '合计';
  sgCost.Cells[6, 0] := '单位成本';

  sgLoad.Cells[0, 0] := '工作中心';
  sgLoad.Cells[1, 0] := '名称';
  sgLoad.Cells[2, 0] := '日产能';
  sgLoad.Cells[3, 0] := '已排工时';
  sgLoad.Cells[4, 0] := '日可用工时';
  sgLoad.Cells[5, 0] := '负荷%';

  lblHint.Caption := '用途：生产管理报表。五个页签分别看订单进度、齐套缺料、工时达成、订单成本与产能负荷；' +
    '每次切换或点“刷新”都按最新单据重算。';
  Fit_Forms_On_Resize(Self);
end;

procedure TRep_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  Refresh_All;
end;

procedure TRep_Form.FormDestroy(Sender: TObject);
begin
  Rep_Form := nil;
end;

procedure TRep_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TRep_Form.Refresh_All;
var
  B: TBook;
  err: string;
  i, j, r, mi, wi, mo, kit_n: Integer;
  st: string;
  gap_n: Integer;
  gap_v, prog: Double;
  plan_min, act_min: Double;
  load_min, cap_min: Double;
begin
  Say('正在读取账套并重算列表…');
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;

  { --- order progress --- }
  sgProgress.RowCount := 2;
  r := 1;
  for i := Length(B.Mos) - 1 downto 0 do
    begin
      mo := i;
      case B.Mos[mo].St of
        MO_DRAFT: st := '草稿';
        MO_RELEASED: st := '已下达';
        MO_RUNNING: st := '生产中';
        MO_DONE: st := '已完工';
      else
        st := '已关闭';
      end;
      mi := Find_Mat(B, B.Mos[mo].Mat_Id);
      sgProgress.Cells[0, r] := B.Mos[mo].No_;
      if mi >= 0 then
          sgProgress.Cells[1, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
      sgProgress.Cells[2, r] := Qty_S(B.Mos[mo].Qty);
      sgProgress.Cells[3, r] := Qty_S(B.Mos[mo].Done);
      if B.Mos[mo].Qty > 0 then
          prog := B.Mos[mo].Done / B.Mos[mo].Qty * 100
      else
          prog := 0;
      sgProgress.Cells[4, r] := FormatFloat('0.0', prog);
      sgProgress.Cells[5, r] := st;
      sgProgress.Cells[6, r] := B.Mos[mo].Due_Day;
      Inc(r);
      sgProgress.RowCount := r + 1;
    end;
  Grid_Rows(sgProgress, r - 1);

  { --- kitting --- }
  sgKit.RowCount := 2;
  r := 1;
  for i := Length(B.Mos) - 1 downto 0 do
    begin
      if (B.Mos[i].St <> MO_DRAFT) and (B.Mos[i].St <> MO_RELEASED) then
          Continue;
      gap_n := Mo_Shortage(B, B.Mos[i].Id, gap_v);
      if gap_n = 0 then
          Continue;
      mi := Find_Mat(B, B.Mos[i].Mat_Id);
      sgKit.Cells[0, r] := B.Mos[i].No_;
      if mi >= 0 then
          sgKit.Cells[1, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
      sgKit.Cells[2, r] := IntToStr(gap_n);
      sgKit.Cells[3, r] := Money(gap_v);
      sgKit.Cells[4, r] := '否';
      Inc(r);
      sgKit.RowCount := r + 1;
    end;
  Grid_Rows(sgKit, r - 1);
  kit_n := r - 1;

  { --- hours by work center --- }
  sgHours.RowCount := 2;
  r := 1;
  for i := 0 to Length(B.Wcs) - 1 do
    begin
      plan_min := 0;
      act_min := 0;
      for j := 0 to Length(B.Mo_Ops) - 1 do
        if B.Mo_Ops[j].Wc_Id = B.Wcs[i].Id then
          begin
            mo := Find_Mo(B, B.Mo_Ops[j].Mo_Id);
            { A closed or scrapped plan is history; only live orders carry load. }
            if (mo >= 0) and (B.Mos[mo].St <> MO_CLOSED) then
              begin
                plan_min := plan_min + B.Mo_Ops[j].Plan_Min;
                act_min := act_min + B.Mo_Ops[j].Act_Min;
              end;
          end;
      sgHours.Cells[0, r] := B.Wcs[i].Code;
      sgHours.Cells[1, r] := B.Wcs[i].Name_;
      sgHours.Cells[2, r] := Qty_S(plan_min);
      sgHours.Cells[3, r] := Qty_S(act_min);
      if plan_min > 0 then
          sgHours.Cells[4, r] := FormatFloat('0.0', act_min / plan_min * 100) + '%'
      else
          sgHours.Cells[4, r] := '—';
      sgHours.Cells[5, r] := Money(B.Wcs[i].Rate);
      Inc(r);
      sgHours.RowCount := r + 1;
    end;
  Grid_Rows(sgHours, r - 1);

  { --- cost per order --- }
  sgCost.RowCount := 2;
  r := 1;
  for i := Length(B.Mos) - 1 downto 0 do
    begin
      if (B.Mos[i].Mat_Cost + B.Mos[i].Op_Cost) <= 0 then
          Continue;
      mi := Find_Mat(B, B.Mos[i].Mat_Id);
      sgCost.Cells[0, r] := B.Mos[i].No_;
      if mi >= 0 then
          sgCost.Cells[1, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
      sgCost.Cells[2, r] := Qty_S(B.Mos[i].Qty);
      sgCost.Cells[3, r] := Money(B.Mos[i].Mat_Cost);
      sgCost.Cells[4, r] := Money(B.Mos[i].Op_Cost);
      sgCost.Cells[5, r] := Money(B.Mos[i].Mat_Cost + B.Mos[i].Op_Cost);
      if B.Mos[i].Done > 0 then
          sgCost.Cells[6, r] := Money(R2((B.Mos[i].Mat_Cost + B.Mos[i].Op_Cost) / B.Mos[i].Done));
      Inc(r);
      sgCost.RowCount := r + 1;
    end;
  Grid_Rows(sgCost, r - 1);

  { --- capacity load --- }
  sgLoad.RowCount := 2;
  r := 1;
  for i := 0 to Length(B.Wcs) - 1 do
    begin
      load_min := 0;
      for j := 0 to Length(B.Mo_Ops) - 1 do
        if B.Mo_Ops[j].Wc_Id = B.Wcs[i].Id then
          begin
            mo := Find_Mo(B, B.Mo_Ops[j].Mo_Id);
            if (mo >= 0) and (B.Mos[mo].St <> MO_CLOSED) then
                load_min := load_min + (B.Mo_Ops[j].Plan_Min - B.Mo_Ops[j].Act_Min);
          end;
      { One shift is eight hours; a two-shift shop can read the percentage as a
        share of one shift and double it in their head. }
      cap_min := B.Wcs[i].Cap_Day * 8 * 60;
      sgLoad.Cells[0, r] := B.Wcs[i].Code;
      sgLoad.Cells[1, r] := B.Wcs[i].Name_;
      sgLoad.Cells[2, r] := Qty_S(B.Wcs[i].Cap_Day);
      sgLoad.Cells[3, r] := Qty_S(load_min);
      sgLoad.Cells[4, r] := Qty_S(cap_min);
      if cap_min > 0 then
          sgLoad.Cells[5, r] := FormatFloat('0.0', load_min / cap_min * 100) + '%'
      else
          sgLoad.Cells[5, r] := '—';
      Inc(r);
      sgLoad.RowCount := r + 1;
    end;
  Grid_Rows(sgLoad, r - 1);

  Say(Format('订单 %d 张，缺料订单 %d 张，工作中心 %d 个。',
    [Length(B.Mos), kit_n, Length(B.Wcs)]));
end;

procedure TRep_Form.btnRefreshClick(Sender: TObject);
begin
  Refresh_All;
end;

end.

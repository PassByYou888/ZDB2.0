unit _1287_Plan;

{ MRP 运算台 - from demand to a list of things to do.

  The calculation is the textbook one, and it is deliberately small enough to read:

    net requirement = gross requirement - stock on hand - already in production

  Existing stock counts RM and FG (material already in WIP has been eaten by an
  order that has not finished, so it is not available). 在制 counts open orders,
  i.e. released or running, at qty - done. The net requirement of a made item is
  then exploded one level down: each component gets net * usage * (1 + loss), and
  the same rule applies again at the next level.

  The result is a list with an action per line. Nothing is created until the
  planner presses 生成计划订单, because a plan is advice and an order is a promise.

  A BOM that loops back on itself is cut at the second visit and the line is
  marked, rather than recursing until the stack dies.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL. Layout is streamed from
  _1287_Plan.lfm. FPC has no TArray<T>, so _1287_Core exports TId_Array for every
  id list in this demo. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  { One line of the plan: what the material needs, what is already available, and
    what to do about the difference. }
  TPlan_Line = record
    Level: Integer;
    Mat_Id: Int64;
    Gross, Stock, Wip, Net: Double;
    Action: string;
    Note_: string;
  end;
  TPlan_Lines = array of TPlan_Line;

  TPlan_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlReq: TPanel;
    lblReqCap: TLabel;
    sgReq: TStringGrid;
    lblDueCap: TLabel;
    edDue: TEdit;
    btnRun: TButton;
    btnExec: TButton;
    lblNote: TLabel;
    pnlRes: TPanel;
    lblResCap: TLabel;
    sgPlan: TStringGrid;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure btnRunClick(Sender: TObject);
    procedure btnExecClick(Sender: TObject);
    procedure sgReqSetEditText(Sender: TObject; ACol, ARow: Integer;
      const Value: string);
  private
    FDir: string;
    FPlan: TPlan_Lines;
    procedure Say(const S: string; Warn: Boolean = False);
    procedure Clear_Req;
  public
    property Dir_: string write FDir;
  end;

procedure Show_Plan(const Dir_: string);

var
  Plan_Form: TPlan_Form;

implementation

{$R *.lfm}

procedure Show_Plan(const Dir_: string);
begin
  if Plan_Form = nil then
      Application.CreateForm(TPlan_Form, Plan_Form);
  Plan_Form.Dir_ := Dir_;
  Plan_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Plan_Form.PopupParent := Application.MainForm;
  Plan_Form.Show;
  Plan_Form.BringToFront;
  Plan_Form.SetFocus;
end;

procedure TPlan_Form.FormCreate(Sender: TObject);
begin
  sgReq.Cells[0, 0] := '#';
  sgReq.Cells[1, 0] := '物料编码';
  sgReq.Cells[2, 0] := '需求数量';
  sgReq.Cells[3, 0] := '物料名称';
  sgReq.ColWidths[0] := 36;

  sgPlan.Cells[0, 0] := '层级';
  sgPlan.Cells[1, 0] := '物料';
  sgPlan.Cells[2, 0] := '毛需求';
  sgPlan.Cells[3, 0] := '现有库存';
  sgPlan.Cells[4, 0] := '在制';
  sgPlan.Cells[5, 0] := '净需求';
  sgPlan.Cells[6, 0] := '建议动作';
  sgPlan.Cells[7, 0] := '说明';
  sgPlan.ColWidths[0] := 44;
  { The result grid holds nothing until the planner runs a pass, so it opens with
    its header only instead of one blank row painted as the current selection. }
  Grid_Rows(sgPlan, 0);

  { One line: a 29 px label at 12 pt cannot hold the two-line sentence this used
    to be, and the widget set drew the overflow on top of itself. }
  lblHint.Caption := '用途：按需求做物料计划。“需求录入”填编码与数量，点“运行 MRP”展开多层 BOM，' +
    '结果给出净需求与建议动作。';
  Fit_Forms_On_Resize(Self);
end;

procedure TPlan_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  if Trim(edDue.Text) = '' then
      edDue.Text := Today_S;
  if sgReq.Cells[1, 1] = '' then
      Clear_Req;
end;

procedure TPlan_Form.FormDestroy(Sender: TObject);
begin
  Plan_Form := nil;
end;

procedure TPlan_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TPlan_Form.Clear_Req;
var
  i: Integer;
begin
  sgReq.RowCount := 9;
  for i := 1 to sgReq.RowCount - 1 do
    begin
      sgReq.Cells[0, i] := IntToStr(i);
      sgReq.Cells[1, i] := '';
      sgReq.Cells[2, i] := '';
      sgReq.Cells[3, i] := '';
    end;
end;

procedure TPlan_Form.sgReqSetEditText(Sender: TObject; ACol, ARow: Integer;
  const Value: string);
var
  B: TBook;
  err: string;
  i: Integer;
  code: string;
begin
  { A demand line is only as good as the code written on it, so the name appears
    the moment the code is typed and an unknown code is refused on the spot,
    instead of surfacing later as an empty row in the result. }
  if (ACol <> 1) or (ARow < 1) then
      exit;
  code := Trim(Value);
  if code = '' then
    begin
      sgReq.Cells[3, ARow] := '';
      exit;
    end;
  if not Load_Book(FDir, B, err) then
      exit;
  for i := 0 to Length(B.Mats) - 1 do
    if SameText(B.Mats[i].Code, code) then
      begin
        sgReq.Cells[3, ARow] := B.Mats[i].Name_;
        exit;
      end;
  sgReq.Cells[3, ARow] := '（无此物料）';
end;

procedure TPlan_Form.btnRunClick(Sender: TObject);
var
  B: TBook;
  err: string;
  lines_: TPlan_Lines;
  seen: TId_Array;
  i, mi, bi, j, n: Integer;
  code, note_txt: string;
  gross, stock, wip, net, need: Double;
  due: string;
  mo: Integer;
  parent_net: Double;

  function Wip_Of(Mat_Id: Int64): Double;
  var
    k: Integer;
  begin
    Result := 0;
    for k := 0 to Length(B.Mos) - 1 do
      if (B.Mos[k].Mat_Id = Mat_Id) and
         ((B.Mos[k].St = MO_RELEASED) or (B.Mos[k].St = MO_RUNNING)) then
          Result := Result + Max(0, B.Mos[k].Qty - B.Mos[k].Done);
  end;

  function Already_Seen(Mat_Id: Int64): Boolean;
  var
    k: Integer;
  begin
    Result := False;
    for k := 0 to High(seen) do
      if seen[k] = Mat_Id then
          exit(True);
  end;

  { Explodes one material. Gross is what the parent line asked for; the function
    decides whether that leaves anything to make, and if so pushes the demand one
    level down for each component. }
  procedure Expand(Mat_Id: Int64; Gross: Double; Level: Integer);
  var
    k, mi2, bom, wc: Integer;
    st, w, nt, q, lq: Double;
    act, nt2: string;
  begin
    if Level > 8 then
      begin
        { Eight levels is already deeper than any real product tree; a longer
          path means the data has a loop. }
        exit;
      end;
    mi2 := Find_Mat(B, Mat_Id);
    if mi2 < 0 then
        exit;
    if Already_Seen(Mat_Id) then
      begin
        n := Length(lines_);
        SetLength(lines_, n + 1);
        lines_[n].Level := Level;
        lines_[n].Mat_Id := Mat_Id;
        lines_[n].Gross := R2(Gross);
        lines_[n].Stock := 0;
        lines_[n].Wip := 0;
        lines_[n].Net := 0;
        lines_[n].Action := '跳过';
        lines_[n].Note_ := 'BOM 出现循环引用，已在此截断';
        exit;
      end;
    SetLength(seen, Length(seen) + 1);
    seen[High(seen)] := Mat_Id;

    st := On_Hand(B, Mat_Id);
    { Work already at a subcontractor is promised to this order's own demand and
      must be counted, or the plan asks for a second batch of the same part. The
      same holds for a by-product that a running batch will still release: it is
      supply, just not on the shelf yet. }
    w := Wip_Of(Mat_Id) + Sub_Wip_Of(B, Mat_Id) + Cop_Wip_Of(B, Mat_Id);
    nt := R2(Gross - st - w);
    if nt < 0 then
        nt := 0;

    if B.Mats[mi2].Src = MS_MAKE then
      begin
        if nt > 0 then
            act := '建生产订单'
        else
            act := '无需下单';
      end
    else if B.Mats[mi2].Src = MS_OUT then
      begin
        if nt > 0 then
            act := '外协'
        else
            act := '无需外协';
      end
    else
      begin
        if nt > 0 then
            act := '采购'
        else
            act := '无需采购';
      end;

    if (nt <= 0) and (Gross > 0) then
        nt2 := '库存与在制已覆盖'
    else if (nt <= 0) and (Gross <= 0) then
        nt2 := '无需求'
    else if B.Mats[mi2].Src = MS_MAKE then
        nt2 := '净需求按 BOM 展开下层'
    else if B.Mats[mi2].Src = MS_OUT then
        nt2 := '净需求转外协单（委外加工台）'
    else
        nt2 := '净需求转采购申请';

    { A negative gross can only come from a bad row; clamp it so the plan cannot
      ask for a negative order. }
    if Gross < 0 then
        Gross := 0;

    n := Length(lines_);
    SetLength(lines_, n + 1);
    lines_[n].Level := Level;
    lines_[n].Mat_Id := Mat_Id;
    lines_[n].Gross := R2(Gross);
    lines_[n].Stock := R2(st);
    lines_[n].Wip := R2(w);
    lines_[n].Net := nt;
    lines_[n].Action := act;
    lines_[n].Note_ := nt2;

    if (nt <= 0) or (B.Mats[mi2].Src <> MS_MAKE) then
        exit;
    bom := Bom_Of(B, Mat_Id);
    if bom < 0 then
      begin
        lines_[High(lines_)].Note_ := '没有启用的 BOM，无法继续展开';
        exit;
      end;
    for k := 0 to Length(B.Bom_Lines) - 1 do
      if B.Bom_Lines[k].Bom_Id = B.Boms[bom].Id then
        begin
          lq := B.Bom_Lines[k].Qty * (1 + B.Bom_Lines[k].Loss / 100);
          q := R2(lq * nt / Max(0.0001, B.Boms[bom].Qty));
          if q > 0 then
              Expand(B.Bom_Lines[k].Mat_Id, q, Level + 1);
        end;
  end;

  function Action_Count(const A: string): Integer;
  var
    k: Integer;
  begin
    Result := 0;
    for k := 0 to High(lines_) do
      if lines_[k].Action = A then
          Inc(Result);
  end;

begin
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  SetLength(lines_, 0);
  SetLength(seen, 0);
  due := Trim(edDue.Text);
  if due = '' then
      due := Today_S;

  for i := 1 to sgReq.RowCount - 1 do
    begin
      code := Trim(sgReq.Cells[1, i]);
      if code = '' then
          Continue;
      gross := StrToFloatDef(sgReq.Cells[2, i], 0);
      if gross <= 0 then
          Continue;
      mi := -1;
      for j := 0 to Length(B.Mats) - 1 do
        if SameText(B.Mats[j].Code, code) then
            mi := j;
      if mi < 0 then
        begin
          Say(Format('第 %d 行编码“%s”不存在。', [i, code]), True);
          exit;
        end;
      SetLength(seen, 0);
      Expand(B.Mats[mi].Id, gross, 0);
    end;

  Grid_Rows(sgPlan, 0);
  n := 1;
  for i := 0 to High(lines_) do
    begin
      mi := Find_Mat(B, lines_[i].Mat_Id);
      { LCL's grid refuses a cell outside RowCount instead of growing itself,
        so the row is opened before its first cell is written. }
      if sgPlan.RowCount <= n then
          sgPlan.RowCount := n + 2;
      sgPlan.Cells[0, n] := IntToStr(lines_[i].Level);
      if mi >= 0 then
          sgPlan.Cells[1, n] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
      sgPlan.Cells[2, n] := Qty_S(lines_[i].Gross);
      sgPlan.Cells[3, n] := Qty_S(lines_[i].Stock);
      sgPlan.Cells[4, n] := Qty_S(lines_[i].Wip);
      sgPlan.Cells[5, n] := Qty_S(lines_[i].Net);
      sgPlan.Cells[6, n] := lines_[i].Action;
      sgPlan.Cells[7, n] := lines_[i].Note_;
      Inc(n);
      sgPlan.RowCount := n + 1;
    end;
  Grid_Rows(sgPlan, n - 1);
  FPlan := lines_;

  if Length(lines_) = 0 then
    begin
      Say('没有可运算的需求：请在“需求录入”里填物料编码与数量。', True);
      exit;
    end;
  Say(Format('运算完成：%d 行；需建生产订单 %d 项，需采购 %d 项。',
    [Length(lines_), Action_Count('建生产订单'), Action_Count('采购')]));
end;

procedure TPlan_Form.btnExecClick(Sender: TObject);
var
  B: TBook;
  err, no: string;
  i, k, made, skip: Integer;
  q, st, w: Double;
  id: Int64;
  due: string;
begin
  if Length(FPlan) = 0 then
    begin
      Say('先点“运行 MRP”得到计划，再执行。', True);
      exit;
    end;
  { The plan may be minutes old and the store may have moved since, so each order
    is sized from a fresh read: gross minus what is on hand minus what is already
    in production. An order can therefore never ask for material that is already
    on the shelf. }
  if not Load_Book(FDir, B, err) then
      exit;
  due := Trim(edDue.Text);
  if due = '' then
      due := Today_S;
  made := 0;
  skip := 0;
  for i := 0 to High(FPlan) do
    begin
      if FPlan[i].Action <> '建生产订单' then
          Continue;
      st := On_Hand(B, FPlan[i].Mat_Id);
      w := 0;
      for k := 0 to Length(B.Mos) - 1 do
        if (B.Mos[k].Mat_Id = FPlan[i].Mat_Id) and
           ((B.Mos[k].St = MO_RELEASED) or (B.Mos[k].St = MO_RUNNING)) then
            w := w + Max(0, B.Mos[k].Qty - B.Mos[k].Done);
      q := R2(FPlan[i].Gross - st - w);
      if q <= 0 then
        begin
          Inc(skip);
          Continue;
        end;
      if not Mo_Create(FDir, FPlan[i].Mat_Id, q, Today_S, due, MS_MAKE,
        'MRP 自动生成', id, no, err) then
        begin
          Say(Format('生成失败（%s）：%s', [no, err]), True);
          exit;
        end;
      Inc(made);
    end;
  if made = 0 then
      Say(Format('没有生成新订单：%d 项已由现有库存或在制覆盖。', [skip]), True)
  else
      Say(Format('已生成 %d 张草稿生产订单（%d 项被覆盖跳过）。请到“生产订单录入台”核对并下达。',
        [made, skip]));
end;

end.

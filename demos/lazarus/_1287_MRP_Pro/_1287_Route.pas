unit _1287_Route;

{ 工艺路线 - the order in which a product is built, and how long each step takes.

  Two numbers per operation, and the difference matters:
    setup minutes  happen once per order, whatever the quantity
    run minutes    happen per unit
  A planner who mixes them up either quotes a 1000-piece job as if every piece
  needed the whole setup, or forgets the setup entirely. The form keeps them in
  separate columns and the cost preview shows both.

  The work center is typed by its code, because that is what the routing sheet on
  the wall says; the code is resolved to an id on save.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL, layout from _1287_Route.lfm. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TRoute_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlHead: TPanel;
    lblMat: TLabel;
    cbMat: TComboBox;
    lblVer: TLabel;
    edVer: TEdit;
    chkEnabled: TCheckBox;
    btnNew: TButton;
    btnSave: TButton;
    btnCalc: TButton;
    lblNote: TLabel;
    pnlLeft: TPanel;
    lblListCap: TLabel;
    sgList: TStringGrid;
    pnlOps: TPanel;
    lblOpsCap: TLabel;
    sgOps: TStringGrid;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure sgListSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure sgOpsSetEditText(Sender: TObject; ACol, ARow: Integer;
      const Value: string);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnCalcClick(Sender: TObject);
  private
    FDir: string;
    FId: Int64;
    FBusy: Boolean;
    procedure Fill_Mats;
    procedure Refresh_List(Keep_Row: Integer = -1);
    procedure Load_Head(Row_: Integer);
    procedure Clear_Head;
    procedure Clear_Ops;
    procedure Say(const S: string; Warn: Boolean = False);
    function Wc_Code_To_Id(const Code_: string): Int64;
  public
    property Dir_: string write FDir;
  end;

procedure Show_Routes(const Dir_: string);

var
  Route_Form: TRoute_Form;

implementation

{$R *.lfm}

const
  CS_Min_Ops = 10;

procedure Show_Routes(const Dir_: string);
begin
  if Route_Form = nil then
      Application.CreateForm(TRoute_Form, Route_Form);
  Route_Form.Dir_ := Dir_;
  Route_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Route_Form.PopupParent := Application.MainForm;
  Route_Form.Show;
  Route_Form.BringToFront;
  Route_Form.SetFocus;
end;

procedure TRoute_Form.FormCreate(Sender: TObject);
begin
  FId := 0;
  FBusy := False;
  sgList.Cells[0, 0] := '物料';
  sgList.Cells[1, 0] := '版本';
  sgList.Cells[2, 0] := '工序数';
  sgList.Cells[3, 0] := '状态';

  sgOps.Cells[0, 0] := '工序号';
  sgOps.Cells[1, 0] := '工序名称';
  sgOps.Cells[2, 0] := '工作中心';
  sgOps.Cells[3, 0] := '准备工时(分)';
  sgOps.Cells[4, 0] := '单件工时(分)';
  sgOps.Cells[5, 0] := '人数';

  lblHint.Caption := '用途：维护产品的加工顺序。左栏点选一条工艺，右下表格按工序号从小到大填写；' +
    '准备工时每单一次，单件工时按件累加。工作中心填编码，例如 WC-01。';
  Fit_Forms_On_Resize(Self);
end;

procedure TRoute_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  Fill_Mats;
  Refresh_List;
end;

procedure TRoute_Form.FormDestroy(Sender: TObject);
begin
  Route_Form := nil;
end;

procedure TRoute_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TRoute_Form.Fill_Mats;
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
end;

procedure TRoute_Form.Refresh_List(Keep_Row: Integer);
var
  B: TBook;
  err: string;
  i, j, r, cnt, mi: Integer;
begin
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  sgList.RowCount := 2;
  r := 1;
  for i := 0 to Length(B.Routes) - 1 do
    begin
      mi := Find_Mat(B, B.Routes[i].Mat_Id);
      if mi < 0 then
          Continue;
      cnt := 0;
      for j := 0 to Length(B.Ops) - 1 do
        if B.Ops[j].Route_Id = B.Routes[i].Id then
            Inc(cnt);
      sgList.Cells[0, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
      sgList.Cells[1, r] := IntToStr(B.Routes[i].Ver);
      sgList.Cells[2, r] := IntToStr(cnt);
      if B.Routes[i].Enabled = 1 then
          sgList.Cells[3, r] := '启用'
      else
          sgList.Cells[3, r] := '停用';
      sgList.Objects[0, r] := TObject(NativeInt(B.Routes[i].Id));
      Inc(r);
      sgList.RowCount := r + 1;
    end;
  Grid_Rows(sgList, r - 1);
  if (Keep_Row >= 1) and (Keep_Row < sgList.RowCount) then
      sgList.Row := Keep_Row
  else if sgList.RowCount > 1 then
      sgList.Row := 1;
  if sgList.RowCount > 1 then
      Load_Head(sgList.Row);
  Say(Format('共 %d 条工艺路线。', [Length(B.Routes)]));
end;

procedure TRoute_Form.Clear_Ops;
var
  i: Integer;
begin
  FBusy := True;
  try
    sgOps.RowCount := CS_Min_Ops + 1;
    for i := 1 to sgOps.RowCount - 1 do
      begin
        { Only the sequence number is pre-printed, the way routing sheets are
          written by hand: it steps by ten and leaves room to slot an operation
          in without renumbering. Hours and headcount stay blank so a spare row
          never looks like an operation the planner has already entered. }
        sgOps.Cells[0, i] := IntToStr(i * 10);
        sgOps.Cells[1, i] := '';
        sgOps.Cells[2, i] := '';
        sgOps.Cells[3, i] := '';
        sgOps.Cells[4, i] := '';
        sgOps.Cells[5, i] := '';
      end;
  finally
    FBusy := False;
  end;
end;

procedure TRoute_Form.Load_Head(Row_: Integer);
var
  B: TBook;
  err: string;
  i, k, cnt, wi: Integer;
  ri: Integer;
  id: Int64;
begin
  if (Row_ < 1) or (Row_ >= sgList.RowCount) then
      exit;
  id := NativeInt(sgList.Objects[0, Row_]);
  FId := id;
  if not Load_Book(FDir, B, err) then
      exit;
  ri := -1;
  for i := 0 to Length(B.Routes) - 1 do
    if B.Routes[i].Id = id then
        ri := i;
  if ri < 0 then
      exit;
  for i := 0 to cbMat.Items.Count - 1 do
    if NativeInt(cbMat.Items.Objects[i]) = B.Routes[ri].Mat_Id then
      begin
        cbMat.ItemIndex := i;
        Break;
      end;
  edVer.Text := IntToStr(B.Routes[ri].Ver);
  chkEnabled.Checked := B.Routes[ri].Enabled = 1;

  cnt := 0;
  for i := 0 to Length(B.Ops) - 1 do
    if B.Ops[i].Route_Id = id then
        Inc(cnt);
  Clear_Ops;
  FBusy := True;
  try
    if cnt > 0 then
        sgOps.RowCount := Max(CS_Min_Ops, cnt) + 1;
    k := 1;
    for i := 0 to Length(B.Ops) - 1 do
      if B.Ops[i].Route_Id = id then
        begin
          sgOps.Cells[0, k] := IntToStr(B.Ops[i].Seq);
          sgOps.Cells[1, k] := B.Ops[i].Name_;
          wi := Find_Wc(B, B.Ops[i].Wc_Id);
          if wi >= 0 then
              sgOps.Cells[2, k] := B.Wcs[wi].Code;
          sgOps.Cells[3, k] := Qty_S(B.Ops[i].Setup_Min);
          sgOps.Cells[4, k] := Qty_S(B.Ops[i].Run_Min);
          sgOps.Cells[5, k] := IntToStr(B.Ops[i].People);
          Inc(k);
        end;
  finally
    FBusy := False;
  end;
end;

procedure TRoute_Form.Clear_Head;
begin
  FId := 0;
  edVer.Text := '1';
  chkEnabled.Checked := True;
  Clear_Ops;
end;

function TRoute_Form.Wc_Code_To_Id(const Code_: string): Int64;
var
  B: TBook;
  err: string;
  i: Integer;
begin
  Result := 0;
  if not Load_Book(FDir, B, err) then
      exit;
  for i := 0 to Length(B.Wcs) - 1 do
    if SameText(B.Wcs[i].Code, Code_) then
        exit(B.Wcs[i].Id);
end;

procedure TRoute_Form.sgListSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if ARow >= 1 then
      Load_Head(ARow);
end;

procedure TRoute_Form.sgOpsSetEditText(Sender: TObject; ACol, ARow: Integer;
  const Value: string);
var
  B: TBook;
  err: string;
  i: Integer;
begin
  { Confirm the work center as it is typed, the same way the BOM form confirms a
    component code, so a wrong code is caught at the keystroke. }
  if FBusy or (ACol <> 2) or (ARow < 1) then
      exit;
  if Trim(Value) = '' then
      exit;
  if not Load_Book(FDir, B, err) then
      exit;
  for i := 0 to Length(B.Wcs) - 1 do
    if SameText(B.Wcs[i].Code, Trim(Value)) then
      begin
        sgOps.Cells[2, ARow] := B.Wcs[i].Code;
        exit;
      end;
  sgOps.Cells[2, ARow] := Trim(Value) + '（无此中心）';
end;

procedure TRoute_Form.btnNewClick(Sender: TObject);
var
  B: TBook;
  err: string;
  i, best: Integer;
begin
  Clear_Head;
  if (cbMat.ItemIndex >= 0) and Load_Book(FDir, B, err) then
    begin
      best := 0;
      for i := 0 to Length(B.Routes) - 1 do
        if B.Routes[i].Mat_Id = NativeInt(cbMat.Items.Objects[cbMat.ItemIndex]) then
          if B.Routes[i].Ver > best then
              best := B.Routes[i].Ver;
      edVer.Text := IntToStr(best + 1);
    end;
  Say('正在新建工艺路线：选物料，按工序号填工序名称、工作中心与工时，最后点“保存工艺”。');
  sgOps.SetFocus;
end;

procedure TRoute_Form.btnSaveClick(Sender: TObject);
var
  h: TRoute;
  ops_: TOpArray;
  err: string;
  i, n, seq: Integer;
  id, wc: Int64;
  code: string;
begin
  if cbMat.ItemIndex < 0 then
    begin
      Say('先选择物料。', True);
      exit;
    end;
  h.Id := FId;
  h.Mat_Id := NativeInt(cbMat.Items.Objects[cbMat.ItemIndex]);
  h.Ver := StrToIntDef(edVer.Text, 1);
  if chkEnabled.Checked then
      h.Enabled := 1
  else
      h.Enabled := 0;

  SetLength(ops_, 0);
  for i := 1 to sgOps.RowCount - 1 do
    begin
      code := Trim(sgOps.Cells[2, i]);
      if (code = '') and (Trim(sgOps.Cells[1, i]) = '') then
          Continue;
      wc := Wc_Code_To_Id(code);
      if wc <= 0 then
        begin
          Say(Format('第 %d 行的工作中心“%s”不存在，请先到工作中心档案建立。', [i, code]), True);
          exit;
        end;
      seq := StrToIntDef(sgOps.Cells[0, i], i * 10);
      n := Length(ops_);
      SetLength(ops_, n + 1);
      ops_[n].Id := 0;
      ops_[n].Route_Id := 0;
      ops_[n].Seq := seq;
      ops_[n].Name_ := Trim(sgOps.Cells[1, i]);
      ops_[n].Wc_Id := wc;
      ops_[n].Setup_Min := StrToFloatDef(sgOps.Cells[3, i], 0);
      ops_[n].Run_Min := StrToFloatDef(sgOps.Cells[4, i], 0);
      ops_[n].People := StrToIntDef(sgOps.Cells[5, i], 1);
    end;

  if Length(ops_) = 0 then
    begin
      Say('至少填一道工序。', True);
      exit;
    end;

  if not Save_Route(FDir, h, ops_, id, err) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_List(sgList.Row);
  for i := 1 to sgList.RowCount - 1 do
    if NativeInt(sgList.Objects[0, i]) = id then
      begin
        sgList.Row := i;
        Load_Head(i);
        Break;
      end;
  Say(Format('工艺已保存：%d 道工序。', [Length(ops_)]));
end;

procedure TRoute_Form.btnCalcClick(Sender: TObject);
var
  B: TBook;
  err: string;
  i, wi: Integer;
  mins, cost: Double;
  ri: Integer;
begin
  if FId <= 0 then
    begin
      Say('先保存或选中一条工艺路线。', True);
      exit;
    end;
  if not Load_Book(FDir, B, err) then
      exit;
  ri := -1;
  for i := 0 to Length(B.Routes) - 1 do
    if B.Routes[i].Id = FId then
        ri := i;
  if ri < 0 then
      exit;
  mins := 0;
  cost := 0;
  for i := 0 to Length(B.Ops) - 1 do
    if B.Ops[i].Route_Id = FId then
      begin
        { Per unit: run time counts once, setup is not included because it is
          per order and this preview is per piece. }
        mins := mins + B.Ops[i].Run_Min;
        wi := Find_Wc(B, B.Ops[i].Wc_Id);
        if wi >= 0 then
            cost := cost + B.Ops[i].Run_Min / 60 * B.Wcs[wi].Rate;
      end;
  Say(Format('单件工时合计 %s 分钟，按当前费率折合人工 %s 元/件（不含每单准备工时）。',
    [Qty_S(mins), Money(cost)]));
end;

end.

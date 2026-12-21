unit _1287_Bom;

{ BOM 维护 - the recipe. One mother item, a base quantity, and components with a
  loss percentage and the operation that consumes them.

  Why the base quantity exists: a recipe is often written per 1000 bottles or per
  100 kg, not per one. Storing the base makes the numbers on the paper match the
  numbers on the screen, and the order form scales from it by a single division.

  Why loss is a percentage: the floor says "we lose about three percent in
  cutting", not "multiply by 1.03". Keeping the same language means the person who
  owns the recipe can check it without a calculator.

  Editing is whole-record: saving writes the header and replaces every component
  line. A half-saved recipe is worse than no recipe, because an order could be
  released against it and nobody would know which half was missing.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL, layout from _1287_Bom.lfm. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TBom_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlHead: TPanel;
    lblMat: TLabel;
    cbMat: TComboBox;
    lblVer: TLabel;
    edVer: TEdit;
    lblQty: TLabel;
    edQty: TEdit;
    lblMemo: TLabel;
    edMemo: TEdit;
    chkEnabled: TCheckBox;
    btnNew: TButton;
    btnSave: TButton;
    btnCalc: TButton;
    lblNote: TLabel;
    pnlLeft: TPanel;
    lblListCap: TLabel;
    sgList: TStringGrid;
    pnlLines: TPanel;
    lblLinesCap: TLabel;
    sgLines: TStringGrid;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure sgListSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure sgLinesSetEditText(Sender: TObject; ACol, ARow: Integer;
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
    procedure Clear_Lines;
    procedure Say(const S: string; Warn: Boolean = False);
    function Mat_Code_To_Id(const Code_: string): Int64;
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Boms(const Dir_: string);

var
  Bom_Form: TBom_Form;

implementation

{$R *.lfm}

const
  CS_Min_Rows = 12;

procedure Show_Boms(const Dir_: string);
begin
  if Bom_Form = nil then
      Application.CreateForm(TBom_Form, Bom_Form);
  Bom_Form.Dir_ := Dir_;
  Bom_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Bom_Form.PopupParent := Application.MainForm;
  Bom_Form.Show;
  Bom_Form.BringToFront;
  Bom_Form.SetFocus;
end;

procedure TBom_Form.FormCreate(Sender: TObject);
begin
  FId := 0;
  FBusy := False;
  sgList.Cells[0, 0] := '母件';
  sgList.Cells[1, 0] := '版本';
  sgList.Cells[2, 0] := '基准数量';
  sgList.Cells[3, 0] := '组件数';
  sgList.Cells[4, 0] := '状态';

  sgLines.Cells[0, 0] := '#';
  sgLines.Cells[1, 0] := '组件编码';
  sgLines.Cells[2, 0] := '组件名称';
  sgLines.Cells[3, 0] := '用量';
  sgLines.Cells[4, 0] := '损耗%';
  sgLines.Cells[5, 0] := '投料工序号';
  sgLines.ColWidths[0] := 36;

  { One line, not two: the hint label is designed 29 px high at 12 pt, so a caption
    that measured wider than the label used to be cut in half by the frame. }
  lblHint.Caption := '用途：维护母件用料清单。左栏选中 BOM，右下表格改组件、用量、损耗与投料工序，' +
    '点“保存 BOM”写入；“成本预览”看卷算成本。';
  Fit_Forms_On_Resize(Self);
end;

procedure TBom_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  Fill_Mats;
  Refresh_List;
end;

procedure TBom_Form.FormDestroy(Sender: TObject);
begin
  Bom_Form := nil;
end;

procedure TBom_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TBom_Form.Fill_Mats;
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
      { Only a made item can have a recipe; offering a bought item here would
        let somebody build a BOM nobody can ever produce from. }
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

procedure TBom_Form.Refresh_List(Keep_Row: Integer);
var
  B: TBook;
  err: string;
  i, j, r, cnt: Integer;
  mi: Integer;
begin
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  sgList.RowCount := 2;
  r := 1;
  for i := 0 to Length(B.Boms) - 1 do
    begin
      mi := Find_Mat(B, B.Boms[i].Mat_Id);
      if mi < 0 then
          Continue;
      cnt := 0;
      for j := 0 to Length(B.Bom_Lines) - 1 do
        if B.Bom_Lines[j].Bom_Id = B.Boms[i].Id then
            Inc(cnt);
      sgList.Cells[0, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
      sgList.Cells[1, r] := IntToStr(B.Boms[i].Ver);
      sgList.Cells[2, r] := Qty_S(B.Boms[i].Qty);
      sgList.Cells[3, r] := IntToStr(cnt);
      if B.Boms[i].Enabled = 1 then
          sgList.Cells[4, r] := '启用'
      else
          sgList.Cells[4, r] := '停用';
      sgList.Objects[0, r] := TObject(NativeInt(B.Boms[i].Id));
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
  Say(Format('共 %d 条 BOM。', [Length(B.Boms)]));
end;

procedure TBom_Form.Clear_Lines;
var
  i: Integer;
begin
  FBusy := True;
  try
    sgLines.RowCount := CS_Min_Rows + 1;
    for i := 1 to sgLines.RowCount - 1 do
      begin
        sgLines.Cells[0, i] := IntToStr(i);
        sgLines.Cells[1, i] := '';
        sgLines.Cells[2, i] := '';
        sgLines.Cells[3, i] := '';
        sgLines.Cells[4, i] := '';
        sgLines.Cells[5, i] := '';
      end;
  finally
    FBusy := False;
  end;
end;

procedure TBom_Form.Load_Head(Row_: Integer);
var
  B: TBook;
  err: string;
  i, k, cnt: Integer;
  bi, mi: Integer;
  id: Int64;
begin
  if (Row_ < 1) or (Row_ >= sgList.RowCount) then
      exit;
  id := NativeInt(sgList.Objects[0, Row_]);
  FId := id;
  if not Load_Book(FDir, B, err) then
      exit;
  bi := Find_Bom(B, id);
  if bi < 0 then
      exit;
  for i := 0 to cbMat.Items.Count - 1 do
    if NativeInt(cbMat.Items.Objects[i]) = B.Boms[bi].Mat_Id then
      begin
        cbMat.ItemIndex := i;
        Break;
      end;
  edVer.Text := IntToStr(B.Boms[bi].Ver);
  edQty.Text := Num4(B.Boms[bi].Qty);
  edMemo.Text := B.Boms[bi].Memo;
  chkEnabled.Checked := B.Boms[bi].Enabled = 1;

  Clear_Lines;
  FBusy := True;
  try
    cnt := 0;
    for i := 0 to Length(B.Bom_Lines) - 1 do
      if B.Bom_Lines[i].Bom_Id = id then
          Inc(cnt);
    if cnt > 0 then
        sgLines.RowCount := Max(CS_Min_Rows, cnt) + 1;
    k := 1;
    for i := 0 to Length(B.Bom_Lines) - 1 do
      if B.Bom_Lines[i].Bom_Id = id then
        begin
          sgLines.Cells[0, k] := IntToStr(k);
          mi := Find_Mat(B, B.Bom_Lines[i].Mat_Id);
          if mi >= 0 then
            begin
              sgLines.Cells[1, k] := B.Mats[mi].Code;
              sgLines.Cells[2, k] := B.Mats[mi].Name_;
            end;
          sgLines.Cells[3, k] := Qty_S(B.Bom_Lines[i].Qty);
          sgLines.Cells[4, k] := Qty_S(B.Bom_Lines[i].Loss);
          sgLines.Cells[5, k] := IntToStr(B.Bom_Lines[i].Op_Seq);
          Inc(k);
        end;
  finally
    FBusy := False;
  end;
end;

procedure TBom_Form.Clear_Head;
begin
  FId := 0;
  edVer.Text := '1';
  edQty.Text := '1.0000';
  edMemo.Text := '';
  chkEnabled.Checked := True;
  Clear_Lines;
end;

function TBom_Form.Mat_Code_To_Id(const Code_: string): Int64;
var
  B: TBook;
  err: string;
  i: Integer;
begin
  Result := 0;
  if not Load_Book(FDir, B, err) then
      exit;
  for i := 0 to Length(B.Mats) - 1 do
    if SameText(B.Mats[i].Code, Code_) then
        exit(B.Mats[i].Id);
end;

procedure TBom_Form.sgListSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if ARow >= 1 then
      Load_Head(ARow);
end;

procedure TBom_Form.sgLinesSetEditText(Sender: TObject; ACol, ARow: Integer;
  const Value: string);
var
  B: TBook;
  err: string;
  i: Integer;
  code: string;
begin
  { Typing a component code fills its name straight away, so a typo is visible
    before the save button is pressed rather than as a refusal afterwards. }
  if FBusy or (ACol <> 1) or (ARow < 1) then
      exit;
  code := Trim(Value);
  if code = '' then
    begin
      sgLines.Cells[2, ARow] := '';
      exit;
    end;
  if not Load_Book(FDir, B, err) then
      exit;
  for i := 0 to Length(B.Mats) - 1 do
    if SameText(B.Mats[i].Code, code) then
      begin
        sgLines.Cells[2, ARow] := B.Mats[i].Name_;
        exit;
      end;
  sgLines.Cells[2, ARow] := '（无此物料）';
end;

procedure TBom_Form.btnNewClick(Sender: TObject);
var
  B: TBook;
  err: string;
  i, best: Integer;
begin
  Clear_Head;
  { A new version of an existing recipe is the common case, so the version field
    starts one above the highest version already stored for that mother item. }
  if (cbMat.ItemIndex >= 0) and Load_Book(FDir, B, err) then
    begin
      best := 0;
      for i := 0 to Length(B.Boms) - 1 do
        if B.Boms[i].Mat_Id = NativeInt(cbMat.Items.Objects[cbMat.ItemIndex]) then
          if B.Boms[i].Ver > best then
              best := B.Boms[i].Ver;
      edVer.Text := IntToStr(best + 1);
    end;
  Say('正在新建 BOM：选母件、填基准数量，再逐行填组件编码与用量，最后点“保存 BOM”。');
  sgLines.SetFocus;
end;

procedure TBom_Form.btnSaveClick(Sender: TObject);
var
  h: TBom;
  lines_: TBomLineArray;
  err: string;
  i, n: Integer;
  id: Int64;
  code: string;
  q, loss: Double;
  seq: Integer;
begin
  if cbMat.ItemIndex < 0 then
    begin
      Say('先选择母件物料。', True);
      exit;
    end;
  h.Id := FId;
  h.Mat_Id := NativeInt(cbMat.Items.Objects[cbMat.ItemIndex]);
  h.Ver := StrToIntDef(edVer.Text, 1);
  h.Qty := StrToFloatDef(edQty.Text, 0);
  h.Enabled := 1;
  if not chkEnabled.Checked then
      h.Enabled := 0;
  h.Memo := Trim(edMemo.Text);

  SetLength(lines_, 0);
  for i := 1 to sgLines.RowCount - 1 do
    begin
      code := Trim(sgLines.Cells[1, i]);
      if code = '' then
          Continue;
      id := Mat_Code_To_Id(code);
      if id <= 0 then
        begin
          Say(Format('第 %d 行的组件编码“%s”不存在，请先到物料档案建立。', [i, code]), True);
          exit;
        end;
      q := StrToFloatDef(sgLines.Cells[3, i], 0);
      loss := StrToFloatDef(sgLines.Cells[4, i], 0);
      seq := StrToIntDef(sgLines.Cells[5, i], 0);
      n := Length(lines_);
      SetLength(lines_, n + 1);
      lines_[n].Id := 0;
      lines_[n].Bom_Id := 0;
      lines_[n].Mat_Id := id;
      lines_[n].Qty := q;
      lines_[n].Loss := loss;
      lines_[n].Op_Seq := seq;
    end;

  if not Save_Bom(FDir, h, lines_, id, err) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_List(sgList.Row);
  { Select the recipe that was just written, so the cost preview and the next
    edit act on it rather than on whatever row happened to be selected before. }
  for i := 1 to sgList.RowCount - 1 do
    if NativeInt(sgList.Objects[0, i]) = id then
      begin
        sgList.Row := i;
        Load_Head(i);
        Break;
      end;
  Say(Format('BOM 已保存：%d 行组件。', [Length(lines_)]));
end;

procedure TBom_Form.btnCalcClick(Sender: TObject);
var
  B: TBook;
  err: string;
  mat_c, op_c, tot: Double;
begin
  if FId <= 0 then
    begin
      Say('先保存或选中一条 BOM，再做成本预览。', True);
      exit;
    end;
  if not Load_Book(FDir, B, err) then
    begin
      Say(err, True);
      exit;
    end;
  tot := Bom_Unit_Cost(B, FId, mat_c, op_c);
  Say(Format('成本预览：材料 %s + 工序 %s = 单位成本 %s 元。',
    [Money(mat_c), Money(op_c), Money(tot)]));
end;

end.

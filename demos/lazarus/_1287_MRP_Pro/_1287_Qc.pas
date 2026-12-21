unit _1287_Qc;

{ 质量检验 - incoming, in-process and final inspection records.

  An inspection here is a record, not a posting: it says how many pieces were
  looked at and how many passed, and it never moves stock. That is deliberate.
  A quality engineer who has to think about warehouse balances to file a record
  stops filing records; the short quantity is what someone else decides about,
  and the receipt, issue and scrap paths already have a home for that decision.

  The one derived number is Ng = Chk - Ok, computed in Qc_Save rather than typed,
  because three numbers that can disagree will eventually disagree.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL, layout from _1287_Qc.lfm. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TQc_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlList: TPanel;
    sgList: TStringGrid;
    pnlEdit: TPanel;
    lblKind: TLabel;
    cbKind: TComboBox;
    lblRef: TLabel;
    edRef: TEdit;
    lblMat: TLabel;
    cbMat: TComboBox;
    lblLot: TLabel;
    edLot: TEdit;
    lblChk: TLabel;
    edChk: TEdit;
    lblOk: TLabel;
    edOk: TEdit;
    lblDefect: TLabel;
    edDefect: TEdit;
    lblChecker: TLabel;
    edChecker: TEdit;
    lblMemo: TLabel;
    edMemo: TEdit;
    lblRate: TLabel;
    btnNew: TButton;
    btnSave: TButton;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure sgListSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
  private
    FDir: string;
    FId: Int64;
    procedure Refresh_List(Keep_Row: Integer = -1);
    procedure Fill_Mats;
    procedure Load_Edit(Row_: Integer);
    procedure Clear_Edit;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Qcs(const Dir_: string);

var
  Qc_Form: TQc_Form;

implementation

{$R *.lfm}

const
  { Index order of cbKind. The caption carries the Chinese name and the code,
    the array carries what actually goes into the record. }
  QC_KINDS: array[0..2] of string = (QK_IN, QK_IP, QK_FIN);

procedure Show_Qcs(const Dir_: string);
begin
  if Qc_Form = nil then
      Application.CreateForm(TQc_Form, Qc_Form);
  Qc_Form.Dir_ := Dir_;
  Qc_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Qc_Form.PopupParent := Application.MainForm;
  Qc_Form.Show;
  Qc_Form.BringToFront;
  Qc_Form.SetFocus;
end;

procedure TQc_Form.FormCreate(Sender: TObject);
begin
  FId := 0;
  sgList.Cells[0, 0] := '检验单号';
  sgList.Cells[1, 0] := '类别';
  sgList.Cells[2, 0] := '来源单号';
  sgList.Cells[3, 0] := '物料';
  sgList.Cells[4, 0] := '检验数';
  sgList.Cells[5, 0] := '合格';
  sgList.Cells[6, 0] := '不良';
  sgList.Cells[7, 0] := '合格率';
  sgList.Cells[8, 0] := '检验员';
  sgList.Cells[9, 0] := '日期';
  cbKind.Items.Clear;
  cbKind.Items.Add('来料检验 (IQC)');
  cbKind.Items.Add('过程检验 (IPQC)');
  cbKind.Items.Add('成品检验 (FQC)');
  cbKind.ItemIndex := 0;
  lblHint.Caption := '用途：登记来料、过程与成品检验。右侧填检验数与合格数，' +
    '系统自动算不良数与合格率；检验单只追加，不动库存、不改订单数量。';
  Fit_Forms_On_Resize(Self);
end;

procedure TQc_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  Refresh_List;
end;

procedure TQc_Form.FormDestroy(Sender: TObject);
begin
  Qc_Form := nil;
end;

procedure TQc_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TQc_Form.Fill_Mats;
var
  B: TBook;
  err: string;
  i, keep: Int64;
begin
  if not Load_Book(FDir, B, err) then
      exit;
  keep := 0;
  if (cbMat.ItemIndex >= 0) and (cbMat.Items.Objects[cbMat.ItemIndex] <> nil) then
      keep := NativeInt(cbMat.Items.Objects[cbMat.ItemIndex]);
  cbMat.Items.BeginUpdate;
  try
    cbMat.Items.Clear;
    for i := 0 to Length(B.Mats) - 1 do
        cbMat.Items.AddObject(B.Mats[i].Code + '  ' + B.Mats[i].Name_,
          TObject(NativeInt(B.Mats[i].Id)));
  finally
    cbMat.Items.EndUpdate;
  end;
  { Reloading the list must not silently reset the material the user picked a
    second ago; the id is what identifies it, the caption may have changed. }
  cbMat.ItemIndex := -1;
  if keep > 0 then
    for i := 0 to cbMat.Items.Count - 1 do
      if NativeInt(cbMat.Items.Objects[i]) = keep then
        begin
          cbMat.ItemIndex := i;
          Break;
        end;
  if (cbMat.ItemIndex < 0) and (cbMat.Items.Count > 0) then
      cbMat.ItemIndex := 0;
end;

procedure TQc_Form.Refresh_List(Keep_Row: Integer);
var
  B: TBook;
  err: string;
  i, r, mi: Integer;
  q: TQc;
  rate: Double;
begin
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  Fill_Mats;

  sgList.RowCount := 2;
  r := 1;
  for i := 0 to Length(B.Qcs) - 1 do
    begin
      q := B.Qcs[i];
      mi := Find_Mat(B, q.Mat_Id);
      sgList.Cells[0, r] := q.No_;
      sgList.Cells[1, r] := q.Kind_;
      sgList.Cells[2, r] := q.Ref_No;
      if mi >= 0 then
          sgList.Cells[3, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_
      else
          sgList.Cells[3, r] := '（物料已删除）';
      sgList.Cells[4, r] := Qty_S(q.Chk);
      sgList.Cells[5, r] := Qty_S(q.Ok);
      sgList.Cells[6, r] := Qty_S(q.Ng);
      if q.Chk > 0 then
          rate := q.Ok / q.Chk * 100
      else
          rate := 0;
      sgList.Cells[7, r] := Num2(rate) + '%';
      sgList.Cells[8, r] := q.Checker;
      sgList.Cells[9, r] := q.Day_;
      sgList.Objects[0, r] := TObject(NativeInt(q.Id));
      Inc(r);
      sgList.RowCount := r + 1;
    end;
  Grid_Rows(sgList, r - 1);
  if (Keep_Row >= 1) and (Keep_Row < sgList.RowCount) then
      sgList.Row := Keep_Row
  else if sgList.RowCount > 1 then
      sgList.Row := 1;

  if Length(B.Qcs) = 0 then
      lblRate.Caption := '合格率：尚无检验记录'
  else
      lblRate.Caption := Format('合格率：%s%%（%d 张检验单）',
        [Num2(Qc_Pass_Rate(B) * 100), Length(B.Qcs)]);

  if sgList.RowCount > 1 then
      Load_Edit(sgList.Row);
  Say(Format('共 %d 张检验单，整体合格率 %s%%。',
    [Length(B.Qcs), Num2(Qc_Pass_Rate(B) * 100)]));
end;

procedure TQc_Form.Load_Edit(Row_: Integer);
var
  B: TBook;
  err: string;
  i, qi: Integer;
  id: Int64;
  q: TQc;
begin
  if (Row_ < 1) or (Row_ >= sgList.RowCount) then
      exit;
  id := NativeInt(sgList.Objects[0, Row_]);
  FId := id;
  if not Load_Book(FDir, B, err) then
      exit;
  qi := -1;
  for i := 0 to Length(B.Qcs) - 1 do
    if B.Qcs[i].Id = id then
        qi := i;
  if qi < 0 then
      exit;
  q := B.Qcs[qi];
  if q.Kind_ = QK_IN then
      cbKind.ItemIndex := 0
  else if q.Kind_ = QK_IP then
      cbKind.ItemIndex := 1
  else
      cbKind.ItemIndex := 2;
  edRef.Text := q.Ref_No;
  cbMat.ItemIndex := -1;
  for i := 0 to cbMat.Items.Count - 1 do
    if NativeInt(cbMat.Items.Objects[i]) = q.Mat_Id then
      begin
        cbMat.ItemIndex := i;
        Break;
      end;
  edLot.Text := q.Lot_;
  edChk.Text := Qty_S(q.Chk);
  edOk.Text := Qty_S(q.Ok);
  edDefect.Text := q.Defect;
  edChecker.Text := q.Checker;
  edMemo.Text := q.Memo;
end;

procedure TQc_Form.Clear_Edit;
begin
  FId := 0;
  cbKind.ItemIndex := 0;
  edRef.Text := '';
  edLot.Text := '';
  edChk.Text := '1';
  edOk.Text := '1';
  edDefect.Text := '';
  edChecker.Text := '';
  edMemo.Text := '';
  edRef.SetFocus;
end;

procedure TQc_Form.sgListSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if ARow >= 1 then
      Load_Edit(ARow);
end;

procedure TQc_Form.btnNewClick(Sender: TObject);
begin
  Clear_Edit;
  Say('正在新增检验单：选类别与物料，先填检验数再填合格数。');
end;

procedure TQc_Form.btnSaveClick(Sender: TObject);
var
  q: TQc;
  err, ok: string;
begin
  { A fresh local record: the strings start nil, so clearing the block is safe
    and saves listing every field that the form does not fill in. }
  FillChar(q, SizeOf(q), 0);
  q.Id := FId;
  if (cbKind.ItemIndex < 0) or (cbKind.ItemIndex > 2) then
    begin
      Say('先选择检验类别。', True);
      exit;
    end;
  q.Kind_ := QC_KINDS[cbKind.ItemIndex];
  q.Ref_No := Trim(edRef.Text);
  if cbMat.ItemIndex < 0 then
    begin
      Say('先选择物料。', True);
      exit;
    end;
  q.Mat_Id := NativeInt(cbMat.Items.Objects[cbMat.ItemIndex]);
  q.Lot_ := Trim(edLot.Text);
  q.Chk := StrToFloatDef(edChk.Text, 0);
  q.Ok := StrToFloatDef(edOk.Text, 0);
  q.Defect := Trim(edDefect.Text);
  q.Checker := Trim(edChecker.Text);
  q.Memo := Trim(edMemo.Text);
  q.Day_ := Today_S;

  Say('正在保存检验单…');
  if not Qc_Save(FDir, q, err, ok) then
    begin
      Say(err, True);
      exit;
    end;
  { The list reloads from the book, so the newly numbered record appears at its
    place in the sequence; the status line carries the number Qc_Save assigned. }
  Refresh_List(sgList.Row);
  Say(ok);
end;

end.

unit _1287_Trace;

{ 批次追溯 - one query window over the paper trail.

  A lot number is not stored on the stock ledger because the engine's book has no
  column to add one to an existing table, and inventing a second parallel ledger
  would let the two disagree. Instead the inspector's lot is tied to the document
  it came in on (its 来源单号), and every stock movement already carries the same
  document number. So "which documents touched this lot" is answered by walking
  from the inspection to the document and from the document to the movements.

  When a document has no inspection record the lot column stays empty rather than
  being guessed from the material or the date: a trace that invents a link is
  worse than a trace that admits the gap. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\..\dep\Z.Define.inc}

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Variants, System.Math,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  Vcl.Grids,
  Z.Core, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui, Z.Busy;

type
  TTrace_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlBar: TPanel;
    lblKey: TLabel;
    edKey: TEdit;
    lblKind: TLabel;
    cbKind: TComboBox;
    btnFind: TButton;
    btnClear: TButton;
    lblRange: TLabel;
    pnlLeft: TPanel;
    sgFlow: TStringGrid;
    lblQc: TLabel;
    sgQc: TStringGrid;
    pnlSum: TPanel;
    lblSum: TLabel;
    sgSum: TStringGrid;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure btnFindClick(Sender: TObject);
    procedure btnClearClick(Sender: TObject);
    procedure cbKindChange(Sender: TObject);
    procedure edKeyKeyPress(Sender: TObject; var Key: Char);
  private
    FDir: string;
    procedure Refresh_All;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Trace(const Dir_: string);

var
  Trace_Form: TTrace_Form;

implementation

{$R *.dfm}

const
  { Index order of cbKind. The empty string means "no filter", not "unknown". }
  TRACE_KINDS: array[0..4] of string = ('', LK_RECEIPT, LK_ISSUE, LK_RETURN, LK_ADJ);
  TRACE_KIND_CAPS: array[0..4] of string =
    ('全部', '入库', '领料', '退回', '调整');

procedure Show_Trace(const Dir_: string);
begin
  if Trace_Form = nil then
      Application.CreateForm(TTrace_Form, Trace_Form);
  Trace_Form.Dir_ := Dir_;
  Trace_Form.PopupMode := pmExplicit;
  Trace_Form.PopupParent := Application.MainForm;
  Trace_Form.Show;
  Trace_Form.BringToFront;
  Trace_Form.SetFocus;
end;

procedure TTrace_Form.FormCreate(Sender: TObject);
var
  i: Integer;
begin
  sgFlow.Cells[0, 0] := '日期';
  sgFlow.Cells[1, 0] := '类型';
  sgFlow.Cells[2, 0] := '单号';
  sgFlow.Cells[3, 0] := '批次';
  sgFlow.Cells[4, 0] := '物料';
  sgFlow.Cells[5, 0] := '仓库';
  sgFlow.Cells[6, 0] := '数量';
  sgFlow.Cells[7, 0] := '金额';

  sgQc.Cells[0, 0] := '检验单号';
  sgQc.Cells[1, 0] := '类别';
  sgQc.Cells[2, 0] := '来源单号';
  sgQc.Cells[3, 0] := '批次';
  sgQc.Cells[4, 0] := '物料';
  sgQc.Cells[5, 0] := '检验';
  sgQc.Cells[6, 0] := '合格';
  sgQc.Cells[7, 0] := '合格率';

  sgSum.Cells[0, 0] := '物料';
  sgSum.Cells[1, 0] := '进';
  sgSum.Cells[2, 0] := '出';
  sgSum.Cells[3, 0] := '金额';

  cbKind.Items.Clear;
  for i := 0 to High(TRACE_KIND_CAPS) do
      cbKind.Items.Add(TRACE_KIND_CAPS[i]);
  cbKind.ItemIndex := 0;

  lblHint.Caption := '用途：按批次号或单号查一件物料走过哪几张单。检验单的批次通过它的' +
    '来源单号挂到领料、入库、外协的实际流水上；查不到就留空，不猜。';
  Fit_Forms_On_Resize(Self);
end;

procedure TTrace_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  Refresh_All;
end;

procedure TTrace_Form.FormDestroy(Sender: TObject);
begin
  Trace_Form := nil;
end;

procedure TTrace_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TTrace_Form.Refresh_All;
var
  B: TBook;
  err: string;
  i, r, mi, qi, si: Integer;
  key, kind, lot, mat_s, kind_txt: string;
  qty_in, qty_out, amt: Double;
  docs: TStringList;
  mat_ids: TStringList;
  sum_in, sum_out, sum_amt: array of Double;
  n_in, n_out, n_rows, n_qc: Integer;
  hit: Boolean;

  { The lot is whatever an inspection of THIS document says it is; a document
    with no inspection stays blank. }
  function Lot_Of(const No_: string): string;
  var
    k: Integer;
  begin
    Result := '';
    if No_ = '' then
        exit;
    for k := 0 to Length(B.Qcs) - 1 do
      if (B.Qcs[k].Ref_No <> '') and SameText(B.Qcs[k].Ref_No, No_) and
         (B.Qcs[k].Lot_ <> '') then
          exit(B.Qcs[k].Lot_);
  end;

  function Kind_Cap(const K: string): string;
  begin
    if K = LK_RECEIPT then
        Result := '入库'
    else if K = LK_ISSUE then
        Result := '领料'
    else if K = LK_RETURN then
        Result := '退回'
    else if K = LK_ADJ then
        Result := '调整'
    else
        Result := K;
  end;

begin
  Busy_Start(Self, '正在读取账套并重算列表…');
  try
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;

  key := LowerCase(Trim(edKey.Text));
  if cbKind.ItemIndex < 0 then
      cbKind.ItemIndex := 0;
  kind := TRACE_KINDS[cbKind.ItemIndex];

  docs := TStringList.Create;
  mat_ids := TStringList.Create;
  try
    docs.Sorted := True;
    docs.Duplicates := dupIgnore;
    mat_ids.Sorted := True;
    mat_ids.Duplicates := dupIgnore;

    sgFlow.RowCount := 2;
    r := 1;
    n_rows := 0;
    SetLength(sum_in, 0);
    SetLength(sum_out, 0);
    SetLength(sum_amt, 0);

    for i := 0 to Length(B.Ledgers) - 1 do
      begin
        if (kind <> '') and (B.Ledgers[i].Kind_ <> kind) then
            Continue;
        lot := Lot_Of(B.Ledgers[i].No_);
        mi := Find_Mat(B, B.Ledgers[i].Mat_Id);
        if mi >= 0 then
            mat_s := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_
        else
            mat_s := '（物料已删除）';
        hit := True;
        if key <> '' then
            hit := (Pos(key, LowerCase(B.Ledgers[i].No_)) > 0) or
                   (Pos(key, LowerCase(lot)) > 0) or
                   (Pos(key, LowerCase(mat_s)) > 0);
        if not hit then
            Continue;

        kind_txt := Kind_Cap(B.Ledgers[i].Kind_);
        sgFlow.Cells[0, r] := B.Ledgers[i].Day_;
        sgFlow.Cells[1, r] := kind_txt;
        sgFlow.Cells[2, r] := B.Ledgers[i].No_;
        sgFlow.Cells[3, r] := lot;
        sgFlow.Cells[4, r] := mat_s;
        sgFlow.Cells[5, r] := B.Ledgers[i].Wh;
        qty_in := B.Ledgers[i].Qty_In;
        qty_out := B.Ledgers[i].Qty_Out;
        amt := B.Ledgers[i].Amount;
        if qty_in <> 0 then
            sgFlow.Cells[6, r] := '+' + Qty_S(qty_in)
        else
            sgFlow.Cells[6, r] := '-' + Qty_S(qty_out);
        sgFlow.Cells[7, r] := Money(amt);
        Inc(r);
        sgFlow.RowCount := r + 1;
        Inc(n_rows);
        if B.Ledgers[i].No_ <> '' then
            docs.Add(B.Ledgers[i].No_);

        { Summary by material, over exactly the rows that passed the filter. }
        si := mat_ids.IndexOf(IntToStr(B.Ledgers[i].Mat_Id));
        if si < 0 then
          begin
            mat_ids.AddObject(IntToStr(B.Ledgers[i].Mat_Id),
              TObject(NativeInt(Length(sum_in))));
            SetLength(sum_in, Length(sum_in) + 1);
            SetLength(sum_out, Length(sum_out) + 1);
            SetLength(sum_amt, Length(sum_amt) + 1);
            si := Length(sum_in) - 1;
            sum_in[si] := 0;
            sum_out[si] := 0;
            sum_amt[si] := 0;
          end
        else
            si := NativeInt(mat_ids.Objects[si]);
        sum_in[si] := sum_in[si] + qty_in;
        sum_out[si] := sum_out[si] + qty_out;
        sum_amt[si] := sum_amt[si] + amt;
      end;
    Grid_Rows(sgFlow, n_rows);

    { Inspections relevant to what is on screen: by document number, by lot, and
      by document keyword when the user typed one. }
    sgQc.RowCount := 2;
    r := 1;
    n_qc := 0;
    for qi := 0 to Length(B.Qcs) - 1 do
      begin
        hit := (key = '') or (Pos(key, LowerCase(B.Qcs[qi].No_)) > 0) or
               (Pos(key, LowerCase(B.Qcs[qi].Lot_)) > 0) or
               (Pos(key, LowerCase(B.Qcs[qi].Ref_No)) > 0);
        if (not hit) and (B.Qcs[qi].Ref_No <> '') and
           (docs.IndexOf(B.Qcs[qi].Ref_No) >= 0) then
            hit := True;
        if not hit then
            Continue;
        mi := Find_Mat(B, B.Qcs[qi].Mat_Id);
        sgQc.Cells[0, r] := B.Qcs[qi].No_;
        sgQc.Cells[1, r] := B.Qcs[qi].Kind_;
        sgQc.Cells[2, r] := B.Qcs[qi].Ref_No;
        sgQc.Cells[3, r] := B.Qcs[qi].Lot_;
        if mi >= 0 then
            sgQc.Cells[4, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_
        else
            sgQc.Cells[4, r] := '（物料已删除）';
        sgQc.Cells[5, r] := Qty_S(B.Qcs[qi].Chk);
        sgQc.Cells[6, r] := Qty_S(B.Qcs[qi].Ok);
        if B.Qcs[qi].Chk > 0 then
            sgQc.Cells[7, r] := Num2(B.Qcs[qi].Ok / B.Qcs[qi].Chk * 100) + '%'
        else
            sgQc.Cells[7, r] := '—';
        Inc(r);
        sgQc.RowCount := r + 1;
        Inc(n_qc);
      end;
    Grid_Rows(sgQc, n_qc);

    sgSum.RowCount := 2;
    r := 1;
    for i := 0 to Length(sum_in) - 1 do
      begin
        mi := Find_Mat(B, StrToInt64Def(mat_ids[i], 0));
        if mi >= 0 then
            sgSum.Cells[0, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_
        else
            sgSum.Cells[0, r] := '（物料已删除）';
        sgSum.Cells[1, r] := Qty_S(sum_in[i]);
        sgSum.Cells[2, r] := Qty_S(sum_out[i]);
        sgSum.Cells[3, r] := Money(sum_amt[i]);
        Inc(r);
        sgSum.RowCount := r + 1;
      end;
    Grid_Rows(sgSum, Length(sum_in));

    if key = '' then
        lblRange.Caption := Format('范围：全部流水（%d 行）', [n_rows])
    else
        lblRange.Caption := Format('条件：「%s」（%d 行）', [Trim(edKey.Text), n_rows]);
    Say(Format('命中 %d 条流水、%d 条检验记录。', [n_rows, n_qc]));
  finally
    docs.Free;
    mat_ids.Free;
  end;
  finally
    Busy_Stop;
  end;
end;

procedure TTrace_Form.btnFindClick(Sender: TObject);
begin
  Refresh_All;
end;

procedure TTrace_Form.btnClearClick(Sender: TObject);
begin
  edKey.Text := '';
  cbKind.ItemIndex := 0;
  Refresh_All;
end;

procedure TTrace_Form.cbKindChange(Sender: TObject);
begin
  Refresh_All;
end;

procedure TTrace_Form.edKeyKeyPress(Sender: TObject; var Key: Char);
begin
  if Key = #13 then
    begin
      Key := #0;
      Refresh_All;
    end;
end;

end.

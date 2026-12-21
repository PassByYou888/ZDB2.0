unit _1287_Doc;

{ 单据中心 - every document the system has posted, in one place.

  Four tabs, because a factory asks four questions:
    领料单  what material left the store, for which order, at what value
    报工单  who worked on which operation, how many good, how many bad, how long
    入库单  what finished goods arrived, and the cost they carried
    库存台账 what moved in which warehouse, so a balance can be proved

  Nothing here can be edited. A document is the record of something that already
  happened on the floor; the way to correct one is a new document, not a quieter
  number.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL. Z.Busy is gone, so the
  status line reports the reload. Both exports write next to the .exe through the
  byte-level writer in _1287_Core, which keeps the CSV readable in Excel. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids, ComCtrls,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TDoc_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    pcDoc: TPageControl;
    tsIssue: TTabSheet;
    sgIssue: TStringGrid;
    tsReport: TTabSheet;
    sgReport: TStringGrid;
    tsReceipt: TTabSheet;
    sgReceipt: TStringGrid;
    tsLedger: TTabSheet;
    sgLedger: TStringGrid;
    pnlBar: TPanel;
    btnRefresh: TButton;
    btnStock: TButton;
    btnLedger: TButton;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnStockClick(Sender: TObject);
    procedure btnLedgerClick(Sender: TObject);
  private
    FDir: string;
    procedure Refresh_All;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string write FDir;
  end;

procedure Show_Docs(const Dir_: string);

var
  Doc_Form: TDoc_Form;

implementation

{$R *.lfm}

procedure Show_Docs(const Dir_: string);
begin
  if Doc_Form = nil then
      Application.CreateForm(TDoc_Form, Doc_Form);
  Doc_Form.Dir_ := Dir_;
  Doc_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Doc_Form.PopupParent := Application.MainForm;
  Doc_Form.Show;
  Doc_Form.BringToFront;
  Doc_Form.SetFocus;
end;

procedure TDoc_Form.FormCreate(Sender: TObject);
begin
  sgIssue.Cells[0, 0] := '领料单号';
  sgIssue.Cells[1, 0] := '日期';
  sgIssue.Cells[2, 0] := '生产订单';
  sgIssue.Cells[3, 0] := '组件数';
  sgIssue.Cells[4, 0] := '领料金额';

  sgReport.Cells[0, 0] := '报工单号';
  sgReport.Cells[1, 0] := '日期';
  sgReport.Cells[2, 0] := '生产订单';
  sgReport.Cells[3, 0] := '工序';
  sgReport.Cells[4, 0] := '合格';
  sgReport.Cells[5, 0] := '不良';
  sgReport.Cells[6, 0] := '工时(分)';
  sgReport.Cells[7, 0] := '操作员';

  sgReceipt.Cells[0, 0] := '入库单号';
  sgReceipt.Cells[1, 0] := '日期';
  sgReceipt.Cells[2, 0] := '生产订单';
  sgReceipt.Cells[3, 0] := '数量';
  sgReceipt.Cells[4, 0] := '材料成本';
  sgReceipt.Cells[5, 0] := '人工成本';
  sgReceipt.Cells[6, 0] := '单位成本';

  sgLedger.Cells[0, 0] := '日期';
  sgLedger.Cells[1, 0] := '单号';
  sgLedger.Cells[2, 0] := '类型';
  sgLedger.Cells[3, 0] := '物料';
  sgLedger.Cells[4, 0] := '仓库';
  sgLedger.Cells[5, 0] := '入库';
  sgLedger.Cells[6, 0] := '出库';
  sgLedger.Cells[7, 0] := '单价';
  sgLedger.Cells[8, 0] := '金额';

  lblHint.Caption := '用途：查所有已过账单据。四个页签分别是领料、报工、完工入库与库存台账；' +
    '“导出库存”“导出台账”把当前结果写成 CSV，便于交给财务。';
  Fit_Forms_On_Resize(Self);
end;

procedure TDoc_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  Refresh_All;
end;

procedure TDoc_Form.FormDestroy(Sender: TObject);
begin
  Doc_Form := nil;
end;

procedure TDoc_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TDoc_Form.Refresh_All;
var
  B: TBook;
  err: string;
  i, j, r, cnt, mi: Integer;
  amt: Double;
  mo_no: string;
begin
  Say('正在读取账套并重算列表…');
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;

  sgIssue.RowCount := 2;
  r := 1;
  for i := Length(B.Issues) - 1 downto 0 do
    begin
      mo_no := '';
      mi := Find_Mo(B, B.Issues[i].Mo_Id);
      if mi >= 0 then
          mo_no := B.Mos[mi].No_;
      cnt := 0;
      amt := 0;
      for j := 0 to Length(B.Issue_Lines) - 1 do
        if B.Issue_Lines[j].Issue_Id = B.Issues[i].Id then
          begin
            Inc(cnt);
            amt := amt + B.Issue_Lines[j].Amount;
          end;
      sgIssue.Cells[0, r] := B.Issues[i].No_;
      sgIssue.Cells[1, r] := B.Issues[i].Day_;
      sgIssue.Cells[2, r] := mo_no;
      sgIssue.Cells[3, r] := IntToStr(cnt);
      sgIssue.Cells[4, r] := Money(amt);
      Inc(r);
      sgIssue.RowCount := r + 1;
    end;
  Grid_Rows(sgIssue, r - 1);

  sgReport.RowCount := 2;
  r := 1;
  for i := Length(B.Reports) - 1 downto 0 do
    begin
      mo_no := '';
      mi := Find_Mo(B, B.Reports[i].Mo_Id);
      if mi >= 0 then
          mo_no := B.Mos[mi].No_;
      sgReport.Cells[0, r] := B.Reports[i].No_;
      sgReport.Cells[1, r] := B.Reports[i].Day_;
      sgReport.Cells[2, r] := mo_no;
      sgReport.Cells[3, r] := IntToStr(B.Reports[i].Seq);
      sgReport.Cells[4, r] := Qty_S(B.Reports[i].Ok_Qty);
      sgReport.Cells[5, r] := Qty_S(B.Reports[i].Ng_Qty);
      sgReport.Cells[6, r] := Qty_S(B.Reports[i].Act_Min);
      sgReport.Cells[7, r] := B.Reports[i].Operator_;
      Inc(r);
      sgReport.RowCount := r + 1;
    end;
  Grid_Rows(sgReport, r - 1);

  sgReceipt.RowCount := 2;
  r := 1;
  for i := Length(B.Receipts) - 1 downto 0 do
    begin
      mo_no := '';
      mi := Find_Mo(B, B.Receipts[i].Mo_Id);
      if mi >= 0 then
          mo_no := B.Mos[mi].No_;
      sgReceipt.Cells[0, r] := B.Receipts[i].No_;
      sgReceipt.Cells[1, r] := B.Receipts[i].Day_;
      sgReceipt.Cells[2, r] := mo_no;
      sgReceipt.Cells[3, r] := Qty_S(B.Receipts[i].Qty);
      sgReceipt.Cells[4, r] := Money(B.Receipts[i].Mat_Cost);
      sgReceipt.Cells[5, r] := Money(B.Receipts[i].Op_Cost);
      sgReceipt.Cells[6, r] := Money(B.Receipts[i].Unit_Cost);
      Inc(r);
      sgReceipt.RowCount := r + 1;
    end;
  Grid_Rows(sgReceipt, r - 1);

  sgLedger.RowCount := 2;
  r := 1;
  for i := Length(B.Ledgers) - 1 downto 0 do
    begin
      { LCL's grid refuses a cell outside RowCount instead of growing itself;
        the ledger is capped at 2000 rows, so the growth can follow the write. }
      if sgLedger.RowCount <= r then
          sgLedger.RowCount := r + 1;
      mi := Find_Mat(B, B.Ledgers[i].Mat_Id);
      sgLedger.Cells[0, r] := B.Ledgers[i].Day_;
      sgLedger.Cells[1, r] := B.Ledgers[i].No_;
      sgLedger.Cells[2, r] := B.Ledgers[i].Kind_;
      if mi >= 0 then
          sgLedger.Cells[3, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
      sgLedger.Cells[4, r] := B.Ledgers[i].Wh;
      sgLedger.Cells[5, r] := Qty_S(B.Ledgers[i].Qty_In);
      sgLedger.Cells[6, r] := Qty_S(B.Ledgers[i].Qty_Out);
      sgLedger.Cells[7, r] := Money(B.Ledgers[i].Unit_Cost);
      sgLedger.Cells[8, r] := Money(B.Ledgers[i].Amount);
      Inc(r);
      if r > 2000 then
          Break;
    end;
  Grid_Rows(sgLedger, r - 1);

  Say(Format('领料 %d 张，报工 %d 张，入库 %d 张，台账 %d 行。',
    [Length(B.Issues), Length(B.Reports), Length(B.Receipts), Length(B.Ledgers)]));
end;

procedure TDoc_Form.btnRefreshClick(Sender: TObject);
begin
  Refresh_All;
end;

procedure TDoc_Form.btnStockClick(Sender: TObject);
var
  B: TBook;
  err: string;
  n: Integer;
  path: string;
begin
  if not Load_Book(FDir, B, err) then
      exit;
  path := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + CS_Prefix + '_stock.csv';
  if not Export_Stock_Csv(path, B, n, err) then
    begin
      Say('导出失败：' + err, True);
      exit;
    end;
  Say(Format('库存已导出 %d 行 → %s', [n, ExtractFileName(path)]));
end;

procedure TDoc_Form.btnLedgerClick(Sender: TObject);
var
  B: TBook;
  err: string;
  n: Integer;
  path: string;
begin
  if not Load_Book(FDir, B, err) then
      exit;
  path := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + CS_Prefix + '_ledger.csv';
  if not Export_Ledger_Csv(path, B, n, err) then
    begin
      Say('导出失败：' + err, True);
      exit;
    end;
  Say(Format('台账已导出 %d 行 → %s', [n, ExtractFileName(path)]));
end;

end.

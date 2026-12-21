unit _1286_Rep;

{ 报表. Three questions a shopkeeper actually asks, and only three:
  what is on the shelf and what is it worth; what moved and why; what sold and
  at what margin.

  Every figure here is derived from the documents on the spot, never stored, so
  a report can never disagree with the ledger it is printed from.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1286_Rep.lfm. Z.Busy's card is gone; the status strip names the same
  passes. The TabSheet is LCL's; the three grids keep their own column weights
  through the shared fitter. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids, ComCtrls,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1286_Core, _1286_Ui;

type
  TRep_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblFrom: TLabel;
    edFrom: TEdit;
    lblTo: TLabel;
    edTo: TEdit;
    btnRun: TButton;
    btnExport: TButton;
    btnClose: TButton;
    pc: TPageControl;
    tabStock: TTabSheet;
    tabLedger: TTabSheet;
    tabSales: TTabSheet;
    sgStock: TStringGrid;
    sgLedger: TStringGrid;
    sgSales: TStringGrid;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure FormShow(Sender: TObject);
    procedure btnRunClick(Sender: TObject);
    procedure btnExportClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
    procedure pcChange(Sender: TObject);
  private
    FDir: string;
    procedure Run_All;
    procedure Do_Stock;
    procedure Do_Ledger;
    procedure Do_Sales;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Reports(const Dir_: string);

implementation

{$R *.lfm}

procedure Show_Reports(const Dir_: string);
var
  F: TRep_Form;
begin
  F := TRep_Form.Create(Application);
  F.Dir_ := Dir_;
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TRep_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TRep_Form.FormCreate(Sender: TObject);
begin
  sgStock.Cells[0, 0] := '仓库';
  sgStock.Cells[1, 0] := '商品编码';
  sgStock.Cells[2, 0] := '商品名称';
  sgStock.Cells[3, 0] := '规格';
  sgStock.Cells[4, 0] := '数量';
  sgStock.Cells[5, 0] := '均价';
  sgStock.Cells[6, 0] := '金额';

  sgLedger.Cells[0, 0] := '日期';
  sgLedger.Cells[1, 0] := '单号';
  sgLedger.Cells[2, 0] := '类型';
  sgLedger.Cells[3, 0] := '商品';
  sgLedger.Cells[4, 0] := '仓库';
  sgLedger.Cells[5, 0] := '入库';
  sgLedger.Cells[6, 0] := '出库';
  sgLedger.Cells[7, 0] := '单位成本';
  sgLedger.Cells[8, 0] := '金额';
  sgLedger.Cells[9, 0] := '往来单位';

  sgSales.Cells[0, 0] := '商品编码';
  sgSales.Cells[1, 0] := '商品名称';
  sgSales.Cells[2, 0] := '销售数量';
  sgSales.Cells[3, 0] := '销售收入';
  sgSales.Cells[4, 0] := '销售成本';
  sgSales.Cells[5, 0] := '毛利';
  sgSales.Cells[6, 0] := '毛利率';

  pc.ActivePageIndex := 0;
  { Three grids on three tabs; each keeps its own weights, so switching tab or
    dragging the frame refits the one that is showing. }
  Fit_Forms_On_Resize(Self);
end;

procedure TRep_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TRep_Form.FormShow(Sender: TObject);
begin
  Run_All;
end;

procedure TRep_Form.Run_All;
begin
  { Three passes, each reopening the book and walking every document. The status
    strip names the pass so a month of documents reads as progress, not a hang. }
  Say('正在汇总库存表…');
  Do_Stock;
  Say('正在汇总出入库流水…');
  Do_Ledger;
  Say('正在汇总销售表…');
  Do_Sales;
  Say('三张表已按当前单据重新算过。');
end;

procedure TRep_Form.Do_Stock;
var
  B: TBook;
  err, w1: string;
  i, j, r: Integer;
  q, v, total_q, total_v: Double;
begin
  sgStock.RowCount := 2;
  total_q := 0;
  total_v := 0;
  if not Load_Book(FDir, B, err) then
    begin
      Say('打开账套失败：' + err, True);
      exit;
    end;
  r := 1;
  for i := 0 to Length(B.Stocks) - 1 do
    begin
      q := B.Stocks[i].Qty;
      v := B.Stocks[i].Value;
      { A row that is empty in both quantity and value carries no information
        and only makes the printed sheet longer. }
      if (Abs(q) < 0.0001) and (Abs(v) < 0.005) then
          Continue;
      j := Find_Wh(B, B.Stocks[i].Wh_Id);
      if j >= 0 then
          w1 := B.Whs[j].Name_
      else
          w1 := '';
      j := Find_Item(B, B.Stocks[i].Item_Id);
      if j < 0 then
          Continue;
      sgStock.Cells[0, r] := w1;
      sgStock.Cells[1, r] := B.Items[j].Code;
      sgStock.Cells[2, r] := B.Items[j].Name_;
      sgStock.Cells[3, r] := B.Items[j].Spec;
      sgStock.Cells[4, r] := Qty_S(q);
      if Abs(q) > 0.0001 then
          sgStock.Cells[5, r] := Num2(v / q)
      else
          sgStock.Cells[5, r] := '0.00';
      sgStock.Cells[6, r] := Num2(v);
      total_q := total_q + q;
      total_v := total_v + v;
      Inc(r);
      sgStock.RowCount := r + 1;
    end;
  Say(Format('库存明细 %d 行，数量合计 %s，金额合计 %s 元',
    [r - 1, Qty_S(total_q), Money(total_v)]));
end;

procedure TRep_Form.Do_Ledger;
var
  B: TBook;
  err, from_, to_, w1, nm: string;
  i, j, r: Integer;
begin
  sgLedger.RowCount := 2;
  from_ := Trim(edFrom.Text);
  to_ := Trim(edTo.Text);
  if not Load_Book(FDir, B, err) then
    begin
      Say('打开账套失败：' + err, True);
      exit;
    end;
  r := 1;
  for i := 0 to Length(B.Ledgers) - 1 do
    begin
      if (from_ <> '') and (B.Ledgers[i].Day < from_) then
          Continue;
      if (to_ <> '') and (B.Ledgers[i].Day > to_) then
          Continue;
      j := Find_Item(B, B.Ledgers[i].Item_Id);
      if j >= 0 then
          nm := B.Items[j].Code + ' ' + B.Items[j].Name_
      else
          nm := '';
      j := Find_Wh(B, B.Ledgers[i].Wh_Id);
      if j >= 0 then
          w1 := B.Whs[j].Name_
      else
          w1 := '';
      sgLedger.Cells[0, r] := B.Ledgers[i].Day;
      sgLedger.Cells[1, r] := B.Ledgers[i].No_;
      sgLedger.Cells[2, r] := B.Ledgers[i].Kind_;
      sgLedger.Cells[3, r] := nm;
      sgLedger.Cells[4, r] := w1;
      if B.Ledgers[i].Qty_In > 0 then
          sgLedger.Cells[5, r] := Qty_S(B.Ledgers[i].Qty_In)
      else
          sgLedger.Cells[5, r] := '';
      if B.Ledgers[i].Qty_Out > 0 then
          sgLedger.Cells[6, r] := Qty_S(B.Ledgers[i].Qty_Out)
      else
          sgLedger.Cells[6, r] := '';
      sgLedger.Cells[7, r] := Num2(B.Ledgers[i].Unit_Cost);
      sgLedger.Cells[8, r] := Num2(B.Ledgers[i].Amount);
      sgLedger.Cells[9, r] := B.Ledgers[i].Partner;
      Inc(r);
      sgLedger.RowCount := r + 1;
    end;
  if (from_ = '') and (to_ = '') then
      Say(Format('台账 %d 行（日期范围：全部）', [r - 1]))
  else
      Say(Format('台账 %d 行（日期范围：%s ~ %s）', [r - 1, from_, to_]));
end;

procedure TRep_Form.Do_Sales;
var
  B: TBook;
  err, from_, to_: string;
  i, j, r, ii: Integer;
  qty, amt, cost: array of Double;
  seen: array of Boolean;
  sign: Double;
  gp, gq, ga, gc: Double;
  rate: string;
begin
  from_ := Trim(edFrom.Text);
  to_ := Trim(edTo.Text);
  sgSales.RowCount := 2;
  if not Load_Book(FDir, B, err) then
    begin
      Say('打开账套失败：' + err, True);
      exit;
    end;

  SetLength(qty, Length(B.Items));
  SetLength(amt, Length(B.Items));
  SetLength(cost, Length(B.Items));
  SetLength(seen, Length(B.Items));
  for i := 0 to High(B.Items) do
    begin
      qty[i] := 0;
      amt[i] := 0;
      cost[i] := 0;
      seen[i] := False;
    end;

  gq := 0;
  ga := 0;
  gc := 0;
  for i := 0 to Length(B.Docs) - 1 do
    begin
      if B.Docs[i].Kind_ <> DK_Out then
          Continue;
      if B.Docs[i].St <> ST_Posted then
          Continue;
      { A reversed document and its red twin both stay out; otherwise the sale
        would be counted once as positive and once as negative, which is the
        same number but a lie about how many documents exist. }
      if (B.Docs[i].Rev = 1) or (B.Docs[i].Red = 1) then
          Continue;
      if (from_ <> '') and (B.Docs[i].Day < from_) then
          Continue;
      if (to_ <> '') and (B.Docs[i].Day > to_) then
          Continue;
      for j := 0 to Length(B.Lines) - 1 do
        begin
          if B.Lines[j].Doc_Id <> B.Docs[i].Id then
              Continue;
          ii := Find_Item(B, B.Lines[j].Item_Id);
          if ii < 0 then
              Continue;
          sign := 1;
          qty[ii] := qty[ii] + sign * B.Lines[j].Qty;
          amt[ii] := amt[ii] + sign * B.Lines[j].Amount;
          cost[ii] := cost[ii] + sign * B.Lines[j].Cost_ * B.Lines[j].Qty;
          seen[ii] := True;
        end;
    end;

  r := 1;
  for i := 0 to High(B.Items) do
    if seen[i] then
      begin
        sgSales.Cells[0, r] := B.Items[i].Code;
        sgSales.Cells[1, r] := B.Items[i].Name_;
        sgSales.Cells[2, r] := Qty_S(qty[i]);
        sgSales.Cells[3, r] := Num2(amt[i]);
        sgSales.Cells[4, r] := Num2(cost[i]);
        sgSales.Cells[5, r] := Num2(amt[i] - cost[i]);
        if Abs(amt[i]) > 0.005 then
            rate := Format('%.1f%%', [(amt[i] - cost[i]) / amt[i] * 100])
        else
            rate := '-';
        sgSales.Cells[6, r] := rate;
        gq := gq + qty[i];
        ga := ga + amt[i];
        gc := gc + cost[i];
        Inc(r);
        sgSales.RowCount := r + 1;
      end;

  gp := ga - gc;
  Say(Format('销售汇总：数量 %s，收入 %s，成本 %s，毛利 %s 元',
    [Qty_S(gq), Money(ga), Money(gc), Money(gp)]));
end;

procedure TRep_Form.pcChange(Sender: TObject);
begin
  case pc.ActivePageIndex of
    0: Do_Stock;
    1: Do_Ledger;
    2: Do_Sales;
  end;
end;

procedure TRep_Form.btnRunClick(Sender: TObject);
begin
  Run_All;
end;

procedure TRep_Form.btnExportClick(Sender: TObject);
var
  B: TBook;
  err, path: string;
  rows: Integer;
  ok: Boolean;
begin
  if not Load_Book(FDir, B, err) then
    begin
      Say('打开账套失败：' + err, True);
      exit;
    end;
  { Files land next to the exe, prefixed with the exe name, so a copy of the
    program carries its own exports and never writes outside its folder. }
  case pc.ActivePageIndex of
    0:
      begin
        path := ChangeFileExt(ParamStr(0), '') + '_stock.csv';
        ok := Export_Stock_Csv(path, B, rows, err);
      end;
    1:
      begin
        path := ChangeFileExt(ParamStr(0), '') + '_ledger.csv';
        ok := Export_Ledger_Csv(path, B, rows, err);
      end;
  else
    begin
      path := ChangeFileExt(ParamStr(0), '') + '_docs.csv';
      ok := Export_Doc_Csv(path, B, rows, err);
    end;
  end;
  if not ok then
    begin
      Say('导出失败：' + err, True);
      exit;
    end;
  Say(Format('已导出 %s（%d 行，UTF-8 带 BOM，Excel 可直接打开）', [path, rows]));
end;

procedure TRep_Form.btnCloseClick(Sender: TObject);
begin
  Close;
end;

end.

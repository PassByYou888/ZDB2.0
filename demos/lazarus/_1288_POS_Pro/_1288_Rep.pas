unit _1288_Rep;

{ 报表. Three questions a shopkeeper actually asks, and only three:
  what is on the shelf and what is it worth; what moved and why; what sold and
  at what margin.

  Every figure here is derived from the documents on the spot, never stored, so
  a report can never disagree with the ledger it is printed from.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1288_Rep.lfm. Z.Busy's progress card is gone; the strip names each pass.
  unit's TProc does not compile on FPC); the strip at the bottom names the step.
  System.IOUtils and TEncoding are replaced by Core and Kit helpers, and the
  self test still drives the real window instead of calling the engine directly. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids, ComCtrls,
  Z.PascalStrings, Z.UnicodeMixedLib,
  ZDB2Demo.Kit,
  _1288_Core, _1288_Pos_Core, _1288_Ui;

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
    tabCash: TTabSheet;
    sgStock: TStringGrid;
    sgLedger: TStringGrid;
    sgSales: TStringGrid;
    sgCash: TStringGrid;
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
    procedure Do_Cash;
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

  sgCash.Cells[0, 0] := '日期';
  sgCash.Cells[1, 0] := '单数';
  sgCash.Cells[2, 0] := '销售';
  sgCash.Cells[3, 0] := '退款';
  sgCash.Cells[4, 0] := '现金';
  sgCash.Cells[5, 0] := '银行卡';
  sgCash.Cells[6, 0] := '手机';
  sgCash.Cells[7, 0] := '储值';
  sgCash.Cells[8, 0] := '客单价';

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
  { Four passes over the book, one per tab: a grown book takes long enough
    that the window would show nothing at all while it happens. The gate
    names each pass as it starts, so a slow shop month reads as progress
    rather than as a freeze. }
    Do_Stock;
    Say('正在汇总出入库流水…');
    Do_Ledger;
    Say('正在汇总销售表…');
    Do_Sales;
    Say('正在汇总收款方式…');
    Do_Cash;
  Say('四张表已按当前单据重新算过。');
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

{ Day by day money: what the tills took, split by how it was paid. It is built
  from the tender rows, not from the document totals, so a bill paid half in
  stored value still shows the two halves where they belong, and a refund shows
  as money going back out on the day it was refunded. }
procedure TRep_Form.Do_Cash;
var
  PR: TRet;
  err, from_, to_: string;
  i, r, k, tmp: Integer;
  order: array of Integer;
  days: TStringList;
  seen: TStringList;
  sales, refund, cash, card, mob, bal: array of Double;
  bills: array of Integer;
  d: Double;
  gt_sales, gt_refund, gt_bills: Double;
begin
  from_ := Trim(edFrom.Text);
  to_ := Trim(edTo.Text);
  if not Load_Retail(FDir, PR, err) then
    begin
      sgCash.RowCount := 2;
      Say('打开零售数据失败：' + err, True);
      exit;
    end;

  days := TStringList.Create;
  seen := TStringList.Create;
  try
    seen.Sorted := True;
    seen.Duplicates := dupIgnore;
    for i := 0 to Length(PR.Pays) - 1 do
      begin
        if (from_ <> '') and (PR.Pays[i].Day_ < from_) then
            Continue;
        if (to_ <> '') and (PR.Pays[i].Day_ > to_) then
            Continue;
        k := days.IndexOf(PR.Pays[i].Day_);
        if k < 0 then
          begin
            k := days.Add(PR.Pays[i].Day_);
            SetLength(sales, k + 1);
            SetLength(refund, k + 1);
            SetLength(cash, k + 1);
            SetLength(card, k + 1);
            SetLength(mob, k + 1);
            SetLength(bal, k + 1);
            SetLength(bills, k + 1);
            sales[k] := 0; refund[k] := 0; cash[k] := 0;
            card[k] := 0; mob[k] := 0; bal[k] := 0; bills[k] := 0;
          end;
        { Change is paid out of the drawer, so the cash line is net of it; the
          other tenders never carry change. }
        d := PR.Pays[i].Amount;
        if d >= 0 then
          begin
            if SameText(PR.Pays[i].Method, PM_Cash) then
                sales[k] := sales[k] + d - PR.Pays[i].Change
            else
                sales[k] := sales[k] + d;
            if seen.IndexOf(PR.Pays[i].Day_ + '#' + IntToStr(PR.Pays[i].Doc_Id)) < 0 then
              begin
                seen.Add(PR.Pays[i].Day_ + '#' + IntToStr(PR.Pays[i].Doc_Id));
                Inc(bills[k]);
              end;
          end
        else
            refund[k] := refund[k] + (-d);
        if SameText(PR.Pays[i].Method, PM_Cash) then
            cash[k] := cash[k] + d - PR.Pays[i].Change
        else if SameText(PR.Pays[i].Method, PM_Card) then
            card[k] := card[k] + d
        else if SameText(PR.Pays[i].Method, PM_Wech) or SameText(PR.Pays[i].Method, PM_Alip) then
            mob[k] := mob[k] + d
        else if SameText(PR.Pays[i].Method, PM_Bal) then
            bal[k] := bal[k] + d;
      end;

    { The days arrive in the order the tenders were read. The report is a diary,
      so the rows are put in date order here, carrying their own index with them
      instead of sorting the list and losing which totals belong to which day. }
    SetLength(order, days.Count);
    for i := 0 to High(order) do
        order[i] := i;
    for i := 0 to High(order) - 1 do
      for k := i + 1 to High(order) do
        if days[order[k]] < days[order[i]] then
          begin
            tmp := order[i];
            order[i] := order[k];
            order[k] := tmp;
          end;
    { LCL's TStringGrid, unlike VCL's, raises EGridException when a cell outside
      RowCount is written; it never grows the grid for us. The row count has to
      be correct before the first cell lands, otherwise the second day of the
      book aborts the whole pass and the page stays half drawn. }
    if sgCash.RowCount < days.Count + 2 then
        sgCash.RowCount := days.Count + 2;
    for k := 0 to High(order) do
      begin
        i := order[k];
        sgCash.Cells[0, k + 1] := days[i];
        sgCash.Cells[1, k + 1] := IntToStr(bills[i]);
        sgCash.Cells[2, k + 1] := Num2(sales[i]);
        sgCash.Cells[3, k + 1] := Num2(refund[i]);
        sgCash.Cells[4, k + 1] := Num2(cash[i]);
        sgCash.Cells[5, k + 1] := Num2(card[i]);
        sgCash.Cells[6, k + 1] := Num2(mob[i]);
        sgCash.Cells[7, k + 1] := Num2(bal[i]);
        if bills[i] > 0 then
            sgCash.Cells[8, k + 1] := Num2(R2(sales[i] / bills[i]))
        else
            sgCash.Cells[8, k + 1] := '0.00';
      end;
    r := days.Count;
    sgCash.RowCount := r + 2;

    gt_sales := 0;
    gt_refund := 0;
    gt_bills := 0;
    for k := 0 to High(sales) do
      begin
        gt_sales := gt_sales + sales[k];
        gt_refund := gt_refund + refund[k];
        gt_bills := gt_bills + bills[k];
      end;
    if r = 0 then
        Say('收银日报：这段时间没有收款记录。')
    else if gt_bills > 0 then
        Say(Format('收银日报 %d 天：销售 %s，退款 %s，%d 单，客单价 %s',
          [r, Money(gt_sales), Money(gt_refund), Round(gt_bills),
           Money(R2(gt_sales / gt_bills))]))
    else
        Say(Format('收银日报 %d 天：销售 %s，退款 %s，没有成交单',
          [r, Money(gt_sales), Money(gt_refund)]));
  finally
    seen.Free;
    days.Free;
  end;
end;

procedure TRep_Form.pcChange(Sender: TObject);
begin
  case pc.ActivePageIndex of
    0: Do_Stock;
    1: Do_Ledger;
    2: Do_Sales;
    3: Do_Cash;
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

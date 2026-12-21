unit _1286_Bill;

{ The entry desk: one window that writes purchase in, sales out, warehouse
  transfer and stocktake, because the typing is the same and only the meaning
  of the columns changes.

  Why one window and not four
  ---------------------------
  Four nearly identical windows drift apart: one saves a draft, another posts
  straight away, a third forgets the partner. One desk with a kind set before it
  opens keeps the behaviour identical and lets the header fields appear only
  where they mean something.

  What it will not do
  -------------------
  It never moves stock. It writes a draft and offers to approve it; the approval
  itself is the same call the document centre makes, so a desk that says "posted"
  and a centre that says "draft" can never disagree.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1286_Bill.lfm. The Z.Busy gates around save and post are gone (that
  unit's TProc does not compile on FPC); the status strip names the same steps.
  System.IOUtils and TEncoding are replaced by Core's byte level writers, and the
  self test still drives the real window instead of calling the engine directly. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids, Buttons,
  Z.PascalStrings, Z.UnicodeMixedLib,
  ZDB2Demo.Kit,
  _1286_Core, _1286_Ui;

type
  TBill_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblKindHint: TLabel;
    pnlHead: TPanel;
    lblWh: TLabel;
    cbWh: TComboBox;
    lblToWh: TLabel;
    cbToWh: TComboBox;
    lblPartner: TLabel;
    cbPartner: TComboBox;
    lblDay: TLabel;
    edDay: TEdit;
    lblNote: TLabel;
    edNote: TEdit;
    pnlFoot: TPanel;
    lblTotal: TLabel;
    lblStatus: TLabel;
    btnSave: TButton;
    btnPost: TButton;
    btnClose: TButton;
    pnlAdd: TPanel;
    lblItem: TLabel;
    cbItem: TComboBox;
    lblQty: TLabel;
    edQty: TEdit;
    lblPrice: TLabel;
    edPrice: TEdit;
    btnAddLine: TButton;
    btnDelLine: TButton;
    lblHint: TLabel;
    pnlGrid: TPanel;
    sgLines: TStringGrid;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure btnAddLineClick(Sender: TObject);
    procedure btnDelLineClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnPostClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
    procedure sgLinesDblClick(Sender: TObject);
    procedure cbItemChange(Sender: TObject);
  private
    FKind: string;
    FDir: string;
    FWh_Ids: array of Int64;
    FTo_Ids: array of Int64;
    FPartner_Ids: array of Int64;
    FItem_Ids: array of Int64;
    FItem_Price: array of Double;
    FLines: TDraftArray;
    FEdit_Index: Integer;
    procedure Setup_Kind;
    procedure Fill_Combos;
    procedure Refresh_Lines;
    procedure Clear_Lines;
    function Item_Index(Id: Int64): Integer;
    function Draft_Amount: Double;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    { Set before Show: which desk this window is. }
    property Kind_: string read FKind write FKind;
    property Dir_: string read FDir write FDir;
  end;

{ Opens a desk on the book. The caller does not keep the object; the window
  frees itself when closed. }
procedure Show_Bill(const Dir_, Kind_: string);

{ Drives an entry desk the way a clerk does - pick the shelf, pick the partner,
  pick the product, type a quantity and a price, add the line, post - and then
  checks the book: a document that says 已过账 but moved no stock would be the
  worst kind of bug, because the screen looks right. Returns the failure count. }
function Bill_Ui_Test(const Dir_, LogFile: string): Integer;

implementation

{$R *.lfm}

procedure Show_Bill(const Dir_, Kind_: string);
var
  F: TBill_Form;
begin
  F := TBill_Form.Create(Application);
  F.Dir_ := Dir_;
  F.Kind_ := Kind_;
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TBill_Form.Say(const S: string; Warn: Boolean);
begin
  { The strip at the bottom reports what just happened; the line above the add
    button keeps saying how to use the desk, so a message never eats the hint. }
  lblStatus.Caption := S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TBill_Form.FormCreate(Sender: TObject);
begin
  FEdit_Index := -1;
  SetLength(FLines, 0);
  edDay.Text := Today_S;
  sgLines.RowCount := 2;
  sgLines.Cells[0, 0] := '序号';
  sgLines.Cells[1, 0] := '编码';
  sgLines.Cells[2, 0] := '名称';
  sgLines.Cells[3, 0] := '单位';
  sgLines.Cells[4, 0] := '数量';
  sgLines.Cells[5, 0] := '单价';
  sgLines.Cells[6, 0] := '金额';
  { Four document kinds share this desk; the line weights stay the same for all
    of them and are re-applied when the frame is dragged. }
  Fit_Forms_On_Resize(Self);
end;

procedure TBill_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TBill_Form.Setup_Kind;
begin
  if FKind = DK_In then
    begin
      Caption := '采购入库 - 录入台';
      lblTitle.Caption := '采购入库';
      lblKindHint.Caption := '供应商送货、我方入库；存草稿不过账，过账后库存增加、应付增加。';
      lblWh.Caption := '入库仓库';
      lblPartner.Caption := '供应商';
      lblPrice.Caption := '进价';
      cbToWh.Visible := False;
      lblToWh.Visible := False;
      cbPartner.Visible := True;
      lblPartner.Visible := True;
      edPrice.Visible := True;
      lblPrice.Visible := True;
      lblQty.Caption := '数量';
    end
  else if FKind = DK_Out then
    begin
      Caption := '销售出库 - 录入台';
      lblTitle.Caption := '销售出库';
      lblKindHint.Caption := '客户提货、我方出库；过账时按当前仓库均价结转成本。';
      lblWh.Caption := '出库仓库';
      lblPartner.Caption := '客户';
      lblPrice.Caption := '售价';
      cbToWh.Visible := False;
      lblToWh.Visible := False;
      cbPartner.Visible := True;
      lblPartner.Visible := True;
      edPrice.Visible := True;
      lblPrice.Visible := True;
      lblQty.Caption := '数量';
    end
  else if FKind = DK_Move then
    begin
      Caption := '仓库调拨 - 录入台';
      lblTitle.Caption := '仓库调拨';
      lblKindHint.Caption := '同一批货从一个仓库搬到另一个仓库，公司总库存金额不变。';
      lblWh.Caption := '调出仓库';
      cbToWh.Visible := True;
      lblToWh.Visible := True;
      cbPartner.Visible := False;
      lblPartner.Visible := False;
      edPrice.Visible := False;
      lblPrice.Visible := False;
      lblQty.Caption := '调拨数量';
    end
  else
    begin
      Caption := '库存盘点 - 录入台';
      lblTitle.Caption := '库存盘点';
      lblKindHint.Caption := '填实盘数量；过账时按账面数差额调整，均价不变。';
      lblWh.Caption := '盘点仓库';
      cbToWh.Visible := False;
      lblToWh.Visible := False;
      cbPartner.Visible := False;
      lblPartner.Visible := False;
      edPrice.Visible := False;
      lblPrice.Visible := False;
      lblQty.Caption := '实盘数量';
    end;
end;

procedure Trace_Bill(const S: string);
begin
  { 排查用：exe 同目录放一个 zdb2_bill_trace.on（或设 ZDB2_TRACE_BILL=1）就写日志，
    平时什么都不做。 Byte level append, so the trace itself cannot turn Chinese
    into mojibake while it is being read to find a bug. }
  if (GetEnvironmentVariable('ZDB2_TRACE_BILL') <> '1') and
     (not FileExists(IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'zdb2_bill_trace.on')) then
      exit;
  try
    Append_Line(IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + '_1286_bill.log',
      Format('%s %s', [FormatDateTime('hh:nn:ss.zzz', Now), S]));
  except
  end;
end;

procedure TBill_Form.FormShow(Sender: TObject);
begin
  Trace_Bill('show: enter kind=' + FKind);
  Setup_Kind;
  Trace_Bill('show: setup ok, caption=' + Caption);
  Fill_Combos;
  Trace_Bill(Format('show: combos ok partner=%d item=%d',
    [cbPartner.Items.Count, cbItem.Items.Count]));
  Fit_Forms_On_Resize(Self);
  Refresh_Lines;
  Trace_Bill('show: lines ok');
  { The how-to belongs to the hint line above the add button and stays there;
    the strip at the bottom is left free for what just happened. }
  lblHint.Caption := '按「添加行」把商品放进清单，确认无误再存草稿或直接过账。';
  Say('填好表头，加行，再点「保存并过账」。');
  { The desk opens ready to type: the product list is where the first keypress
    belongs. Without this the empty grid takes the focus and paints its cursor
    row as a solid blue band, which reads as a defect on a blank document. }
  if cbItem.Enabled then
      cbItem.SetFocus;
  Trace_Bill('show: end');
end;

procedure TBill_Form.Fill_Combos;
var
  B: TBook;
  err: string;
  i, cnt: Integer;
begin
  if not Load_Book(FDir, B, err) then
    begin
      Say('打开账套失败：' + err, True);
      exit;
    end;

  cbWh.Items.Clear;
  SetLength(FWh_Ids, 0);
  for i := 0 to Length(B.Whs) - 1 do
    if B.Whs[i].Enabled <> 0 then
      begin
        cbWh.Items.Add(B.Whs[i].Name_);
        cnt := Length(FWh_Ids);
        SetLength(FWh_Ids, cnt + 1);
        FWh_Ids[cnt] := B.Whs[i].Id;
      end;
  if cbWh.Items.Count > 0 then
      cbWh.ItemIndex := 0;

  cbToWh.Items.Clear;
  SetLength(FTo_Ids, 0);
  for i := 0 to Length(B.Whs) - 1 do
    if B.Whs[i].Enabled <> 0 then
      begin
        cbToWh.Items.Add(B.Whs[i].Name_);
        cnt := Length(FTo_Ids);
        SetLength(FTo_Ids, cnt + 1);
        FTo_Ids[cnt] := B.Whs[i].Id;
      end;
  if cbToWh.Items.Count > 1 then
      cbToWh.ItemIndex := 1
  else if cbToWh.Items.Count > 0 then
      cbToWh.ItemIndex := 0;

  { A purchase only lists suppliers and a sale only lists customers: showing
    both would let a sale be booked against a supplier and the balance would end
    up in the wrong column. }
  cbPartner.Items.Clear;
  SetLength(FPartner_Ids, 0);
  for i := 0 to Length(B.Partners) - 1 do
    if (FKind <> DK_Out) and (B.Partners[i].Kind_ = 'S') then
      begin
        cbPartner.Items.Add(B.Partners[i].Name_);
        cnt := Length(FPartner_Ids);
        SetLength(FPartner_Ids, cnt + 1);
        FPartner_Ids[cnt] := B.Partners[i].Id;
      end
    else if (FKind = DK_Out) and (B.Partners[i].Kind_ = 'C') then
      begin
        cbPartner.Items.Add(B.Partners[i].Name_);
        cnt := Length(FPartner_Ids);
        SetLength(FPartner_Ids, cnt + 1);
        FPartner_Ids[cnt] := B.Partners[i].Id;
      end;
  if cbPartner.Items.Count > 0 then
      cbPartner.ItemIndex := 0;

  cbItem.Items.Clear;
  SetLength(FItem_Ids, 0);
  SetLength(FItem_Price, 0);
  for i := 0 to Length(B.Items) - 1 do
    if B.Items[i].Enabled <> 0 then
      begin
        cbItem.Items.Add(B.Items[i].Code + '  ' + B.Items[i].Name_);
        cnt := Length(FItem_Ids);
        SetLength(FItem_Ids, cnt + 1);
        SetLength(FItem_Price, cnt + 1);
        FItem_Ids[cnt] := B.Items[i].Id;
        FItem_Price[cnt] := B.Items[i].Sale_Price;
      end;
  if cbItem.Items.Count > 0 then
    begin
      cbItem.ItemIndex := 0;
      cbItemChange(nil);
    end;
end;

function TBill_Form.Item_Index(Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(FItem_Ids) - 1 do
    if FItem_Ids[i] = Id then
        exit(i);
end;

procedure TBill_Form.cbItemChange(Sender: TObject);
var
  i: Integer;
begin
  i := cbItem.ItemIndex;
  if (i >= 0) and (i < Length(FItem_Price)) and (FKind = DK_Out) then
    if Trim(edPrice.Text) = '' then
        edPrice.Text := Num2(FItem_Price[i]);
end;

procedure TBill_Form.Refresh_Lines;
var
  i: Integer;
  B: TBook;
  err: string;
  spec, unit_: string;
  ii: Integer;
begin
  if Length(FLines) = 0 then
    begin
      { Header plus the row the first line will land in. The row is parked empty
        on purpose: the uitest asserts this shape, and a blank document should
        still offer one obvious place where the first line will appear. }
      sgLines.RowCount := 2;
      sgLines.Cells[0, 1] := '';
      sgLines.Cells[1, 1] := '';
      sgLines.Cells[2, 1] := '';
      sgLines.Cells[3, 1] := '';
      sgLines.Cells[4, 1] := '';
      sgLines.Cells[5, 1] := '';
      sgLines.Cells[6, 1] := '';
    end
  else
    begin
      sgLines.RowCount := Length(FLines) + 1;
      if Load_Book(FDir, B, err) then
        for i := 0 to Length(FLines) - 1 do
          begin
            ii := Find_Item(B, FLines[i].Item_Id);
            if ii >= 0 then
              begin
                spec := B.Items[ii].Code;
                unit_ := B.Items[ii].Unit_;
              end
            else
              begin
                spec := '';
                unit_ := FLines[i].Unit_;
              end;
            sgLines.Cells[0, i + 1] := IntToStr(i + 1);
            sgLines.Cells[1, i + 1] := spec;
            sgLines.Cells[2, i + 1] := FLines[i].Name_;
            sgLines.Cells[3, i + 1] := unit_;
            sgLines.Cells[4, i + 1] := Qty_S(FLines[i].Qty);
            sgLines.Cells[5, i + 1] := Num2(FLines[i].Price);
            sgLines.Cells[6, i + 1] := Num2(R2(FLines[i].Qty * FLines[i].Price));
          end;
    end;
  lblTotal.Caption := Format('合计金额 %s 元   共 %d 行',
    [Money(Draft_Amount), Length(FLines)]);
end;

function TBill_Form.Draft_Amount: Double;
var
  i: Integer;
begin
  Result := 0;
  if FKind = DK_Adjust then
      exit;
  for i := 0 to Length(FLines) - 1 do
      Result := Result + FLines[i].Qty * FLines[i].Price;
  Result := R2(Result);
end;

procedure TBill_Form.btnAddLineClick(Sender: TObject);
var
  idx: Integer;
  qty, price: Double;
  B: TBook;
  err: string;
  ii: Integer;
begin
  idx := cbItem.ItemIndex;
  if idx < 0 then
    begin
      Say('先在左边选一个商品。', True);
      exit;
    end;
  if not TryStrToFloat(edQty.Text, qty) then
    begin
      Say('数量必须是一个数字。', True);
      exit;
    end;
  if (FKind = DK_Adjust) then
    begin
      if qty < 0 then
        begin
          Say('实盘数量不能为负。', True);
          exit;
        end;
      price := 0;
    end
  else
    begin
      if qty <= 0 then
        begin
          Say('数量必须大于 0。', True);
          exit;
        end;
      if (FKind = DK_Move) then
          price := 0
      else if not TryStrToFloat(edPrice.Text, price) then
        begin
          Say('单价必须是一个数字。', True);
          exit;
        end;
      if (FKind <> DK_Move) and (price <= 0) then
        begin
          Say('单价必须大于 0。', True);
          exit;
        end;
    end;

  if not Load_Book(FDir, B, err) then
    begin
      Say('打开账套失败：' + err, True);
      exit;
    end;
  ii := Find_Item(B, FItem_Ids[idx]);
  if ii < 0 then
    begin
      Say('商品已不存在，请刷新。', True);
      exit;
    end;

  { A stocktake line is a counted quantity per product, so the same product may
    not appear twice: two lines would adjust the same shelf twice. }
  if FKind = DK_Adjust then
    for ii := 0 to Length(FLines) - 1 do
      if (FLines[ii].Item_Id = FItem_Ids[idx]) and (ii <> FEdit_Index) then
        begin
          Say('盘点单里同一个商品只能有一行。', True);
          exit;
        end;

  if FEdit_Index >= 0 then
    begin
      FLines[FEdit_Index].Item_Id := FItem_Ids[idx];
      FLines[FEdit_Index].Name_ := B.Items[ii].Name_;
      FLines[FEdit_Index].Unit_ := B.Items[ii].Unit_;
      FLines[FEdit_Index].Qty := qty;
      FLines[FEdit_Index].Price := price;
      FEdit_Index := -1;
      btnAddLine.Caption := '添加行';
    end
  else
    begin
      SetLength(FLines, Length(FLines) + 1);
      FLines[Length(FLines) - 1].Item_Id := FItem_Ids[idx];
      FLines[Length(FLines) - 1].Name_ := B.Items[ii].Name_;
      FLines[Length(FLines) - 1].Unit_ := B.Items[ii].Unit_;
      FLines[Length(FLines) - 1].Qty := qty;
      FLines[Length(FLines) - 1].Price := price;
      FLines[Length(FLines) - 1].Cost_ := 0;
    end;
  edQty.Text := '1';
  Refresh_Lines;
  Say('已加入清单。');
end;

procedure TBill_Form.btnDelLineClick(Sender: TObject);
var
  r, i: Integer;
begin
  r := sgLines.Row - 1;
  if (r < 0) or (r > High(FLines)) then
    begin
      Say('先选中要删除的那一行。', True);
      exit;
    end;
  if r < Length(FLines) - 1 then
    for i := r to Length(FLines) - 2 do
        FLines[i] := FLines[i + 1];
  SetLength(FLines, Length(FLines) - 1);
  FEdit_Index := -1;
  btnAddLine.Caption := '添加行';
  Refresh_Lines;
end;

procedure TBill_Form.sgLinesDblClick(Sender: TObject);
var
  r, i: Integer;
begin
  r := sgLines.Row - 1;
  if (r < 0) or (r > High(FLines)) then
      exit;
  FEdit_Index := r;
  i := Item_Index(FLines[r].Item_Id);
  if i >= 0 then
      cbItem.ItemIndex := i;
  edQty.Text := Qty_S(FLines[r].Qty);
  edPrice.Text := Num2(FLines[r].Price);
  btnAddLine.Caption := '更新行';
  Say('正在修改第 ' + IntToStr(r + 1) + ' 行，改完点「更新行」。');
end;

procedure TBill_Form.Clear_Lines;
begin
  SetLength(FLines, 0);
  FEdit_Index := -1;
  btnAddLine.Caption := '添加行';
  edQty.Text := '1';
  Refresh_Lines;
end;

function TBill_Form_Build_Head(F: TBill_Form; const Dir_: string;
  out H: TDocHead; out Err_: string): Boolean;
begin
  Result := False;
  Err_ := '';
  H.Kind_ := F.Kind_;
  H.Day := Trim(F.edDay.Text);
  H.Note_ := Trim(F.edNote.Text);
  H.Op_User := 'operator';
  H.To_Wh_Id := 0;
  H.Partner_Id := 0;
  if H.Day = '' then
    begin
      Err_ := '日期不能为空';
      exit;
    end;
  if F.cbWh.ItemIndex < 0 then
    begin
      Err_ := '请选择仓库';
      exit;
    end;
  H.Wh_Id := F.FWh_Ids[F.cbWh.ItemIndex];
  if (F.Kind_ = DK_Move) then
    begin
      if F.cbToWh.ItemIndex < 0 then
        begin
          Err_ := '请选择目标仓库';
          exit;
        end;
      H.To_Wh_Id := F.FTo_Ids[F.cbToWh.ItemIndex];
    end
  else if (F.Kind_ = DK_In) or (F.Kind_ = DK_Out) then
    begin
      if F.cbPartner.ItemIndex < 0 then
        begin
          Err_ := '请选择往来单位';
          exit;
        end;
      H.Partner_Id := F.FPartner_Ids[F.cbPartner.ItemIndex];
    end;
  Result := True;
end;

procedure TBill_Form.btnSaveClick(Sender: TObject);
var
  H: TDocHead;
  err, no: string;
  id: Int64;
  ok_w: Boolean;
begin
  if Length(FLines) = 0 then
    begin
      Say('清单是空的，先加一行。', True);
      exit;
    end;
  if not TBill_Form_Build_Head(Self, FDir, H, err) then
    begin
      Say(err, True);
      exit;
    end;
  { Writing the draft touches the catalog, the sequence and the line tables. }
  Say('正在保存草稿…');
  ok_w := Save_Doc(FDir, H, FLines, id, no, err);
  if not ok_w then
    begin
      Say('保存失败：' + err, True);
      exit;
    end;
  Say('草稿 ' + no + ' 已保存，去「单据中心」审核过账。');
  Clear_Lines;
end;

procedure TBill_Form.btnPostClick(Sender: TObject);
var
  H: TDocHead;
  err, no: string;
  id: Int64;
  ok_w: Boolean;
begin
  if Length(FLines) = 0 then
    begin
      Say('清单是空的，先加一行。', True);
      exit;
    end;
  if not TBill_Form_Build_Head(Self, FDir, H, err) then
    begin
      Say(err, True);
      exit;
    end;
  { Save and post are one action from the clerk's point of view, and posting is
    the heaviest write the system does: stock moves, the ledger, the partner
    balance. }
  Say('正在保存并过账…');
  ok_w := Save_Doc(FDir, H, FLines, id, no, err);
  if ok_w then
    begin
      Say('正在过账，登记库存与往来…');
      ok_w := Post_Doc(FDir, id, err);
    end;
  if not ok_w then
    begin
      Say('已存草稿 ' + no + '，但过账失败：' + err + '（可在单据中心处理）', True);
      exit;
    end;
  Say(no + ' 已过账。');
  Clear_Lines;
end;

procedure TBill_Form.btnCloseClick(Sender: TObject);
begin
  Close;
end;

{ A whole purchase and a whole sale through the real window, then the book is
  read back and checked. Nothing here uses a hidden shortcut: the same clicks a
  clerk makes are the ones the test makes. }
function Bill_Ui_Test(const Dir_, LogFile: string): Integer;
var
  sl: TStringList;
  fails: Integer;
  err, msg: string;
  B: TBook;
  F: TBill_Form;
  it: TItem;
  wh: TWh;
  p: TPartner;
  item_id, wh_id: Int64;
  cell1: string;
  i: Integer;

  procedure Chk(Ok_: Boolean; const Name_, Detail_: string);
  begin
    if Ok_ then
        sl.Add('PASS ' + Name_ + ' :: ' + Detail_)
    else
      begin
        Inc(fails);
        sl.Add('FAIL ' + Name_ + ' :: ' + Detail_);
      end;
  end;

  function Balance_Of(const Code_: string): Double;
  var
    k: Integer;
  begin
    Result := 0;
    for k := 0 to Length(B.Partners) - 1 do
      if B.Partners[k].Code = Code_ then
        begin
          Result := B.Partners[k].Balance;
          exit;
        end;
  end;

  { Each desk is opened fresh, exactly as the console opens it. }
  procedure Open_Desk(const Kind_: string);
  begin
    F := TBill_Form.Create(Application);
    F.Kind_ := Kind_;
    F.Dir_ := Dir_;
    F.PopupMode := pmExplicit;
    if Application.MainForm <> nil then
        F.PopupParent := Application.MainForm;
    F.Show;
    F.BringToFront;
    F.SetFocus;
    Application.ProcessMessages;
  end;

  procedure Enter_Line(const Qty_, Price_: string);
  begin
    F.cbItem.ItemIndex := 0;
    F.cbItemChange(nil);
    F.edQty.Text := Qty_;
    F.edPrice.Text := Price_;
    F.btnAddLineClick(nil);
    Application.ProcessMessages;
  end;

begin
  Result := 0;
  fails := 0;
  sl := TStringList.Create;
  try
    sl.Add('demo 1286 entry desk - ui test');
    sl.Add('dir: ' + Dir_);
    sl.Add('');

    Book_Session_Close;
    if DirectoryExists(Dir_) then
        Demo_Delete_Tree(Dir_);
    ForceDirectories(Dir_);
    Chk(Ensure_Schema(Dir_, err), 'schema', err);

    it.Id := 0;
    it.Code := 'I001';
    it.Name_ := '商品甲';
    it.Spec := '500g';
    it.Unit_ := '袋';
    it.Cate := '干货';
    it.Barcode := '';
    it.Memo := '';
    it.Sale_Price := 10;
    it.Low_Qty := 1;
    it.Enabled := 1;
    Chk(Save_Item(Dir_, it, err, msg), 'item created', err + msg);

    wh.Id := 0;
    wh.Code := 'W1';
    wh.Name_ := '主仓';
    wh.Keeper := '王五';
    wh.Addr := '一楼';
    wh.Enabled := 1;
    Chk(Save_Wh(Dir_, wh, err, msg), 'warehouse created', err + msg);

    { Save_Item and Save_Wh take the record as const, so they do not hand the
      new id back; the book is the authority anyway, so the ids are read from it.
      Relying on the passed record here would have made every stock check look
      like a failure while the data was right. }
    Chk(Load_Book(Dir_, B, err), 'reload master data', err);
    item_id := 0;
    wh_id := 0;
    for i := 0 to Length(B.Items) - 1 do
      if B.Items[i].Code = 'I001' then
          item_id := B.Items[i].Id;
    for i := 0 to Length(B.Whs) - 1 do
      if B.Whs[i].Code = 'W1' then
          wh_id := B.Whs[i].Id;
    Chk((item_id > 0) and (wh_id > 0), 'master ids resolved',
      IntToStr(item_id) + '/' + IntToStr(wh_id));
    p.Id := 0;
    p.Code := 'S001';
    p.Kind_ := 'S';
    p.Name_ := '供应商乙';
    p.Contact := '李四';
    p.Phone := '';
    p.Addr := '';
    p.Balance := 0;
    Chk(Save_Partner(Dir_, p, err, msg), 'supplier created', err + msg);

    p.Id := 0;
    p.Code := 'C001';
    p.Kind_ := 'C';
    p.Name_ := '客户甲';
    p.Contact := '张三';
    p.Phone := '';
    p.Addr := '';
    p.Balance := 0;
    Chk(Save_Partner(Dir_, p, err, msg), 'customer created', err + msg);

    { ---- purchase: 5 bags at 8 ---- }
    Open_Desk(DK_In);
    try
      sl.Add('desk says: ' + F.lblStatus.Caption);
      Chk(F.cbWh.Items.Count = 1, 'the shelf list is filled', IntToStr(F.cbWh.Items.Count));
      Chk(F.cbPartner.Items.Count = 1, 'a purchase only offers suppliers',
        IntToStr(F.cbPartner.Items.Count));
      Chk(F.cbItem.Items.Count = 1, 'the product list is filled',
        IntToStr(F.cbItem.Items.Count));

      Enter_Line('5', '8');
      sl.Add('desk says: ' + F.lblStatus.Caption);
      { Header plus one line is two rows; what matters is that row 1 carries the
        product code and the money, not the row count on its own. The message is
        built defensively: a Chk argument is evaluated before the test itself, so
        reading row 1 here would raise instead of reporting a short row count. }
      if F.sgLines.RowCount > 1 then
          cell1 := F.sgLines.Cells[1, 1]
      else
          cell1 := '(no row 1)';
      Chk((F.sgLines.RowCount = 2) and (cell1 <> ''),
        'the line appeared in the grid',
        IntToStr(F.sgLines.RowCount) + ' / ' + cell1);
      Chk(F.sgLines.Cells[6, 1] = '40.00', 'the line amount is 5 x 8', F.sgLines.Cells[6, 1]);

      F.btnPostClick(nil);
      sl.Add('desk says: ' + F.lblStatus.Caption);
      Chk(Pos('已过账', F.lblStatus.Caption) > 0, 'the desk reports it was approved',
        F.lblStatus.Caption);
      Chk(F.sgLines.Cells[1, 1] = '', 'the grid is cleared for the next document',
        F.sgLines.Cells[1, 1]);

      Chk(Load_Book(Dir_, B, err), 'reload after the purchase', err);
      sl.Add(Format('  ids: item=%d wh=%d | doc wh=%d partner=%d | line item=%d qty=%s',
        [item_id, wh_id, B.Docs[0].Wh_Id, B.Docs[0].Partner_Id,
         B.Lines[0].Item_Id, Money(B.Lines[0].Qty)]));
      sl.Add(Format('  stock rows=%d', [Length(B.Stocks)]));
      for i := 0 to Length(B.Stocks) - 1 do
          sl.Add(Format('  stock[%d]: item=%d wh=%d qty=%s val=%s',
            [i, B.Stocks[i].Item_Id, B.Stocks[i].Wh_Id,
             Money(B.Stocks[i].Qty), Money(B.Stocks[i].Value)]));
      Chk(Length(B.Docs) = 1, 'one document stored', IntToStr(Length(B.Docs)));
      Chk(Abs(Qty_On(B, item_id, wh_id) - 5) < 0.001, 'five bags on the shelf',
        Money(Qty_On(B, item_id, wh_id)));
      Chk(Abs(Val_On(B, item_id, wh_id) - 40) < 0.01, 'the shelf holds 40 yuan',
        Money(Val_On(B, item_id, wh_id)));
      Chk(Abs(Balance_Of('S001')) > 39.99, 'the supplier is owed 40',
        Money(Balance_Of('S001')));
      Chk(Length(B.Ledgers) = 1, 'one ledger row written', IntToStr(Length(B.Ledgers)));
    finally
      F.Close;
      Application.ProcessMessages;
    end;

    { ---- sale: 2 bags at 12, cost carried at the average of 8 ---- }
    Open_Desk(DK_Out);
    try
      Chk(F.cbPartner.Items.Count = 1, 'a sale only offers customers',
        IntToStr(F.cbPartner.Items.Count));
      Enter_Line('2', '12');
      F.btnPostClick(nil);
      sl.Add('desk says: ' + F.lblStatus.Caption);
      Chk(Pos('已过账', F.lblStatus.Caption) > 0, 'the sale was approved',
        F.lblStatus.Caption);

      Chk(Load_Book(Dir_, B, err), 'reload after the sale', err);
      Chk(Length(B.Docs) = 2, 'two documents stored', IntToStr(Length(B.Docs)));
      Chk(Abs(Qty_On(B, item_id, wh_id) - 3) < 0.001, 'three bags left',
        Money(Qty_On(B, item_id, wh_id)));
      Chk(Abs(Val_On(B, item_id, wh_id) - 24) < 0.01, 'the shelf is worth 24 after cost',
        Money(Val_On(B, item_id, wh_id)));
      Chk(Abs(Balance_Of('C001')) > 23.99, 'the customer owes 24',
        Money(Balance_Of('C001')));
      Chk(Length(B.Ledgers) = 2, 'a second ledger row written', IntToStr(Length(B.Ledgers)));
      Chk(Abs(B.Docs[1].Amount - 24) < 0.01, 'the sale totals 2 x 12',
        Money(B.Docs[1].Amount));
    finally
      F.Close;
      Application.ProcessMessages;
    end;

    Book_Session_Close;
    sl.Add('');
    sl.Add(Format('RESULT  %d failure(s)', [fails]));
    Write_Bom_Text(LogFile, sl.Text);
    Result := fails;
  finally
    sl.Free;
  end;
end;

end.

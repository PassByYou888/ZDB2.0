unit _1287_Sub;

{ 委外加工 - work sent out to a supplier with our own components.

  This is the third way to get a part made and the only one where the material
  keeps changing hands. Two things have to stay true or the book lies:

  1. Material at the vendor is still ours. Components leave RM and land in SUB,
     a warehouse that means "in transit, at a subcontractor". Only the receipt
     takes them out of SUB, so a batch sitting at a supplier for three weeks
     still shows up in the stock value.
  2. The vendor fee is part of the cost of the finished piece, not a separate
     expense line. Sub_Recv adds it in proportion to the quantity received, so
     two partial receipts cost exactly what one full receipt costs.

  A draft can be edited freely because nothing has moved yet. Once material has
  left, the only recorded actions are receipts and the close. That is the same
  rule the production order window follows. }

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
  TSub_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlLeft: TPanel;
    sgOrders: TStringGrid;
    lblComp: TLabel;
    sgComp: TStringGrid;
    pnlEdit: TPanel;
    lblVendor: TLabel;
    edVendor: TEdit;
    lblMat: TLabel;
    cbMat: TComboBox;
    lblQty: TLabel;
    edQty: TEdit;
    lblFee: TLabel;
    edFee: TEdit;
    lblDue: TLabel;
    edDue: TEdit;
    lblRecv: TLabel;
    edRecv: TEdit;
    lblMemo: TLabel;
    edMemo: TEdit;
    lblInfo: TLabel;
    btnNew: TButton;
    btnSave: TButton;
    btnSend: TButton;
    btnRecv: TButton;
    btnClose: TButton;
    btnReload: TButton;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure sgOrdersSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnSendClick(Sender: TObject);
    procedure btnRecvClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
    procedure btnReloadClick(Sender: TObject);
  private
    FDir: string;
    FId: Int64;
    procedure Refresh_All(Keep_Row: Integer = -1);
    procedure Fill_Mats;
    procedure Show_Lines(Sub_Id: Int64);
    procedure Load_Edit(Row_: Integer);
    procedure Clear_Edit;
    procedure Sync_Buttons(St: Integer);
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Subs(const Dir_: string);

var
  Sub_Form: TSub_Form;

implementation

{$R *.dfm}

const
  { State names, indexed by the SC_* constants so the list and the database can
    never drift apart by one. }
  SUB_STATES: array[0..3] of string = ('草稿', '已发料', '已收回', '已关闭');

function State_Name(St: Integer): string;
begin
  if (St >= 0) and (St <= High(SUB_STATES)) then
      Result := SUB_STATES[St]
  else
      Result := '未知';
end;

procedure Show_Subs(const Dir_: string);
begin
  if Sub_Form = nil then
      Application.CreateForm(TSub_Form, Sub_Form);
  Sub_Form.Dir_ := Dir_;
  Sub_Form.PopupMode := pmExplicit;
  Sub_Form.PopupParent := Application.MainForm;
  Sub_Form.Show;
  Sub_Form.BringToFront;
  Sub_Form.SetFocus;
end;

procedure TSub_Form.FormCreate(Sender: TObject);
begin
  FId := 0;
  sgOrders.Cells[0, 0] := '外协单号';
  sgOrders.Cells[1, 0] := '厂商';
  sgOrders.Cells[2, 0] := '成品';
  sgOrders.Cells[3, 0] := '数量';
  sgOrders.Cells[4, 0] := '已发';
  sgOrders.Cells[5, 0] := '已收';
  sgOrders.Cells[6, 0] := '加工费';
  sgOrders.Cells[7, 0] := '料本';
  sgOrders.Cells[8, 0] := '状态';
  sgOrders.Cells[9, 0] := '交期';

  sgComp.Cells[0, 0] := '组件物料';
  sgComp.Cells[1, 0] := '数量';
  sgComp.Cells[2, 0] := '单价';
  sgComp.Cells[3, 0] := '金额';

  lblHint.Caption := '用途：把工序外发给供应商。先建草稿（系统按 BOM 冻结用料），' +
    '发料时原料从 RM 出到外协在途 SUB，收回时按用料加加工费算出成品单位成本并入 FG。';
  lblInfo.Caption := '用料成本：（先在左侧选中或新建一张外协单）';
  Fit_Forms_On_Resize(Self);
end;

procedure TSub_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  Refresh_All;
end;

procedure TSub_Form.FormDestroy(Sender: TObject);
begin
  Sub_Form := nil;
end;

procedure TSub_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TSub_Form.Fill_Mats;
var
  B: TBook;
  err: string;
  i: Integer;
  keep: Int64;
begin
  if not Load_Book(FDir, B, err) then
      exit;
  keep := 0;
  if (cbMat.ItemIndex >= 0) and (cbMat.Items.Objects[cbMat.ItemIndex] <> nil) then
      keep := NativeInt(cbMat.Items.Objects[cbMat.ItemIndex]);
  cbMat.Items.BeginUpdate;
  try
    cbMat.Items.Clear;
    { Only a material with a live BOM can be subcontracted: the whole document is
      the frozen component list, so there has to be a list to freeze. }
    for i := 0 to Length(B.Mats) - 1 do
      if Bom_Of(B, B.Mats[i].Id) >= 0 then
          cbMat.Items.AddObject(B.Mats[i].Code + '  ' + B.Mats[i].Name_,
            TObject(NativeInt(B.Mats[i].Id)));
  finally
    cbMat.Items.EndUpdate;
  end;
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

procedure TSub_Form.Refresh_All(Keep_Row: Integer);
var
  B: TBook;
  err: string;
  i, r, mi: Integer;
  s: TSub;
  at_vendor: Double;
begin
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  Fill_Mats;

  sgOrders.RowCount := 2;
  r := 1;
  for i := 0 to Length(B.Subs) - 1 do
    begin
      s := B.Subs[i];
      mi := Find_Mat(B, s.Mat_Id);
      sgOrders.Cells[0, r] := s.No_;
      sgOrders.Cells[1, r] := s.Vendor;
      if mi >= 0 then
          sgOrders.Cells[2, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_
      else
          sgOrders.Cells[2, r] := '（物料已删除）';
      sgOrders.Cells[3, r] := Qty_S(s.Qty);
      sgOrders.Cells[4, r] := Qty_S(s.Sent_Qty);
      sgOrders.Cells[5, r] := Qty_S(s.Recv_Qty);
      sgOrders.Cells[6, r] := Money(s.Fee);
      sgOrders.Cells[7, r] := Money(s.Comp_Cost);
      sgOrders.Cells[8, r] := State_Name(s.St);
      sgOrders.Cells[9, r] := s.Due_Day;
      sgOrders.Objects[0, r] := TObject(NativeInt(s.Id));
      Inc(r);
      sgOrders.RowCount := r + 1;
    end;
  Grid_Rows(sgOrders, r - 1);

  if (Keep_Row >= 1) and (Keep_Row < sgOrders.RowCount) then
      sgOrders.Row := Keep_Row
  else if sgOrders.RowCount > 1 then
      sgOrders.Row := 1;

  if sgOrders.RowCount > 1 then
      Load_Edit(sgOrders.Row)
  else
      Clear_Edit;

  at_vendor := Sub_Value_At_Vendor(B);
  Say(Format('共 %d 张外协单，其中在外协厂未收回的物料成本 %s。',
    [Length(B.Subs), Money(at_vendor)]));
end;

procedure TSub_Form.Show_Lines(Sub_Id: Int64);
var
  B: TBook;
  err: string;
  i, r, mi: Integer;
begin
  sgComp.RowCount := 2;
  sgComp.Cells[0, 1] := '';
  sgComp.Cells[1, 1] := '';
  sgComp.Cells[2, 1] := '';
  sgComp.Cells[3, 1] := '';
  if Sub_Id = 0 then
    begin
      Grid_Rows(sgComp, 0);
      exit;
    end;
  if not Load_Book(FDir, B, err) then
      exit;
  r := 1;
  for i := 0 to Length(B.Sub_Lines) - 1 do
    if B.Sub_Lines[i].Sub_Id = Sub_Id then
      begin
        mi := Find_Mat(B, B.Sub_Lines[i].Mat_Id);
        if mi >= 0 then
            sgComp.Cells[0, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_
        else
            sgComp.Cells[0, r] := '（物料已删除）';
        sgComp.Cells[1, r] := Qty_S(B.Sub_Lines[i].Qty);
        sgComp.Cells[2, r] := Money(B.Sub_Lines[i].Unit_Cost);
        sgComp.Cells[3, r] := Money(B.Sub_Lines[i].Amount);
        Inc(r);
        sgComp.RowCount := r + 1;
      end;
  Grid_Rows(sgComp, r - 1);
end;

procedure TSub_Form.Sync_Buttons(St: Integer);
begin
  { What is legal now is what is enabled. A button that always looks the same and
    then refuses in a dialog teaches nobody the workflow. }
  btnSend.Enabled := (FId <> 0) and (St = SC_DRAFT);
  btnSave.Enabled := (St = SC_DRAFT);
  btnRecv.Enabled := (FId <> 0) and (St = SC_SENT);
  { Closing is legal from any state that is not already closed: a draft is
    cancelled, a sent order is cut short and its leftover material comes back. }
  btnClose.Enabled := (FId <> 0) and (St <> SC_CLOSED);
  edVendor.ReadOnly := (St <> SC_DRAFT);
  edQty.ReadOnly := (St <> SC_DRAFT);
  edFee.ReadOnly := (St <> SC_DRAFT);
  edDue.ReadOnly := (St <> SC_DRAFT);
  edMemo.ReadOnly := (St <> SC_DRAFT);
  { The received quantity is typed only when there is something to receive. }
  edRecv.ReadOnly := (St <> SC_SENT);
end;

procedure TSub_Form.Load_Edit(Row_: Integer);
var
  B: TBook;
  err: string;
  i, si: Integer;
  id: Int64;
  s: TSub;
  unit_c, fee: Double;
begin
  if (Row_ < 1) or (Row_ >= sgOrders.RowCount) then
      exit;
  id := NativeInt(sgOrders.Objects[0, Row_]);
  FId := id;
  if not Load_Book(FDir, B, err) then
      exit;
  si := Find_Sub(B, id);
  if si < 0 then
      exit;
  s := B.Subs[si];
  edVendor.Text := s.Vendor;
  cbMat.ItemIndex := -1;
  for i := 0 to cbMat.Items.Count - 1 do
    if NativeInt(cbMat.Items.Objects[i]) = s.Mat_Id then
      begin
        cbMat.ItemIndex := i;
        Break;
      end;
  edQty.Text := Qty_S(s.Qty);
  edFee.Text := Money(s.Fee);
  edDue.Text := s.Due_Day;
  edMemo.Text := s.Memo;
  edRecv.Text := Qty_S(R2(s.Qty - s.Recv_Qty));

  Show_Lines(id);
  { The two numbers that answer "is this batch worth doing": what the components
    cost, and what one finished piece will therefore cost. }
  if s.Qty > 0 then
    begin
      unit_c := R2((s.Comp_Cost + s.Fee) / s.Qty);
      fee := s.Comp_Cost;
      lblInfo.Caption := Format('用料成本 %s ＋ 加工费 %s ＝ 总成本 %s，单位成本 %s',
        [Money(fee), Money(s.Fee), Money(R2(s.Comp_Cost + s.Fee)), Money(unit_c)]);
    end
  else
      lblInfo.Caption := '用料成本 ' + Money(s.Comp_Cost);
  Sync_Buttons(s.St);
end;

procedure TSub_Form.Clear_Edit;
begin
  FId := 0;
  edVendor.Text := '';
  edQty.Text := '10';
  edFee.Text := '0';
  edDue.Text := Today_S;
  edMemo.Text := '';
  edRecv.Text := '0';
  lblInfo.Caption := '用料成本：（保存草稿后按 BOM 冻结）';
  Show_Lines(0);
  Sync_Buttons(SC_DRAFT);
  btnSend.Enabled := False;
  btnRecv.Enabled := False;
  btnClose.Enabled := False;
  edVendor.SetFocus;
end;

procedure TSub_Form.sgOrdersSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if ARow >= 1 then
      Load_Edit(ARow);
end;

procedure TSub_Form.btnNewClick(Sender: TObject);
begin
  Clear_Edit;
  Say('正在新建外协单草稿：填厂商、选物料与数量、填整单加工费，然后保存草稿。');
end;

procedure TSub_Form.btnSaveClick(Sender: TObject);
var
  s: TSub;
  id: Int64;
  no, err, ok: string;
  r, i: Integer;
begin
  FillChar(s, SizeOf(s), 0);
  s.Id := FId;
  s.Vendor := Trim(edVendor.Text);
  if cbMat.ItemIndex < 0 then
    begin
      Say('先选择要外协加工的物料（只有带 BOM 的物料可以外协）。', True);
      exit;
    end;
  s.Mat_Id := NativeInt(cbMat.Items.Objects[cbMat.ItemIndex]);
  s.Qty := StrToFloatDef(edQty.Text, 0);
  s.Fee := StrToFloatDef(edFee.Text, 0);
  s.Day_ := Today_S;
  s.Due_Day := Trim(edDue.Text);
  s.Memo := Trim(edMemo.Text);
  Busy_Start(Self, '正在保存委外单…');
  try
  if not Sub_Save(FDir, s, id, no, err, ok) then
    begin
      Say(err, True);
      exit;
    end;
  { Find the row the save produced so the user stays on the document he just
    wrote instead of being thrown back to the top of the list. }
  Refresh_All;
  r := -1;
  for i := 1 to sgOrders.RowCount - 1 do
    if NativeInt(sgOrders.Objects[0, i]) = id then
      begin
        r := i;
        Break;
      end;
  if r > 0 then
    begin
      sgOrders.Row := r;
      Load_Edit(r);
    end;
  Say(ok);
  finally
    Busy_Stop;
  end;
end;

procedure TSub_Form.btnSendClick(Sender: TObject);
var
  v: Double;
  err: string;
begin
  if FId = 0 then
    begin
      Say('先选中或保存一张外协单。', True);
      exit;
    end;
  Busy_Start(Self, '正在发出委外物料…');
  try
  if not Sub_Send(FDir, FId, v, err) then
    begin
      Say(err, True);
      Refresh_All(sgOrders.Row);
      exit;
    end;
  Refresh_All(sgOrders.Row);
  Say(Format('已发料，%s 的组件已从仓库转入外协在途，物料成本 %s。', [edVendor.Text, Money(v)]));
  finally
    Busy_Stop;
  end;
end;

procedure TSub_Form.btnRecvClick(Sender: TObject);
var
  qty, unit_c, v: Double;
  err: string;
begin
  if FId = 0 then
    begin
      Say('先选中一张外协单。', True);
      exit;
    end;
  qty := StrToFloatDef(edRecv.Text, 0);
  Busy_Start(Self, '正在收回委外成品…');
  try
  if not Sub_Recv(FDir, FId, qty, unit_c, v, err) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_All(sgOrders.Row);
  Say(Format('已收回 %s，单位成本 %s（含分摊加工费），入库金额 %s。',
    [Qty_S(qty), Money(unit_c), Money(v)]));
  finally
    Busy_Stop;
  end;
end;

procedure TSub_Form.btnCloseClick(Sender: TObject);
var
  err: string;
  ret_v: Double;
begin
  if FId = 0 then
    begin
      Say('先选中一张外协单。', True);
      exit;
    end;
  Busy_Start(Self, '正在结算委外…');
  try
  if not Sub_Close(FDir, FId, ret_v, err) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_All(sgOrders.Row);
  { Closing early is normal at a vendor; what matters is that the unused
    components came back, so the status line says how much did. }
  if ret_v > 0 then
      Say(Format('外协单已关单，未用完的组件按原值退回仓库，金额 %s。', [Money(ret_v)]))
  else
      Say('外协单已关单。');
  finally
    Busy_Stop;
  end;
end;

procedure TSub_Form.btnReloadClick(Sender: TObject);
begin
  Refresh_All(sgOrders.Row);
  Say('已刷新。');
end;

end.

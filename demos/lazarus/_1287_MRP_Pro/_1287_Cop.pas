unit _1287_Cop;

{ 副产物 / 联产品台 - what else an order produces besides its own item.

  A press run yields stamped panels and a heap of off-cuts; a chemical batch
  yields a main grade and a second grade. Both are real stock with a real value,
  and leaving them out of the book overstates the cost of the main product and
  understates inventory.

  The window therefore does three things and nothing else:
    * declares, per order, which material comes out and how much for the whole
      ordered quantity;
    * freezes a valuation on that line (standard cost at the moment of entry), so
      a later price change cannot restate a batch;
    * receives the outstanding quantity into FG, crediting the order's cost pool.

  It deliberately does not post the main product: that stays on the order
  execution screen, which is where the shop floor already works. What this
  window does enforce is the order of events - Mo_Receive refuses to book the
  last of the main quantity while a co-product is still outstanding, which is
  what keeps the cost pool and the stock value agreeing.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL, layout from _1287_Cop.lfm.
  TArray<Int64> became the TId_Array alias exported by _1287_Core. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TCop_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlBody: TPanel;
    lblMoCap: TLabel;
    sgMo: TStringGrid;
    lblCopCap: TLabel;
    sgCop: TStringGrid;
    pnlEdit: TPanel;
    lblMat: TLabel;
    lblQty: TLabel;
    lblMemo: TLabel;
    lblUnitCap: TLabel;
    lblUnitV: TLabel;
    cbMat: TComboBox;
    edQty: TEdit;
    edMemo: TEdit;
    btnNew: TButton;
    btnSave: TButton;
    btnDel: TButton;
    btnRecv: TButton;
    lblNote: TLabel;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure sgMoSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure sgCopSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure cbMatChange(Sender: TObject);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnDelClick(Sender: TObject);
    procedure btnRecvClick(Sender: TObject);
  private
    FDir: string;
    FBook: TBook;
    FMo: Int64;
    FCop: Int64;
    { Parallel to the rows and the combo box items: both show text, and the id has
      to come back out of them without a second query. }
    FMo_Ids: TId_Array;
    FCop_Ids: TId_Array;
    FMat_Ids: TId_Array;
    procedure Refresh_All;
    procedure Refresh_Cop;
    procedure Load_Mats;
    procedure Sync_Editors;
    function Mat_Index_Of(Mat_Id: Int64): Integer;
    function Cop_Index_Of(Cop_Id: Int64): Integer;
  public
    property Dir_: string read FDir write FDir;
  end;

var
  Cop_Form: TCop_Form;

procedure Show_Cops(const Dir_: string);

implementation

{$R *.lfm}

procedure Show_Cops(const Dir_: string);
begin
  if Cop_Form = nil then
      Application.CreateForm(TCop_Form, Cop_Form);
  Cop_Form.Dir_ := Dir_;
  Cop_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Cop_Form.PopupParent := Application.MainForm;
  Cop_Form.Show;
  Cop_Form.BringToFront;
  Cop_Form.SetFocus;
end;

function Mo_St_Cap(St: Integer): string;
begin
  case St of
    MO_RELEASED: Result := '已下达';
    MO_RUNNING: Result := '生产中';
    MO_DONE: Result := '已完工';
    MO_CLOSED: Result := '已关闭';
  else
    Result := '草稿';
  end;
end;

function Cop_St_Cap(Qty, Recv: Double): string;
begin
  if Recv >= Qty - 0.0001 then
      Result := '已入库'
  else if Recv > 0.0001 then
      Result := '部分入库'
  else
      Result := '待入库';
end;

procedure TCop_Form.FormCreate(Sender: TObject);
begin
  sgMo.Cells[0, 0] := '工单';
  sgMo.Cells[1, 0] := '产品';
  sgMo.Cells[2, 0] := '计划';
  sgMo.Cells[3, 0] := '已入库';
  sgMo.Cells[4, 0] := '状态';

  sgCop.Cells[0, 0] := '副产物';
  sgCop.Cells[1, 0] := '产出量';
  sgCop.Cells[2, 0] := '已入库';
  sgCop.Cells[3, 0] := '单价';
  sgCop.Cells[4, 0] := '金额';
  sgCop.Cells[5, 0] := '状态';

  Fit_Grid(sgMo);
  Fit_Grid(sgCop);
  Fit_Forms_On_Resize(Self);
end;

procedure TCop_Form.FormShow(Sender: TObject);
begin
  Refresh_All;
end;

procedure TCop_Form.FormDestroy(Sender: TObject);
begin
  { Nothing to unhook: this window owns no timers and no hook objects. }
end;

function TCop_Form.Mat_Index_Of(Mat_Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(FMat_Ids) do
    if FMat_Ids[i] = Mat_Id then
        exit(i);
end;

function TCop_Form.Cop_Index_Of(Cop_Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to High(FBook.Cops) do
    if FBook.Cops[i].Id = Cop_Id then
        exit(i);
end;

{ Materials in code order, so the list reads like the master file rather than
  like the order the rows happen to sit in the table. The two parallel lists are
  kept in step by one insertion sort; a factory has hundreds of materials, not
  millions, and this runs once per reload. }
procedure TCop_Form.Load_Mats;
var
  i, j: Integer;
  id_tmp: Int64;
  s_tmp: string;
begin
  cbMat.Items.BeginUpdate;
  try
    cbMat.Items.Clear;
    SetLength(FMat_Ids, Length(FBook.Mats));
    for i := 0 to High(FBook.Mats) do
      begin
        FMat_Ids[i] := FBook.Mats[i].Id;
        cbMat.Items.Add(FBook.Mats[i].Code + ' ' + FBook.Mats[i].Name_);
      end;
    for i := 1 to High(FMat_Ids) do
      begin
        id_tmp := FMat_Ids[i];
        s_tmp := cbMat.Items[i];
        j := i - 1;
        while (j >= 0) and (cbMat.Items[j] > s_tmp) do
          begin
            FMat_Ids[j + 1] := FMat_Ids[j];
            cbMat.Items[j + 1] := cbMat.Items[j];
            Dec(j);
          end;
        FMat_Ids[j + 1] := id_tmp;
        cbMat.Items[j + 1] := s_tmp;
      end;
  finally
    cbMat.Items.EndUpdate;
  end;
end;

procedure TCop_Form.Refresh_All;
var
  err, mat_s: string;
  i, wi, n, r: Integer;
  keep: Boolean;
begin
  lblStatus.Caption := '正在读取账套并重算列表…';
  if FDir = '' then
      exit;
  if not Load_Book(FDir, FBook, err) then
    begin
      lblStatus.Caption := '账套读取失败：' + err;
      exit;
    end;
  Load_Mats;

  { Newest first: the batch running now is the one somebody walks up to this
    window for. A closed order has nothing left to receive and is left out. }
  n := 0;
  for i := 0 to High(FBook.Mos) do
    if (FBook.Mos[i].St >= MO_RELEASED) and (FBook.Mos[i].St <> MO_CLOSED) then
        Inc(n);
  if n > 300 then
      n := 300;
  Grid_Rows(sgMo, n);
  SetLength(FMo_Ids, n);
  r := 0;
  for i := High(FBook.Mos) downto 0 do
    if (FBook.Mos[i].St >= MO_RELEASED) and (FBook.Mos[i].St <> MO_CLOSED) and (r < n) then
      begin
        FMo_Ids[r] := FBook.Mos[i].Id;
        mat_s := '';
        wi := Find_Mat(FBook, FBook.Mos[i].Mat_Id);
        if wi >= 0 then
            mat_s := FBook.Mats[wi].Code + ' ' + FBook.Mats[wi].Name_;
        sgMo.Cells[0, r + 1] := FBook.Mos[i].No_;
        sgMo.Cells[1, r + 1] := mat_s;
        sgMo.Cells[2, r + 1] := Qty_S(FBook.Mos[i].Qty);
        sgMo.Cells[3, r + 1] := Qty_S(FBook.Mos[i].Done);
        sgMo.Cells[4, r + 1] := Mo_St_Cap(FBook.Mos[i].St);
        Inc(r);
      end;

  if n > 0 then
    begin
      keep := False;
      for i := 0 to n - 1 do
        if FMo_Ids[i] = FMo then
            keep := True;
      if not keep then
          FMo := FMo_Ids[0];
      for i := 0 to n - 1 do
        if FMo_Ids[i] = FMo then
            sgMo.Row := i + 1;
    end
  else
      FMo := 0;

  Refresh_Cop;
end;

procedure TCop_Form.Refresh_Cop;
var
  i, n, r, mi: Integer;
  mat_s: string;
  amount, qty_left: Double;
begin
  n := 0;
  for i := 0 to High(FBook.Cops) do
    if FBook.Cops[i].Mo_Id = FMo then
        Inc(n);
  Grid_Rows(sgCop, n);
  SetLength(FCop_Ids, n);
  r := 0;
  for i := 0 to High(FBook.Cops) do
    if FBook.Cops[i].Mo_Id = FMo then
      begin
        FCop_Ids[r] := FBook.Cops[i].Id;
        mi := Find_Mat(FBook, FBook.Cops[i].Mat_Id);
        if mi >= 0 then
            mat_s := FBook.Mats[mi].Code + ' ' + FBook.Mats[mi].Name_
        else
            mat_s := '(已删除物料)';
        amount := R2(FBook.Cops[i].Qty * FBook.Cops[i].Unit_Cost);
        sgCop.Cells[0, r + 1] := mat_s;
        sgCop.Cells[1, r + 1] := Qty_S(FBook.Cops[i].Qty);
        sgCop.Cells[2, r + 1] := Qty_S(FBook.Cops[i].Recv);
        sgCop.Cells[3, r + 1] := Money(FBook.Cops[i].Unit_Cost);
        sgCop.Cells[4, r + 1] := Money(amount);
        sgCop.Cells[5, r + 1] := Cop_St_Cap(FBook.Cops[i].Qty, FBook.Cops[i].Recv);
        Inc(r);
      end;

  if n = 0 then
      FCop := 0
  else
    begin
      r := -1;
      for i := 0 to n - 1 do
        if FCop_Ids[i] = FCop then
            r := i;
      if r < 0 then
          FCop := FCop_Ids[0];
      for i := 0 to n - 1 do
        if FCop_Ids[i] = FCop then
            sgCop.Row := i + 1;
    end;

  Sync_Editors;

  qty_left := Cop_Left(FBook, FMo);
  if FMo = 0 then
      lblStatus.Caption := '先选一张工单，再登记这张工单顺带产出的东西。'
  else if qty_left > 0.0001 then
      lblStatus.Caption := Format('工单 %s ｜ 副产物 %d 行 ｜ 还有 %s 待入库',
        [sgMo.Cells[0, sgMo.Row], n, Qty_S(qty_left)])
  else
      lblStatus.Caption := Format('工单 %s ｜ 副产物 %d 行 ｜ 全部已入库',
        [sgMo.Cells[0, sgMo.Row], n]);
end;

procedure TCop_Form.Sync_Editors;
var
  i, mi: Integer;
begin
  i := Cop_Index_Of(FCop);
  if i < 0 then
    begin
      lblUnitV.Caption := '--';
      if cbMat.Items.Count > 0 then
          cbMat.ItemIndex := 0;
      edQty.Text := '';
      edMemo.Text := '';
      exit;
    end;
  mi := Mat_Index_Of(FBook.Cops[i].Mat_Id);
  if mi >= 0 then
      cbMat.ItemIndex := mi;
  edQty.Text := Qty_S(FBook.Cops[i].Qty);
  edMemo.Text := FBook.Cops[i].Memo;
  lblUnitV.Caption := Money(FBook.Cops[i].Unit_Cost) + ' / 件';
end;

procedure TCop_Form.cbMatChange(Sender: TObject);
var
  id: Int64;
begin
  { The valuation is not typed: it is the material's standard cost right now, so
    the label shows what will be frozen if the line is saved. }
  if (cbMat.ItemIndex < 0) or (cbMat.ItemIndex > High(FMat_Ids)) then
    begin
      lblUnitV.Caption := '--';
      exit;
    end;
  id := FMat_Ids[cbMat.ItemIndex];
  lblUnitV.Caption := Money(Mat_Cost(FBook, id)) + ' / 件';
end;

procedure TCop_Form.sgMoSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  CanSelect := True;
  if (ARow >= 1) and (ARow - 1 <= High(FMo_Ids)) then
    begin
      if FMo_Ids[ARow - 1] <> FMo then
        begin
          FMo := FMo_Ids[ARow - 1];
          FCop := 0;
          Refresh_Cop;
        end;
    end;
end;

procedure TCop_Form.sgCopSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  CanSelect := True;
  if (ARow >= 1) and (ARow - 1 <= High(FCop_Ids)) then
    begin
      FCop := FCop_Ids[ARow - 1];
      Sync_Editors;
    end;
end;

procedure TCop_Form.btnNewClick(Sender: TObject);
begin
  FCop := 0;
  Sync_Editors;
  edQty.SetFocus;
end;

procedure TCop_Form.btnSaveClick(Sender: TObject);
var
  err, new_id: string;
  qty: Double;
  mat_id: Int64;
  i: Integer;
begin
  if FMo = 0 then
    begin
      lblStatus.Caption := '先选一张工单。';
      exit;
    end;
  if (cbMat.ItemIndex < 0) or (cbMat.ItemIndex > High(FMat_Ids)) then
    begin
      lblStatus.Caption := '先选一个副产物物料。';
      exit;
    end;
  if not TryStrToFloat(edQty.Text, qty) then
    begin
      { A Chinese user types 1,5 as often as 1.5; both mean the same quantity. }
      if not TryStrToFloat(StringReplace(edQty.Text, ',', '.', [rfReplaceAll]), qty) then
        begin
          lblStatus.Caption := '产出量不是一个数字：' + edQty.Text;
          exit;
        end;
    end;
  mat_id := FMat_Ids[cbMat.ItemIndex];
  if not Cop_Save(FDir, FMo, mat_id, qty, Trim(edMemo.Text), new_id, err) then
    begin
      lblStatus.Caption := '保存失败：' + err;
      exit;
    end;
  FCop := StrToInt64Def(new_id, 0);
  Refresh_All;
  { The reload resets the selection to the same order; point it back at the line
    that was just written so the editor keeps showing what the user typed. }
  for i := 0 to High(FCop_Ids) do
    if FCop_Ids[i] = FCop then
        sgCop.Row := i + 1;
  Sync_Editors;
  lblStatus.Caption := '已保存：' + cbMat.Text + ' × ' + Qty_S(qty) +
    ' ｜ 估值 ' + Money(Mat_Cost(FBook, mat_id)) + ' / 件';
end;

procedure TCop_Form.btnDelClick(Sender: TObject);
var
  err: string;
begin
  if FCop = 0 then
    begin
      lblStatus.Caption := '先选中一行副产物。';
      exit;
    end;
  if not Cop_Del(FDir, FCop, err) then
    begin
      lblStatus.Caption := '删除失败：' + err;
      exit;
    end;
  FCop := 0;
  Refresh_All;
  lblStatus.Caption := '已删除该行。';
end;

procedure TCop_Form.btnRecvClick(Sender: TObject);
var
  err: string;
  q, val: Double;
begin
  if FMo = 0 then
    begin
      lblStatus.Caption := '先选一张工单。';
      exit;
    end;
  if not Cop_Recv(FDir, FMo, q, val, err) then
    begin
      lblStatus.Caption := '入库失败：' + err;
      exit;
    end;
  Refresh_All;
  if q > 0.0001 then
      lblStatus.Caption := Format('副产物入库 %s 件，金额 %s，已从工单成本里扣除。',
        [Qty_S(q), Money(val)])
  else
      lblStatus.Caption := '这张工单没有待入库的副产物。';
end;

end.

unit _1286_Item;

{ 商品档案. The list on the left is the catalogue; the panel on the right is one
  product. Nothing here moves stock, so a mistake in a name or a price is a
  correction, not a reversal.

  Deleting a product is not offered on purpose: a product that has ever been
  bought or sold is part of the history, and removing the row would leave a
  ledger pointing at nothing. Turning it off keeps it out of the entry desks
  while the old documents still read correctly.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. The interface is
  streamed from _1286_Item.lfm; nothing visible is created in code. The busy
  card of the original needed Z.Busy, whose TProc does not compile on FPC, so
  the status line carries the same message instead. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1286_Core, _1286_Ui;

type
  TItem_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblSearch: TLabel;
    edSearch: TEdit;
    btnNew: TButton;
    btnSave: TButton;
    btnToggle: TButton;
    btnClose: TButton;
    pnlEdit: TPanel;
    lblCode: TLabel;
    edCode: TEdit;
    lblName: TLabel;
    edName: TEdit;
    lblSpec: TLabel;
    edSpec: TEdit;
    lblUnit: TLabel;
    edUnit: TEdit;
    lblCate: TLabel;
    edCate: TEdit;
    lblBarcode: TLabel;
    edBarcode: TEdit;
    lblPrice: TLabel;
    edPrice: TEdit;
    lblLow: TLabel;
    edLow: TEdit;
    lblMemo: TLabel;
    edMemo: TEdit;
    lblStatus: TLabel;
    lblStock: TLabel;
    pnlGrid: TPanel;
    sg: TStringGrid;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure FormShow(Sender: TObject);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnToggleClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
    procedure edSearchChange(Sender: TObject);
    procedure sgSelectCell(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
  private
    FDir: string;
    FCur_Id: Int64;
    FIds: array of Int64;
    procedure Refresh_List;
    procedure Clear_Edit;
    procedure Load_To_Edit(Id: Int64);
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Items(const Dir_: string);

implementation

{$R *.lfm}

procedure Show_Items(const Dir_: string);
var
  F: TItem_Form;
begin
  F := TItem_Form.Create(Application);
  F.Dir_ := Dir_;
  { A frame, not a task bar entry: it lives over the main window for as long as
    the user needs it and closes with it. }
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TItem_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TItem_Form.FormCreate(Sender: TObject);
begin
  sg.Cells[0, 0] := '编码';
  sg.Cells[1, 0] := '名称';
  sg.Cells[2, 0] := '规格';
  sg.Cells[3, 0] := '单位';
  sg.Cells[4, 0] := '分类';
  sg.Cells[5, 0] := '售价';
  sg.Cells[6, 0] := '安全库存';
  sg.Cells[7, 0] := '总库存';
  sg.Cells[8, 0] := '状态';
  { Nine columns at the design width; reselect the weights when the frame moves
    so the last one never slides under the edit panel. }
  Fit_Forms_On_Resize(Self);
end;

procedure TItem_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TItem_Form.FormShow(Sender: TObject);
begin
  FCur_Id := 0;
  Clear_Edit;
  Refresh_List;
end;

procedure TItem_Form.Refresh_List;
var
  B: TBook;
  err, key: string;
  i, r: Integer;
begin
  Say('正在读取账套并重算列表…');
  if not Load_Book(FDir, B, err) then
    begin
      Say('打开账套失败：' + err, True);
      exit;
    end;
  key := Trim(edSearch.Text);
  SetLength(FIds, 0);
  r := 1;
  sg.RowCount := 2;
  for i := 0 to Length(B.Items) - 1 do
    begin
      if (key <> '') and (Pos(key, B.Items[i].Code) = 0) and (Pos(key, B.Items[i].Name_) = 0) then
          Continue;
      SetLength(FIds, r);
      FIds[r - 1] := B.Items[i].Id;
      sg.Cells[0, r] := B.Items[i].Code;
      sg.Cells[1, r] := B.Items[i].Name_;
      sg.Cells[2, r] := B.Items[i].Spec;
      sg.Cells[3, r] := B.Items[i].Unit_;
      sg.Cells[4, r] := B.Items[i].Cate;
      sg.Cells[5, r] := Num2(B.Items[i].Sale_Price);
      sg.Cells[6, r] := Qty_S(B.Items[i].Low_Qty);
      sg.Cells[7, r] := Qty_S(Item_Qty(B, B.Items[i].Id));
      if B.Items[i].Enabled <> 0 then
          sg.Cells[8, r] := '在用'
      else
          sg.Cells[8, r] := '停用';
      Inc(r);
      sg.RowCount := r + 1;
    end;
  Say(Format('共 %d 个商品', [Length(FIds)]));
end;

procedure TItem_Form.Clear_Edit;
begin
  FCur_Id := 0;
  edCode.Text := '';
  edName.Text := '';
  edSpec.Text := '';
  edUnit.Text := '个';
  edCate.Text := '';
  edBarcode.Text := '';
  edPrice.Text := '0.00';
  edLow.Text := '0';
  edMemo.Text := '';
  lblStock.Caption := '总库存：0';
  Say('点了「新增」在右边填一个新商品。');
end;

procedure TItem_Form.Load_To_Edit(Id: Int64);
var
  B: TBook;
  err: string;
  i: Integer;
begin
  if not Load_Book(FDir, B, err) then
      exit;
  i := Find_Item(B, Id);
  if i < 0 then
      exit;
  FCur_Id := B.Items[i].Id;
  edCode.Text := B.Items[i].Code;
  edName.Text := B.Items[i].Name_;
  edSpec.Text := B.Items[i].Spec;
  edUnit.Text := B.Items[i].Unit_;
  edCate.Text := B.Items[i].Cate;
  edBarcode.Text := B.Items[i].Barcode;
  edPrice.Text := Num2(B.Items[i].Sale_Price);
  edLow.Text := Qty_S(B.Items[i].Low_Qty);
  edMemo.Text := B.Items[i].Memo;
  lblStock.Caption := '总库存（全部仓库）：' + Qty_S(Item_Qty(B, Id));
  if B.Items[i].Enabled <> 0 then
      Say('正在看 ' + B.Items[i].Name_ + '（在用）')
  else
      Say('正在看 ' + B.Items[i].Name_ + '（停用）');
end;

procedure TItem_Form.sgSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if (ARow >= 1) and (ARow - 1 <= High(FIds)) then
      Load_To_Edit(FIds[ARow - 1]);
end;

procedure TItem_Form.btnNewClick(Sender: TObject);
begin
  Clear_Edit;
  edCode.SetFocus;
end;

procedure TItem_Form.btnSaveClick(Sender: TObject);
var
  It: TItem;
  err, msg: string;
  B: TBook;
  i: Integer;
begin
  It.Id := FCur_Id;
  It.Code := Trim(edCode.Text);
  It.Name_ := Trim(edName.Text);
  It.Spec := Trim(edSpec.Text);
  It.Unit_ := Trim(edUnit.Text);
  It.Cate := Trim(edCate.Text);
  It.Barcode := Trim(edBarcode.Text);
  It.Memo := Trim(edMemo.Text);
  if It.Name_ = '' then
    begin
      Say('商品名称不能为空。', True);
      exit;
    end;
  if not TryStrToFloat(edPrice.Text, It.Sale_Price) then
      It.Sale_Price := 0;
  if not TryStrToFloat(edLow.Text, It.Low_Qty) then
      It.Low_Qty := 0;
  It.Enabled := 1;

  { Saving an existing row keeps its enabled flag, which the toggle button owns;
    an edit must not silently switch a stopped product back on. }
  if FCur_Id > 0 then
    if Load_Book(FDir, B, err) then
      begin
        i := Find_Item(B, FCur_Id);
        if i >= 0 then
            It.Enabled := B.Items[i].Enabled;
      end;

  if not Save_Item(FDir, It, err, msg) then
    begin
      Say('保存失败：' + err, True);
      exit;
    end;
  if FCur_Id = 0 then
    begin
      { A new row takes the id the engine gave it; find it back by code so the
        panel keeps working on the row it just created. }
      if Load_Book(FDir, B, err) then
        for i := 0 to Length(B.Items) - 1 do
          if B.Items[i].Code = It.Code then
              FCur_Id := B.Items[i].Id;
    end;
  Say(msg);
  Refresh_List;
end;

procedure TItem_Form.btnToggleClick(Sender: TObject);
var
  B: TBook;
  err, msg: string;
  i: Integer;
  It: TItem;
begin
  if FCur_Id <= 0 then
    begin
      Say('先在左边选一个商品。', True);
      exit;
    end;
  if not Load_Book(FDir, B, err) then
    begin
      Say('打开账套失败：' + err, True);
      exit;
    end;
  i := Find_Item(B, FCur_Id);
  if i < 0 then
      exit;

  { Enabled is its own call: writing the whole row back just to flip a flag
    would let a stale editor overwrite a name somebody else corrected. }
  It := B.Items[i];
  if It.Enabled <> 0 then
    begin
      if not Set_Item_Enabled(FDir, It.Id, False, err) then
        begin
          Say('停用失败：' + err, True);
          exit;
        end;
      Say('已停用 ' + It.Name_ + '，录入台不再显示它。');
    end
  else
    begin
      if not Set_Item_Enabled(FDir, It.Id, True, err) then
        begin
          Say('启用失败：' + err, True);
          exit;
        end;
      Say('已启用 ' + It.Name_);
    end;
  Refresh_List;
end;

procedure TItem_Form.btnCloseClick(Sender: TObject);
begin
  Close;
end;

procedure TItem_Form.edSearchChange(Sender: TObject);
begin
  Refresh_List;
end;

end.

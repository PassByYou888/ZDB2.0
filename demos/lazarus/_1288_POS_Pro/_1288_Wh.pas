unit _1288_Wh;

{ 仓库档案. Each shelf has a keeper, because "the count is short" is always a
  question about who was responsible for that door.

  A warehouse is never deleted: its stock rows and its ledger rows would be left
  pointing at nothing. It is stopped instead, and a stopped shelf disappears from
  the entry desks while every old document still reads correctly.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout is streamed
  from _1286_Wh.lfm. The original wrapped the reload in a busy card from Z.Busy;
  that unit's TProc does not compile on FPC, so the status line says the same
  thing and the reload stays synchronous - on this data set it is a fraction of
  a second. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1288_Core, _1288_Ui;

type
  TWh_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblNote: TLabel;
    btnNew: TButton;
    btnSave: TButton;
    btnToggle: TButton;
    btnClose: TButton;
    pnlEdit: TPanel;
    lblCode: TLabel;
    edCode: TEdit;
    lblName: TLabel;
    edName: TEdit;
    lblKeeper: TLabel;
    edKeeper: TEdit;
    lblAddr: TLabel;
    edAddr: TEdit;
    lblStatus: TLabel;
    pnlGrid: TPanel;
    sg: TStringGrid;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure FormShow(Sender: TObject);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnToggleClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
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

procedure Show_Whs(const Dir_: string);

implementation

{$R *.lfm}

procedure Show_Whs(const Dir_: string);
var
  F: TWh_Form;
begin
  F := TWh_Form.Create(Application);
  F.Dir_ := Dir_;
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TWh_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TWh_Form.FormCreate(Sender: TObject);
begin
  sg.Cells[0, 0] := '编码';
  sg.Cells[1, 0] := '仓库名称';
  sg.Cells[2, 0] := '保管人';
  sg.Cells[3, 0] := '位置';
  sg.Cells[4, 0] := '在库品种';
  sg.Cells[5, 0] := '库存金额';
  sg.Cells[6, 0] := '状态';
  Fit_Forms_On_Resize(Self);
end;

procedure TWh_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TWh_Form.FormShow(Sender: TObject);
begin
  FCur_Id := 0;
  Clear_Edit;
  Refresh_List;
end;

procedure TWh_Form.Refresh_List;
var
  B: TBook;
  err: string;
  i, r, j, kinds: Integer;
  amount: Double;
begin
  Say('正在读取账套并重算列表…');
  if not Load_Book(FDir, B, err) then
    begin
      Say('打开账套失败：' + err, True);
      exit;
    end;
  SetLength(FIds, 0);
  r := 1;
  sg.RowCount := 2;
  for i := 0 to Length(B.Whs) - 1 do
    begin
      SetLength(FIds, r);
      FIds[r - 1] := B.Whs[i].Id;
      kinds := 0;
      amount := 0;
      for j := 0 to Length(B.Stocks) - 1 do
        if B.Stocks[j].Wh_Id = B.Whs[i].Id then
          begin
            if B.Stocks[j].Qty > 0 then
                Inc(kinds);
            amount := amount + B.Stocks[j].Value;
          end;
      sg.Cells[0, r] := B.Whs[i].Code;
      sg.Cells[1, r] := B.Whs[i].Name_;
      sg.Cells[2, r] := B.Whs[i].Keeper;
      sg.Cells[3, r] := B.Whs[i].Addr;
      sg.Cells[4, r] := IntToStr(kinds);
      sg.Cells[5, r] := Money(amount);
      if B.Whs[i].Enabled <> 0 then
          sg.Cells[6, r] := '在用'
      else
          sg.Cells[6, r] := '停用';
      Inc(r);
      sg.RowCount := r + 1;
    end;
  Say(Format('共 %d 个仓库，全部库存金额 %s 元', [Length(FIds), Money(Book_Value(B))]));
end;

procedure TWh_Form.Clear_Edit;
begin
  FCur_Id := 0;
  edCode.Text := '';
  edName.Text := '';
  edKeeper.Text := '';
  edAddr.Text := '';
  Say('点「新增」在右边填一个仓库。');
end;

procedure TWh_Form.Load_To_Edit(Id: Int64);
var
  B: TBook;
  err: string;
  i: Integer;
begin
  if not Load_Book(FDir, B, err) then
      exit;
  i := Find_Wh(B, Id);
  if i < 0 then
      exit;
  FCur_Id := B.Whs[i].Id;
  edCode.Text := B.Whs[i].Code;
  edName.Text := B.Whs[i].Name_;
  edKeeper.Text := B.Whs[i].Keeper;
  edAddr.Text := B.Whs[i].Addr;
  Say('正在看 ' + B.Whs[i].Name_);
end;

procedure TWh_Form.sgSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if (ARow >= 1) and (ARow - 1 <= High(FIds)) then
      Load_To_Edit(FIds[ARow - 1]);
end;

procedure TWh_Form.btnNewClick(Sender: TObject);
begin
  Clear_Edit;
  edCode.SetFocus;
end;

procedure TWh_Form.btnSaveClick(Sender: TObject);
var
  W: TWh;
  err, msg: string;
  B: TBook;
  i: Integer;
begin
  W.Id := FCur_Id;
  W.Code := Trim(edCode.Text);
  W.Name_ := Trim(edName.Text);
  W.Keeper := Trim(edKeeper.Text);
  W.Addr := Trim(edAddr.Text);
  W.Enabled := 1;
  if W.Name_ = '' then
    begin
      Say('仓库名称不能为空。', True);
      exit;
    end;
  { The enable flag belongs to the toggle button; an edit keeps whatever it was. }
  if FCur_Id > 0 then
    if Load_Book(FDir, B, err) then
      begin
        i := Find_Wh(B, FCur_Id);
        if i >= 0 then
            W.Enabled := B.Whs[i].Enabled;
      end;
  if not Save_Wh(FDir, W, err, msg) then
    begin
      Say('保存失败：' + err, True);
      exit;
    end;
  if FCur_Id = 0 then
    if Load_Book(FDir, B, err) then
      for i := 0 to Length(B.Whs) - 1 do
        if B.Whs[i].Code = W.Code then
            FCur_Id := B.Whs[i].Id;
  Say(msg);
  Refresh_List;
end;

procedure TWh_Form.btnToggleClick(Sender: TObject);
var
  B: TBook;
  err: string;
  i: Integer;
begin
  if FCur_Id <= 0 then
    begin
      Say('先在左边选一个仓库。', True);
      exit;
    end;
  if not Load_Book(FDir, B, err) then
      exit;
  i := Find_Wh(B, FCur_Id);
  if i < 0 then
      exit;
  if B.Whs[i].Enabled <> 0 then
    begin
      if not Set_Wh_Enabled(FDir, B.Whs[i].Id, False, err) then
        begin
          Say('停用失败：' + err, True);
          exit;
        end;
      Say('已停用 ' + B.Whs[i].Name_);
    end
  else
    begin
      if not Set_Wh_Enabled(FDir, B.Whs[i].Id, True, err) then
        begin
          Say('启用失败：' + err, True);
          exit;
        end;
      Say('已启用 ' + B.Whs[i].Name_);
    end;
  Refresh_List;
end;

procedure TWh_Form.btnCloseClick(Sender: TObject);
begin
  Close;
end;

end.

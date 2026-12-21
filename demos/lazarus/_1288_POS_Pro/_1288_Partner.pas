unit _1288_Partner;

{ 往来单位档案. A partner is a supplier, a customer, or a firm that happens to be
  both, which is why the type is a field and not two tables.

  The balance is shown, never typed: it is the sum of what the documents did.
  Typing it would let a clerk "fix" the number without the paper that explains
  it, and the month would close on a figure nobody can trace.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1286_Partner.lfm; the Z.Busy card is replaced by the status line, as in
  the item and warehouse windows. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1288_Core, _1288_Ui;

type
  TPartner_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblNote: TLabel;
    edSearch: TEdit;
    btnNew: TButton;
    btnSave: TButton;
    btnClose: TButton;
    pnlEdit: TPanel;
    lblCode: TLabel;
    edCode: TEdit;
    lblKind: TLabel;
    cbKind: TComboBox;
    lblName: TLabel;
    edName: TEdit;
    lblContact: TLabel;
    edContact: TEdit;
    lblPhone: TLabel;
    edPhone: TEdit;
    lblAddr: TLabel;
    edAddr: TEdit;
    lblBalance: TLabel;
    lblStatus: TLabel;
    pnlGrid: TPanel;
    sg: TStringGrid;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure FormShow(Sender: TObject);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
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

procedure Show_Partners(const Dir_: string);

implementation

{$R *.lfm}

procedure Show_Partners(const Dir_: string);
var
  F: TPartner_Form;
begin
  F := TPartner_Form.Create(Application);
  F.Dir_ := Dir_;
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TPartner_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TPartner_Form.FormCreate(Sender: TObject);
begin
  sg.Cells[0, 0] := '编码';
  sg.Cells[1, 0] := '类型';
  sg.Cells[2, 0] := '名称';
  sg.Cells[3, 0] := '联系人';
  sg.Cells[4, 0] := '电话';
  sg.Cells[5, 0] := '应付';
  sg.Cells[6, 0] := '应收';
  cbKind.Items.Clear;
  cbKind.Items.Add('供应商');
  cbKind.Items.Add('客户');
  cbKind.ItemIndex := 0;
  Fit_Forms_On_Resize(Self);
end;

procedure TPartner_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TPartner_Form.FormShow(Sender: TObject);
begin
  FCur_Id := 0;
  Clear_Edit;
  Refresh_List;
end;

procedure TPartner_Form.Refresh_List;
var
  B: TBook;
  err, key: string;
  i, r: Integer;
  recv, pay: Double;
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
  for i := 0 to Length(B.Partners) - 1 do
    begin
      if (key <> '') and (Pos(key, B.Partners[i].Code) = 0) and
        (Pos(key, B.Partners[i].Name_) = 0) then
          Continue;
      SetLength(FIds, r);
      FIds[r - 1] := B.Partners[i].Id;
      sg.Cells[0, r] := B.Partners[i].Code;
      if B.Partners[i].Kind_ = 'S' then
          sg.Cells[1, r] := '供应商'
      else
          sg.Cells[1, r] := '客户';
      sg.Cells[2, r] := B.Partners[i].Name_;
      sg.Cells[3, r] := B.Partners[i].Contact;
      sg.Cells[4, r] := B.Partners[i].Phone;
      if B.Partners[i].Kind_ = 'S' then
        begin
          sg.Cells[5, r] := Money(B.Partners[i].Balance);
          sg.Cells[6, r] := '';
        end
      else
        begin
          sg.Cells[5, r] := '';
          sg.Cells[6, r] := Money(B.Partners[i].Balance);
        end;
      Inc(r);
      sg.RowCount := r + 1;
    end;
  Partner_Totals(B, recv, pay);
  Say(Format('共 %d 个单位；应收合计 %s 元，应付合计 %s 元',
    [Length(FIds), Money(recv), Money(pay)]));
end;

procedure TPartner_Form.Clear_Edit;
begin
  FCur_Id := 0;
  edCode.Text := '';
  edName.Text := '';
  edContact.Text := '';
  edPhone.Text := '';
  edAddr.Text := '';
  cbKind.ItemIndex := 0;
  lblBalance.Caption := '余额：0.00';
  Say('点「新增」在右边填一个往来单位。');
end;

procedure TPartner_Form.Load_To_Edit(Id: Int64);
var
  B: TBook;
  err: string;
  i: Integer;
begin
  if not Load_Book(FDir, B, err) then
      exit;
  i := Find_Partner(B, Id);
  if i < 0 then
      exit;
  FCur_Id := B.Partners[i].Id;
  edCode.Text := B.Partners[i].Code;
  if B.Partners[i].Kind_ = 'S' then
      cbKind.ItemIndex := 0
  else
      cbKind.ItemIndex := 1;
  edName.Text := B.Partners[i].Name_;
  edContact.Text := B.Partners[i].Contact;
  edPhone.Text := B.Partners[i].Phone;
  edAddr.Text := B.Partners[i].Addr;
  { A negative balance is not a negative debt: 收付款登记 lets a customer pay
    ahead, and the counter then holds their money. Saying "我方应收 -212.30"
    for that reads as a bookkeeping error, so the sign picks the words, the same
    way the settlement window does. }
  if B.Partners[i].Kind_ = 'S' then
    begin
      if B.Partners[i].Balance >= 0 then
          lblBalance.Caption := '我方应付：' + Money(B.Partners[i].Balance)
      else
          lblBalance.Caption := '我方预付：' + Money(-B.Partners[i].Balance);
    end
  else
    begin
      if B.Partners[i].Balance >= 0 then
          lblBalance.Caption := '我方应收：' + Money(B.Partners[i].Balance)
      else
          lblBalance.Caption := '预收（对方先付）：' + Money(-B.Partners[i].Balance);
    end;
  Say('正在看 ' + B.Partners[i].Name_);
end;

procedure TPartner_Form.sgSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if (ARow >= 1) and (ARow - 1 <= High(FIds)) then
      Load_To_Edit(FIds[ARow - 1]);
end;

procedure TPartner_Form.btnNewClick(Sender: TObject);
begin
  Clear_Edit;
  edCode.SetFocus;
end;

procedure TPartner_Form.btnSaveClick(Sender: TObject);
var
  P: TPartner;
  err, msg: string;
  B: TBook;
  i: Integer;
begin
  P.Id := FCur_Id;
  P.Code := Trim(edCode.Text);
  if cbKind.ItemIndex = 1 then
      P.Kind_ := 'C'
  else
      P.Kind_ := 'S';
  P.Name_ := Trim(edName.Text);
  P.Contact := Trim(edContact.Text);
  P.Phone := Trim(edPhone.Text);
  P.Addr := Trim(edAddr.Text);
  P.Balance := 0;
  if P.Name_ = '' then
    begin
      Say('单位名称不能为空。', True);
      exit;
    end;

  { Changing the type of a partner that already carries a balance would move the
    money from the receivable column to the payable one without any document, so
    it is refused while the balance is not zero. }
  if FCur_Id > 0 then
    if Load_Book(FDir, B, err) then
      begin
        i := Find_Partner(B, FCur_Id);
        if i >= 0 then
          begin
            if (B.Partners[i].Kind_ <> P.Kind_) and (Abs(B.Partners[i].Balance) > 0.005) then
              begin
                Say('该单位还有余额 ' + Money(B.Partners[i].Balance) +
                  '，不能改类型；先结清往来。', True);
                exit;
              end;
          end;
      end;

  if not Save_Partner(FDir, P, err, msg) then
    begin
      Say('保存失败：' + err, True);
      exit;
    end;
  if FCur_Id = 0 then
    if Load_Book(FDir, B, err) then
      for i := 0 to Length(B.Partners) - 1 do
        if B.Partners[i].Code = P.Code then
            FCur_Id := B.Partners[i].Id;
  Say(msg);
  Refresh_List;
end;

procedure TPartner_Form.btnCloseClick(Sender: TObject);
begin
  Close;
end;

procedure TPartner_Form.edSearchChange(Sender: TObject);
begin
  Refresh_List;
end;

end.

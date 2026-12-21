unit _1288_Member;

{ 会员. The card, the level, the points and the stored value.

  Points and balance are never typed here for a sale: a sale moves them through
  the till, and a refund moves them back. Only a top-up is entered by hand,
  because only a top-up is money arriving without a basket.

  The level decides a discount that is a price, not a coupon: the till compares
  it with the day's offers and charges the lower, which is why the level is a
  percentage and not a free-text note.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1288_Member.lfm. The Z.Busy gate around the list rebuild is gone (that
  unit's TProc does not compile on FPC); the strip at the bottom names the step.
  System.IOUtils and TEncoding are replaced by Core and Kit helpers, and the
  self test still drives the real window instead of calling the engine directly. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  ZDB2Demo.Kit,
  _1288_Core, _1288_Pos_Core, _1288_Ui;

type
  TMember_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblNote: TLabel;
    edSearch: TEdit;
    btnNew: TButton;
    btnSave: TButton;
    btnExport: TButton;
    btnClose: TButton;
    pnlEdit: TPanel;
    lblCard: TLabel;
    edCard: TEdit;
    lblName: TLabel;
    edName: TEdit;
    lblPhone: TLabel;
    edPhone: TEdit;
    lblLevel: TLabel;
    cbLevel: TComboBox;
    lblDisc: TLabel;
    edDisc: TEdit;
    lblDiscHint: TLabel;
    lblPointsCap: TLabel;
    lblPoints: TLabel;
    lblBalCap: TLabel;
    lblBal: TLabel;
    lblTopup: TLabel;
    edTopup: TEdit;
    btnTopup: TButton;
    lblMemo: TLabel;
    edMemo: TEdit;
    lblStatus: TLabel;
    pnlGrid: TPanel;
    sg: TStringGrid;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnTopupClick(Sender: TObject);
    procedure btnExportClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
    procedure edSearchChange(Sender: TObject);
    procedure sgSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
  private
    FDir: string;
    FCur_Id: Int64;
    FIds: array of Int64;
    procedure Say(const S: string; Warn: Boolean = False);
    procedure Refresh_List;
    procedure Clear_Edit;
    procedure Load_To_Edit(Id: Int64);
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Members(const Dir_: string);

implementation

{$R *.lfm}

procedure Show_Members(const Dir_: string);
var
  F: TMember_Form;
begin
  F := TMember_Form.Create(Application);
  F.Dir_ := Dir_;
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TMember_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TMember_Form.FormCreate(Sender: TObject);
begin
  sg.Cells[0, 0] := '卡号';
  sg.Cells[1, 0] := '姓名';
  sg.Cells[2, 0] := '电话';
  sg.Cells[3, 0] := '等级';
  sg.Cells[4, 0] := '折扣';
  sg.Cells[5, 0] := '积分';
  sg.Cells[6, 0] := '储值';
  cbLevel.Items.Clear;
  cbLevel.Items.Add('普通');
  cbLevel.Items.Add('银卡');
  cbLevel.Items.Add('金卡');
  cbLevel.Items.Add('黑卡');
  cbLevel.ItemIndex := 0;
  Fit_Forms_On_Resize(Self);
end;

procedure TMember_Form.FormShow(Sender: TObject);
begin
  Clear_Edit;
  Refresh_List;
  Say('左边选会员；右边改资料。储值只在这里充值，消费由收银台扣。');
end;

procedure TMember_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TMember_Form.Refresh_List;
var
  R: TRet;
  err, key: string;
  i, rows: Integer;
begin
  if not Load_Retail(FDir, R, err) then
    begin
      Say('会员数据打开失败：' + err, True);
      exit;
    end;
  key := Trim(edSearch.Text);
  SetLength(FIds, 0);
  rows := 0;
  for i := 0 to Length(R.Members) - 1 do
    begin
      if (key <> '') and
         (Pos(key, R.Members[i].Card) = 0) and
         (Pos(key, R.Members[i].Name_) = 0) and
         (Pos(key, R.Members[i].Phone) = 0) then
          Continue;
      SetLength(FIds, rows + 1);
      FIds[rows] := R.Members[i].Id;
      Inc(rows);
    end;
  Grid_Rows(sg, rows);
  for i := 0 to rows - 1 do
    begin
      sg.Cells[0, i + 1] := R.Members[i].Card;
      sg.Cells[1, i + 1] := R.Members[i].Name_;
      sg.Cells[2, i + 1] := R.Members[i].Phone;
      sg.Cells[3, i + 1] := R.Members[i].Level_;
      { The column holds a percentage where 100 means no discount. Printing
        "10.00折" for that row is correct arithmetic and still reads wrong to
        a shopkeeper, so full price is spelled out. }
      if R.Members[i].Disc >= 100 then
          sg.Cells[4, i + 1] := '不打折'
      else
          sg.Cells[4, i + 1] := Num2(R.Members[i].Disc / 10) + '折';
      sg.Cells[5, i + 1] := Num2(R.Members[i].Points);
      sg.Cells[6, i + 1] := Money(R.Members[i].Balance);
    end;
  Say(Format('共 %d 位会员。', [rows]));
end;

procedure TMember_Form.Clear_Edit;
begin
  FCur_Id := 0;
  edCard.Text := '';
  edName.Text := '';
  edPhone.Text := '';
  cbLevel.ItemIndex := 0;
  edDisc.Text := '100';
  edMemo.Text := '';
  lblPoints.Caption := '0';
  lblBal.Caption := '0.00';
  edTopup.Text := '';
  Say('点「新增」再填一张新卡。');
end;

procedure TMember_Form.Load_To_Edit(Id: Int64);
var
  R: TRet;
  err: string;
  i: Integer;
begin
  if not Load_Retail(FDir, R, err) then
      exit;
  i := Find_Member(R, Id);
  if i < 0 then
      exit;
  FCur_Id := R.Members[i].Id;
  edCard.Text := R.Members[i].Card;
  edName.Text := R.Members[i].Name_;
  edPhone.Text := R.Members[i].Phone;
  if cbLevel.Items.IndexOf(R.Members[i].Level_) >= 0 then
      cbLevel.ItemIndex := cbLevel.Items.IndexOf(R.Members[i].Level_)
  else
      cbLevel.ItemIndex := 0;
  edDisc.Text := Num2(R.Members[i].Disc);
  edMemo.Text := R.Members[i].Memo;
  lblPoints.Caption := Num2(R.Members[i].Points);
  lblBal.Caption := Money(R.Members[i].Balance);
  Say('正在看 ' + R.Members[i].Name_ + '（' + R.Members[i].Card + '）');
end;

procedure TMember_Form.sgSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if (ARow >= 1) and (ARow - 1 <= High(FIds)) then
      Load_To_Edit(FIds[ARow - 1]);
end;

procedure TMember_Form.btnNewClick(Sender: TObject);
begin
  Clear_Edit;
  edCard.SetFocus;
end;

procedure TMember_Form.btnSaveClick(Sender: TObject);
var
  M: TMember;
  err: string;
  i: Integer;
  R: TRet;
begin
  M.Id := FCur_Id;
  M.Card := Trim(edCard.Text);
  M.Name_ := Trim(edName.Text);
  M.Phone := Trim(edPhone.Text);
  M.Level_ := cbLevel.Items[cbLevel.ItemIndex];
  M.Disc := StrToFloatDef(Trim(edDisc.Text), 100);
  M.Memo := Trim(edMemo.Text);
  M.Day_ := Today_S;
  M.Enabled := 1;
  M.Points := 0;
  M.Balance := 0;
  if M.Name_ = '' then
    begin
      Say('姓名不能为空。', True);
      exit;
    end;
  if not Member_Save(FDir, M, err) then
    begin
      Say('保存失败：' + err, True);
      exit;
    end;
  FCur_Id := M.Id;
  if Load_Retail(FDir, R, err) then
    begin
      i := Find_Member(R, M.Id);
      if i >= 0 then
        begin
          lblPoints.Caption := Num2(R.Members[i].Points);
          lblBal.Caption := Money(R.Members[i].Balance);
        end;
    end;
  if M.Disc >= 100 then
      Say('会员 ' + M.Name_ + ' 已保存，等级 ' + M.Level_ + '，不打折。')
  else
      Say('会员 ' + M.Name_ + ' 已保存，等级 ' + M.Level_ + '，折扣 ' +
        Num2(M.Disc / 10) + ' 折。');
  Refresh_List;
end;

procedure TMember_Form.btnTopupClick(Sender: TObject);
var
  amt, bal: Double;
  err: string;
begin
  if FCur_Id <= 0 then
    begin
      Say('先在左边选中一张会员卡。', True);
      exit;
    end;
  amt := StrToFloatDef(Trim(edTopup.Text), 0);
  if amt <= 0 then
    begin
      Say('充值金额要大于 0。', True);
      edTopup.SetFocus;
      exit;
    end;
  if not Member_Topup(FDir, FCur_Id, amt, bal, err) then
    begin
      Say('充值失败：' + err, True);
      exit;
    end;
  lblBal.Caption := Money(bal);
  edTopup.Text := '';
  Say('已充值 ' + Money(amt) + '，余额 ' + Money(bal) + '。');
  Refresh_List;
end;

procedure TMember_Form.btnExportClick(Sender: TObject);
var
  R: TRet;
  err: string;
  rows: Integer;
  path_: string;
begin
  if not Load_Retail(FDir, R, err) then
      exit;
  { Named after the exe, like every other product in this port: a bare
    members.csv in a folder with 23 demos collides with the next demo's export. }
  path_ := Demo_File('members', '.csv');
  if not Export_Member_Csv(path_, R, rows, err) then
    begin
      Say('导出失败：' + err, True);
      exit;
    end;
  Say(Format('已导出 %d 位会员到 %s', [rows, path_]));
end;

procedure TMember_Form.btnCloseClick(Sender: TObject);
begin
  Close;
end;

procedure TMember_Form.edSearchChange(Sender: TObject);
begin
  Refresh_List;
end;

end.

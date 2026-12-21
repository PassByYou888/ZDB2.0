unit _1288_Shift;

{ 交班. The drawer, proved against the day.

  A shift is opened with a float and closed by counting the drawer. What it
  should hold is not typed: it is the float plus the cash the tenders say came
  in, minus change given and refunds paid out. The difference is then whatever
  the count disagrees by, and that number is the point of the whole window.

  Only one shift may be open at a time. Two open shifts would mean two people
  paying into the same drawer with no way to say whose count is whose.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1288_Shift.lfm. The Z.Busy gate around the list rebuild is gone (that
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
  TShift_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblFloatCap: TLabel;
    edFloat: TEdit;
    btnOpen: TButton;
    lblCashCap: TLabel;
    edCash: TEdit;
    btnClose: TButton;
    btnRefresh: TButton;
    btnCloseForm: TButton;
    pnlRight: TPanel;
    lblMemoCap: TLabel;
    memo: TMemo;
    pnlGrid: TPanel;
    sg: TStringGrid;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure btnOpenClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnCloseFormClick(Sender: TObject);
    procedure sgSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
  private
    FDir: string;
    FIds: array of Int64;
    procedure Refresh_List;
    procedure Show_Detail(Shift_Id: Int64);
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Shifts(const Dir_: string);

implementation

{$R *.lfm}

procedure Show_Shifts(const Dir_: string);
var
  F: TShift_Form;
begin
  F := TShift_Form.Create(Application);
  F.Dir_ := Dir_;
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TShift_Form.FormCreate(Sender: TObject);
begin
  sg.Cells[0, 0] := '班次号';
  sg.Cells[1, 0] := '日期';
  sg.Cells[2, 0] := '收银员';
  sg.Cells[3, 0] := '开始';
  sg.Cells[4, 0] := '结束';
  sg.Cells[5, 0] := '销售';
  sg.Cells[6, 0] := '单数';
  sg.Cells[7, 0] := '现金';
  sg.Cells[8, 0] := '退款';
  sg.Cells[9, 0] := '长短款';
  sg.Cells[10, 0] := '状态';
  Fit_Forms_On_Resize(Self);
end;

procedure TShift_Form.FormShow(Sender: TObject);
begin
  Refresh_List;
end;

procedure TShift_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TShift_Form.Refresh_List;
var
  R: TRet;
  err: string;
  i: Integer;
  s, c, card, mob, bal, ref_: Double;
  nb: Integer;
begin
  if not Load_Retail(FDir, R, err) then
    begin
      memo.Lines.Add('班次数据打开失败：' + err);
      exit;
    end;
  SetLength(FIds, Length(R.Shifts));
  Grid_Rows(sg, Length(R.Shifts));
  for i := 0 to Length(R.Shifts) - 1 do
    begin
      FIds[i] := R.Shifts[i].Id;
      Shift_Totals(R, R.Shifts[i].Id, s, c, card, mob, bal, ref_, nb);
      sg.Cells[0, i + 1] := R.Shifts[i].No_;
      sg.Cells[1, i + 1] := R.Shifts[i].Day_;
      sg.Cells[2, i + 1] := R.Shifts[i].Op_User;
      sg.Cells[3, i + 1] := R.Shifts[i].Open_Hm;
      sg.Cells[4, i + 1] := R.Shifts[i].Close_Hm;
      sg.Cells[5, i + 1] := Money(s);
      sg.Cells[6, i + 1] := IntToStr(nb);
      sg.Cells[7, i + 1] := Money(c);
      sg.Cells[8, i + 1] := Money(ref_);
      if R.Shifts[i].St = ST_Closed then
          sg.Cells[9, i + 1] := Money(R.Shifts[i].Diff)
      else
          sg.Cells[9, i + 1] := '';
      if R.Shifts[i].St = ST_Open then
          sg.Cells[10, i + 1] := '进行中'
      else
          sg.Cells[10, i + 1] := '已交班';
    end;
  if Length(R.Shifts) > 0 then
      Show_Detail(R.Shifts[High(R.Shifts)].Id)
  else
    begin
      memo.Lines.Clear;
      memo.Lines.Add('还没有班次。');
      memo.Lines.Add('填好备用金点「开班」，收银台才收得了钱。');
    end;
end;

procedure TShift_Form.Show_Detail(Shift_Id: Int64);
var
  R: TRet;
  err: string;
  i: Integer;
  s, c, card, mob, bal, ref_, expect_, diff: Double;
  nb: Integer;
begin
  if not Load_Retail(FDir, R, err) then
      exit;
  i := Find_Shift(R, Shift_Id);
  if i < 0 then
      exit;
  Shift_Totals(R, Shift_Id, s, c, card, mob, bal, ref_, nb);
  memo.Lines.Clear;
  memo.Lines.Add('班次 ' + R.Shifts[i].No_);
  memo.Lines.Add('收银员 ' + R.Shifts[i].Op_User + '   日期 ' + R.Shifts[i].Day_);
  memo.Lines.Add('开始 ' + R.Shifts[i].Open_Hm + '   结束 ' + R.Shifts[i].Close_Hm);
  memo.Lines.Add('------------------------------');
  memo.Lines.Add('销售 ' + Money(s) + '   单数 ' + IntToStr(nb));
  memo.Lines.Add('现金 ' + Money(c));
  memo.Lines.Add('银行卡 ' + Money(card));
  memo.Lines.Add('微信+支付宝 ' + Money(mob));
  memo.Lines.Add('储值扣款 ' + Money(bal));
  memo.Lines.Add('退款 ' + Money(ref_));
  memo.Lines.Add('------------------------------');
  expect_ := R2(R.Shifts[i].Cash_Open + c);
  memo.Lines.Add('备用金 ' + Money(R.Shifts[i].Cash_Open));
  memo.Lines.Add('应有现金 ' + Money(expect_));
  if R.Shifts[i].St = ST_Closed then
    begin
      memo.Lines.Add('点钞 ' + Money(R.Shifts[i].Cash_Close));
      diff := R.Shifts[i].Diff;
      if Abs(diff) < 0.005 then
          memo.Lines.Add('长短款 0.00（账实相符）')
      else if diff > 0 then
          memo.Lines.Add('长短款 +' + Money(diff) + '（长款，钱箱多）')
      else
          memo.Lines.Add('长短款 ' + Money(diff) + '（短款，钱箱少）');
    end
  else
      memo.Lines.Add('还没交班：点钞后点「交班并核对」。');
end;

procedure TShift_Form.sgSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if (ARow >= 1) and (ARow - 1 <= High(FIds)) then
      Show_Detail(FIds[ARow - 1]);
end;

procedure TShift_Form.btnOpenClick(Sender: TObject);
var
  R: TRet;
  err, no: string;
  id: Int64;
  cash: Double;
  open_id: Int64;
begin
  if not Load_Retail(FDir, R, err) then
    begin
      memo.Lines.Add('打不开班次表：' + err);
      exit;
    end;
  if Open_Shift_Of(R, open_id) then
    begin
      memo.Lines.Add('已经有一个班次 ' + R.Shifts[Find_Shift(R, open_id)].No_ +
        ' 在收银，先交班。');
      exit;
    end;
  cash := StrToFloatDef(Trim(edFloat.Text), -1);
  if cash < 0 then
    begin
      memo.Lines.Add('备用金填一个不小于 0 的数。');
      exit;
    end;
  if not Shift_Open(FDir, '收银员', cash, id, no, err) then
    begin
      memo.Lines.Add('开班失败：' + err);
      exit;
    end;
  Refresh_List;
  memo.Lines.Add('已开班 ' + no + '，备用金 ' + Money(cash) + '。');
end;

procedure TShift_Form.btnCloseClick(Sender: TObject);
var
  R: TRet;
  err: string;
  open_id: Int64;
  cash: Double;
  i: Integer;
begin
  if not Load_Retail(FDir, R, err) then
      exit;
  if not Open_Shift_Of(R, open_id) then
    begin
      memo.Lines.Add('当前没有开着的班次，没有可交的。');
      exit;
    end;
  cash := StrToFloatDef(Trim(edCash.Text), -1);
  if cash < 0 then
    begin
      memo.Lines.Add('把点钞后的现金总额填进「点钞」。');
      exit;
    end;
  if not Shift_Close(FDir, open_id, cash, '', err) then
    begin
      memo.Lines.Add('交班失败：' + err);
      exit;
    end;
  Refresh_List;
  i := Find_Shift(R, open_id);
  if i >= 0 then
      memo.Lines.Insert(0, '已交班 ' + R.Shifts[i].No_);
end;

procedure TShift_Form.btnRefreshClick(Sender: TObject);
begin
  Refresh_List;
end;

procedure TShift_Form.btnCloseFormClick(Sender: TObject);
begin
  Close;
end;

end.

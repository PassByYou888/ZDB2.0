unit _1287_Wc;

{ 工作中心档案 - the places where operations run, and what an hour there costs.

  A work center carries two numbers that both matter and are easy to confuse:
  capacity per day (how much of a product the place can push through, used by the
  load report) and the hourly rate (what an hour of it costs, used to turn
  reported minutes into money). A bench with two people has a rate, not a
  capacity, and the form lets either be zero without complaining.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL. Layout is streamed from
  _1287_Wc.lfm; nothing is created in code. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TWc_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblHint: TLabel;
    pnlList: TPanel;
    sgList: TStringGrid;
    pnlEdit: TPanel;
    lblCode: TLabel;
    edCode: TEdit;
    lblName: TLabel;
    edName: TEdit;
    lblDept: TLabel;
    edDept: TEdit;
    lblCap: TLabel;
    edCap: TEdit;
    lblRate: TLabel;
    edRate: TEdit;
    chkEnabled: TCheckBox;
    btnNew: TButton;
    btnSave: TButton;
    btnToggle: TButton;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure sgListSelectCell(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure btnNewClick(Sender: TObject);
    procedure btnSaveClick(Sender: TObject);
    procedure btnToggleClick(Sender: TObject);
  private
    FDir: string;
    FId: Int64;
    procedure Refresh_List(Keep_Row: Integer = -1);
    procedure Load_Edit(Row_: Integer);
    procedure Clear_Edit;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string read FDir write FDir;
  end;

procedure Show_Wcs(const Dir_: string);

var
  Wc_Form: TWc_Form;

implementation

{$R *.lfm}

procedure Show_Wcs(const Dir_: string);
begin
  if Wc_Form = nil then
      Application.CreateForm(TWc_Form, Wc_Form);
  Wc_Form.Dir_ := Dir_;
  Wc_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Wc_Form.PopupParent := Application.MainForm;
  Wc_Form.Show;
  Wc_Form.BringToFront;
  Wc_Form.SetFocus;
end;

procedure TWc_Form.FormCreate(Sender: TObject);
begin
  FId := 0;
  sgList.Cells[0, 0] := '编码';
  sgList.Cells[1, 0] := '名称';
  sgList.Cells[2, 0] := '部门';
  sgList.Cells[3, 0] := '日产能';
  sgList.Cells[4, 0] := '小时费率';
  sgList.Cells[5, 0] := '状态';
  lblHint.Caption := '用途：登记车间的工作中心与费率。点左侧行编辑；' +
    '费率用于把报工工时折算成人工成本，日产能用于产能负荷分析。';
  Fit_Forms_On_Resize(Self);
end;

procedure TWc_Form.FormShow(Sender: TObject);
begin
  Fit_Forms_On_Resize(Self);
  Refresh_List;
end;

procedure TWc_Form.FormDestroy(Sender: TObject);
begin
  Wc_Form := nil;
end;

procedure TWc_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TWc_Form.Refresh_List(Keep_Row: Integer);
var
  B: TBook;
  err: string;
  i, r: Integer;
begin
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err, True);
      exit;
    end;
  sgList.RowCount := 2;
  r := 1;
  for i := 0 to Length(B.Wcs) - 1 do
    begin
      sgList.Cells[0, r] := B.Wcs[i].Code;
      sgList.Cells[1, r] := B.Wcs[i].Name_;
      sgList.Cells[2, r] := B.Wcs[i].Dept;
      sgList.Cells[3, r] := Qty_S(B.Wcs[i].Cap_Day);
      sgList.Cells[4, r] := Money(B.Wcs[i].Rate);
      if B.Wcs[i].Enabled = 1 then
          sgList.Cells[5, r] := '启用'
      else
          sgList.Cells[5, r] := '停用';
      sgList.Objects[0, r] := TObject(NativeInt(B.Wcs[i].Id));
      Inc(r);
      sgList.RowCount := r + 1;
    end;
  Grid_Rows(sgList, r - 1);
  if (Keep_Row >= 1) and (Keep_Row < sgList.RowCount) then
      sgList.Row := Keep_Row
  else if sgList.RowCount > 1 then
      sgList.Row := 1;
  if sgList.RowCount > 1 then
      Load_Edit(sgList.Row);
  Say(Format('共 %d 个工作中心。费率按“元/小时”填写。', [Length(B.Wcs)]));
end;

procedure TWc_Form.Load_Edit(Row_: Integer);
var
  B: TBook;
  err: string;
  wi: Integer;
  id: Int64;
begin
  if (Row_ < 1) or (Row_ >= sgList.RowCount) then
      exit;
  id := NativeInt(sgList.Objects[0, Row_]);
  FId := id;
  if not Load_Book(FDir, B, err) then
      exit;
  wi := Find_Wc(B, id);
  if wi < 0 then
      exit;
  edCode.Text := B.Wcs[wi].Code;
  edName.Text := B.Wcs[wi].Name_;
  edDept.Text := B.Wcs[wi].Dept;
  edCap.Text := Num4(B.Wcs[wi].Cap_Day);
  edRate.Text := Num4(B.Wcs[wi].Rate);
  chkEnabled.Checked := B.Wcs[wi].Enabled = 1;
end;

procedure TWc_Form.Clear_Edit;
begin
  FId := 0;
  edCode.Text := '';
  edName.Text := '';
  edDept.Text := '';
  edCap.Text := '0.0000';
  edRate.Text := '0.0000';
  chkEnabled.Checked := True;
  edCode.SetFocus;
end;

procedure TWc_Form.sgListSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
begin
  if ARow >= 1 then
      Load_Edit(ARow);
end;

procedure TWc_Form.btnNewClick(Sender: TObject);
begin
  Clear_Edit;
  Say('正在新增工作中心：填编码、名称与费率后保存。');
end;

procedure TWc_Form.btnSaveClick(Sender: TObject);
var
  w: TWc;
  err, ok: string;
begin
  w.Id := FId;
  w.Code := Trim(edCode.Text);
  w.Name_ := Trim(edName.Text);
  w.Dept := Trim(edDept.Text);
  w.Cap_Day := StrToFloatDef(edCap.Text, 0);
  w.Rate := StrToFloatDef(edRate.Text, 0);
  if chkEnabled.Checked then
      w.Enabled := 1
  else
      w.Enabled := 0;
  if not Save_Wc(FDir, w, err, ok) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_List(sgList.Row);
  Say(ok);
end;

procedure TWc_Form.btnToggleClick(Sender: TObject);
var
  B: TBook;
  err: string;
  wi: Integer;
  w: TWc;
  ok: string;
begin
  if FId <= 0 then
    begin
      Say('先选中一个工作中心。', True);
      exit;
    end;
  if not Load_Book(FDir, B, err) then
      exit;
  wi := Find_Wc(B, FId);
  if wi < 0 then
      exit;
  w := B.Wcs[wi];
  if w.Enabled = 1 then
      w.Enabled := 0
  else
      w.Enabled := 1;
  if not Save_Wc(FDir, w, err, ok) then
    begin
      Say(err, True);
      exit;
    end;
  Refresh_List(sgList.Row);
  Say('状态已切换。');
end;

end.

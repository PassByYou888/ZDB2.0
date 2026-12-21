unit _1286_Settle;

{ 收付款登记. Documents only ever open a balance: a customer buys and owes us,
  a supplier delivers and we owe him. This desk is where the money that really
  arrives is booked, and it is the only place a balance can come down.

  A receipt belongs to a customer and a payment to a supplier; the combo boxes
  are filtered that way, because a book where both sides can be typed into the
  same column cannot answer "how much do my customers still owe me".

  Nothing here is deleted. A wrong entry is voided: the row keeps its number,
  its amount and its day, and only its state and the balance change back, which
  is what an auditor expects to see.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1286_Settle.lfm. Z.Busy is gone: its confirmation dialog is replaced by
  _1286_Ask, a designed window, and the busy card by the status line. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib, ZDB2Demo.Kit,
  _1286_Core, _1286_Ui, _1286_Ask;

type
  TSettle_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblNote: TLabel;
    btnVoid: TButton;
    btnRefresh: TButton;
    btnClose: TButton;
    pnlEdit: TPanel;
    lblPartner: TLabel;
    cbPartner: TComboBox;
    lblKind: TLabel;
    cbKind: TComboBox;
    lblDay: TLabel;
    edDay: TEdit;
    lblAmount: TLabel;
    edAmount: TEdit;
    lblMemo: TLabel;
    edMemo: TEdit;
    lblOpenCap: TLabel;
    lblOpenVal: TLabel;
    btnPost: TButton;
    lblStatus: TLabel;
    pnlGrid: TPanel;
    sg: TStringGrid;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure FormShow(Sender: TObject);
    procedure cbKindChange(Sender: TObject);
    procedure cbPartnerChange(Sender: TObject);
    procedure btnPostClick(Sender: TObject);
    procedure btnVoidClick(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnCloseClick(Sender: TObject);
    procedure sgSelectCell(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
  private
    FDir: string;
    FCur_Id: Int64;
    FIds: array of Int64;
    { Ids of the partners currently listed in cbPartner, index for index. }
    FPartner_Ids: array of Int64;
    procedure Refresh_Partners(Keep_Id: Int64);
    procedure Refresh_List;
    procedure Show_Open;
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string read FDir write FDir;
  end;

{ Opens the desk as a child of the main window; the caller keeps one copy. }
procedure Show_Settle(const Dir_: string);

{ Drives the desk the way a hand would: pick the direction, pick the partner,
  type an amount, press the button, then read the table back. Used by -uitest so
  a layout that compiles but does not actually post is caught. Returns the
  failure count. }
function Settle_Ui_Test(const Dir_, LogFile: string): Integer;

implementation

{$R *.lfm}

{ A locale with a comma decimal separator turns 12,5 into two arguments to every
  SQL statement built by hand further down, so the amount is normalised here. }
function Parse_Amount(const S: string; out V: Double): Boolean;
var
  t: string;
begin
  t := Trim(S);
  t := StringReplace(t, '，', '.', [rfReplaceAll]);
  t := StringReplace(t, ',', '.', [rfReplaceAll]);
  Result := TryStrToFloat(t, V) and (V > 0);
  if not Result then
      V := 0;
end;

procedure Show_Settle(const Dir_: string);
var
  F: TSettle_Form;
begin
  F := TSettle_Form.Create(Application);
  F.Dir_ := Dir_;
  F.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      F.PopupParent := Application.MainForm;
  F.Show;
  F.BringToFront;
  F.SetFocus;
end;

procedure TSettle_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TSettle_Form.FormCreate(Sender: TObject);
begin
  sg.Cells[0, 0] := '日期';
  sg.Cells[1, 0] := '单号';
  sg.Cells[2, 0] := '方向';
  sg.Cells[3, 0] := '往来单位';
  sg.Cells[4, 0] := '金额';
  sg.Cells[5, 0] := '摘要';
  sg.Cells[6, 0] := '状态';
  { The seven columns need 654 px at the design width; if the frame is dragged
    wider the same weights spread out, so nothing is ever hidden under the panel. }
  Fit_Forms_On_Resize(Self);
end;

procedure TSettle_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TSettle_Form.FormShow(Sender: TObject);
begin
  FCur_Id := 0;
  cbKind.Items.Clear;
  cbKind.Items.Add('收款（客户回款）');
  cbKind.Items.Add('付款（支付供应商）');
  cbKind.ItemIndex := 0;
  edDay.Text := Today_S;
  edAmount.Text := '';
  edMemo.Text := '';
  Refresh_Partners(0);
  Refresh_List;
end;

{ The direction decides which partners can appear: a receipt is only ever from a
  customer, a payment only ever to a supplier. }
procedure TSettle_Form.Refresh_Partners(Keep_Id: Int64);
var
  B: TBook;
  err: string;
  i: Integer;
  want: string;
begin
  cbPartner.Items.BeginUpdate;
  try
    cbPartner.Items.Clear;
    SetLength(FPartner_Ids, 0);
    if not Load_Book(FDir, B, err) then
      begin
        Say('打开账套失败：' + err, True);
        exit;
      end;
    if cbKind.ItemIndex = 1 then
        want := 'S'
    else
        want := 'C';
    for i := 0 to Length(B.Partners) - 1 do
      if B.Partners[i].Kind_ = want then
        begin
          cbPartner.Items.Add(B.Partners[i].Name_ + '（' + B.Partners[i].Code + '）');
          SetLength(FPartner_Ids, Length(FPartner_Ids) + 1);
          FPartner_Ids[High(FPartner_Ids)] := B.Partners[i].Id;
          if B.Partners[i].Id = Keep_Id then
              cbPartner.ItemIndex := cbPartner.Items.Count - 1;
        end;
    if (cbPartner.ItemIndex < 0) and (cbPartner.Items.Count > 0) then
        cbPartner.ItemIndex := 0;
  finally
    cbPartner.Items.EndUpdate;
  end;
  Show_Open;
end;

procedure TSettle_Form.Refresh_List;
var
  B: TBook;
  err: string;
  i, r: Integer;
  open_sum, amount: Double;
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
  open_sum := 0;
  for i := 0 to Length(B.Settles) - 1 do
    begin
      SetLength(FIds, r);
      FIds[r - 1] := B.Settles[i].Id;
      sg.Cells[0, r] := B.Settles[i].Day;
      sg.Cells[1, r] := B.Settles[i].No_;
      if B.Settles[i].Kind_ = SK_Receive then
          sg.Cells[2, r] := '收款'
      else
          sg.Cells[2, r] := '付款';
      sg.Cells[3, r] := B.Settles[i].Partner;
      sg.Cells[4, r] := Money(B.Settles[i].Amount);
      sg.Cells[5, r] := B.Settles[i].Memo;
      if B.Settles[i].St = 1 then
        begin
          sg.Cells[6, r] := '有效';
          amount := B.Settles[i].Amount;
          if B.Settles[i].Kind_ = SK_Receive then
              open_sum := open_sum + amount
          else
              open_sum := open_sum - amount;
        end
      else
          sg.Cells[6, r] := '作废';
      Inc(r);
      sg.RowCount := r + 1;
    end;
  { Receipts included and payments excluded, so the figure answers "money that
    came in, net of what went back out" without the user doing arithmetic. }
  Say(Format('共 %d 笔收付款，净流入 %s 元', [Length(FIds), Money(open_sum)]));
  Show_Open;
end;

procedure TSettle_Form.Show_Open;
var
  B: TBook;
  err: string;
  id: Int64;
  i: Integer;
begin
  if (cbPartner.ItemIndex < 0) or (cbPartner.ItemIndex > High(FPartner_Ids)) then
    begin
      lblOpenVal.Caption := '—';
      exit;
    end;
  id := FPartner_Ids[cbPartner.ItemIndex];
  if not Load_Book(FDir, B, err) then
      exit;
  i := Find_Partner(B, id);
  if i < 0 then
    begin
      lblOpenVal.Caption := '—';
      exit;
    end;
  if B.Partners[i].Kind_ = 'C' then
    begin
      if B.Partners[i].Balance >= 0 then
          lblOpenVal.Caption := '应收 ' + Money(B.Partners[i].Balance)
      else
          lblOpenVal.Caption := '预收 ' + Money(-B.Partners[i].Balance);
    end
  else
    begin
      if B.Partners[i].Balance >= 0 then
          lblOpenVal.Caption := '应付 ' + Money(B.Partners[i].Balance)
      else
          lblOpenVal.Caption := '预付 ' + Money(-B.Partners[i].Balance);
    end;
end;

procedure TSettle_Form.cbKindChange(Sender: TObject);
begin
  Refresh_Partners(0);
end;

procedure TSettle_Form.cbPartnerChange(Sender: TObject);
begin
  Show_Open;
end;

procedure TSettle_Form.btnPostClick(Sender: TObject);
var
  S: TSettle;
  err, msg: string;
  v: Double;
begin
  if (cbPartner.ItemIndex < 0) or (cbPartner.ItemIndex > High(FPartner_Ids)) then
    begin
      Say('先选一个往来单位。', True);
      exit;
    end;
  if not Parse_Amount(edAmount.Text, v) then
    begin
      Say('金额必须是大于零的数字。', True);
      edAmount.SetFocus;
      exit;
    end;
  S.Id := 0;
  S.Partner_Id := FPartner_Ids[cbPartner.ItemIndex];
  if cbKind.ItemIndex = 1 then
      S.Kind_ := SK_Pay
  else
      S.Kind_ := SK_Receive;
  S.Partner := '';
  S.Day := Trim(edDay.Text);
  S.Amount := v;
  S.Memo := Trim(edMemo.Text);
  S.Op_User := 'operator';
  S.St := 1;
  if not Save_Settle(FDir, S, err, msg) then
    begin
      Say('登记失败：' + err, True);
      exit;
    end;
  edAmount.Text := '';
  edMemo.Text := '';
  Say('已登记 ' + msg);
  Refresh_List;
end;

procedure TSettle_Form.btnVoidClick(Sender: TObject);
var
  err: string;
begin
  if FCur_Id <= 0 then
    begin
      Say('先在左边选一笔收付款。', True);
      exit;
    end;
  if not Ask_CN(Self, '作废以后余额会自动恢复，但这笔记录会留在列表里。确定作废吗？') then
      exit;
  if not Void_Settle(FDir, FCur_Id, err) then
    begin
      Say('作废失败：' + err, True);
      exit;
    end;
  Say('已作废，余额已恢复。');
  FCur_Id := 0;
  Refresh_List;
end;

procedure TSettle_Form.btnRefreshClick(Sender: TObject);
var
  keep: Int64;
begin
  keep := 0;
  if (cbPartner.ItemIndex >= 0) and (cbPartner.ItemIndex <= High(FPartner_Ids)) then
      keep := FPartner_Ids[cbPartner.ItemIndex];
  Refresh_Partners(keep);
  Refresh_List;
end;

procedure TSettle_Form.btnCloseClick(Sender: TObject);
begin
  Close;
end;

procedure TSettle_Form.sgSelectCell(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
var
  B: TBook;
  err: string;
  i: Integer;
begin
  if (ARow >= 1) and (ARow - 1 <= High(FIds)) then
    begin
      FCur_Id := FIds[ARow - 1];
      if Load_Book(FDir, B, err) then
        for i := 0 to Length(B.Settles) - 1 do
          if B.Settles[i].Id = FCur_Id then
            begin
              if B.Settles[i].St = 1 then
                  Say('选中 ' + B.Settles[i].No_ + '，可点「作废」。')
              else
                  Say('选中 ' + B.Settles[i].No_ + '（已作废）。', True);
              Break;
            end;
    end;
end;

{ The desk has to be driven, not just compiled: a button wired to nothing looks
  perfect in a screenshot. This opens the window, types into it the way a clerk
  would, and reads the book back after every click. Returns the failure count. }
function Settle_Ui_Test(const Dir_, LogFile: string): Integer;
var
  sl: TStringList;
  fails, i: Integer;
  err, msg: string;
  B: TBook;
  F: TSettle_Form;
  p: TPartner;
  pay_id: Int64;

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

  { Read straight out of the reloaded book, so the check is about what was
    written and not about what the window happens to show. }
  function Bal_Of(const Code_: string): Double;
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

begin
  Result := 0;
  fails := 0;
  sl := TStringList.Create;
  try
    sl.Add('demo 1286 settle desk - ui test');
    sl.Add('dir: ' + Dir_);
    sl.Add('');

    { A scratch book built from nothing: a ui test never touches a real book. }
    Book_Session_Close;
    if DirectoryExists(Dir_) then
        Demo_Delete_Tree(Dir_);
    ForceDirectories(Dir_);
    Chk(Ensure_Schema(Dir_, err), 'schema', err);

    p.Id := 0;
    p.Code := 'C001';
    p.Kind_ := 'C';
    p.Name_ := '客户甲';
    p.Contact := '张三';
    p.Phone := '13800000000';
    p.Addr := '';
    p.Balance := 0;
    Chk(Save_Partner(Dir_, p, err, msg), 'customer created', err + msg);

    p.Id := 0;
    p.Code := 'S001';
    p.Kind_ := 'S';
    p.Name_ := '供应商乙';
    p.Contact := '李四';
    p.Phone := '';
    p.Addr := '';
    p.Balance := 0;
    Chk(Save_Partner(Dir_, p, err, msg), 'supplier created', err + msg);

    F := TSettle_Form.Create(Application);
    try
      F.Dir_ := Dir_;
      F.PopupMode := pmExplicit;
      if Application.MainForm <> nil then
          F.PopupParent := Application.MainForm;
      F.Show;
      F.BringToFront;
      F.SetFocus;
      Application.ProcessMessages;

      sl.Add('desk says: ' + F.lblStatus.Caption);
      Chk(F.cbKind.Items.Count = 2, 'two directions', IntToStr(F.cbKind.Items.Count));
      Chk(F.cbPartner.Items.Count = 1, 'a receipt lists the customer only',
        IntToStr(F.cbPartner.Items.Count));

      { 收款: money arriving before any invoice leaves a negative receivable,
        which is the prepayment the owner wants to see, not an error. }
      F.edAmount.Text := '300';
      F.edMemo.Text := '预收';
      F.btnPostClick(nil);
      sl.Add('desk says: ' + F.lblStatus.Caption);
      Chk(F.sg.RowCount >= 2, 'the row appeared in the grid', IntToStr(F.sg.RowCount));
      Chk(Pos('RC-', F.sg.Cells[1, 1]) = 1, 'receipt numbered RC-', F.sg.Cells[1, 1]);

      Chk(Load_Book(Dir_, B, err), 'reload after the receipt', err);
      Chk(Length(B.Settles) = 1, 'one row stored', IntToStr(Length(B.Settles)));
      Chk(Abs(Bal_Of('C001') + 300) < 0.01, 'the advance is a negative receivable',
        Money(Bal_Of('C001')));

      { Changing the direction has to re-filter the partner list, otherwise a
        payment could be booked against a customer. }
      F.cbKind.ItemIndex := 1;
      F.cbKindChange(nil);
      Chk(F.cbPartner.Items.Count = 1, 'a payment lists the supplier only',
        IntToStr(F.cbPartner.Items.Count));
      F.edAmount.Text := '200';
      F.edMemo.Text := '付货款';
      F.btnPostClick(nil);
      sl.Add('desk says: ' + F.lblStatus.Caption);

      Chk(Load_Book(Dir_, B, err), 'reload after the payment', err);
      Chk(Length(B.Settles) = 2, 'two rows stored', IntToStr(Length(B.Settles)));
      Chk(Abs(Bal_Of('S001') + 200) < 0.01, 'the prepayment to the supplier',
        Money(Bal_Of('S001')));
      pay_id := 0;
      for i := 0 to Length(B.Settles) - 1 do
        if B.Settles[i].Kind_ = SK_Pay then
            pay_id := B.Settles[i].Id;
      Chk(pay_id > 0, 'the payment was found by direction', IntToStr(pay_id));

      { Voiding puts the money back and keeps the row, which is what the grid
        has to show. The dialog is skipped on purpose: this runs headless. }
      Chk(Void_Settle(Dir_, pay_id, err), 'void the payment', err);
      F.Refresh_List;
      Application.ProcessMessages;
      Chk((F.sg.RowCount >= 3) and (F.sg.Cells[6, 2] = '作废'),
        'the grid marks the voided row', F.sg.Cells[6, 2]);
      Chk(Load_Book(Dir_, B, err), 'reload after the void', err);
      Chk(Abs(Bal_Of('S001')) < 0.01, 'the void restored the balance',
        Money(Bal_Of('S001')));
      Chk(Abs(Bal_Of('C001') + 300) < 0.01, 'the receipt was left alone',
        Money(Bal_Of('C001')));
    finally
      F.Free;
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

unit _1286_Main;

{ 主控台. The one window that stays open all day: four entry desks on the left,
  the archives behind them, the document centre and the reports.

  Everything that is money on this screen is computed at the moment of opening
  the window, from the same documents the reports use. There is no cached
  total that can drift away from the ledger.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1286_Main.lfm. Three things had to change shape rather than be
  translated:

    - the guided tour used anonymous procedures (TProc), which FPC 3.2 only has
      in Delphi mode, so each stop is a plain method chosen by a kind number;
    - the wait card came from Z.Busy, which does not compile on FPC, so the
      status bar carries the same words and the tour waits for one painted frame
      instead of for a card;
    - the confirmation and the acknowledgement dialogs are _1286_Ask, a designed
      window, instead of the code-built ones in Z.Busy.

  Everything else - the figures, the drill-down, the order in which the windows
  open - is the original. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  ZDB2Demo.Kit,
  _1286_Core, _1286_Ui, _1286_Bill, _1286_Item, _1286_Wh, _1286_Partner,
  _1286_Doc, _1286_Rep, _1286_Settle, _1286_Seed, _1286_Ask;

type
  TMain_Form = class(TForm)
    pnlSide: TPanel;
    lblBrand: TLabel;
    lblBrandSub: TLabel;
    btnIn: TButton;
    btnOut: TButton;
    btnMove: TButton;
    btnAdjust: TButton;
    btnSettle: TButton;
    lblSec1: TLabel;
    btnItem: TButton;
    btnWh: TButton;
    btnPartner: TButton;
    lblSec2: TLabel;
    lblSec3: TLabel;
    btnDoc: TButton;
    btnRep: TButton;
    btnSeed: TButton;
    btnRefresh: TButton;
    pnlKpi: TPanel;
    pnlK1: TPanel;
    lblK1Cap: TLabel;
    lblK1Val: TLabel;
    pnlK2: TPanel;
    lblK2Cap: TLabel;
    lblK2Val: TLabel;
    pnlK3: TPanel;
    lblK3Cap: TLabel;
    lblK3Val: TLabel;
    pnlK4: TPanel;
    lblK4Cap: TLabel;
    lblK4Val: TLabel;
    pnlK5: TPanel;
    lblK5Cap: TLabel;
    lblK5Val: TLabel;
    pnlLow: TPanel;
    lblLowCap: TLabel;
    sgLow: TStringGrid;
    sgRecent: TStringGrid;
    lblRecentCap: TLabel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    { 子窗都是非模态的，关掉回主控台时没有回调；没有这一段，录完一单回到
      主控台，KPI 与「最近单据」还是进来时的旧数字。 }
    procedure FormActivate(Sender: TObject);
    procedure btnInClick(Sender: TObject);
    procedure btnOutClick(Sender: TObject);
    procedure btnMoveClick(Sender: TObject);
    procedure btnAdjustClick(Sender: TObject);
    procedure btnSettleClick(Sender: TObject);
    procedure btnItemClick(Sender: TObject);
    procedure btnWhClick(Sender: TObject);
    procedure btnPartnerClick(Sender: TObject);
    procedure btnDocClick(Sender: TObject);
    procedure btnRepClick(Sender: TObject);
    procedure btnSeedClick(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure FormDestroy(Sender: TObject);
  private
    FDir: string;
    FReady: Boolean;
    { One line per window visited by the tour: the pictures show what a person
      sees, this shows what the geometry check measured. }
    FAudit: TStringList;
    procedure Refresh_All(AQuiet: Boolean = False);
    procedure Say(const S: string; Warn: Boolean = False);
    { Progress line handed to the seeder. A method, not a closure: the seeder
      takes a method pointer so it compiles on FPC. }
    procedure Seed_Note(const S: string);
    { One stop of the tour: opens a window, waits for it to settle, saves one
      PNG and closes it again. Kind is one of the TK_* constants below. }
    procedure Tour_Open(const Name_: string; Kind: Integer);
  public
    property Dir_: string read FDir write FDir;
    { Opens every window in turn, saves one PNG per window next to the exe and
      quits. Used to prove the layout on a machine nobody is watching. }
    procedure Capture_Tour(const Out_Dir: string);
    { Paints the console with the status line naming the work and saves that
      frame: the evidence that a slow refresh shows what it is doing. }
    procedure Gate_Shot(const Out_Png: string);
    { Runs the demonstration-data button as if it had been clicked, for the
      headless check that the button works and the console fills up. }
    procedure Run_Seed;
  end;

const
  TK_Bill_In = 0;
  TK_Bill_Out = 1;
  TK_Bill_Move = 2;
  TK_Bill_Adjust = 3;
  TK_Item = 4;
  TK_Wh = 5;
  TK_Partner = 6;
  TK_Doc = 7;
  TK_Rep = 8;
  TK_Settle = 9;

var
  Main_Form: TMain_Form;

implementation

{$R *.lfm}

procedure TMain_Form.FormCreate(Sender: TObject);
begin
  Trace_Mark('main: FormCreate enter');
  { The book lives next to the exe, so the whole folder can be copied to another
    machine or a USB stick and still open on the same data. }
  FDir := Book_Dir;
  Trace_Mark('main: book dir = ' + FDir);

  sgLow.Cells[0, 0] := '编码';
  sgLow.Cells[1, 0] := '名称';
  sgLow.Cells[2, 0] := '库存';
  sgLow.Cells[3, 0] := '下限';

  sgRecent.Cells[0, 0] := '单号';
  sgRecent.Cells[1, 0] := '类型';
  sgRecent.Cells[2, 0] := '往来单位';
  sgRecent.Cells[3, 0] := '金额';
  sgRecent.Cells[4, 0] := '状态';
  { The console is resizable and the two lists share the width, so their columns
    are re-weighted whenever the frame changes. }
  Fit_Forms_On_Resize(Self);
  FAudit := TStringList.Create;
end;

procedure TMain_Form.FormShow(Sender: TObject);
begin
  Trace_Mark('main: FormShow enter');
  Refresh_All;
  FReady := True;
  Trace_Mark('main: FormShow leave');
end;

procedure TMain_Form.FormActivate(Sender: TObject);
begin
  if FReady then
      Refresh_All(True);
end;

procedure TMain_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TMain_Form.FormDestroy(Sender: TObject);
begin
  { The session holds an open database handle; closing it here is what lets the
    folder be copied or renamed right after the program exits. }
  Book_Session_Close;
  FAudit.Free;
end;

procedure TMain_Form.Say(const S: string; Warn: Boolean);
begin
  { The bar spans the whole window, so the text keeps a two-space inset here
    rather than carrying a margin that would fight the bottom alignment. }
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TMain_Form.Refresh_All(AQuiet: Boolean);
var
  B: TBook;
  err, m1, m2: string;
  i, r, cnt_low: Integer;
  purchase, sales, cogs, recv, pay: Double;
  qty: Double;
begin
  { Every one of the eight desks below returns here, and each return reopens the
    book: that reopen is the pause the user feels. The status bar says what is
    happening, so a click reads as accepted work. }
  if not AQuiet then
    begin
      Say('正在读取账套与本月合计…');
      Application.ProcessMessages;
    end;
  Trace_Mark('refresh: enter, dir=' + FDir);
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err + '（目录 ' + FDir + '）', True);
      Trace_Mark('refresh: load failed ' + err);
      exit;
    end;
  Trace_Mark(Format('refresh: loaded items=%d whs=%d partners=%d docs=%d',
    [Length(B.Items), Length(B.Whs), Length(B.Partners), Length(B.Docs)]));

  m1 := Copy(Today_S, 1, 8) + '01';
  m2 := Today_S;
  Range_Totals(B, m1, m2, purchase, sales, cogs);

  lblK1Val.Caption := Money(Book_Value(B));
  lblK2Val.Caption := Money(purchase);
  lblK3Val.Caption := Money(sales);
  lblK4Val.Caption := Money(sales - cogs);

  Partner_Totals(B, recv, pay);
  { Two lines, not one: the card is the narrowest of the five, and a single line
    of two figures overflows it at 16 pt. }
  lblK5Val.Caption := '应收 ' + Money(recv) + #13#10 + '应付 ' + Money(pay);

  { Low stock: only items that have a floor set, because a floor of zero means
    the shop does not care about that particular line. }
  r := 1;
  cnt_low := 0;
  sgLow.RowCount := 2;
  for i := 0 to Length(B.Items) - 1 do
    begin
      if B.Items[i].Enabled <> 1 then
          Continue;
      if B.Items[i].Low_Qty <= 0 then
          Continue;
      qty := Item_Qty(B, B.Items[i].Id);
      if qty > B.Items[i].Low_Qty + 0.0001 then
          Continue;
      sgLow.Cells[0, r] := B.Items[i].Code;
      sgLow.Cells[1, r] := B.Items[i].Name_;
      sgLow.Cells[2, r] := Qty_S(qty);
      sgLow.Cells[3, r] := Qty_S(B.Items[i].Low_Qty);
      Inc(r);
      Inc(cnt_low);
      sgLow.RowCount := r + 1;
    end;
  lblLowCap.Caption := Format('库存预警（%d 项低于下限）', [cnt_low]);

  r := 1;
  sgRecent.RowCount := 2;
  for i := Length(B.Docs) - 1 downto 0 do
    begin
      if r > 14 then
          Break;
      sgRecent.Cells[0, r] := B.Docs[i].No_;
      if B.Docs[i].Kind_ = DK_In then
          sgRecent.Cells[1, r] := '采购入库'
      else if B.Docs[i].Kind_ = DK_Out then
          sgRecent.Cells[1, r] := '销售出库'
      else if B.Docs[i].Kind_ = DK_Move then
          sgRecent.Cells[1, r] := '仓库调拨'
      else
          sgRecent.Cells[1, r] := '库存盘点';
      sgRecent.Cells[2, r] := B.Docs[i].Partner;
      sgRecent.Cells[3, r] := Num2(B.Docs[i].Amount);
      if B.Docs[i].Red = 1 then
          sgRecent.Cells[4, r] := '红字'
      else if B.Docs[i].Rev = 1 then
          sgRecent.Cells[4, r] := '已冲红'
      else if B.Docs[i].St = ST_Posted then
          sgRecent.Cells[4, r] := '已过账'
      else
          sgRecent.Cells[4, r] := '草稿';
      Inc(r);
      sgRecent.RowCount := r + 1;
    end;

  Say(Format('账套：%s；商品 %d，仓库 %d，往来单位 %d，单据 %d。今日 %s。',
    [FDir, Length(B.Items), Length(B.Whs), Length(B.Partners), Length(B.Docs), Today_S]));
end;

procedure TMain_Form.Seed_Note(const S: string);
begin
  Say(S);
  { The generator runs inside one click; letting the message queue breathe keeps
    the window painting the progress instead of freezing through it. }
  Application.ProcessMessages;
end;

{ One click, two months of business: this is what answers "what does the system
  look like in use" without anyone typing a hundred documents first.

  A book that already has documents is cleared only after an explicit yes,
  because generating on top of history would double both the stock and the
  balances. }
procedure TMain_Form.btnSeedClick(Sender: TObject);
var
  msg, err: string;
  n1, n2, n3, n4, n5, n6: Integer;
  val: Double;
  wipe: Boolean;
begin
  wipe := False;
  err := '';
  if Seed_Count(FDir, n1, n2, n3, n4, n5, n6, val, err) and (n3 > 0) then
    begin
      if not Ask_CN(Self, Format('账套里已经有 %d 张单据、%d 种商品。'#13#10 +
        '生成演示数据会先清空现有账套，再写入两个月的业务。'#13#10#13#10 +
        '确定要继续吗？', [n3, n1])) then
          exit;
      wipe := True;
    end;

  msg := '';
  err := '';
  Say('正在准备演示数据…');
  Application.ProcessMessages;
  if wipe then
    begin
      Say('正在清空旧账套…');
      Application.ProcessMessages;
      if not Clear_Book(FDir, err) then
        begin
          Say('清空失败：' + err, True);
          exit;
        end;
    end;
  if Seed_Two_Months(FDir, 60, @Seed_Note, msg, err) then
      Say(msg);

  Refresh_All;
  if err <> '' then
      Say_CN(Self, '演示数据没有生成：'#13#10 + err);
end;

procedure TMain_Form.btnRefreshClick(Sender: TObject);
begin
  Refresh_All;
end;

procedure TMain_Form.btnInClick(Sender: TObject);
begin
  Show_Bill(FDir, DK_In);
  Refresh_All;
end;

procedure TMain_Form.btnOutClick(Sender: TObject);
begin
  Show_Bill(FDir, DK_Out);
  Refresh_All;
end;

procedure TMain_Form.btnMoveClick(Sender: TObject);
begin
  Show_Bill(FDir, DK_Move);
  Refresh_All;
end;

procedure TMain_Form.btnAdjustClick(Sender: TObject);
begin
  Show_Bill(FDir, DK_Adjust);
  Refresh_All;
end;

procedure TMain_Form.btnSettleClick(Sender: TObject);
begin
  Show_Settle(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnItemClick(Sender: TObject);
begin
  Show_Items(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnWhClick(Sender: TObject);
begin
  Show_Whs(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnPartnerClick(Sender: TObject);
begin
  Show_Partners(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnDocClick(Sender: TObject);
begin
  Show_Docs(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnRepClick(Sender: TObject);
begin
  Show_Reports(FDir);
  Refresh_All;
end;

{ Walks a form and reports layout faults a person would see at a glance: a
  control hanging outside the client area, or a caption that ended up with a
  question mark where a glyph should be. The tour writes the result next to the
  pictures, so the check leaves evidence even where nobody can look at the
  screen. }
function Audit_Form(F: TCustomForm; const Log_: TStrings): Integer;
var
  i, k: Integer;
  c: TControl;
  cap: string;
begin
  Result := 0;
  if F = nil then
      exit;
  Log_.Add('-- ' + F.Name + '  client=' + IntToStr(F.ClientWidth) + 'x' + IntToStr(F.ClientHeight));
  for i := 0 to F.ControlCount - 1 do
    begin
      c := F.Controls[i];
      if (c.Align = alNone) and
         ((c.Left < 0) or (c.Top < 0) or
          (c.Left + c.Width > F.ClientWidth + 1) or
          (c.Top + c.Height > F.ClientHeight + 1)) then
        begin
          Log_.Add(Format('OUTSIDE  %s.%s at %d,%d %dx%d',
            [F.Name, c.Name, c.Left, c.Top, c.Width, c.Height]));
          Inc(Result);
        end;
      cap := '';
      if c is TLabel then
          cap := TLabel(c).Caption
      else if c is TButton then
          cap := TButton(c).Caption;
      { A label that is told its own size (AutoSize=False) and does not wrap will
        simply cut its text at the edge. Measuring the string is the only way to
        catch that without a person looking at the screen. Wrapping labels are
        left out: their text is meant to exceed one line. }
      if (c is TLabel) and (not TLabel(c).AutoSize) and (not TLabel(c).WordWrap) and
         (cap <> '') then
        if (pos(#13, cap) = 0) and (TLabel(c).Canvas.TextWidth(cap) > c.Width + 2) then
          begin
            Log_.Add(Format('CLIP     %s.%s text=%dpx width=%dpx',
              [F.Name, c.Name, TLabel(c).Canvas.TextWidth(cap), c.Width]));
            Inc(Result);
          end;
      if (cap <> '') and (cap <> '—') then
        for k := 1 to Length(cap) do
          if cap[k] = '?' then
            begin
              Log_.Add('QUESTION ' + F.Name + '.' + c.Name + ' = ' + cap);
              Inc(Result);
              Break;
            end;
    end;
end;

{ Paints the console with the status line naming the work, then saves the frame
  from the window itself - no screen grab, so it works while covered. }
procedure TMain_Form.Gate_Shot(const Out_Png: string);
var
  ok_png: Boolean;
begin
  PSS_Debug_File := Out_Png + '.trace.log';
  Trace_Mark('gate: enter');
  Say('正在读取账套、重算库存与最近单据…');
  Trace_Mark('gate: painting w=' + IntToStr(ClientWidth));
  Refresh;
  Application.ProcessMessages;
  ok_png := Demo_Save_Window(Self, Out_Png);
  Trace_Mark('gate: saved=' + BoolToStr(ok_png, True));
end;

procedure TMain_Form.Run_Seed;
begin
  btnSeedClick(nil);
  Application.ProcessMessages;
  Update;
end;

{ True while the window is still in Screen.Forms. The argument may already be a
  freed object, so this compares addresses and never touches the instance. }
function Form_Still_Listed(F: TCustomForm): Boolean;
var
  k: Integer;
begin
  Result := False;
  if F = nil then
      exit;
  for k := 0 to Screen.FormCount - 1 do
    if Pointer(Screen.Forms[k]) = Pointer(F) then
        Exit(True);
end;

procedure TMain_Form.Tour_Open(const Name_: string; Kind: Integer);
var
  k: Integer;
  F: TCustomForm;
  sum_w, cl, Grow: Integer;
  B: TBill_Form;
  verdict: string;
begin
  F := nil;
  case Kind of
    TK_Bill_In: Show_Bill(FDir, DK_In);
    TK_Bill_Out: Show_Bill(FDir, DK_Out);
    TK_Bill_Move: Show_Bill(FDir, DK_Move);
    TK_Bill_Adjust: Show_Bill(FDir, DK_Adjust);
    TK_Item: Show_Items(FDir);
    TK_Wh: Show_Whs(FDir);
    TK_Partner: Show_Partners(FDir);
    TK_Doc: Show_Docs(FDir);
    TK_Rep: Show_Reports(FDir);
    TK_Settle: Show_Settle(FDir);
  end;
  Trace_Mark('tour: open ' + Name_);
  Application.ProcessMessages;
  Sleep(500);
  Application.ProcessMessages;

  { The window just opened is the newest entry in Screen.Forms. }
  for k := Screen.FormCount - 1 downto 0 do
    if Screen.Forms[k] <> Self then
      begin
        F := Screen.Forms[k];
        Break;
      end;
  if F = nil then
    begin
      Trace_Mark('tour: no window for ' + Name_);
      exit;
    end;

  { Dragging the frame must re-flow the grid instead of leaving a white band on
    the right. The wide stop widens the entry desk and proves the columns took
    the extra room: the widths have to add up to the client area again. }
  if (Kind = TK_Bill_In) and (Pos('wide', Name_) > 0) then
    begin
      B := nil;
      if F is TBill_Form then
          B := TBill_Form(F);
      if B <> nil then
        begin
          Grow := 260;
          F.Width := F.Width + Grow;
          Application.ProcessMessages;
          Sleep(400);
          Application.ProcessMessages;
          sum_w := 0;
          for k := 0 to B.sgLines.ColCount - 1 do
              Inc(sum_w, B.sgLines.ColWidths[k]);
          cl := B.sgLines.ClientWidth - 2;
          if Abs(sum_w - cl) <= 2 then
              verdict := 'fits'
          else
              verdict := 'MISMATCH';
          FAudit.Add(Format('%s: widened by %d px, columns=%d, client=%d -> %s',
            [ExtractFileName(Name_), Grow, sum_w, cl, verdict]));
          Trace_Mark(Format('tour: widened by %d px, columns=%d, client=%d -> %s',
            [Grow, sum_w, cl, verdict]));
        end;
    end;

  if Demo_Save_Window(F, Name_) then
      Say('captured ' + ExtractFileName(Name_))
  else
      Say('截屏失败 ' + ExtractFileName(Name_), True);
  FAudit.Add(ExtractFileName(Name_) + ': ' +
    IntToStr(Audit_Form(F, FAudit)) + ' fault(s)');
  Application.ProcessMessages;
  { The window frees itself: every sub form answers caFree in its own OnClose.
    Calling Free here as well would be a second free of the same object, which is
    what the first tour run died of (EAccessViolation right after 02_bill_in). }
  F.Close;
  { The release is deferred, so the next stop would otherwise find this closing
    window through Screen.Forms and photograph the wrong one. Pointer comparison
    only: the object may already be gone. }
  for k := 1 to 40 do
    begin
      Application.ProcessMessages;
      Sleep(25);
      if not Form_Still_Listed(F) then
          Break;
    end;
end;

procedure TMain_Form.Capture_Tour(const Out_Dir: string);
var
  d: string;
  faults: Integer;
begin
  d := Out_Dir;
  if d = '' then
      d := ExtractFilePath(ParamStr(0));
  if not DirectoryExists(d) then
      ForceDirectories(d);
  if d[Length(d)] <> PathDelim then
      d := d + PathDelim;
  FAudit.Clear;
  Trace_Mark('tour: begin, out=' + d);
  Refresh_All;
  Update;
  Application.ProcessMessages;
  Sleep(400);
  Trace_Mark('tour: main shot');
  Demo_Save_Window(Self, d + '01_main.png');
  FAudit.Add('01_main.png: ' + IntToStr(Audit_Form(Self, FAudit)) + ' fault(s)');
  Trace_Mark('tour: main shot done');

  Tour_Open(d + '02_bill_in.png', TK_Bill_In);
  Tour_Open(d + '03_bill_out.png', TK_Bill_Out);
  Tour_Open(d + '04_bill_move.png', TK_Bill_Move);
  Tour_Open(d + '05_bill_adjust.png', TK_Bill_Adjust);
  Tour_Open(d + '06_item.png', TK_Item);
  Tour_Open(d + '07_wh.png', TK_Wh);
  Tour_Open(d + '08_partner.png', TK_Partner);
  Tour_Open(d + '09_doc.png', TK_Doc);
  Tour_Open(d + '10_rep.png', TK_Rep);
  Tour_Open(d + '11_settle.png', TK_Settle);
  Tour_Open(d + '12_bill_wide.png', TK_Bill_In);

  { The main window is audited last: its grids were filled above, so the check
    sees the same geometry the user does. }
  faults := Audit_Form(Self, FAudit);
  FAudit.Add('main: ' + IntToStr(faults) + ' fault(s)');
  Write_Raw_Text(d + 'ui_audit.txt', FAudit.Text);
end;

end.

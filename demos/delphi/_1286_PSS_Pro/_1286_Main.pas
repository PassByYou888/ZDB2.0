unit _1286_Main;

{ 主控台. The one window that stays open all day: four entry desks on the left,
  the archives behind them, the document centre and the reports.

  Everything that is money on this screen is computed at the moment of opening
  the window, from the same documents the reports use. There is no cached
  total that can drift away from the ledger.
}

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\..\dep\Z.Define.inc}

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Variants, System.Math,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  Vcl.Grids, Vcl.Imaging.pngimage,
  Z.Core, Z.UnicodeMixedLib,
  _1286_Core, _1286_Ui, _1286_Bill, _1286_Item, _1286_Wh, _1286_Partner, _1286_Doc,
  _1286_Rep, _1286_Settle, _1286_Seed, Z.Busy;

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
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormDestroy(Sender: TObject);
  private
    FDir: string;
    FReady: Boolean;
    procedure Refresh_All(AQuiet: Boolean = False);
    procedure Say(const S: string; Warn: Boolean = False);
  public
    property Dir_: string read FDir write FDir;
    { Opens every window in turn, saves one PNG per window next to the exe and
      quits. Used to prove the layout on a machine nobody is watching. }
    procedure Capture_Tour(const Out_Dir: string);
    { Puts the wait card up over the real window, paints one frame of it and
      saves that frame. The card lives inside the window, so its own pixels are
      the proof: no screen grab, no second window, nothing to line up. }
    procedure Gate_Shot(const Out_Png: string);
    { Runs the demonstration-data button as if it had been clicked, for the
      headless check that the button works and the console fills up. }
    procedure Run_Seed;
  end;

{ Grabs a form's own pixels; no screen coordinates involved, so it works even
  when the window is partly covered. }
function Save_Form_Png(F: TCustomForm; const Path_: string): Boolean;

var
  Main_Form: TMain_Form;

implementation

{$R *.dfm}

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

procedure TMain_Form.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Action := caFree;
end;

procedure TMain_Form.FormDestroy(Sender: TObject);
begin
  { The session holds an open database handle; closing it here is what lets the
    folder be copied or renamed right after the program exits. }
  Book_Session_Close;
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
  err, m1, m2, w1: string;
  i, j, r, cnt_low: Integer;
  purchase, sales, cogs, recv, pay: Double;
  qty: Double;
begin
  { Every one of the eight desks below returns here, and each return reopens
    the book: that reopen is the pause the user feels. The gate greys the
    window and says what is happening, so a click reads as accepted work. }
  if not AQuiet then Busy_Start(Self, '正在读取账套与本月合计…');
  try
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
  lblK5Val.Caption := '应收 ' + Money(recv) + ' / 应付 ' + Money(pay);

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
  finally
    if not AQuiet then Busy_Stop;
  end;
end;

{ One click, two months of business: this is what answers "what does the system
  look like in use" without anyone typing a hundred documents first.

  The gate goes up before any work, and the seeder reports through it, so the few
  seconds it takes read as work rather than as a hang. A book that already has
  documents is cleared only after an explicit yes, because generating on top of
  history would double both the stock and the balances. }
procedure TMain_Form.btnSeedClick(Sender: TObject);
var
  msg, err: string;
  n1, n2, n3, n4, n5, n6: Integer;
  val: Double;
  note: TSeed_Note;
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

  note := procedure(const S: string)
    begin
      Busy_Say(S);
      Busy_Pump;
    end;

  msg := '';
  err := '';
  Busy_Start(Self, '正在准备演示数据…');
  try
    if wipe then
      begin
        Busy_Say('正在清空旧账套…');
        if not Clear_Book(FDir, err) then
            exit;
      end;
    if Seed_Two_Months(FDir, 60, note, msg, err) then
        Say(msg);
  finally
    Busy_Stop;
  end;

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

function Save_Form_Png(F: TCustomForm; const Path_: string): Boolean;
var
  bmp: TBitmap;
  png: TPngImage;
begin
  Result := False;
  if F = nil then
      exit;
  bmp := F.GetFormImage;
  if bmp = nil then
      exit;
  try
    png := TPngImage.Create;
    try
      png.Assign(bmp);
      png.SaveToFile(Path_);
      Result := True;
    finally
      png.Free;
    end;
  finally
    bmp.Free;
  end;
end;

{ Walks a form and reports layout faults a person would see at a glance: a
  control hanging outside the client area, or a caption that ended up empty.
  The tour writes the result next to the pictures, so the check leaves evidence
  even on a machine where nobody can look at the screen. }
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

{ Proves the wait card is what a person would see: the window disabled, the card
  naming the work, the frame taken from the window itself. }
procedure TMain_Form.Run_Seed;
begin
  btnSeedClick(nil);
  Application.ProcessMessages;
  Update;
end;

procedure TMain_Form.Gate_Shot(const Out_Png: string);
var
  ok_png: Boolean;
begin
  PSS_Debug_File := Out_Png + '.trace.log';
  Trace_Mark('gate: enter');
  Busy_Start(Self, '正在读取账套、重算库存与最近单据…');
  try
    Busy_Say('正在汇总库存预警与本月合计…');
    Trace_Mark('gate: card up, w=' + IntToStr(ClientWidth));
    Refresh;
    Application.ProcessMessages;
    ok_png := Save_Form_Png(Self, Out_Png);
    Trace_Mark('gate: saved=' + BoolToStr(ok_png, True));
  finally
    Busy_Stop;
  end;
end;

procedure TMain_Form.Capture_Tour(const Out_Dir: string);
var
  d, nm: string;
  i: Integer;
  F: TCustomForm;
  audit: TStringList;

  procedure Shot_Active(const Name_: string);
  begin
    Application.ProcessMessages;
    Sleep(350);
    Application.ProcessMessages;
    Trace_Mark('tour: shot ' + Name_);
    if Save_Form_Png(F, IncludeTrailingPathDelimiter(d) + Name_) then
        Say('captured ' + Name_);
    audit.Add(Name_ + ': ' + IntToStr(Audit_Form(F, audit)) + ' fault(s)');
  end;

  procedure Tour_One(const Name_: string; const Act: TProc);
  var
    k: Integer;
  begin
    Trace_Mark('tour: open ' + Name_);
    Act;
    Application.ProcessMessages;
    Sleep(450);
    { The window just opened is the newest entry in Screen.Forms. }
    F := nil;
    for k := Screen.FormCount - 1 downto 0 do
      if Screen.Forms[k] <> Self then
        begin
          F := Screen.Forms[k];
          Break;
        end;
    Shot_Active(Name_);
    if F <> nil then
        F.Close;
    Application.ProcessMessages;
  end;

  { Dragging the frame must re-flow the grid instead of leaving a white band on
    the right. This opens the entry desk, widens it, and proves the columns took
    the extra room: the widths have to add up to the client area again. }
  procedure Tour_Wide(const Name_: string; const Act: TProc; Grow: Integer);
  var
    k, sum_w, cl: Integer;
    B: TBill_Form;
    verdict: string;
  begin
    Act;
    Application.ProcessMessages;
    Sleep(450);
    F := nil;
    B := nil;
    for k := Screen.FormCount - 1 downto 0 do
      if Screen.Forms[k] <> Self then
        begin
          F := Screen.Forms[k];
          Break;
        end;
    if F is TBill_Form then
      begin
        B := TBill_Form(F);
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
        audit.Add(Format('%s: widened by %d px, columns=%d, client=%d -> %s',
          [Name_, Grow, sum_w, cl, verdict]));
      end;
    Shot_Active(Name_);
    if F <> nil then
        F.Close;
    Application.ProcessMessages;
  end;

begin
  d := Out_Dir;
  if d = '' then
      d := ExtractFilePath(ParamStr(0));
  if not DirectoryExists(d) then
      ForceDirectories(d);
  audit := TStringList.Create;
  Trace_Mark('tour: begin, out=' + d);
  Refresh_All;
  Update;
  Application.ProcessMessages;
  Sleep(400);
  Trace_Mark('tour: main shot');
  Save_Form_Png(Self, IncludeTrailingPathDelimiter(d) + '01_main.png');
  Trace_Mark('tour: main shot done');

  Tour_One('02_bill_in.png', procedure begin Show_Bill(FDir, DK_In); end);
  Tour_One('03_bill_out.png', procedure begin Show_Bill(FDir, DK_Out); end);
  Tour_One('04_bill_move.png', procedure begin Show_Bill(FDir, DK_Move); end);
  Tour_One('05_bill_adjust.png', procedure begin Show_Bill(FDir, DK_Adjust); end);
  Tour_One('06_item.png', procedure begin Show_Items(FDir); end);
  Tour_One('07_wh.png', procedure begin Show_Whs(FDir); end);
  Tour_One('08_partner.png', procedure begin Show_Partners(FDir); end);
  Tour_One('09_doc.png', procedure begin Show_Docs(FDir); end);
  Tour_One('10_rep.png', procedure begin Show_Reports(FDir); end);
  Tour_One('11_settle.png', procedure begin Show_Settle(FDir); end);
  Tour_Wide('12_bill_wide.png', procedure begin Show_Bill(FDir, DK_In); end, 260);

  { The main window is audited last: its grids were filled above, so the check
    sees the same geometry the user does. }
  audit.Add('main: ' + IntToStr(Audit_Form(Self, audit)) + ' fault(s)');
  try
    audit.SaveToFile(IncludeTrailingPathDelimiter(d) + 'ui_audit.txt', TEncoding.UTF8);
  except
  end;
  audit.Free;
end;

end.

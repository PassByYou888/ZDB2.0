unit _1288_Main;

{ 超市工作台. The one window that stays open all day.

  Left is the shop: the till, the shelf, the card, the offer, the shift. Right is
  what happened: today's money, today's bills, the average basket, what the stock
  is worth, and which shelf positions are under their floor.

  Every number here is computed at the moment the window opens, from the same
  documents and tenders the till wrote. There is no cached total that can drift
  away from the ledger.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. Layout streams
  from _1288_Main.lfm. The Z.Busy card is gone (that unit's TProc does not
  compile on FPC): the status strip names the same work. TPngImage and
  GetFormImage became the Kit's window grabber, and the tour stops are a case
  over TK_* constants instead of anonymous methods, which FPC 3.2 rejects. }

{$mode objfpc}{$H+}

interface

uses
  Windows, SysUtils, Classes, Variants, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  ZDB2Demo.Kit,
  _1288_Core, _1288_Pos_Core, _1288_Ui, _1288_Ask,
  _1288_Pos, _1288_Shelf, _1288_Member, _1288_Promo, _1288_Shift,
  _1288_Bill, _1288_Item, _1288_Wh, _1288_Partner, _1288_Doc, _1288_Rep,
  _1288_Settle, _1288_Seed;

type
  TMain_Form = class(TForm)
    pnlSide: TPanel;
    lblBrand: TLabel;
    lblBrandSub: TLabel;
    lblSec1: TLabel;
    btnPos: TButton;
    btnShelf: TButton;
    btnMember: TButton;
    btnPromo: TButton;
    btnShift: TButton;
    lblSec2: TLabel;
    btnItem: TButton;
    btnWh: TButton;
    btnPartner: TButton;
    lblSec3: TLabel;
    btnIn: TButton;
    btnOut: TButton;
    btnMove: TButton;
    btnAdjust: TButton;
    lblSec4: TLabel;
    btnDoc: TButton;
    btnRep: TButton;
    btnSettle: TButton;
    btnRefresh: TButton;
    btnSeed: TButton;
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
    pnlWork: TPanel;
    pnlBottom: TPanel;
    pnlLow: TPanel;
    lblLowCap: TLabel;
    sgLow: TStringGrid;
    sgRecent: TStringGrid;
    lblRecentCap: TLabel;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    { 子窗（收银台、采购入库…）是非模态的，关掉回到工作台时没有任何回调。
      没有这一段，收银员结完一单回到工作台，KPI 和「最近单据」还是旧数字。 }
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure FormDestroy(Sender: TObject);
    procedure btnPosClick(Sender: TObject);
    procedure btnShelfClick(Sender: TObject);
    procedure btnMemberClick(Sender: TObject);
    procedure btnPromoClick(Sender: TObject);
    procedure btnShiftClick(Sender: TObject);
    procedure btnItemClick(Sender: TObject);
    procedure btnWhClick(Sender: TObject);
    procedure btnPartnerClick(Sender: TObject);
    procedure btnInClick(Sender: TObject);
    procedure btnOutClick(Sender: TObject);
    procedure btnMoveClick(Sender: TObject);
    procedure btnAdjustClick(Sender: TObject);
    procedure btnDocClick(Sender: TObject);
    procedure btnRepClick(Sender: TObject);
    procedure btnSettleClick(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnSeedClick(Sender: TObject);
  private
    FDir: string;
    FReady: Boolean;
    { One line per window the tour visits: the pictures show what a person
      sees, this list shows what the geometry check measured. }
    FAudit: TStringList;
    procedure Refresh_All(AQuiet: Boolean = False);
    procedure Say(const S: string; Warn: Boolean = False);
    { One stop of the tour: opens a window, waits for it to settle, saves one
      PNG and closes it again. Kind is one of the TK_* constants below. }
    procedure Tour_Open(const Out_Png: string; Kind: Integer);
  public
    property Dir_: string read FDir write FDir;
    { Opens every window in turn, saves one PNG per window next to the exe and
      quits. Used to prove the layout on a machine nobody is watching. }
    procedure Capture_Tour(const Out_Dir: string);
    { Wipes the book and writes two months of shop traffic, then refreshes. }
    procedure Run_Seed;
    { One frame of the wait strip over the real window, taken by the window. }
    procedure Gate_Shot(const Out_Png: string);
  end;

const
  TK_Pos = 0;
  TK_Shelf = 1;
  TK_Member = 2;
  TK_Promo = 3;
  TK_Shift = 4;
  TK_Bill_In = 5;
  TK_Bill_Out = 6;
  TK_Item = 7;
  TK_Wh = 8;
  TK_Partner = 9;
  TK_Doc = 10;
  TK_Rep = 11;
  TK_Cash = 12;
  TK_Settle = 13;

var
  Main_Form: TMain_Form;

implementation

{$R *.lfm}

procedure TMain_Form.FormCreate(Sender: TObject);
var
  B: TBook;
  W: TWh;
  err, msg: string;
begin
  Trace_Mark('main: FormCreate enter');
  { The book lives next to the exe, so the whole folder can be copied to another
    machine or a USB stick and still open on the same data. }
  FDir := Book_Dir;
  Trace_Mark('main: book dir = ' + FDir);

  { A first start on a clean folder is normal: the tables are made here, so the
    windows that follow never have to guess whether the book exists. }
  if not Ensure_Schema(FDir, err) then
      Say('账套初始化失败：' + err, True)
  else
    begin
      Trace_Mark('main: schema ready');
      { Stock has to live somewhere before the first delivery can be booked, so
        an empty book gets one shop-floor warehouse named for the store. }
      if Load_Book(FDir, B, err) and (Shop_Wh(B) = 0) then
        begin
          FillChar(W, SizeOf(W), 0);
          W.Code := CS_Shop_Code;
          W.Name_ := '门店';
          W.Keeper := '店长';
          W.Addr := '店内';
          W.Enabled := 1;
          Save_Wh(FDir, W, err, msg);
          Trace_Mark('main: seed warehouse ' + msg);
        end;
    end;

  sgLow.Cells[0, 0] := '货架';
  sgLow.Cells[1, 0] := '商品';
  sgLow.Cells[2, 0] := '现存';
  sgLow.Cells[3, 0] := '下限';
  sgLow.Cells[4, 0] := '建议补';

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

procedure TMain_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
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
  R: TRet;
  err, m1, wh_name, shelf_code, item_name: string;
  i, j, row_cnt, cnt_low, bills, si, ii, slot_i: Integer;
  sales, refund, inv, avg, have, suggest: Double;
  wh: Int64;
  seen: TStringList;
begin
  { The status bar says what is happening, so a click reads as accepted work
    while the book is being reopened. }
  if not AQuiet then
    begin
      Say('正在读取账套、货位与今日收款…');
      Application.ProcessMessages;
    end;
  Trace_Mark('refresh: enter, dir=' + FDir);
  if not Load_Book(FDir, B, err) then
    begin
      Say('账套打开失败：' + err + '（目录 ' + FDir + '）', True);
      Trace_Mark('refresh: load failed ' + err);
      exit;
    end;
  Load_Retail(FDir, R, err);
  Trace_Mark(Format('refresh: items=%d docs=%d slots=%d',
    [Length(B.Items), Length(B.Docs), Length(R.Slots)]));

  { Today's money comes from the tenders, not from a document total: a bill paid
    half in stored value is still money, and a refund is money going back out. }
  sales := 0;
  refund := 0;
  bills := 0;
  seen := TStringList.Create;
  try
    seen.Sorted := True;
    seen.Duplicates := dupIgnore;
    for i := 0 to Length(R.Pays) - 1 do
      if R.Pays[i].Day_ = Today_S then
        begin
          if R.Pays[i].Amount < 0 then
              refund := refund + (-R.Pays[i].Amount)
          else
            begin
              sales := sales + R.Pays[i].Amount - R.Pays[i].Change;
              seen.Add(IntToStr(R.Pays[i].Doc_Id));
            end;
        end;
    bills := seen.Count;
  finally
    seen.Free;
  end;
  inv := Book_Value(B);
  avg := 0;
  if bills > 0 then
      avg := R2(sales / bills);

  lblK1Val.Caption := Money(R2(sales - refund));
  lblK2Val.Caption := IntToStr(bills) + ' 单';
  lblK3Val.Caption := Money(avg);
  lblK4Val.Caption := Money(inv);

  { A slot is short when the shop floor is under its floor. The suggestion is
    what it takes to reach the ceiling, which is what the buyer writes down. }
  wh := Shop_Wh(B);
  wh_name := '';
  for i := 0 to Length(B.Whs) - 1 do
    if B.Whs[i].Id = wh then
        wh_name := B.Whs[i].Name_;
  row_cnt := 0;
  { VCL grew a grid when a cell past the last row was written; LCL raises
    instead, so the room is made first and trimmed to the real count below. }
  if sgLow.RowCount < Length(R.Slots) + 1 then
      sgLow.RowCount := Length(R.Slots) + 1;
  suggest := 0;
  for i := 0 to Length(R.Slots) - 1 do
    begin
      have := 0;
      if wh > 0 then
          have := Qty_On(B, R.Slots[i].Item_Id, wh);
      if have + 0.0001 >= R.Slots[i].Min_Qty then
          Continue;
      slot_i := i;
      si := Find_Shelf(R, R.Slots[slot_i].Shelf_Id);
      ii := Find_Item(B, R.Slots[slot_i].Item_Id);
      if si < 0 then
          shelf_code := '?'
      else
          shelf_code := R.Shelves[si].Code;
      if ii >= 0 then
          item_name := B.Items[ii].Name_
      else
          item_name := '（已删）';
      Inc(row_cnt);
      have := R2(have);
      suggest := suggest + R2(R.Slots[slot_i].Max_Qty - have);
      sgLow.Cells[0, row_cnt] := shelf_code;
      sgLow.Cells[1, row_cnt] := item_name;
      sgLow.Cells[2, row_cnt] := Qty_S(have);
      sgLow.Cells[3, row_cnt] := Qty_S(R.Slots[slot_i].Min_Qty);
      sgLow.Cells[4, row_cnt] := Qty_S(R2(R.Slots[slot_i].Max_Qty - have));
    end;
  Grid_Rows(sgLow, row_cnt);
  lblLowCap.Caption := Format('补货清单（%d 个货位低于下限，建议补 %s 件）', [row_cnt, Qty_S(suggest)]);
  lblK5Val.Caption := IntToStr(row_cnt) + ' 个货位';

  { The last documents, newest first, so a rejected or reversed bill is visible
    without opening the document centre. }
  row_cnt := 0;
  { Same here: 14 documents plus the header row. }
  if sgRecent.RowCount < 15 then
      sgRecent.RowCount := 15;
  for i := Length(B.Docs) - 1 downto 0 do
    begin
      if row_cnt >= 14 then
          Break;
      Inc(row_cnt);
      sgRecent.Cells[0, row_cnt] := B.Docs[i].No_;
      if B.Docs[i].Kind_ = DK_In then
          sgRecent.Cells[1, row_cnt] := '采购入库'
      else if B.Docs[i].Kind_ = DK_Out then
          sgRecent.Cells[1, row_cnt] := '销售出库'
      else if B.Docs[i].Kind_ = DK_Move then
          sgRecent.Cells[1, row_cnt] := '仓库调拨'
      else
          sgRecent.Cells[1, row_cnt] := '库存盘点';
      sgRecent.Cells[2, row_cnt] := B.Docs[i].Partner;
      sgRecent.Cells[3, row_cnt] := Num2(B.Docs[i].Amount);
      if B.Docs[i].Red = 1 then
          sgRecent.Cells[4, row_cnt] := '红字'
      else if B.Docs[i].Rev = 1 then
          sgRecent.Cells[4, row_cnt] := '已冲红'
      else if B.Docs[i].St = ST_Posted then
          sgRecent.Cells[4, row_cnt] := '已过账'
      else
          sgRecent.Cells[4, row_cnt] := '草稿';
    end;
  Grid_Rows(sgRecent, row_cnt);

  Say(Format('门店：%s ｜ 商品 %d，货位 %d，单据 %d ｜ 今日销售 %s，%d 单。',
    [wh_name, Length(B.Items), Length(R.Slots), Length(B.Docs),
     Money(R2(sales - refund)), bills]));
end;

procedure TMain_Form.btnRefreshClick(Sender: TObject);
begin
  Refresh_All;
end;

{ 演示数据交给子进程：【先退出本窗口，再由 -reseed 进程清空并写入两个月流水，
  最后把窗口重新拉起来】。原因是引擎把目录的写者握在进程里到进程结束（Close
  也不还），而种子代码走 DataSet 层要独占同一目录，同进程内两者必然打架。 }
function Spawn_Reseed(const Dir_: string; out Msg_: string): Boolean;
var
  si: TStartupInfo;
  pi: TProcessInformation;
  cmd: string;
begin
  Result := False;
  Msg_ := '';
  FillChar(si, SizeOf(si), 0);
  si.cb := SizeOf(si);
  cmd := '"' + ParamStr(0) + '" -reseed "' + Dir_ + '" ' + IntToStr(GetCurrentProcessId());
  if not CreateProcess(nil, PChar(cmd), nil, nil, False, 0, nil, nil, si, pi) then
    begin
      Msg_ := Format('无法启动演示数据进程（错误 %d）', [GetLastError]);
      exit;
    end;
  CloseHandle(pi.hThread);
  CloseHandle(pi.hProcess);
  Result := True;
end;

{ Two months of shop traffic in one click: products, members, offers, shelves,
  a shift a day, four bills a day with their tenders, plus the deliveries and the
  shelf top-ups that make the refill list and the ledger believable. }
procedure TMain_Form.btnSeedClick(Sender: TObject);
var
  err: string;
begin
  if not Ask_CN(Self, '生成演示数据会先清空现有账套，再写入两个月的营业流水。'#13#10#13#10 +
    '清空后原有单据无法恢复。确定要继续吗？') then
      exit;
  if not Spawn_Reseed(FDir, err) then
    begin
      Say('演示数据生成失败：' + err, True);
      Say_CN(Self, '演示数据没有生成：'#13#10 + err);
      exit;
    end;
  Say('正在生成两个月的营业流水：窗口会短暂关闭，完成后自动重新打开。');
  Update;
  Book_Session_Close;
  Halt(0);
end;

procedure TMain_Form.Run_Seed;
var
  err: string;
begin
  if not Spawn_Reseed(FDir, err) then
      Say('演示数据生成失败：' + err, True);
  Book_Session_Close;
  Halt(0);
end;

procedure TMain_Form.btnPosClick(Sender: TObject);
begin
  Show_Pos(FDir);
end;

procedure TMain_Form.btnShelfClick(Sender: TObject);
begin
  Show_Shelf(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnMemberClick(Sender: TObject);
begin
  Show_Members(FDir);
end;

procedure TMain_Form.btnPromoClick(Sender: TObject);
begin
  Show_Promos(FDir);
end;

procedure TMain_Form.btnShiftClick(Sender: TObject);
begin
  Show_Shifts(FDir);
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

procedure TMain_Form.btnDocClick(Sender: TObject);
begin
  Show_Docs(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnRepClick(Sender: TObject);
begin
  Show_Reports(FDir);
end;

procedure TMain_Form.btnSettleClick(Sender: TObject);
begin
  Show_Settle(FDir);
  Refresh_All;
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

{ True while the window is still in Screen.Forms. The argument may already be a
  freed object, so this compares addresses and never touches the instance. }
function Form_Still_Listed(F: TCustomForm): Boolean;
var
  k: Integer;
begin
  Result := False;
  for k := 0 to Screen.FormCount - 1 do
    if Screen.Forms[k] = F then
      begin
        Result := True;
        Break;
      end;
end;

procedure TMain_Form.Gate_Shot(const Out_Png: string);
var
  ok_png: Boolean;
begin
  Say('正在读取账套、货位与今日收款…');
  Refresh;
  Application.ProcessMessages;
  ok_png := Demo_Save_Window(Self, Out_Png);
  Trace_Mark('gate: saved=' + BoolToStr(ok_png, True));
end;

procedure TMain_Form.Tour_Open(const Out_Png: string; Kind: Integer);
var
  k: Integer;
  F: TCustomForm;
  G: TRep_Form;
  tries: Integer;
begin
  F := nil;
  case Kind of
    TK_Pos: Show_Pos(FDir);
    TK_Shelf: Show_Shelf(FDir);
    TK_Member: Show_Members(FDir);
    TK_Promo: Show_Promos(FDir);
    TK_Shift: Show_Shifts(FDir);
    TK_Bill_In: Show_Bill(FDir, DK_In);
    TK_Bill_Out: Show_Bill(FDir, DK_Out);
    TK_Item: Show_Items(FDir);
    TK_Wh: Show_Whs(FDir);
    TK_Partner: Show_Partners(FDir);
    TK_Doc: Show_Docs(FDir);
    TK_Rep: Show_Reports(FDir);
    TK_Settle: Show_Settle(FDir);
    TK_Cash:
      begin
        { The money page of the report, opened on its own tab: the audit has to
          see the page an owner reads at closing time, not only the stock page. }
        G := TRep_Form.Create(Application);
        G.Dir_ := FDir;
        G.PopupMode := pmExplicit;
        if Application.MainForm <> nil then
            G.PopupParent := Application.MainForm;
        G.Show;
        G.BringToFront;
        G.SetFocus;
        G.pc.ActivePageIndex := 3;
        F := G;
      end;
  end;
  Trace_Mark('tour: open ' + ExtractFileName(Out_Png));
  Application.ProcessMessages;
  Sleep(450);
  Application.ProcessMessages;

  { The window just opened is the newest entry in Screen.Forms. }
  if F = nil then
    for k := Screen.FormCount - 1 downto 0 do
      if Screen.Forms[k] <> Self then
        begin
          F := Screen.Forms[k];
          Break;
        end;
  if F = nil then
    begin
      Trace_Mark('tour: no window for ' + ExtractFileName(Out_Png));
      exit;
    end;

  if Demo_Save_Window(F, Out_Png) then
      Say('captured ' + ExtractFileName(Out_Png))
  else
      Say('截屏失败 ' + ExtractFileName(Out_Png), True);
  FAudit.Add(ExtractFileName(Out_Png) + ': ' +
    IntToStr(Audit_Form(F, FAudit)) + ' fault(s)');
  Application.ProcessMessages;
  { The window frees itself: every sub form answers caFree in its own OnClose.
    Calling Free here as well would be a second free of the same object. }
  F.Close;
  { The release is deferred, so the next stop would otherwise find this closing
    window through Screen.Forms and photograph the wrong one. }
  for tries := 1 to 40 do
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
begin
  d := Out_Dir;
  if d = '' then
      d := ExtractFilePath(ParamStr(0));
  if not DirectoryExists(d) then
      ForceDirectories(d);
  if d[Length(d)] <> PathDelim then
      d := d + PathDelim;
  FAudit := TStringList.Create;
  try
    Trace_Mark('tour: begin, out=' + d);
    Refresh_All;
    Update;
    Application.ProcessMessages;
    Sleep(400);
    Trace_Mark('tour: main shot');
    Demo_Save_Window(Self, d + '01_main.png');
    FAudit.Add('01_main.png: ' + IntToStr(Audit_Form(Self, FAudit)) + ' fault(s)');
    Trace_Mark('tour: main shot done');

    Tour_Open(d + '02_pos.png', TK_Pos);
    Tour_Open(d + '03_shelf.png', TK_Shelf);
    Tour_Open(d + '04_member.png', TK_Member);
    Tour_Open(d + '05_promo.png', TK_Promo);
    Tour_Open(d + '06_shift.png', TK_Shift);
    Tour_Open(d + '07_bill_in.png', TK_Bill_In);
    Tour_Open(d + '08_bill_out.png', TK_Bill_Out);
    Tour_Open(d + '09_item.png', TK_Item);
    Tour_Open(d + '10_wh.png', TK_Wh);
    Tour_Open(d + '11_partner.png', TK_Partner);
    Tour_Open(d + '12_doc.png', TK_Doc);
    Tour_Open(d + '13_rep.png', TK_Rep);
    Tour_Open(d + '15_cash.png', TK_Cash);
    Tour_Open(d + '14_settle.png', TK_Settle);

    { The main window is audited last: its grids were filled above, so the check
      sees the same geometry the user does. }
    FAudit.Add('main: ' + IntToStr(Audit_Form(Self, FAudit)) + ' fault(s)');
    Demo_Write_Utf8_Text(d + 'ui_audit.txt', FAudit.Text);
  finally
    FAudit.Free;
    FAudit := nil;
  end;
end;
end.

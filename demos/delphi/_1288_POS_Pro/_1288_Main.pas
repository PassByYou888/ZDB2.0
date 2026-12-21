unit _1288_Main;

{ 超市工作台. The one window that stays open all day.

  Left is the shop: the till, the shelf, the card, the offer, the shift. Right is
  what happened: today's money, today's bills, the average basket, what the stock
  is worth, and which shelf positions are under their floor.

  Every number here is computed at the moment the window opens, from the same
  documents and tenders the till wrote. There is no cached total that can drift
  away from the ledger.
}

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\..\dep\Z.Define.inc}

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Variants, System.Math,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  Vcl.Grids, Vcl.Imaging.pngimage,
  Z.Core, Z.UnicodeMixedLib,
  _1288_Core, _1288_Pos_Core, _1288_Ui, Z.Busy,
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
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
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
    procedure Refresh_All(AQuiet: Boolean = False);
    procedure Say(const S: string; Warn: Boolean = False);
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

{ Grabs a form's own pixels; no screen coordinates involved, so it works even
  when the window is partly covered. }
function Save_Form_Png(F: TCustomForm; const Path_: string): Boolean;

var
  Main_Form: TMain_Form;

implementation

{$R *.dfm}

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
  R: TRet;
  err, m1, wh_name, shelf_code, item_name: string;
  i, j, row_cnt, cnt_low, bills, si, ii, slot_i: Integer;
  sales, refund, inv, avg, have, suggest: Double;
  wh: Int64;
  seen: TStringList;
begin
  if not AQuiet then Busy_Start(Self, '正在读取账套、货位与今日收款…');
  try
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
  finally
    if not AQuiet then Busy_Stop;
  end;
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

procedure TMain_Form.Gate_Shot(const Out_Png: string);
begin
  Busy_Start(Self, '正在读取账套、货位与今日收款…');
  try
    Refresh;
    Application.ProcessMessages;
    Save_Form_Png(Self, Out_Png);
  finally
    Busy_Stop;
  end;
end;

procedure TMain_Form.Capture_Tour(const Out_Dir: string);
var
  d: string;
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

  Tour_One('02_pos.png', procedure begin Show_Pos(FDir); end);
  Tour_One('03_shelf.png', procedure begin Show_Shelf(FDir); end);
  Tour_One('04_member.png', procedure begin Show_Members(FDir); end);
  Tour_One('05_promo.png', procedure begin Show_Promos(FDir); end);
  Tour_One('06_shift.png', procedure begin Show_Shifts(FDir); end);
  Tour_One('07_bill_in.png', procedure begin Show_Bill(FDir, DK_In); end);
  Tour_One('08_bill_out.png', procedure begin Show_Bill(FDir, DK_Out); end);
  Tour_One('09_item.png', procedure begin Show_Items(FDir); end);
  Tour_One('10_wh.png', procedure begin Show_Whs(FDir); end);
  Tour_One('11_partner.png', procedure begin Show_Partners(FDir); end);
  Tour_One('12_doc.png', procedure begin Show_Docs(FDir); end);
  Tour_One('13_rep.png', procedure begin Show_Reports(FDir); end);
  { The money page of the same report, opened on its own tab, so the audit sees
    the page an owner reads at closing time and not only the stock page. }
  Tour_One('15_cash.png', procedure
    var
      G: TRep_Form;
    begin
      G := TRep_Form.Create(Application);
      G.Dir_ := FDir;
      G.PopupMode := pmExplicit;
      G.PopupParent := Application.MainForm;
      G.Show;
      G.BringToFront;
      G.SetFocus;
      Application.ProcessMessages;
      G.pc.ActivePageIndex := 3;
    end);
  Tour_One('14_settle.png', procedure begin Show_Settle(FDir); end);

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

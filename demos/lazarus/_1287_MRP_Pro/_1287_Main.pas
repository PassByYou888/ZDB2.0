unit _1287_Main;

{ 主控台. The one window that stays open all day.

  Left: the doors, grouped the way a factory is organised - 计划, 执行, 档案,
  查询. Middle: the six numbers that decide what to do next, then the orders that
  are live and the ones that cannot start because something is missing.

  Everything is computed when the window opens or refreshes, from documents. There
  is no cached total that can drift away from the book, which matters more here
  than in a trading company: a stale 在制 number would make a planner release an
  order for material that is already promised.

  Port notes: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL; the layout streams
  from _1287_Main.lfm. Three things changed shape rather than being translated:

    - the tour was a set of anonymous procedures (TProc); FPC 3.2 offers those
      only in Delphi mode, so each stop is a method selected by a kind number;
    - the wait gate came from Z.Busy, whose TProc does not compile on FPC, so the
      status line names the work and the tour waits for one painted frame;
    - the confirmation and the acknowledgement were Z.Busy dialogs built in code;
      LCL's MessageDlg is a widget-set dialog, so nothing is constructed by hand.

  Everything else - the figures, the tour order, the audit - is the original. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Variants, Math, Types,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids, ComCtrls,
  Z.PascalStrings, Z.UnicodeMixedLib,
  ZDB2Demo.Kit, Z.Busy,
  _1287_Core, _1287_Ui, _1287_Mat, _1287_Wc, _1287_Bom, _1287_Route,
  _1287_MoNew, _1287_MoExec, _1287_Plan, _1287_Doc, _1287_Cost, _1287_Rep,
  _1287_Qc, _1287_Sub, _1287_Trace, _1287_Board, _1287_Cop, _1287_Seed;

type
  TMain_Form = class(TForm)
    pnlSide: TPanel;
    lblBrand: TLabel;
    lblBrandSub: TLabel;
    lblSec1: TLabel;
    btnNew: TButton;
    btnExec: TButton;
    lblSec2: TLabel;
    btnPlan: TButton;
    btnCost: TButton;
    btnRep: TButton;
    lblSec3: TLabel;
    btnMat: TButton;
    btnBom: TButton;
    btnRoute: TButton;
    btnWc: TButton;
    btnQc: TButton;
    btnSub: TButton;
    lblSec4: TLabel;
    btnDoc: TButton;
    btnTrace: TButton;
    btnBoard: TButton;
    btnCop: TButton;
    btnRefresh: TButton;
    btnSeed: TButton;
    pnlMain: TPanel;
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
    pnlK6: TPanel;
    lblK6Cap: TLabel;
    lblK6Val: TLabel;
    pnlOrders: TPanel;
    lblOrdersCap: TLabel;
    sgOrders: TStringGrid;
    pnlShort: TPanel;
    lblShortCap: TLabel;
    sgShort: TStringGrid;
    lblStatus: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormActivate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure FormDestroy(Sender: TObject);
    procedure btnNewClick(Sender: TObject);
    procedure btnExecClick(Sender: TObject);
    procedure btnPlanClick(Sender: TObject);
    procedure btnCostClick(Sender: TObject);
    procedure btnRepClick(Sender: TObject);
    procedure btnMatClick(Sender: TObject);
    procedure btnBomClick(Sender: TObject);
    procedure btnRouteClick(Sender: TObject);
    procedure btnWcClick(Sender: TObject);
    procedure btnQcClick(Sender: TObject);
    procedure btnSubClick(Sender: TObject);
    procedure btnDocClick(Sender: TObject);
    procedure btnTraceClick(Sender: TObject);
    procedure btnBoardClick(Sender: TObject);
    procedure btnCopClick(Sender: TObject);
    procedure btnRefreshClick(Sender: TObject);
    procedure btnSeedClick(Sender: TObject);
  private
    FDir: string;
    FShots: string;
    FRepaired: Boolean;
    FReady: Boolean;
    FTour_Dir: string;
    { One line per window visited by the tour: the pictures show what a person
      sees, this shows what the geometry check measured. }
    FAudit: TStringList;
    procedure Refresh_All(AQuiet: Boolean = False);
    procedure Say(const S: string; Warn: Boolean = False);
    { Progress line handed to the seeder. A method, not a closure, because the
      seeder takes a method pointer and FPC accepts nothing else. }
    procedure Seed_Note(const S: string);
    { One stop of the tour: open the window named by Kind, wait for it to settle,
      save one PNG, audit it and close it again. }
    procedure Tour_Open(const Name_: string; Kind: Integer);
    { The tour is queued instead of run inside OnShow: at OnShow the frame has not
      painted yet, and a themed button that never painted comes out blank in the
      captured image. QueueAsyncCall runs it once the queue is idle again. }
    procedure Tour_Async(Data: PtrInt);
  public
    property Dir_: string read FDir write FDir;
    property Shots_: string read FShots write FShots;
    procedure Capture_Tour(const Out_Dir: string);
    { Wipes the book and writes two months of production, then refreshes. The
      harness calls this directly; the button calls it after a confirmation. }
    procedure Run_Seed;
    { One frame of the wait strip over the real window, taken by the window. }
    procedure Gate_Shot(const Out_Png: string);
  end;

{ Reports layout faults a person would see at a glance: a control hanging outside
  its parent, two siblings sharing pixels, a caption with a question mark where a
  glyph should be, a fixed label whose text is taller or wider than the box, and a
  grid cell wider than its column. Written next to the pictures so the check
  leaves evidence even where nobody looks at the screen. }
function Audit_Form(F: TCustomForm; const Log_: TStrings): Integer;

const
  TK_MoNew = 0;
  TK_MoExec = 1;
  TK_Plan = 2;
  TK_Cost = 3;
  TK_Rep = 4;
  TK_Mat = 5;
  TK_Bom = 6;
  TK_Route = 7;
  TK_Wc = 8;
  TK_Doc = 9;
  TK_Qc = 10;
  TK_Sub = 11;
  TK_Trace = 12;
  TK_Board = 13;
  TK_Cop = 14;

var
  Main_Form: TMain_Form;

implementation

{$R *.lfm}

procedure TMain_Form.FormCreate(Sender: TObject);
begin
  Trace_Mark('main: FormCreate enter');
  FDir := Book_Dir;
  Trace_Mark('main: book dir = ' + FDir);

  sgOrders.Cells[0, 0] := '单号';
  sgOrders.Cells[1, 0] := '物料';
  sgOrders.Cells[2, 0] := '数量';
  sgOrders.Cells[3, 0] := '已入库';
  sgOrders.Cells[4, 0] := '状态';
  sgOrders.Cells[5, 0] := '交期';

  sgShort.Cells[0, 0] := '单号';
  sgShort.Cells[1, 0] := '缺料项';
  sgShort.Cells[2, 0] := '缺口金额';
  Fit_Forms_On_Resize(Self);
  FAudit := TStringList.Create;
end;

procedure TMain_Form.FormShow(Sender: TObject);
var
  fixed_n: Integer;
  rerr: string;
begin
  Fit_Forms_On_Resize(Self);
  { First run in a fresh folder: the book has no tables yet, and every window
    would report "cannot read the book" until the user happens to save something.
    The schema is created here, once, so copying the exe to an empty folder and
    double-clicking it gives a usable book instead of a wall of errors. }
  if not Ensure_Schema(FDir, rerr) then
      Say('账套建立失败：' + rerr, True);
  { A book written by the early build may carry two stock rows with one id. Open
    once with the repair in front of the reports, so the numbers on screen are the
    documents and not the damage; a clean book costs one scan. }
  if not FRepaired then
    begin
      FRepaired := True;
      fixed_n := 0;
      if Repair_Book(FDir, fixed_n, rerr) then
        begin
          if fixed_n > 0 then
              Say(Format('账套已修复：%d 条台账重新编号，库存按台账重建。', [fixed_n]));
        end
      else
          Say('账套修复检查失败：' + rerr, True);
    end;
  Refresh_All;
  FReady := True;
  { Harness entry: with a shot folder set, the tour runs in the normal message
    loop and closes the window when it is done, so the program leaves by the same
    door a user would use instead of being killed mid-flight. }
  if FShots <> '' then
    begin
      FTour_Dir := FShots;
      FShots := '';
      Application.QueueAsyncCall(@Tour_Async, 0);
    end;
end;

procedure TMain_Form.Tour_Async(Data: PtrInt);
begin
  Capture_Tour(FTour_Dir);
  Close;
end;

procedure TMain_Form.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Close_Action := caFree;
end;

procedure TMain_Form.FormActivate(Sender: TObject);
begin
  { 子窗关掉、焦点回到主窗时把 KPI 和看板重读一遍。原先只在 OnShow 读一次，
    于是"下达了一张订单再关窗"回来数字还是旧的，看着像没生效。 }
  if FReady then
      Refresh_All(True);
end;

procedure TMain_Form.FormDestroy(Sender: TObject);
begin
  { Closing the session here is what lets the folder be copied or renamed right
    after the program exits. }
  Book_Session_Close;
  FAudit.Free;
end;

procedure TMain_Form.Say(const S: string; Warn: Boolean);
begin
  lblStatus.Caption := '  ' + S;
  if Warn then
      lblStatus.Font.Color := $000000C0
  else
      lblStatus.Font.Color := $00604020;
end;

procedure TMain_Form.Refresh_All(AQuiet: Boolean);
var
  B: TBook;
  err: string;
  i, mi, r, draft, running, late, short_n, live: Integer;
  done_qty, fg_value, gap_v: Double;
  ratio: Double;
  st: string;
begin
  { Each desk returns here and every return reopens the book; on a plant with a
    year of work orders that is the pause the planner feels. The status line names
    the step, so the wait reads as accepted work rather than as a stall. }
  if not AQuiet then
    begin
      Say('正在读取生产账套…');
      Application.ProcessMessages;
    end;
  try
    if not Load_Book(FDir, B, err) then
      begin
        Say('账套打开失败：' + err + '（目录 ' + FDir + '）', True);
        exit;
      end;

    draft := 0;
    running := 0;
    late := 0;
    done_qty := 0;
    fg_value := 0;
    for i := 0 to Length(B.Mos) - 1 do
      begin
        if B.Mos[i].St = MO_DRAFT then
            Inc(draft);
        if (B.Mos[i].St = MO_RELEASED) or (B.Mos[i].St = MO_RUNNING) then
          begin
            Inc(running);
            if (B.Mos[i].Due_Day <> '') and (B.Mos[i].Due_Day < Today_S) then
                Inc(late);
          end;
        if B.Mos[i].St = MO_DONE then
            done_qty := done_qty + B.Mos[i].Done;
      end;
    for i := 0 to Length(B.Stocks) - 1 do
      if B.Stocks[i].Wh = WH_FG then
          fg_value := fg_value + B.Stocks[i].Value;

    { Kitting ratio: of the orders that could run today, how many actually have
      all their material. That is the number a production meeting argues about. }
    live := 0;
    short_n := 0;
    for i := 0 to Length(B.Mos) - 1 do
      if (B.Mos[i].St = MO_RELEASED) or (B.Mos[i].St = MO_RUNNING) then
        begin
          Inc(live);
          gap_v := 0;
          if Mo_Shortage(B, B.Mos[i].Id, gap_v) > 0 then
              Inc(short_n);
        end;
    if live > 0 then
        ratio := (live - short_n) / live * 100
    else
        ratio := 100;

    lblK1Val.Caption := IntToStr(draft);
    lblK2Val.Caption := IntToStr(running);
    lblK3Val.Caption := IntToStr(late);
    lblK4Val.Caption := Qty_S(done_qty);
    lblK5Val.Caption := FormatFloat('0.0', ratio) + '%';
    lblK6Val.Caption := Money(fg_value);
    { Red only when there is something to be unhappy about; a permanent red number
      stops being read after the second day. }
    if late > 0 then
        lblK3Val.Font.Color := $000000C0
    else
        lblK3Val.Font.Color := 3815994;
    if ratio < 100 then
        lblK5Val.Font.Color := 2050766
    else
        lblK5Val.Font.Color := 3815994;

    r := 1;
    sgOrders.RowCount := 2;
    for i := Length(B.Mos) - 1 downto 0 do
      begin
        if B.Mos[i].St = MO_CLOSED then
            Continue;
        case B.Mos[i].St of
          MO_DRAFT: st := '草稿';
          MO_RELEASED: st := '已下达';
          MO_RUNNING: st := '生产中';
          MO_DONE: st := '已完工';
        else
          st := '已关闭';
        end;
        mi := Find_Mat(B, B.Mos[i].Mat_Id);
        sgOrders.Cells[0, r] := B.Mos[i].No_;
        if mi >= 0 then
            sgOrders.Cells[1, r] := B.Mats[mi].Code + ' ' + B.Mats[mi].Name_;
        sgOrders.Cells[2, r] := Qty_S(B.Mos[i].Qty);
        sgOrders.Cells[3, r] := Qty_S(B.Mos[i].Done);
        { The percentage was the first casualty of a narrow screen, and 已入库 against
          数量 already tells the same story. }
        sgOrders.Cells[4, r] := st;
        sgOrders.Cells[5, r] := B.Mos[i].Due_Day;
        Inc(r);
        sgOrders.RowCount := r + 1;
        if r > 30 then
            Break;
      end;
    Grid_Rows(sgOrders, r - 1);
    lblOrdersCap.Caption := Format('订单看板（未关闭 %d 张）', [r - 1]);

    r := 1;
    sgShort.RowCount := 2;
    for i := Length(B.Mos) - 1 downto 0 do
      begin
        if (B.Mos[i].St <> MO_DRAFT) and (B.Mos[i].St <> MO_RELEASED) and
           (B.Mos[i].St <> MO_RUNNING) then
            Continue;
        gap_v := 0;
        short_n := Mo_Shortage(B, B.Mos[i].Id, gap_v);
        if short_n = 0 then
            Continue;
        sgShort.Cells[0, r] := B.Mos[i].No_;
        sgShort.Cells[1, r] := IntToStr(short_n) + ' 项';
        sgShort.Cells[2, r] := Money(gap_v);
        Inc(r);
        sgShort.RowCount := r + 1;
      end;
    Grid_Rows(sgShort, r - 1);
    lblShortCap.Caption := Format('缺料预警（%d 张订单）', [r - 1]);

    Say(Format('账套：%s；物料 %d，BOM %d，工艺 %d，订单 %d。今日 %s。',
      [FDir, Length(B.Mats), Length(B.Boms), Length(B.Routes), Length(B.Mos), Today_S]));

    { An empty book makes every card say zero, which is true and useless. Say which
      two windows must be filled before any order can even be typed. This lives in
      Refresh_All rather than FormShow so it survives every later refresh too. }
    if Length(B.Mats) = 0 then
        Say('空账套：先到「物料档案」建原料与成品（成品来源选“自制”），' +
          '再到「BOM 维护」建配方并勾选启用，然后才能录入生产订单。', True);
  finally
    if not AQuiet then
        Application.ProcessMessages;
  end;
end;

procedure TMain_Form.btnRefreshClick(Sender: TObject);
begin
  Refresh_All;
end;

procedure TMain_Form.Seed_Note(const S: string);
begin
  Say(S);
  { The generator runs inside one click and takes a minute or more on a network
    share. Keep the gate's line moving and let the queue breathe, so the window
    paints progress instead of freezing - and so the buttons stay disabled the
    whole time: a second click in the middle of a wipe is what leaves a book with
    no tables in it. }
  Busy_Say(S);
  Busy_Pump;
end;

{ Two months in one click: the whole set of files a planner wants to look at
  before trusting a screen - masters, recipes, routings, opening stock, orders in
  every state, inspections and two outsourcing batches. }
procedure TMain_Form.btnSeedClick(Sender: TObject);
var
  msg, err: string;
  mats, orders, qcs, subs: Integer;
  fg_v: Double;
  wipe: Boolean;
begin
  wipe := False;
  err := '';
  mats := 0;
  orders := 0;
  qcs := 0;
  subs := 0;
  fg_v := 0;
  if Seed_Count(FDir, mats, orders, qcs, subs, fg_v, err) and (orders > 0) then
    begin
      if MessageDlg('生成演示数据',
        Format('账套里已经有 %d 张生产订单、%d 种物料、%d 张检验单。'#13#10 +
        '生成演示数据会先清空现有账套，再写入两个月的生产业务。'#13#10#13#10 +
        '确定要继续吗？', [orders, mats, qcs]),
        mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
          exit;
      wipe := True;
    end;

  msg := '';
  err := '';
  Say('正在准备演示数据…');
  Application.ProcessMessages;
  Busy_Start(Self, '正在准备演示数据…');
  try
    { The engine keeps a book's directory until the process ends, and deleting
      the files behind its back is what raised "File not open" here. Close the
      session first; the seed opens its own, and Refresh_All reopens afterwards. }
    Book_Session_Close;
    if wipe then
      begin
        Say('正在清空旧账套…');
        Busy_Say('正在清空旧账套…');
        Busy_Pump;
        if not Clear_Book(FDir, err) then
          begin
            Say('清空失败：' + err, True);
            Refresh_All;
            exit;
          end;
      end;
    Seed_Two_Months(FDir, 60, @Seed_Note, msg, err);
  finally
    Busy_Stop;
  end;

  Refresh_All;
  if err <> '' then
    begin
      Say('演示数据生成失败：' + err, True);
      MessageDlg('演示数据', '演示数据没有生成：'#13#10 + err, mtWarning, [mbOK], 0);
    end
  else
      Say(msg);
end;

procedure TMain_Form.Run_Seed;
var
  msg, err: string;
  stage: string;
begin
  msg := '';
  err := '';
  stage := 'say';
  { Headless seeding: no card may land in the screenshot that follows. }
  Busy_Mute(True);
  try
    Say('正在生成演示数据…');
    Application.ProcessMessages;
    Say('正在清空旧账套…');
    Application.ProcessMessages;
    { Same reason as in btnSeed: release the folder before it is emptied. }
    stage := 'close session';
    Book_Session_Close;
    stage := 'clear';
    if Clear_Book(FDir, err) then
      begin
        stage := 'seed';
        Seed_Two_Months(FDir, 60, @Seed_Note, msg, err);
      end;
    stage := 'refresh';
    Refresh_All;
  except
    on E: Exception do
      begin
        { A headless seed must not die with a bare message in crash.log: name the
          step that was running, so the next fix is aimed and not guessed. }
        err := 'Exception at "' + stage + '": ' + E.ClassName + ': ' + E.Message;
        Demo_Log(err);
      end;
  end;
  Busy_Mute(False);
  if err <> '' then
      Say('演示数据生成失败：' + err, True)
  else
      Say(msg);
  Application.ProcessMessages;
  Update;
end;

procedure TMain_Form.btnNewClick(Sender: TObject);
begin
  Show_Mo_New(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnExecClick(Sender: TObject);
begin
  Show_Mo_Exec(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnPlanClick(Sender: TObject);
begin
  Show_Plan(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnCostClick(Sender: TObject);
begin
  Show_Cost(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnRepClick(Sender: TObject);
begin
  Show_Reports(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnMatClick(Sender: TObject);
begin
  Show_Mats(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnBomClick(Sender: TObject);
begin
  Show_Boms(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnRouteClick(Sender: TObject);
begin
  Show_Routes(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnWcClick(Sender: TObject);
begin
  Show_Wcs(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnQcClick(Sender: TObject);
begin
  Show_Qcs(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnSubClick(Sender: TObject);
begin
  Show_Subs(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnDocClick(Sender: TObject);
begin
  Show_Docs(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnTraceClick(Sender: TObject);
begin
  Show_Trace(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnBoardClick(Sender: TObject);
begin
  Show_Board(FDir);
  Refresh_All;
end;

procedure TMain_Form.btnCopClick(Sender: TObject);
begin
  Show_Cops(FDir);
  Refresh_All;
end;

{ Mojibake in a UTF-8 string means a source file saved without its UTF-8 mark and
  read back as ANSI: every Chinese caption then arrives as a run of Latin-1
  letters. This walks code points rather than bytes - over UTF-8 bytes every
  Chinese glyph would look like "two high bytes in a row" and the check would
  report the whole program. A lone middle dot or multiplication sign is ordinary
  Chinese punctuation and never arrives in a run. }
function Has_Mojibake(const S: string): Boolean;
var
  i, n: Integer;
  cp: Cardinal;
  run: Integer;
begin
  Result := False;
  i := 1;
  run := 0;
  while Demo_Utf8_Next(S, i, cp) do
    begin
      if (cp >= $C0) and (cp <= $FF) then
        begin
          Inc(run);
          if run >= 2 then
              exit(True);
        end
      else
          run := 0;
    end;
  n := 0;
  { A single replacement character still means the text was decoded wrongly
    somewhere upstream. }
  i := 1;
  while Demo_Utf8_Next(S, i, cp) do
    if cp = $FFFD then
        Inc(n);
  Result := n > 0;
end;

function Audit_Form(F: TCustomForm; const Log_: TStrings): Integer;
var
  pc: TPageControl;
  ts: TTabSheet;
  { Measuring the width of a tab caption needs a canvas, and a page control does
    not offer one; one scratch bitmap serves the whole walk. }
  measure: TBitmap;

  { A hidden defect on screen is worth more than a green tick: this walks every
    container, so a button buried under a panel is reported even though it is
    three levels below the form. }
  function Scan(P: TWinControl): Integer;
  var
    i, j, m, tw: Integer;
    c, o: TControl;
    cap: string;
    R: TRect;
  begin
    Result := 0;
    if P = nil then
        exit;
    for i := 0 to P.ControlCount - 1 do
      begin
        c := P.Controls[i];
        if not c.Visible then
            Continue;

        if c.Align = alNone then
          begin
            if (c.Left < 0) or (c.Top < 0) or
               (c.Left + c.Width > P.ClientWidth + 1) or
               (c.Top + c.Height > P.ClientHeight + 1) then
              begin
                Log_.Add(Format('OUTSIDE  %s.%s at %d,%d %dx%d in %dx%d',
                  [P.Name, c.Name, c.Left, c.Top, c.Width, c.Height,
                   P.ClientWidth, P.ClientHeight]));
                Inc(Result);
              end;

            { Two siblings of one parent that share pixels mean one control the
              user cannot reach; report the pair once, not both ways round. }
            for j := i + 1 to P.ControlCount - 1 do
              begin
                o := P.Controls[j];
                if (not o.Visible) or (o.Align <> alNone) then
                    Continue;
                R := Rect(c.Left, c.Top, c.Left + c.Width, c.Top + c.Height);
                if (R.Left < o.Left + o.Width) and (o.Left < R.Right) and
                   (R.Top < o.Top + o.Height) and (o.Top < R.Bottom) then
                  begin
                    Log_.Add(Format('OVERLAP  %s: %s(%d,%d %dx%d) x %s(%d,%d %dx%d)',
                      [P.Name, c.Name, c.Left, c.Top, c.Width, c.Height,
                       o.Name, o.Left, o.Top, o.Width, o.Height]));
                    Inc(Result);
                  end;
              end;
          end;

        cap := '';
        if c is TLabel then
            cap := TLabel(c).Caption
        else if c is TButton then
            cap := TButton(c).Caption;
        if (cap <> '') and (cap <> '—') and (Pos('?', cap) > 0) then
          begin
            Log_.Add('QUESTION ' + P.Name + '.' + c.Name + ' = ' + cap);
            Inc(Result);
          end;

        if (cap <> '') and Has_Mojibake(cap) then
          begin
            Log_.Add('MOJIBAKE ' + P.Name + '.' + c.Name + ' = ' + cap);
            Inc(Result);
          end;

        { A caption label is a fixed box: if the form font grew (another DPI,
          another text scale) the last pixel row of the glyphs is shaved off,
          which reads as a half-drawn character. Measure, do not squint. }
        if (c is TLabel) and (not TLabel(c).AutoSize) and (TLabel(c).Caption <> '') then
          begin
            TLabel(c).Canvas.Font.Assign(TLabel(c).Font);
            m := TLabel(c).Canvas.TextHeight('国Ag');
            if m > TLabel(c).Height + 1 then
              begin
                Log_.Add(Format('LABELCLIP  %s.%s "%s" text=%d height=%d',
                  [P.Name, c.Name, TLabel(c).Caption, m, TLabel(c).Height]));
                Inc(Result);
              end;
          end;

        if c is TStringGrid then
          begin
            { A list with nothing in it must be header-only; a spare blank row
              would be painted as the current selection and read as data. }
            Log_.Add(Format('GRID  %s.%s rows=%d row=%d client=%d',
              [P.Name, c.Name, TStringGrid(c).RowCount, TStringGrid(c).Row,
               TStringGrid(c).ClientWidth]));
            for j := 0 to TStringGrid(c).ColCount - 1 do
              begin
                cap := TStringGrid(c).Cells[j, 0];
                if Has_Mojibake(cap) then
                  begin
                    Log_.Add('MOJIBAKE ' + P.Name + '.' + c.Name + ' header ' +
                      IntToStr(j) + ' = ' + cap);
                    Inc(Result);
                  end;
              end;

            { Text wider than its column is cut off with no ellipsis, so a code or
              a date that matters becomes unreadable - measure it instead of
              squinting at a picture. 10 px is the cell's own padding plus the
              focus rectangle. The canvas font must match the grid font, else CJK
              glyphs are measured with the wrong face and a cramped column passes
              the check. }
            TStringGrid(c).Canvas.Font.Assign(TStringGrid(c).Font);
            for j := 0 to TStringGrid(c).ColCount - 1 do
              begin
                tw := 0;
                for m := 0 to TStringGrid(c).RowCount - 1 do
                  begin
                    if m > 40 then
                        Break;
                    cap := TStringGrid(c).Cells[j, m];
                    if TStringGrid(c).Canvas.TextWidth(cap) > tw then
                        tw := TStringGrid(c).Canvas.TextWidth(cap);
                  end;
                if tw + 10 > TStringGrid(c).ColWidths[j] then
                  begin
                    Log_.Add(Format('CELLCLIP  %s.%s col %d "%s" text=%d width=%d',
                      [P.Name, c.Name, j, TStringGrid(c).Cells[j, 0], tw,
                       TStringGrid(c).ColWidths[j]]));
                    Inc(Result);
                  end;
              end;
          end;

        { A tab whose caption is wider than its tab is cut off at the worst
          possible place - the name of the page the user wanted. LCL's page
          control has no canvas of its own, so the caption is measured on a
          scratch bitmap that carries the same font. }
        if c is TPageControl then
          begin
            pc := TPageControl(c);
            for j := 0 to pc.PageCount - 1 do
              begin
                ts := pc.Pages[j];
                measure.Canvas.Font.Assign(pc.Font);
                tw := measure.Canvas.TextWidth(ts.Caption);
                R := pc.TabRect(j);
                if tw + 10 > (R.Right - R.Left) then
                  begin
                    Log_.Add(Format('TABCLIP  %s.%s tab %d "%s" text=%d tab=%d',
                      [P.Name, c.Name, j, ts.Caption, tw, R.Right - R.Left]));
                    Inc(Result);
                  end;
              end;
          end;

        if c is TWinControl then
            Inc(Result, Scan(TWinControl(c)));
      end;
  end;

begin
  Result := 0;
  if F = nil then
      exit;
  Log_.Add('-- ' + F.Name + '  client=' + IntToStr(F.ClientWidth) + 'x' +
    IntToStr(F.ClientHeight));
  measure := TBitmap.Create;
  try
    measure.SetSize(8, 8);
    Result := Scan(F);
  finally
    measure.Free;
  end;
end;

{ Writes the audit report beside the pictures, as UTF-8 with a BOM so Notepad and
  every editor that guesses the code page show the Chinese captions instead of
  rubble. Raw bytes are written, not TEncoding: on FPC a string already is UTF-8
  and re-encoding it through a code page would mangle every caption it reports
  on. }
procedure Save_Utf8_Text(const Path_, Text_: string);
var
  fs: TFileStream;
  bom: array[0..2] of Byte;
  n: Integer;
begin
  fs := TFileStream.Create(Path_, fmCreate);
  try
    bom[0] := $EF;
    bom[1] := $BB;
    bom[2] := $BF;
    fs.WriteBuffer(bom, 3);
    n := Length(Text_);
    if n > 0 then
        fs.WriteBuffer(Text_[1], n);
  finally
    fs.Free;
  end;
end;

{ Paints the console with the status line naming the work, then saves the frame
  from the window itself - no screen grab, so it works while covered. }
procedure TMain_Form.Gate_Shot(const Out_Png: string);
begin
  Trace_Mark('gate: enter');
  Say('正在读取生产账套与订单看板…');
  Refresh;
  Application.ProcessMessages;
  if Demo_Save_Window(Self, Out_Png) then
      Trace_Mark('gate: saved')
  else
      Trace_Mark('gate: save failed');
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
  B: TMoExec_Form;
  verdict: string;
begin
  F := nil;
  case Kind of
    TK_MoNew: Show_Mo_New(FDir);
    TK_MoExec: Show_Mo_Exec(FDir);
    TK_Plan: Show_Plan(FDir);
    TK_Cost: Show_Cost(FDir);
    TK_Rep: Show_Reports(FDir);
    TK_Mat: Show_Mats(FDir);
    TK_Bom: Show_Boms(FDir);
    TK_Route: Show_Routes(FDir);
    TK_Wc: Show_Wcs(FDir);
    TK_Doc: Show_Docs(FDir);
    TK_Qc: Show_Qcs(FDir);
    TK_Sub: Show_Subs(FDir);
    TK_Trace: Show_Trace(FDir);
    TK_Board: Show_Board(FDir);
    TK_Cop: Show_Cops(FDir);
  end;
  Trace_Mark('tour: open ' + Name_);
  Application.ProcessMessages;
  Sleep(500);
  Application.ProcessMessages;

  { The window just opened is the newest visible entry in Screen.Forms; the
    windows opened earlier are only hidden, not freed, so visible is the test. }
  for k := Screen.FormCount - 1 downto 0 do
    if (Screen.Forms[k] <> Self) and Screen.Forms[k].Visible then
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
    the right: widen the order desk and check that the columns still add up to
    the client width. }
  if (Kind = TK_MoExec) and (Pos('wide', Name_) > 0) then
    begin
      B := nil;
      if F is TMoExec_Form then
          B := TMoExec_Form(F);
      if B <> nil then
        begin
          Grow := 260;
          F.Width := F.Width + Grow;
          Application.ProcessMessages;
          Sleep(400);
          Application.ProcessMessages;
          sum_w := 0;
          for k := 0 to B.sgOps.ColCount - 1 do
              Inc(sum_w, B.sgOps.ColWidths[k]);
          cl := B.sgOps.ClientWidth - 2;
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
    Freeing it here as well would be a second free of the same object. }
  F.Close;
  { The release is deferred, so the next stop would otherwise find this closing
    window through Screen.Forms and photograph the wrong one. }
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

  Tour_Open(d + '02_mo_new.png', TK_MoNew);
  Tour_Open(d + '03_mo_exec.png', TK_MoExec);
  Tour_Open(d + '04_plan.png', TK_Plan);
  Tour_Open(d + '05_cost.png', TK_Cost);
  Tour_Open(d + '06_rep.png', TK_Rep);
  Tour_Open(d + '07_mat.png', TK_Mat);
  Tour_Open(d + '08_bom.png', TK_Bom);
  Tour_Open(d + '09_route.png', TK_Route);
  Tour_Open(d + '10_wc.png', TK_Wc);
  Tour_Open(d + '11_doc.png', TK_Doc);
  Tour_Open(d + '13_qc.png', TK_Qc);
  Tour_Open(d + '14_sub.png', TK_Sub);
  Tour_Open(d + '15_trace.png', TK_Trace);
  Tour_Open(d + '16_board.png', TK_Board);
  Tour_Open(d + '17_cop.png', TK_Cop);
  Tour_Open(d + '12_mo_exec_wide.png', TK_MoExec);

  { The main window is audited last: its grids were filled above, so the check
    sees the same geometry the user does. }
  faults := Audit_Form(Self, FAudit);
  FAudit.Add('main: ' + IntToStr(faults) + ' fault(s)');
  Demo_Write_Utf8_Text(d + 'ui_audit.txt', FAudit.Text);
end;

end.

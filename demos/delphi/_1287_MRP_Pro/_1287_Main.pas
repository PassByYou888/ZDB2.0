unit _1287_Main;

{ 主控台. The one window that stays open all day.

  Left: the doors, grouped the way a factory is organised - 计划, 执行, 档案,
  查询. Middle: the six numbers that decide what to do next, then the orders that
  are live and the ones that cannot start because something is missing.

  Everything is computed when the window opens or refreshes, from documents. There
  is no cached total that can drift away from the book, which matters more here
  than in a trading company: a stale 在制 number would make a planner release an
  order for material that is already promised. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\..\dep\Z.Define.inc}

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Variants, System.Math,
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.ExtCtrls,
  Vcl.Grids, Vcl.ComCtrls, Vcl.Imaging.pngimage,
  Z.Core, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui, _1287_Mat, _1287_Wc, _1287_Bom, _1287_Route,
  _1287_MoNew, _1287_MoExec, _1287_Plan, _1287_Doc, _1287_Cost, _1287_Rep,
  _1287_Qc, _1287_Sub, _1287_Trace, _1287_Board, _1287_Cop, _1287_Seed, Z.Busy;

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
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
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
    procedure Refresh_All(AQuiet: Boolean = False);
    procedure Say(const S: string; Warn: Boolean = False);
    { The tour waits for this message instead of running inside OnShow: at OnShow
      the frame is not painted yet, and a themed button that has never painted
      comes out blank in the captured image. }
    procedure Tour_Msg(var Msg: TMessage); message WM_APP + 77;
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

{ Grabs a form's own pixels; no screen coordinates involved, so it works even
  when the window is partly covered. }
function Save_Form_Png(F: TCustomForm; const Path_: string): Boolean;
{ Reports layout faults a person would see at a glance: a control hanging outside
  the client area, or a caption that ended up with a question mark in it. }
function Audit_Form(F: TCustomForm; const Log_: TStrings): Integer;

var
  Main_Form: TMain_Form;

implementation

{$R *.dfm}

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
    once with the repair in front of the reports, so the numbers on screen are
    the documents and not the damage; a clean book costs one scan. }
  if not FRepaired then
    begin
      FRepaired := True;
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
  { Harness entry: with a shot folder set, the tour runs inside the normal
    message loop and closes the window when it is done, so the program leaves by
    the same door a user would use instead of being killed mid-flight. }
  if FShots <> '' then
    begin
      FTour_Dir := FShots;
      FShots := '';
      PostMessage(Handle, WM_APP + 77, 0, 0);
    end;
end;

procedure TMain_Form.Tour_Msg(var Msg: TMessage);
begin
  Capture_Tour(FTour_Dir);
  Close;
end;

procedure TMain_Form.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Action := caFree;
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
  { Each desk returns here and every return reopens the book; on a plant with
    a year of work orders that is the pause the planner feels. The gate greys
    the window, names the step, and hands the focus back afterwards. }
  if not AQuiet then Busy_Start(Self, '正在读取生产账套…');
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

  { Kitting ratio: of the orders that could run today, how many actually have all
    their material. That is the number a production meeting argues about. }
  live := 0;
  short_n := 0;
  for i := 0 to Length(B.Mos) - 1 do
    if (B.Mos[i].St = MO_RELEASED) or (B.Mos[i].St = MO_RUNNING) then
      begin
        Inc(live);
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
      if (B.Mos[i].St = MO_CLOSED) then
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
    if not AQuiet then Busy_Stop;
  end;
end;

procedure TMain_Form.btnRefreshClick(Sender: TObject);
begin
  Refresh_All;
end;

{ Two months in one click: the whole set of files a planner wants to look at
  before trusting a screen - masters, recipes, routings, opening stock, orders in
  every state, inspections and two outsourcing batches. }
procedure TMain_Form.btnSeedClick(Sender: TObject);
var
  msg, err: string;
  mats, orders, qcs, subs: Integer;
  fg_v: Double;
  note: TSeed_Note;
  wipe: Boolean;
begin
  wipe := False;
  err := '';
  if Seed_Count(FDir, mats, orders, qcs, subs, fg_v, err) and (orders > 0) then
    begin
      if not Ask_CN(Self, Format('账套里已经有 %d 张生产订单、%d 种物料、%d 张检验单。'#13#10 +
        '生成演示数据会先清空现有账套，再写入两个月的生产业务。'#13#10#13#10 +
        '确定要继续吗？', [orders, mats, qcs])) then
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
        Clear_Book(FDir, err);
        if err <> '' then
            exit;
      end;
    Seed_Two_Months(FDir, 60, note, msg, err);
  finally
    Busy_Stop;
  end;

  Refresh_All;
  if err <> '' then
    begin
      Say('演示数据生成失败：' + err, True);
      Say_CN(Self, '演示数据没有生成：'#13#10 + err);
    end
  else
      Say(msg);
end;

procedure TMain_Form.Run_Seed;
var
  msg, err: string;
  note: TSeed_Note;
begin
  note := procedure(const S: string)
    begin
      Busy_Say(S);
      Busy_Pump;
    end;
  msg := '';
  err := '';
  Busy_Start(Self, '正在生成演示数据…');
  try
    Busy_Say('正在清空旧账套…');
    Clear_Book(FDir, err);
    if err = '' then
        Seed_Two_Months(FDir, 60, note, msg, err);
  finally
    Busy_Stop;
  end;
  Refresh_All;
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

function Audit_Form(F: TCustomForm; const Log_: TStrings): Integer;
var
  pc: TPageControl;
  ts: TTabSheet;

  { Latin-1 rubble always arrives in runs; Chinese punctuation such as the middle
    dot or the multiplication sign stands alone and must not be reported. }
  function Has_Mojibake(const S: string): Boolean;
  var
    i: Integer;
  begin
    Result := False;
    for i := 1 to Length(S) do
      if S[i] = #$FFFD then
          exit(True)
      else if (i < Length(S)) and
              (Ord(S[i]) >= $80) and (Ord(S[i]) <= $FF) and
              (Ord(S[i + 1]) >= $80) and (Ord(S[i + 1]) <= $FF) then
          exit(True);
  end;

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

        { Mojibake in a caption is what a source file saved without its UTF-8 mark
          produces: the compiler reads it as ANSI and every Chinese caption turns
          into Latin-1 rubble. Two Latin-1 letters in a row is the give-away; a
          lone middle dot or multiplication sign is ordinary Chinese punctuation. }
        if (cap <> '') and Has_Mojibake(cap) then
          begin
            Log_.Add('MOJIBAKE ' + P.Name + '.' + c.Name + ' = ' + cap);
            Inc(Result);
          end;

        { A caption label is a fixed box: if the form font grew (another DPI,
          another Windows text scale) the last pixel row of the glyphs is shaved
          off, which reads as a half-drawn character. Measure, do not squint. }
        if (c is TLabel) and (not TLabel(c).AutoSize) and (TLabel(c).Caption <> '') then
          begin
            TLabel(c).Canvas.Font.Assign(TLabel(c).Font);
            m := TLabel(c).Canvas.TextHeight('国Ag');
            if m > TLabel(c).Height then
              begin
                Log_.Add(Format('LABELCLIP  %s.%s "%s" text=%d height=%d',
                  [P.Name, c.Name, TLabel(c).Caption, m, TLabel(c).Height]));
                Inc(Result);
              end;
          end;

        if c is TStringGrid then
          begin
            { A list with nothing in it must be header-only; a spare blank row              would be painted as the current selection and read as data. }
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
              focus rectangle. The canvas font must match the grid font, else
              CJK glyphs are measured with the wrong face and a cramped column
              passes the check. }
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
          possible place - the name of the page the user wanted. }
        if c is TPageControl then
          begin
            pc := TPageControl(c);
            for j := 0 to pc.PageCount - 1 do
              begin
                ts := pc.Pages[j];
                tw := pc.Canvas.TextWidth(ts.Caption);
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
  Result := Scan(F);
end;
procedure TMain_Form.Gate_Shot(const Out_Png: string);
begin
  Busy_Start(Self, '正在读取生产账套与订单看板…');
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
    if Save_Form_Png(F, IncludeTrailingPathDelimiter(d) + Name_) then
        Say('captured ' + Name_);
    audit.Add(Name_ + ': ' + IntToStr(Audit_Form(F, audit)) + ' fault(s)');
  end;

  procedure Tour_One(const Name_: string; const Act: TProc);
  var
    k: Integer;
  begin
    Act;
    Application.ProcessMessages;
    Sleep(450);
    { The window just opened is the newest visible entry in Screen.Forms; the
      windows opened earlier are only hidden, not freed, so visible is the test. }
    F := nil;
    for k := Screen.FormCount - 1 downto 0 do
      if (Screen.Forms[k] <> Self) and Screen.Forms[k].Visible then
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
    the right: widen the order desk and check that the columns still add up to the
    client width. }
  procedure Tour_Wide(const Name_: string; const Act: TProc; Grow: Integer);
  var
    k, sum_w, cl: Integer;
    B: TMoExec_Form;
    verdict: string;
  begin
    Act;
    Application.ProcessMessages;
    Sleep(450);
    F := nil;
    B := nil;
    for k := Screen.FormCount - 1 downto 0 do
      if (Screen.Forms[k] <> Self) and Screen.Forms[k].Visible then
        begin
          F := Screen.Forms[k];
          Break;
        end;
    if F is TMoExec_Form then
      begin
        B := TMoExec_Form(F);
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
  Refresh_All;
  Update;
  Application.ProcessMessages;
  Sleep(400);
  Save_Form_Png(Self, IncludeTrailingPathDelimiter(d) + '01_main.png');

  Tour_One('02_mo_new.png', procedure begin Show_Mo_New(FDir); end);
  Tour_One('03_mo_exec.png', procedure begin Show_Mo_Exec(FDir); end);
  Tour_One('04_plan.png', procedure begin Show_Plan(FDir); end);
  Tour_One('05_cost.png', procedure begin Show_Cost(FDir); end);
  Tour_One('06_rep.png', procedure begin Show_Reports(FDir); end);
  Tour_One('07_mat.png', procedure begin Show_Mats(FDir); end);
  Tour_One('08_bom.png', procedure begin Show_Boms(FDir); end);
  Tour_One('09_route.png', procedure begin Show_Routes(FDir); end);
  Tour_One('10_wc.png', procedure begin Show_Wcs(FDir); end);
  Tour_One('11_doc.png', procedure begin Show_Docs(FDir); end);
  Tour_One('13_qc.png', procedure begin Show_Qcs(FDir); end);
  Tour_One('14_sub.png', procedure begin Show_Subs(FDir); end);
  Tour_One('15_trace.png', procedure begin Show_Trace(FDir); end);
  Tour_One('16_board.png', procedure begin Show_Board(FDir); end);
  Tour_One('17_cop.png', procedure begin Show_Cops(FDir); end);
  Tour_Wide('12_mo_exec_wide.png', procedure begin Show_Mo_Exec(FDir); end, 260);

  audit.Add('main: ' + IntToStr(Audit_Form(Self, audit)) + ' fault(s)');
  try
    audit.SaveToFile(IncludeTrailingPathDelimiter(d) + 'ui_audit.txt', TEncoding.UTF8);
  except
  end;
  audit.Free;
end;

end.

unit _1287_Board;

{ 车间看板 - the screen a shop-floor supervisor leaves on the wall.

  Read only, on purpose: nothing on this window can post, reverse or edit a
  document, so a passer-by cannot move stock by clicking. Every number is read
  from the same book the rest of the system writes, which means the board can
  never disagree with the documents - there is no second copy of the truth.

  Four counters on top answer "how much work is open"; the left grid answers
  "which order is late"; the right grid answers "what does each bench still owe".
  A five second timer refreshes the view; the clock ticks with it so a frozen
  screen is obvious at a glance.

  Port notes: Delphi 13 / VCL -> Lazarus / FPC / LCL. Windows' DrawText became
  Canvas.TextRect with a TTextStyle, which is the LCL way to say "right aligned,
  vertically centred, one line, ellipsis". Z.Busy is gone; the footer carries the
  reload message instead. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, ExtCtrls, Grids,
  Z.PascalStrings, Z.UnicodeMixedLib,
  _1287_Core, _1287_Ui;

type
  TBoard_Form = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblSub: TLabel;
    lblClock: TLabel;
    pnlKpi: TPanel;
    pnlK1: TPanel;
    lblV1: TLabel;
    lblC1: TLabel;
    pnlK2: TPanel;
    lblV2: TLabel;
    lblC2: TLabel;
    pnlK3: TPanel;
    lblV3: TLabel;
    lblC3: TLabel;
    pnlK4: TPanel;
    lblV4: TLabel;
    lblC4: TLabel;
    pnlBody: TPanel;
    lblMoCap: TLabel;
    lblOpCap: TLabel;
    sgMo: TStringGrid;
    sgOp: TStringGrid;
    pnlFoot: TPanel;
    lblStatus: TLabel;
    Timer1: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure Timer1Timer(Sender: TObject);
    procedure sgMoDrawCell(Sender: TObject; ACol, ARow: Integer; Rect: TRect;
      State: TGridDrawState);
    procedure sgOpDrawCell(Sender: TObject; ACol, ARow: Integer; Rect: TRect;
      State: TGridDrawState);
  private
    FDir: string;
    FBook: TBook;
    { Completion of each order row, 0..100, kept beside the grid so the progress
      bar is painted from a number instead of being parsed back out of the text. }
    FProg: array of Double;
    procedure Refresh_All;
  public
    property Dir_: string read FDir write FDir;
  end;

var
  Board_Form: TBoard_Form;

{ One entry point, the same shape as every other window: reopen the same
  instance so a second click brings the board forward instead of stacking a
  second copy that would tick its own timer. }
procedure Show_Board(const Dir_: string);

implementation

{$R *.lfm}

const
  CS_Track = 3023904;   { bar background, one step above the grid colour }
  CS_Green = 4708421;   { finished }
  CS_Teal = 11587637;   { halfway or better }
  CS_Amber = 3186912;   { barely started }

procedure Show_Board(const Dir_: string);
begin
  if Board_Form = nil then
      Application.CreateForm(TBoard_Form, Board_Form);
  Board_Form.Dir_ := Dir_;
  Board_Form.PopupMode := pmExplicit;
  if Application.MainForm <> nil then
      Board_Form.PopupParent := Application.MainForm;
  Board_Form.Show;
  Board_Form.BringToFront;
  Board_Form.SetFocus;
end;

function Mo_St_Cap(St: Integer): string;
begin
  case St of
    MO_RELEASED: Result := '已下达';
    MO_RUNNING: Result := '生产中';
    MO_DONE: Result := '已完工';
    MO_CLOSED: Result := '已关闭';
  else
    Result := '草稿';
  end;
end;

{ Sort key for the operation queue: bench code, then order number, then sequence.
  Built as one string so a plain string comparison orders the list the way a
  foreman walks the shop, without a custom comparer. An operation whose work
  center was deleted sorts last instead of jumping to the top. }
function Wc_Sort_Key(const B: TBook; Op_Index: Integer): string;
var
  wi, mi: Integer;
  s: string;
begin
  wi := Find_Wc(B, B.Mo_Ops[Op_Index].Wc_Id);
  if wi >= 0 then
      s := B.Wcs[wi].Code
  else
      s := 'zzz';
  mi := Find_Mo(B, B.Mo_Ops[Op_Index].Mo_Id);
  if mi >= 0 then
      s := s + '|' + B.Mos[mi].No_
  else
      s := s + '|';
  Result := s + '|' + Format('%.4d', [B.Mo_Ops[Op_Index].Seq]);
end;

procedure TBoard_Form.FormCreate(Sender: TObject);
begin
  sgMo.Cells[0, 0] := '工单';
  sgMo.Cells[1, 0] := '产品';
  sgMo.Cells[2, 0] := '计划';
  sgMo.Cells[3, 0] := '已入库';
  sgMo.Cells[4, 0] := '报废';
  sgMo.Cells[5, 0] := '进度';

  sgOp.Cells[0, 0] := '工作中心';
  sgOp.Cells[1, 0] := '工单';
  sgOp.Cells[2, 0] := '序';
  sgOp.Cells[3, 0] := '工序';
  sgOp.Cells[4, 0] := '标准(分)';
  sgOp.Cells[5, 0] := '已报(分)';
  sgOp.Cells[6, 0] := '状态';

  Fit_Grid(sgMo);
  Fit_Grid(sgOp);
  Fit_Forms_On_Resize(Self);
end;

procedure TBoard_Form.FormShow(Sender: TObject);
begin
  Refresh_All;
  Timer1.Enabled := True;
end;

procedure TBoard_Form.FormDestroy(Sender: TObject);
begin
  { A timer firing into a half-freed form is the classic exit crash; the owner
    still destroys it, this only stops it from calling back. }
  Timer1.Enabled := False;
end;

procedure TBoard_Form.Timer1Timer(Sender: TObject);
begin
  Refresh_All;
end;

{ Right-align one numeric cell. TStringGrid paints every cell the same way, and a
  column of quantities that is flush left reads like text: the units do not line
  up and the eye cannot compare two rows. The default painting is skipped only
  when the row is not selected, so the focused row keeps its highlight. }
procedure Right_Align(G: TStringGrid; ACol, ARow: Integer; const Rect: TRect);
var
  txt: string;
  r: TRect;
  style: TTextStyle;
begin
  txt := G.Cells[ACol, ARow];
  G.Canvas.Brush.Style := bsSolid;
  G.Canvas.Brush.Color := G.Color;
  G.Canvas.FillRect(Rect);
  G.Canvas.Brush.Style := bsClear;
  G.Canvas.Font.Assign(G.Font);
  G.Canvas.Font.Color := G.Font.Color;
  r := Rect;
  { Four pixels of breathing space on each side, the same inset Windows'
    InflateRect would apply; LCL keeps that helper in LCLIntf, so the arithmetic
    is spelled out here rather than pulling a Windows unit into a portable form. }
  Inc(r.Left, 4);
  Dec(r.Right, 4);
  style := G.Canvas.TextStyle;
  style.Alignment := taRightJustify;
  style.Layout := tlCenter;
  style.SingleLine := True;
  style.Clipping := True;
  style.EndEllipsis := True;
  G.Canvas.TextRect(r, r.Left, r.Top, txt, style);
end;

procedure TBoard_Form.sgOpDrawCell(Sender: TObject; ACol, ARow: Integer;
  Rect: TRect; State: TGridDrawState);
begin
  if (ARow <= 0) or (gdSelected in State) then
      exit;
  if (ACol = 2) or (ACol = 4) or (ACol = 5) then
      Right_Align(sgOp, ACol, ARow, Rect);
end;

{ The progress column is painted by hand: a dark track, a filled bar coloured by
  how far along the order is, and the percentage on top. A plain number row tells
  a supervisor nothing from six metres away, which is the distance that matters
  on a shop floor. }
procedure TBoard_Form.sgMoDrawCell(Sender: TObject; ACol, ARow: Integer;
  Rect: TRect; State: TGridDrawState);
var
  pct: Double;
  bar: TRect;
  w: Integer;
  txt: string;
  c: TColor;
  style: TTextStyle;
begin
  if (ACol <> 5) then
    begin
      if (ARow > 0) and (ACol >= 2) and (ACol <= 4) and not (gdSelected in State) then
          Right_Align(sgMo, ACol, ARow, Rect);
      exit;
    end;
  if (ARow <= 0) or (ARow - 1 > High(FProg)) then
      exit;

  pct := FProg[ARow - 1];
  if pct < 0 then
      pct := 0;
  if pct > 100 then
      pct := 100;
  txt := sgMo.Cells[ACol, ARow];

  sgMo.Canvas.Brush.Style := bsSolid;
  sgMo.Canvas.Brush.Color := CS_Track;
  sgMo.Canvas.FillRect(Rect);

  bar := Rect;
  { The bar is inset from the cell on all four sides so the track shows through
    above and below it. }
  Inc(bar.Left, 4);
  Dec(bar.Right, 4);
  Inc(bar.Top, 7);
  Dec(bar.Bottom, 7);
  w := bar.Right - bar.Left;
  if w < 0 then
      w := 0;
  bar.Right := bar.Left + Round(w * pct / 100);
  if pct >= 100 then
      c := CS_Green
  else if pct >= 50 then
      c := CS_Teal
  else
      c := CS_Amber;
  sgMo.Canvas.Brush.Color := c;
  sgMo.Canvas.FillRect(bar);

  sgMo.Canvas.Brush.Style := bsClear;
  sgMo.Canvas.Font.Assign(sgMo.Font);
  sgMo.Canvas.Font.Color := clWhite;
  style := sgMo.Canvas.TextStyle;
  style.Alignment := taCenter;
  style.Layout := tlCenter;
  style.SingleLine := True;
  style.Clipping := True;
  style.EndEllipsis := True;
  sgMo.Canvas.TextRect(Rect, Rect.Left, Rect.Top, txt, style);
end;

procedure TBoard_Form.Refresh_All;
var
  err, mat_s, s, wc_s: string;
  i, mi, wi, r, n_mo, n_op, ip, wait_ops, qc_today: Integer;
  qty_today: Double;
  pct: Double;
  order: array of Integer;
  tmp_i: Integer;
begin
  lblClock.Caption := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now);
  if FDir = '' then
      exit;
  if not Load_Book(FDir, FBook, err) then
    begin
      lblStatus.Caption := '账套读取失败：' + err;
      exit;
    end;

  s := Today_S;

  { ---- counters ---- }
  ip := 0;
  for i := 0 to High(FBook.Mos) do
    if (FBook.Mos[i].St = MO_RELEASED) or (FBook.Mos[i].St = MO_RUNNING) then
        Inc(ip);

  n_op := 0;
  wait_ops := 0;
  for i := 0 to High(FBook.Mo_Ops) do
    begin
      mi := Find_Mo(FBook, FBook.Mo_Ops[i].Mo_Id);
      { Only operations of live orders are work in progress; the ops of a closed
        order are history and would inflate the queue forever. }
      if (mi >= 0) and ((FBook.Mos[mi].St = MO_RELEASED) or
        (FBook.Mos[mi].St = MO_RUNNING)) then
        begin
          Inc(n_op);
          if FBook.Mo_Ops[i].St = 0 then
              Inc(wait_ops);
        end;
    end;

  qty_today := 0;
  for i := 0 to High(FBook.Reports) do
    if FBook.Reports[i].Day_ = s then
        qty_today := qty_today + FBook.Reports[i].Ok_Qty;

  qc_today := 0;
  for i := 0 to High(FBook.Qcs) do
    if FBook.Qcs[i].Day_ = s then
        Inc(qc_today);

  lblV1.Caption := IntToStr(ip);
  lblV2.Caption := IntToStr(wait_ops);
  lblV3.Caption := Qty_S(qty_today);
  lblV4.Caption := IntToStr(qc_today);

  { ---- orders, newest first so today's work sits at the top ---- }
  n_mo := 0;
  for i := 0 to High(FBook.Mos) do
    if FBook.Mos[i].St >= MO_RELEASED then
        Inc(n_mo);
  { A board is read from across the room: more than a screenful of history is
    noise, and the newest orders are the ones anyone looks for. }
  if n_mo > 40 then
      n_mo := 40;
  Grid_Rows(sgMo, n_mo);
  SetLength(FProg, n_mo);
  r := 1;
  for i := High(FBook.Mos) downto 0 do
    if (FBook.Mos[i].St >= MO_RELEASED) and (r <= n_mo) then
      begin
        mat_s := '';
        wi := Find_Mat(FBook, FBook.Mos[i].Mat_Id);
        if wi >= 0 then
            mat_s := FBook.Mats[wi].Code + ' ' + FBook.Mats[wi].Name_;
        pct := 0;
        if FBook.Mos[i].Qty > 0 then
            pct := FBook.Mos[i].Done / FBook.Mos[i].Qty * 100;
        if pct < 0 then
            pct := 0;
        if pct > 100 then
            pct := 100;
        FProg[r - 1] := pct;
        sgMo.Cells[0, r] := FBook.Mos[i].No_;
        sgMo.Cells[1, r] := mat_s;
        sgMo.Cells[2, r] := Qty_S(FBook.Mos[i].Qty);
        sgMo.Cells[3, r] := Qty_S(FBook.Mos[i].Done);
        sgMo.Cells[4, r] := Qty_S(FBook.Mos[i].Scrap);
        sgMo.Cells[5, r] := Format('%.0f%%  %s', [pct, Mo_St_Cap(FBook.Mos[i].St)]);
        Inc(r);
      end;

  { ---- operation queue, grouped by work center ---- }
  SetLength(order, n_op);
  r := 0;
  for i := 0 to High(FBook.Mo_Ops) do
    begin
      mi := Find_Mo(FBook, FBook.Mo_Ops[i].Mo_Id);
      if (mi >= 0) and ((FBook.Mos[mi].St = MO_RELEASED) or
        (FBook.Mos[mi].St = MO_RUNNING)) then
        begin
          order[r] := i;
          Inc(r);
        end;
    end;

  { Insertion sort on the index list: a factory has tens of open operations, and
    sorting indexes keeps the records themselves untouched. Ordered by bench, then
    by order number, then by sequence, which is the order a foreman walks the shop. }
  for i := 1 to High(order) do
    begin
      tmp_i := order[i];
      r := i - 1;
      while r >= 0 do
        begin
          if Wc_Sort_Key(FBook, order[r]) > Wc_Sort_Key(FBook, tmp_i) then
            begin
              order[r + 1] := order[r];
              Dec(r);
            end
          else
              break;
        end;
      order[r + 1] := tmp_i;
    end;

  Grid_Rows(sgOp, n_op);
  for i := 0 to High(order) do
    begin
      wi := Find_Wc(FBook, FBook.Mo_Ops[order[i]].Wc_Id);
      if wi >= 0 then
          wc_s := FBook.Wcs[wi].Code + ' ' + FBook.Wcs[wi].Name_
      else
          wc_s := '(未指定)';
      mi := Find_Mo(FBook, FBook.Mo_Ops[order[i]].Mo_Id);
      r := i + 1;
      sgOp.Cells[0, r] := wc_s;
      if mi >= 0 then
          sgOp.Cells[1, r] := FBook.Mos[mi].No_
      else
          sgOp.Cells[1, r] := '';
      sgOp.Cells[2, r] := IntToStr(FBook.Mo_Ops[order[i]].Seq);
      sgOp.Cells[3, r] := FBook.Mo_Ops[order[i]].Name_;
      sgOp.Cells[4, r] := Num2(FBook.Mo_Ops[order[i]].Plan_Min);
      sgOp.Cells[5, r] := Num2(FBook.Mo_Ops[order[i]].Act_Min);
      if FBook.Mo_Ops[order[i]].St = 0 then
          sgOp.Cells[6, r] := '待开工'
      else
          sgOp.Cells[6, r] := '已报工';
    end;

  lblStatus.Caption := Format('账套 %s ｜ 工单 %d 张（在制 %d）｜ 工序 %d 条 ｜ 更新 %s',
    [ExtractFileName(ExcludeTrailingPathDelimiter(FDir)), Length(FBook.Mos), ip, n_op,
     FormatDateTime('hh:nn:ss', Now)]);
end;

end.

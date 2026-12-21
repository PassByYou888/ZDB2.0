unit _1288_Ui;

{ Screen dressing shared by every window of the shop system.

  The grids are authored in the .lfm at one design width. A window that ends up
  a different size - another DPI, or a frame the user dragged wider - would
  otherwise leave a white band on the right of the last column or, worse, hide
  that column under a side panel. Rather than tune numbers per form, each form
  calls Fit_Forms_On_Resize(Self) once and the columns then keep their relative
  weights at whatever width the grid is given.

  Only geometry is touched here; no control is created, so the layout stays in
  the .lfm where a human can edit it. }

{ Port note: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. The body is the
  same; the unit names are the LCL ones and the event handler is taken with @,
  because an FPC method pointer needs the address operator. }

{$mode objfpc}{$H+}

interface

uses
  Classes, Controls, Forms, Grids;

type
  { TForm.OnResize is an event, so the handler has to be a method of an object
    that outlives the frame. One shared instance does for every window. }
  TFit_Hook = class(TObject)
  public
    procedure Form_Resize(Sender: TObject);
  end;

{ Rescale the columns of G so that together they fill its client area without
  clipping a single cell. Each column is first measured against its widest text
  (header included), then the remaining space is shared by that same measure,
  so a code column stays narrow and a name column stays wide even after the
  user drags the frame to another size. }
procedure Fit_Grid(G: TStringGrid);

{ Fit every grid owned by F now, and again whenever F is resized. Call once,
  normally at the end of FormCreate. }
procedure Fit_Forms_On_Resize(F: TForm);

{ Give a list grid exactly Data_Rows rows below its fixed header.

  A loader that keeps "at least two rows" so the grid does not look empty is
  wrong: on an empty book that spare row sits under the header painted as the
  current selection, so it reads as a row of data whose cells are all blank. When
  there is nothing to show the grid is left with its header only. Counters must
  come from the record count, never from RowCount, for the same reason. }
procedure Grid_Rows(G: TStringGrid; Data_Rows: Integer);

implementation

uses
  SysUtils, Math;

const
  { Below this a column shows one clipped glyph, which is worse than a scroll bar. }
  CS_Min_Col = 28;
  { Mirrors the margin TStringGrid leaves around a cell text (2 px each side
    plus room for the focus rectangle), so "wide enough" really means readable. }
  CS_Cell_Pad = 10;
  { One column may not swallow the whole grid, however long its text is; the
    user still has to be able to see the columns next to it. }
  CS_Max_Share = 0.55;

var
  { Created once in initialization and freed in finalization, so the event each
    form holds on to stays valid for as long as the form does. }
  GHook: TFit_Hook;

procedure Fit_Grid(G: TStringGrid);
var
  need: array of Integer;
  i, r, n, avail, total, slack, used, extra, tw, w, cap: Integer;
  acc: Double;
begin
  if G = nil then
      exit;
  n := G.ColCount;
  if n <= 0 then
      exit;
  { Two pixels for the frame, and two more so a vertical scrollbar that appears
    after the rows are loaded does not push the last column under a horizontal
    scrollbar - that stray bar reads as "there is more data to the right".
    A grid that is not on screen yet has no usable width; the next resize calls
    again, and every loader refits through Grid_Rows anyway. }
  avail := G.ClientWidth - 4;
  if avail < CS_Min_Col * 2 then
      exit;

  { Measure with the font the grid paints with. Using the canvas default font
    here under-reports CJK width and is exactly how cramped columns slip by. }
  G.Canvas.Font.Assign(G.Font);
  cap := Trunc(avail * CS_Max_Share);

  SetLength(need, n);
  total := 0;
  for i := 0 to n - 1 do
    begin
      w := CS_Min_Col;
      { Row 0 is the header, which is drawn bold-ish and is as important as the
        data below it. Scanning every row also survives a later reload with
        longer codes, because Fit_Grid runs again on each resize. }
      for r := 0 to G.RowCount - 1 do
        begin
          tw := G.Canvas.TextWidth(G.Cells[i, r]) + CS_Cell_Pad;
          if tw > w then
              w := tw;
        end;
      if w > cap then
          w := cap;
      if w < CS_Min_Col then
          w := CS_Min_Col;
      need[i] := w;
      Inc(total, w);
    end;
  if total <= 0 then
      exit;

  if total <= avail then
    begin
      { Everything fits; the leftover is shared in proportion to what each
        column asked for, so long-text columns stay the roomiest. }
      slack := avail - total;
      used := 0;
      acc := 0;
      for i := 0 to n - 1 do
        begin
          acc := acc + slack * need[i] / total;
          extra := Round(acc) - used;
          G.ColWidths[i] := need[i] + extra;
          Inc(used, extra);
        end;
    end
  else
    begin
      { Too narrow for the ideal widths: shrink every column by the same ratio,
        never below one glyph, then let the last column take the rounding. }
      used := 0;
      acc := 0;
      for i := 0 to n - 1 do
        begin
          acc := acc + need[i] * avail / total;
          w := Round(acc) - used;
          if w < CS_Min_Col then
              w := CS_Min_Col;
          G.ColWidths[i] := w;
          Inc(used, w);
        end;
    end;

  { Rounding can leave the total a few pixels off the client area, so the last
    column takes up the slack and the grid ends flush with its panel. }
  used := 0;
  for i := 0 to n - 1 do
      Inc(used, G.ColWidths[i]);
  if used < avail then
      G.ColWidths[n - 1] := G.ColWidths[n - 1] + (avail - used)
  else if used > avail then
      G.ColWidths[n - 1] := Max(CS_Min_Col, G.ColWidths[n - 1] - (used - avail));
end;

procedure Fit_In(Owner_: TComponent);
var
  i: Integer;
  c: TComponent;
begin
  if Owner_ = nil then
      exit;
  for i := 0 to Owner_.ComponentCount - 1 do
    begin
      c := Owner_.Components[i];
      if c is TStringGrid then
          Fit_Grid(TStringGrid(c))
      else if c is TWinControl then
          { Panels hold the grids, so the search has to go one level deeper. }
          Fit_In(c);
    end;
end;

procedure TFit_Hook.Form_Resize(Sender: TObject);
begin
  if Sender is TForm then
      Fit_In(TForm(Sender));
end;

procedure Fit_Forms_On_Resize(F: TForm);
begin
  if F = nil then
      exit;
  F.OnResize := @GHook.Form_Resize;
  Fit_In(F);
end;

procedure Grid_Rows(G: TStringGrid; Data_Rows: Integer);
begin
  if G = nil then
      exit;
  if Data_Rows < 0 then
      Data_Rows := 0;
  G.RowCount := Data_Rows + 1;
  { Park the cursor on the header so no empty row is left highlighted. }
  if Data_Rows = 0 then
      G.Row := 0;
  { Enough rows to need a vertical scrollbar means the client area just got
    narrower; refit so the columns do not spill into a horizontal bar. }
  Fit_Grid(G);
end;

initialization
  GHook := TFit_Hook.Create;

finalization
  FreeAndNil(GHook);

end.

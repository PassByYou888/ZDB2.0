unit _1286_Ui;

{ Screen dressing shared by every window of the system.

  The grids are authored in the .dfm at one design width. A window that ends up
  a different size - another DPI, or a frame the user dragged wider - would
  otherwise leave a white band on the right of the last column or, worse, hide
  that column under the side panel. Rather than tune numbers per form, each form
  calls Fit_Forms_On_Resize(Self) once and the columns then keep their relative
  weights at whatever width the grid is given.

  Only geometry is touched here; no control is created, so the layout stays in
  the .dfm where a human can edit it. }

{ Port note: Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL. The body is
  unchanged; only the unit names are the LCL ones. }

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

{ Rescale the columns of G so that together they fill its client area. The
  original widths act as weights, so a date column stays narrow and a name
  column stays wide. }
procedure Fit_Grid(G: TStringGrid);

{ Fit every grid owned by F now, and again whenever F is resized. Call once,
  normally at the end of FormCreate. }
procedure Fit_Forms_On_Resize(F: TForm);

implementation

uses
  SysUtils, Math;

const
  { Below this a column shows one clipped glyph, which is worse than a scroll bar. }
  CS_Min_Col = 28;

var
  { Created once in initialization and freed in finalization, so the event each
    form holds on to stays valid for as long as the form does. }
  GHook: TFit_Hook;

procedure Fit_Grid(G: TStringGrid);
var
  widths: array of Integer;
  i, n, sum_w, avail, used, w: Integer;
  acc: Double;
begin
  if G = nil then
      exit;
  n := G.ColCount;
  if n <= 0 then
      exit;
  { A grid that is not on screen yet has no usable width; the next resize will
    call again, and FormShow fits it a second time anyway. }
  avail := G.ClientWidth - 2;
  if avail < CS_Min_Col * 2 then
      exit;

  SetLength(widths, n);
  sum_w := 0;
  for i := 0 to n - 1 do
    begin
      widths[i] := G.ColWidths[i];
      if widths[i] < CS_Min_Col then
          widths[i] := CS_Min_Col;
      Inc(sum_w, widths[i]);
    end;
  if sum_w <= 0 then
      exit;

  used := 0;
  acc := 0;
  for i := 0 to n - 1 do
    begin
      acc := acc + widths[i] * avail / sum_w;
      w := Round(acc) - used;
      if w < CS_Min_Col then
          w := CS_Min_Col;
      G.ColWidths[i] := w;
      Inc(used, w);
    end;

  { Rounding can leave the total a few pixels short of the client area, so the
    last column takes up the slack and the grid ends flush with its panel. }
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

initialization
  GHook := TFit_Hook.Create;

finalization
  FreeAndNil(GHook);

end.

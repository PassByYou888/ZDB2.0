program _1281_Production_Order;

{ Demo 1281: a production order desk - BOM, work order release, material issue
  and reporting, in the order a shop floor uses them.

  The desk exists to show the four rules a shop gets wrong: the requirement is
  exploded from the BOM at release and frozen on the order; every level carries
  a 2% loss rounded up; issue is capped at requirement plus 5% and a breach is
  refused as a whole; reporting accumulates plan, good and scrap, and the order
  closes on reported quantity rather than on good quantity.

  Switches; the demo also runs with none of them.
    -selftest    rebuild <exe>_data\selftest and check every figure the rules claim
    -shots DIR   click the five pages; one PNG per state
    -size WxH    open at this window size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  ProdMain in 'ProdMain.pas' {ProdForm};

var
  dir, shots: string;
  i, p_, w_, h_: Integer;
  s_: string;

begin
  Application.Initialize;
  Application.Title := 'Inventory and Trade';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));

  { Headless: the same core the buttons use, no window, exit code = failures. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-selftest') then
    begin
      ExitCode := Spec_Self_Test(dir + C_Data_Dir + '\selftest');
      Exit;
    end;

  w_ := 0;
  h_ := 0;
  shots := '';
  for i := 1 to ParamCount do
    if SameText(ParamStr(i), '-shots') and (i < ParamCount) then
        shots := ParamStr(i + 1)
    else if SameText(ParamStr(i), '-size') and (i < ParamCount) then
      begin
        s_ := ParamStr(i + 1);
        p_ := Pos('x', LowerCase(s_));
        if p_ > 0 then
          begin
            w_ := StrToIntDef(Copy(s_, 1, p_ - 1), 0);
            h_ := StrToIntDef(Copy(s_, p_ + 1, MaxInt), 0);
          end;
      end;

  Application.CreateForm(TProdForm, ProdForm);
  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if (w_ >= 800) and (h_ >= 600) then
    begin
      ProdForm.Width := w_;
      ProdForm.Height := h_;
    end;
  ProdForm.Show;
  ProdForm.Update;
  Application.ProcessMessages;
  Sleep(600);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      ProdForm.Capture_Tour(shots);
      ExitCode := 0;
      Exit;
    end;

  repeat
    try
      Application.HandleMessage;
    except
      Application.HandleException(nil);
    end;
  until Application.Terminated;
end.

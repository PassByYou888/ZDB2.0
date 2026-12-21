program _1264_Batch_Price_Transaction;

{ Demo 1264: a forty row price file with three bad rows, applied all-or-nothing.

  Two buttons carry the whole argument. The strict one stops at the first refused
  row and rolls back the twenty-nine writes made before it; the loose one skips
  the refusals and commits the rest, which is what an operator does after reading
  the report.

  Switches; the demo also runs with none of them.
    -selftest    run the core checks into <exe>_data\selftest and exit
    -shots DIR   click seed, strict, loose, loose again; one PNG per state
    -size WxH    open at this window size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  PriceMain in 'PriceMain.pas' {PriceForm};

var
  dir, shots: string;
  i, p_, w_, h_: Integer;
  s_: string;

begin
  Application.Initialize;
  Application.Title := 'Batch Price';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));

  { Headless: the same core the buttons use, no window, exit code = failures. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-selftest') then
    begin
      ExitCode := Price_Self_Test(dir + CS_Data_Folder + '\selftest');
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

  PriceForm := TPriceForm.CreateNew(Application);
  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if (w_ >= 800) and (h_ >= 600) then
    begin
      PriceForm.Width := w_;
      PriceForm.Height := h_;
    end;
  PriceForm.Show;
  PriceForm.Update;
  Application.ProcessMessages;
  Sleep(600);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      PriceForm.Capture_Tour(shots);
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

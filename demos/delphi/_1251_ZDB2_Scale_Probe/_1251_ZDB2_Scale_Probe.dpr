program _1251_ZDB2_Scale_Probe;

{ Demo 1251: how far does one table actually go?

  The console probe this replaces measured the same six curves and printed them
  to a prompt. The numbers only mean something next to each other, so they are
  on screen here: one row per measurement, throughput derived from the two
  numbers it was timed from, and the raw log kept beside it.

  Switches; the demo also runs with none of them.
    -selftest    rebuild <exe>_data\selftest and check every page's numbers
    -shots DIR   click the six pages, then a narrow window; one PNG per state
    -size WxH    open at this window size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  ScaleMain in 'ScaleMain.pas' {ScaleForm};

var
  dir, shots: string;
  i, p_, w_, h_: Integer;
  s_: string;

begin
  Application.Initialize;
  Application.Title := 'ZDB2 Scale Probe';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));

  { Headless: the same pages the buttons run, no window, exit code = failures. }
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

  ScaleForm := TScaleForm.CreateNew(Application);
  if (w_ >= 800) and (h_ >= 600) then
    begin
      ScaleForm.Width := w_;
      ScaleForm.Height := h_;
    end;
  ScaleForm.Show;
  ScaleForm.Update;
  Application.ProcessMessages;
  Sleep(600);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      ScaleForm.Capture_Tour(shots);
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

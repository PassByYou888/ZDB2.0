program _1270_ZDB2_Tool;

{ Demo 1270: the command line tool, moved into a window.

  The console program lives in Z.ZDB2.Tool.CLI and stays three lines thin; this
  window drives the same entry point and keeps the transcript on screen, so the
  exit code and the two output streams are visible instead of described.

  Switches; the demo also runs with none of them.
    -selftest    rebuild <exe>_data\selftest and check the command line contract
    -shots DIR   click the five pages and the live prompt; one PNG per state
    -size WxH    open at this window size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  ToolMain in 'ToolMain.pas' {ToolForm};

var
  dir, shots: string;
  i, p_, w_, h_: Integer;
  s_: string;

begin
  Application.Initialize;
  Application.Title := 'ZDB2 Tool';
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

  ToolForm := TToolForm.CreateNew(Application);
  if (w_ >= 800) and (h_ >= 600) then
    begin
      ToolForm.Width := w_;
      ToolForm.Height := h_;
    end;
  ToolForm.Show;
  ToolForm.Update;
  Application.ProcessMessages;
  Sleep(600);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      ToolForm.Capture_Tour(shots);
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

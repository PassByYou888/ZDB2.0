program _1252_ZDB2_Crash_Test;

{ Demo 1252: what actually survives a crash.

  The console probe this replaces wrote rows, killed itself with a fault hook and
  then reopened the folder from a prompt. All three steps are in the window now:
  the parent writes, a child process dies inside a checkpoint, the parent reopens
  and reports what is left. Two more pages do the same for a corrupted copy of
  the store and for a second writer on the same folder.

  Switches; the demo also runs with none of them.
    -selftest     rebuild <exe>_data\selftest and check every experiment
    -shots DIR    click the six pages, then a narrow window; one PNG per state
    -size WxH     open at this window size first, so the anchors can be proved

  Private switches the demo uses on itself, not for people:
    -writer DIR   write rows into DIR with a checkpoint every 40, forever; the
                  parent kills this process to make the power cut real
    -writer-at DIR MODE COUNT
                  the same writer, but the library kills it itself at the
                  COUNT-th checkpoint publish, in the way MODE says. A wall clock
                  kill lands wherever it lands; this one lands where the test
                  wants it, which is what makes the result repeatable
    -lock DIR     try to open DIR while the parent holds it; exit 1 if refused

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  CrashMain in 'CrashMain.pas' {CashForm};

var
  dir, shots: string;
  i, p_, w_, h_: Integer;
  s_: string;

begin
  Application.Initialize;
  Application.Title := 'ZDB2 Crash Test';

  { Child processes first: they must not build a window or a data folder. }
  if (ParamCount >= 2) and SameText(ParamStr(1), '-writer') then
    begin
      ExitCode := Child_Writer(ParamStr(2));
      Exit;
    end;
  if (ParamCount >= 4) and SameText(ParamStr(1), '-writer-at') then
    begin
      { Arm the library's own crash hook before anything touches the store: it
        reads the variable once and caches it, so this has to happen first. }
      SetEnvironmentVariable('ZDB2_FAULT_TORN',
        PChar(ParamStr(3) + ':' + ParamStr(4)));
      ExitCode := Child_Writer(ParamStr(2));
      Exit;
    end;
  if (ParamCount >= 2) and SameText(ParamStr(1), '-lock') then
    begin
      ExitCode := Child_Lock(ParamStr(2));
      Exit;
    end;

  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));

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

  CashForm := TCashForm.CreateNew(Application);
  if (w_ >= 800) and (h_ >= 600) then
    begin
      CashForm.Width := w_;
      CashForm.Height := h_;
    end;
  CashForm.Show;
  CashForm.Update;
  Application.ProcessMessages;
  Sleep(600);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      CashForm.Capture_Tour(shots);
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

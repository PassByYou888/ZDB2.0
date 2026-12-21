program _1252_ZDB2_Crash_Test;

{ Demo 1252: what actually survives a crash.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1252_ZDB2_Crash_Test\_1252_ZDB2_Crash_Test.dpr.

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

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  Interfaces, Forms, Controls, SysUtils,
  ZDB2Demo.Kit,
  _1252_ZDB2_Crash_Test_Main;

var
  shots: string;
  w, h: Integer;
  root: string;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'ZDB2 Crash Test';

  { Child processes first: they must not build a window or a data folder. }
  if (ParamCount >= 2) and SameText(ParamStr(1), '-writer') then
    begin
      ExitCode := Child_Writer(ParamStr(2));
      Halt(ExitCode);
    end;
  if (ParamCount >= 4) and SameText(ParamStr(1), '-writer-at') then
    begin
      { The child arms the library's own crash hook before anything touches the
        store: it reads the variable once and caches it, so this has to happen
        first. Passing the mode on the command line keeps the parent's own
        environment clean. }
      ExitCode := Child_Writer_At(ParamStr(2), ParamStr(3), ParamStr(4));
      Halt(ExitCode);
    end;
  if (ParamCount >= 2) and SameText(ParamStr(1), '-lock') then
    begin
      ExitCode := Child_Lock(ParamStr(2));
      Halt(ExitCode);
    end;

  root := Demo_Exe_Dir + C_Data_Dir;

  { Headless: the same core the buttons use, no window, exit code = failures. }
  if Demo_Has_Switch('-selftest') then
    begin
      Demo_Log_Reset;
      Demo_Log('selftest branch, root=' + root);
      try
        ExitCode := Spec_Self_Test(root + PathDelim + 'selftest');
        Demo_Log(Format('self test returned %d', [ExitCode]));
      except
        on E: Exception do
          begin
            Demo_Log('EXCEPTION ' + E.ClassName + ': ' + E.Message);
            ExitCode := 99;
          end;
      end;
      Halt(ExitCode);
    end;

  Application.CreateForm(TCashForm, CashForm);
  Demo_Log_Reset;

  if Demo_Size_Switch(w, h) then
    begin
      { The form's own constraints decide the real minimum, so a smaller request
        is clamped by the widgetset instead of being refused here. }
      if w >= 800 then
          CashForm.Width := w;
      if h >= 600 then
          CashForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      CashForm.Show;
      CashForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      CashForm.Capture_Tour(shots);
      CashForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

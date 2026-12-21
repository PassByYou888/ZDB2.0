program _1270_ZDB2_Tool;

{ Demo 1270: the command line tool, moved into a window.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1270_ZDB2_Tool\_1270_ZDB2_Tool.dpr.

  The console program lives in Z.ZDB2.Tool.CLI and stays three lines thin; this
  window drives the same entry point and keeps the transcript on screen, so the
  exit code and the two output streams are visible instead of described.

  Switches; the demo also runs with none of them.
    -selftest    rebuild <exe>_data\selftest and check the command line contract
    -shots DIR   click the five pages and the live prompt; one PNG per state
    -size WxH    open at this window size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  Interfaces, Forms, Controls, SysUtils,
  ZDB2Demo.Kit,
  _1270_ZDB2_Tool_Main;

var
  shots: string;
  w, h: Integer;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'ZDB2 Tool';

  { Headless: the same core the buttons use, no window, exit code = failures.
    An exception is a failure with its own code, never a silent zero. }
  if Demo_Has_Switch('-selftest') then
    begin
      Demo_Log_Reset;
      try
        ExitCode := Spec_Self_Test(Tool_Data_Root + PathDelim + 'selftest');
      except
        on E: Exception do
          begin
            Demo_Log('EXCEPTION ' + E.ClassName + ': ' + E.Message);
            ExitCode := 99;
          end;
      end;
      Demo_Log(Format('selftest failures=%d', [ExitCode]));
      Halt(ExitCode);
    end;

  Application.CreateForm(TToolForm, ToolForm);
  Demo_Log_Reset;

  if Demo_Size_Switch(w, h) then
    begin
      if w >= 800 then
          ToolForm.Width := w;
      if h >= 600 then
          ToolForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      ToolForm.Show;
      ToolForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      ToolForm.Capture_Tour(shots);
      ToolForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

program _1251_ZDB2_Scale_Probe;

{ Demo 1251: how far does one table actually go?

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1251_ZDB2_Scale_Probe\_1251_ZDB2_Scale_Probe.dpr.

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

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  Interfaces, Forms, Controls, SysUtils,
  ZDB2Demo.Kit,
  _1251_ZDB2_Scale_Probe_Main;

var
  shots: string;
  w, h: Integer;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'ZDB2 Scale Probe';

  { Headless: the same pages the buttons run, no window, exit code = failures.
    An exception is a failure with its own code, never a silent zero. }
  if Demo_Has_Switch('-selftest') then
    begin
      Demo_Log_Reset;
      try
        ExitCode := Spec_Self_Test(Scale_Data_Root + PathDelim + 'selftest');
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

  Application.CreateForm(TScaleForm, ScaleForm);
  Demo_Log_Reset;

  if Demo_Size_Switch(w, h) then
    begin
      if w >= 800 then
          ScaleForm.Width := w;
      if h >= 600 then
          ScaleForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      ScaleForm.Show;
      ScaleForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      ScaleForm.Capture_Tour(shots);
      ScaleForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

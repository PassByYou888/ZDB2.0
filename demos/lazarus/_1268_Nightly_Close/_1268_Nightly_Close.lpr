program _1268_Nightly_Close;

{ Demo 1268: the nightly close - a month end batch job written as a script.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1268_Nightly_Close\_1268_Nightly_Close.dpr.

  Switches; the demo also runs with none of them.
    -selftest    build the tables in <exe>_data\selftest and check the 17 claims
    -shots DIR   click the five buttons; one PNG per page plus the narrow width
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
  _1268_Nightly_Close_Main;

var
  shots: string;
  w, h: Integer;
  root: string;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'Nightly Close';
  root := Demo_Exe_Dir + '_1268_Nightly_Close_data';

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

  Application.CreateForm(TCloseForm, CloseForm);
  Demo_Log_Reset;

  if Demo_Size_Switch(w, h) then
    begin
      { The form's own constraints decide the real minimum, so a smaller request
        is clamped by the widgetset instead of being refused here. }
      if w >= 800 then
          CloseForm.Width := w;
      if h >= 600 then
          CloseForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      CloseForm.Show;
      CloseForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      CloseForm.Capture_Tour(shots);
      CloseForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

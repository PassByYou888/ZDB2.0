program _1263_Customer_Merge_Demo;

{ Demo 1263 - merging duplicate customers without deleting anything.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1263_Customer_Merge_Demo\_1263_Customer_Merge_Demo.dpr.

  As in the original, the program file owns the command line and the window unit
  owns the work, so the self test can run with no window at all.

  Switches; the demo also runs with none of them.
    -selftest    run the core checks into <exe>_selftest.log and exit, no window
    -shots DIR   click seed, find, merge, merge again; one PNG per state
    -size WxH    open at this size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}
  cthreads,
  {$ENDIF}
  Interfaces, Forms, Controls, SysUtils,
  ZDB2Demo.Kit,
  _1263_Customer_Merge_Main;

var
  shots: string;
  w, h: Integer;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := '重复客户合并';

  { Headless: the same core the buttons use, no window, exit code = failures.
    An exception is reported as a failure with its own exit code: a crash must
    never look like "0 failures" to a caller that only reads the exit code. }
  if Demo_Has_Switch('-selftest') then
    begin
      Demo_Log_Reset;
      try
        ExitCode := Merge_Self_Test(Merge_DB_Dir + PathDelim + 'selftest');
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

  Application.CreateForm(TMergeForm, MergeForm);
  Demo_Log_Reset;

  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if Demo_Size_Switch(w, h) then
    begin
      if w >= 800 then
          MergeForm.Width := w;
      if h >= 600 then
          MergeForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      MergeForm.Show;
      MergeForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      MergeForm.Capture_Tour(shots);
      MergeForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

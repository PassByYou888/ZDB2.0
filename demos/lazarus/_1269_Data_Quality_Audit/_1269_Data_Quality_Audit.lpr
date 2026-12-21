program _1269_Data_Quality_Audit;

{ Demo 1269: a data quality audit - find the dirty rows, then prove they are
  gone.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1269_Data_Quality_Audit\_1269_Data_Quality_Audit.dpr.

  Switches; the demo also runs with none of them.
    -selftest    rebuild <exe>_data\selftest and check every claim in the log
    -shots DIR   click the five buttons, one PNG per state, plus a layout report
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
  _1269_Data_Quality_Audit_Main;

var
  shots: string;
  w, h: Integer;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'Data Quality Audit';

  { Headless: the same core the buttons use, no window, exit code = failures.
    An exception is a failure with its own code, never a silent zero. }
  if Demo_Has_Switch('-selftest') then
    begin
      Demo_Log_Reset;
      Demo_Log('selftest branch, root=' + Audit_Data_Root);
      try
        ExitCode := Spec_Self_Test(Audit_Data_Root + PathDelim + 'selftest');
        Demo_Log(Format('self test returned %d', [ExitCode]));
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

  Application.CreateForm(TAuditForm, AuditForm);
  Demo_Log_Reset;

  if Demo_Size_Switch(w, h) then
    begin
      { The form's own constraints decide the real minimum, so a smaller request
        is clamped by the widgetset instead of being refused here. }
      if w >= 800 then
          AuditForm.Width := w;
      if h >= 600 then
          AuditForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      AuditForm.Show;
      AuditForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      AuditForm.Capture_Tour(shots);
      AuditForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

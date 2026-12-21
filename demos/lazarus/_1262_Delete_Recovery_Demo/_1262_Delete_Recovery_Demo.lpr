program _1262_Delete_Recovery_Demo;

{ Demo 1262: undo for the accident everybody has had - DELETE without WHERE.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1262_Delete_Recovery_Demo\_1262_Delete_Recovery_Demo.dpr.

  Switches; the demo also runs with none of them.
    -selftest    rebuild <exe>_data\selftest and check snapshot / delete / restore
    -shots DIR   click the three buttons, restore twice; one PNG per state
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
  _1262_Delete_Recovery_Demo_Main;

var
  shots: string;
  w, h: Integer;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'ZDB2 Delete Recovery';

  { Headless: the same core the buttons use, no window, exit code = failures.
    An exception is a failure with its own code, never a silent zero. }
  if Demo_Has_Switch('-selftest') then
    begin
      Demo_Log_Reset;
      Demo_Log('selftest branch, root=' + Rec_Data_Root);
      try
        ExitCode := Rec_Self_Test(Rec_Data_Root + PathDelim + 'selftest');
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

  Application.CreateForm(TRecoverForm, RecoverForm);
  Demo_Log_Reset;

  if Demo_Size_Switch(w, h) then
    begin
      if w >= 1000 then
          RecoverForm.Width := w;
      if h >= 700 then
          RecoverForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      RecoverForm.Show;
      RecoverForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      RecoverForm.Capture_Tour(shots);
      RecoverForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

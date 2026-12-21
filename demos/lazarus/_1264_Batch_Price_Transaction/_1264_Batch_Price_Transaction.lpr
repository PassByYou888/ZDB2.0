program _1264_Batch_Price_Transaction;

{ Demo 1264: a forty row price file with three bad rows, applied all-or-nothing.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1264_Batch_Price_Transaction\_1264_Batch_Price_Transaction.dpr.

  Two buttons carry the whole argument. The strict one stops at the first refused
  row and rolls back the writes made before it; the loose one skips the refusals
  and commits the rest, which is what an operator does after reading the report.

  Switches; the demo also runs with none of them.
    -selftest    run the core checks into <exe>_data\selftest and exit
    -shots DIR   click seed, strict, loose, loose again; one PNG per state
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
  _1264_Batch_Price_Transaction_Main;

var
  shots: string;
  w, h: Integer;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'Batch Price';

  { Headless: the same core the buttons use, no window, exit code = failures. }
  if Demo_Has_Switch('-selftest') then
    begin
      Demo_Log_Reset;
      try
        ExitCode := Price_Self_Test(Price_Data_Root + PathDelim + 'selftest');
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

  Application.CreateForm(TPriceForm, PriceForm);
  Demo_Log_Reset;

  if Demo_Size_Switch(w, h) then
    begin
      if w >= 800 then
          PriceForm.Width := w;
      if h >= 600 then
          PriceForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      PriceForm.Show;
      PriceForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      PriceForm.Capture_Tour(shots);
      PriceForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

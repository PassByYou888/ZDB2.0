program _1280_Inventory_Trade;

{ Demo 1280: a stock and trade book - purchase in, sales out, balance, margin.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1280_Inventory_Trade\_1280_Inventory_Trade.dpr.

  Switches; the demo also runs with none of them.
    -selftest    rebuild <exe>_data\selftest and check the three books reconcile
    -shots DIR   click the five pages; one PNG per state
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
  _1280_Inventory_Trade_Main;

var
  shots: string;
  w, h: Integer;
  root: string;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'Inventory and Trade';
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

  Application.CreateForm(TStockForm, StockForm);
  Demo_Log_Reset;

  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if Demo_Size_Switch(w, h) then
    begin
      if w >= 800 then
          StockForm.Width := w;
      if h >= 600 then
          StockForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      StockForm.Show;
      StockForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      StockForm.Capture_Tour(shots);
      StockForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

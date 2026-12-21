program _1265_Large_Table_Paging;

{ Demo 1265: browsing a hundred thousand rows without reading a hundred thousand
  rows.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1265_Large_Table_Paging\_1265_Large_Table_Paging.dpr.

  Switches; the demo also runs with none of them.
    -selftest    rebuild <exe>_data\selftest and check the paging behaviour
    -shots DIR   click the four pages; one PNG per state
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
  _1265_Large_Table_Paging_Main;

var
  shots: string;
  w, h: Integer;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'ZDB2 Large Table Paging';

  { Headless: the same pages the buttons use, no window, exit code = failures.
    The 100000 row seed makes this the slowest self test in the set, which is
    why the store is reused when it is already complete. }
  if Demo_Has_Switch('-selftest') then
    begin
      Demo_Log_Reset;
      try
        ExitCode := Paging_Self_Test(Paging_Data_Root + PathDelim + 'selftest');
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

  Application.CreateForm(TPagingForm, PagingForm);
  Demo_Log_Reset;

  if Demo_Size_Switch(w, h) then
    begin
      if w >= 1000 then
          PagingForm.Width := w;
      if h >= 700 then
          PagingForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      PagingForm.Show;
      PagingForm.Update;
      Application.ProcessMessages;
      { The first read is deferred to a timer tick; without this wait the tour
        would photograph the "opening" card and call it page 1. }
      Sleep(1200);
      Application.ProcessMessages;
      PagingForm.Capture_Tour(shots);
      PagingForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

program _1282_Receivable_Payable;

{ Demo 1282: a receivables desk - invoices, receipts, allocation and ageing.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1282_Receivable_Payable\_1282_Receivable_Payable.dpr.

  Three things a totals grid cannot show: a receipt is allocated to invoices
  oldest due date first and written down per invoice; a receipt larger than
  everything outstanding becomes a prepayment instead of a negative invoice;
  ageing runs from the due date against an as-of date, not from the invoice date.

  Switches; the demo also runs with none of them.
    -selftest    rebuild <exe>_data\selftest and check every balance the pages claim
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
  _1282_Receivable_Payable_Main;

var
  shots: string;
  w, h: Integer;
  root: string;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'Receivables and Payables';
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

  Application.CreateForm(TArApForm, ArApForm);
  Demo_Log_Reset;

  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if Demo_Size_Switch(w, h) then
    begin
      if w >= 800 then
          ArApForm.Width := w;
      if h >= 600 then
          ArApForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      ArApForm.Show;
      ArApForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      ArApForm.Capture_Tour(shots);
      ArApForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

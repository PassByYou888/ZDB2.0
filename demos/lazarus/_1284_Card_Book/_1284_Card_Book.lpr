program _1284_Card_Book;

{ Demo 1284: a business card book, and the relation behind every card.

  Lazarus/FPC entry point, ported from
  S:\ZDB2_Demo\_1284_Card_Book\_1284_Card_Book.dpr.

  Switches; the demo also runs with none of them.
    -selftest    rebuild the sample store in <exe>_data\selftest and check it
    -shots DIR   seed, search, move, duplicate check, export; one PNG each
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
  _1284_Card_Book_Main;

var
  shots: string;
  w, h: Integer;
  root: string;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  Application.Initialize;
  Application.Title := 'Card Book';
  root := Demo_Exe_Dir + CS_Data_Folder;

  { Headless: the same core the buttons use, no window, exit code = failures. }
  if Demo_Has_Switch('-selftest') then
    begin
      Demo_Log_Reset;
      Demo_Log('selftest branch, root=' + root);
      try
        ExitCode := Card_Self_Test(root + PathDelim + 'selftest');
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

  Demo_Log_Reset;
  Demo_Log('creating form');
  Application.CreateForm(TCardBookForm, CardBookForm);
  Demo_Log('form created');

  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if Demo_Size_Switch(w, h) then
    begin
      if w >= 800 then
          CardBookForm.Width := w;
      if h >= 600 then
          CardBookForm.Height := h;
    end;

  shots := Demo_Shots_Switch;
  if shots <> '' then
    begin
      CardBookForm.Show;
      CardBookForm.Update;
      Application.ProcessMessages;
      Sleep(400);
      Application.ProcessMessages;
      CardBookForm.Capture_Tour(shots);
      CardBookForm.Hide;
      Halt(0);
    end;

  Application.Run;
end.

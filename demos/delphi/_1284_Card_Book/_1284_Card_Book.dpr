program _1284_Card_Book;

{ Demo 1284: a card book that keeps the relation, not just the number.

  Five steps: create the tables and seed twelve cards, search for a card, move a
  person to a new company, run the duplicate rule, export vCard. The move is the
  interesting one: the card row keeps only "where this person is now", and the
  company he is leaving becomes a row in the relation table, so today's org and
  yesterday's history are two different facts stored in two different places.

  Switches; the demo also runs with none of them.
    -selftest    run the core checks into <exe>_data and exit, without a window
    -shots DIR   click seed, search, move, duplicate check, export; one PNG each
    -size WxH    open at this window size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  CardMain in 'CardMain.pas' {CardBookForm};

var
  dir, shots: string;
  i, p_, w_, h_: Integer;
  s_: string;

begin
  Application.Initialize;
  Application.Title := 'Card Book';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));

  { Headless: the same core the buttons use, no window, exit code = failures. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-selftest') then
    begin
      ExitCode := Card_Self_Test(dir + CS_Data_Folder + '\selftest');
      Exit;
    end;

  w_ := 0;
  h_ := 0;
  shots := '';
  for i := 1 to ParamCount do
    if SameText(ParamStr(i), '-shots') and (i < ParamCount) then
        shots := ParamStr(i + 1)
    else if SameText(ParamStr(i), '-size') and (i < ParamCount) then
      begin
        s_ := ParamStr(i + 1);
        p_ := Pos('x', LowerCase(s_));
        if p_ > 0 then
          begin
            w_ := StrToIntDef(Copy(s_, 1, p_ - 1), 0);
            h_ := StrToIntDef(Copy(s_, p_ + 1, MaxInt), 0);
          end;
      end;

  CardBookForm := TCardBookForm.CreateNew(Application);
  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if (w_ >= 800) and (h_ >= 600) then
    begin
      CardBookForm.Width := w_;
      CardBookForm.Height := h_;
    end;
  CardBookForm.Show;
  CardBookForm.Update;
  Application.ProcessMessages;
  Sleep(600);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      CardBookForm.Capture_Tour(shots);
      ExitCode := 0;
      Exit;
    end;

  repeat
    try
      Application.HandleMessage;
    except
      Application.HandleException(nil);
    end;
  until Application.Terminated;
end.

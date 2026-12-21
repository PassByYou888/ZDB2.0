program _1285_PSS_Workbench;

{ Demo 1285: a purchase / sales / stock workbench that is meant to be used.

  Everything the window does goes through one posting routine, so the four books
  (goods in, goods out, goods left, money owed) cannot drift apart. A mistake is
  undone by a red document, never by deleting a row, and the average cost is
  derived from quantity and value instead of being typed.

  Switches; the demo also runs with none of them.
    -selftest    rebuild the book in <exe>_data\selftest and check every number
    -shots DIR   click the five pages; one PNG per state
    -size WxH    open at this window size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\..\dep\Z.Define.inc}

uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  PssMain in 'PssMain.pas' {PssForm}, Z.Err;

var
  dir, shots: string;
  i, p_, w_, h_: Integer;
  s_: string;

begin
  Application.Initialize;
  Install_Error_Handler;
  Application.Title := 'Purchase Sales Stock';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));

  { Headless: the same core the buttons use, no window, exit code = failures. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-selftest') then
    begin
      ExitCode := Pss_Self_Test(dir + CS_Data_Folder + '\selftest');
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

  PssForm := TPssForm.CreateNew(Application);
  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if (w_ >= 800) and (h_ >= 600) then
    begin
      PssForm.Width := w_;
      PssForm.Height := h_;
    end;
  PssForm.Show;
  PssForm.Update;
  Application.ProcessMessages;
  Sleep(600);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      PssForm.Capture_Tour(shots);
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

program _1262_Delete_Recovery_Demo;

{ Demo 1262: deleting a thousand rows and getting them back.

  The window has three buttons because the story has three steps: seed, delete,
  restore. The core (snapshot, delete, restore) lives in RecoverMain.pas and is
  driven headlessly by -selftest, so the same code the buttons call is under test.

  Switches; the demo also runs with none of them.
    -selftest    run the core checks into <exe>_data and exit, without a window
    -shots DIR   click seed, delete, restore, restore again; one PNG per state
    -size WxH    open at this window size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  RecoverMain in 'RecoverMain.pas' {RecoverForm};

var
  dir, shots: string;
  i, p_, w_, h_: Integer;
  s_: string;

begin
  Application.Initialize;
  Application.Title := 'Delete and Recovery';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));

  { Headless: the same core the buttons use, no window, exit code = failures. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-selftest') then
    begin
      ExitCode := Rec_Self_Test(dir + CS_Data_Folder + '\selftest');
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

  RecoverForm := TRecoverForm.CreateNew(Application);
  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if (w_ >= 800) and (h_ >= 600) then
    begin
      RecoverForm.Width := w_;
      RecoverForm.Height := h_;
    end;
  RecoverForm.Show;
  RecoverForm.Update;
  Application.ProcessMessages;
  Sleep(600);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      RecoverForm.Capture_Tour(shots);
      ExitCode := 0;
      Exit;
    end;

  { The pump is written out because Application.Run needs MainForm, which is read
    only outside the VCL. Closing the window ends the loop. }
  repeat
    try
      Application.HandleMessage;
    except
      Application.HandleException(nil);
    end;
  until Application.Terminated;
end.

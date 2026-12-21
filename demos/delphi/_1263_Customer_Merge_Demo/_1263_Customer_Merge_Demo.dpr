program _1263_Customer_Merge_Demo;

{ Demo 1263: merging duplicate customers without deleting anything.

  Three buttons, three steps: seed, find the duplicates, merge them. A merged row
  is not deleted, it is pointed at its master, which is what makes the operation
  reversible by hand if a rule turns out to be wrong.

  Switches; the demo also runs with none of them.
    -selftest    run the core checks into <exe>_data and exit, without a window
    -shots DIR   click seed, find, merge, merge again; one PNG per state
    -size WxH    open at this window size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  MergeMain in 'MergeMain.pas' {MergeForm};

var
  dir, shots: string;
  i, p_, w_, h_: Integer;
  s_: string;

begin
  Application.Initialize;
  Application.Title := 'Customer Merge';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));

  { Headless: the same core the buttons use, no window, exit code = failures. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-selftest') then
    begin
      ExitCode := Merge_Self_Test(dir + CS_Data_Folder + '\selftest');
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

  MergeForm := TMergeForm.CreateNew(Application);
  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if (w_ >= 800) and (h_ >= 600) then
    begin
      MergeForm.Width := w_;
      MergeForm.Height := h_;
    end;
  MergeForm.Show;
  MergeForm.Update;
  Application.ProcessMessages;
  Sleep(600);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      MergeForm.Capture_Tour(shots);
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

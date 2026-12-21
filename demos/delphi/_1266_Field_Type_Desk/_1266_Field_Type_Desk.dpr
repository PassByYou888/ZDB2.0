program _1266_Field_Type_Desk;

{ Demo 1266: what a column type stores, and what NULL means.

  One quotation, ten columns, and for each column the value written next to the
  value read back. The disagreements are the lesson: CURRENCY keeps cents,
  DOUBLE drifts, an empty string is not NULL, a memo is not a string column, and
  an over-long value is refused on one write path and silently cut on the other.

  Switches; the demo also runs with none of them.
    -selftest    rebuild the sample table in <exe>_data\selftest and check it
    -shots DIR   click build, compare, null, refuse, big; one PNG per state
    -size WxH    open at this window size first, so the anchors can be proved

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  Winapi.Windows,
  System.SysUtils,
  Vcl.Forms,
  FieldMain in 'FieldMain.pas' {FieldForm};

var
  dir, shots: string;
  i, p_, w_, h_: Integer;
  s_: string;

begin
  Application.Initialize;
  Application.Title := 'Field Type Desk';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));

  { Headless: the same core the buttons use, no window, exit code = failures. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-selftest') then
    begin
      ExitCode := Spec_Self_Test(dir + C_Data_Dir + '\selftest');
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

  FieldForm := TFieldForm.CreateNew(Application);
  { Sized before it is shown: laid out at the target size once, then the anchors
    do the rest, and the form's constraints cap the smallest legal size. }
  if (w_ >= 800) and (h_ >= 600) then
    begin
      FieldForm.Width := w_;
      FieldForm.Height := h_;
    end;
  FieldForm.Show;
  FieldForm.Update;
  Application.ProcessMessages;
  Sleep(600);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      FieldForm.Capture_Tour(shots);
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

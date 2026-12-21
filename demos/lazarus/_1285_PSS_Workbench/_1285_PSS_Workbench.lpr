program _1285_PSS_Workbench;

{ Port of S:\ZDB2_Demo\_1285_PSS_Workbench (Delphi 13 / VCL) to Lazarus 4.8 /
  FPC 3.2.2 / LCL.

  The Delphi original created the form with CreateNew and then pumped messages by
  hand, because its .dfm was streamed explicitly. LCL owns the message pump and
  the interface is a real .lfm, so this project file is the ordinary
  Application.CreateForm shape.

  Switches (the demo also runs with none of them):
    -selftest   rebuild the book in <exe>_data\selftest, check every number,
                write <exe>_data\selftest\..._selftest.log and exit with the
                number of failed checks as the exit code
    -shots DIR  click the four pages, write one PNG per state plus _shots.log and
                _layout.log into DIR, then exit
    -size WxH   open at this window size, so the anchors can be proved }

{$mode objfpc}{$H+}

uses
  SysUtils, Interfaces, Forms, Dialogs,
  Z.PascalStrings, ZDB2Demo.Kit,
  _1285_PSS_Workbench_Main;

{ A demo that dies on start up is worse than one that refuses to start: this hook
  puts the exception next to the exe instead of leaving it in the event log. It is
  a class because Application.OnException wants a method pointer. }
type
  TCrash_Log = class
    procedure Handle(Sender: TObject; E: Exception);
    procedure Write_Line(const S: string);
  end;

procedure TCrash_Log.Write_Line(const S: string);
var
  f: TextFile;
  path: string;
begin
  try
    path := ExtractFilePath(ParamStr(0)) + '_1285_PSS_Workbench_crash.log';
    AssignFile(f, path);
    if FileExists(path) then
        Append(f)
    else
        Rewrite(f);
    try
      WriteLn(f, FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + ' ' + S);
    finally
      CloseFile(f);
    end;
  except
    { logging must never mask the original failure }
  end;
end;

procedure TCrash_Log.Handle(Sender: TObject; E: Exception);
begin
  Write_Line(E.ClassName + ': ' + E.Message);
end;

var
  hooks: TCrash_Log;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  { The headless run never creates a window: the core is the same code the buttons
    call, so a green self test means the book works, not that a window opened. }
  if Demo_Has_Switch('-selftest') then
    begin
      ExitCode := Pss_Self_Test(Demo_Exe_Dir + CS_Data_Folder + '\selftest');
      Exit;
    end;

  { -shots is meant to be repeatable: the guided tour posts real documents, so a
    second run would show 15 documents instead of the seeded 12 and the PNGs
    would no longer be comparable. Start this mode from an empty book; the
    interactive mode keeps whatever the user already has. }
  if Demo_Has_Switch('-shots') then
    Demo_Delete_Tree(Demo_Exe_Dir + CS_Data_Folder);

  hooks := TCrash_Log.Create;
  Application.Initialize;
  Application.Title := '进销存工作台';
  Application.OnException := @hooks.Handle;
  try
    Application.CreateForm(TPssForm, PssForm);
    Application.Run;
  finally
    hooks.Free;
  end;
end.

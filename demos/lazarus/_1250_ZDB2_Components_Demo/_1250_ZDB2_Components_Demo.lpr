program _1250_ZDB2_Components_Demo;

{ Port of S:\ZDB2_Demo\_1250_ZDB2_Components_Demo (Delphi 13 / VCL) to Lazarus 4.8 /
  FPC 3.2.2 / LCL.

  Delphi original built the window through CreateNew plus a hand written message
  pump, because its form was streamed by hand. LCL owns the message pump, and the
  port keeps the interface in _1250_ZDB2_Components_Demo_Main.lfm (designed, not
  built by code), so the project file is the ordinary Application.CreateForm shape.

  The two things the project file still owns:
    -writer <dir>  the child process of page 7. It has to run before any window or
                   widgetset message pump exists, exactly as in the original.
    crash.log      a start up failure is written next to the exe instead of being
                   left to the event log only. }

{$mode objfpc}{$H+}

uses
  SysUtils, Interfaces, Forms, Dialogs,
  ZDB2Demo.Kit,
  _1250_ZDB2_Components_Demo_Main;


type
  { A demo that dies silently is worse than one that does not start: this hook puts
    a start up failure into crash.log next to the exe. It is a class so the routine
    can be handed to Application.OnException, which wants a method pointer. }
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
    path := ExtractFilePath(ParamStr(0)) + '_1250_ZDB2_Components_Demo_crash.log';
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
  i: Integer;

begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  { -writer <dir> is the child of the power page: it writes until somebody ends the
    process, so it must run before any window or message pump exists. }
  for i := 1 to ParamCount - 1 do
    if SameText(ParamStr(i), '-writer') then
      begin
        ExitCode := Run_Writer_Mode(ParamStr(i + 1));
        Exit;
      end;

  hooks := TCrash_Log.Create;
  Application.Initialize;
  Application.Title := 'ZDB2 组件包演示';
  Application.OnException := @hooks.Handle;
  try
    Application.CreateForm(TZDB2DemoForm, ZDB2DemoForm);
    Application.Run;
  finally
    hooks.Free;
  end;
end.

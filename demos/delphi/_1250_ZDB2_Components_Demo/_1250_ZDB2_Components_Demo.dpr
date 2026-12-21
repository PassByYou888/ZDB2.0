program _1250_ZDB2_Components_Demo;

{ Interactive demo for the ZDB2 component packages (ZDB2Components).

  Built from the component package, not around it: the dataset tab owns a real
  TZDB2DataSet, and every other tab drives the same relational layer through the
  units the package installs. See ZDB2DemoMain.pas for the per-tab purpose and the
  exact click path. }

{$I ..\..\..\dep\Z.Define.inc}
uses
  System.SysUtils, System.Classes,
  Vcl.Forms, Vcl.Dialogs,
  ZDB2DemoMain in 'ZDB2DemoMain.pas' {ZDB2DemoForm};


{ The project resource carries the application icon and version block. The form is
  compiled into its own unit by the form resource directive there; nothing else is
  linked here, so a command line build and an IDE build give the same binary. }
{$R *.res}

type
  { A demo that dies silently is worse than one that does not start: these hooks
    put a start up failure into crash.log next to the exe instead of leaving it
    only in the Windows event log. It is a class so the routine can be handed to
    Application.OnException, which wants a method pointer. }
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
    path := ExtractFilePath(ParamStr(0)) + 'crash.log';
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
  fatal: string;
  i: Integer;

begin
  { -writer <dir> is the child of the power page: it writes until somebody ends
    the process, so it must run before any window or message pump exists. }
  for i := 1 to ParamCount - 1 do
    if SameText(ParamStr(i), '-writer') then
      begin
        ExitCode := Run_Writer_Mode(ParamStr(i + 1));
        Exit;
      end;

  hooks := TCrash_Log.Create;
  Application.Initialize;
  Application.MainFormOnTaskbar := True;
  Application.Title := 'ZDB2 Components Demo';
  Application.OnException := hooks.Handle;
  try
    { CreateNew, not CreateForm: the whole user interface is built in the form's
      constructor, so the exe does not depend on a form resource being packed the
      same way the IDE packs it. The .dfm stays next to the unit, which is what the
      IDE opens when the demo is looked at at design time. }
    ZDB2DemoForm := TZDB2DemoForm.CreateNew(Application);
    ZDB2DemoForm.Show;
  except
    on E: Exception do
      begin
        fatal := E.ClassName + ': ' + E.Message;
        hooks.Write_Line('startup ' + fatal);
      end;
  end;
  if fatal <> '' then
    begin
      ShowMessage('启动失败：' + fatal);
      ExitCode := 1;
      Exit;
    end;
  { Application.Run pumps messages only when Application.MainForm is set, and that
    property is read-only outside the VCL, so the pump is written out here instead.
    The form terminates the app from its OnClose handler. }
  repeat
    try
      Application.HandleMessage;
    except
      Application.HandleException(nil);
    end;
  until Application.Terminated;
end.

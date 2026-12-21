program _1287_MRP_Pro;

{ 生产制造管理系统 — production planning and manufacturing, at the same level as
  the purchase/sales/stock book next door.

  The book lives in a folder beside the exe and nowhere else: copy the exe and
  its folder to another machine and the same orders open. Every number on screen
  comes from a posted document, so a plan, a report of work done and a stock
  balance can always be traced back to the paper that caused them.

  Switches (none is needed to use the program):
    -selftest [DIR]  build a scratch book under <exe>_data\selftest, run a full
                     make cycle and check every number; exit code is the number
                     of failed assertions
    -shots DIR       open every window once, save one PNG per window, quit }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\..\dep\Z.Define.inc}

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Vcl.Forms,
  Z.Busy, Z.Err,
  _1287_Core in '_1287_Core.pas',
  _1287_Ui in '_1287_Ui.pas',
  _1287_Mat in '_1287_Mat.pas' {Mat_Form},
  _1287_Wc in '_1287_Wc.pas' {Wc_Form},
  _1287_Bom in '_1287_Bom.pas' {Bom_Form},
  _1287_Route in '_1287_Route.pas' {Route_Form},
  _1287_MoNew in '_1287_MoNew.pas' {MoNew_Form},
  _1287_MoExec in '_1287_MoExec.pas' {MoExec_Form},
  _1287_Plan in '_1287_Plan.pas' {Plan_Form},
  _1287_Doc in '_1287_Doc.pas' {Doc_Form},
  _1287_Cost in '_1287_Cost.pas' {Cost_Form},
  _1287_Rep in '_1287_Rep.pas' {Rep_Form},
  _1287_Qc in '_1287_Qc.pas' {Qc_Form},
  _1287_Sub in '_1287_Sub.pas' {Sub_Form},
  _1287_Trace in '_1287_Trace.pas' {Trace_Form},
  _1287_Board in '_1287_Board.pas' {Board_Form},
  _1287_Cop in '_1287_Cop.pas' {Cop_Form},
  _1287_Main in '_1287_Main.pas' {Main_Form},
  _1287_Seed in '_1287_Seed.pas';

var
  dir, shots, st_dir, book, boot_log: string;
  ok_seed: Boolean;
  msg_seed: string;
  nm, no_, nq, ns: Integer;
  fg_seed: Double;

  { A startup trail that depends on nothing else being initialised; it is how a
    run that dies before the first window shows where it died. }
  procedure Mark(const S: string);
  begin
    if boot_log = '' then
        exit;
    try
      TFile.AppendAllText(boot_log, S + #13#10, TEncoding.UTF8);
    except
    end;
  end;

begin
  Application.Initialize;
  Install_Error_Handler;
  Application.Title := '生产制造管理系统';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  shots := '';
  book := Book_Dir;

  if (ParamCount >= 1) and SameText(ParamStr(1), '-selftest') then
    begin
      if ParamCount >= 2 then
          st_dir := ParamStr(2)
      else
          st_dir := dir + CS_Data_Folder + '_selftest';
      boot_log := dir + CS_Prefix + '_selftest_boot.log';
      Mark('selftest start');
      Mark('dir ' + st_dir);
      Halt(Mrp_Self_Test(st_dir, dir + CS_Prefix + '_selftest.log'));
    end;

  if (ParamCount >= 2) and SameText(ParamStr(1), '-gateshot') then
    begin
      Application.MainFormOnTaskbar := True;
      Application.CreateForm(TMain_Form, Main_Form);
      Main_Form.Show;
      Application.ProcessMessages;
      Main_Form.Gate_Shot(ParamStr(2));
      Book_Session_Close;
      FreeAndNil(Main_Form);
      ExitCode := 0;
      Exit;
    end;
  if (ParamCount >= 1) and SameText(ParamStr(1), '-shots') then
    begin
      if ParamCount >= 2 then
          shots := ParamStr(2)
      else
          shots := dir + 'shots';
      Busy_Mute(True);
      boot_log := dir + CS_Prefix + '_shots_boot.log';
      Mark('shots start');
      ForceDirectories(shots);
      if ParamCount >= 3 then
          book := ParamStr(3)
      else
          book := Book_Dir;
      Mark('book ' + book);
    end;

  { The demonstration book, built headless: the same code the console button
    runs, so a seeding fault surfaces here before a hand touches the mouse. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-seedtest') then
    begin
      if ParamCount >= 2 then
          st_dir := ParamStr(2)
      else
          st_dir := dir + CS_Data_Folder + '\seedtest';
      if DirectoryExists(st_dir) then
          Clear_Book(st_dir, boot_log);
      ok_seed := Seed_Two_Months(st_dir, 60, nil, msg_seed, boot_log);
      if ok_seed then
          ok_seed := Seed_Count(st_dir, nm, no_, nq, ns, fg_seed, boot_log);
      WriteLn('seed=', ok_seed, ' msg=', msg_seed, ' err=', boot_log);
      WriteLn(Format('mats=%d orders=%d qcs=%d subs=%d fg_qty=%s',
        [nm, no_, nq, ns, Qty_S(fg_seed)]));
      Book_Session_Close;
      if ok_seed then
          ExitCode := 0
      else
          ExitCode := 1;
      Exit;
    end;

  { The button, pressed by the program: seeds a scratch book through the window
    and saves the console afterwards, so the button, the gate and the filled
    screen are all checked in one run. }
  if (ParamCount >= 2) and SameText(ParamStr(1), '-seedshot') then
    begin
      st_dir := dir + CS_Data_Folder + '\seedshot';
      if DirectoryExists(st_dir) then
          Clear_Book(st_dir, boot_log);
      Application.MainFormOnTaskbar := True;
      Application.CreateForm(TMain_Form, Main_Form);
      Main_Form.Dir_ := st_dir;
      Main_Form.Show;
      Application.ProcessMessages;
      Main_Form.Run_Seed;
      Application.ProcessMessages;
      Save_Form_Png(Main_Form, ParamStr(2));
      Book_Session_Close;
      FreeAndNil(Main_Form);
      ExitCode := 0;
      Exit;
    end;

  { One door in and one door out. When a shot folder was asked for, the form runs
    the tour from its OnShow and closes itself, so this harness leaves by the same
    door a user closing the program uses. }
  Mark('normal start');
  Application.CreateForm(TMain_Form, Main_Form);
  Main_Form.Dir_ := book;
  Main_Form.Shots_ := shots;
  Application.Run;
  Mark('run returned');
end.

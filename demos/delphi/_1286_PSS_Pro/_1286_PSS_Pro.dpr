program _1286_PSS_Pro;

{ 进销存管理系统 — purchase, sales and stock, the way a small trading company
  actually runs it.

  The program keeps its book in a folder next to the exe and never writes
  anywhere else: copy the folder, and the same data opens on another machine.
  All entry desks write one document model (RK / CK / DB / PD) whose approval
  moves stock, writes the ledger and settles the partner balance in one step,
  and whose reversal leaves both documents in place.

  Switches (none is needed to use the program):
    -selftest [DIR]  build a scratch book under <exe>_data\selftest and check
                     it; exit code is the number of failed assertions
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
  _1286_Core in '_1286_Core.pas',
  _1286_Seed in '_1286_Seed.pas',
  _1286_Ui in '_1286_Ui.pas',
  _1286_Main in '_1286_Main.pas' {Main_Form},
  _1286_Bill in '_1286_Bill.pas' {Bill_Form},
  _1286_Item in '_1286_Item.pas' {Item_Form},
  _1286_Wh in '_1286_Wh.pas' {Wh_Form},
  _1286_Partner in '_1286_Partner.pas' {Partner_Form},
  _1286_Doc in '_1286_Doc.pas' {Doc_Form},
  _1286_Rep in '_1286_Rep.pas' {Rep_Form},
  _1286_Settle in '_1286_Settle.pas' {Settle_Form};

var
  dir, shots, st_dir, boot_log: string;
  i: Integer;
  ok_seed: Boolean;
  msg_seed: string;
  n1, n2, n3, n4, n5, n6: Integer;
  val_seed: Double;

  { A startup trail that does not depend on anything else being initialised;
    it is the only way to see where a headless run stops. }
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
  Application.Title := '进销存管理系统';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));

  if (ParamCount >= 1) and SameText(ParamStr(1), '-selftest') then
    begin
      { The folder can be named on the command line; by default the test builds
        its own scratch book so a real one is never touched. }
      if ParamCount >= 2 then
          st_dir := ParamStr(2)
      else
          st_dir := dir + CS_Data_Folder + '\selftest';
      ExitCode := Pss_Self_Test(st_dir, dir + 'selftest.log');
      { Close the book the way the main window does, so the scratch folder is left
        as clean as a normal run leaves its own. }
      Book_Session_Close;
      Exit;
    end;

  { The demonstration book, built headless: same code the console button runs,
    so a seeding bug shows up here before a hand touches the mouse. }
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
          ok_seed := Seed_Count(st_dir, n1, n2, n3, n4, n5, n6, val_seed, boot_log);
      WriteLn('seed=', ok_seed, ' msg=', msg_seed, ' err=', boot_log);
      WriteLn(Format('items=%d partners=%d docs=%d lines=%d ledgers=%d settles=%d value=%s',
        [n1, n2, n3, n4, n5, n6, Money(val_seed)]));
      Book_Session_Close;
      if ok_seed then
          ExitCode := 0
      else
          ExitCode := 1;
      Exit;
    end;

  { The settlement desk driven headless: it opens the real window, types into it
    and reads the book back, so a window that compiles but posts nothing is
    caught without a hand on the mouse. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-uitest') then
    begin
      if ParamCount >= 2 then
          st_dir := ParamStr(2)
      else
          st_dir := dir + CS_Data_Folder + '\uitest';
      { Each desk gets its own scratch book, so one failing desk cannot leave
        half-written documents that make the next one look broken. }
      Busy_Mute(True);
      ExitCode := Bill_Ui_Test(st_dir + '\bill', dir + 'uitest_bill.log');
      Inc(ExitCode, Settle_Ui_Test(st_dir + '\settle', dir + 'uitest_settle.log'));
      Book_Session_Close;
      Exit;
    end;

  { The demonstration-data button, pressed by the program: seeds a scratch book
    through the window and saves the console afterwards, so the button, the gate
    and the filled screen are all checked in one run. }
  if (ParamCount >= 2) and SameText(ParamStr(1), '-seedshot') then
    begin
      { A scratch book beside the exe, emptied first: the shot has to show a
        fresh two-month generation, not a confirmation dialog about the one the
        previous run left behind. }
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

  { One frame of the wait card over the real window, saved by the window itself.
    It is the only honest way to look at a card that normally lives for a few
    hundred milliseconds. }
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

  shots := '';
  for i := 1 to ParamCount do
    if SameText(ParamStr(i), '-shots') and (i < ParamCount) then
        shots := ParamStr(i + 1);
  if shots <> '' then
    begin
      Busy_Mute(True);
      boot_log := dir + 'boot.log';
      PSS_Debug_File := dir + 'trace.log';
      Mark('dpr: parsed, shots=' + shots);
    end;

  Application.MainFormOnTaskbar := True;
  Mark('dpr: before CreateForm');
  Application.CreateForm(TMain_Form, Main_Form);
  Mark('dpr: after CreateForm');
  Main_Form.Show;
  Mark('dpr: after Show');
  Main_Form.Update;
  Mark('dpr: after Update');
  Application.ProcessMessages;
  Sleep(500);
  Application.ProcessMessages;
  Mark('dpr: after pump');

  if shots <> '' then
    begin
      Main_Form.Capture_Tour(shots);
      Mark('dpr: tour done');
      { Shut down the way a user does: free the form so the book session closes
        before the program ends, otherwise the engine keeps the folder open. }
      Book_Session_Close;
      FreeAndNil(Main_Form);
      Mark('dpr: freed');
      ExitCode := 0;
      Exit;
    end;

  Mark('dpr: entering Run');
  Application.Run;
end.

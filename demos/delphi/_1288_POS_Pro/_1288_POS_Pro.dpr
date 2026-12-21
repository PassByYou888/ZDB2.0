program _1288_POS_Pro;

{ 超市零售管理系统 — the counter, the shelf and the drawer, the way a shop
  actually runs them.

  The program keeps its book in a folder next to the exe and never writes
  anywhere else: copy the folder, and the same data opens on another machine.
  A sale is one CK document approved through the same engine the stock side
  uses, so stock leaves, the ledger is written, and a refund is still a red CK.
  What is retail-specific - member, offer, shelf position, tender, shift, parked
  basket - lives beside it in _1288_Pos_Core and never moves stock by itself.

  Switches (none is needed to use the program):
    -selftest [DIR]   build a scratch book and check the stock engine; exit code
                      is the number of failed assertions
    -retailtest [DIR] build a scratch shop and check pricing, settling, refund,
                      park and shift; exit code is the number of failures
    -shots DIR        open every window once, save one PNG per window, quit }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\..\dep\Z.Define.inc}

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  Vcl.Forms,
  Z.Busy, Z.Err,
  _1288_Core in '_1288_Core.pas',
  _1288_Pos_Core in '_1288_Pos_Core.pas',
  _1288_Ui in '_1288_Ui.pas',
  _1288_Pos in '_1288_Pos.pas' {Pos_Form},
  _1288_Shelf in '_1288_Shelf.pas' {Shelf_Form},
  _1288_Member in '_1288_Member.pas' {Member_Form},
  _1288_Promo in '_1288_Promo.pas' {Promo_Form},
  _1288_Shift in '_1288_Shift.pas' {Shift_Form},
  _1288_Main in '_1288_Main.pas' {Main_Form},
  _1288_Bill in '_1288_Bill.pas' {Bill_Form},
  _1288_Item in '_1288_Item.pas' {Item_Form},
  _1288_Wh in '_1288_Wh.pas' {Wh_Form},
  _1288_Partner in '_1288_Partner.pas' {Partner_Form},
  _1288_Doc in '_1288_Doc.pas' {Doc_Form},
  _1288_Rep in '_1288_Rep.pas' {Rep_Form},
  _1288_Settle in '_1288_Settle.pas' {Settle_Form},
  _1288_Seed in '_1288_Seed.pas';

var
  dir, shots, st_dir, boot_log: string;
  i: Integer;
  ok_seed: Boolean;
  msg_seed: string;
  n_seed1, n_seed2, n_seed3, n_seed4, n_seed5: Integer;
  val_seed: Double;
  wait_pid: DWORD;
  wait_h: THandle;
  si_re: TStartupInfo;
  pi_re: TProcessInformation;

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
  Application.Title := '超市零售管理系统';
  dir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  { TEMP diagnostics: keep a trail of every open/read so a startup that shows an
    error bar can be read back from disk instead of guessed at. }
  if GetEnvironmentVariable('ZDB2_DEMO_TRACE') = '1' then
      PSS_Debug_File := dir + '_1288_core.log';

  { 演示数据不能在主窗口的进程里种：主窗口一旦开过账套，引擎就把目录的写者
    握到进程结束（Close 也不还），而种子代码要独占同一目录。所以点按钮改成
    "接力"：先起这个 -reseed 小进程等主窗口退出，再由它清空账套、写入两个月
    流水，最后把窗口重新拉起来。参数：-reseed <账套目录> <等待的进程号>。 }
  if (ParamCount >= 2) and SameText(ParamStr(1), '-reseed') then
    begin
      st_dir := ParamStr(2);
      wait_pid := StrToIntDef(ParamStr(3), 0);
      if wait_pid > 0 then
        begin
          wait_h := OpenProcess(SYNCHRONIZE, False, wait_pid);
          if wait_h <> 0 then
            begin
              WaitForSingleObject(wait_h, 60000);
              CloseHandle(wait_h);
            end;
        end;
      Sleep(600);
      boot_log := dir + '_1288_POS_Pro_reseed.log';
      if boot_log <> '' then
        try
          TFile.WriteAllText(boot_log, 'reseed ' + st_dir + #13#10, TEncoding.UTF8);
        except
        end;
      if DirectoryExists(st_dir) then
          Clear_Book(st_dir, boot_log);
      ok_seed := Seed_Two_Months(st_dir, 60, nil, msg_seed, boot_log);
      if ok_seed then
          ok_seed := Seed_Count(st_dir, n_seed1, n_seed2, n_seed3, n_seed4,
            n_seed5, val_seed, boot_log);
      Book_Session_Close;
      FillChar(si_re, SizeOf(si_re), 0);
      si_re.cb := SizeOf(si_re);
      if CreateProcess(nil, PChar('"' + ParamStr(0) + '"'), nil, nil, False, 0,
        nil, nil, si_re, pi_re) then
        begin
          CloseHandle(pi_re.hThread);
          CloseHandle(pi_re.hProcess);
        end;
      if ok_seed then
          ExitCode := 0
      else
          ExitCode := 1;
      Exit;
    end;

  { The retail side gets its own switch: it builds its own scratch shop, so a
    failure there cannot leave documents in the book a stock test just built. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-retailtest') then
    begin
      if ParamCount >= 2 then
          st_dir := ParamStr(2)
      else
          st_dir := dir + CS_Data_Folder + '\retailtest';
      ExitCode := Retail_Self_Test(st_dir, dir + '_1288_POS_Pro_retailtest.log');
      Book_Session_Close;
      Exit;
    end;

  if (ParamCount >= 1) and SameText(ParamStr(1), '-selftest') then
    begin
      { The folder can be named on the command line; by default the test builds
        its own scratch book so a real one is never touched. }
      if ParamCount >= 2 then
          st_dir := ParamStr(2)
      else
          st_dir := dir + CS_Data_Folder + '\selftest';
      ExitCode := Pss_Self_Test(st_dir, dir + '_1288_POS_Pro_selftest.log');
      { Close the book the way the main window does, so the scratch folder is left
        as clean as a normal run leaves its own. }
      Book_Session_Close;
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
      ExitCode := Bill_Ui_Test(st_dir + '\bill', dir + '_1288_POS_Pro_uitest_bill.log');
      Inc(ExitCode, Settle_Ui_Test(st_dir + '\settle', dir + '_1288_POS_Pro_uitest_settle.log'));
      Book_Session_Close;
      Exit;
    end;

  { The till driven headless: shift, scan, member, cash, refund, park, hand-over.
    It works the real window, so a control wired to nothing is caught here. }
  if (ParamCount >= 1) and SameText(ParamStr(1), '-postest') then
    begin
      if ParamCount >= 2 then
          st_dir := ParamStr(2)
      else
          st_dir := dir + CS_Data_Folder + '\postest';
      Busy_Mute(True);
      ExitCode := Pos_Ui_Test(st_dir, dir + '_1288_POS_Pro_postest.log');
      Book_Session_Close;
      Exit;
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
          ok_seed := Seed_Count(st_dir, n_seed1, n_seed2, n_seed3, n_seed4,
            n_seed5, val_seed, boot_log);
      WriteLn('seed=', ok_seed, ' msg=', msg_seed, ' err=', boot_log);
      WriteLn(Format('items=%d docs=%d pays=%d members=%d slots=%d sales=%s',
        [n_seed1, n_seed2, n_seed3, n_seed4, n_seed5, Money(val_seed)]));
      Book_Session_Close;
      if ok_seed then
          ExitCode := 0
      else
          ExitCode := 1;
      Exit;
    end;

  { The button, pressed by the program: seeds a scratch book through the window
    and saves the console afterwards. }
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

  { One frame of the wait strip over the real window, taken by the window. }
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
      boot_log := dir + '_1288_POS_Pro_boot.log';
      PSS_Debug_File := dir + '_1288_POS_Pro_trace.log';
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

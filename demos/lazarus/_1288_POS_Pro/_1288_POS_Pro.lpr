program _1288_POS_Pro;

{ 超市零售管理系统 — the counter, the shelf and the drawer, the way a shop
  actually runs them.

  The program keeps its book in a folder next to the exe and never writes
  anywhere else: copy the folder, and the same data opens on another machine.
  A sale is one CK document approved through the same engine the stock side
  uses, so stock leaves, the ledger is written, and a refund is still a red CK.
  What is retail-specific - member, offer, shelf position, tender, shift, parked
  basket - lives beside it in _1288_Pos_Core and never moves stock by itself.

  Port of S:\ZDB2_Demo\_1288_POS_Pro (Delphi 13 / VCL) to Lazarus 4.8 /
  FPC 3.2.2 / LCL. Fifteen windows, all streamed from their own .lfm.

  Switches (none is needed to use the program):
    -selftest [DIR]   build a scratch book and check the stock engine; exit code
                      is the number of failed assertions
    -retailtest [DIR] build a scratch shop and check pricing, settling, refund,
                      park and shift; exit code is the number of failures
    -uitest [DIR]     drive the entry desk and the settlement desk headless
    -postest [DIR]    drive the till headless: shift, scan, member, cash, refund
    -seedtest [DIR]   generate two months headless and write the row counts
    -reseed DIR PID   wait for PID to exit, rebuild DIR and start the window again
    -seedshot PNG     press 生成演示数据 in a real window and save the console
    -gateshot PNG     save one frame of the console while it says what it reads
    -shots DIR        open every window once, save one PNG per window, quit
    -size WxH         open the console at this size, so the anchors can be proved }

{$mode objfpc}{$H+}

uses
  Windows, SysUtils, Interfaces, Forms, Dialogs,
  Z.PascalStrings, ZDB2Demo.Kit,
  _1288_Core, _1288_Pos_Core, _1288_Seed, _1288_Ui,
  _1288_Pos, _1288_Shelf, _1288_Member, _1288_Promo, _1288_Shift,
  _1288_Bill, _1288_Item, _1288_Wh, _1288_Partner, _1288_Doc, _1288_Rep,
  _1288_Settle, _1288_Main;

{ A demo that dies on start up is worse than one that refuses to start: this hook
  puts the exception next to the exe instead of leaving it in the event log. It is
  a class because Application.OnException wants a method pointer. }
type
  TCrash_Log = class
    procedure Handle(Sender: TObject; E: Exception);
  end;

procedure TCrash_Log.Handle(Sender: TObject; E: Exception);
var
  f: TextFile;
  path: string;
begin
  try
    path := Demo_Exe_Dir + ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_crash.log';
    AssignFile(f, path);
    if FileExists(path) then
        Append(f)
    else
        Rewrite(f);
    try
      WriteLn(f, FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + ' ' + E.ClassName + ': ' + E.Message);
    finally
      CloseFile(f);
    end;
  except
    { logging must never mask the original failure }
  end;
end;

{ 演示数据不能在主窗口的进程里种：主窗口一旦开过账套，引擎就把目录的写者
  握到进程结束（Close 也不还），而种子代码要独占同一目录。所以点按钮改成
  "接力"：先起这个 -reseed 小进程等主窗口退出，再由它清空账套、写入两个月
  流水，最后把窗口重新拉起来。参数：-reseed <账套目录> <等待的进程号>。 }
procedure Run_Reseed(const Dir_: string; Wait_Pid: Cardinal);
var
  ok_seed: Boolean;
  msg_seed, err_seed: string;
  n1, n2, n3, n4, n5: Integer;
  val_seed: Double;
  si: TStartupInfo;
  pi: TProcessInformation;
  h: THandle;
  cmd: string;
begin
  if Wait_Pid > 0 then
    begin
      h := OpenProcess(SYNCHRONIZE, False, Wait_Pid);
      if h <> 0 then
        begin
          WaitForSingleObject(h, 60000);
          CloseHandle(h);
        end;
    end;
  Sleep(600);
  { The reseed log is the only place a headless rebuild can report itself: the
    windowed exe has no console to print into. }
  err_seed := '';
  if DirectoryExists(Dir_) then
      Clear_Book(Dir_, err_seed);
  ok_seed := Seed_Two_Months(Dir_, 60, nil, msg_seed, err_seed);
  if ok_seed then
      ok_seed := Seed_Count(Dir_, n1, n2, n3, n4, n5, val_seed, err_seed);
  Demo_Write_Utf8_Text(
    Demo_Exe_Dir + ChangeFileExt(ExtractFileName(ParamStr(0)), '') + '_reseed.log',
    'seed=' + BoolToStr(ok_seed, True) + ' msg=' + msg_seed + ' err=' + err_seed + #13#10 +
    Format('items=%d docs=%d bills=%d members=%d slots=%d sales=%s',
      [n1, n2, n3, n4, n5, Money(val_seed)]) + #13#10 +
    'dir=' + Dir_ + #13#10);
  Book_Session_Close;
  { Bring the window back, so the click reads as "the program restarted itself". }
  FillChar(si, SizeOf(si), 0);
  si.cb := SizeOf(si);
  cmd := '"' + ParamStr(0) + '"';
  if CreateProcess(nil, PChar(cmd), nil, nil, False, 0, nil, nil, si, pi) then
    begin
      CloseHandle(pi.hThread);
      CloseHandle(pi.hProcess);
    end;
  if ok_seed then
      ExitCode := 0
  else
      ExitCode := 1;
end;

var
  hooks: TCrash_Log;
  dir_, st_dir, shots, png, shot_book, msg_seed, err_seed: string;
  ok_seed: Boolean;
  n1, n2, n3, n4, n5: Integer;
  val_seed: Double;
  w, h: Integer;
begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  dir_ := Demo_Exe_Dir;

  { The headless run never opens a window: the core is the same code the buttons
    call, so a green self test means the book works, not that a form appeared. }
  if Demo_Has_Switch('-selftest') then
    begin
      st_dir := Demo_Switch_Value('-selftest');
      if st_dir = '' then
          st_dir := dir_ + CS_Data_Folder + '\selftest';
      ExitCode := Pss_Self_Test(st_dir, Demo_File('selftest', '.log'));
      { Close the book the way the main window does, so the scratch folder is left
        as clean as a normal run leaves its own. }
      Book_Session_Close;
      Exit;
    end;

  { The retail side gets its own switch: it builds its own scratch shop, so a
    failure there cannot leave documents in the book a stock test just built. }
  if Demo_Has_Switch('-retailtest') then
    begin
      st_dir := Demo_Switch_Value('-retailtest');
      if st_dir = '' then
          st_dir := dir_ + CS_Data_Folder + '\retailtest';
      ExitCode := Retail_Self_Test(st_dir, Demo_File('retailtest', '.log'));
      Book_Session_Close;
      Exit;
    end;

  { The demonstration book, built headless: the same code the console button
    runs, so a seeding fault surfaces here before a hand touches the mouse. }
  if Demo_Has_Switch('-seedtest') then
    begin
      st_dir := Demo_Switch_Value('-seedtest');
      if st_dir = '' then
          st_dir := dir_ + CS_Data_Folder + '\seedtest';
      err_seed := '';
      { Reusing a scratch book doubles every row: the engine appends and the
        DELETE in Clear_Book only marks rows dead, so the file grows by a copy
        per run. Throw the folder away instead, so every -seedshot produces the
        same book and the same picture. }
      if DirectoryExists(st_dir) then
          Demo_Delete_Tree(st_dir);
      err_seed := '';
      ok_seed := Seed_Two_Months(st_dir, 60, nil, msg_seed, err_seed);
      if ok_seed then
          ok_seed := Seed_Count(st_dir, n1, n2, n3, n4, n5, val_seed, err_seed);
      { The exe is a windowed binary, so a WriteLn would go nowhere: the counts
        have to land in a file beside it. }
      Demo_Write_Utf8_Text(Demo_File('seedtest', '.log'),
        'seed=' + BoolToStr(ok_seed, True) + ' msg=' + msg_seed + ' err=' + err_seed + #13#10 +
        Format('items=%d docs=%d pays=%d members=%d slots=%d sales=%s',
          [n1, n2, n3, n4, n5, Money(val_seed)]) + #13#10 +
        'dir=' + st_dir + #13#10);
      Book_Session_Close;
      if ok_seed then
          ExitCode := 0
      else
          ExitCode := 1;
      Exit;
    end;


  { The relay: the seeding process waits for the window that asked for it. }
  if Demo_Has_Switch('-reseed') then
    begin
      st_dir := Demo_Switch_Value('-reseed');
      Run_Reseed(st_dir, StrToIntDef(ParamStr(3), 0));
      Exit;
    end;

  hooks := TCrash_Log.Create;
  Application.Initialize;
  Application.Title := '超市零售管理系统';
  Application.OnException := @hooks.Handle;
  { The two desks driven headless before any other window exists: they build
    their own books, so nothing here depends on the window that follows. }
  if Demo_Has_Switch('-uitest') then
    begin
      st_dir := Demo_Switch_Value('-uitest');
      if st_dir = '' then
          st_dir := dir_ + CS_Data_Folder + '\uitest';
      { Each desk gets its own scratch book, so one failing desk cannot leave
        half-written documents that make the next one look broken. }
      ExitCode := Bill_Ui_Test(st_dir + '\bill', Demo_File('uitest_bill', '.log'));
      Inc(ExitCode, Settle_Ui_Test(st_dir + '\settle', Demo_File('uitest_settle', '.log')));
      Book_Session_Close;
      Exit;
    end;

  { The till driven headless: shift, scan, member, cash, refund, park, hand-over.
    It works the real window, so a control wired to nothing is caught here. }
  if Demo_Has_Switch('-postest') then
    begin
      st_dir := Demo_Switch_Value('-postest');
      if st_dir = '' then
          st_dir := dir_ + CS_Data_Folder + '\postest';
      ExitCode := Pos_Ui_Test(st_dir, Demo_File('postest', '.log'));
      Book_Session_Close;
      Exit;
    end;

  { The demonstration-data button, pressed by the program: seeds a scratch book
    through the window and saves the console afterwards, so the button and the
    filled screen are checked in one run. }
  if Demo_Has_Switch('-seedshot') and (Demo_Switch_Value('-seedshot') <> '') then
    begin
      png := Demo_Switch_Value('-seedshot');
      st_dir := dir_ + CS_Data_Folder + '\seedshot';
      err_seed := '';
      { Reusing a scratch book doubles every row: the engine appends and the
        DELETE in Clear_Book only marks rows dead, so the file grows by a copy
        per run. Throw the folder away instead, so every -seedshot produces the
        same book and the same picture. }
      if DirectoryExists(st_dir) then
          Demo_Delete_Tree(st_dir);
      Application.CreateForm(TMain_Form, Main_Form);
      Main_Form.Dir_ := st_dir;
      Main_Form.Show;
      Application.ProcessMessages;
      Main_Form.Run_Seed;
      { The same settle the -shots tour uses: the window has to paint one full
        frame before GetFormImage can copy it, otherwise the grab comes back
        empty and the switch silently produced no evidence. }
      Application.ProcessMessages;
      Sleep(450);
      Application.ProcessMessages;
      Main_Form.Update;
      { The capture is the evidence of this switch, so a failed capture must not
        be reported as success: without this check the program used to exit 0
        with no file on disk, which reads as "the seeding worked" to anyone who
        only looks at the exit code. }
      Demo_Log(Format('seedshot: form %dx%d visible=%s', [Main_Form.ClientWidth, Main_Form.ClientHeight, BoolToStr(Main_Form.Visible, True)]));
      if not Demo_Save_Window(Main_Form, png) then
        begin
          { WriteLn is wrong here: a windowed exe has no console, so the write
            itself raised EInOutError "File not open" and the run ended in the
            crash log instead of the code below. }
          Demo_Log('seedshot: the window produced no image, nothing written to ' + png);
          Book_Session_Close;
          FreeAndNil(Main_Form);
          hooks.Free;
          Halt(3);
        end;
      Demo_Log('seedshot: image written to ' + png);
      Book_Session_Close;
      FreeAndNil(Main_Form);
      hooks.Free;
      Halt(0);
    end;

  { One frame of the console naming the work it is doing, saved by the window
    itself: the only honest way to look at a status line that lives for a moment. }
  if Demo_Has_Switch('-gateshot') and (Demo_Switch_Value('-gateshot') <> '') then
    begin
      Application.CreateForm(TMain_Form, Main_Form);
      Main_Form.Show;
      Application.ProcessMessages;
      Main_Form.Gate_Shot(Demo_Switch_Value('-gateshot'));
      Book_Session_Close;
      FreeAndNil(Main_Form);
      hooks.Free;
      Halt(0);
    end;

  shots := Demo_Shots_Switch;

  Application.CreateForm(TMain_Form, Main_Form);
  { The tour is evidence, so it must show a shop with goods on the shelf, not an
    empty console. It uses its own book and seeds it once; later runs reuse what
    that seeding left, so the pictures stay comparable between runs. }
  if shots <> '' then
    begin
      shot_book := dir_ + CS_Data_Folder + '\demo';
      err_seed := '';
      n1 := 0; n2 := 0; n3 := 0; n4 := 0; n5 := 0;
      val_seed := 0;
      Seed_Count(shot_book, n1, n2, n3, n4, n5, val_seed, err_seed);
      if n3 = 0 then
        begin
          msg_seed := '';
          err_seed := '';
          Seed_Two_Months(shot_book, 60, nil, msg_seed, err_seed);
        end;
      Main_Form.Dir_ := shot_book;
    end;
  if Demo_Size_Switch(w, h) then
    begin
      Main_Form.Width := w;
      Main_Form.Height := h;
    end;
  Main_Form.Show;
  Main_Form.Update;
  Application.ProcessMessages;
  Sleep(500);
  Application.ProcessMessages;

  if shots <> '' then
    begin
      Main_Form.Capture_Tour(shots);
      { Shut down the way a user does: free the form so the book session closes
        before the program ends, otherwise the engine keeps the folder open. }
      Book_Session_Close;
      FreeAndNil(Main_Form);
      hooks.Free;
      Halt(0);
    end;

  try
    Application.Run;
  finally
    hooks.Free;
  end;
end.

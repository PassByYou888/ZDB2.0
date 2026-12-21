program _1286_PSS_Pro;

{ 进销存管理系统 — purchase, sales and stock, the way a small trading company
  actually runs it.

  The program keeps its book in a folder next to the exe and never writes
  anywhere else: copy the folder, and the same data opens on another machine.
  All entry desks write one document model (RK / CK / DB / PD) whose approval
  moves stock, writes the ledger and settles the partner balance in one step,
  and whose reversal leaves both documents in place.

  Port of S:\ZDB2_Demo\_1286_PSS_Pro (Delphi 13 / VCL) to Lazarus 4.8 /
  FPC 3.2.2 / LCL. Eight windows, all streamed from their own .lfm.

  Switches (none is needed to use the program):
    -selftest [DIR]  build a scratch book under <exe>_data\selftest and check
                     it; exit code is the number of failed assertions
    -seedtest [DIR]  generate two months headless and print the row counts
    -uitest [DIR]    drive the entry desk and the settlement desk through their
                     real windows, headless, and report what they posted
    -seedshot PNG    press 生成演示数据 in a real window and save the console
    -gateshot PNG    save one frame of the console while it says what it reads
    -shots DIR       open every window once, save one PNG per window, quit
    -size WxH        open the console at this size, so the anchors can be proved }

{$mode objfpc}{$H+}

uses
  SysUtils, Interfaces, Forms, Dialogs,
  Z.PascalStrings, ZDB2Demo.Kit,
  _1286_Core, _1286_Seed, _1286_Ui, _1286_Bill, _1286_Settle,
  _1286_Main;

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

var
  hooks: TCrash_Log;
  dir_, st_dir, shots, png, shot_book: string;
  ok_seed: Boolean;
  msg_seed, err_seed: string;
  n1, n2, n3, n4, n5, n6: Integer;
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

  { The demonstration book, built headless: same code the console button runs, so
    a seeding bug shows up here before a hand touches the mouse. }
  if Demo_Has_Switch('-seedtest') then
    begin
      st_dir := Demo_Switch_Value('-seedtest');
      if st_dir = '' then
          st_dir := dir_ + CS_Data_Folder + '\seedtest';
      if DirectoryExists(st_dir) then
        begin
          err_seed := '';
          Clear_Book(st_dir, err_seed);
        end;
      err_seed := '';
      ok_seed := Seed_Two_Months(st_dir, 60, nil, msg_seed, err_seed);
      if ok_seed then
          ok_seed := Seed_Count(st_dir, n1, n2, n3, n4, n5, n6, val_seed, err_seed);
      { The exe is a windowed binary, so a WriteLn would go nowhere: the counts
        have to land in a file beside it, which is also the evidence a headless
        run is expected to leave. }
      Write_Raw_Text(Demo_File('seedtest', '.log'),
        'seed=' + BoolToStr(ok_seed, True) + ' msg=' + msg_seed + ' err=' + err_seed + #13#10 +
        Format('items=%d partners=%d docs=%d lines=%d ledgers=%d settles=%d value=%s',
          [n1, n2, n3, n4, n5, n6, Money(val_seed)]) + #13#10 +
        'dir=' + st_dir + #13#10);
      Book_Session_Close;
      if ok_seed then
          ExitCode := 0
      else
          ExitCode := 1;
      Exit;
    end;

  hooks := TCrash_Log.Create;
  Application.Initialize;
  Application.Title := '进销存管理系统';
  Application.OnException := @hooks.Handle;

  { The settlement and entry desks driven headless: each opens its real window,
    types into it and reads the book back, so a window that compiles but posts
    nothing is caught without a hand on the mouse. Each desk gets its own scratch
    book, so one failing desk cannot make the next one look broken. }
  if Demo_Has_Switch('-uitest') then
    begin
      st_dir := Demo_Switch_Value('-uitest');
      if st_dir = '' then
          st_dir := dir_ + CS_Data_Folder + '\uitest';
      ExitCode := Bill_Ui_Test(st_dir + '\bill', Demo_File('uitest_bill', '.log'));
      Inc(ExitCode, Settle_Ui_Test(st_dir + '\settle', Demo_File('uitest_settle', '.log')));
      Book_Session_Close;
      hooks.Free;
      Exit;
    end;

  { The demonstration-data button, pressed by the program: seeds a scratch book
    through the window and saves the console afterwards, so the button and the
    filled screen are checked in one run. }
  if Demo_Has_Switch('-seedshot') and (Demo_Switch_Value('-seedshot') <> '') then
    begin
      png := Demo_Switch_Value('-seedshot');
      { A scratch book beside the exe, emptied first: the shot has to show a fresh
        two-month generation, not a confirmation about the previous run. }
      st_dir := dir_ + CS_Data_Folder + '\seedshot';
      if DirectoryExists(st_dir) then
        begin
          err_seed := '';
          Clear_Book(st_dir, err_seed);
        end;
      Application.CreateForm(TMain_Form, Main_Form);
      Main_Form.Dir_ := st_dir;
      Main_Form.Show;
      Application.ProcessMessages;
      Main_Form.Run_Seed;
      { The same settle the -shots tour uses: one painted frame is required before
        GetFormImage can copy the window, or the grab comes back empty. }
      Application.ProcessMessages;
      Sleep(450);
      Application.ProcessMessages;
      Main_Form.Update;
      { A failed capture must not read as success: it used to exit 0 with no file.
        Logged to the file, not to WriteLn: a windowed exe has no console, and the
        write itself raised EInOutError "File not open" after the shot was saved. }
      if not Demo_Save_Window(Main_Form, png) then
        begin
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
    itself: the only honest way to look at a status line that normally lives for a
    few hundred milliseconds. }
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
      n1 := 0; n2 := 0; n3 := 0; n4 := 0; n5 := 0; n6 := 0;
      val_seed := 0;
      Seed_Count(shot_book, n1, n2, n3, n4, n5, n6, val_seed, err_seed);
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

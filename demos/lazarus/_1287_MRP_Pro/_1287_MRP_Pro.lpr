program _1287_MRP_Pro;

{ 生产制造管理系统 — production planning and manufacturing, at the same level as
  the purchase/sales/stock book next door.

  The book lives in a folder beside the exe and nowhere else: copy the exe and
  its folder to another machine and the same orders open. Every number on screen
  comes from a posted document, so a plan, a report of work done and a stock
  balance can always be traced back to the paper that caused them.

  Port of S:\ZDB2_Demo\_1287_MRP_Pro (Delphi 13 / VCL) to Lazarus 4.8 /
  FPC 3.2.2 / LCL. Sixteen windows, all streamed from their own .lfm.

  Switches (none is needed to use the program):
    -selftest [DIR]  build a scratch book under <exe>_data\selftest, run a full
                     make cycle and check every number; exit code is the number
                     of failed assertions
    -seedtest [DIR]  generate two months headless and write the row counts
    -seedshot PNG    press 生成演示数据 in a real window and save the console
    -gateshot PNG    save one frame of the console while it says what it reads
    -shots DIR [BOOK]  open every window once, save one PNG per window, quit
    -size WxH        open the console at this size, so the anchors can be proved }

{$mode objfpc}{$H+}

uses
  SysUtils, Interfaces, Forms, Dialogs,
  Z.PascalStrings, ZDB2Demo.Kit,
  _1287_Core, _1287_Seed, _1287_Ui,
  _1287_Mat, _1287_Wc, _1287_Bom, _1287_Route, _1287_MoNew, _1287_MoExec,
  _1287_Plan, _1287_Doc, _1287_Cost, _1287_Rep, _1287_Qc, _1287_Sub,
  _1287_Trace, _1287_Board, _1287_Cop,
  _1287_Main;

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
    path := Demo_File('crash', '.log');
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
    { The message alone never said where the write came from, so the stack goes
      beside it. This handler runs inside the RTL's except block, which is where
      the frames of the throwing routine are still on the stack. Written inline
      because a routine declared between the type and its method is a syntax
      error in program files. }
    try
      AssignFile(f, Demo_File('crash_trace', '.log'));
      Rewrite(f);
      try
        Dump_Stack(f, get_frame);
      finally
        CloseFile(f);
      end;
    except
    end;
  except
    { logging must never mask the original failure }
  end;
end;

{ Walks the call stack into a text file. Called from an except block, so the
  frames of the routine that threw are still on the stack and appear first. }
procedure Dump_Stack_To_File(const Path_: string);
var
  f: TextFile;
begin
  try
    AssignFile(f, Path_);
    Rewrite(f);
    try
      Dump_Stack(f, get_frame);
    finally
      CloseFile(f);
    end;
  except
    { a diagnostic must never mask the failure it describes }
  end;
end;

var
  hooks: TCrash_Log;
  dir_, st_dir, shots, png, book: string;
  ok_seed: Boolean;
  msg_seed, err_seed: string;
  nm, no_, nq, ns: Integer;
  fg_seed: Double;
  w, h: Integer;
begin
  { The first locale comparison in a windowed build is the one that can throw,
    so it is taken here, before any library routine sorts a list. }
  Demo_Warm_Text_Compare;
  dir_ := Demo_Exe_Dir;
  book := Book_Dir;

  { The headless run never opens a window: the core is the same code the buttons
    call, so a green self test means the book works, not that a form appeared. }
  if Demo_Has_Switch('-selftest') then
    begin
      st_dir := Demo_Switch_Value('-selftest');
      if st_dir = '' then
          st_dir := dir_ + CS_Data_Folder + '\selftest';
      { A headless run that dies leaves nothing on screen - the exe is a windowed
        binary. Anything the self test throws is written beside it, class and
        message, so a red exit code can be explained instead of guessed at. The
        core's own trace is switched on for the same reason: it names the last
        step that worked. }
      MRP_Debug_File := Demo_File('selftest_trace', '.log');
      { Probe: the self test sorts string lists, so prove that a sorted list works
        in a windowed build before trusting any later failure to the book logic. }
      try
        ExitCode := Mrp_Self_Test(st_dir, Demo_File('selftest', '.log'));
      except
        on E: Exception do
          begin
            Demo_Write_Utf8_Text(Demo_File('selftest_error', '.log'),
              E.ClassName + ': ' + E.Message + #13#10 + 'dir=' + st_dir + #13#10 +
              'trace_ok=' + IntToStr(MRP_Trace_Ok) +
              ' trace_fail=' + IntToStr(MRP_Trace_Fail) + #13#10);
            { The exe has no console, so FPC's own back trace would go to an
              invalid handle. The stack is walked into a file instead, which is
              the only way to name the line that threw. }
            Dump_Stack_To_File(Demo_File('selftest_stack', '.log'));
            ExitCode := 255;
          end;
      end;
      { Close the book the way the main window does, so the scratch folder is left
        as clean as a normal run leaves its own. }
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
      if DirectoryExists(st_dir) then
          Clear_Book(st_dir, err_seed);
      err_seed := '';
      ok_seed := Seed_Two_Months(st_dir, 60, nil, msg_seed, err_seed);
      if ok_seed then
          ok_seed := Seed_Count(st_dir, nm, no_, nq, ns, fg_seed, err_seed);
      { The exe is a windowed binary, so a WriteLn would go nowhere: the counts
        have to land in a file beside it, which is also the evidence a headless
        run is expected to leave. }
      Demo_Write_Utf8_Text(Demo_File('seedtest', '.log'),
        'seed=' + BoolToStr(ok_seed, True) + ' msg=' + msg_seed + ' err=' + err_seed + #13#10 +
        Format('mats=%d orders=%d qcs=%d subs=%d fg_qty=%s',
          [nm, no_, nq, ns, Qty_S(fg_seed)]) + #13#10 +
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
  Application.Title := '生产制造管理系统';
  Application.OnException := @hooks.Handle;

  { The demonstration-data button, pressed by the program: seeds a scratch book
    through the window and saves the console afterwards, so the button, the gate
    and the filled screen are all checked in one run. }
  if Demo_Has_Switch('-seedshot') and (Demo_Switch_Value('-seedshot') <> '') then
    begin
      png := Demo_Switch_Value('-seedshot');
      { A scratch book beside the exe, emptied first: the shot has to show a fresh
        two-month generation, not a confirmation about the previous run. }
      st_dir := dir_ + CS_Data_Folder + '\seedshot';
      err_seed := '';
      if DirectoryExists(st_dir) then
          Clear_Book(st_dir, err_seed);
      { Point the whole run at the scratch book before the form exists. Setting
        Dir_ after CreateForm opened a second book while the default one was
        still held by the engine, and the write failed with "File not open". }
      GM_Book_Dir := st_dir;
      Application.CreateForm(TMain_Form, Main_Form);
      Main_Form.Show;
      Application.ProcessMessages;
      Main_Form.Run_Seed;
      { The same settle the -shots tour uses: one painted frame is required before
        GetFormImage can copy the window, or the grab comes back empty. }
      Application.ProcessMessages;
      Sleep(450);
      Application.ProcessMessages;
      Main_Form.Update;
      { A failed capture must not read as success: it used to exit 0 with no file. }
      if not Demo_Save_Window(Main_Form, png) then
        begin
          { WriteLn in a windowed exe writes to a closed Output and raises
            EInOutError "File not open": the failure path would then exit through
            the crash log instead of the code below. Log to the file beside it. }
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
    itself: the only honest way to look at a status line that normally lives for
    a few hundred milliseconds. }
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
  { The tour is evidence, so it must show a plant with work on the floor, not an
    empty console. It uses its own book, seeded once; later runs reuse what that
    seeding left, so the pictures stay comparable between runs. }
  if shots <> '' then
    begin
      if Demo_Has_Switch('-shots') and (ParamStr(3) <> '') then
          book := ParamStr(3)
      else
          book := dir_ + CS_Data_Folder + '\demo';
      nm := 0; no_ := 0; nq := 0; ns := 0; fg_seed := 0;
      err_seed := '';
      Seed_Count(book, nm, no_, nq, ns, fg_seed, err_seed);
      if no_ = 0 then
        begin
          msg_seed := '';
          err_seed := '';
          Seed_Two_Months(book, 60, nil, msg_seed, err_seed);
        end;
    end;
  Main_Form.Dir_ := book;
  if Demo_Size_Switch(w, h) then
    begin
      Main_Form.Width := w;
      Main_Form.Height := h;
    end;
  Main_Form.Shots_ := shots;
  try
    Application.Run;
  finally
    hooks.Free;
  end;
end.

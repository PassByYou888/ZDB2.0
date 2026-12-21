unit Z.ZDB2.DataSet.Backup.Manager;
{ The relational layer's own backup entry point.

  Z.ZDB2.DataSet.Backup knows how to store a folder and how to take a set from a
  live catalog; it knows nothing about a caller's database folder, its tables, or
  when a backup should happen. This unit is that missing piece:

    * it owns the catalog and every table of one database folder, so a caller
      hands over a directory and gets Backup_Now / Sets / Restore_Set / Rotate;

    * it holds the retention policy and the trigger counters, so a long running
      process can call Backup_Auto after each checkpoint and get "not yet" or a
      finished set, without any timer of its own;

    * it keeps the two modes where they belong - a wait set is the safe answer
      for a batch job that can afford to pause, a hot set is what a serving
      process uses, because it never parks a writer.

  Nothing here re-implements the copy: every set goes through
  ZDB2Backup_Create_Live, so a set taken through this unit is the same set the
  mode tests already cover. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Backup;

type
  { When a caller wants the manager to decide on its own. Zero disables a
    trigger; both enabled means "whichever comes first". Keep=0 leaves the store
    untouched (no rotation). }
  TZDB2BackupSchedule = record
    Enabled: Boolean;
    Every_Checkpoints: Integer; // take a set after this many checkpoints
    Interval_Minutes: Integer;  // ... or after this long since the last set
    Keep: Integer;              // sets to keep after a set is taken
    Mode: TZDB2BackupMode;      // which mode an automatic set uses
  end;

function ZDB2Backup_Default_Schedule: TZDB2BackupSchedule;

type
  TZDB2BackupManager = class(TCore_Object_Intermediate)
  private
    FDir: U_String;
    FStore: U_String;
    FCat: TZDB2Catalog;
    FTables: TZDB2TableArray;
    FOpened: Boolean;
    FSchedule: TZDB2BackupSchedule;
    FCheckpoints: Integer;
    FWrites: Int64;
    FLast_Backup: TDateTime;
    FLast_Set: string;
    FLast_Err: string;
  public
    constructor Create(const Dir_, Store_Root_: U_String);
    destructor Destroy; override;

    { Opens the catalog and every table it lists. A table that fails to open
      fails the whole open: a backup with a silently missing table is worse than
      no backup. }
    function Open(out Err: string): Boolean;
    procedure Close;

    { The two modes, on the database this manager owns. }
    function Backup_Now(Mode_: TZDB2BackupMode; const Tag_: string;
      out Info: TZDB2BackupSetInfo; out Err: string): Boolean;

    { Applies the schedule. Taken=False with Result=True means "not due yet";
      Result=False is a real failure and Err says why. }
    function Backup_Auto(out Info: TZDB2BackupSetInfo; out Taken: Boolean;
      out Err: string): Boolean;

    { The caller tells the manager that something happened, so the triggers can
      count. A write is also a checkpoint in most callers' eyes, but keeping them
      apart leaves a caller free to checkpoint on its own rhythm. }
    procedure Note_Write;
    procedure Note_Checkpoint;

    function Sets(out Items: TZDB2BackupSetInfoArray; out Err: string): Boolean;
    function Latest_Set: string;
    function Verify_Set(const Set_Name_: string; out Detail_: string): Boolean;
    function Restore_Set(const Set_Name_, Target_Dir_: U_String;
      out Files: Integer; out Err: string): Boolean;
    { Drops everything except Schedule.Keep newest sets and collects the chunks
      nobody refers to any more. }
    function Rotate(out Removed: Integer; out Freed: Int64; out Err: string): Boolean;

    function Table_Count: Integer;
    function Table_Of(const Name_: RawByteString): TZDB2Table;
    function Row_Total: Int64;

    property Dir: U_String read FDir;
    property Store_Root: U_String read FStore;
    property Schedule: TZDB2BackupSchedule read FSchedule write FSchedule;
    property Opened: Boolean read FOpened;
    property Last_Set: string read FLast_Set;
    property Last_Err: string read FLast_Err;
  end;

{ Opens the folder, takes one set, closes. For a cron job or a script that has
  no long lived process to hang a manager on. }
function ZDB2Backup_Quick(const Dir_, Store_Root_: U_String;
  Mode_: TZDB2BackupMode; const Tag_: string;
  out Info: TZDB2BackupSetInfo; out Err: string): Boolean;

implementation

function ZDB2Backup_Default_Schedule: TZDB2BackupSchedule;
begin
  Result.Enabled := False;
  Result.Every_Checkpoints := 0;
  Result.Interval_Minutes := 0;
  Result.Keep := 0;
  Result.Mode := bmHot;
end;

function To_U(const S: string): U_String;
begin
  Result := S;
end;

constructor TZDB2BackupManager.Create(const Dir_, Store_Root_: U_String);
begin
  inherited Create;
  FDir := Dir_;
  FStore := Store_Root_;
  FCat := nil;
  SetLength(FTables, 0);
  FOpened := False;
  FSchedule := ZDB2Backup_Default_Schedule;
  FCheckpoints := 0;
  FWrites := 0;
  FLast_Backup := 0;
  FLast_Set := ZDB2Backup_Latest(FStore);
end;

destructor TZDB2BackupManager.Destroy;
begin
  Close;
  inherited Destroy;
end;

function TZDB2BackupManager.Open(out Err: string): Boolean;
var
  infos: TZDB2TableInfoArray;
  i: Integer;
  t: TZDB2Table;
  e: string;
begin
  Result := False;
  Err := '';
  if FOpened then
    begin
      Result := True;
      exit;
    end;

  FCat := TZDB2Catalog.Create(FDir);
  if not FCat.Open(e) then
    begin
      Err := 'cannot open the catalog of ' + FDir.Text + ': ' + e;
      DisposeObject(FCat);
      FCat := nil;
      exit;
    end;

  if not FCat.List(infos, e) then
    begin
      Err := 'cannot list the tables of ' + FDir.Text + ': ' + e;
      Close;
      exit;
    end;

  SetLength(FTables, Length(infos));
  for i := 0 to High(infos) do
    begin
      t := TZDB2Table.Create(FDir, infos[i]);
      if not t.Open(e) then
        begin
          Err := Format('cannot open table "%s": %s', [string(infos[i].Name), e]);
          DisposeObject(t);
          SetLength(FTables, i);
          Close;
          exit;
        end;
      FTables[i] := t;
    end;

  FOpened := True;
  FCheckpoints := 0;
  FLast_Backup := 0;
  { A store that already has sets means "the clock starts at the last one"; a
    fresh store means the interval trigger is due immediately. }
  FLast_Set := ZDB2Backup_Latest(FStore);
  Result := True;
end;

procedure TZDB2BackupManager.Close;
var
  i: Integer;
begin
  for i := 0 to High(FTables) do
    begin
      if FTables[i] <> nil then
        begin
          FTables[i].Close;
          DisposeObject(FTables[i]);
        end;
    end;
  SetLength(FTables, 0);
  if FCat <> nil then
    begin
      FCat.Close;
      DisposeObject(FCat);
      FCat := nil;
    end;
  FOpened := False;
end;

function TZDB2BackupManager.Backup_Now(Mode_: TZDB2BackupMode; const Tag_: string;
  out Info: TZDB2BackupSetInfo; out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  FillChar(Info, SizeOf(Info), 0);
  Info.Tables := -1;
  Info.Rows := -1;
  if not FOpened then
    begin
      Err := 'the database is not open';
      exit;
    end;
  Result := ZDB2Backup_Create_Live(FCat, FTables, FStore, Tag_, Mode_, Info, Err);
  if Result then
    begin
      FLast_Set := Info.Set_Name;
      FLast_Backup := Now;
      FCheckpoints := 0;
    end
  else
      FLast_Err := Err;
end;

function TZDB2BackupManager.Backup_Auto(out Info: TZDB2BackupSetInfo;
  out Taken: Boolean; out Err: string): Boolean;
var
  due_count, due_time: Boolean;
  removed: Integer;
  freed: Int64;
begin
  Result := False;
  Taken := False;
  Err := '';
  FillChar(Info, SizeOf(Info), 0);
  Info.Tables := -1;
  Info.Rows := -1;

  if not FSchedule.Enabled then
    begin
      Result := True;
      exit;
    end;

  due_count := (FSchedule.Every_Checkpoints > 0) and
    (FCheckpoints >= FSchedule.Every_Checkpoints);
  due_time := (FSchedule.Interval_Minutes > 0) and
    ((FLast_Backup = 0) or (Now - FLast_Backup >= FSchedule.Interval_Minutes / 1440));
  if not (due_count or due_time) then
    begin
      Result := True;
      exit;
    end;

  Result := Backup_Now(FSchedule.Mode, 'auto', Info, Err);
  if not Result then
      exit;
  Taken := True;
  if FSchedule.Keep > 0 then
      Rotate(removed, freed, Err); // a rotation failure does not undo the set
end;

procedure TZDB2BackupManager.Note_Write;
begin
  Inc(FWrites);
end;

procedure TZDB2BackupManager.Note_Checkpoint;
begin
  Inc(FCheckpoints);
end;

function TZDB2BackupManager.Sets(out Items: TZDB2BackupSetInfoArray;
  out Err: string): Boolean;
begin
  Err := '';
  { A store that was never written is not an error - "no sets yet" is the honest
    answer, and it is the answer a caller polls before the first backup. }
  if not umlDirectoryExists(FStore) then
    begin
      SetLength(Items, 0);
      Result := True;
      exit;
    end;
  Result := ZDB2Backup_List(FStore, Items, Err);
end;

function TZDB2BackupManager.Latest_Set: string;
begin
  Result := ZDB2Backup_Latest(FStore);
end;

function TZDB2BackupManager.Verify_Set(const Set_Name_: string;
  out Detail_: string): Boolean;
begin
  Result := ZDB2Backup_Verify(FStore, Set_Name_, Detail_);
end;

function TZDB2BackupManager.Restore_Set(const Set_Name_, Target_Dir_: U_String;
  out Files: Integer; out Err: string): Boolean;
begin
  Result := ZDB2Backup_Restore(FStore, Set_Name_, Target_Dir_, Files, Err);
end;

function TZDB2BackupManager.Rotate(out Removed: Integer; out Freed: Int64;
  out Err: string): Boolean;
begin
  Result := ZDB2Backup_Prune(FStore, FSchedule.Keep, Removed, Freed, Err);
end;

function TZDB2BackupManager.Table_Count: Integer;
begin
  Result := Length(FTables);
end;

function TZDB2BackupManager.Table_Of(const Name_: RawByteString): TZDB2Table;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to High(FTables) do
    if FTables[i].Table_Name = Name_ then
      begin
        Result := FTables[i];
        exit;
      end;
end;

function TZDB2BackupManager.Row_Total: Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(FTables) do
      Inc(Result, FTables[i].Row_Count);
end;

function ZDB2Backup_Quick(const Dir_, Store_Root_: U_String;
  Mode_: TZDB2BackupMode; const Tag_: string;
  out Info: TZDB2BackupSetInfo; out Err: string): Boolean;
var
  m: TZDB2BackupManager;
begin
  Result := False;
  FillChar(Info, SizeOf(Info), 0);
  Info.Tables := -1;
  Info.Rows := -1;
  Err := '';
  m := TZDB2BackupManager.Create(Dir_, Store_Root_);
  try
    if not m.Open(Err) then
        exit;
    Result := m.Backup_Now(Mode_, Tag_, Info, Err);
  finally
    DisposeObject(m);
  end;
end;

end.

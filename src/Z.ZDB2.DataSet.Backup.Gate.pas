unit Z.ZDB2.DataSet.Backup.Gate;
{ The two backup modes of the relational layer, expressed as a gate.

  Wait mode (bmWait) is a backup that holds the database for itself: the task
  that starts it keeps ownership until the set is written, and every write task
  that arrives in the meantime queues on the gate instead of touching the
  database. This is the engine's cmStatic idea lifted to the framework level -
  nothing is half copied, nothing is retried, the set is byte exact.

  Hot mode (bmHot) never touches the gate. Writers keep running and the copy is
  taken by the engine's cmDynamic technology, which reads committed chunks while
  the writers append new ones. The set is a point in time that may miss writes
  still in flight, but it is never torn.

  The gate is optional and off by default: when ZDB2Backup_Gate is nil every
  Enter/Leave here is a single nil test, so the cost for applications that never
  take a wait-mode backup is one branch per write call.

  Reentrancy: a task that already holds a task slot can enter again (batch
  inserts call Insert_Pending from inside a task, for instance). Depth is per
  thread, so nesting never deadlocks. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib;

type
  TZDB2BackupGate = class(TObject)
  private
    FLock: TCritical;
    FExclusive: Boolean;
    FActive: Integer;
    FBlocked_Total: Int64;
    FHot_Active: Integer;
    { Thread that owns a running wait-mode backup. Its own writes have to pass:
      a wait-mode backup flushes the tables it is about to copy. }
    FBackup_Thread: TThreadID;
    FBackups_Total: Int64;
  public
    constructor Create;
    destructor Destroy; override;

    { Writer side. Blocks while a wait-mode backup holds the gate. }
    procedure Enter_Task;
    procedure Leave_Task;

    { Backup side. Waits for the running writers to drain, then takes the gate
      exclusively. False means another wait-mode backup is already running or
      the timeout expired. }
    function Enter_Backup(Timeout_Ms: Integer): Boolean;
    procedure Leave_Backup;

    { Hot backup side. Informational only - writers never wait for it. }
    procedure Enter_Hot;
    procedure Leave_Hot;

    property Exclusive: Boolean read FExclusive;
    property Active_Tasks: Integer read FActive;
    { How many tasks have been parked on the gate since creation. A wait-mode
      backup with a live writer must move this number; a hot one must not. }
    property Blocked_Total: Int64 read FBlocked_Total;
    property Hot_Active: Integer read FHot_Active;
    property Backups_Total: Int64 read FBackups_Total;
  end;

var
  { Nil means "no wait-mode backup support in this process". Assign an instance
    before the first write if the application wants the two modes. }
  ZDB2Backup_Gate: TZDB2BackupGate = nil;

function ZDB2Backup_Ensure_Gate: TZDB2BackupGate;
procedure ZDB2Backup_Release_Gate;

implementation

var
  Gate_Create_Lock: TCritical = nil;

threadvar
  Gate_Depth: Integer;
  Gate_Owner_Pass: Integer;

function ZDB2Backup_Ensure_Gate: TZDB2BackupGate;
begin
  if ZDB2Backup_Gate = nil then
    begin
      Gate_Create_Lock.Enter;
      try
        if ZDB2Backup_Gate = nil then
            ZDB2Backup_Gate := TZDB2BackupGate.Create;
      finally
        Gate_Create_Lock.Leave;
      end;
    end;
  Result := ZDB2Backup_Gate;
end;

procedure ZDB2Backup_Release_Gate;
var
  g: TZDB2BackupGate;
begin
  if ZDB2Backup_Gate = nil then
      exit;
  Gate_Create_Lock.Enter;
  try
    g := ZDB2Backup_Gate;
    ZDB2Backup_Gate := nil;
  finally
    Gate_Create_Lock.Leave;
  end;
  DisposeObject(g);
end;

constructor TZDB2BackupGate.Create;
begin
  inherited Create;
  FLock := TCritical.Create;
  FExclusive := False;
  FActive := 0;
  FBlocked_Total := 0;
  FHot_Active := 0;
  FBackups_Total := 0;
end;

destructor TZDB2BackupGate.Destroy;
begin
  DisposeObject(FLock);
  inherited Destroy;
end;

procedure TZDB2BackupGate.Enter_Task;
begin
  if Gate_Depth > 0 then
    begin
      Inc(Gate_Depth);
      exit;
    end;
  if Gate_Owner_Pass > 0 then
      exit;
  if FExclusive and (FBackup_Thread = TThread.CurrentThread.ThreadID) then
    begin
      Inc(Gate_Owner_Pass);
      exit;
    end;
  FLock.Enter;
  try
    if FExclusive then
      begin
        Inc(FBlocked_Total);
        while FExclusive do
          begin
            FLock.Leave;
            TCompute.Sleep(2);
            FLock.Enter;
          end;
      end;
    Inc(FActive);
    Gate_Depth := 1;
  finally
    FLock.Leave;
  end;
end;

procedure TZDB2BackupGate.Leave_Task;
begin
  if Gate_Owner_Pass > 0 then
    begin
      Dec(Gate_Owner_Pass);
      exit;
    end;
  if Gate_Depth <= 0 then
      exit;
  Dec(Gate_Depth);
  if Gate_Depth > 0 then
      exit;
  FLock.Enter;
  try
    if FActive > 0 then
        Dec(FActive);
  finally
    FLock.Leave;
  end;
end;

function TZDB2BackupGate.Enter_Backup(Timeout_Ms: Integer): Boolean;
var
  t0: TTimeTick;
begin
  Result := False;
  t0 := GetTimeTick();
  FLock.Enter;
  try
    if FExclusive then
        exit;
    while FActive > 0 do
      begin
        FLock.Leave;
        TCompute.Sleep(2);
        if (Timeout_Ms > 0) and (GetTimeTick() - t0 >= Timeout_Ms) then
            exit;
        FLock.Enter;
      end;
    FExclusive := True;
    FBackup_Thread := TThread.CurrentThread.ThreadID;
    Inc(FBackups_Total);
    Result := True;
  finally
    FLock.Leave;
  end;
end;

procedure TZDB2BackupGate.Leave_Backup;
begin
  FLock.Enter;
  try
    FExclusive := False;
    FBackup_Thread := 0;
  finally
    FLock.Leave;
  end;
end;

procedure TZDB2BackupGate.Enter_Hot;
begin
  FLock.Enter;
  try
    Inc(FHot_Active);
  finally
    FLock.Leave;
  end;
end;

procedure TZDB2BackupGate.Leave_Hot;
begin
  FLock.Enter;
  try
    if FHot_Active > 0 then
        Dec(FHot_Active);
  finally
    FLock.Leave;
  end;
end;

initialization
  Gate_Create_Lock := TCritical.Create;

finalization
  ZDB2Backup_Release_Gate;
  DisposeObject(Gate_Create_Lock);
  Gate_Create_Lock := nil;

end.

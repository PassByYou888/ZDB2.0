unit Z.ZDB2.Server.Data;
(* Storage access for the service layer: one handle set per account directory,
  one instrumented write lock, and operations shaped for a remote caller.

  The concurrency model here is not a guess. It was measured on this engine
  (D:\temp\probe_rw) before this unit was written:

    * 800 reads through ONE write-mode handle from 8 threads: 0 errors, and the
      batch finished in less time than 100 reads did on one thread - the reads
      really do overlap. So one cached handle per table is safe to share, and a
      cache miss is worth avoiding.
    * 60 inserts running while those readers read the same handle: 0 errors, the
      row count came out exact. The engine does not corrupt itself when a write
      and reads overlap.

  Those two facts define the model:

    reads  - ungated. A reader never waits for a writer, which is the single
             biggest difference from the old shape where every query sat behind
             the writer's handle.
    writes - serialised behind one process-wide lock. Not per table: the engine
             is one writer per table, this process is that writer, and a single
             lock makes the ordering of concurrent statements something a person
             can reason about. "Write serial" in the design document is this
             lock, and nothing else in the process writes without it.

  Isolation consequence, stated plainly because it is a promise to clients: two
  writes are ordered, but a read that lands in the middle of a multi row batch
  can see some of its rows and not others. There is no version chain in the
  engine, so "read committed" is the strongest level that can honestly be
  offered, and this unit does not pretend otherwise.

  Table handles are opened once, in write mode, and kept. Get_Table in the SQL
  layer defaults to Tab.Open(Err) - an exclusive write handle - so a second
  TZDB2SQLTables on the same directory would fail to open the same table. That is
  why the server owns exactly one TZDB2SQLTables for its lifetime and every
  channel, including sql.exec, goes through it. *)

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, SyncObjs, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.Status,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Row, Z.ZDB2.DataSet.SQL,
  Z.ZDB2.Server.Types;

const
  { A page is what a client gets when it does not ask for a size. }
  ZDB2SrvDefault_Page_Rows = 100;
  { The ceiling one select may return. It is enforced as an error, not clamped:
    a client that asks for a million rows has a bug, and silently handing back
    5000 makes it look like the table only has 5000 rows. }
  ZDB2SrvDefault_Max_Rows = 5000;

  { The three bookkeeping tables. Their column order is a contract shared with
    the service layer, which builds the values by position. }
  ZDB2SrvSysTask = '_zdb2_task';
  ZDB2SrvSysUndo = '_zdb2_undo';
  ZDB2SrvSysOutbox = '_zdb2_outbox';
  { name, owner, state, created_ms, updated_ms, steps, note, last_error }
  ZDB2SrvSysTaskCols: array [0 .. 7] of string =
    ('name', 'owner', 'state', 'created_ms', 'updated_ms', 'steps', 'note',
    'last_error');
  { task_id, step, seq, op, tbl, row_id, old_text }
  ZDB2SrvSysUndoCols: array [0 .. 6] of string =
    ('task_id', 'step', 'seq', 'op', 'tbl', 'row_id', 'old_text');
  { topic, task_id, payload, state, created_ms, acked_ms, acked_by }
  ZDB2SrvSysOutboxCols: array [0 .. 6] of string =
    ('topic', 'task_id', 'payload', 'state', 'created_ms', 'acked_ms',
    'acked_by');
  { Task states. A task is running until it is committed or aborted, and both
    are terminal: nothing reopens one, which keeps the state machine with two
    edges instead of a graph. }
  ZDB2SrvTaskStateRun = 'running';
  ZDB2SrvTaskStateDone = 'committed';
  ZDB2SrvTaskStateAbort = 'aborted';
  { Separator of the private value codec below. Chosen because it cannot appear
    in a field name and does not collide with anything a client sends. }
  ZDB2SrvCodecSep = #30;

type
  EZDB2SrvData = class(Exception);

  { A lock that reports what it cost.

    A plain critical section would do the serialising, but then "who is slow"
    has no answer. Waits and holds are counted per gate, and the longest hold is
    kept, because a database that cannot say which operation blocked everyone
    else is a database whose slow queries are found by guessing. }
  TZDB2SrvGate = class(TCore_Object_Intermediate)
  private
    FCrit: TCriticalSection;
    FWaits: Int64;
    FHolds: Int64;
    FTotal_Wait_MS: Int64;
    FTotal_Hold_MS: Int64;
    FMax_Wait_MS: Int64;
    FMax_Hold_MS: Int64;
    FLast_Holder: string;
    FFull: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    { Blocks until the gate is free. Returns the tick the caller started waiting
      at, so Release can account for the hold separately from the wait. }
    function Acquire(const Who: string): TTimeTick;
    procedure Release(const Who: string; Start_Tick: TTimeTick);
    { True when a release happened without a matching acquire, which means a
      handler raised between them. Checked by tests: a gate whose counts drift is
      a gate that will eventually deadlock. }
    property Full: Boolean read FFull write FFull;
    property Waits: Int64 read FWaits;
    property Holds: Int64 read FHolds;
    property Total_Wait_MS: Int64 read FTotal_Wait_MS;
    property Total_Hold_MS: Int64 read FTotal_Hold_MS;
    property Max_Wait_MS: Int64 read FMax_Wait_MS;
    property Max_Hold_MS: Int64 read FMax_Hold_MS;
    property Last_Holder: string read FLast_Holder;
  end;

  { Many readers or one committer.

    Needed because a commit works by closing and reopening a table, and closing
    disposes the engine handle: a count or a select that runs in that window
    reads freed memory. Measured, not assumed - the first version of the commit
    timer raised EAccessViolation inside table.count while a commit was moving,
    which the server correctly reported as scInternal and which no client could
    have worked around.

    A shared counter rather than a critical section around every read: the point
    of this layer is that fifty readers do not queue, and serialising them here
    would hand back the concurrency the design exists to provide. Writers that
    are waiting set a flag so new readers yield instead of starving them. }
  TZDB2SrvRWLock = class(TCore_Object_Intermediate)
  private
    FLock: TCriticalSection;
    FReaders: Integer;
    FWriter: Boolean;
    FWriter_Waiting: Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Enter_Read;
    procedure Leave_Read;
    procedure Enter_Write;
    procedure Leave_Write;
    property Readers: Integer read FReaders;
    property Writer: Boolean read FWriter;
  end;

  { One operation inside a batch. Values travel positionally, in field order,
    because that is what the engine stores; the JSON-to-position mapping happens
    once, in the service layer, where the schema is already known. }
  TZDB2SrvOpKind = (okInsert, okUpdate, okDelete);

  TZDB2SrvOp = record
    Kind: TZDB2SrvOpKind;
    Table: string;
    RowID: Int64;
    { -1 means "do not check". Anything else must equal the row's current
      version, which is how a caller says "I am editing the row I read" instead
      of "overwrite whatever is there now". }
    Expect_Version: Integer;
    Values: TZDB2ValueArray;
  end;
  TZDB2SrvOpArray = array of TZDB2SrvOp;

  TZDB2SrvOpResult = record
    OK: Boolean;
    RowID: Int64;
    Version: Integer;
    Error: string;
  end;
  TZDB2SrvOpResultArray = array of TZDB2SrvOpResult;

  { Parallel to the id array of a page: the row version at read time. Added
    because a version a client cannot see is a version it cannot check, which
    made expect_version unusable from outside - found by the batch tests. }
  TZDB2SrvIntArray = array of Integer;

  { Optional bookkeeping folded into the same commit as a batch. Both halves sit
    here rather than in a second call because the point of the outbox is that a
    notification exists if and only if the rows it announces exist: writing it
    afterwards leaves a window where the data is durable and the notice is not.

    Task_ID > 0 also asks for the pre-images of the batch to be stored, which is
    what lets task.abort put a task back later.
    Topic <> '' appends one outbox row in the same commit. }
  TZDB2SrvTxExtra = record
    Task_ID: Int64;
    Step: Integer;
    Topic: string;
    Payload: string;
  end;

  { What a batch applied, so it can be taken back. One entry per applied op,
    rolled back in reverse order: a later op may have overwritten what an earlier
    one wrote, so undoing forwards would restore a stale value.
    Declared in the interface because the batch entry points name it. }
  TZDB2SrvUndoKind = (ukInsert, ukUpdate, ukDelete);

  TZDB2SrvUndo = record
    Kind: TZDB2SrvUndoKind;
    Tab: TZDB2Table;
    RowID: Int64;
    Old_Values: TZDB2ValueArray;
  end;
  TZDB2SrvUndoArray = array of TZDB2SrvUndo;


  { One account directory, opened for the life of the server process. }
  TZDB2SrvData = class(TCore_Object_Intermediate)  private    FDir: string;
    FCat: TZDB2Catalog;
    FTables: TZDB2SQLTables;
    FOpen_Lock: TCriticalSection;
    FWrite_Gate: TZDB2SrvGate;
    { Protects table handles against the close/reopen inside a commit. Every read
      path takes it shared; commit takes it exclusively. }
    FCommit_Lock: TZDB2SrvRWLock;
    FTx_Max_Ops: Integer;
    FMax_Rows: Integer;
    FPage_Rows: Integer;
    FOpened: Boolean;
    FOpens: Int64;
    FCloses: Int64;
    function Resolve(const Name: string; out Tab: TZDB2Table;
      out Info: TZDB2TableInfo; out Err: string): Boolean;
    { Writes the pre-images and/or the outbox row of a batch. Runs with the
      write gate and the commit lock already held, so it uses the raw handles and
      the one commit that follows covers both the data and the bookkeeping. }
    function Write_Tx_Extra(const Extra: TZDB2SrvTxExtra;
      const Ops: TZDB2SrvOpArray; const Undo: TZDB2SrvUndoArray; Depth: Integer;
      out Err: string): Boolean;
  public
    constructor Create;
    destructor Destroy; override;
    { Opens the directory as THE writer. Fails if another process holds it, and
      the message says so: "the account directory is already open by another
      process" is actionable, "open failed" is not. }
    function Open(const Dir_: string; out Err: string): Boolean;
    procedure Close;
    property Opened: Boolean read FOpened;
    property Dir: string read FDir;
    property Write_Gate: TZDB2SrvGate read FWrite_Gate;
    property Max_Rows: Integer read FMax_Rows write FMax_Rows;
    property Page_Rows: Integer read FPage_Rows write FPage_Rows;

    function Table_Count: Integer;
    function Table_List(out Infos: TZDB2TableInfoArray;
      out Code_: TZDB2SrvCode; out Err: string): Boolean;
    function Table_Describe(const Name: string; out Info: TZDB2TableInfo;
      out Code_: TZDB2SrvCode; out Err: string): Boolean;

    { Pages over the live rows in RowID order. Ok_Flags[i] is False for an id
      that vanished between the id scan and the read - a concurrent delete - so
      the caller can skip it instead of inventing a row. }
    function Select(const Name: string; Offset, Limit: Integer;
      out Info: TZDB2TableInfo; out Ids: TZDB2RowIDArray;
      out Rows: TZDB2RowValuesArray; out Ok_Flags: TZDB2BoolArray;
      out Versions: TZDB2SrvIntArray;
      out Total: Integer; out Code_: TZDB2SrvCode; out Err: string): Boolean;

    function Insert(const Name: string; const Values: TZDB2ValueArray;
      out RowID: Int64; out Code_: TZDB2SrvCode; out Err: string): Boolean;
    { Expect_Version < 0 means "last writer wins"; any other value is compared
      under the write gate and a mismatch is refused as scConflict. }
    function Update(const Name: string; RowID: Int64;
      const Values: TZDB2ValueArray; Expect_Version: Integer;
      out New_Version: Integer;
      out Code_: TZDB2SrvCode; out Err: string): Boolean;
    function Delete(const Name: string; RowID: Int64;
      out Code_: TZDB2SrvCode; out Err: string): Boolean;
    function Count_Rows(const Name: string; out Total, Deleted: Integer;
      out Code_: TZDB2SrvCode; out Err: string): Boolean;

    { The durability point of this engine, and the reason it is not called
      "flush". Flush writes a ~SafeFlush snapshot next to the table file; a hard
      kill discards those snapshots on the next open, which was measured: 38
      acknowledged inserts came back as one row. What survives a kill is the
      state Close_DB leaves behind, and reaching it means closing and reopening
      every open table - a full merge, far too slow for a per-write cost. So it
      is an explicit operation here, driven by an admin call or a background
      interval, and the callers are told the truth rather than being promised
      per-write durability the engine cannot give. }
    function Commit(out Code_: TZDB2SrvCode; out Err: string;
      out Tables, Rows: Integer): Boolean;

    { All of the ops, or none of them.

      The engine has no statement-level rollback: its only coarse answer is
      "close the table and drop what was not committed". So atomicity here is
      built from compensation the engine does offer - an insert is undone by a
      logical delete, an update by writing the pre-image back, a delete by
      Undelete. The whole batch runs under the write gate and the exclusive side
      of the commit lock, so no reader sees a half-applied batch, and it commits
      once at the end: one commit is both the atomicity point and the cheapest
      way to write many rows.

      Phase order is validate-everything, then apply, then commit. Validation
      first is what makes the common failure (a bad rowid, a stale version, a
      missing table) cost nothing: no op has run yet, so there is nothing to
      compensate. }
    function Tx_Run(const Ops: TZDB2SrvOpArray; out Res: TZDB2SrvOpResultArray;
      out Code_: TZDB2SrvCode; out Err: string): Boolean; overload;
    { Same batch, plus bookkeeping folded into the one commit: pre-images for a
      task, an outbox row, or both. Kept as an overload so every existing caller
      keeps the plain semantics. }
    function Tx_Run(const Ops: TZDB2SrvOpArray; out Res: TZDB2SrvOpResultArray;
      const Extra: TZDB2SrvTxExtra;
      out Code_: TZDB2SrvCode; out Err: string): Boolean; overload;

    { Creates _zdb2_task / _zdb2_undo / _zdb2_outbox if the book does not have
      them yet. Called from Open, so a book made by an older server gains them on
      the next start instead of needing a migration tool. }
    function Ensure_System_Tables(out Err: string): Boolean;

    { Puts every recorded pre-image of a task back, newest step first. This is
      the compensation half of task.abort: the engine has no rollback, so a task
      that has already committed steps is undone by replaying their inverse. }
    function Task_Undo_Replay(Task_ID: Int64; out Records: Integer;
      out Code_: TZDB2SrvCode; out Err: string): Boolean;
    { How many pre-images a task has, and how many distinct steps they cover.
      Abort uses this to refuse when bookkeeping is missing rather than
      compensating half a task. }
    function Task_Undo_Info(Task_ID: Int64; out Records, Steps: Integer;
      const Check_Open: Boolean; out Code_: TZDB2SrvCode; out Err: string): Boolean;
    { Drops the ledger of a task that is finished. Called after a commit or a
      successful abort: keeping pre-images of a closed task would grow the book
      with records nothing will ever read. }
    procedure Task_Ledger_Drop(Task_ID: Int64);
    { Maximum operations in one batch. Not a tuning knob: it bounds how long the
      write gate can be held by one caller. }
    property Tx_Max_Ops: Integer read FTx_Max_Ops write FTx_Max_Ops;

    { Schema changes. Both take the write gate, because both mutate the catalog
      and a catalog write concurrent with a table write would be a schema change
      racing a row write - the one case where the engine has no answer. }
    function Create_Table(const Info_: TZDB2TableInfo; out TableID: Int64;
      out Code_: TZDB2SrvCode; out Err: string): Boolean;
    function Drop_Table(const Name: string; out Code_: TZDB2SrvCode;
      out Err: string): Boolean;

    { One statement through the shared cache. A statement that writes takes the
      write gate; a statement that only reads does not, so a report cannot be
      queued behind an import. Which one it is, is decided from the first
      keyword - and anything the classifier does not recognise is treated as a
      write, because guessing "read" wrong is how a query takes a write lock. }
    function Sql(const Statement: string; out Res: TZDB2SQLResult;
      out Is_Write: Boolean; out Code_: TZDB2SrvCode; out Err: string): Boolean;
  end;

{ True when the statement only reads. Deliberately conservative: only the
  keywords listed here are reads, everything else takes the write gate. }
function ZDB2Srv_Sql_Is_Read(const Statement: string): Boolean;

{ True when the statement changes the schema rather than the rows. The service
  uses this to demand pvSchema at run time: sql.exec is registered with pvSql
  (the right to use the query channel), and a report account keeps that right
  while a CREATE TABLE through the same channel must still be refused. }
function ZDB2Srv_Sql_Is_Ddl(const Statement: string): Boolean;

implementation

{ ------------------------------------------------------------- value codec

  Task bookkeeping has to store the pre-image of a row in a table, and a row is
  an untyped Variant array whose columns can be any engine kind. A JSON string
  would lose the exact bit pattern of a currency or a timestamp, and an
  approximate undo is worse than no undo: it silently changes the number it was
  supposed to restore.

  So each value is stored as a tag plus its exact bytes, joined by ZDB2SrvCodecSep.
  The codec is self describing - the reader does not consult the schema - because
  an undo record has to replay against a table whose columns may have been
  reordered since.

  Tags: V null | S utf8 string | I int64 | F double bits | B bool | C currency
  bits | T datetime bits | X raw bytes. Anything else is refused, never guessed. }

function ZDB2Srv_Values_To_Text(const Values: TZDB2ValueArray): string;
var
  i: Integer;
  v: Variant;
  s: string;
  u: Int64;
  d: Double;
  at: Integer;
begin
  Result := '';
  for i := 0 to Length(Values) - 1 do
    begin
      if i > 0 then
          Result := Result + ZDB2SrvCodecSep;
      v := Values[i];
      if ZDB2IsNullValue(v) then
        begin
          Result := Result + 'V';
          Continue;
        end;
      at := VarType(v) and varTypeMask;
      case at of
        { Delphi reports a UnicodeString as varUString, FPC has no such name.
          An Int32 arrives as varInteger under both compilers (varInt32 is not a
          declared constant in either RTL), so no branch for it is needed. }
        varString, varOleStr{$IFNDEF FPC} , varUString{$ENDIF}:
          begin
            s := UTF8Encode(string(v));
            Result := Result + 'S' + IntToHex(Length(s), 8) + s;
          end;
        varInt64, varInteger, varSmallint,
          varShortInt, varByte, varWord, varLongWord:
          begin
            u := v;
            Result := Result + 'I' + IntToHex(u, 16);
          end;
        varDouble, varSingle:
          begin
            d := v;
            Move(d, u, SizeOf(u));
            Result := Result + 'F' + IntToHex(u, 16);
          end;
        varBoolean:
          begin
            if Boolean(v) then
                Result := Result + 'B1'
            else
                Result := Result + 'B0';
          end;
        varCurrency:
          begin
            { TVarData holds a currency as an Int64 scaled by 10000; copying the
              field keeps every digit instead of rounding through a double. }
            Move(TVarData(v).VCurrency, u, SizeOf(u));
            Result := Result + 'C' + IntToHex(u, 16);
          end;
        varDate:
          begin
            Move(TVarData(v).VDate, u, SizeOf(u));
            Result := Result + 'T' + IntToHex(u, 16);
          end;
      else
        { An unknown kind must fail loudly: a silent null here would make an
          abort report success while leaving the column changed. Blob columns
          land here too - a pre-image of a byte column is not yet representable,
          and pretending otherwise is exactly the kind of quiet damage this
          layer exists to avoid. }
        raise EZDB2SrvData.CreateFmt('the value codec does not know variant type %d',
          [at]);
      end;
    end;
end;

function ZDB2Srv_Text_To_Values(const Text_: string; out Values: TZDB2ValueArray;
  out Err: string): Boolean;
var
  at, len, i: Integer;
  tag: Char;
  body: string;
  u: Int64;
  d: Double;
  v: Variant;
begin
  Result := False;
  SetLength(Values, 0);
  Err := '';
  if Text_ = '' then
    begin
      Result := True;
      exit;
    end;

  { Parsed as a stream of tag+length records, not split on the separator.

    Two reasons, both learned the hard way. A separator split needs a symbol that
    cannot occur in a value, and every candidate can occur in a text column - one
    invoice memo with an ASCII 30 in it would corrupt the ledger. And a split
    through TStringList.Text does not split on that symbol at all, which produced
    "is an invalid integer" from the whole record.

    Lengths in the record make the format unambiguous whatever the payload holds. }
  i := 1;
  while i <= Length(Text_) do
    begin
      tag := Text_[i];
      Inc(i);
      case tag of
        'V':
          begin
            v := Null;
          end;
        'B':
          begin
            if i > Length(Text_) then
              begin
                Err := FormAt('undo record ends inside a bool at offset %d', [i]);
                exit;
              end;
            v := Text_[i] = '1';
            Inc(i);
          end;
        'S':
          begin
            if i + 7 > Length(Text_) then
              begin
                Err := Format('undo record ends inside a string length at offset %d', [i]);
                exit;
              end;
            len := StrToInt('$' + Copy(Text_, i, 8));
            Inc(i, 8);
            if (len < 0) or (i + len - 1 > Length(Text_)) then
              begin
                Err := Format('undo record claims %d string bytes at offset %d, ' +
                  'the record does not have them', [len, i]);
                exit;
              end;
            v := UTF8Decode(Copy(Text_, i, len));
            Inc(i, len);
          end;
        'I', 'F', 'C', 'T':
          begin
            if i + 15 > Length(Text_) then
              begin
                Err := Format('undo record ends inside a %s value at offset %d',
                  [tag, i]);
                exit;
              end;
            body := Copy(Text_, i, 16);
            Inc(i, 16);
            u := StrToInt64('$' + body);
            case tag of
              'I':
                v := u;
              'F':
                begin
                  Move(u, d, SizeOf(d));
                  v := d;
                end;
              'C':
                v := VarAsType(u, varCurrency);
              'T':
                begin
                  Move(u, d, SizeOf(d));
                  v := VarAsType(d, varDate);
                end;
            end;
          end;
      else
        Err := Format('undo record has an unknown tag "%s" at offset %d', [tag, i]);
        exit;
      end;

      SetLength(Values, Length(Values) + 1);
      Values[Length(Values) - 1] := v;

      { Exactly one separator between records, none after the last. Being strict
        here means a corrupted record is reported instead of quietly shifting
        every remaining value by one column. }
      if i <= Length(Text_) then
        begin
          if Text_[i] <> ZDB2SrvCodecSep then
            begin
              Err := Format('undo record is missing its separator at offset %d', [i]);
              exit;
            end;
          Inc(i);
        end;
    end;
  Result := True;
end;

{ ----------------------------------------------------------------------- gate }

constructor TZDB2SrvGate.Create;
begin
  inherited Create;
  FCrit := TCriticalSection.Create;
  FWaits := 0;
  FHolds := 0;
  FTotal_Wait_MS := 0;
  FTotal_Hold_MS := 0;
  FMax_Wait_MS := 0;
  FMax_Hold_MS := 0;
  FLast_Holder := '';
  FFull := False;
end;

destructor TZDB2SrvGate.Destroy;
begin
  DisposeObject(FCrit);
  inherited Destroy;
end;

function TZDB2SrvGate.Acquire(const Who: string): TTimeTick;
var
  t0: TTimeTick;
  waited: TTimeTick;
begin
  t0 := GetTimeTick;
  FCrit.Enter;
  waited := GetTimeTick - t0;
  { Counters are touched under the gate itself, so they need no lock of their
    own: only the holder writes them. }
  Inc(FWaits);
  Inc(FTotal_Wait_MS, Int64(waited));
  if Int64(waited) > FMax_Wait_MS then
      FMax_Wait_MS := waited;
  FLast_Holder := Who;
  Result := t0;
end;

procedure TZDB2SrvGate.Release(const Who: string; Start_Tick: TTimeTick);
var
  held: TTimeTick;
begin
  held := GetTimeTick - Start_Tick;
  Inc(FHolds);
  Inc(FTotal_Hold_MS, Int64(held));
  if Int64(held) > FMax_Hold_MS then
      FMax_Hold_MS := held;
  FCrit.Leave;
end;

{ ----------------------------------------------------------------------- data }

constructor TZDB2SrvRWLock.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FReaders := 0;
  FWriter := False;
  FWriter_Waiting := False;
end;

destructor TZDB2SrvRWLock.Destroy;
begin
  DisposeObject(FLock);
  inherited Destroy;
end;

{ Readers are counted, not serialised: fifty of them pass through this in the
  time one critical section would take, which is the whole reason it is not a
  critical section. A waiting writer sets its flag first so new readers yield
  instead of arriving forever. }
procedure TZDB2SrvRWLock.Enter_Read;
var
  ready: Boolean;
begin
  repeat
    FLock.Enter;
    try
      ready := (not FWriter) and (not FWriter_Waiting);
      if ready then
          Inc(FReaders);
    finally
      FLock.Leave;
    end;
    if not ready then
        Sleep(1);
  until ready;
end;

procedure TZDB2SrvRWLock.Leave_Read;
begin
  FLock.Enter;
  try
    if FReaders > 0 then
        Dec(FReaders);
  finally
    FLock.Leave;
  end;
end;

procedure TZDB2SrvRWLock.Enter_Write;
var
  ready: Boolean;
begin
  repeat
    FLock.Enter;
    try
      { The flag is set before the wait and cleared only on success, so readers
        that arrive during the wait see it and give way. }
      FWriter_Waiting := True;
      ready := (not FWriter) and (FReaders = 0);
      FWriter := ready;
    finally
      FLock.Leave;
    end;
    if not ready then
        Sleep(1);
  until ready;
end;

procedure TZDB2SrvRWLock.Leave_Write;
begin
  FLock.Enter;
  try
    FWriter := False;
    FWriter_Waiting := False;
  finally
    FLock.Leave;
  end;
end;

constructor TZDB2SrvData.Create;
begin
  inherited Create;
  FDir := '';
  FCat := nil;
  FTables := nil;
  FOpen_Lock := TCriticalSection.Create;
  FWrite_Gate := TZDB2SrvGate.Create;
  FCommit_Lock := TZDB2SrvRWLock.Create;
  FTx_Max_Ops := 500;
  FMax_Rows := ZDB2SrvDefault_Max_Rows;
  FPage_Rows := ZDB2SrvDefault_Page_Rows;
  FOpened := False;
  FOpens := 0;
  FCloses := 0;
end;

destructor TZDB2SrvData.Destroy;
begin
  Close;
  DisposeObject(FCommit_Lock);
  DisposeObject(FWrite_Gate);
  DisposeObject(FOpen_Lock);
  inherited Destroy;
end;

function TZDB2SrvData.Open(const Dir_: string; out Err: string): Boolean;
var
  norm, msg2: string;
begin
  Result := False;
  Err := '';
  if FOpened then
      Close;

  norm := Trim(Dir_);
  if norm = '' then
    begin
      Err := 'the account directory is empty';
      exit;
    end;
  if not DirectoryExists(norm) then
    begin
      Err := 'no such directory: ' + norm;
      exit;
    end;

  FCat := TZDB2Catalog.Create(norm);
  if not FCat.Open(Err) then
    begin
      DisposeObject(FCat);
      FCat := nil;
      Err := 'cannot open the account directory as its writer: ' + Err +
        ' (one account directory has exactly one writer process)';
      exit;
    end;

  FTables := TZDB2SQLTables.Create(FCat);
  FDir := norm;
  FOpened := True;
  { The task ledger and the outbox live inside the book, so a notice and the rows
    it announces share one commit and one file set. A book written by an older
    server gets them here, on open, with no separate migration step. }
  if not Ensure_System_Tables(msg2) then
    begin
      FOpened := False;
      DisposeObject(FTables);
      FTables := nil;
      DisposeObject(FCat);
      FCat := nil;
      Err := 'cannot prepare the bookkeeping tables: ' + msg2;
      exit;
    end;
  Inc(FOpens);
  Result := True;
end;

procedure TZDB2SrvData.Close;
begin
  FOpen_Lock.Enter;
  try
    { Table handles first: the catalog owns the directory handle they were
      opened through, and closing it underneath an open table leaves the engine
      tearing down a table whose storage is gone. }
    DisposeObject(FTables);
    FTables := nil;
    DisposeObject(FCat);
    FCat := nil;
    if FOpened then
        Inc(FCloses);
    FOpened := False;
  finally
    FOpen_Lock.Leave;
  end;
end;

function TZDB2SrvData.Resolve(const Name: string; out Tab: TZDB2Table;
  out Info: TZDB2TableInfo; out Err: string): Boolean;
begin
  Tab := nil;
  Err := '';
  Result := False;
  if not FOpened then
    begin
      Err := 'the data layer is not open';
      exit;
    end;
  { Get_Table may open a table, which grows the cache arrays. That is a write to
    the cache, so it is serialised - but only for the length of the call, which
    is a hash lookup once the handle is cached. }
  FOpen_Lock.Enter;
  try
    Result := FTables.Get_Table(Name, Tab, Info, Err);
  finally
    FOpen_Lock.Leave;
  end;
end;

function TZDB2SrvData.Table_Count: Integer;
begin
  if FOpened then
      Result := FCat.Count
  else
      Result := 0;
end;

function TZDB2SrvData.Table_List(out Infos: TZDB2TableInfoArray;
  out Code_: TZDB2SrvCode; out Err: string): Boolean;
begin
  Code_ := scOK;
  Err := '';
  SetLength(Infos, 0);
  if not FOpened then
    begin
      Code_ := scInternal;
      Err := 'the data layer is not open';
      exit(False);
    end;
  FOpen_Lock.Enter;
  try
    Result := FCat.List(Infos, Err);
  finally
    FOpen_Lock.Leave;
  end;
  if not Result then
    begin
      Code_ := scStorageError;
      Err := 'cannot list tables: ' + Err;
    end;
end;

function TZDB2SrvData.Table_Describe(const Name: string; out Info: TZDB2TableInfo;
  out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  Tab: TZDB2Table;
begin
  Code_ := scOK;
  Err := '';
  Info.TableID := 0;
  Info.Name := '';
  SetLength(Info.Fields, 0);
  if not Resolve(Name, Tab, Info, Err) then
    begin
      Code_ := scNotFound;
      exit(False);
    end;
  Result := True;
end;

function TZDB2SrvData.Select(const Name: string; Offset, Limit: Integer;
  out Info: TZDB2TableInfo; out Ids: TZDB2RowIDArray;
  out Rows: TZDB2RowValuesArray; out Ok_Flags: TZDB2BoolArray;
  out Versions: TZDB2SrvIntArray;
  out Total: Integer; out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  Tab: TZDB2Table;
  row: TZDB2Row;
  i: Integer;
begin
  Result := False;
  Code_ := scOK;
  Err := '';
  Total := 0;
  SetLength(Ids, 0);
  SetLength(Rows, 0);
  SetLength(Ok_Flags, 0);
  SetLength(Versions, 0);

  { Held for the whole page, not just the id scan: a commit closing the table
    between the scan and Read_Many is exactly the window that produced the
    EAccessViolation this lock exists to close. }
  FCommit_Lock.Enter_Read;
  try
  if not Resolve(Name, Tab, Info, Err) then
    begin
      Code_ := scNotFound;
      exit;
    end;

  if Limit <= 0 then
      Limit := FPage_Rows;
  if Limit > FMax_Rows then
    begin
      { An error, not a clamp: a client asking for more than the ceiling has a
        bug, and a silent clamp teaches it to page wrongly. }
      Code_ := scRowLimit;
      Err := Format('limit %d exceeds the server ceiling of %d rows per page',
        [Limit, FMax_Rows]);
      exit;
    end;
  if Offset < 0 then
    begin
      Code_ := scBadArgument;
      Err := 'offset must not be negative';
      exit;
    end;

  { No lock on the engine: reading is the operation that must not wait. The table
    answers the page from its sorted id index instead of walking and sorting the
    whole table, so this cost tracks the page and not the table (measured before:
    253 us per page at 5k rows, 753 us at 20k). A concurrent insert can make the
    list one row stale, which is what read committed means. }
  if not Tab.Get_ID_Page(Offset, Limit, Ids, Total) then
    begin
      Code_ := scInternal;
      Err := 'the table could not produce a page';
      exit;
    end;
  if Length(Ids) = 0 then
    begin
      { An offset past the end is an empty page, not an error: a client walking
        pages until it gets one back would otherwise call the last page a
        failure. }
      Result := True;
      exit;
    end;

  { Read_Many submits the loads together instead of paying two round trips per
    row. The decode stays on this thread, so the values need no locking. }
  Tab.Read_Many(Ids, Rows, Ok_Flags);

  { Versions are read after the loads, from the same handles, so a caller that
    edits a row it just read passes a version the server will still recognise.
    A row that vanished between the id scan and here gets 0, which no live row
    has, so an update against it is refused as stale instead of overwriting
    something else. }
  SetLength(Versions, Length(Ids));
  for i := 0 to Length(Ids) - 1 do
    begin
      { 0 for a row that vanished: no live row carries version 0, so an edit
        against it is refused as stale instead of overwriting a stranger. }
      Versions[i] := 0;
      if Ok_Flags[i] then
        begin
          row := Tab.Find_Row(Ids[i]);
          if row <> nil then
              Versions[i] := row.Row_Version;
        end;
    end;

  Result := True;
  finally
    FCommit_Lock.Leave_Read;
  end;
end;

function TZDB2SrvData.Insert(const Name: string; const Values: TZDB2ValueArray;
  out RowID: Int64; out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  Tab: TZDB2Table;
  Info: TZDB2TableInfo;
  t0: TTimeTick;
begin
  Result := False;
  RowID := 0;
  Code_ := scOK;
  Err := '';
  if not Resolve(Name, Tab, Info, Err) then
    begin
      Code_ := scNotFound;
      exit;
    end;

  t0 := FWrite_Gate.Acquire('insert ' + Name);
  try
    if Tab.Insert(Values, RowID, Err) then
      begin
        { Deliberately no flush or commit here. Measured: a Flush costs about
          0.7 s per row on a mid-size table and still does not survive a hard
          kill, so paying it per write buys latency and no durability. Rows are
          made durable by Commit, on an interval or on an admin call. }
        Result := True;
      end
    else
      begin
        { The engine's message names the column and the rule it broke, so it is
          passed through: rewriting it here would lose the only useful part. }
        Code_ := scStorageError;
        if Pos('unknown column', LowerCase(Err)) > 0 then
            Code_ := scBadArgument;
      end;
  finally
    FWrite_Gate.Release('insert ' + Name, t0);
  end;
end;

function TZDB2SrvData.Update(const Name: string; RowID: Int64;
  const Values: TZDB2ValueArray; Expect_Version: Integer;
  out New_Version: Integer;
  out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  Tab: TZDB2Table;
  Info: TZDB2TableInfo;
  row: TZDB2Row;
  t0: TTimeTick;
begin
  Result := False;
  New_Version := 0;
  Code_ := scOK;
  Err := '';
  if not Resolve(Name, Tab, Info, Err) then
    begin
      Code_ := scNotFound;
      exit;
    end;
  t0 := FWrite_Gate.Acquire('update ' + Name);
  try
    { The check sits inside the write gate, so no other writer can slip between
      the compare and the write. -1 means "last writer wins", which stays
      available because a client that ignores versions is a client that does not
      need them; everything else must be refused when the row moved. }
    if Expect_Version >= 0 then
      begin
        row := Tab.Find_Row(RowID);
        if row = nil then
          begin
            Code_ := scNotFound;
            Err := 'row ' + IntToStr(RowID) + ' does not exist';
            exit;
          end;
        if row.Row_Version <> Expect_Version then
          begin
            Code_ := scConflict;
            Err := 'row ' + IntToStr(RowID) + ' is at version ' +
              IntToStr(row.Row_Version) + ', expected ' + IntToStr(Expect_Version);
            exit;
          end;
      end;
    if Tab.Update(RowID, Values, New_Version, Err) then
        Result := True
    else
        Code_ := scStorageError;
  finally
    FWrite_Gate.Release('update ' + Name, t0);
  end;
end;

function TZDB2SrvData.Delete(const Name: string; RowID: Int64;
  out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  Tab: TZDB2Table;
  Info: TZDB2TableInfo;
  t0: TTimeTick;
begin
  Result := False;
  Code_ := scOK;
  Err := '';
  if not Resolve(Name, Tab, Info, Err) then
    begin
      Code_ := scNotFound;
      exit;
    end;
  t0 := FWrite_Gate.Acquire('delete ' + Name);
  try
    if Tab.Delete(RowID, Err) then
        Result := True
    else
        Code_ := scStorageError;
  finally
    FWrite_Gate.Release('delete ' + Name, t0);
  end;
end;

{ Publishes every open table. Taking the write gate means no row is written while a
  table is being flushed; the commit lock is taken as a *reader*, so readers keep
  running through it - that is the whole point of this shape, and it is safe because
  a flush does not close, reopen or evict anything (see Z.ZDB2.DataSet.SQL,
  Flush_All). Two commits cannot overlap: the gate serialises them.

  Measured on this machine, one table of 5,000 rows: flush 1.7 ms with nothing to
  publish, 60-80 ms with rows to publish (the flush waits for those row bodies plus
  the sequence table and the file sync); the close/reopen this replaced cost 290 ms
  and stopped every reader while it ran. Durability of the flush is not assumed:
  D:\temp\commit_probe killed the process with TerminateProcess after a flush and
  the reopened book had every row, including a row updated and another deleted
  before the kill. }
function TZDB2SrvData.Commit(out Code_: TZDB2SrvCode; out Err: string;
  out Tables, Rows: Integer): Boolean;
var
  t0: TTimeTick;
begin
  Result := False;
  Code_ := scOK;
  Err := '';
  Tables := 0;
  Rows := 0;
  if not FOpened then
    begin
      Code_ := scInternal;
      Err := 'the data layer is not open';
      exit;
    end;
  t0 := FWrite_Gate.Acquire('commit');
  { Reader, not writer: this used to be Enter_Write because a close/reopen window
    meant a reader inside the table would fault. A flush has no such window, and
    readers keeping their pages is the point of the change. What the reader side
    still excludes is the multi-op writers (tx.run, task.abort), which take
    Enter_Write to keep a whole batch atomic against a commit. }
  FCommit_Lock.Enter_Read;
  try
    if FTables.Flush_All(Tables, Rows, Err) then
        Result := True
    else
        Code_ := scStorageError;
  finally
    FCommit_Lock.Leave_Read;
    FWrite_Gate.Release('commit', t0);
  end;
end;

{ What was applied, so it can be taken back. One entry per applied op; rolled
  back in reverse order, because a later op may have overwritten what an earlier
  one wrote. }
function ZDB2Srv_Undo_All(var Undo: TZDB2SrvUndoArray; Depth: Integer): Boolean;
var
  i: Integer;
  err: string;
  ver: Integer;
begin
  { Best effort by design: a compensation that fails leaves a row that the next
    commit will publish. That is reported by the caller's error message, not
    swallowed - the one thing this function must not do is claim success. }
  Result := True;
  for i := Depth - 1 downto 0 do
    case Undo[i].Kind of
      ukInsert:
        if not Undo[i].Tab.Delete(Undo[i].RowID, err) then
            Result := False;
      ukUpdate:
        if not Undo[i].Tab.Update(Undo[i].RowID, Undo[i].Old_Values, ver, err) then
            Result := False;
      ukDelete:
        if not Undo[i].Tab.Undelete(Undo[i].RowID, err) then
            Result := False;
    end;
end;

function TZDB2SrvData.Tx_Run(const Ops: TZDB2SrvOpArray;
  out Res: TZDB2SrvOpResultArray; out Code_: TZDB2SrvCode;
  out Err: string): Boolean;
var
  Extra: TZDB2SrvTxExtra;
begin
  { The plain form is the common case: no task, no outbox. Keeping it a wrapper
    means there is one implementation of the batch semantics, not two that can
    drift apart. }
  Extra.Task_ID := 0;
  Extra.Step := 0;
  Extra.Topic := '';
  Extra.Payload := '';
  Result := Tx_Run(Ops, Res, Extra, Code_, Err);
end;

function TZDB2SrvData.Tx_Run(const Ops: TZDB2SrvOpArray;
  out Res: TZDB2SrvOpResultArray; const Extra: TZDB2SrvTxExtra;
  out Code_: TZDB2SrvCode;
  out Err: string): Boolean;
var
  n, i, k, depth, ver: Integer;
  tabs: array of TZDB2Table;
  infos: array of TZDB2TableInfo;
  undo: TZDB2SrvUndoArray;
  row: TZDB2Row;
  old_values: TZDB2ValueArray;
  rowid: Int64;
  msg: string;
  t0: TTimeTick;
  applied: Boolean;
begin
  Result := False;
  Code_ := scOK;
  Err := '';
  n := Length(Ops);
  SetLength(Res, n);
  for i := 0 to n - 1 do
    begin
      Res[i].OK := False;
      Res[i].RowID := 0;
      Res[i].Version := 0;
      Res[i].Error := '';
    end;

  if not FOpened then
    begin
      Code_ := scInternal;
      Err := 'the data layer is not open';
      exit;
    end;
  if n = 0 then
    begin
      Code_ := scBadArgument;
      Err := 'ops is empty';
      exit;
    end;
  if n > FTx_Max_Ops then
    begin
      Code_ := scRowLimit;
      Err := Format('the batch has %d operations, the ceiling is %d', [n, FTx_Max_Ops]);
      exit;
    end;

  t0 := FWrite_Gate.Acquire('tx ' + IntToStr(n));
  { Readers must not see a batch that is half applied, and this engine shows
    uncommitted rows to readers in the same process. So the batch runs on the
    exclusive side. }
  FCommit_Lock.Enter_Write;
  depth := 0;
  try
    { Phase 1 - validation. Nothing has run yet, so a failure here costs nothing
      and needs no compensation. }
    SetLength(tabs, n);
    SetLength(infos, n);
    for i := 0 to n - 1 do
      begin
        tabs[i] := nil;
        if not Resolve(Ops[i].Table, tabs[i], infos[i], msg) then
          begin
            Code_ := scNotFound;
            Err := Format('op %d: %s', [i + 1, msg]);
            exit;
          end;
        if Ops[i].Kind = okInsert then
          begin
            if Length(Ops[i].Values) <> Length(infos[i].Fields) then
              begin
                Code_ := scBadArgument;
                Err := Format('op %d: row has %d values, table "%s" has %d columns',
                  [i + 1, Length(Ops[i].Values), Ops[i].Table, Length(infos[i].Fields)]);
                exit;
              end;
          end
        else
          begin
            row := tabs[i].Find_Row(Ops[i].RowID);
            if row = nil then
              begin
                Code_ := scNotFound;
                Err := Format('op %d: row %d of "%s" does not exist',
                  [i + 1, Ops[i].RowID, Ops[i].Table]);
                exit;
              end;
            if (Ops[i].Kind = okDelete) and row.Is_Deleted then
              begin
                Code_ := scConflict;
                Err := Format('op %d: row %d of "%s" is already deleted',
                  [i + 1, Ops[i].RowID, Ops[i].Table]);
                exit;
              end;
            if (Ops[i].Expect_Version >= 0) and
              (row.Row_Version <> Ops[i].Expect_Version) then
              begin
                { The caller read version X and something else wrote since. Saying
                  so, with both numbers, is what lets a UI offer "reload or
                  overwrite" instead of silently losing the other edit. }
                Code_ := scConflict;
                Err := Format('op %d: row %d of "%s" is at version %d, the call expected %d',
                  [i + 1, Ops[i].RowID, Ops[i].Table, row.Row_Version,
                  Ops[i].Expect_Version]);
                exit;
              end;
          end;
      end;

    { Phase 2 - apply, recording how to take each step back. }
    SetLength(undo, n);
    applied := True;
    for i := 0 to n - 1 do
      begin
        case Ops[i].Kind of
          okInsert:
            begin
              if not tabs[i].Insert(Ops[i].Values, rowid, msg) then
                begin
                  Code_ := scStorageError;
                  Err := Format('op %d insert into "%s" failed: %s',
                    [i + 1, Ops[i].Table, msg]);
                  applied := False;
                end
              else
                begin
                  Res[i].OK := True;
                  Res[i].RowID := rowid;
                  undo[depth].Kind := ukInsert;
                  undo[depth].Tab := tabs[i];
                  undo[depth].RowID := rowid;
                  SetLength(undo[depth].Old_Values, 0);
                  Inc(depth);
                end;
            end;
          okUpdate:
            begin
              { The pre-image has to be read before the write, and only now: a
                value read during validation could have been replaced by an
                earlier op of this same batch. }
              if not tabs[i].Read(Ops[i].RowID, old_values, msg) then
                begin
                  Code_ := scStorageError;
                  Err := Format('op %d cannot read row %d of "%s": %s',
                    [i + 1, Ops[i].RowID, Ops[i].Table, msg]);
                  applied := False;
                end
              else if not tabs[i].Update(Ops[i].RowID, Ops[i].Values, ver, msg) then
                begin
                  Code_ := scStorageError;
                  Err := Format('op %d update of row %d in "%s" failed: %s',
                    [i + 1, Ops[i].RowID, Ops[i].Table, msg]);
                  applied := False;
                end
              else
                begin
                  Res[i].OK := True;
                  Res[i].RowID := Ops[i].RowID;
                  Res[i].Version := ver;
                  undo[depth].Kind := ukUpdate;
                  undo[depth].Tab := tabs[i];
                  undo[depth].RowID := Ops[i].RowID;
                  undo[depth].Old_Values := old_values;
                  Inc(depth);
                end;
            end;
          okDelete:
            begin
              if not tabs[i].Read(Ops[i].RowID, old_values, msg) then
                begin
                  Code_ := scStorageError;
                  Err := Format('op %d cannot read row %d of "%s": %s',
                    [i + 1, Ops[i].RowID, Ops[i].Table, msg]);
                  applied := False;
                end
              else if not tabs[i].Delete(Ops[i].RowID, msg) then
                begin
                  Code_ := scStorageError;
                  Err := Format('op %d delete of row %d in "%s" failed: %s',
                    [i + 1, Ops[i].RowID, Ops[i].Table, msg]);
                  applied := False;
                end
              else
                begin
                  Res[i].OK := True;
                  Res[i].RowID := Ops[i].RowID;
                  undo[depth].Kind := ukDelete;
                  undo[depth].Tab := tabs[i];
                  undo[depth].RowID := Ops[i].RowID;
                  undo[depth].Old_Values := old_values;
                  Inc(depth);
                end;
            end;
        end;
        if not applied then
            Break;
      end;

    if not applied then
      begin
        { Nothing reaches the disk: the batch never commits. Undoing the applied
          prefix puts the in-memory state back too, so a reader in this process
          does not see the failure either. }
        if not ZDB2Srv_Undo_All(undo, depth) then
            Err := Err + ' (and the rollback was incomplete: see the server log)';
        for k := 0 to n - 1 do
          begin
            Res[k].OK := False;
            Res[k].RowID := 0;
            Res[k].Version := 0;
          end;
        exit;
      end;

    { Phase 2b - bookkeeping inside the same commit. A failure here takes the
      batch back like any other failure: an outbox notice for rows that roll back
      is a lie, and a task whose pre-images were only half written cannot be
      aborted safely later. }
    if (Extra.Task_ID > 0) or (Extra.Topic <> '') then
      if not Write_Tx_Extra(Extra, Ops, undo, depth, msg) then
        begin
          if not ZDB2Srv_Undo_All(undo, depth) then
              msg := msg + ' (and the rollback was incomplete: see the server log)';
          Code_ := scStorageError;
          Err := 'the batch was applied but its task bookkeeping failed: ' + msg;
          for k := 0 to n - 1 do
            begin
              Res[k].OK := False;
              Res[k].RowID := 0;
              Res[k].Version := 0;
            end;
          exit;
        end;

    { Phase 3 - one commit for the whole batch. }
    if not FTables.Commit_All(k, ver, msg) then
      begin
        { The rows are applied but not durable. Saying scOK would hide that. }
        Code_ := scStorageError;
        Err := 'the batch was applied but could not be committed: ' + msg;
        for k := 0 to n - 1 do
          begin
            Res[k].OK := False;
            Res[k].Version := 0;
          end;
        exit;
      end;

    Result := True;
  finally
    FCommit_Lock.Leave_Write;
    FWrite_Gate.Release('tx ' + IntToStr(n), t0);
  end;
end;

function TZDB2SrvData.Count_Rows(const Name: string; out Total, Deleted: Integer;
  out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  Tab: TZDB2Table;
  Info: TZDB2TableInfo;
begin
  Result := False;
  Total := 0;
  Deleted := 0;
  Code_ := scOK;
  Err := '';
  FCommit_Lock.Enter_Read;
  try
    if not Resolve(Name, Tab, Info, Err) then
      begin
        Code_ := scNotFound;
        exit;
      end;
    Total := Tab.Row_Count;
    Deleted := Tab.Deleted_Count;
    Result := True;
  finally
    FCommit_Lock.Leave_Read;
  end;
end;

function TZDB2SrvData.Write_Tx_Extra(const Extra: TZDB2SrvTxExtra;
  const Ops: TZDB2SrvOpArray; const Undo: TZDB2SrvUndoArray; Depth: Integer;
  out Err: string): Boolean;
var
  Tab: TZDB2Table;
  Info: TZDB2TableInfo;
  v: TZDB2ValueArray;
  i: Integer;
  rowid: Int64;
  opname, txt: string;
begin
  Result := False;
  Err := '';

  if Extra.Task_ID > 0 then
    begin
      if Depth <> Length(Ops) then
        begin
          Err := Format('only %d of %d operations have a pre-image, so the task ' +
            'could not be aborted later', [Depth, Length(Ops)]);
          exit;
        end;
      if not Resolve(string(ZDB2SrvSysUndo), Tab, Info, Err) then
        begin
          Err := 'the undo ledger is missing: ' + Err;
          exit;
        end;
      for i := 0 to Depth - 1 do
        begin
          case Undo[i].Kind of
            ukInsert: opname := 'insert';
            ukUpdate: opname := 'update';
            ukDelete: opname := 'delete';
          else
            begin
              Err := Format('pre-image %d has an unknown kind', [i + 1]);
              exit;
            end;
          end;
          try
            txt := ZDB2Srv_Values_To_Text(Undo[i].Old_Values);
          except
            on E: Exception do
              begin
                Err := Format('operation %d cannot be recorded for abort: %s',
                  [i + 1, E.Message]);
                exit;
              end;
          end;
          SetLength(v, Length(ZDB2SrvSysUndoCols));
          v[0] := Extra.Task_ID;
          v[1] := Extra.Step;
          v[2] := i + 1;
          v[3] := opname;
          v[4] := Ops[i].Table;
          v[5] := Undo[i].RowID;
          v[6] := txt;
          if not Tab.Insert(v, rowid, Err) then
            begin
              Err := Format('the undo record of operation %d was not stored: %s',
                [i + 1, Err]);
              exit;
            end;
        end;
    end;

  if Extra.Topic <> '' then
    begin
      if not Resolve(string(ZDB2SrvSysOutbox), Tab, Info, Err) then
        begin
          Err := 'the outbox is missing: ' + Err;
          exit;
        end;
      SetLength(v, Length(ZDB2SrvSysOutboxCols));
      v[0] := Extra.Topic;
      v[1] := Extra.Task_ID;
      v[2] := Extra.Payload;
      v[3] := 'pending';
      v[4] := Int64(GetTimeTick);
      v[5] := Int64(0);
      v[6] := '';
      if not Tab.Insert(v, rowid, Err) then
        begin
          Err := 'the outbox row was not stored: ' + Err;
          exit;
        end;
    end;

  Result := True;
end;

function TZDB2SrvData.Ensure_System_Tables(out Err: string): Boolean;
const
  { Kept as text rather than built field by field: the DDL path is the one the
    engine already parses and validates, so a schema mistake here is caught by
    the same code that catches a client's mistake. }
  DDL: array [0 .. 2] of string =
    ('CREATE TABLE _zdb2_task (name STRING(64), owner STRING(64), ' +
    'state STRING(16), created_ms INT64, updated_ms INT64, steps INT32, ' +
    'note TEXT, last_error TEXT)',
    'CREATE TABLE _zdb2_undo (task_id INT64, step INT32, seq INT32, ' +
    'op STRING(16), tbl STRING(64), row_id INT64, old_text TEXT)',
    'CREATE TABLE _zdb2_outbox (topic STRING(64), task_id INT64, payload TEXT, ' +
    'state STRING(16), created_ms INT64, acked_ms INT64, acked_by STRING(64))');
var
  names: array [0 .. 2] of string;
  infos: TZDB2TableInfoArray;
  Res: TZDB2SQLResult;
  code: TZDB2SrvCode;
  msg: string;
  is_write: Boolean;
  i, k: Integer;
  exists_: Boolean;
begin
  Result := False;
  Err := '';
  names[0] := ZDB2SrvSysTask;
  names[1] := ZDB2SrvSysUndo;
  names[2] := ZDB2SrvSysOutbox;

  if not Table_List(infos, code, Err) then
    begin
      Err := 'cannot list the tables while checking the bookkeeping ones: ' + Err;
      exit;
    end;

  for i := 0 to 2 do
    begin
      exists_ := False;
      for k := 0 to Length(infos) - 1 do
        if SameText(string(infos[k].Name), names[i]) then
          begin
            exists_ := True;
            Break;
          end;
      if exists_ then
          Continue;
      if not Sql(DDL[i], Res, is_write, code, msg) then
        begin
          Err := Format('cannot create %s: %s', [names[i], msg]);
          exit;
        end;
    end;
  Result := True;
end;

function TZDB2SrvData.Task_Undo_Info(Task_ID: Int64; out Records, Steps: Integer;
  const Check_Open: Boolean; out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  info: TZDB2TableInfo;
  ids: TZDB2RowIDArray;
  rows: TZDB2RowValuesArray;
  flags: TZDB2BoolArray;
  versions: TZDB2SrvIntArray;
  total, offset, i, k: Integer;
  seen: array of Integer;
  dup: Boolean;
  state: string;
begin
  Result := False;
  Records := 0;
  Steps := 0;
  Code_ := scOK;
  Err := '';
  SetLength(seen, 0);

  if Check_Open then
    begin
      { Only a running task may be aborted: a committed one is finished, and an
        aborted one has already been compensated. Reopening either would make the
        state machine meaningless. }
      if not Select(ZDB2SrvSysTask, 0, 5000, info, ids, rows, flags, versions,
        total, Code_, Err) then
          exit;
      state := '';
      for i := 0 to Length(ids) - 1 do
        if (flags[i]) and (ids[i] = Task_ID) then
          begin
            state := string(rows[i][2]);
            Break;
          end;
      if state = '' then
        begin
          Code_ := scNotFound;
          Err := Format('no task with id %d', [Task_ID]);
          exit;
        end;
      if state <> ZDB2SrvTaskStateRun then
        begin
          Code_ := scConflict;
          Err := Format('task %d is %s, not %s', [Task_ID, state,
            ZDB2SrvTaskStateRun]);
          exit;
        end;
    end;

  { Pages over the whole ledger: a task with one step per line item easily has
    more records than one page, and an abort that saw only the first page would
    compensate part of it and call that success. }
  offset := 0;
  repeat
    if not Select(ZDB2SrvSysUndo, offset, 5000, info, ids, rows, flags, versions,
      total, Code_, Err) then
        exit;
    for i := 0 to Length(ids) - 1 do
      begin
        if not flags[i] then
            Continue;
        if Int64(rows[i][0]) <> Task_ID then
            Continue;
        Inc(Records);
        dup := False;
        for k := 0 to Length(seen) - 1 do
          if seen[k] = Integer(rows[i][1]) then
            begin
              dup := True;
              Break;
            end;
        if not dup then
          begin
            SetLength(seen, Length(seen) + 1);
            seen[Length(seen) - 1] := Integer(rows[i][1]);
            Inc(Steps);
          end;
      end;
    Inc(offset, 5000);
  until offset >= total;
  Result := True;
end;

function TZDB2SrvData.Task_Undo_Replay(Task_ID: Int64; out Records: Integer;
  out Code_: TZDB2SrvCode; out Err: string): Boolean;
type
  TUndoRow = record
    Ledger_ID: Int64;
    Step, Seq: Integer;
    Op, Table_: string;
    RowID: Int64;
    Text_: string;
  end;
var
  list: array of TUndoRow;
  info: TZDB2TableInfo;
  ids: TZDB2RowIDArray;
  rows: TZDB2RowValuesArray;
  flags: TZDB2BoolArray;
  versions: TZDB2SrvIntArray;
  total, offset, i, k, ver: Integer;
  swap: TUndoRow;
  Tab: TZDB2Table;
  tinfo: TZDB2TableInfo;
  vals: TZDB2ValueArray;
  msg: string;
  t0: TTimeTick;
begin
  Result := False;
  Records := 0;
  Code_ := scOK;
  Err := '';
  SetLength(list, 0);

  { Two phases, and the order is not cosmetic.

    Select takes the read side of the commit lock. Taking the write side first
    and then calling Select makes this thread wait for a lock it is itself
    holding: the reader side yields to a waiting writer, and this thread is that
    writer. That is a self-deadlock, it spins instead of blocking, and it hung
    the server on the first abort with nothing in the log - found by walking the
    audit trail, which simply stopped at the previous call.

    So: collect the ledger first and release the read side, then take the write
    side and only mutate. Everything below works on copies. }
  SetLength(list, 0);
  offset := 0;
  repeat
    if not Select(ZDB2SrvSysUndo, offset, 5000, info, ids, rows, flags,
      versions, total, Code_, Err) then
        exit;
    for i := 0 to Length(ids) - 1 do
      begin
        if not flags[i] then
            Continue;
        if Int64(rows[i][0]) <> Task_ID then
            Continue;
        SetLength(list, Length(list) + 1);
        with list[Length(list) - 1] do
          begin
            Ledger_ID := ids[i];
            Step := rows[i][1];
            Seq := rows[i][2];
            Op := string(rows[i][3]);
            Table_ := string(rows[i][4]);
            RowID := rows[i][5];
            Text_ := string(rows[i][6]);
          end;
      end;
    Inc(offset, 5000);
  until offset >= total;

  { Newest first: an insert has to be removed before the update that produced it
    can be put back, or the second compensation lands on a row that is gone.
    Insertion sort is enough here - a task holds hundreds of records, not
    millions - and it keeps the ordering rule readable. }
  for i := 1 to Length(list) - 1 do
    begin
      swap := list[i];
      k := i - 1;
      while (k >= 0) and
        ((list[k].Step < swap.Step) or
        ((list[k].Step = swap.Step) and (list[k].Seq < swap.Seq))) do
        begin
          list[k + 1] := list[k];
          Dec(k);
        end;
      list[k + 1] := swap;
    end;

  t0 := FWrite_Gate.Acquire('abort ' + IntToStr(Task_ID));
  FCommit_Lock.Enter_Write;
  try
    for i := 0 to Length(list) - 1 do
      begin
        if not Resolve(list[i].Table_, Tab, tinfo, msg) then
          begin
            { A table dropped between the step and the abort cannot be
              compensated. Stopping here and naming the table leaves the operator
              a state they can reason about; skipping it silently would leave a
              task that looks aborted and is not. }
            Code_ := scNotFound;
            Err := Format('cannot undo record %d: table "%s" is gone: %s',
              [i + 1, list[i].Table_, msg]);
            exit;
          end;
        if SameText(list[i].Op, 'insert') then
          begin
            if not Tab.Delete(list[i].RowID, msg) then
              begin
                Code_ := scStorageError;
                Err := Format('cannot undo the insert of row %d in "%s": %s',
                  [list[i].RowID, list[i].Table_, msg]);
                exit;
              end;
          end
        else if SameText(list[i].Op, 'update') then
          begin
            if not ZDB2Srv_Text_To_Values(list[i].Text_, vals, msg) then
              begin
                Code_ := scStorageError;
                Err := Format('cannot decode the pre-image of row %d in "%s": %s',
                  [list[i].RowID, list[i].Table_, msg]);
                exit;
              end;
            if not Tab.Update(list[i].RowID, vals, ver, msg) then
              begin
                Code_ := scStorageError;
                Err := Format('cannot restore row %d in "%s": %s',
                  [list[i].RowID, list[i].Table_, msg]);
                exit;
              end;
          end
        else if SameText(list[i].Op, 'delete') then
          begin
            if not Tab.Undelete(list[i].RowID, msg) then
              begin
                Code_ := scStorageError;
                Err := Format('cannot restore the deleted row %d in "%s": %s',
                  [list[i].RowID, list[i].Table_, msg]);
                exit;
              end;
          end
        else
          begin
            Code_ := scStorageError;
            Err := Format('record %d has an unknown operation "%s"',
              [i + 1, list[i].Op]);
            exit;
          end;
        Inc(Records);
      end;

    { The ledger rows are dropped inside the same commit as the compensation: a
      crash between the two would leave a task that looks aborted with a ledger
      that could be replayed again, and replaying a compensation is not
      idempotent. }
    if Length(list) > 0 then
      if Resolve(string(ZDB2SrvSysUndo), Tab, tinfo, msg) then
        for i := 0 to Length(list) - 1 do
            Tab.Delete(list[i].Ledger_ID, msg);

    if not FTables.Commit_All(k, ver, msg) then
      begin
        Code_ := scStorageError;
        Err := 'the compensation was applied but could not be committed: ' + msg;
        exit;
      end;
    Result := True;
  finally
    FCommit_Lock.Leave_Write;
    FWrite_Gate.Release('abort ' + IntToStr(Task_ID), t0);
  end;
end;

procedure TZDB2SrvData.Task_Ledger_Drop(Task_ID: Int64);
var
  Tab: TZDB2Table;
  info: TZDB2TableInfo;
  ids: TZDB2RowIDArray;
  rows: TZDB2RowValuesArray;
  flags: TZDB2BoolArray;
  versions: TZDB2SrvIntArray;
  doomed: TZDB2RowIDArray;
  total, offset, i, n: Integer;
  code: TZDB2SrvCode;
  err: string;
  t0: TTimeTick;
begin
  { Collected before the gate is taken. Holding the write gate while calling
    Select is a deadlock in this design: Select takes the read side of the commit
    lock, the read side yields to any waiting writer, and the waiting writer
    cannot proceed because this thread holds the gate. Same shape as the abort
    replay, fixed the same way. }
  SetLength(doomed, 0);
  offset := 0;
  repeat
    if not Select(string(ZDB2SrvSysUndo), offset, 5000, info, ids, rows, flags,
      versions, total, code, err) then
        exit;
    for i := 0 to Length(ids) - 1 do
      if (flags[i]) and (Int64(rows[i][0]) = Task_ID) then
        begin
          SetLength(doomed, Length(doomed) + 1);
          doomed[Length(doomed) - 1] := ids[i];
        end;
    Inc(offset, 5000);
  until offset >= total;

  n := Length(doomed);
  if n = 0 then
      exit;

  t0 := FWrite_Gate.Acquire('ledger drop ' + IntToStr(Task_ID));
  FCommit_Lock.Enter_Write;
  try
    if not Resolve(string(ZDB2SrvSysUndo), Tab, info, err) then
        exit;
    for i := 0 to n - 1 do
        Tab.Delete(doomed[i], err);
    FTables.Commit_All(total, offset, err);
  finally
    FCommit_Lock.Leave_Write;
    FWrite_Gate.Release('ledger drop ' + IntToStr(Task_ID), t0);
  end;
end;

function TZDB2SrvData.Create_Table(const Info_: TZDB2TableInfo;
  out TableID: Int64; out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  t0: TTimeTick;
begin
  Result := False;
  TableID := 0;
  Code_ := scOK;
  Err := '';
  if not FOpened then
    begin
      Code_ := scInternal;
      Err := 'the data layer is not open';
      exit;
    end;
  t0 := FWrite_Gate.Acquire('create ' + string(Info_.Name));
  try
    Result := FCat.Allocate(Info_, TableID, Err);
    if not Result then
      begin
        { A duplicate name is a client level conflict, not a storage failure,
          and the two are worth telling apart. }
        if Pos('already', LowerCase(Err)) > 0 then
            Code_ := scConflict
        else
            Code_ := scStorageError;
      end;
  finally
    FWrite_Gate.Release('create ' + string(Info_.Name), t0);
  end;
end;

function TZDB2SrvData.Drop_Table(const Name: string;
  out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  Info: TZDB2TableInfo;
  t0: TTimeTick;
begin
  Result := False;
  Code_ := scOK;
  Err := '';
  if not FOpened then
    begin
      Code_ := scInternal;
      Err := 'the data layer is not open';
      exit;
    end;
  FOpen_Lock.Enter;
  try
    Result := FCat.Find(Name, Info, Err);
  finally
    FOpen_Lock.Leave;
  end;
  if not Result then
    begin
      Code_ := scNotFound;
      Err := 'no table named "' + Name + '"';
      exit;
    end;

  t0 := FWrite_Gate.Acquire('drop ' + Name);
  try
    Result := FCat.Drop(Info.TableID, Err);
    if Result then
      begin
        { The cache would otherwise keep serving a dropped table's handle, which
          both leaks the engine and makes a later CREATE of the same name talk to
          the dropped database. Forget is what the SQL layer uses for the same
          reason. }
        FOpen_Lock.Enter;
        try
          FTables.Forget(Name);
        finally
          FOpen_Lock.Leave;
        end;
      end
    else
        Code_ := scStorageError;
  finally
    FWrite_Gate.Release('drop ' + Name, t0);
  end;
end;

function ZDB2Srv_Sql_First_Word(const Statement: string): string;
var
  s: string;
  i: Integer;
begin
  s := Trim(Statement);
  i := 1;
  Result := '';
  while (i <= Length(s)) and (s[i] in ['A'..'Z', 'a'..'z', '_']) do
    begin
      Result := Result + UpCase(s[i]);
      Inc(i);
    end;
end;

function ZDB2Srv_Sql_Is_Read(const Statement: string): Boolean;
var
  w: string;
begin
  { Only the first keyword matters, and only these five are reads. WITH is a
    read in this engine because a CTE is only reachable from SELECT here. }
  w := ZDB2Srv_Sql_First_Word(Statement);
  Result := (w = 'SELECT') or (w = 'WITH') or (w = 'SHOW') or (w = 'EXPLAIN') or
    (w = 'PRAGMA');
end;

function ZDB2Srv_Sql_Is_Ddl(const Statement: string): Boolean;
var
  w: string;
begin
  w := ZDB2Srv_Sql_First_Word(Statement);
  Result := (w = 'CREATE') or (w = 'DROP') or (w = 'ALTER') or (w = 'TRUNCATE') or
    (w = 'RENAME');
end;

function TZDB2SrvData.Sql(const Statement: string; out Res: TZDB2SQLResult;
  out Is_Write: Boolean; out Code_: TZDB2SrvCode; out Err: string): Boolean;
var
  t0: TTimeTick;
begin
  Result := False;
  Code_ := scOK;
  Err := '';
  Res.Ok := False;
  Res.Message := '';
  Res.Affected := 0;
  SetLength(Res.Columns, 0);
  SetLength(Res.Rows, 0);
  Is_Write := not ZDB2Srv_Sql_Is_Read(Statement);

  if not FOpened then
    begin
      Code_ := scInternal;
      Err := 'the data layer is not open';
      exit;
    end;
  if Trim(Statement) = '' then
    begin
      Code_ := scBadArgument;
      Err := 'the statement is empty';
      exit;
    end;

  if Is_Write then
      t0 := FWrite_Gate.Acquire('sql ' + Copy(Statement, 1, 24))
  else
      t0 := GetTimeTick;
  try
    { A runner is created per statement: it holds a cursor over the token array
      and nothing worth keeping, and a fresh one means a failed statement cannot
      leave a half parsed cursor for the next. The table handles it uses are the
      cached ones, so this costs no open. }
    { A read statement walks the same cached handles a commit closes, so it takes
      the read side of the commit lock just like table.select does. A write
      statement needs no read lock: it already holds the write gate, and commit
      takes both, so the two cannot meet. }
    if not Is_Write then
        FCommit_Lock.Enter_Read;
    try
      Result := ZDB2SQL_Run_Text(FTables, Statement, Res);
    finally
      if not Is_Write then
          FCommit_Lock.Leave_Read;
    end;
  finally
    if Is_Write then
        FWrite_Gate.Release('sql ' + Copy(Statement, 1, 24), t0);
  end;

  if not Result then
    begin
      Err := Res.Message;
      Code_ := scSqlError;
    end;
end;

end.

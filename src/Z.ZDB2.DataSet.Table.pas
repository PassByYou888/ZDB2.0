unit Z.ZDB2.DataSet.Table;
{ Catalog and table of the ZDB2 relational layer.

  Two kinds of database live here, and both are plain Lite databases:

    catalog   one row per table, the row body being the schema blob produced by
              ZDB2EncodeSchema. Small, always fully extracted on open.
    table     one file per table, the row body being a TZDB2Row payload. Opened
              with a header-only scan, so opening a large table costs 56 bytes
              plus the null bitmap per row and no field data at all.

  Why one file per table instead of one file for the database: a Lite database
  is one block space with one block size and one backup unit. A table that holds
  megabyte blobs and a table that holds a few integers want different block
  sizes, a backup of one table should be possible without copying everything,
  and a damaged file should cost one table instead of the database. The catalog
  is the only shared point, and it holds nothing but schemas.

  Identity: TableID is allocated by the catalog and never reused. It is stamped
  into every row header, so a row that ends up in the wrong file is detectable
  (see TZDB2Table.Read, which refuses a row whose TableID disagrees). RowID is
  the Lite Sequence_ID, which the engine keeps stable across updates - that is
  what makes rowid usable as a foreign key.

  Layer discipline: only TZDB2_Lite / TZDB2_Lite_Data (layer 5), the row and
  type units above it, and the memory stream helpers. No block space, no queue,
  no thread engine internals. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Variants, Classes,
  { The row-id index below is guarded by Z.Core's TCritical rather than a raw
    TCriticalSection: same mutual exclusion, but it is the lock every other unit
    in this library already uses, and it is what keeps the unit building under
    both FPC and dcc64 with one spelling. }
  { Only for GetLastError, used to tell a locked database from an unreadable one.
    The unit exists on Windows only; on the Posix targets the reason is left
    generic instead of pulling in a unit the platform does not have. }
  {$IFDEF MSWINDOWS}
    {$IFDEF FPC} Windows, {$ELSE} Winapi.Windows, {$ENDIF}
  {$ENDIF}
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.MemoryStream, Z.TextDataEngine,
  Z.Cipher, Z.ZDB2.Thread, Z.ZDB2.Thread.LiteData,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Row, Z.ZDB2.DataSet.Backup.Gate;

const
  { How many submitted rows may sit in the engine queue before Insert_Pending
    waits. The queue is the pipeline; letting it grow without bound trades memory
    for nothing (the same back pressure the VideoDB and perf tools apply). }
  ZDB2Table_Batch_Queue_High = 512;

  { Rows submitted between automatic checkpoints. Without one, a batch holds every
    body until End_Batch: 20k rows measured 125 MB and 780 rows/s; a flush every
    2048 rows measured 3963 rows/s at 57 MB. The flush is what lets the engine
    recycle, so it pays for itself many times over. }
  ZDB2Table_Batch_Checkpoint_Rows = 2048;

  { Catalog file names. Kept as constants so the tooling layer can find them
    without knowing the naming code. }
  ZDB2Catalog_Conf_File = 'catalog.conf';
  ZDB2Catalog_Script_Name = 'catalog';
  ZDB2Catalog_Record_Magic: Cardinal = $5441435A; // 'ZCAT'
  ZDB2Catalog_Record_Version = 1;

  { Table file names: <dir>\t_<tableid>.conf, script name t_<tableid>. }
  ZDB2Table_Conf_Prefix = 't_';
  ZDB2Table_Conf_Ext = '.conf';

  { Block size for a row database. 4 KB keeps a typical row in one block, so a
    row read is one block read; anything larger chains blocks underneath, which
    the row layer already tolerates (02_row exercises it with 256 byte blocks). }
  ZDB2Table_Block_Size = 4096;

type
  TZDB2RowIDArray = array of Int64;
  TZDB2TableInfoArray = array of TZDB2TableInfo;

  { One catalog record: the schema blob of one table, plus the id in front so a
    listing never has to decode a blob to know which table it is looking at.

    A dropped table keeps its record and is only marked: the row still holds the
    highest id ever handed out, which is what stops a new table from inheriting a
    number that other tables may still reference. }
  TZDB2CatalogRecord = class(TZDB2_Lite_Data)
  public
    TableID: Int64;
    Dropped: Boolean;
    Blob: TBytes;
    function Make_Data_Source: TMS64;
    function Decode_From_ZDB2_Data(Data_Source: TMem64; Update_: Boolean): TMS64; override;
  end;

  { The catalog: allocate, find, load, list and drop table definitions. }
  TZDB2Catalog = class(TObject)
  private
    FDir: U_String;
    FConf: U_String;
    FLite: TZDB2_Lite;
    FOpened: Boolean;
    FRead_Only: Boolean;
    { High water mark of the table ids this catalog has handed out or seen. The
      marshal list alone is not enough: Save_And_Free_Data frees the record it has
      just stored and the engine only puts it back into the list on its own time,
      so two Allocate calls in a row could both read "max is 1" and hand out the
      same id again. That is a silent overwrite of one table by the next, and it
      showed up on the faster machine first. }
    FNext_ID: Int64;
    function Next_Table_ID: Int64;
  public
    constructor Create(const Dir_: U_String);
    destructor Destroy; override;
    { Read_Only_ opens the catalog database with a shared read handle instead of an
      exclusive write one. That is what lets several read-only datasets in one
      process sit on the same directory: the engine opens a writer with no share
      flags (exclusive) and a reader with share-deny-none. A missing catalog is an
      error in this mode - a reader must never create one. }
    function Open(out Error_Text: string; Read_Only_: Boolean = False): Boolean;
    procedure Close;
    property Opened: Boolean read FOpened;
    property Dir: U_String read FDir;
    property Conf_File: U_String read FConf;
    function Count: Integer;
    { Validates the definition, allocates the next TableID, stores the schema.
      The id inside Info_ is ignored and overwritten with the allocated one. }
    function Allocate(const Info_: TZDB2TableInfo; out TableID: Int64;
      out Error_Text: string): Boolean;
    function Find(const Name_: RawByteString; out Info: TZDB2TableInfo;
      out Error_Text: string): Boolean;
    function Load(TableID: Int64; out Info: TZDB2TableInfo;
      out Error_Text: string): Boolean;
    function Drop(TableID: Int64; out Error_Text: string): Boolean;
    { Replaces the stored definition of one table, in place: the record keeps its
      TableID and its position, only the blob changes. This is what ALTER TABLE
      commits, so the rules are the same as Allocate's: the id must exist, the name
      must be unique among the live tables, and the id inside Info_ must match. }
    function Rewrite_Schema(TableID: Int64; const Info_: TZDB2TableInfo;
      out Error_Text: string): Boolean;
    function List(out Infos: TZDB2TableInfoArray; out Error_Text: string): Boolean;

    { Writes a standalone copy of the catalog into Dest_Dir_ while the catalog
      stays open. Use_Hot_Copy selects the engine's dynamic copy technology,
      which reads committed chunks while writers keep running; without it the
      static copy is used, and the caller is expected to have stopped writers.
      The copy keeps the file names, so it restores as a normal database
      folder. }
    function Snapshot_To(const Dest_Dir_: U_String; Use_Hot_Copy: Boolean;
      out Error_Text: string): Boolean;
  end;

  { One table: rows of one schema, stored in its own Lite database. }
  { Arrays for the batched reader: one decoded row per slot, and whether that
    slot produced a row at all. }
  TZDB2RowValuesArray = array of TZDB2ValueArray;
  TZDB2BoolArray = array of Boolean;

  TZDB2Table = class(TObject)
  private
    FDir: U_String;
    FConf: U_String;
    FInfo: TZDB2TableInfo;
    FLite: TZDB2_Lite;
    FOpened: Boolean;
    FRead_Only: Boolean;
    FBitmap_Bytes: Integer;
    FBatching: Boolean;
    FBatch_Count: Integer;
    FUncommitted_Rows: Integer;
    { Row-id index: the ascending list of live RowIDs, plus whether it still
      matches the table.

      Why it exists: paging used to walk the whole engine list and sort it on
      every page, so one page of 25 rows cost a full table scan - measured at
      253 us for 5,000 rows and 753 us for 20,000, i.e. the cost tracked the
      table, not the page. The index pays that scan once per change instead of
      once per page, and a page then copies its own slice out of a sorted array.

      Correctness rules, all of them deliberate:
        - It is published only by Get_IDs / Get_ID_Page, always sorted, always
          under FID_Guard, and always a private copy. A reader never walks an
          array a writer can touch.
        - An insert keeps it valid by appending, because the engine hands out
          Sequence_IDs strictly increasing within one open. If an id ever arrives
          that is not greater than the last one, the index is dropped instead of
          being patched: a wrong sorted list would silently hide rows.
        - A delete removes its id in place (binary search + move), anything else
          that changes the live set (undelete, end of a batch) drops it.
        - It is per table object and per process, which matches the documented
          model: one writer process, readers via that process. A row committed by
          another process was already invisible here before this index existed. }
    FID_Guard: TCritical;
    FIDs: TZDB2RowIDArray;
    FIDs_Valid: Boolean;
    FIDs_Walks: Integer;
    FIDs_Served: Integer;
    { Protects the row objects' metadata cache, not the page wait, and it is a
      correctness lock rather than a throughput knob.

      Why: every row caches its parsed header and null bitmap (TZDB2Row.FHeader,
      FNullMap). A decode writes those fields, two readers decoding overlapping
      rows would write them at once, and FNullMap is a reference-counted dynamic
      array - a shared write there is not a wrong answer, it is a leak and a
      possible double free. The completion slot used to be stored on the row too
      (TZDB2Row.Read_Slot), which is what actually corrupted payloads: six threads,
      ten seconds, 880,851 reads and 564,155 of them carrying another row's
      values. That field is gone: the slot now travels as the per-submission token
      of Async_Load_Stream_X, so a completion knows its own request.

      What it still costs: the submit scan and the decode of one page run one at a
      time (~tens of us per page), while the part that actually takes time - the
      wait for the engine - is outside the lock. Two readers on one table therefore
      overlap; only their row-metadata writes are ordered. Writers never take this
      lock, and readers still do not wait for a commit. }
    FRead_Guard: TCritical;
    { Walks the engine list and returns the ascending live ids. No locking of its
      own: the caller holds FID_Guard. }
    function ID_Scan: TZDB2RowIDArray;
    procedure ID_Index_Drop;
    procedure ID_Index_Append(RowID: Int64);
    procedure ID_Index_Remove(RowID: Int64);
    { Row + values check shared by Insert and Insert_Pending: defaults, length,
      and validation before the engine allocates a single byte. }
    function Prepare_Values(const Values: TZDB2ValueArray; out Filled: TZDB2ValueArray;
      out Error_Text: string): Boolean;
    procedure Scan_Stats(out Live, Deleted: Integer);
    { Counts rows whose header never landed. Pure read: the row layer already
      treats them as absent, this only makes the number visible so a reopen after
      a crash can report "3 inserts did not complete" instead of guessing. }
    function Count_Uncommitted: Integer;
  public
    constructor Create(const Dir_: U_String; const Info_: TZDB2TableInfo);
    destructor Destroy; override;
    function Open(out Error_Text: string; Read_Only_: Boolean = False): Boolean;
    procedure Close;
    property Opened: Boolean read FOpened;
    { Rows found on open whose header was never stored (a kill between the
      position record and the row body) and therefore hidden as deleted. Non-zero
      means the previous process died mid insert; the rows that did land are
      untouched, this is the count of inserts that never completed. }
    property Uncommitted_Rows: Integer read FUncommitted_Rows;
    property Info: TZDB2TableInfo read FInfo;
    property Conf_File: U_String read FConf;
    function Table_ID: Int64;
    function Table_Name: RawByteString;
    function Find_Row(RowID: Int64): TZDB2Row;

    { Insert one row. NULL values are replaced by the column default when the
      schema defines one, which is what a client that omits a column expects. }
    function Insert(const Values: TZDB2ValueArray; out RowID: Int64;
      out Error_Text: string): Boolean;

    { Bulk insert. Insert waits for the IO thread on every row - measured at
      ~30 ms per row, 33 rows/s - because Save_And_Free_Data is synchronous. The
      engine's own fast path is the async one (see Z.AI.FaceDB and the VideoDB
      tools), so a batch is: submit every row, keep the queue bounded, then flush
      once. Row ids are only real after End_Batch; that is why they are not
      handed back per row.

      usage:
        table.Begin_Batch;
        for ... do table.Insert_Pending(values, err);
        if table.End_Batch(inserted, err) then ... }
    procedure Begin_Batch;
    function Insert_Pending(const Values: TZDB2ValueArray; out Error_Text: string): Boolean;
    function End_Batch(out Inserted: Integer; out Error_Text: string): Boolean;
    function Batching: Boolean;

    { Push the queue to disk and let the engine recycle what it no longer needs.
      A long batch holds every submitted row's body in memory until a flush, which
      measured at ~6 KB per row; calling this every few thousand rows keeps the
      working set flat at the cost of one flush. }
    function Checkpoint(out Error_Text: string): Boolean;

    { Read one live row. A deleted row is refused, not silently returned. }
    function Read(RowID: Int64; out Values: TZDB2ValueArray;
      out Error_Text: string): Boolean;

    { Read a page of rows with the reads in flight at the same time. One Read is
      two IO round trips - measured at 18 rows/s, which makes paging a 20k table a
      coffee break. This submits a chunk of async loads, waits once for the chunk,
      then decodes; the decode stays on the calling thread, so the values come back
      in a plain array with no locking. Ok_Flags[i] is False for an id that is
      missing or deleted; the count returned is the number of successful rows. }
    function Read_Many(const IDs: TZDB2RowIDArray; out Rows: TZDB2RowValuesArray;
      out Ok_Flags: TZDB2BoolArray): Integer;
    { Replace the whole row, keeping the RowID. The row version is bumped, which
      is what a later optimistic locking layer will compare against. }
    function Update(RowID: Int64; const Values: TZDB2ValueArray;
      out New_Version: Integer; out Error_Text: string): Boolean;
    { Logical delete and its undo. The payload and checksum stay untouched. }
    function Delete(RowID: Int64; out Error_Text: string): Boolean;
    function Undelete(RowID: Int64; out Error_Text: string): Boolean;

    function Row_Count: Integer; // live rows
    function Deleted_Count: Integer;
    function Total: Integer; // live + deleted
    { Ascending RowID list, the scan primitive the dataset layer will page over. }
    function Get_IDs(out IDs: TZDB2RowIDArray; Include_Deleted: Boolean): Integer;
    { One page of row ids plus the total, without materialising the whole list.
      This is what a paging caller wants: Offset past the end returns an empty
      page with Total set, never an error. Limit <= 0 returns ids only. }
    function Get_ID_Page(Offset, Limit: Integer;
      out IDs: TZDB2RowIDArray; out Total: Integer): Boolean;
    { Live rows straight from the index when it is valid, so a count does not
      allocate a full id array that the caller throws away. }
    function Live_Count: Integer;
    { Diagnostics for sys.stats: how often the index had to be rebuilt and how
      many page reads it served. A high served/walks ratio means reads dominate,
      which is the case the index was built for. }
    property ID_Index_Walks: Integer read FIDs_Walks;
    property ID_Index_Served: Integer read FIDs_Served;
    procedure Flush;
    function Database_Size: Int64;

    { Same contract as TZDB2Catalog.Snapshot_To, for one table. }
    function Snapshot_To(const Dest_Dir_: U_String; Use_Hot_Copy: Boolean;
      out Error_Text: string): Boolean;
  end;

implementation

{ Why a database file would not open. The space layer reports a plain False, which
  the caller would otherwise see as "cannot open" with no reason - and the reason
  matters, because "somebody else has it open" is a normal, recoverable situation
  (the other window, the other copy of the program) while "the file is gone" is
  not. The check opens the data file itself: if that fails with a sharing
  violation, the file is fine and merely in use. }
function ZDB2_Explain_Open_Failure(const Db_File_, Base_: U_String): string;
var
  h: THandle;
  e: Integer;
begin
  Result := Base_.Text;
  if not umlFileExists(Db_File_) then
    begin
      { A missing data file whose .damaged sibling is sitting next to it was
        quarantined by an earlier failed open. Saying only "does not exist" sends
        the operator looking for a file that is right there under another name. }
      if umlFileExists(Db_File_ + '.damaged') then
          Result := Result + ' (quarantined after a failed open; damaged copy kept as "' +
            (Db_File_ + '.damaged').Text + '")'
      else
          Result := Result + ' (the data file does not exist)';
      exit;
    end;
  h := SysUtils.FileOpen(Db_File_.Text, fmOpenReadWrite or fmShareExclusive);
  if h = THandle(-1) then
    begin
      { The platform error is the only way to tell "in use" from "no permission",
        and only Windows numbers it the same way everywhere. On other platforms the
        wording stays generic rather than guessing a cause. }
      e := 0;
      {$IFDEF MSWINDOWS}
      e := GetLastError;
      {$ENDIF}
      if (e = 32) or (e = 33) then
          Result := Result + ' (the database is already open for writing by this process or another one)'
      else if e <> 0 then
          Result := Result + ' (' + SysUtils.SysErrorMessage(e) + ')'
      else
          Result := Result + ' (the database file cannot be opened for writing)';
    end
  else
      SysUtils.FileClose(h);
end;

{ ZDB2_TRACE_PAGE=1 turns on the per page timing print in Read_Many. Cached because
  Read_Many runs once per visible page. }
var
  Page_Trace_Cache: Integer = -1;

function Page_Trace_On: Boolean;
begin
  if Page_Trace_Cache < 0 then
      Page_Trace_Cache := Ord(SysUtils.GetEnvironmentVariable('ZDB2_TRACE_PAGE') = '1');
  Result := Page_Trace_Cache = 1;
end;

{ Every write path runs inside the backup gate when one exists. Nil gate (the
  default) costs one comparison; a wait-mode backup holding the gate makes the
  next write queue here until the set is complete. Reads deliberately do not
  take the gate - a wait-mode backup is a copy, not a schema change. }
procedure Gate_Begin;
begin
  if ZDB2Backup_Gate <> nil then
      ZDB2Backup_Gate.Enter_Task;
end;

procedure Gate_End;
begin
  if ZDB2Backup_Gate <> nil then
      ZDB2Backup_Gate.Leave_Task;
end;

{ --------------------------------------------------------- batched row reader }

type
  { Collects one async load per row. The engine runs the completion on a worker
    thread, so the counter is atomic and each slot is written by exactly one
    callback; the decode itself happens later, on the caller's thread.
    The slot arrives as the submission token, never via the row: the row is shared
    by every reader of this table, the token is private to one submission. }
  TZDB2Read_Collector = class(TObject)
  public
    Buffers: array of TBytes;
    Pending: Integer; // submissions still in flight
    Failed: Integer;
    { One reference for the caller plus one per in-flight submission; whoever
      drops the last one frees the object. Without this, a page that gives up on
      a wedged engine (see the deadline in Read_Many) would free the buffers while
      a completion is still on its way in, and the late callback would write into
      freed memory - the failure mode this whole file is trying to remove. }
    Refs: Integer;
    { Trace only: when the first and last completion callback actually arrived,
      relative to the page submission, so a slow page can be attributed to the
      engine instead of to the wait loop. }
    First_CB_Tick: TTimeTick;
    Last_CB_Tick: TTimeTick;
    constructor Create;
    procedure Add_Ref;
    procedure Release;
    procedure On_Data_At(Sender: TZDB2_Th_Engine_Data; Stream: TMS64; Successed: Boolean;
      Token: Pointer);
  end;

constructor TZDB2Read_Collector.Create;
begin
  inherited Create;
  { One reference belongs to the caller that created it. }
  Refs := 1;
  Pending := 0;
  Failed := 0;
end;

procedure TZDB2Read_Collector.Add_Ref;
begin
  AtomInc(Refs);
end;

procedure TZDB2Read_Collector.Release;
begin
  if AtomDec(Refs) = 0 then
      Free;
end;

procedure TZDB2Read_Collector.On_Data_At(Sender: TZDB2_Th_Engine_Data;
  Stream: TMS64; Successed: Boolean; Token: Pointer);
var
  slot: Integer;
  tk: TTimeTick;
begin
  tk := GetTimeTick();
  if First_CB_Tick = 0 then
      First_CB_Tick := tk;
  Last_CB_Tick := tk;
  try
    { Slot zero is address zero, so nil is a legitimate token and must not be
      treated as "no slot". The range check below is the guard.
      NativeInt, not PtrInt: PtrInt exists in FPC's System but is not declared in
      Delphi 13's, and this unit has to compile under both (dcc64 stops here with
      E2003). NativeInt is in System on both toolchains. }
    slot := NativeInt(Token);
    if (slot >= 0) and (slot < Length(Buffers)) then
      begin
        if Successed and (Stream <> nil) and (Stream.Size > 0) then
          begin
            SetLength(Buffers[slot], Stream.Size);
            Stream.Position := 0;
            Stream.ReadPtr(@Buffers[slot][0], Stream.Size);
          end
        else
            AtomInc(Failed);
      end;
  finally
    AtomDec(Pending);
    Release;
  end;
end;

{ ------------------------------------------------------- TZDB2CatalogRecord }

function TZDB2CatalogRecord.Make_Data_Source: TMS64;
var
  m: TMS64;
  len: Int32;
  state: Byte;
begin
  m := TMS64.Create;
  len := Length(Blob);
  if Dropped then
      state := 1
  else
      state := 0;
  m.Write64(TableID, SizeOf(Int64));
  m.Write64(len, SizeOf(Int32));
  m.Write64(state, SizeOf(Byte));
  if len > 0 then
      m.WritePtr(@Blob[0], len);
  Result := m;
end;

function TZDB2CatalogRecord.Decode_From_ZDB2_Data(Data_Source: TMem64;
  Update_: Boolean): TMS64;
var
  body: TMS64;
  p: PAnsiChar;
  len: Int32;
  state: Byte;
  avail: Int64;
const
  head = SizeOf(Int64) + SizeOf(Int32) + SizeOf(Byte);
begin
  body := inherited Decode_From_ZDB2_Data(Data_Source, Update_);
  Result := body;
  TableID := 0;
  Dropped := False;
  SetLength(Blob, 0);
  avail := body.Size;
  if avail < head then
      exit;
  p := PAnsiChar(body.Memory);
  Move(p^, TableID, SizeOf(Int64));
  Move(p[SizeOf(Int64)], len, SizeOf(Int32));
  Move(p[SizeOf(Int64) + SizeOf(Int32)], state, SizeOf(Byte));
  Dropped := state <> 0;
  { A length that does not fit the body means the record is damaged; report it by
    leaving the blob empty rather than reading past the stream. }
  if (len < 0) or (len > avail - head) then
    begin
      TableID := 0;
      SetLength(Blob, 0);
      exit;
    end;
  if len > 0 then
    begin
      SetLength(Blob, len);
      Move(p[head], Blob[0], len);
    end;
end;

{ ------------------------------------------------------------- TZDB2Catalog }

{ Writes one Lite database as a folder of standalone files: the script file is
  copied verbatim and every engine is asked for a single file copy named after
  its own database file. Restoring therefore reproduces the exact layout the
  layer expects, conf included.

  Use_Hot_Copy picks the engine's dynamic copy technology per engine: it reads
  committed chunks while writers keep appending, so the database stays usable
  during the copy. Without it the static copy is chosen, which is only safe
  once the writers are parked (that is what the backup gate is for). }
function Snapshot_Lite(const Conf_File_, Dest_Dir_: U_String; Lite_: TZDB2_Lite;
  Use_Hot_Copy: Boolean; out Error_Text: string): Boolean;
var
  engines: TList;
  modes: array of TZDB2_Copy_Mode;
  i: Integer;
  eng: TZDB2_Th_Engine;
  dest, name_: U_String;
begin
  Result := False;
  Error_Text := '';
  if Lite_ = nil then
    begin
      Error_Text := 'the database is not open';
      exit;
    end;
  umlCreateDirectory(Dest_Dir_);
  if (Conf_File_ <> '') and umlFileExists(Conf_File_) then
    begin
      name_ := umlGetFileName(Conf_File_);
      if not umlCopyFile(Conf_File_, umlCombineFileName(Dest_Dir_, name_)) then
        begin
          Error_Text := 'cannot copy the script file ' + name_.Text;
          exit;
        end;
    end;

  engines := TList.Create;
  SetLength(modes, 0);
  try
    { Collect under the pool lock, copy outside it: Copy_To_File starts a thread
      that will ask the pool for its own bookkeeping, and holding the lock across
      the wait would deadlock with it. }
    Lite_.Lite.Engine_Pool.Lock;
    try
      if Lite_.Lite.Engine_Pool.num > 0 then
        with Lite_.Lite.Engine_Pool.Repeat_ do
          repeat
            if Queue^.Data <> nil then
              begin
                SetLength(modes, engines.Count + 1);
                modes[engines.Count] := Queue^.Data.Copy_Mode;
                engines.Add(Queue^.Data);
              end;
          until not Next;
    finally
      Lite_.Lite.Engine_Pool.UnLock;
    end;

    for i := 0 to engines.Count - 1 do
      begin
        eng := TZDB2_Th_Engine(engines[i]);
        if (eng.Engine = nil) or (umlTrimSpace(eng.Database_File) = '') then
            continue;
        if Use_Hot_Copy then
            eng.Copy_Mode := cmDynamic
        else
            eng.Copy_Mode := cmStatic;
        dest := umlCombineFileName(Dest_Dir_, umlGetFileName(eng.Database_File));
        umlDeleteFile(dest);
        eng.Copy_To_File(dest);
      end;

    { Wait for every copy before restoring the modes: a later Copy_To_File on the
      same engine would otherwise see the forced mode and the busy guard. }
    for i := 0 to engines.Count - 1 do
      begin
        eng := TZDB2_Th_Engine(engines[i]);
        eng.Wait_Copy;
      end;

    for i := 0 to engines.Count - 1 do
      begin
        eng := TZDB2_Th_Engine(engines[i]);
        eng.Copy_Mode := modes[i];
        if (eng.Engine = nil) or (umlTrimSpace(eng.Database_File) = '') then
            continue;
        dest := umlCombineFileName(Dest_Dir_, umlGetFileName(eng.Database_File));
        if not umlFileExists(dest) then
          begin
            Error_Text := 'the engine produced no copy of ' + umlGetFileName(eng.Database_File).Text;
            exit;
          end;
      end;
    Result := True;
  finally
    DisposeObject(engines);
  end;
end;

function TZDB2Catalog.Snapshot_To(const Dest_Dir_: U_String; Use_Hot_Copy: Boolean;
  out Error_Text: string): Boolean;
begin
  if not FOpened then
    begin
      Result := False;
      Error_Text := 'the catalog is not open';
      exit;
    end;
  Result := Snapshot_Lite(FConf, Dest_Dir_, FLite, Use_Hot_Copy, Error_Text);
end;

constructor TZDB2Catalog.Create(const Dir_: U_String);
begin
  inherited Create;
  FDir := Dir_;
  FConf := umlCombineFileName(FDir, ZDB2Catalog_Conf_File);
  FLite := nil;
  FOpened := False;
  FRead_Only := False;
end;

destructor TZDB2Catalog.Destroy;
begin
  Close;
  inherited Destroy;
end;

function TZDB2Catalog.Open(out Error_Text: string; Read_Only_: Boolean): Boolean;
var
  te: TTextDataEngine;
begin
  Result := False;
  Error_Text := '';
  if FOpened then
    begin
      Result := True;
      exit;
    end;

  umlCreateDirectory(FDir);
  { A reader never builds a database: if the catalog is missing, that is the
    caller's error, not an invitation to create an empty one next to the data. }
  if Read_Only_ and (not umlFileExists(FConf)) then
    begin
      Error_Text := 'the catalog does not exist: ' + FConf.Text;
      exit;
    end;
  { P0.5: a database that was quarantined after a failed open must not be replaced by a
    silently empty one. The .damaged copy is kept, so the caller can repair or restore
    and must be told instead of being handed an empty catalog. }
  if (not umlFileExists(umlCombineFileName(FDir, ZDB2Catalog_Script_Name + '(1).ZDB2'))) and
    umlFileExists(umlCombineFileName(FDir, ZDB2Catalog_Script_Name + '(1).ZDB2.damaged')) then
    begin
      Error_Text := 'the catalog was quarantined after a failed open; damaged copy: ' +
        umlCombineFileName(FDir, ZDB2Catalog_Script_Name + '(1).ZDB2.damaged').Text;
      exit;
    end;
  { Same rule as the table layer: a reader that is handed a conf with no data file
    beside it must be told which file is missing, not end up inside a build-space
    failure on a read only handle. }
  if Read_Only_ and
    (not umlFileExists(umlCombineFileName(FDir, ZDB2Catalog_Script_Name + '(1).ZDB2'))) then
    begin
      Error_Text := 'the catalog database file is missing: ' +
        umlCombineFileName(FDir, ZDB2Catalog_Script_Name + '(1).ZDB2').Text;
      exit;
    end;
  FLite := TZDB2_Lite.Create(TZDB2CatalogRecord);
  { The catalog is small and always fully extracted, so the external header
    optimization would buy nothing and its short-circuiting of Extract_Lite_Full
    would cost correctness. }
  FLite.Lite_Engine_External_Header_Optimzied_Technology := False;
  try
    if not umlFileExists(FConf) then
      begin
        te := FLite.Make_Script(ZDB2Catalog_Script_Name, 1,
          8 * 1024 * 1024, 8 * 1024 * 1024, ZDB2Table_Block_Size, TCipherSecurity.csNone, False);
        if te = nil then
          begin
            Error_Text := 'the engine refused to build a catalog script';
            DisposeObject(FLite);
            FLite := nil;
            exit;
          end;
        try
          te.SaveToFile(FConf);
        finally
          DisposeObject(te);
        end;
      end;
    if not FLite.Open_DB(FConf, Read_Only_) then
      begin
        Error_Text := ZDB2_Explain_Open_Failure(umlCombineFileName(FDir, ZDB2Catalog_Script_Name + '(1).ZDB2'), 'cannot open the catalog database: ' + FConf.Text);
        DisposeObject(FLite);
        FLite := nil;
        exit;
      end;
    FLite.Extract_Lite_Full(2);
    FRead_Only := Read_Only_;
    FOpened := True;
    Result := True;
  except
    on e: Exception do
      begin
        Error_Text := 'opening the catalog raised: ' + e.Message;
        FOpened := False;
      end;
  end;
end;

procedure TZDB2Catalog.Close;
begin
  if FLite = nil then
      exit;
  if FOpened then
    begin
      try
        { A reader has nothing to flush, and asking a read-only handle to flush is
          at best wasted work. }
        if not FRead_Only then
            FLite.Flush(True);
        FLite.Close_DB;
      except
        on e: Exception do
            ; // a failing close must not hide the caller's own error
      end;
      FOpened := False;
    end;
  DisposeObject(FLite);
  FLite := nil;
  { Recompute the high water mark from the file next time this catalog opens. }
  FNext_ID := 0;
end;

function TZDB2Catalog.Count: Integer;
var
  p: TZDB2CatalogRecord;
begin
  Result := 0;
  if (FLite = nil) or (not FOpened) then
      exit;
  { Records of dropped tables stay in the file, so the count is a walk, not a
    Total. }
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      with FLite.Lite.Data_Marshal.Repeat_ do
        repeat
          p := TZDB2CatalogRecord(Queue^.Data);
          if (not p.Dropped) and (Length(p.Blob) > 0) then
              Inc(Result);
        until not Next;
      FLite.Lite.Data_Marshal.UnLock;
    end;
end;

function TZDB2Catalog.Next_Table_ID: Int64;
var
  p: TZDB2CatalogRecord;
begin
  { Max plus one, not count plus one: an id is never reused, so a dropped table
    leaves a hole and nothing that referenced it can silently land on a new one.
    The in-memory high water mark is folded in so an id is never handed out twice
    even while the engine has not yet re-listed the record we just stored. }
  Result := 1;
  if FNext_ID > Result then
      Result := FNext_ID;
  if (FLite = nil) or (not FOpened) then
    begin
      FNext_ID := Result;
      exit;
    end;
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      { The engine appends and removes objects on its own threads, so a walk takes
        the same list lock the engine takes. Nothing inside these loops can raise:
        every call is a property read or a total decoder. }
      FLite.Lite.Data_Marshal.Lock;
      with FLite.Lite.Data_Marshal.Repeat_ do
        repeat
          p := TZDB2CatalogRecord(Queue^.Data);
          if p.TableID >= Result then
              Result := p.TableID + 1;
        until not Next;
      FLite.Lite.Data_Marshal.UnLock;
    end;
  FNext_ID := Result;
end;

function TZDB2Catalog.Allocate(const Info_: TZDB2TableInfo; out TableID: Int64;
  out Error_Text: string): Boolean;
var
  info: TZDB2TableInfo;
  blob: TBytes;
  rec: TZDB2CatalogRecord;
  probe: TZDB2TableInfo;
  p: TZDB2CatalogRecord;
begin
  Result := False;
  TableID := 0;
  Error_Text := '';
  if not FOpened then
    begin
      Error_Text := 'catalog is not open';
      exit;
    end;

  if Length(Info_.Name) = 0 then
    begin
      Error_Text := 'a table needs a name';
      exit;
    end;
  { Name uniqueness is a rule of the catalog, not of the encoder, so it is
    checked here where the whole set of names is visible. }
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      with FLite.Lite.Data_Marshal.Repeat_ do
        repeat
          p := TZDB2CatalogRecord(Queue^.Data);
          if (not p.Dropped) and (Length(p.Blob) > 0) and ZDB2DecodeSchema(p.Blob, probe, Error_Text) then
            if ZDB2SameName(probe.Name, Info_.Name) then
              begin
                Error_Text := Format('a table named "%s" already exists',
                  [string(Info_.Name)]);
                FLite.Lite.Data_Marshal.UnLock;
                exit;
              end;
        until not Next;
      FLite.Lite.Data_Marshal.UnLock;
    end;

  info := Info_;
  info.TableID := Next_Table_ID;
  if not ZDB2EncodeSchema(info, blob, Error_Text) then
      exit;

  rec := FLite.Create_Lite_Data as TZDB2CatalogRecord;
  if rec = nil then
    begin
      Error_Text := 'the database refused a new catalog record';
      exit;
    end;
  rec.TableID := info.TableID;
  rec.Blob := blob;
  try
    if not rec.Save_And_Free_Data(rec.Encode_To_ZDB2_Data(rec.Make_Data_Source, True)) then
      begin
        Error_Text := 'the database refused to store the table definition';
        exit;
      end;
  except
    on e: Exception do
      begin
        Error_Text := 'storing the table definition raised: ' + e.Message;
        exit;
      end;
  end;
  FLite.Flush(True);
  TableID := info.TableID;
  Result := True;
end;

function TZDB2Catalog.Find(const Name_: RawByteString;
  out Info: TZDB2TableInfo; out Error_Text: string): Boolean;
var
  p: TZDB2CatalogRecord;
  probe: TZDB2TableInfo;
  found: Boolean;
begin
  Result := False;
  Error_Text := '';
  FillChar(Info, SizeOf(Info), 0);
  SetLength(Info.Fields, 0);
  if not FOpened then
    begin
      Error_Text := 'catalog is not open';
      exit;
    end;
  found := False;
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      with FLite.Lite.Data_Marshal.Repeat_ do
        repeat
          p := TZDB2CatalogRecord(Queue^.Data);
          if (not found) and (not p.Dropped) and (Length(p.Blob) > 0) then
            if ZDB2DecodeSchema(p.Blob, probe, Error_Text) then
              if ZDB2SameName(probe.Name, Name_) then
                begin
                  Info := probe;
                  found := True;
                end;
        until not Next;
      FLite.Lite.Data_Marshal.UnLock;
    end;
  if not found then
    begin
      Error_Text := Format('no table named "%s"', [string(Name_)]);
      exit;
    end;
  Error_Text := '';
  Result := True;
end;

function TZDB2Catalog.Load(TableID: Int64; out Info: TZDB2TableInfo;
  out Error_Text: string): Boolean;
var
  p: TZDB2CatalogRecord;
  found: Boolean;
begin
  Result := False;
  Error_Text := '';
  FillChar(Info, SizeOf(Info), 0);
  SetLength(Info.Fields, 0);
  if not FOpened then
    begin
      Error_Text := 'catalog is not open';
      exit;
    end;
  found := False;
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      with FLite.Lite.Data_Marshal.Repeat_ do
        repeat
          p := TZDB2CatalogRecord(Queue^.Data);
          if (not found) and (not p.Dropped) and (p.TableID = TableID) and (Length(p.Blob) > 0) then
            begin
              if not ZDB2DecodeSchema(p.Blob, Info, Error_Text) then
                begin
                  FLite.Lite.Data_Marshal.UnLock;
                  exit;
                end;
              found := True;
            end;
        until not Next;
      FLite.Lite.Data_Marshal.UnLock;
    end;
  if not found then
    begin
      Error_Text := Format('no table with id %d', [TableID]);
      exit;
    end;
  if Info.TableID <> TableID then
    begin
      Error_Text := Format('catalog record %d holds a schema for table %d',
        [TableID, Info.TableID]);
      exit;
    end;
  Result := True;
end;

function TZDB2Catalog.Drop(TableID: Int64; out Error_Text: string): Boolean;
var
  p: TZDB2CatalogRecord;
  victim: TZDB2CatalogRecord;
begin
  Result := False;
  Error_Text := '';
  if not FOpened then
    begin
      Error_Text := 'catalog is not open';
      exit;
    end;
  victim := nil;
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      with FLite.Lite.Data_Marshal.Repeat_ do
        repeat
          p := TZDB2CatalogRecord(Queue^.Data);
          if (victim = nil) and (not p.Dropped) and (p.TableID = TableID) then
              victim := p;
        until not Next;
      FLite.Lite.Data_Marshal.UnLock;
    end;
  if victim = nil then
    begin
      Error_Text := Format('no table with id %d', [TableID]);
      exit;
    end;
  { Only the definition is marked. Removing the record would free its id for
    reuse, and a table id that comes back is a foreign key pointing at a
    different table. The data file is left alone too: a drop that silently
    deletes a file is unrecoverable. }
  victim.Dropped := True;
  try
    if not victim.Save_And_Free_Data(victim.Encode_To_ZDB2_Data(victim.Make_Data_Source, True)) then
      begin
        Error_Text := 'the database refused to mark the table dropped';
        exit;
      end;
  except
    on e: Exception do
      begin
        Error_Text := 'marking the table dropped raised: ' + e.Message;
        exit;
      end;
  end;
  FLite.Flush(True);
  Result := True;
end;

function TZDB2Catalog.Rewrite_Schema(TableID: Int64; const Info_: TZDB2TableInfo;
  out Error_Text: string): Boolean;
var
  victim: TZDB2CatalogRecord;
  p: TZDB2CatalogRecord;
  probe: TZDB2TableInfo;
  blob: TBytes;
  info: TZDB2TableInfo;
begin
  Result := False;
  Error_Text := '';
  if not FOpened then
    begin
      Error_Text := 'catalog is not open';
      exit;
    end;
  if FRead_Only then
    begin
      Error_Text := 'the catalog is open read only';
      exit;
    end;
  if Info_.TableID <> TableID then
    begin
      Error_Text := Format('the new definition says table %d but %d was asked for',
        [Info_.TableID, TableID]);
      exit;
    end;
  { Renaming a column changes names inside the blob, but renaming the table changes
    the catalog's own uniqueness rule, so it is checked here where every other live
    name is visible. The record being replaced is skipped by id. }
  if Length(Info_.Name) = 0 then
    begin
      Error_Text := 'a table needs a name';
      exit;
    end;
  victim := nil;
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      with FLite.Lite.Data_Marshal.Repeat_ do
        repeat
          p := TZDB2CatalogRecord(Queue^.Data);
          if p.TableID = TableID then
            begin
              if (victim = nil) and (not p.Dropped) then
                  victim := p;
            end
          else if (not p.Dropped) and (Length(p.Blob) > 0) then
            if ZDB2DecodeSchema(p.Blob, probe, Error_Text) then
              if ZDB2SameName(probe.Name, Info_.Name) then
                begin
                  Error_Text := Format('a table named "%s" already exists',
                    [string(Info_.Name)]);
                  FLite.Lite.Data_Marshal.UnLock;
                  exit;
                end;
        until not Next;
      FLite.Lite.Data_Marshal.UnLock;
    end;
  if victim = nil then
    begin
      Error_Text := Format('no table with id %d', [TableID]);
      exit;
    end;

  info := Info_;
  if not ZDB2EncodeSchema(info, blob, Error_Text) then
      exit;

  victim.Blob := blob;
  try
    if not victim.Save_And_Free_Data(victim.Encode_To_ZDB2_Data(victim.Make_Data_Source, True)) then
      begin
        Error_Text := 'the database refused to store the new definition';
        exit;
      end;
  except
    on e: Exception do
      begin
        Error_Text := 'storing the new definition raised: ' + e.Message;
        exit;
      end;
  end;
  FLite.Flush(True);
  Result := True;
end;

function TZDB2Catalog.List(out Infos: TZDB2TableInfoArray;
  out Error_Text: string): Boolean;
var
  p: TZDB2CatalogRecord;
  probe: TZDB2TableInfo;
  n: Integer;
begin
  Result := False;
  SetLength(Infos, 0);
  Error_Text := '';
  if not FOpened then
    begin
      Error_Text := 'catalog is not open';
      exit;
    end;
  n := 0;
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      with FLite.Lite.Data_Marshal.Repeat_ do
        repeat
          p := TZDB2CatalogRecord(Queue^.Data);
          if (not p.Dropped) and (Length(p.Blob) > 0) then
            if ZDB2DecodeSchema(p.Blob, probe, Error_Text) then
              begin
                SetLength(Infos, n + 1);
                Infos[n] := probe;
                Inc(n);
              end;
        until not Next;
      FLite.Lite.Data_Marshal.UnLock;
    end;
  Result := True;
end;

{ --------------------------------------------------------------- TZDB2Table }

constructor TZDB2Table.Create(const Dir_: U_String; const Info_: TZDB2TableInfo);
begin
  inherited Create;
  FDir := Dir_;
  FInfo := Info_;
  FConf := umlCombineFileName(FDir,
    ZDB2Table_Conf_Prefix + IntToStr(FInfo.TableID) + ZDB2Table_Conf_Ext);
  FLite := nil;
  FOpened := False;
  FBitmap_Bytes := ZDB2NullBitmapSize(Length(FInfo.Fields));
  { Created here rather than lazily: Close and Open both touch the index, and a
    nil guard there would be a race, not a shortcut. }
  FID_Guard := TCritical.Create;
  FIDs_Valid := False;
  SetLength(FIDs, 0);
  FIDs_Walks := 0;
  FIDs_Served := 0;
  FRead_Guard := TCritical.Create;
end;

destructor TZDB2Table.Destroy;
begin
  Close;
  if FID_Guard <> nil then
    begin
      { DisposeObject, not Free: TCritical is a Z.Core object and the whole
        library releases them the same way. }
      DisposeObject(FID_Guard);
      FID_Guard := nil;
    end;
  if FRead_Guard <> nil then
    begin
      DisposeObject(FRead_Guard);
      FRead_Guard := nil;
    end;
  inherited Destroy;
end;

function TZDB2Table.Table_ID: Int64;
begin
  Result := FInfo.TableID;
end;

function TZDB2Table.Table_Name: RawByteString;
begin
  Result := FInfo.Name;
end;

function TZDB2Table.Open(out Error_Text: string; Read_Only_: Boolean): Boolean;
var
  te: TTextDataEngine;
  Db_File: U_String;
begin
  Result := False;
  Error_Text := '';
  { A reopen must never inherit ids from the previous open: the files may have
    changed on disk while this object was closed. }
  ID_Index_Drop;
  if FOpened then
    begin
      Result := True;
      exit;
    end;
  if Length(FInfo.Fields) = 0 then
    begin
      Error_Text := 'refusing to open a table without a schema';
      exit;
    end;

  umlCreateDirectory(FDir);
  { P0.5: same rule as the catalog - a quarantined table database stays quarantined until
    somebody repairs or restores it, it never silently becomes an empty table. }
  Db_File := umlCombineFileName(FDir, ZDB2Table_Conf_Prefix + IntToStr(FInfo.TableID) + '(1).ZDB2');
  if (not umlFileExists(Db_File)) and umlFileExists(Db_File + '.damaged') then
    begin
      Error_Text := 'the table database was quarantined after a failed open; damaged copy: ' + (Db_File + '.damaged').Text;
      exit;
    end;
  { A reader never creates a table database. }
  if Read_Only_ and (not umlFileExists(FConf)) then
    begin
      Error_Text := 'the table database does not exist: ' + FConf.Text;
      exit;
    end;
  { The script can exist while the data file is gone - a restore that only copied
    the conf, or a crash between the two creates. Opening the missing data file
    read only used to fail deep inside the space layer with a build-space error;
    the caller deserves to be told what is actually missing. }
  if Read_Only_ and (not umlFileExists(Db_File)) then
    begin
      Error_Text := 'the table database file is missing: ' + Db_File.Text;
      exit;
    end;
  FLite := TZDB2_Lite.Create(TZDB2Row);
  { Header-only open: the external header block is a snapshot written at flush,
    and a table that was killed between flush and close can disagree with its
    bodies. A position scan always agrees, and it is what the row cache was
    designed for, so the snapshot stays off until it can be validated. }
  FLite.Lite_Engine_External_Header_Optimzied_Technology := False;
  try
    if not umlFileExists(FConf) then
      begin
        te := FLite.Make_Script(ZDB2Table_Conf_Prefix + IntToStr(FInfo.TableID), 1,
          16 * 1024 * 1024, 16 * 1024 * 1024, ZDB2Table_Block_Size, TCipherSecurity.csNone, False);
        if te = nil then
          begin
            Error_Text := 'the engine refused to build a table script';
            DisposeObject(FLite);
            FLite := nil;
            exit;
          end;
        try
          te.SaveToFile(FConf);
        finally
          DisposeObject(te);
        end;
      end;
    if not FLite.Open_DB(FConf, Read_Only_) then
      begin
        Error_Text := ZDB2_Explain_Open_Failure(Db_File, 'cannot open the table database: ' + FConf.Text);
        DisposeObject(FLite);
        FLite := nil;
        exit;
      end;
    { Head only: 8 byte Lite id + 48 byte row header + null bitmap. No payload is
      read, so opening a table is proportional to its row count, not its size. }
    FLite.Extract_Lite_Position(2, 0,
      SizeOf(Int64) + ZDB2RowHeaderSize + FBitmap_Bytes);
    FUncommitted_Rows := Count_Uncommitted;
    FRead_Only := Read_Only_;
    FOpened := True;
    Result := True;
  except
    on e: Exception do
      begin
        Error_Text := 'opening the table raised: ' + e.Message;
        FOpened := False;
      end;
  end;
end;

procedure TZDB2Table.Close;
begin
  { Free the id index with the table: the rows are gone from memory too, and a
    later Open must not read ids that no longer describe the files. }
  ID_Index_Drop;
  if FLite = nil then
      exit;
  if FOpened then
    begin
      try
        if not FRead_Only then
            FLite.Flush(True);
        FLite.Close_DB;
      except
        on e: Exception do
            ;
      end;
      FOpened := False;
    end;
  DisposeObject(FLite);
  FLite := nil;
end;

procedure TZDB2Table.Flush;
begin
  if (FLite <> nil) and FOpened and (not FRead_Only) then
    begin
      Gate_Begin;
      try
        FLite.Flush(True);
      finally
        Gate_End;
      end;
    end;
end;

function TZDB2Table.Database_Size: Int64;
begin
  if (FLite <> nil) and FOpened then
      Result := FLite.Database_Size
  else
      Result := 0;
end;

function TZDB2Table.Snapshot_To(const Dest_Dir_: U_String; Use_Hot_Copy: Boolean;
  out Error_Text: string): Boolean;
begin
  if not FOpened then
    begin
      Result := False;
      Error_Text := 'table is not open';
      exit;
    end;
  Result := Snapshot_Lite(FConf, Dest_Dir_, FLite, Use_Hot_Copy, Error_Text);
end;

function TZDB2Table.Find_Row(RowID: Int64): TZDB2Row;
var
  r: TZDB2Row;
begin
  Result := nil;
  if (FLite = nil) or (not FOpened) then
      exit;
  r := FLite.Lite_Sequence_Pool[RowID] as TZDB2Row;
  { An insert that never committed has a position record and nothing else; hand
    it out only as "no such row", the same answer a caller gets after a rollback. }
  if (r <> nil) and r.Is_Committed then
      Result := r;
end;

function TZDB2Table.Prepare_Values(const Values: TZDB2ValueArray;
  out Filled: TZDB2ValueArray; out Error_Text: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  SetLength(Filled, 0);
  Error_Text := '';
  if not FOpened then
    begin
      Error_Text := 'table is not open';
      exit;
    end;
  if Length(Values) <> Length(FInfo.Fields) then
    begin
      Error_Text := Format('row has %d values, table "%s" has %d columns',
        [Length(Values), string(FInfo.Name), Length(FInfo.Fields)]);
      exit;
    end;

  { Defaults are applied to a copy: the caller's array may be reused for the
    next row, and filling it with defaults would make that silent. }
  SetLength(Filled, Length(Values));
  for i := 0 to Length(Values) - 1 do
    if ZDB2IsNullValue(Values[i]) and (not ZDB2IsNullValue(FInfo.Fields[i].Default)) then
        Filled[i] := FInfo.Fields[i].Default
    else
        Filled[i] := Values[i];

  { Validate before the engine allocates anything. The row object has to exist
    before it can be encoded, and an object created but never stored stays in the
    engine's data list holding a sequence id: it is then counted as a live row by
    every scan, copied by compaction, and cannot be read back because its header was
    never written. Refusing here means a bad insert costs nothing at all. }
  Result := ZDB2CheckRow(FInfo.Fields, Filled, Error_Text);
end;

procedure TZDB2Table.Begin_Batch;
begin
  FBatching := True;
  FBatch_Count := 0;
end;

function TZDB2Table.Batching: Boolean;
begin
  Result := FBatching;
end;

function TZDB2Table.Insert_Pending(const Values: TZDB2ValueArray;
  out Error_Text: string): Boolean;
var
  vals: TZDB2ValueArray;
  row: TZDB2Row;
begin
  Result := False;
  Error_Text := '';
  if not FBatching then
    begin
      Error_Text := 'Insert_Pending outside a batch; call Begin_Batch first';
      exit;
    end;
  if not Prepare_Values(Values, vals, Error_Text) then
      exit;

  Result := False;
  Gate_Begin;
  try
    row := FLite.Create_Lite_Data as TZDB2Row;
    if row = nil then
      begin
        Error_Text := 'the database refused a new row';
        exit;
      end;
    if not row.Store_Row_Async(FInfo.Fields, vals, FInfo.TableID, 1, Error_Text) then
      begin
        row.Remove(True);
        exit;
      end;
    Inc(FBatch_Count);

    { Back pressure, the same shape the VideoDB / perf test tools use: the queue is
      the pipeline, and an unbounded pipeline turns into memory, not throughput. }
    while FLite.QueueNum > ZDB2Table_Batch_Queue_High do
        TCompute.Sleep(1);

    { And a flush every so often, for the same reason but at a coarser grain: it is
      what lets the engine drop the bodies it has already written. }
    if (FBatch_Count mod ZDB2Table_Batch_Checkpoint_Rows) = 0 then
        Checkpoint(Error_Text);

    Result := True;
  finally
    Gate_End;
  end;
end;

function TZDB2Table.End_Batch(out Inserted: Integer; out Error_Text: string): Boolean;
var
  row: TZDB2Row;
  failed: Integer;
begin
  Result := False;
  Inserted := 0;
  Error_Text := '';
  if not FBatching then
    begin
      Error_Text := 'End_Batch without Begin_Batch';
      exit;
    end;
  FBatching := False;

  { Flush(True) waits for the queue, which is what makes every id real. Any row
    whose block id is still negative had its save rejected; counting them here is
    the only place that failure is visible, because the async path cannot report
    it per call. }
  try
    FLite.Flush(True);
  except
    on e: Exception do
      begin
        Error_Text := 'flush raised: ' + e.Message;
        exit;
      end;
  end;

  failed := 0;
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      try
        with FLite.Lite.Data_Marshal.Repeat_ do
          repeat
            row := TZDB2Row(Queue^.Data);
            if (row <> nil) and (not row.Is_Deleted) and (row.ID < 0) then
                Inc(failed);
          until not Next;
      finally
        FLite.Lite.Data_Marshal.UnLock;
      end;
    end;

  Inserted := FBatch_Count - failed;
  { The batch created rows whose ids this layer never saw (Insert_Pending does
    not hand them back), so the index cannot be patched: one walk on the next
    read is cheaper than guessing, and a wrong guess would hide rows. }
  ID_Index_Drop;
  if failed > 0 then
    begin
      Error_Text := Format('%d of %d rows were refused by the engine', [failed, FBatch_Count]);
      exit;
    end;
  Result := True;
end;

function TZDB2Table.Read_Many(const IDs: TZDB2RowIDArray; out Rows: TZDB2RowValuesArray;
  out Ok_Flags: TZDB2BoolArray): Integer;
const
  Chunk = 512; // in-flight reads; each holds one row body plus a bridge object
  C_Read_Yield_Ms = 2; // how long Read_Many yields before trusting the quantum
var
  reader: TZDB2Read_Collector;
  i, n, base, last, slot: Integer;
  row: TZDB2Row;
  deadline: TTimeTick;
  page_t0, page_t1, page_t2: TTimeTick;
  err_dummy: string;
  timed_out: Boolean;
begin
  Result := 0;
  n := Length(IDs);
  SetLength(Rows, n);
  SetLength(Ok_Flags, n);
  if n = 0 then
      exit;

  reader := TZDB2Read_Collector.Create;
  try
    i := 0;
    while i < n do
      begin
        base := i;
        last := i + Chunk - 1;
        if last > n - 1 then
            last := n - 1;

        SetLength(reader.Buffers, n);
        reader.Pending := 0;
        reader.Failed := 0;
        reader.First_CB_Tick := 0;
        reader.Last_CB_Tick := 0;
        page_t0 := GetTimeTick();

        { Submission is short: walk the ids, ask the engine, leave. It holds
          FRead_Guard only because Find_Row and Is_Deleted read each row's cached
          header, which a concurrent decode on this same table writes.

          The slot travels as the per-submission token of Async_Load_Stream_X, so a
          completion is matched to the request that asked for it even when two
          readers overlap rows. That is what lets the wait below run outside the
          lock - the wait is where a page spends its milliseconds. }
        FRead_Guard.Enter;
        try
          for slot := base to last do
            begin
              Ok_Flags[slot] := False;
              SetLength(Rows[slot], 0);
              row := Find_Row(IDs[slot]);
              if (row = nil) or row.Is_Deleted then
                  continue;
              reader.Add_Ref;
              AtomInc(reader.Pending);
              try
                row.Async_Load_Stream_X(reader.On_Data_At, Pointer(NativeInt(slot)));
              except
                AtomDec(reader.Pending);
                reader.Release;
              end;
            end;
        finally
          FRead_Guard.Leave;
        end;
        page_t1 := GetTimeTick();

        { One wait for the whole chunk instead of one per row. The deadline is a
          guard against a wedged engine, not an expected path. The completions land
          on worker threads within microseconds, so a quantum sleep here is pure
          latency: a 25 row page measured 33 ms of waiting for ~1 ms of work. Yield
          for a bounded number of rounds and only fall back to the quantum for a
          genuinely slow device. }
        deadline := GetTimeTick + 60000;
        while (reader.Pending > 0) and (GetTimeTick < deadline) do
          begin
            { A round budget is the wrong unit: 4000 yields can burn in well under a
              millisecond on a fast machine and hand the wait straight to the 15.6 ms
              quantum, which is what made a page cost one or two quanta no matter how
              fast the engine answered. Spend a fixed slice of time yielding, then
              trust the quantum. }
            if GetTimeTick() - page_t1 < C_Read_Yield_Ms then
                TCompute.Sleep(0)
            else
                TCompute.Sleep(1);
          end;

        page_t2 := GetTimeTick();
        timed_out := reader.Pending > 0;

        { Decode under the same guard, for the same reason: Decode_Buffered writes
          the row's cached header and null map, and that memory is shared with every
          other reader of this table. }
        FRead_Guard.Enter;
        try
          for slot := base to last do
            begin
              if Length(reader.Buffers[slot]) = 0 then
                  continue;
              row := Find_Row(IDs[slot]);
              if row <> nil then
                if row.Decode_Buffered(reader.Buffers[slot], FInfo.Fields, Rows[slot], err_dummy) then
                  begin
                    Ok_Flags[slot] := True;
                    Inc(Result);
                  end;
              SetLength(reader.Buffers[slot], 0);
            end;
        finally
          FRead_Guard.Leave;
        end;

        { ZDB2_TRACE_PAGE=1 prints where a page's time goes: submission, waiting for
          the worker, or decoding. Gated so the shipping path pays no clock calls. }
        if Page_Trace_On then
            WriteLn(Format('read_many n=%d post_ms=%d wait_ms=%d decode_ms=%d cb_first_ms=%d cb_last_ms=%d timeout=%d',
              [last - base + 1, page_t1 - page_t0, page_t2 - page_t1,
              GetTimeTick() - page_t2, reader.First_CB_Tick - page_t0,
              reader.Last_CB_Tick - page_t0, Ord(timed_out)]));

        { A page that never heard back keeps what it got. Continuing would reset the
          buffers under a completion that is still on its way, so stop here and let
          the untouched slots read as "not delivered". The collector now outlives
          this call until the stragglers land - see TZDB2Read_Collector.Refs. }
        if timed_out then
            break;

        i := last + 1;
      end;
  finally
    reader.Release;
  end;
end;

function TZDB2Table.Checkpoint(out Error_Text: string): Boolean;
begin
  Result := False;
  Error_Text := '';
  if not FOpened then
    begin
      Error_Text := 'table is not open';
      exit;
    end;
  Gate_Begin;
  try
    try
      FLite.Flush(True);
      FLite.Check_Recycle_Pool;
    except
      on e: Exception do
        begin
          Error_Text := 'checkpoint raised: ' + e.Message;
          exit;
        end;
    end;
    Result := True;
  finally
    Gate_End;
  end;
end;

function TZDB2Table.Insert(const Values: TZDB2ValueArray; out RowID: Int64;
  out Error_Text: string): Boolean;
var
  vals: TZDB2ValueArray;
  row: TZDB2Row;
begin
  Result := False;
  RowID := 0;
  Error_Text := '';
  if FBatching then
    begin
      Error_Text := 'Insert inside a batch; use Insert_Pending and End_Batch';
      exit;
    end;
  if not Prepare_Values(Values, vals, Error_Text) then
      exit;

  Result := False;
  RowID := 0;
  Gate_Begin;
  try
    row := FLite.Create_Lite_Data as TZDB2Row;
    if row = nil then
      begin
        Error_Text := 'the database refused a new row';
        exit;
      end;
    if not row.Store_Row(FInfo.Fields, vals, FInfo.TableID, 1, Error_Text) then
      begin
        { A row that failed to encode must not stay in the id pool: its id would be
          consumed and the next insert would skip a number for no reason. Remove(True)
          unregisters the object and drops its block if one was written; Remove(False)
          would unregister it but keep the id, which is how a phantom row survives. }
        row.Remove(True);
        exit;
      end;
    RowID := row.Sequence_ID;
    { Keep the id index current: the engine just handed out a bigger id than any
      it handed out before, which is the one case the index can absorb for free. }
    ID_Index_Append(RowID);
    Result := True;
  finally
    Gate_End;
  end;
end;

function TZDB2Table.Read(RowID: Int64; out Values: TZDB2ValueArray;
  out Error_Text: string): Boolean;
var
  row: TZDB2Row;
begin
  Result := False;
  SetLength(Values, 0);
  Error_Text := '';
  if not FOpened then
    begin
      Error_Text := 'table is not open';
      exit;
    end;
  { The same lock as Read_Many, for the same reason one level down: a single read
    fills the row's header (TZDB2Row.FHeader) and reads its body through the row's
    own engine handle, so two threads reading the same row can see each other's
    header - a payload size from one row decoded as another row's values. Held from
    the first look at the row to the decode; the cheap early exits above do not
    need it. }
  FRead_Guard.Enter;
  try
    row := Find_Row(RowID);
    if row = nil then
      begin
        Error_Text := Format('row %d does not exist', [RowID]);
        exit;
      end;
    if row.Is_Deleted then
      begin
        Error_Text := Format('row %d is deleted', [RowID]);
        exit;
      end;
    { A row carrying another table's id means the file was mixed up or copied. That
      is a hard error: silently returning the values would corrupt a join. }
    if row.Header_Loaded and (row.Table_ID <> FInfo.TableID) then
      begin
        Error_Text := Format('row %d belongs to table %d, not %d',
          [RowID, row.Table_ID, FInfo.TableID]);
        exit;
      end;
    Result := row.Read_Values(FInfo.Fields, Values, Error_Text);
  finally
    FRead_Guard.Leave;
  end;
end;

function TZDB2Table.Update(RowID: Int64; const Values: TZDB2ValueArray;
  out New_Version: Integer; out Error_Text: string): Boolean;
var
  row: TZDB2Row;
  ver: Integer;
begin
  Result := False;
  New_Version := 0;
  Error_Text := '';
  if not FOpened then
    begin
      Error_Text := 'table is not open';
      exit;
    end;
  if Length(Values) <> Length(FInfo.Fields) then
    begin
      Error_Text := Format('row has %d values, table "%s" has %d columns',
        [Length(Values), string(FInfo.Name), Length(FInfo.Fields)]);
      exit;
    end;
  row := Find_Row(RowID);
  if row = nil then
    begin
      Error_Text := Format('row %d does not exist', [RowID]);
      exit;
    end;
  if row.Is_Deleted then
    begin
      Error_Text := Format('row %d is deleted', [RowID]);
      exit;
    end;
  { Update is a whole-row rewrite: the row is re-encoded with the same Sequence_ID
    and stored over itself, so the rowid stays valid and the old payload becomes
    free space for the next compact pass. Field level updates would need the same
    space arithmetic and would leave the checksum describing an older row. }
  ver := row.Row_Version + 1;
  Gate_Begin;
  try
    if not row.Store_Row(FInfo.Fields, Values, FInfo.TableID, ver, Error_Text) then
        exit;
    New_Version := ver;
    Result := True;
  finally
    Gate_End;
  end;
end;

function TZDB2Table.Delete(RowID: Int64; out Error_Text: string): Boolean;
var
  row: TZDB2Row;
begin
  Result := False;
  Error_Text := '';
  if not FOpened then
    begin
      Error_Text := 'table is not open';
      exit;
    end;
  row := Find_Row(RowID);
  if row = nil then
    begin
      Error_Text := Format('row %d does not exist', [RowID]);
      exit;
    end;
  if row.Is_Deleted then
    begin
      Error_Text := Format('row %d is already deleted', [RowID]);
      exit;
    end;
  Gate_Begin;
  try
    Result := row.Set_Delete_Flag(True, Error_Text);
    if Result then
        ID_Index_Remove(RowID);
  finally
    Gate_End;
  end;
end;

function TZDB2Table.Undelete(RowID: Int64; out Error_Text: string): Boolean;
var
  row: TZDB2Row;
begin
  Result := False;
  Error_Text := '';
  if not FOpened then
    begin
      Error_Text := 'table is not open';
      exit;
    end;
  row := Find_Row(RowID);
  if row = nil then
    begin
      Error_Text := Format('row %d does not exist', [RowID]);
      exit;
    end;
  if not row.Is_Deleted then
    begin
      Error_Text := Format('row %d is not deleted', [RowID]);
      exit;
    end;
  Gate_Begin;
  try
    Result := row.Set_Delete_Flag(False, Error_Text);
    { An undelete puts an old id back in the middle of the sorted list. Dropping
      the index is exact and costs one walk; restoring rows is rare enough that
      the walk is the right trade against an insertion path nobody uses. }
    if Result then
        ID_Index_Drop;
  finally
    Gate_End;
  end;
end;

procedure TZDB2Table.Scan_Stats(out Live, Deleted: Integer);
var
  row: TZDB2Row;
begin
  Live := 0;
  Deleted := 0;
  if (FLite = nil) or (not FOpened) then
      exit;
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      with FLite.Lite.Data_Marshal.Repeat_ do
        repeat
          row := TZDB2Row(Queue^.Data);
          if row.Is_Deleted then
              Inc(Deleted)
          else
              Inc(Live);
        until not Next;
      FLite.Lite.Data_Marshal.UnLock;
    end;
end;

function TZDB2Table.Count_Uncommitted: Integer;
var
row: TZDB2Row;
begin
  Result := 0;
  if (FLite = nil) then
      exit;
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      try
        with FLite.Lite.Data_Marshal.Repeat_ do
          repeat
            row := TZDB2Row(Queue^.Data);
            if not row.Is_Committed then
                Inc(Result);
          until not Next;
      finally
        FLite.Lite.Data_Marshal.UnLock;
      end;
    end;
end;

function TZDB2Table.Row_Count: Integer;
begin
  { Served from the id index when it is valid, so a count next to a page costs
    nothing extra. Both paths count the same set: live rows. }
  Result := Live_Count;
end;

function TZDB2Table.Deleted_Count: Integer;
var
  live, del: Integer;
begin
  Scan_Stats(live, del);
  Result := del;
end;

function TZDB2Table.Total: Integer;
begin
  if (FLite = nil) or (not FOpened) then
      Result := 0
  else
      Result := Integer(FLite.Total);
end;

procedure Sort_IDs(var A: TZDB2RowIDArray; L, R: Integer);
var
  i, j: Integer;
  pivot, t: Int64;
begin
  if L >= R then
      exit;
  i := L;
  j := R;
  pivot := A[(L + R) shr 1];
  repeat
    while A[i] < pivot do
        Inc(i);
    while A[j] > pivot do
        Dec(j);
    if i <= j then
      begin
        t := A[i];
        A[i] := A[j];
        A[j] := t;
        Inc(i);
        Dec(j);
      end;
  until i > j;
  if L < j then
      Sort_IDs(A, L, j);
  if i < R then
      Sort_IDs(A, i, R);
end;

function TZDB2Table.Get_IDs(out IDs: TZDB2RowIDArray; Include_Deleted: Boolean): Integer;
var
  row: TZDB2Row;
  n: Integer;
begin
  SetLength(IDs, 0);
  if (FLite = nil) or (not FOpened) then
      exit(0);

  { Archive and repair paths still want deleted rows, and they are the only
    callers that do. They pay the walk; the paging path does not. }
  if Include_Deleted then
    begin
      n := 0;
      if FLite.Lite.Data_Marshal.Num > 0 then
        begin
          FLite.Lite.Data_Marshal.Lock;
          with FLite.Lite.Data_Marshal.Repeat_ do
            repeat
              row := TZDB2Row(Queue^.Data);
              if n = Length(IDs) then
                  SetLength(IDs, n + 64);
              IDs[n] := row.Sequence_ID;
              Inc(n);
            until not Next;
          FLite.Lite.Data_Marshal.UnLock;
        end;
      SetLength(IDs, n);
      if n > 1 then
          Sort_IDs(IDs, 0, n - 1);
      exit(n);
    end;

  FID_Guard.Enter;
  try
    if not FIDs_Valid then
      begin
        FIDs := ID_Scan;
        FIDs_Valid := True;
        Inc(FIDs_Walks);
      end;
    { A copy, not the live array: the caller walks it while a writer may be
      appending, and a half-grown array is exactly the crash this avoids. }
    IDs := Copy(FIDs, 0, Length(FIDs));
    Inc(FIDs_Served);
    Result := Length(FIDs);
  finally
    FID_Guard.Leave;
  end;
end;

function TZDB2Table.Get_ID_Page(Offset, Limit: Integer;
  out IDs: TZDB2RowIDArray; out Total: Integer): Boolean;
var
  i, n: Integer;
begin
  Result := False;
  SetLength(IDs, 0);
  Total := 0;
  if (FLite = nil) or (not FOpened) then
      exit;
  if (Offset < 0) or (Limit < 0) then
      exit;

  FID_Guard.Enter;
  try
    if not FIDs_Valid then
      begin
        FIDs := ID_Scan;
        FIDs_Valid := True;
        Inc(FIDs_Walks);
      end;
    Total := Length(FIDs);
    Inc(FIDs_Served);
    if (Limit = 0) or (Offset >= Total) then
      begin
        { No rows to copy: an offset past the end is an empty page, and the
          caller reads Total to know where the end was. }
        SetLength(IDs, 0);
        Result := True;
        exit;
      end;
    n := Limit;
    if Offset + n > Total then
        n := Total - Offset;
    SetLength(IDs, n);
    for i := 0 to n - 1 do
        IDs[i] := FIDs[Offset + i];
    Result := True;
  finally
    FID_Guard.Leave;
  end;
end;

function TZDB2Table.Live_Count: Integer;
var
  live, deleted: Integer;
begin
  if FID_Guard = nil then
      exit(0);
  FID_Guard.Enter;
  try
    if FIDs_Valid then
      begin
        Result := Length(FIDs);
        exit;
      end;
    Result := -1;
  finally
    FID_Guard.Leave;
  end;
  { No valid index: count with a walk, but do not publish anything. A count has
    no use for a sorted array, and sorting it would make a count as expensive as
    a page used to be. The next real page read builds the index. }
  Scan_Stats(live, deleted);
  Result := live;
end;

{ ---------------------------------------------------------------- id index }

function TZDB2Table.ID_Scan: TZDB2RowIDArray;
var
  row: TZDB2Row;
  n: Integer;
begin
  SetLength(Result, 0);
  if (FLite = nil) or (not FOpened) then
      exit;
  n := 0;
  if FLite.Lite.Data_Marshal.Num > 0 then
    begin
      FLite.Lite.Data_Marshal.Lock;
      with FLite.Lite.Data_Marshal.Repeat_ do
        repeat
          row := TZDB2Row(Queue^.Data);
          if not row.Is_Deleted then
            begin
              if n = Length(Result) then
                  SetLength(Result, n + 64);
              Result[n] := row.Sequence_ID;
              Inc(n);
            end;
        until not Next;
      FLite.Lite.Data_Marshal.UnLock;
    end;
  SetLength(Result, n);
  { Sorted ascending: a scan that returns rows in id order makes a paged grid and
    a range query both stable, and it does not depend on hash iteration order. }
  if n > 1 then
      Sort_IDs(Result, 0, n - 1);
end;

procedure TZDB2Table.ID_Index_Drop;
begin
  if FID_Guard = nil then
      exit;
  FID_Guard.Enter;
  try
    FIDs_Valid := False;
    SetLength(FIDs, 0);
  finally
    FID_Guard.Leave;
  end;
end;

procedure TZDB2Table.ID_Index_Append(RowID: Int64);
var
  n: Integer;
begin
  if FID_Guard = nil then
      exit;
  FID_Guard.Enter;
  try
    if FIDs_Valid then
      begin
        n := Length(FIDs);
        { The engine hands out Sequence_IDs increasing within one open, so a new
          row belongs at the end. Anything else (an id lower than the tail, which
          would mean the id space was rebuilt) is treated as "index unknown"
          instead of being patched: a wrongly sorted list hides rows silently. }
        if (n = 0) or (RowID > FIDs[n - 1]) then
          begin
            SetLength(FIDs, n + 1);
            FIDs[n] := RowID;
          end
        else
            FIDs_Valid := False;
      end;
  finally
    FID_Guard.Leave;
  end;
end;

procedure TZDB2Table.ID_Index_Remove(RowID: Int64);
var
  lo, hi, mid, n, i: Integer;
  found: Boolean;
begin
  if FID_Guard = nil then
      exit;
  FID_Guard.Enter;
  try
    if FIDs_Valid then
      begin
        n := Length(FIDs);
        lo := 0;
        hi := n - 1;
        found := False;
        while lo <= hi do
          begin
            mid := (lo + hi) shr 1;
            if FIDs[mid] = RowID then
              begin
                found := True;
                break;
              end
            else if FIDs[mid] < RowID then
                lo := mid + 1
            else
                hi := mid - 1;
          end;
        if found then
          begin
            for i := mid to n - 2 do
                FIDs[i] := FIDs[i + 1];
            SetLength(FIDs, n - 1);
          end
        else
          begin
            { A live row that the index did not know about means the index is
              behind. Drop it rather than leave a deleted id being served. }
            FIDs_Valid := False;
            SetLength(FIDs, 0);
          end;
      end;
  finally
    FID_Guard.Leave;
  end;
end;

end.

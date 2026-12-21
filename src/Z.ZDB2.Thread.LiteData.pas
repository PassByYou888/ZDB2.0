(*
  ******************************************************************************
  * Lite-Data templet for HPC                                                  *
  * This unit provides a lightweight, high-level data management layer built   *
  * on top of Z.ZDB2.Thread. It abstracts away the low-level engine details    *
  * and offers a simple, deployable single-database abstraction suitable for   *
  * applications such as face databases, monitoring databases, and other       *
  * high-performance structured storage systems.                               *
  *                                                                            *
  * Data Model: Each record is represented by a TZDB2_Lite_Data object,        *
  * which includes a 64-bit Sequence_ID (unique, auto-incrementing) and        *
  * provides serialization (Encode_To_ZDB2_Data) / deserialization             *
  * (Decode_From_ZDB2_Data) hooks. The Sequence_ID is embedded in the stored   *
  * data header, enabling reverse lookup via the TZDB2_Lite_Sequence_Pool.     *
  *                                                                            *
  * Loading Modes:                                                             *
  *   1. Full Load   (Extract_Lite_Full)    : Read entire data objects in      *
  *      parallel, then decode each fully.                                     *
  *   2. Block Load  (Extract_Lite_Block)   : Read only specific block index,  *
  *      offset and size from each object.                                     *
  *   3. Position Load (Extract_Lite_Position): Read a byte range at a given   *
  *      offset from each object.                                              *
  *   4. Accelerated Header Load: If Lite_Engine_External_Header_Optimzied_    *
  *      Technology is enabled, the system stores a compact "external header"  *
  *      block during flush, containing Sequence_ID and other lightweight      *
  *      metadata for each record. On load, it first attempts to restore       *
  *      Sequence_IDs from this external header (Extract_External_Header),     *
  *      which is much faster than reading the full data, and only falls back  *
  *      to full/block/position read if the header is missing or corrupted.    *
  *                                                                            *
  * Data Flow:                                                                 *
  *   - Create_Lite_Data allocates a new Sequence_ID, instantiates a Lite_Data,*
  *     adds it to the engine pool and the Sequence_ID pool.                   *
  *   - When saving, the data is encoded (with Sequence_ID header) and written *
  *     to the underlying ZDB2 storage via the async save methods.             *
  *   - On flush, the marshal builds a sequence table (list of all IDs) and    *
  *     optionally an external header (if optimization is on), which is stored *
  *     in the database's custom header area.                                  *
  *   - Rebuild_Lite_Sequence sorts all data by Sequence_ID and rebuilds the   *
  *     reverse lookup pool, firing On_Loaded_Sequence_ID events.              *
  *                                                                            *
  * This unit is a production-ready foundation for high-end database           *
  * applications requiring fast indexing, flexible loading strategies, and     *
  * crash-safe operations.                                                     *
  ******************************************************************************
*)
unit Z.ZDB2.Thread.LiteData;

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  DateUtils, SysUtils,
  Z.Core,
{$IFDEF FPC}
  Z.FPC.GenericList,
{$ELSE FPC}
  System.IOUtils,
{$ENDIF FPC}
  Z.PascalStrings, Z.UPascalStrings, Z.UnicodeMixedLib, Z.Int128,
  Z.MemoryStream,
  Z.Status, Z.Cipher, Z.ZDB2, Z.ListEngine, Z.TextDataEngine, Z.IOThread,
  Z.HashList.Templet, Z.DFE, Z.Geometry2D,
  Z.Notify, Z.ZDB2.Thread.Queue, Z.ZDB2.Thread;

type
  { Pre }
  TZDB2_Lite = class;
  TZDB2_Lite_Data = class;
  TZDB2_Lite_Data_Class = class of TZDB2_Lite_Data;

  { Sequence ID pool structure, providing reverse lookup function }
  TZDB2_Lite_Sequence_ID_Pool = TCritical_Big_Hash_Pair_Pool<Int64, TZDB2_Lite_Data>; // Thread-safe hash map: Int64 Sequence_ID -> TZDB2_Lite_Data instance. Created by TZDB2_Lite constructor, populated during Rebuild_Lite_Sequence and when new data is created via Create_Lite_Data.

  { Chain tools, data exchange, caching, batching, computation, classification }
  TZDB2_Lite_Data_Pool = TBigList<TZDB2_Th_Engine_Data>; // Generic big list for temporarily holding TZDB2_Th_Engine_Data instances, used internally for batch processing.

  TZDB2_Lite_Sequence_ID_List = TBigList<Int64>; // List of Int64 sequence IDs, used for bulk operations.
  TZDB2_Lite_Sequence_ID_Array = TZDB2_Lite_Sequence_ID_List.TArray_T_; // Array type for sequence IDs.

  TZDB2_Lite_Data = class(TZDB2_Th_Engine_Data)
  private
    FOwner_Lite: TZDB2_Lite; // Owning TZDB2_Lite instance – assigned by TLite_Th_Engine_Marshal.Do_Add_Data when the data is added to the engine.
    FSequence_ID: Int64; // Unique 64-bit sequence identifier for this record – assigned by TZDB2_Lite.Create_Lite_Data, or restored from the stored data during decoding (Decode_From_ZDB2_Data with Update_=True), or from the external header (Decode_External_Header_Data).
  public
    property Owner_Lite: TZDB2_Lite read FOwner_Lite;
    property Sequence_ID: Int64 read FSequence_ID write FSequence_ID;

    constructor Create(); override;
    destructor Destroy; override;
    procedure Do_Remove(); override; // Overridden to remove this instance from the owner's Sequence_ID pool.

    // Encode the raw data (Data_Source, a TMS64) into a TMem64 buffer suitable for ZDB2 storage.
    // The encoding prepends an 8-byte header containing the Sequence_ID, then the raw data.
    // If AutoFree_ is True, Data_Source is freed after encoding.
    function Encode_To_ZDB2_Data(Data_Source: TMS64; AutoFree_: Boolean): TMem64; virtual;
    // Decode a TMem64 buffer (as read from ZDB2) back into a TMS64.
    // If Update_ is True, the Sequence_ID is extracted from the buffer and updated in this instance.
    // Otherwise, the Sequence_ID is skipped and the remaining raw data is returned.
    function Decode_From_ZDB2_Data(Data_Source: TMem64; Update_: Boolean): TMS64; virtual;
    // Encode this instance's Sequence_ID into an external header data block (used for optimized header-only loading).
    procedure Encode_External_Header_Data(Data_Source: TMem64); virtual;
    // Decode and restore the Sequence_ID from an external header data block (without reading the full data).
    procedure Decode_External_Header_Data(Data_Source: TMem64); virtual;
  end;

  TLite_Th_Engine_Marshal = class(TZDB2_Th_Engine_Marshal)
  public
    Owner_Lite: TZDB2_Lite; // Back-reference to the owning TZDB2_Lite – assigned by TZDB2_Lite constructor.

    procedure Do_Add_Data(Sender: TZDB2_Th_Engine_Data); override; // Called when a data object is added to the engine; sets Sender's FOwner_Lite.
    procedure Do_Remove_Data(Sender: TZDB2_Th_Engine_Data); override; // Called when a data object is removed.
    procedure Prepare_Flush_External_Header(Th_Engine_: TZDB2_Th_Engine; var Sequence_Table: TZDB2_BlockHandle; Flush_Instance_Pool: TZDB2_Th_Engine_Data_Instance_Pool; External_Header_Data_: TMem64); override;
    // During flush, if external header optimization is enabled, this method serializes each data's Sequence_ID (and optionally other metadata) into a compact External_Header_Data_ block, which is stored in the database header for fast loading.
    procedure Do_Extract_Th_Eng(ThSender: TCompute); virtual; // Worker thread that decodes the external header for a single engine.
    procedure Extract_External_Header(var Extract_Done: Boolean); virtual; // Iterates over all engines, reads their external header blocks in parallel, and restores Sequence_IDs without loading the full data. If successful, Extract_Done is True.
    function Begin_Custom_Build: TZDB2_Th_Engine; virtual; // Hook to create a custom engine before building; can be overridden for derived classes.
    function End_Custom_Build(Eng_: TZDB2_Th_Engine): Boolean; virtual; // Hook to finalize custom engine build; default calls Eng_.Build with Current_Data_Class.
  end;

  TLite_Th_Engine_Marshal_Class = class of TLite_Th_Engine_Marshal; // Meta-class for creating TLite_Th_Engine_Marshal instances.

  TBaseClass = class of TLite_Th_Engine_Marshal; // Alias for backward compatibility.

  TOn_Loaded_Sequence_ID = procedure(Sender: TZDB2_Lite; Data: TZDB2_Lite_Data) of object; // Event fired after Rebuild_Lite_Sequence for each data object.

  TZDB2_Lite = class(TCore_Object_Intermediate)
  private
    FCritical: TCritical; // Lock for thread safety – created by constructor.
    FBatch_Post_Num: Integer; // Number of pending batch posts – used internally.
    FCurrent_Lite_Sequence_ID: Int64; // Next auto-incrementing Sequence_ID to assign – initialized to 1, incremented atomically in Create_Lite_Data.
    FLite_Data_Class: TZDB2_Lite_Data_Class; // Class type for creating TZDB2_Lite_Data instances – set by constructor or Set_Lite_Data_Class.
    FLite_Th_Engine_Marshal_Class: TLite_Th_Engine_Marshal_Class; // Class type for the underlying marshal – set by constructor.
    FLite: TLite_Th_Engine_Marshal; // The actual marshal instance that manages the engine pool and data lists – created by constructor.
    FLite_Sequence_Pool: TZDB2_Lite_Sequence_ID_Pool; // Thread-safe pool mapping Sequence_ID -> Lite_Data instance – created by constructor, populated during Rebuild_Lite_Sequence and on new data creation.
    FLite_Engine_External_Header_Optimzied_Technology: Boolean; // When True, enables the external-header optimization: on flush, a compact metadata block is written; on load, the system tries to restore Sequence_IDs from this block first, avoiding full data reads. Set by user (default False).
    FOn_Loaded_Sequence_ID: TOn_Loaded_Sequence_ID; // Callback fired for each data after sequence rebuild – set by user.
    procedure Set_Lite_Data_Class(const Value: TZDB2_Lite_Data_Class); // Updates FLite_Data_Class and also sets the marshal's Current_Data_Class.
  public
    property Lite_Data_Class: TZDB2_Lite_Data_Class read FLite_Data_Class write Set_Lite_Data_Class;
    property Lite: TLite_Th_Engine_Marshal read FLite;
    property Lite_Sequence_Pool: TZDB2_Lite_Sequence_ID_Pool read FLite_Sequence_Pool;
    property On_Loaded_Sequence_ID: TOn_Loaded_Sequence_ID read FOn_Loaded_Sequence_ID write FOn_Loaded_Sequence_ID;
    property Batch_Post_Num: Integer read FBatch_Post_Num;
    property Post_Batch_Num: Integer read FBatch_Post_Num;

    constructor Create(); overload;
    constructor Create(Lite_Data_Class_: TZDB2_Lite_Data_Class); overload;
    constructor Create(Lite_Data_Class_: TZDB2_Lite_Data_Class; Lite_Th_Engine_Marshal_ClasLite_: TLite_Th_Engine_Marshal_Class); overload;
    destructor Destroy; override;

    // Build database from a script (TTextDataEngine) describing engine configurations.
    // Each section defines one engine; the database files are created under Root_Path_.
    // If OnlyRead_ is True, all engines are opened read-only.
    procedure Build_DB_From_Script(Root_Path_: U_String; te: TTextDataEngine; OnlyRead_: Boolean); virtual;

    // Generate a configuration script for a multi-engine setup with given parameters.
    // Name_ is the base name, Lite_Num is the number of engines, etc.
    // Temp_Runtime_Model enables temporary/cleanup flags (RemoveDatabaseOnDestroy, etc.).
    function Make_Script(Name_: U_String; Lite_Num: Integer;
      First_Inited_Physics_Space, Delta: Int64; BlockSize: Word;
      Cipher_Security_: TCipherSecurity; Temp_Runtime_Model: Boolean): TTextDataEngine;

    // Open a database from a script file.
    function Open_DB(script_conf_: U_String): Boolean; overload;
    function Open_DB(script_conf_: U_String; OnlyRead_: Boolean): Boolean; overload;
    function Open_DB(path_: U_String; script_code_: TTextDataEngine; OnlyRead_: Boolean): Boolean; overload;

    // Close the database: stops copy tasks, flushes, clears ownership, frees marshal and sequence pool, then reinitializes them.
    procedure Close_DB; virtual;

    property Lite_Engine_External_Header_Optimzied_Technology: Boolean read FLite_Engine_External_Header_Optimzied_Technology write FLite_Engine_External_Header_Optimzied_Technology;

    // Callback used by parallel full-load to decode each data after reading.
    procedure Do_Th_Lite_Data_Full_Loaded(Sender: TZDB2_Th_Engine_Data; IO_: TMS64); virtual;
    // Extract all data in full: first attempts external-header restoration; if that fails, uses parallel full-load with Do_Th_Lite_Data_Full_Loaded.
    procedure Extract_Lite_Full(ThNum_: Integer); virtual;

    // Callback used by parallel block-load to decode block data.
    procedure Do_Th_Lite_Data_Block_Loaded(Sender: TZDB2_Th_Engine_Data; IO_: TMem64); virtual;
    // Extract data reading only a specific block (index, offset, size) from each object.
    procedure Extract_Lite_Block(ThNum_: Integer; Block_Index, Block_Offset, Block_Read_Size: Integer); virtual;

    // Callback used by parallel position-load to decode positional data.
    procedure Do_Th_Lite_Data_Position_Loaded(Sender: TZDB2_Th_Engine_Data; IO_: TMS64); virtual;
    // Extract data reading a byte range (offset, size) from each object.
    procedure Extract_Lite_Position(ThNum_: Integer; Position_Offset, Position_Read_Size: Int64); virtual;
    { Bulk variant used by Extract_Lite_Position: one queue command per chunk of rows
      instead of one per row, same per-row decode afterwards. }
    procedure Bulk_Lite_Position_Load(Position_Offset, Position_Read_Size: Int64); virtual;

    // Comparison function for sorting Lite_Data by Sequence_ID (ascending).
    function Do_Lite_Data_Sort_By_Sequence_ID(var L, R: TZDB2_Th_Engine_Data): Integer; virtual;
    // Rebuild the sequence pool: sort data by Sequence_ID, update FCurrent_Lite_Sequence_ID, and repopulate the reverse lookup pool.
    // This is called after any loading method completes. It also fires On_Loaded_Sequence_ID for each data.
    procedure Rebuild_Lite_Requence; virtual;

    // Create a new Lite_Data instance with a new unique Sequence_ID.
    // The data is added to the marshal's pool (via Add_Data_To_Minimize_Size_Engine), the Sequence_ID is set, and the sequence pool is updated.
    function Create_Lite_Data(): TZDB2_Lite_Data; virtual;

    // Check and clean recycle pools (frees data instances that are no longer referenced).
    procedure Check_Recycle_Pool; virtual;

    // Call Progress on all data objects (for periodic maintenance).
    function Progress: Integer; virtual;

    // Backup database: creates a backup copy of each engine, keeping Reserve_ most recent backups.
    procedure Backup(Reserve_: Word); virtual;
    // Create a backup only if no backup exists.
    procedure Backup_If_No_Exists(); virtual;
    // Flush all pending writes to storage. If WaitQueue_ is True, waits for all commands to finish.
    procedure Flush(WaitQueue_: Boolean); virtual;
    // Check if any flush operation is pending.
    function Flush_Is_Busy: Boolean;
    // Total data size used (sum of all data object sizes).
    function Database_Size: Int64;
    // Total physical size (including overhead and free space).
    function Database_Physics_Size: Int64;
    // Total number of data objects.
    function Total: NativeInt;
    // Total number of pending commands in all engine queues.
    function QueueNum: NativeInt;
    // Fragment buffer statistics (for safe-flush streams).
    function Fragment_Buffer_Num: Int64;
    function Fragment_Buffer_Memory: Int64;

    { test case }
    class procedure Do_Test_Post(Eng_: TZDB2_Lite);
    class procedure Do_Test_Get_Data(Eng_: TZDB2_Lite);
    class procedure Test();
  end;

implementation

{ A/B switches for the open path, read once and cached because they are consulted on
  every table open. ZDB2_BULK_OPEN=0 restores the one command per row loader, which
  is the only way to compare the two on the same machine. ZDB2_BULK_CHUNK=<n> sets
  the rows per batch command (1..65536). }
var
  Bulk_Open_Cache: Integer = -1;
  Bulk_Chunk_Cache: Integer = -1;

function Bulk_Open_On: Boolean;
begin
  if Bulk_Open_Cache < 0 then
      Bulk_Open_Cache := Ord(SysUtils.GetEnvironmentVariable('ZDB2_BULK_OPEN') <> '0');
  Result := Bulk_Open_Cache = 1;
end;

function Bulk_Open_Chunk: Integer;
var
  s: string;
begin
  if Bulk_Chunk_Cache < 0 then
    begin
      s := SysUtils.GetEnvironmentVariable('ZDB2_BULK_CHUNK');
      Bulk_Chunk_Cache := StrToIntDef(s, 1024);
      if Bulk_Chunk_Cache < 1 then
          Bulk_Chunk_Cache := 1;
      if Bulk_Chunk_Cache > 65536 then
          Bulk_Chunk_Cache := 65536;
    end;
  Result := Bulk_Chunk_Cache;
end;

constructor TZDB2_Lite_Data.Create;
begin
  inherited Create;
  FSequence_ID := 0;
  FOwner_Lite := nil;
end;

destructor TZDB2_Lite_Data.Destroy;
begin
  if FOwner_Lite <> nil then
      FOwner_Lite.FLite_Sequence_Pool.Delete(FSequence_ID);
  inherited Destroy;
end;

procedure TZDB2_Lite_Data.Do_Remove();
begin
  if FOwner_Lite <> nil then
      FOwner_Lite.Lite_Sequence_Pool.Delete(FSequence_ID);
  inherited Do_Remove();
end;

function TZDB2_Lite_Data.Encode_To_ZDB2_Data(Data_Source: TMS64; AutoFree_: Boolean): TMem64;
begin
  Result := TMem64.Create;
  Result.Size := Data_Source.Size + 8;
  Result.Position := 0;
  Result.WriteInt64(FSequence_ID);
  Result.WritePtr(Data_Source.Memory, Data_Source.Size);
  if AutoFree_ then
      DisposeObject(Data_Source);
end;

function TZDB2_Lite_Data.Decode_From_ZDB2_Data(Data_Source: TMem64; Update_: Boolean): TMS64;
begin
  if Update_ then
    begin
      Data_Source.Position := 0;
      FSequence_ID := Data_Source.ReadInt64;
    end
  else
      Data_Source.Position := 8;
  Result := TMS64.Create;
  Result.Mapping(Data_Source.PosAsPtr, Data_Source.Size - Data_Source.Position);
  Do_Ready;
end;

procedure TZDB2_Lite_Data.Encode_External_Header_Data(Data_Source: TMem64);
begin
  Data_Source.WriteInt64(Sequence_ID);
end;

procedure TZDB2_Lite_Data.Decode_External_Header_Data(Data_Source: TMem64);
begin
  Sequence_ID := Data_Source.ReadInt64;
  Do_Ready;
end;

procedure TLite_Th_Engine_Marshal.Do_Add_Data(Sender: TZDB2_Th_Engine_Data);
begin
  TZDB2_Lite_Data(Sender).FOwner_Lite := Owner_Lite;
end;

procedure TLite_Th_Engine_Marshal.Do_Remove_Data(Sender: TZDB2_Th_Engine_Data);
begin
end;

procedure TLite_Th_Engine_Marshal.Prepare_Flush_External_Header(Th_Engine_: TZDB2_Th_Engine; var Sequence_Table: TZDB2_BlockHandle; Flush_Instance_Pool: TZDB2_Th_Engine_Data_Instance_Pool; External_Header_Data_: TMem64);
var
  tmp: TMem64;
begin
  if Flush_Instance_Pool.Num <= 0 then
      exit;
  if not TZDB2_Lite(Owner).Lite_Engine_External_Header_Optimzied_Technology then
      exit;

  External_Header_Data_.Clear;
  External_Header_Data_.WriteInt64(Flush_Instance_Pool.Num);
  with Flush_Instance_Pool.Repeat_ do
    repeat
      External_Header_Data_.WriteInt32(Queue^.Data.ID);
      tmp := TMem64.CustomCreate(1536);
      TZDB2_Lite_Data(Queue^.Data).Encode_External_Header_Data(tmp);
      External_Header_Data_.WriteInt32(tmp.Size);
      External_Header_Data_.WritePtr(tmp.Memory, tmp.Size);
      DisposeObject(tmp);
    until not Next;
end;

procedure TLite_Th_Engine_Marshal.Do_Extract_Th_Eng(ThSender: TCompute);
var
  Eng_: TZDB2_Th_Engine;
  Error_Num: PInt64;
  num_: Int64;
  ID_: Integer;
  siz_: Integer;
  Inst_: TZDB2_Lite_Data;
  tmp: TMem64;
begin
  Eng_ := ThSender.UserObject as TZDB2_Th_Engine;
  Error_Num := ThSender.UserData;

  Eng_.External_Header_Data.Position := 0;
  num_ := Eng_.External_Header_Data.ReadInt64;

  while num_ > 0 do
    begin
      ID_ := Eng_.External_Header_Data.ReadInt32;
      Inst_ := TZDB2_Lite_Data(Eng_.Th_Engine_ID_Data_Pool[ID_]);
      if Inst_ = nil then
        begin
          AtomInc(Error_Num^);
          break;
        end;
      try
        siz_ := Eng_.External_Header_Data.ReadInt32;
        tmp := TMem64.Create;
        tmp.Mapping(Eng_.External_Header_Data.PosAsPtr, siz_);
        Inst_.Decode_External_Header_Data(tmp);
        DisposeObject(tmp);
        Eng_.External_Header_Data.Position := Eng_.External_Header_Data.Position + siz_;
      except
        AtomInc(Error_Num^);
        break;
      end;
      dec(num_);
    end;
end;

procedure TLite_Th_Engine_Marshal.Extract_External_Header(var Extract_Done: Boolean);
var
  Error_Num: Int64;

  function Check_External_Header: NativeInt;
  begin
    { external-header optimize tech }
    Result := 0;
    if Engine_Pool.Num > 0 then
      with Engine_Pool.Repeat_ do
        repeat
          if Queue^.Data.External_Header_Data.Size >= 8 then
              Inc(Result);
        until not Next;
  end;

var
  Signal_: TBool_Signal_Array;
begin
  Extract_Done := False;
  if not TZDB2_Lite(Owner).Lite_Engine_External_Header_Optimzied_Technology then
      exit;
  Error_Num := 0;
  if Check_External_Header <> Engine_Pool.Num then
      exit;
  if Engine_Pool.Num > 0 then
    begin
      SetLength(Signal_, Engine_Pool.Num);
      with Engine_Pool.Repeat_ do
        repeat
            TCompute.RunM(@Error_Num, Queue^.Data, Do_Extract_Th_Eng, @Signal_[I__], nil);
        until not Next;
      Wait_All_Signal(Signal_, False);
    end;
  Extract_Done := Error_Num = 0;
end;

function TLite_Th_Engine_Marshal.Begin_Custom_Build: TZDB2_Th_Engine;
begin
  Result := TZDB2_Th_Engine.Create(Self);
end;

function TLite_Th_Engine_Marshal.End_Custom_Build(Eng_: TZDB2_Th_Engine): Boolean;
begin
  Eng_.Build(Current_Data_Class);
  Result := Eng_.Ready;
end;

procedure TZDB2_Lite.Set_Lite_Data_Class(const Value: TZDB2_Lite_Data_Class);
begin
  FLite_Data_Class := Value;
  FLite.Current_Data_Class := FLite_Data_Class;
end;

constructor TZDB2_Lite.Create();
begin
  inherited Create;
  FBatch_Post_Num := 0;
  FCurrent_Lite_Sequence_ID := 1;
  FCritical := TCritical.Create(ClassName + '.Critical');
  FLite_Data_Class := TZDB2_Lite_Data;
  FLite_Th_Engine_Marshal_Class := TLite_Th_Engine_Marshal;
  FLite := FLite_Th_Engine_Marshal_Class.Create(Self);
  FLite.Current_Data_Class := FLite_Data_Class;
  FLite.Owner_Lite := Self;
  FLite_Sequence_Pool := TZDB2_Lite_Sequence_ID_Pool.Create(1024 * 1024, nil);
  FLite_Sequence_Pool.Track_Queue := False; // keyed set only: no queue node to unlink at teardown
  FLite_Engine_External_Header_Optimzied_Technology := False;
  FOn_Loaded_Sequence_ID := nil;
end;

constructor TZDB2_Lite.Create(Lite_Data_Class_: TZDB2_Lite_Data_Class);
begin
  inherited Create;
  FBatch_Post_Num := 0;
  FCurrent_Lite_Sequence_ID := 1;
  FCritical := TCritical.Create(ClassName + '.Critical');
  FLite_Data_Class := Lite_Data_Class_;
  FLite_Th_Engine_Marshal_Class := TLite_Th_Engine_Marshal;
  FLite := FLite_Th_Engine_Marshal_Class.Create(Self);
  FLite.Current_Data_Class := FLite_Data_Class;
  FLite.Owner_Lite := Self;
  FLite_Sequence_Pool := TZDB2_Lite_Sequence_ID_Pool.Create(1024 * 1024, nil);
  FLite_Sequence_Pool.Track_Queue := False; // keyed set only: no queue node to unlink at teardown
  FLite_Engine_External_Header_Optimzied_Technology := False;
  FOn_Loaded_Sequence_ID := nil;
end;

constructor TZDB2_Lite.Create(Lite_Data_Class_: TZDB2_Lite_Data_Class; Lite_Th_Engine_Marshal_ClasLite_: TLite_Th_Engine_Marshal_Class);
begin
  inherited Create;
  FBatch_Post_Num := 0;
  FCurrent_Lite_Sequence_ID := 1;
  FCritical := TCritical.Create(ClassName + '.Critical');
  FLite_Data_Class := Lite_Data_Class_;
  FLite_Th_Engine_Marshal_Class := Lite_Th_Engine_Marshal_ClasLite_;
  FLite := FLite_Th_Engine_Marshal_Class.Create(Self);
  FLite.Current_Data_Class := FLite_Data_Class;
  FLite.Owner_Lite := Self;
  FLite_Sequence_Pool := TZDB2_Lite_Sequence_ID_Pool.Create(1024 * 1024, nil);
  FLite_Sequence_Pool.Track_Queue := False; // keyed set only: no queue node to unlink at teardown
  FLite_Engine_External_Header_Optimzied_Technology := False;
  FOn_Loaded_Sequence_ID := nil;
end;

destructor TZDB2_Lite.Destroy;
begin
  { stop copy }
  FLite.Stop_Copy;

  { Safe flush, and safe means waiting: Flush(False) only posts the work, and the
    marshal is freed on the next line, so a row still in the write queue would be
    discarded with it. That is how a just inserted row went missing after a
    reopen on macOS, where the writer thread loses the race more often. }
  FLite.Flush(True);

  { reset owner }
  if FLite.Data_Marshal.Num > 0 then
    with FLite.Data_Marshal.Repeat_ do
      repeat
          TZDB2_Lite_Data(Queue^.Data).FOwner_Lite := nil;
      until not Next;

  { free db }
  DisposeObjectAndNil(FLite);
  DisposeObjectAndNil(FLite_Sequence_Pool);

  DisposeObjectAndNil(FCritical);
  inherited Destroy;
end;

procedure TZDB2_Lite.Build_DB_From_Script(Root_Path_: U_String; te: TTextDataEngine; OnlyRead_: Boolean);
var
  L: TPascalStringList;
  i: Integer;
  HL: THashStringList;
  n: U_String;
  Eng_: TZDB2_Th_Engine;
begin
  umlCreateDirectory(Root_Path_);
  L := TPascalStringList.Create;
  te.GetSectionList(L);

  if L.Count > 0 then
    begin
      for i := 0 to L.Count - 1 do
        begin
          HL := te.HStringList[L[i]];
          { prepare database file }
          n := umlTrimSpace(HL.GetDefaultValue('database', ''));
          if (n <> '') and (not n.Exists(['/', '\'])) then
              HL.SetDefaultValue('database', umlCombineFileName(Root_Path_, n));

          { update OnlyRead }
          HL.SetDefaultText_Bool('OnlyRead', OnlyRead_);

          { extract database type }
          Eng_ := TZDB2_Th_Engine.Create(FLite);
          Eng_.ReadConfig(L[i], HL);
          if Eng_.BlockSize < 1024 then
              Eng_.BlockSize := 1024;
        end;
    end;
  { free temp }
  DisposeObject(L);

  { create or open datgabase }
  FLite.Build();
end;

function TZDB2_Lite.Make_Script(Name_: U_String; Lite_Num: Integer;
  First_Inited_Physics_Space, Delta: Int64; BlockSize: Word;
  Cipher_Security_: TCipherSecurity; Temp_Runtime_Model: Boolean): TTextDataEngine;
var
  tmp: TZDB2_Th_Engine_Marshal;
  i: Integer;
  Eng_: TZDB2_Th_Engine;
  HL: THashStringList;
begin
  Result := TTextDataEngine.Create;
  tmp := FLite_Th_Engine_Marshal_Class.Create(nil);
  for i := 0 to Lite_Num - 1 do
    begin
      Eng_ := TZDB2_Th_Engine.Create(tmp);
      Eng_.Name := PFormat('%s(%d)', [Name_.Text, i + 1]);
      Eng_.Database_File := PFormat('%s(%d).ZDB2', [Name_.Text, i + 1]);
      Eng_.Fast_Alloc_Space := True;
      Eng_.First_Inited_Physics_Space := First_Inited_Physics_Space;
      Eng_.Auto_Append_Space := True;
      Eng_.Delta := Delta;
      Eng_.BlockSize := BlockSize;
      Eng_.Cipher_Security := Cipher_Security_;
      if Temp_Runtime_Model then
        begin
          Eng_.RemoveDatabaseOnDestroy := True;
          Eng_.Fragment_Space_Enabled := False;
          Eng_.External_Header_Technology := False;
        end;
      HL := Result.HStringList[Eng_.Name];
      Eng_.WriteConfig(HL);
    end;

  DisposeObject(tmp);
end;

function TZDB2_Lite.Open_DB(script_conf_: U_String): Boolean;
begin
  Result := Open_DB(script_conf_, False);
end;

function TZDB2_Lite.Open_DB(script_conf_: U_String; OnlyRead_: Boolean): Boolean;
var
  te: TTextDataEngine;
begin
  Result := False;
  if not umlFileExists(script_conf_) then
      exit;
  te := TTextDataEngine.Create;
  try
    te.LoadFromFile(script_conf_);
    Build_DB_From_Script(umlGetFilePath(script_conf_), te, OnlyRead_);
    Result := True;
  except
      Close_DB;
  end;
  DisposeObject(te);
end;

function TZDB2_Lite.Open_DB(path_: U_String; script_code_: TTextDataEngine; OnlyRead_: Boolean): Boolean;
begin
  Result := False;
  Close_DB;
  try
    Build_DB_From_Script(path_, script_code_, OnlyRead_);
    Result := True;
  except
  end;
end;

procedure TZDB2_Lite.Close_DB;
begin
  { stop copy }
  FLite.Stop_Copy;

  { Safe flush - waiting, not posting. The engine is disposed a few lines down,
    and a queued row that has not been written yet dies with it. Skipping the
    wait is a real data loss window, not just a shutdown nicety: the reopen in
    06_sql/10_script lost the last row on macOS (and would, rarely, on Windows). }
  FLite.Flush(True);

  { reset owner }
  if FLite.Data_Marshal.Num > 0 then
    with FLite.Data_Marshal.Repeat_ do
      repeat
          TZDB2_Lite_Data(Queue^.Data).FOwner_Lite := nil;
      until not Next;

  { free db }
  DisposeObjectAndNil(FLite);
  DisposeObjectAndNil(FLite_Sequence_Pool);

  { rebuild }
  FCurrent_Lite_Sequence_ID := 1;

  FLite := FLite_Th_Engine_Marshal_Class.Create(Self);
  FLite.Current_Data_Class := FLite_Data_Class;
  FLite.Owner_Lite := Self;
  FLite_Sequence_Pool := TZDB2_Lite_Sequence_ID_Pool.Create(1024 * 1024, nil);
  FLite_Sequence_Pool.Track_Queue := False; // keyed set only: no queue node to unlink at teardown
end;

procedure TZDB2_Lite.Do_Th_Lite_Data_Full_Loaded(Sender: TZDB2_Th_Engine_Data; IO_: TMS64);
var
  Inst_: TZDB2_Lite_Data;
begin
  Inst_ := Sender as TZDB2_Lite_Data;
  DisposeObject(Inst_.Decode_From_ZDB2_Data(IO_.Mem64, True));
end;

procedure TZDB2_Lite.Extract_Lite_Full(ThNum_: Integer);
var
  Extract_Done: Boolean;
begin
  FLite_Sequence_Pool.Clear;

  Extract_Done := False;
  if FLite_Engine_External_Header_Optimzied_Technology then
      FLite.Extract_External_Header(Extract_Done); { external-header optimize tech }
  if not Extract_Done then
    begin
      FLite.Parallel_Load_M(ThNum_, Do_Th_Lite_Data_Full_Loaded, nil);
    end;

  Rebuild_Lite_Requence();
end;

procedure TZDB2_Lite.Do_Th_Lite_Data_Block_Loaded(Sender: TZDB2_Th_Engine_Data; IO_: TMem64);
var
  Inst_: TZDB2_Lite_Data;
begin
  Inst_ := Sender as TZDB2_Lite_Data;
  DisposeObject(Inst_.Decode_From_ZDB2_Data(IO_, True));
end;

procedure TZDB2_Lite.Extract_Lite_Block(ThNum_: Integer; Block_Index, Block_Offset, Block_Read_Size: Integer);
var
  Extract_Done: Boolean;
begin
  FLite_Sequence_Pool.Clear;

  Extract_Done := False;
  if FLite_Engine_External_Header_Optimzied_Technology then
      FLite.Extract_External_Header(Extract_Done); { external-header optimize tech }
  if not Extract_Done then
    begin
      FLite.Parallel_Block_Load_M(ThNum_, Block_Index, Block_Offset, Block_Read_Size, Do_Th_Lite_Data_Block_Loaded, nil);
    end;

  Rebuild_Lite_Requence();
end;

procedure TZDB2_Lite.Do_Th_Lite_Data_Position_Loaded(Sender: TZDB2_Th_Engine_Data; IO_: TMS64);
var
  Inst_: TZDB2_Lite_Data;
begin
  Inst_ := Sender as TZDB2_Lite_Data;
  DisposeObject(Inst_.Decode_From_ZDB2_Data(IO_.Mem64, True));
end;

procedure TZDB2_Lite.Extract_Lite_Position(ThNum_: Integer; Position_Offset, Position_Read_Size: Int64);
var
  Extract_Done: Boolean;
begin
  FLite_Sequence_Pool.Clear;

  Extract_Done := False;
  if FLite_Engine_External_Header_Optimzied_Technology then
      FLite.Extract_External_Header(Extract_Done); { external-header optimize tech }
  if not Extract_Done then
    begin
      { Position load is the table open path: one header per row. The parallel
        loader submits one queue command per row, and a command costs ~160 us even
        for 56 bytes, so a 100k row table opened in 17.7 s with the IO being a
        rounding error. The batch path sends one command per chunk instead and
        keeps the rest of the pipeline identical. }
      if Bulk_Open_On then
          Bulk_Lite_Position_Load(Position_Offset, Position_Read_Size)
      else
          FLite.Parallel_Position_Load_M(ThNum_, Position_Offset, Position_Read_Size, Do_Th_Lite_Data_Position_Loaded, nil);
    end;

  Rebuild_Lite_Requence();
end;

{ One command per chunk of rows, then the same per-row decode the parallel loader
  used, so the rest of the open path cannot tell the difference. A chunk is a
  trade: bigger chunks mean fewer round trips but a longer stall if the engine
  wedges, and 1024 rows of 64 byte headers is 64 KB of buffers. }
procedure TZDB2_Lite.Bulk_Lite_Position_Load(Position_Offset, Position_Read_Size: Int64);
var
  batch: TZDB2_Th_Position_Batch;
  streams: array of TMS64;
  insts: array of TZDB2_Th_Engine_Data;
  cur_engine: TZDB2_Th_Queue;
  count, i, k, chunk_n, max_chunk: Integer;
begin
  count := 0;
  SetLength(insts, FLite.Data_Marshal.Num);
  if FLite.Data_Marshal.Num > 0 then
    with FLite.Data_Marshal.Repeat_ do
      repeat
        if (Queue^.Data <> nil) and Queue^.Data.Can_Load then
          begin
            insts[count] := Queue^.Data;
            inc(count);
          end;
      until not Next;
  if count = 0 then
      exit;

  max_chunk := Bulk_Open_Chunk;
  i := 0;
  while i < count do
    begin
      { A command belongs to one queue. Every Lite table runs one engine, but the
        marshal is a general container, so a chunk never spans engines: if the next
        row belongs to a different one, the chunk simply ends here. }
      cur_engine := TZDB2_Lite_Data(insts[i]).Engine;
      chunk_n := 0;
      while (chunk_n < max_chunk) and (i + chunk_n < count) and
        (TZDB2_Lite_Data(insts[i + chunk_n]).Engine = cur_engine) do
          inc(chunk_n);

      SetLength(batch.Ids, chunk_n);
      SetLength(batch.Streams, chunk_n);
      SetLength(batch.Ok, chunk_n);
      SetLength(streams, chunk_n);
      for k := 0 to chunk_n - 1 do
        begin
          streams[k] := TMS64.Create;
          batch.Ids[k] := TZDB2_Lite_Data(insts[i + k]).ID;
          batch.Streams[k] := streams[k];
          batch.Ok[k] := False;
        end;
      try
          cur_engine.Sync_Get_Position_Batch(@batch, Position_Offset, Position_Read_Size);
        finally
          for k := 0 to chunk_n - 1 do
            begin
              try
                if batch.Ok[k] and (streams[k].Size > 0) then
                  begin
                    streams[k].Position := 0;
                    Do_Th_Lite_Data_Position_Loaded(insts[i + k], streams[k]);
                  end;
              except
              end;
              DisposeObject(streams[k]);
            end;
        end;
      i := i + chunk_n;
    end;
end;

function TZDB2_Lite.Do_Lite_Data_Sort_By_Sequence_ID(var L, R: TZDB2_Th_Engine_Data): Integer;
begin
  Result := CompareInt64(TZDB2_Lite_Data(L).FSequence_ID, TZDB2_Lite_Data(R).FSequence_ID);
end;

procedure TZDB2_Lite.Rebuild_Lite_Requence;
begin
  FCurrent_Lite_Sequence_ID := 1;
  if FLite.Data_Marshal.Num > 0 then
    begin
      { Restore structure pools in order }
      DoStatus('Rebuild Sequence..');
      FLite.Sort_M(Do_Lite_Data_Sort_By_Sequence_ID);
      FCurrent_Lite_Sequence_ID := TZDB2_Lite_Data(FLite.Data_Marshal.Last^.Data).FSequence_ID + 1;

      { Build Sequence_ID reverse lookup structure }
      if Assigned(FOn_Loaded_Sequence_ID) then
        begin
          with FLite.Data_Marshal.Repeat_ do
            repeat
              FLite_Sequence_Pool.Add(TZDB2_Lite_Data(Queue^.Data).FSequence_ID, TZDB2_Lite_Data(Queue^.Data), False);
              FOn_Loaded_Sequence_ID(Self, TZDB2_Lite_Data(Queue^.Data));
            until not Next;
        end
      else
        begin
          with FLite.Data_Marshal.Repeat_ do
            repeat
                FLite_Sequence_Pool.Add(TZDB2_Lite_Data(Queue^.Data).FSequence_ID, TZDB2_Lite_Data(Queue^.Data), False);
            until not Next;
        end;
    end;
end;

function TZDB2_Lite.Create_Lite_Data: TZDB2_Lite_Data;
var
  data_inst_: TZDB2_Lite_Data;
begin
  FCritical.Lock;
  try
      data_inst_ := FLite.Add_Data_To_Minimize_Size_Engine as TZDB2_Lite_Data;
  except
      data_inst_ := nil;
  end;
  FCritical.UnLock;
  if data_inst_ <> nil then
    begin
      data_inst_.FSequence_ID := FCurrent_Lite_Sequence_ID;
      FCritical.Inc_(FCurrent_Lite_Sequence_ID);
      FLite_Sequence_Pool.Add(data_inst_.FSequence_ID, data_inst_, False);
    end;
  Result := data_inst_;
end;

procedure TZDB2_Lite.Check_Recycle_Pool;
begin
  FLite.Check_Recycle_Pool;
end;

function TZDB2_Lite.Progress: Integer;
begin
  Result := 0;
  if FLite.Progress then
      Inc(Result);
end;

procedure TZDB2_Lite.Backup(Reserve_: Word);
begin
  FLite.Backup(Reserve_);
end;

procedure TZDB2_Lite.Backup_If_No_Exists;
begin
  FLite.Backup_If_No_Exists();
end;

procedure TZDB2_Lite.Flush(WaitQueue_: Boolean);
begin
  FLite.Flush(WaitQueue_);
end;

function TZDB2_Lite.Flush_Is_Busy: Boolean;
begin
  Result := FLite.Flush_Is_Busy;
end;

function TZDB2_Lite.Database_Size: Int64;
begin
  Result := FLite.Database_Size;
end;

function TZDB2_Lite.Database_Physics_Size: Int64;
begin
  Result := FLite.Database_Physics_Size;
end;

function TZDB2_Lite.Total: NativeInt;
begin
  Result := FLite.Total;
end;

function TZDB2_Lite.QueueNum: NativeInt;
begin
  Result := FLite.QueueNum;
end;

function TZDB2_Lite.Fragment_Buffer_Num: Int64;
begin
  Result := FLite.Fragment_Buffer_Num;
end;

function TZDB2_Lite.Fragment_Buffer_Memory: Int64;
begin
  Result := FLite.Fragment_Buffer_Memory;
end;

class procedure TZDB2_Lite.Do_Test_Post(Eng_: TZDB2_Lite);
var
  i: Integer;
  d: TDFE;
  M64: TMS64;
  tmp_m64: TMS64;
begin
  for i := 0 to 300 do
    begin
      d := TDFE.Create;

      d.WriteInt64(umlRR64(0, $FFFFFFFFFFFFFFF));

      tmp_m64 := TMS64.Create;
      d.FastEncodeTo(tmp_m64);
      DisposeObject(d);
      with Eng_.Create_Lite_Data do
          Async_Save_And_Free_Data(Encode_To_ZDB2_Data(tmp_m64, True));

      if i mod 10 = 0 then
          Eng_.Flush(True);
    end;
  Eng_.Flush(True);
end;

class procedure TZDB2_Lite.Do_Test_Get_Data(Eng_: TZDB2_Lite);
var
  num_: Integer;
begin
  num_ := 0;
{$IFDEF DELPHI}
  Eng_.Lite.Begin_Loop;
  if Eng_.Lite.Data_Marshal.Num > 0 then
    with Eng_.Lite.Repeat_ do
      repeat
        while num_ > 10 do
            TCompute.Sleep(1);
        AtomInc(num_);
        Queue^.Data.Async_Load_Stream_P(procedure(Sender: TZDB2_Th_Engine_Data; stream: TMS64; Successed: Boolean)
          var
            tmp: TMS64;
            Inst_: TZDB2_Lite_Data;
          begin
            if not Successed then
                exit;
            Inst_ := Sender as TZDB2_Lite_Data;
            tmp := Inst_.Decode_From_ZDB2_Data(stream.Mem64, False);
            DisposeObject(tmp);
            AtomDec(num_);
          end);
      until not Next;
  Eng_.Lite.End_Loop;
  while num_ > 0 do
      TCompute.Sleep(1);

  while num_ > 0 do
      TCompute.Sleep(1);
{$ENDIF DELPHI}
end;

class procedure TZDB2_Lite.Test;
var
  Eng_: TZDB2_Lite;
  te: TTextDataEngine;
begin
  Eng_ := TZDB2_Lite.Create;
  { make script templet }
  te := Eng_.Make_Script('test', 2, 1 * 1024 * 1024, 1 * 1024 * 1024, 1536, TCipherSecurity.csNone, False);
  Eng_.Build_DB_From_Script(umlCombinePath(umlCurrentPath, 'ZDB2_Lite_Test'), te, False);
  DisposeObject(te);
  Eng_.Lite_Engine_External_Header_Optimzied_Technology := True;
  Eng_.Extract_Lite_Full(10);

  if True then
      Do_Test_Post(Eng_);

  if True then
      Do_Test_Get_Data(Eng_);

  Eng_.Lite.Wait_Busy_Task;
  DisposeObject(Eng_);
end;

end.

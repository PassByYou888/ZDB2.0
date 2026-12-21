unit Z.ZDB2.DataSet.Dataset;
{ TDataSet adapter for the ZDB2 relational layer.

  One source file, two runtimes: Delphi's Data.DB and FPC's DB disagree about the
  virtual signatures a dataset must override, so the differences are isolated in
  IFDEF FPC blocks and the actual logic is written once. The braces are left out
  on purpose: a brace comment cannot contain a compiler directive, because the
  first closing brace of IFDEF would end the comment and hand the rest of the
  sentence to the compiler.

  What this unit is responsible for:

    * turning a catalog entry into field definitions the VCL/LCL can bind;
    * keeping a cursor over the table's RowID list, so First/Next/Prior/Last and
      RecNo are O(1) and do not re-read the database;
    * decoding a row once per record and handing the field buffers to the RTL,
      which is what DbGrid, DbEdit and every data-aware control actually read;
    * carrying an edit in a pending row, so Insert/Edit/Post/Delete/Cancel work
      the way every data-aware control expects, and one Post is one table write;
    * memo and blob columns, through CreateBlobStream rather than a raw record
      buffer. Both RTLs route their own TBlobField, every DB aware editor and
      DbGrid's memo editor through that method, and handing back a stream of the
      real length is what keeps a value from being cut short. The buffer
      overrides still do not carry the payload, which is why a check that expects
      the bytes in the buffer at any level above the dataset is not a bug;
    * refusing, with a readable message, the column kinds this layer cannot
      represent yet instead of showing them as empty strings. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Variants, Classes,
  {$IFDEF FPC}
  DB,
  {$ELSE}
  Data.DB,
  {$ENDIF}
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Row, Z.ZDB2.DataSet.Table,
  Z.ZDB2.DataSet.Trans, Z.ZDB2.DataSet.Connection;

type
  { What the dataset stores inside a record buffer. Both RTLs hand the dataset a
    block of RecordSize bytes per record and let it decide what goes in there; this
    dataset keeps no field bytes in it (each field is decoded on demand into the
    buffer the RTL provides for that field), so the whole block is this bookmark.
    The flag matters: FPC's buffer list asks GetBookmarkFlag to decide whether a
    buffer holds a record, the start of file or the end of file, and calls
    InternalSetToRecord only for bfCurrent. }
  TZDB2Bookmark = record
    Flag: TBookmarkFlag;
    Index: Integer;
  end;
  PZDB2Bookmark = ^TZDB2Bookmark;

  { Which side of the wire the rows come from. The same component, the same
    fields, the same edit/insert/delete calls: a program can be pointed at a local
    account directory or at a running server by setting one property, which is the
    whole point of keeping one dataset instead of two. }
  TZDB2DataSetMode = (dmLocal, dmRemote);

  { A data-aware view of one table. Set Database_Dir and Table_Name,
    then Active := True; or call Open_Table for both in one step. }
  TZDB2DataSet = class(TDataSet)
  private
    FDir: U_String;
    FTable_Name: RawByteString;
    FCatalog: TZDB2Catalog;
    FTable: TZDB2Table;
    { Set when the table came from a connection: the dataset must not close or free
      what it borrowed, and every write is refused because a shared table is read
      only by construction. }
    FConn: TZDB2Connection;
    FTable_Borrowed: Boolean;
    { Remote mode. The provider is created on Open and lives as long as the
      dataset; Mode decides which path every read and write takes. Keeping the two
      paths behind one component is what makes "local today, server tomorrow" a
      property change rather than a rewrite. }
    FMode: TZDB2DataSetMode;
    { Which step of the last Open ran. An engine failure surfaces as one exception
      and the step is the only thing that says where it came from, so it is kept and
      published instead of being thrown away with the stack. }
    FOpen_Stage: string;
    { One-shot guard for the RTL comparison warm-up; see Warm_Up_Text_Compare. }
    FText_Warmed: Boolean;
    FRemote: TZDB2RemoteProvider;
    FRemote_Open: Boolean;
    FEndpoint: string;
    FRemote_User: string;
    FRemote_Password: string;
    FRemote_Info: TZDB2TableInfo;
    FRemote_Total: Integer;
    { Identity and version per row in the current window, in the same order as
      FPage_Rows. Kept beside the values instead of inside them because the values
      array is what the field decoders see. }
    FPage_IDs: array of Int64;
    FPage_Versions: array of Integer;
    FIDs: TZDB2RowIDArray;
    FActive_Index: Integer;
    FCache_Index: Integer;
    FCache_Values: TZDB2ValueArray;
    { The page window behind the cursor. A grid asks for every column of the same
      row in a burst, and then for the next row; one row at a time means one engine
      round trip per row. A window of rows fetched with one Read_Many turns a scroll
      into one round trip per window, and the single row cache above stays as the
      last-row fast path for a cell that missed the window. }
    FPage_Start: Integer;
    FPage_Rows: TZDB2RowValuesArray;
    FPage_Ok: TZDB2BoolArray;
    FPage_Rows_Wanted: Integer;
  FPage_Bytes_Wanted: Integer;
    FPage_Loads: Integer;
    FPage_Hits: Integer;
    { The row a user is editing or inserting. A record buffer holds nothing but a
      bookmark, so typed values cannot live there: they live here, GetFieldData
      serves them while the dataset is in an edit state, and InternalPost writes
      them to the table in one call. Insert carries no RowID yet, which is what
      FPending_Insert marks. }
    FPending_Values: TZDB2ValueArray;
    FPending_RowID: Int64;
    FPending_Insert: Boolean;
    FPending_Active: Boolean;
    { A whole view read only switch. Neither RTL puts ReadOnly on TDataSet (TField
      and TDataSource have one each), so the dataset itself has to carry the flag
      the RTL's CanModify is asked about. }
    FRead_Only: Boolean;
    { The write context used while Begin_Trans is in effect. Created on first use
      and handed this dataset's own table, because a second engine handle on the
      same table file would mean two writers on one file. }
    FTrans: TZDB2Trans;
    FTrans_Active: Boolean;
    { True between Begin_Bulk_Insert and End_Bulk_Insert; the table layer owns the
      queue, this flag only guards the order of calls. }
    FBulk_Active: Boolean;
    { What the pointer a blob field buffer carries points at. Both RTLs copy a
      pointer, not the bytes, into that buffer (fcl-db bufdataset.pas:2622 for
      FPC), so the copy has to outlive this call: the next blob read replaces it,
      which is exactly the contract a buffer carries. }
    FBlob_Buffer: TBytes;
    { The remote half of the component. Kept last among the fields so the local
      fields above stay grouped the way they were. }
    function Open_Remote(out Err: string): Boolean;
    { Rows the cursor can walk. Local mode counts the id list it fetched; remote
      mode has no id list of its own, so the server's reported total is the truth. }
    function Row_List_Count: Integer;
    { The column descriptions the current mode presents. Local mode reads them from
      the opened engine table, remote mode from the schema the server sent; every
      caller below is written against this one accessor so the two modes cannot
      drift apart in what they consider a column. }
    function Fields_Of: TZDB2FieldDefArray;
    { Fetches the window that contains Index over the wire, one Select_Page. }
    function Remote_Load_Page(Index: Integer; out Error_Text: string): Boolean;
    function Remote_Values_At(Index: Integer; out Values: TZDB2ValueArray;
      out Error_Text: string): Boolean;
    { Drops the window and re-reads the count after a write; Seek_RowID <> 0 parks
      the cursor on the first row, because remote rows have no id list to search. }
    procedure Remote_Refresh(Seek_RowID: Int64);
    procedure Set_Mode(const Value: TZDB2DataSetMode);
    procedure Set_Endpoint(const Value: string);
    procedure Clear_Pending;
    function Index_Of_ID(ID: Int64): Integer;
    { Re-reads the RowID list after a write, then parks the cursor on Seek_RowID
      (or on the nearest surviving position when that row is gone). }
    procedure Refresh_IDs(Seek_RowID: Int64);
    { Turns one field buffer into the Variant the row layer stores. False means
      the field type is not editable here yet. }
    function Value_From_Buffer(Field: TField; Buffer: Pointer;
      out Value: Variant): Boolean;
    procedure Set_Database_Dir(const Value: U_String);
    procedure Set_Table_Name(const Value: RawByteString);
    { The published spelling of the two above: the object inspector can only hand
      over the RTL string type, so these translate and call the real setters. }
    function Get_Database_Path: string;
    procedure Set_Database_Path(const Value: string);
    function Get_Table: string;
    procedure Set_Table(const Value: string);
    procedure Set_Read_Only(const Value: Boolean);
    { RowID at a cursor position, or 0 when the position is outside the list. }
    function ID_At(Index: Integer): Int64;
    { Values of the record at Index, decoded once and cached: a grid asks for one
      field at a time, so decoding per field would multiply the IO by the number
      of columns. }
    function Values_At(Index: Integer; out Values: TZDB2ValueArray;
      out Error_Text: string): Boolean;
    { Shared by the two GetRecord overloads the two runtimes require. }
    function Do_Get_Record(GetMode: TGetMode): TGetResult;
    { Drops the page window and the single row cache. Every write path calls it. }
    procedure Reset_Row_Cache;
    { Burns the first text comparison of the process; an FPC/Windows quirk makes
      that first call raise an OS error under a UTF-8 code page. See the body. }
    procedure Warm_Up_Text_Compare;
    procedure Set_Page_Rows(Value: Integer);
  procedure Set_Page_Bytes(Value: Integer);
  procedure Set_Connection(const Value: TZDB2Connection);
    { Loads the window that contains Index, one Read_Many for the whole window. }
    function Load_Page(Index: Integer; out Error_Text: string): Boolean;
    { The bookmark lives at the start of the record buffer, because the buffer has
      no other content and RecordSize therefore equals BookmarkSize. }
    function Bookmark_At(Buffer: Pointer): PZDB2Bookmark;
    { Cursor position the RTL currently points its controls at. Reading it from the
      active buffer rather than from FActive_Index is what makes FPC's buffer list
      work: it fills several buffers ahead of the cursor, so FActive_Index is the
      fetch position, not the display position. }
    function Active_Index: Integer;
    { Maps a column to a field type, and refuses the kinds this layer cannot
      represent yet. }
    function Map_Field_Type(const Field: TZDB2FieldDef; out Field_Type: TFieldType;
      out Size: Integer): Boolean;
    { The one implementation of field decoding; the two runtimes reach it through
      different virtuals (Pointer vs var TValueBuffer). }
    function Do_Get_Field_Data(Field: TField; Buffer: Pointer): Boolean;
    { Bytes of a memo or blob column, from the pending row while editing and from
      the table otherwise. False means the value is NULL. }
    function Blob_Bytes(Index: Integer; out Bytes: TBytes): Boolean;
    { Writes bytes back into the pending row. Called by the stream a blob column
      hands out, at the moment the caller releases it. }
    procedure Store_Blob(Index: Integer; const Bytes: TBytes);
  protected
    procedure InternalInitFieldDefs; override;
    { Delphi declares this one abstract, and the RTL calls it from exactly one
      place: TDataSet.Loaded, in the branch that runs when a DFM stored
      Active = True and the dataset was streamed by the IDE - the table would not
      open, and design time is supposed to show why. Unanswered, that branch
      raises EAbstractError and the engine's own message is gone, and every
      Create of this class carries W1020. }
    procedure InternalHandleException; override;
    procedure InternalOpen; override;
    procedure InternalClose; override;
    function IsCursorOpen: Boolean; override;
    function GetRecordCount: Integer; override;
    function GetRecNo: Integer; override;
    procedure SetRecNo(Value: {$IFDEF FPC}Longint{$ELSE}Integer{$ENDIF}); override;
    {$IFDEF FPC}
    function GetRecord(Buffer: TRecordBuffer; GetMode: TGetMode;
      DoCheck: Boolean): TGetResult; override;
    function GetFieldData(Field: TField; Buffer: Pointer): Boolean; override;
    function GetFieldData(Field: TField; Buffer: Pointer;
      NativeFormat: Boolean): Boolean; overload; override;
    procedure InternalSetToRecord(Buffer: TRecordBuffer); override;
    procedure InternalGotoBookmark(ABookmark: Pointer); override;
    function AllocRecordBuffer: TRecordBuffer; override;
    procedure FreeRecordBuffer(var Buffer: TRecordBuffer); override;
    function GetRecordSize: Word; override;
    procedure GetBookmarkData(Buffer: TRecordBuffer; Data: Pointer); override;
    procedure SetBookmarkData(Buffer: TRecordBuffer; Data: Pointer); override;
    function GetBookmarkFlag(Buffer: TRecordBuffer): TBookmarkFlag; override;
    procedure SetBookmarkFlag(Buffer: TRecordBuffer; Value: TBookmarkFlag); override;
    {$ELSE}
    { Delphi 12+ moved record buffers to TRecBuf (a NativeInt that carries the
      address) and bookmarks to TBookmark (a byte array), and kept the old
      pointer shaped virtuals as deprecated abstract methods. A concrete dataset
      has to answer every one of them, so each pair shares one implementation. }
    function GetRecord(Buffer: TRecBuf; GetMode: TGetMode;
      DoCheck: Boolean): TGetResult; overload; override;
    function GetRecord(Buffer: TRecordBuffer; GetMode: TGetMode;
      DoCheck: Boolean): TGetResult; overload; override;
    function GetFieldData(Field: TField; var Buffer: TValueBuffer): Boolean; overload; override;
    function GetFieldData(Field: TField; var Buffer: TValueBuffer;
      NativeFormat: Boolean): Boolean; overload; override;
    procedure InternalSetToRecord(Buffer: TRecBuf); overload; override;
    procedure InternalSetToRecord(Buffer: TRecordBuffer); overload; override;
    procedure InternalGotoBookmark(Bookmark: TBookmark); overload; override;
    procedure InternalGotoBookmark(ABookmark: Pointer); overload; override;
    function AllocRecordBuffer: TRecordBuffer; override;
    procedure FreeRecordBuffer(var Buffer: TRecordBuffer); override;
    function GetRecordSize: Word; override;
    procedure GetBookmarkData(Buffer: TRecBuf; Data: TBookmark); overload; override;
    procedure GetBookmarkData(Buffer: TRecordBuffer; Data: TBookmark); overload; override;
    procedure GetBookmarkData(Buffer: TRecordBuffer; Data: Pointer); overload; override;
    procedure SetBookmarkData(Buffer: TRecBuf; Data: TBookmark); overload; override;
    procedure SetBookmarkData(Buffer: TRecordBuffer; Data: TBookmark); overload; override;
    procedure SetBookmarkData(Buffer: TRecordBuffer; Data: Pointer); overload; override;
    function GetBookmarkFlag(Buffer: TRecBuf): TBookmarkFlag; overload; override;
    function GetBookmarkFlag(Buffer: TRecordBuffer): TBookmarkFlag; overload; override;
    procedure SetBookmarkFlag(Buffer: TRecBuf; Value: TBookmarkFlag); overload; override;
    procedure SetBookmarkFlag(Buffer: TRecordBuffer; Value: TBookmarkFlag); overload; override;
    {$ENDIF}
    procedure InternalFirst; override;
    procedure InternalLast; override;
    function GetBookmark: TBookmark; override;
    function BookmarkValid(ABookmark: TBookmark): Boolean; override;
    function CompareBookmarks(Bookmark1, Bookmark2: TBookmark): Integer; override;
    function GetCanModify: Boolean; override;
    procedure InternalInsert; override;
    procedure InternalEdit; override;
    procedure InternalPost; override;
    procedure InternalDelete; override;
    procedure InternalCancel; override;
    {$IFDEF FPC}
    procedure SetFieldData(Field: TField; Buffer: Pointer); overload; override;
    procedure SetFieldData(Field: TField; Buffer: Pointer;
      NativeFormat: Boolean); overload; override;
    {$ELSE}
    procedure SetFieldData(Field: TField; Buffer: TValueBuffer); overload; override;
    procedure SetFieldData(Field: TField; Buffer: TValueBuffer;
      NativeFormat: Boolean); overload; override;
    {$ENDIF}
  published
    { TDataSet keeps Active public, so a form cannot store it and the IDE forgets
      which tables were open. Re-publishing the inherited property (the read and
      write pair are the ones the class already implements) is what every VCL
      dataset does, and it is what makes the design-time path real: a DFM that
      says Active = True now reaches TDataSet.Loaded, opens the table in the IDE,
      and reports why when it cannot. }
    property Active;
    { The directory and the table name are TPascalString / RawByteString inside,
      which the object inspector cannot show, so they are published here in the
      RTL's own string type. Both spellings write the same field, and both still
      refuse to move while the dataset is open. }
    property Database_Path: string read Get_Database_Path write Set_Database_Path;
    property Table: string read Get_Table write Set_Table;
    { Writes are refused while this is True, and the RTL reports it as "dataset is
      read only" before any row is touched. }
    property ReadOnly: Boolean read FRead_Only write Set_Read_Only;
    { Rows fetched per window behind the cursor. 64 covers two screens of a
      typical grid. }
    property Page_Rows: Integer read FPage_Rows_Wanted write Set_Page_Rows;
    { Upper bound in bytes for one window, 4 MB by default. Prevents a table with
      large blobs from fetching 64 of them at once; zero disables the bound. }
    property Page_Bytes: Integer read FPage_Bytes_Wanted write Set_Page_Bytes;
    { Borrow the table from a per-process connection instead of opening one here.
      Set it before Active; the dataset then never closes the table, every dataset
      over the same connection shares one open scan, and writes are refused because
      the shared table is read only. Nil (the default) keeps the old behaviour. }
    property Connection: TZDB2Connection read FConn write Set_Connection;
    { Which side of the wire the rows come from. dmLocal opens the account
      directory in this process; dmRemote talks to a running server over
      LingoFuse+JSON and needs Endpoint, Remote_User and Remote_Password. A program
      that only links the dataset has no transport: choosing dmRemote there
      reports "the transport unit is not linked" instead of failing to load. }
    property Mode: TZDB2DataSetMode read FMode write Set_Mode default dmLocal;
    { LingoFuse address of the server in remote mode: 'ipc:zdb2' for a server on
      this machine, 'tcp://host:port' for one on the network. }
    property Endpoint: string read FEndpoint write Set_Endpoint;
    property Remote_User: string read FRemote_User write FRemote_User;
    property Remote_Password: string read FRemote_Password write FRemote_Password;
    { Row count the server reported at the last read, for a grid's scrollbar. }
    property Remote_Row_Count: Integer read FRemote_Total;
    { The last Open step that started, so a failure can name it. }
    property Open_Stage: string read FOpen_Stage;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Convenience: point at a table and open it. }
    procedure Open_Table(const Dir_: U_String; const Table_Name_: RawByteString);
    { Memo and blob columns are read and written through a stream, in both RTLs:
      TBlobField.GetBlobSize, GetIsNull, AsString, LoadFromStream and every DB
      aware editor go through this method and none of them look at a record
      buffer. Returning nil from the base class is what makes a memo column
      unusable there, so this is the whole implementation of the column kind. }
    function CreateBlobStream(Field: TField; Mode: TBlobStreamMode): TStream; override;
    property Database_Dir: U_String read FDir write Set_Database_Dir;
    property Table_Name: RawByteString read FTable_Name write Set_Table_Name;
    { A statement group with a real undo: every Post and Delete inside it is applied
      at once, so reads see it, and Rollback_Trans replays the inverse writes. The
      guarantees and the gaps are the transaction unit's: no crash atomicity, no
      isolation from other handles, no nesting. }
    function Begin_Trans(out Err: string): Boolean;
    function Commit_Trans(out Err: string): Boolean;
    function Rollback_Trans(out Err: string): Boolean;
    property In_Trans: Boolean read FTrans_Active;
    { Bulk insert, the import path: rows are queued in the table layer and one
      End_Bulk_Insert publishes the whole queue. They are *not* visible - not in the
      cursor, not in RecordCount - until then, so this is for filling a table from a
      file or another source, not for editing through a grid. Refused while a
      transaction is active: the journal records row ids, and a queued row has none
      until it is published. }
    function Begin_Bulk_Insert(out Err: string): Boolean;
    function Bulk_Insert(const Values: TZDB2ValueArray; out Err: string): Boolean;
    function End_Bulk_Insert(out Inserted: Integer; out Err: string): Boolean;
    property In_Bulk_Insert: Boolean read FBulk_Active;
    { Live row count, independent of the cursor. }
    function Live_Row_Count: Integer;
    { Row version at a cursor position, or 0 when the position is outside the
      window that is currently fetched. Published because a caller that wants
      optimistic concurrency can compare it before an update; Post itself passes
      "no expectation" in both modes, so this never surprises an existing program. }
    function Version_At(Index: Integer): Integer;
    property Page_Loads: Integer read FPage_Loads;
    property Page_Hits: Integer read FPage_Hits;
    procedure Reset_Page_Stats;
  end;

  { The stream a memo or blob column hands out. Reading loads a copy of the bytes;
    writing collects them and gives them back to the pending row when the stream is
    released, which is the moment both RTLs treat the value as part of the record.
    That is why no length prefixed buffer is needed anywhere in this layer. }
  TZDB2BlobStream = class(TMemoryStream)
  private
    FDataSet: TZDB2DataSet;
    FIndex: Integer;
    FMode: TBlobStreamMode;
  public
    constructor Create(DataSet_: TZDB2DataSet; Index_: Integer;
      const Seed: TBytes; Mode_: TBlobStreamMode);
    destructor Destroy; override;
  end;

implementation

{ Delphi has no integer Min outside the Math unit, and this unit will not pull in a
  numeric library for a size clamp. }
function Int_Min(A, B: Integer): Integer;
begin
  if A < B then
      Result := A
  else
      Result := B;
end;

{ --------------------------------------------------------------- TZDB2DataSet }

{ Defined further down, next to the other text/bytes translations; declared here
  because the published spellings of the directory and table name use them. }
function Text_From_Bytes(const Bytes: RawByteString): string; forward;
function Bytes_From_Text(const Text_: string): RawByteString; forward;

{ ftString buffers are code-page bytes in Delphi: the RTL declares an ftString
  field as an AnsiString buffer and hands it to the grid as such, so writing
  UTF-8 into it shows mojibake (and cuts a multi-byte character when the buffer is
  shorter than the encoded value). Storage is UTF-8; these two functions are the
  one place where the boundary is crossed. FPC already keeps ftString in the
  compiler string's code page, so the boundary is a no-op there. }
function Buffer_To_Text(const Bytes: RawByteString): string; forward;
function Text_To_Buffer(const Text_: string): RawByteString; forward;

constructor TZDB2DataSet.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FDir := '';
  FTable_Name := '';
  FRead_Only := False;
  FTrans := nil;
  FTrans_Active := False;
  FBulk_Active := False;
  FCatalog := nil;
  FTable := nil;
  FConn := nil;
  FTable_Borrowed := False;
  FMode := dmLocal;
  FRemote := nil;
  FRemote_Open := False;
  FEndpoint := '';
  FRemote_User := '';
  FRemote_Password := '';
  FRemote_Total := 0;
  SetLength(FPage_IDs, 0);
  SetLength(FPage_Versions, 0);
  SetLength(FIDs, 0);
  FActive_Index := -1;
  FCache_Index := -1;
  SetLength(FCache_Values, 0);
  FPage_Start := -1;
  SetLength(FPage_Rows, 0);
  SetLength(FPage_Ok, 0);
  FPage_Rows_Wanted := 64;
  FPage_Bytes_Wanted := 4 * 1024 * 1024;
  FPage_Loads := 0;
  FPage_Hits := 0;
  { A bookmark is the cursor position: the RowID list is the only order the
    dataset has, and it is stable for as long as the dataset is open. }
  BookmarkSize := SizeOf(TZDB2Bookmark);
end;

destructor TZDB2DataSet.Destroy;
begin
  Active := False;
  { Created lazily by Begin_Trans and kept for reuse; after Close it holds neither a
    table nor a catalog, so freeing it is just dropping an empty context. }
  if FTrans <> nil then
    begin
      DisposeObject(FTrans);
      FTrans := nil;
    end;
  { The remote provider owns a session, not a file: it is freed with the dataset,
    and the process wide transport it borrowed stays up for the next dataset. }
  if FRemote <> nil then
    begin
      DisposeObject(FRemote);
      FRemote := nil;
    end;
  inherited Destroy;
end;

procedure TZDB2DataSet.Set_Database_Dir(const Value: U_String);
begin
  if Active then
      raise Exception.Create('close the dataset before changing its directory');
  FDir := Value;
end;

procedure TZDB2DataSet.Set_Table_Name(const Value: RawByteString);
begin
  if Active then
      raise Exception.Create('close the dataset before changing its table');
  FTable_Name := Value;
end;

function TZDB2DataSet.Get_Database_Path: string;
begin
  Result := FDir.Text;
end;

procedure TZDB2DataSet.Set_Database_Path(const Value: string);
var
  S: U_String;
begin
  S.Text := Value;
  Set_Database_Dir(S);
end;

function TZDB2DataSet.Get_Table: string;
begin
  Result := Text_From_Bytes(FTable_Name);
end;

procedure TZDB2DataSet.Set_Table(const Value: string);
begin
  Set_Table_Name(Bytes_From_Text(Value));
end;

procedure TZDB2DataSet.Open_Table(const Dir_: U_String; const Table_Name_: RawByteString);
begin
  Database_Dir := Dir_;
  Table_Name := Table_Name_;
  Active := True;
end;

procedure TZDB2DataSet.Set_Read_Only(const Value: Boolean);
begin
  if FRead_Only = Value then
      exit;
  { A half edited row would be a lie either way, and silently cancelling it would
    throw away what the user typed. Refuse the switch and say why. }
  if State in [dsEdit, dsInsert] then
      DatabaseError('post or cancel the row before changing ReadOnly', Self);
  FRead_Only := Value;
  { CanModify is asked of the dataset on every Edit/Insert/Delete, so the flag is
    the whole implementation; nothing is cached to invalidate here. }
end;

procedure TZDB2DataSet.Set_Connection(const Value: TZDB2Connection);
begin
  if FConn = Value then
      exit;
  if IsCursorOpen then
      DatabaseError('close the dataset before attaching a connection', Self);
  if Value <> nil then
    begin
      if not Value.Opened then
          DatabaseError('the connection is not open', Self);
      if not Value.Read_Only then
          DatabaseError('a connection is a reader cache and must be read only', Self);
      { A borrowed table is read only by construction; the dataset reports that up
        front so a grid never offers an edit that the engine would refuse. }
      FRead_Only := True;
    end;
  FConn := Value;
end;

function TZDB2DataSet.Begin_Trans(out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if FMode = dmRemote then
    begin
      { A local journal over the wire would be a long transaction, which the server
        does not offer and the engine cannot promise. The two supported shapes are
        one atomic batch (tx.run) or a compensated task (task.begin/commit); naming
        them here is more useful than a generic refusal. }
      Err := 'remote mode has no multi-post transaction: send one batch with ' +
        'tx.run, or open a task.begin/task.commit for compensation';
      exit;
    end;
  if FTrans_Active then
    begin
      Err := 'a transaction is already active on this dataset';
      exit;
    end;
  if not IsCursorOpen then
    begin
      Err := 'the table is not open';
      exit;
    end;
  if FBulk_Active then
    begin
      Err := 'a transaction cannot start inside a bulk insert';
      exit;
    end;
  if FTable_Borrowed then
    begin
      { The connection shares one table object between datasets, and a transaction
        is per table object: two datasets on the same journal would roll back each
        other. A transaction needs a dataset with its own exclusive table. }
      Err := 'a dataset that borrows its table from a connection cannot run a transaction';
      exit;
    end;
  if FRead_Only then
    begin
      Err := 'the dataset is read only';
      exit;
    end;
  if FTrans = nil then
      FTrans := TZDB2Trans.Create(FDir);
  { Lend our catalog and our table: the engine supports one handle per file, and a
    transaction that opened its own copy would write the same file through a second
    handle, which is precisely how rows get lost. }
  if not FTrans.Opened then
    if not FTrans.Attach_Catalog(FCatalog, Err) then
        exit;
  if not FTrans.Attach_Table(FTable_Name, FTable, Err) then
      exit;
  if not FTrans.Begin_Trans(Err) then
      exit;
  FTrans_Active := True;
  Result := True;
end;

function TZDB2DataSet.Commit_Trans(out Err: string): Boolean;
var
  seek: Int64;
begin
  Result := False;
  Err := '';
  if not FTrans_Active then
    begin
      Err := 'commit without an active transaction on this dataset';
      exit;
    end;
  if not FTrans.Commit(Err) then
      exit;
  FTrans_Active := False;
  { Committed writes went through the same table object the cursor reads, so the id
    list is already current; refreshing anyway costs one scan and removes any doubt
    about where the cursor stands after a batch of posts. }
  seek := 0;
  if (FActive_Index >= 0) and (FActive_Index < Length(FIDs)) then
      seek := FIDs[FActive_Index];
  Refresh_IDs(seek);
  Result := True;
end;

function TZDB2DataSet.Rollback_Trans(out Err: string): Boolean;
var
  seek: Int64;
begin
  Result := False;
  Err := '';
  if not FTrans_Active then
    begin
      Err := 'rollback without an active transaction on this dataset';
      exit;
    end;
  { The journal is discarded either way: leaving it in place would undo these steps
    a second time on the next rollback. A failure is reported, not hidden, and the
    caller has already lost the writes it asked to drop. }
  if not FTrans.Rollback(Err) then
    begin
      FTrans_Active := False;
      Refresh_IDs(0);
      exit;
    end;
  FTrans_Active := False;
  seek := 0;
  if (FActive_Index >= 0) and (FActive_Index < Length(FIDs)) then
      seek := FIDs[FActive_Index];
  Refresh_IDs(seek);
  Result := True;
end;

function TZDB2DataSet.Begin_Bulk_Insert(out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if FMode = dmRemote then
    begin
      { The queue is a table-layer feature driven through one open scan; there is no
        wire method for it, and pretending otherwise would post row by row through
        the cursor without telling the caller. }
      Err := 'bulk insert is a local import path; remote mode has no batch insert ' +
        'method yet';
      exit;
    end;
  if FBulk_Active then
    begin
      Err := 'a bulk insert is already open on this dataset';
      exit;
    end;
  if FTrans_Active then
    begin
      { The journal names a row by the id the table gave it; a queued row has no id
        yet, so an undo step for it does not exist. Refuse rather than write rows a
        rollback would have to guess at. }
      Err := 'a bulk insert cannot start inside a transaction';
      exit;
    end;
  if not IsCursorOpen then
    begin
      Err := 'the table is not open';
      exit;
    end;
  if FRead_Only then
    begin
      Err := 'the dataset is read only';
      exit;
    end;
  if (State = dsEdit) or (State = dsInsert) then
    begin
      Err := 'post or cancel the open row before starting a bulk insert';
      exit;
    end;
  FTable.Begin_Batch;
  FBulk_Active := True;
  Result := True;
end;

function TZDB2DataSet.Bulk_Insert(const Values: TZDB2ValueArray;
  out Err: string): Boolean;
begin
  Err := '';
  if not FBulk_Active then
    begin
      Err := 'no bulk insert is open on this dataset';
      Result := False;
      exit;
    end;
  Result := FTable.Insert_Pending(Values, Err);
end;

function TZDB2DataSet.End_Bulk_Insert(out Inserted: Integer; out Err: string): Boolean;
begin
  Result := False;
  Inserted := 0;
  Err := '';
  if not FBulk_Active then
    begin
      Err := 'no bulk insert is open on this dataset';
      exit;
    end;
  { Clear the flag first: End_Batch either publishes the queue or reports why, and in
    both cases the next call has to start from a clean state instead of aiming at a
    batch the table layer no longer holds. }
  FBulk_Active := False;
  if not FTable.End_Batch(Inserted, Err) then
      exit;
  Refresh_IDs(0);
  Result := True;
end;

function TZDB2DataSet.ID_At(Index: Integer): Int64;
begin
  if FMode = dmRemote then
    begin
      { Remote mode has no full id list: the window carries the ids it fetched, and
        a position outside it has no identity until it is read. }
      if (Index >= FPage_Start) and (Index - FPage_Start < Length(FPage_IDs)) then
          Result := FPage_IDs[Index - FPage_Start]
      else
          Result := 0;
      exit;
    end;
  if (Index < 0) or (Index >= Length(FIDs)) then
      Result := 0
  else
      Result := FIDs[Index];
end;

procedure TZDB2DataSet.Set_Mode(const Value: TZDB2DataSetMode);
begin
  if FMode = Value then
      exit;
  { Switching the source under an open cursor would mix two row sets; the only
    honest reaction is to refuse until the dataset is closed. }
  if Active then
      DatabaseError('close the dataset before changing Mode', Self);
  FMode := Value;
  Reset_Row_Cache;
end;

procedure TZDB2DataSet.Set_Endpoint(const Value: string);
begin
  if FEndpoint = Value then
      exit;
  if Active then
      DatabaseError('close the dataset before changing Endpoint', Self);
  FEndpoint := Value;
  { A different endpoint means a different session; the old provider would keep a
    token that belongs to the other server. }
  if FRemote <> nil then
    begin
      DisposeObject(FRemote);
      FRemote := nil;
    end;
end;

function TZDB2DataSet.Open_Remote(out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if FTable_Name = '' then
    begin
      Err := 'no table name was set on the dataset';
      exit;
    end;
  if FEndpoint = '' then
    begin
      Err := 'remote mode needs an endpoint such as ipc:zdb2';
      exit;
    end;
  if not Assigned(ZDB2RemoteProvider_Create) then
    begin
      Err := 'remote mode needs the transport unit (Z.ZDB2.Server.Client) ' +
        'linked into the program';
      exit;
    end;
  if FRemote = nil then
      FRemote := ZDB2RemoteProvider_Create();
  if not FRemote.Connect(FEndpoint, FRemote_User, FRemote_Password, Err) then
      exit;
  if not FRemote.Schema_Of(string(FTable_Name), FRemote_Info, Err) then
      exit;
  FRemote_Total := 0;
  FRemote.Count_Of(string(FTable_Name), FRemote_Total, Err);
  FRemote_Open := True;
  FActive_Index := 0;
  Reset_Row_Cache;
  Result := True;
end;

procedure TZDB2DataSet.Remote_Refresh(Seek_RowID: Int64);
var
  err: string;
  total: Integer;
begin
  { The window is dropped rather than patched: after a write, which rows are still
    in it depends on the server's own ordering, and a patched window would show a
    row that no longer exists. }
  Reset_Row_Cache;
  total := FRemote_Total;
  if FRemote.Count_Of(string(FTable_Name), total, err) then
      FRemote_Total := total;
  if FRemote_Total = 0 then
    begin
      FActive_Index := -1;
      exit;
    end;
  if Seek_RowID <> 0 then
    begin
      { A freshly inserted row: the server orders rows by rowid ascending and hands
        out increasing ids, so the new row is the last one. Nothing else can be
        assumed without a search the wire does not offer. }
      FActive_Index := FRemote_Total - 1;
      exit;
    end;
  { An update or delete left the position where it was; only the end has to be
    clamped, because the row under the cursor may have just disappeared. }
  if FActive_Index > FRemote_Total - 1 then
      FActive_Index := FRemote_Total - 1;
  if FActive_Index < 0 then
      FActive_Index := 0;
end;

function TZDB2DataSet.Remote_Load_Page(Index: Integer;
  out Error_Text: string): Boolean;
var
  base, count: Integer;
  rows: TZDB2RemoteRowArray;
  total, i: Integer;
begin
  Result := False;
  Error_Text := '';
  if not FRemote_Open then
    begin
      Error_Text := 'the remote table is not open';
      exit;
    end;
  if Index < 0 then
      exit;
  base := (Index div FPage_Rows_Wanted) * FPage_Rows_Wanted;
  count := FPage_Rows_Wanted;
  if base + count > FRemote_Total then
      count := FRemote_Total - base;
  if count <= 0 then
      exit;
  if not FRemote.Select_Page(string(FTable_Name), base, count, rows, total,
    Error_Text) then
      exit;
  { The count moved between the last Count_Of and this page: the server's total is
    the newer truth, and a grid that keeps the stale one draws a scrollbar the data
    cannot fill. }
  FRemote_Total := total;
  FPage_Start := base;
  SetLength(FPage_Rows, Length(rows));
  SetLength(FPage_Ok, Length(rows));
  SetLength(FPage_IDs, Length(rows));
  SetLength(FPage_Versions, Length(rows));
  for i := 0 to Length(rows) - 1 do
    begin
      FPage_Rows[i] := rows[i].Values;
      FPage_Ok[i] := True;
      FPage_IDs[i] := rows[i].RowID;
      FPage_Versions[i] := rows[i].Version;
    end;
  Inc(FPage_Loads);
  Result := True;
end;

function TZDB2DataSet.Remote_Values_At(Index: Integer;
  out Values: TZDB2ValueArray; out Error_Text: string): Boolean;
var
  off: Integer;
begin
  Result := False;
  SetLength(Values, 0);
  Error_Text := '';
  if Index = FCache_Index then
    begin
      Values := FCache_Values;
      Inc(FPage_Hits);
      exit(True);
    end;
  off := Index - FPage_Start;
  if (off >= 0) and (off < Length(FPage_Rows)) and FPage_Ok[off] then
    begin
      Values := FPage_Rows[off];
      FCache_Index := Index;
      FCache_Values := Values;
      Inc(FPage_Hits);
      exit(True);
    end;
  if (Index >= 0) and (Index < FRemote_Total) then
      if Remote_Load_Page(Index, Error_Text) then
        begin
          off := Index - FPage_Start;
          if (off >= 0) and (off < Length(FPage_Rows)) and FPage_Ok[off] then
            begin
              Values := FPage_Rows[off];
              FCache_Index := Index;
              FCache_Values := Values;
              Inc(FPage_Hits);
              exit(True);
            end;
        end;
  if Error_Text = '' then
      Error_Text := Format('cursor position %d is outside the row list', [Index]);
end;

{ Reads the values of the row at a cursor position. Three levels, cheapest first:
  the one row cache (a grid asks for every column of the same row in a burst), the
  page window (the next row is already here), and a Read_Many of a whole window.

  The array handed back may be a cache or window entry itself, because the caller
  is expected to read it and let it go. A caller that intends to keep and modify the
  values - the pending row of an edit does exactly that - must Copy it first, or it
  will be editing the cache in place and a cancelled edit will still be visible. }
function TZDB2DataSet.Values_At(Index: Integer; out Values: TZDB2ValueArray;
  out Error_Text: string): Boolean;
var
  id: Int64;
  off: Integer;
begin
  Result := False;
  SetLength(Values, 0);
  Error_Text := '';
  if FMode = dmRemote then
      exit(Remote_Values_At(Index, Values, Error_Text));
  if (FTable = nil) or (not FTable.Opened) then
    begin
      Error_Text := 'the table is not open';
      exit;
    end;
  if Index = FCache_Index then
    begin
      Values := FCache_Values;
      Inc(FPage_Hits);
      Result := True;
      exit;
    end;
  off := Index - FPage_Start;
  if (off >= 0) and (off < Length(FPage_Rows)) and (off < Length(FPage_Ok)) and FPage_Ok[off] then
    begin
      Values := FPage_Rows[off];
      FCache_Index := Index;
      FCache_Values := Values;
      Inc(FPage_Hits);
      Result := True;
      exit;
    end;
  if (Index >= 0) and (Index < Length(FIDs)) then
    begin
      { The window is whole pages so that a scroll back and forth over one screen
        never straddles two of them. }
      if Load_Page(Index, Error_Text) then
        begin
          off := Index - FPage_Start;
          if (off >= 0) and (off < Length(FPage_Rows)) and FPage_Ok[off] then
            begin
              Values := FPage_Rows[off];
              FCache_Index := Index;
              FCache_Values := Values;
              Inc(FPage_Hits);
              Result := True;
              exit;
            end;
        end;
      { The window refused this row (deleted between the id list and the read, or a
        decode failure): fall back to one targeted read so the error text stays the
        specific one. }
      Error_Text := '';
    end;
  id := ID_At(Index);
  if id = 0 then
    begin
      Error_Text := Format('cursor position %d is outside the row list', [Index]);
      exit;
    end;
  if not FTable.Read(id, Values, Error_Text) then
      exit;
  FCache_Index := Index;
  FCache_Values := Values;
  Result := True;
end;

{ Drops both levels. Called by every write path and by close, so a stale window can
  never answer after a Post, a Delete or a refresh of the id list. }
procedure TZDB2DataSet.Reset_Row_Cache;
begin
  FCache_Index := -1;
  SetLength(FCache_Values, 0);
  FPage_Start := -1;
  SetLength(FPage_Rows, 0);
  SetLength(FPage_Ok, 0);
  SetLength(FPage_IDs, 0);
  SetLength(FPage_Versions, 0);
end;

procedure TZDB2DataSet.Set_Page_Rows(Value: Integer);
begin
  if Value < 1 then
      Value := 1;
  if Value > 4096 then
      Value := 4096;
  if Value = FPage_Rows_Wanted then
      exit;
  FPage_Rows_Wanted := Value;
  Reset_Row_Cache;
end;

{ The row window is bounded by bytes as well as by rows. A table whose payloads
  are a few hundred bytes costs 64 rows * 300 B = 19 KB per window, which is
  nothing; the same table with 1 MB blobs would cost 64 MB per window and turn a
  scroll into a memory spike. Zero means "rows only", which is what the earlier
  behaviour was. }
procedure TZDB2DataSet.Set_Page_Bytes(Value: Integer);
begin
  if Value < 0 then
      Value := 0;
  if Value = FPage_Bytes_Wanted then
      exit;
  FPage_Bytes_Wanted := Value;
  Reset_Row_Cache;
end;

procedure TZDB2DataSet.Reset_Page_Stats;
begin
  FPage_Loads := 0;
  FPage_Hits := 0;
end;

{ One Read_Many for the whole window. A row that the table refuses stays marked
  invalid in the window instead of failing the page: one row that vanished between
  the id list and the read must not blank a whole screen. }
function TZDB2DataSet.Load_Page(Index: Integer; out Error_Text: string): Boolean;
var
  n, base, count, i, budget, fit, one: Integer;
  ids: TZDB2RowIDArray;
  rows: TZDB2RowValuesArray;
  oks: TZDB2BoolArray;
  r: TZDB2Row;
begin
  Result := False;
  Error_Text := '';
  if FMode = dmRemote then
      exit(Remote_Load_Page(Index, Error_Text));
  n := Length(FIDs);
  if (FTable = nil) or (Index < 0) or (Index >= n) then
      exit;
  base := (Index div FPage_Rows_Wanted) * FPage_Rows_Wanted;
  count := FPage_Rows_Wanted;
  if base + count > n then
      count := n - base;
  { Byte bound. The requested row must stay inside the window, or a scroll would
    miss the row it just asked for and every access would fall back to a single
    read. Header payload sizes are already in memory from the open scan, so this
    costs one hash lookup per candidate row and no IO. }
  if FPage_Bytes_Wanted > 0 then
    begin
      budget := 0;
      fit := 0;
      for i := 0 to count - 1 do
        begin
          one := 0;
          r := FTable.Find_Row(FIDs[base + i]);
          if r <> nil then
              one := r.Header.PayloadSize + ZDB2RowHeaderSize;
          if (fit > (Index - base)) and (budget + one > FPage_Bytes_Wanted) then
              break;
          Inc(budget, one);
          Inc(fit);
        end;
      if fit < count then
          count := fit;
    end;
  SetLength(ids, count);
  for i := 0 to count - 1 do
      ids[i] := FIDs[base + i];
  { Read_Many answers with the same length arrays; rows the table refused come back
    with an empty value array and a False flag. }
  if FTable.Read_Many(ids, rows, oks) <> count then
    begin
      Error_Text := 'page read returned a short answer';
      exit;
    end;
  FPage_Start := base;
  FPage_Rows := rows;
  FPage_Ok := oks;
  SetLength(FPage_Rows, count);
  SetLength(FPage_Ok, count);
  Inc(FPage_Loads);
  Result := True;
end;

function TZDB2DataSet.Map_Field_Type(const Field: TZDB2FieldDef;
  out Field_Type: TFieldType; out Size: Integer): Boolean;
begin
  Result := True;
  Size := 0;
  case Field.Kind of
    fkBool:
        Field_Type := ftBoolean;
    fkInt8, fkInt16:
        Field_Type := ftSmallint;
    fkInt32:
        Field_Type := ftInteger;
    fkInt64:
        Field_Type := ftLargeint;
    fkSingle:
        { FPC's TFieldType has no ftSingle, so a single precision column is carried
          as a float. Widening a 4 byte value into a double is exact, so nothing is
          lost on the way to the control. }
        Field_Type := ftFloat;
    fkDouble:
        Field_Type := ftFloat;
    fkCurrency:
        Field_Type := ftCurrency;
    fkDateTime:
        Field_Type := ftDateTime;
    fkDate:
        Field_Type := ftDate;
    fkTime:
        Field_Type := ftTime;
    fkGuid:
      begin
        { A GUID column is canonical text in ZDB2, but a TGuidField buffer is a 16
          byte binary TGUID, and the text to TGUID conversion is not in both RTLs
          (Delphi has StringToGUID, FPC does not). Presenting the canonical text as
          a fixed string keeps the value exact and never writes past the field
          buffer, and 38 bytes is exactly the braced form. }
        Field_Type := ftString;
        Size := 38;
      end;
    fkString:
      begin
        { A bounded string is a fixed char field, because that is what the storage
          layout already is: the value is stored, not padded. An unbounded one is a
          memo, and a memo is a stream, never a char buffer. }
        if Field.Size <= 0 then
          begin
            Field_Type := ftMemo;
            Size := 0;
            exit;
          end;
        Field_Type := ftString;
        Size := Field.Size;
      end;
    fkBytes, fkBlob:
      begin
        { Bytes are not text, so they get the blob kind and are read and written
          through CreateBlobStream: a blob field buffer only holds a pointer. }
        Field_Type := ftBlob;
        Size := 0;
      end;
  else
      { A column kind added to the storage layer and not handled here lands in this
        branch on purpose: InternalInitFieldDefs turns it into a named refusal. }
      Result := False;
  end;
end;

procedure TZDB2DataSet.Warm_Up_Text_Compare;
begin
  { Measured facts, FPC 3.2.2 on Windows x64, one process, inside FormCreate:
      DefaultSystemCodePage = 65001        (the widget set switches it to UTF-8)
      AnsiCompareText('t_1', 't_2')  -> EOSError "System error, (OS Code 6): invalid handle"
      AnsiCompareText('t_1', 't_2')  -> -1 (the second call is normal)
    A console program built from the same units never sees it: there the default code
    page stays on the ANSI code page.

    The RTL compares field and collection names with AnsiCompareText while it builds
    TFieldDefs, so without this guard every GUI host dies on the first FieldDefs.Add
    and reports "invalid handle", which names the Win32 API and never the caller.

    One shot, and the exception is swallowed on purpose: the call carries no state
    worth keeping, the state the RTL sets up while failing does persist, and every
    later comparison in the process works. Note that this is an RTL/widget-set
    interaction, not an engine defect; it is recorded in the README pitfall table
    so that nobody re-diagnoses it as a storage failure. }
  if FText_Warmed then
      exit;
  FText_Warmed := True;
  try
    if AnsiCompareText('zdb2', 'zdb3') = 0 then
        ;
  except
  end;
end;

procedure TZDB2DataSet.InternalInitFieldDefs;
var
  i: Integer;
  ft: TFieldType;
  sz: Integer;
  fields: TZDB2FieldDefArray;
  name: string;
begin
  FOpen_Stage := 'fields.clear';
  Warm_Up_Text_Compare;
  FieldDefs.Clear;
  if FMode = dmRemote then
    begin
      { The remote schema arrives with the open; its fields are the same records
        the local path reads from the catalog, so one presenter serves both. }
      if not FRemote_Open then
          exit;
      fields := FRemote_Info.Fields;
      name := string(FRemote_Info.Name);
    end
  else
    begin
      if FTable = nil then
          exit;
      fields := FTable.Info.Fields;
      name := string(FTable.Info.Name);
    end;
  for i := 0 to Length(fields) - 1 do
    begin
      { The stage names the column: a failure inside FieldDefs.Add reports an OS
        error with no clue which column caused it. }
      FOpen_Stage := 'fields.add ' + IntToStr(i);
      if not Map_Field_Type(fields[i], ft, sz) then
          DatabaseError(Format('column "%s" of table "%s" has a kind this dataset ' +
          'cannot present as a field', [string(fields[i].Name), name]), Self);
      { FieldDefs.Add exists with the same shape in both RTLs, while the
        TFieldDef constructor gained extra parameters in FPC. }
      FieldDefs.Add(string(fields[i].Name), ft, sz,
        ffRequired in fields[i].Flags);
    end;
  FOpen_Stage := 'fields.done';
end;

procedure TZDB2DataSet.InternalHandleException;
var
  E: Exception;
begin
  { Answer the RTL the way the VCL datasets do: hand the live exception to the
    application's handler when the host installed one. Forms points that at
    Application.HandleException, so the IDE shows the real message; anything else
    that wants a different presentation can install its own.

    With nobody listening, put the same exception back on its way instead of
    swallowing it. Two details there are not free, and both were measured rather
    than guessed. A bare "raise" cannot be written here: the compiler only allows
    it lexically inside an except block, and this is a separate body. And
    re-raising the object ExceptObject points at without taking a reference loses
    its message and double frees it when the outer handler ends, so the object is
    taken through AcquireExceptionObject, which is the RTL's own way of moving an
    exception out of the handler that caught it. }
  if Assigned(ApplicationHandleException) then
      ApplicationHandleException(Self)
  else
    begin
      E := Exception(AcquireExceptionObject);
      if Assigned(E) then
          raise E;
      raise EDatabaseError.Create('the dataset could not be opened and no ' +
        'application handler was installed');
    end;
end;

procedure TZDB2DataSet.InternalOpen;
var
  info: TZDB2TableInfo;
  err: string;
begin
  if Length(FTable_Name) = 0 then
      DatabaseError('no table name was set on the dataset', Self);

  Warm_Up_Text_Compare;

  if FMode = dmRemote then
    begin
      { No directory, no catalog, no engine handle: in remote mode the server owns
        all of that, and the dataset only holds a schema and a window of rows. }
      if not Open_Remote(err) then
        begin
          DatabaseError(err, Self);
          exit;
        end;
      InternalInitFieldDefs;
      if DefaultFields then
          CreateFields;
      BindFields(True);
      exit;
    end;

  if FDir = '' then
      DatabaseError('no database directory was set on the dataset', Self);

  if FConn <> nil then
    begin
      { A borrowed table: the connection already resolved the schema and paid for
        the open scan. }
      FOpen_Stage := 'connection.acquire';
      if not FConn.Acquire_Table(FTable_Name, FTable, info, err) then
        begin
          DatabaseError(err, Self);
          exit;
        end;
      FTable_Borrowed := True;
    end
  else
    begin
      FOpen_Stage := 'catalog.create';
      FCatalog := TZDB2Catalog.Create(FDir);
      FOpen_Stage := 'catalog.open';
      if not FCatalog.Open(err, FRead_Only) then
        begin
          DatabaseError('cannot open the catalog: ' + err, Self);
          exit;
        end;
      FOpen_Stage := 'catalog.find';
      if not FCatalog.Find(FTable_Name, info, err) then
        begin
          DatabaseError('cannot find table "' + string(FTable_Name) + '": ' + err, Self);
          exit;
        end;
      FOpen_Stage := 'table.create';
      FTable := TZDB2Table.Create(FDir, info);
      FOpen_Stage := 'table.open';
      if not FTable.Open(err, FRead_Only) then
        begin
          DatabaseError('cannot open table "' + string(FTable_Name) + '": ' + err, Self);
          exit;
        end;
    end;  { The cursor walks the live row ids only, sorted ascending by the table layer,
    so RecNo and bookmark are positions in a deterministic list. }
  FOpen_Stage := 'table.get_ids';
  FTable.Get_IDs(FIDs, False);
  FActive_Index := 0;
  Reset_Row_Cache;
  FOpen_Stage := 'fields';
  InternalInitFieldDefs;
  if DefaultFields then
      CreateFields;
  FOpen_Stage := 'bind';
  BindFields(True);
  FOpen_Stage := 'open';

end;

procedure TZDB2DataSet.InternalClose;
var
  ignored_n: Integer;
  ignored_err: string;
begin
  if FMode = dmRemote then
    begin
      { The provider and its session outlive the cursor on purpose: the transport is
        per process and a reopen should not pay for a new login. Only the window and
        the schema view belong to this open. }
      FRemote_Open := False;
      FRemote_Total := 0;
      SetLength(FIDs, 0);
      FActive_Index := -1;
      Reset_Row_Cache;
      exit;
    end;
  { A close while a transaction is open has to unwind it first: the table object the
    journal points at is about to be freed, and an undo step that runs against a
    freed engine is worse than a lost write. Rollback is the safe direction because
    the caller never committed. Close also drops the borrowed table and catalog
    references, which have to go before those objects are freed below. }
  if FTrans <> nil then
    begin
      FTrans.Close;
      FTrans_Active := False;
    end;
  { A queue left open at close is published, not dropped: the caller queued those rows
    and nobody is left to tell if publishing fails. }
  if FBulk_Active then
    begin
      FBulk_Active := False;
      if FTable <> nil then
          FTable.End_Batch(ignored_n, ignored_err);
    end;
  SetLength(FIDs, 0);
  FActive_Index := -1;
  Reset_Row_Cache;
  if FTable <> nil then
    begin
      if FTable_Borrowed then
          FConn.Release_Table(FTable)
      else
        begin
          FTable.Close;
          DisposeObject(FTable);
        end;
      FTable := nil;
      FTable_Borrowed := False;
    end;
  if FCatalog <> nil then
    begin
      FCatalog.Close;
      DisposeObject(FCatalog);
      FCatalog := nil;
    end;
end;

function TZDB2DataSet.IsCursorOpen: Boolean;
begin
  if FMode = dmRemote then
      Result := FRemote_Open
  else
      Result := (FTable <> nil) and FTable.Opened;
end;

function TZDB2DataSet.GetRecordCount: Integer;
begin
  Result := Row_List_Count;
end;

function TZDB2DataSet.Live_Row_Count: Integer;
begin
  if FMode = dmRemote then
      Result := FRemote_Total
  else if (FTable = nil) or (not FTable.Opened) then
      Result := 0
  else
      Result := FTable.Row_Count;
end;

function TZDB2DataSet.GetRecNo: Integer;
begin
  Result := Active_Index + 1;
end;

procedure TZDB2DataSet.SetRecNo(Value: {$IFDEF FPC}Longint{$ELSE}Integer{$ENDIF});
begin
  if not Active then
      exit;
  if Value < 1 then
      Value := 1;
  if Value > Row_List_Count then
      Value := Row_List_Count;
  FActive_Index := Value - 1;
  { Resync asks GetRecord for the current record, which is where the RTL picks up
    the new position; moving the index alone would leave the active buffer
    describing the previous row. }
  Resync([rmExact]);
end;

function TZDB2DataSet.Bookmark_At(Buffer: Pointer): PZDB2Bookmark;
begin
  { The record buffer holds nothing but this bookmark, so it starts where the
    buffer does and RecordSize equals BookmarkSize. That is the whole point of the
    design: field bytes never go through the record buffer (each field is decoded
    on demand into the buffer the RTL provides for that field), so there is no
    data area to lay out and no offset that can disagree with RecordSize. }
  Result := PZDB2Bookmark(Buffer);
end;

function TZDB2DataSet.Active_Index: Integer;
var
  buf: Pointer;
begin
  { The position the controls point at is the one in the buffer the RTL calls
    active, not FActive_Index: FPC fills buffers past the cursor, so after a
    navigation FActive_Index is the fetch position and can be several rows ahead. }
  buf := Pointer(ActiveBuffer);
  if buf <> nil then
      Result := Bookmark_At(buf)^.Index
  else
      Result := FActive_Index;
end;

function TZDB2DataSet.Row_List_Count: Integer;
begin
  if FMode = dmRemote then
      Result := FRemote_Total
  else
      Result := Length(FIDs);
end;

function TZDB2DataSet.Fields_Of: TZDB2FieldDefArray;
begin
  if FMode = dmRemote then
      Result := FRemote_Info.Fields
  else if FTable <> nil then
      Result := FTable.Info.Fields
  else
      Result := nil;
end;

function TZDB2DataSet.Do_Get_Record(GetMode: TGetMode): TGetResult;
var
  n: Integer;
begin
  n := Row_List_Count;
  Result := grOK;
  case GetMode of
    gmCurrent:
      begin
        if (FActive_Index < 0) or (FActive_Index >= n) then
          begin
            if n = 0 then
                Result := grEOF
            else
                Result := grError;
            if n > 0 then
                FActive_Index := 0;
          end;
      end;
    gmNext:
      begin
        if FActive_Index < n - 1 then
            Inc(FActive_Index)
        else
          begin
            FActive_Index := n;
            Result := grEOF;
          end;
      end;
    gmPrior:
      begin
        if FActive_Index > 0 then
            Dec(FActive_Index)
        else
          begin
            FActive_Index := -1;
            Result := grBOF;
          end;
      end;
  end;
  if Result = grEOF then
      FActive_Index := n
  else if Result = grBOF then
      FActive_Index := -1;
end;

function TZDB2DataSet.GetRecordSize: Word;
begin
  Result := Word(BookmarkSize);
end;

{$IFDEF FPC}
function TZDB2DataSet.AllocRecordBuffer: TRecordBuffer;
begin
  { The RTL never allocates this itself: the base class returns nil, and a nil
    buffer is a write into nothing the moment a bookmark is stored. }
  GetMem(Result, RecordSize);
  FillChar(Result^, RecordSize, 0);
end;

procedure TZDB2DataSet.FreeRecordBuffer(var Buffer: TRecordBuffer);
begin
  if Buffer <> nil then
      FreeMem(Buffer);
  Buffer := nil;
end;

function TZDB2DataSet.GetRecord(Buffer: TRecordBuffer; GetMode: TGetMode;
  DoCheck: Boolean): TGetResult;
var
  bm: PZDB2Bookmark;
  k: Integer;
begin
  Result := Do_Get_Record(GetMode);
  if Buffer = nil then
      exit;

  bm := Bookmark_At(Buffer);
  bm^.Index := FActive_Index;
  { FPC asks this flag to decide whether the buffer holds a row: bfCurrent means
    "call InternalSetToRecord with it", the boundary flags mean "call
    InternalFirst/InternalLast" and are how BOF/EOF are represented. }
  case Result of
    grBOF:
        bm^.Flag := bfBOF;
    grEOF:
        bm^.Flag := bfEOF;
  else
      bm^.Flag := bfCurrent;
  end;
end;

procedure TZDB2DataSet.InternalSetToRecord(Buffer: TRecordBuffer);
begin
  if Buffer <> nil then
      FActive_Index := Bookmark_At(Buffer)^.Index;
end;

procedure TZDB2DataSet.InternalGotoBookmark(ABookmark: Pointer);
begin
  if ABookmark <> nil then
      FActive_Index := Bookmark_At(ABookmark)^.Index;
end;

procedure TZDB2DataSet.GetBookmarkData(Buffer: TRecordBuffer; Data: Pointer);
begin
  if (Buffer <> nil) and (Data <> nil) then
      PZDB2Bookmark(Data)^ := Bookmark_At(Buffer)^;
end;

procedure TZDB2DataSet.SetBookmarkData(Buffer: TRecordBuffer; Data: Pointer);
begin
  if (Buffer <> nil) and (Data <> nil) then
      Bookmark_At(Buffer)^ := PZDB2Bookmark(Data)^;
end;

function TZDB2DataSet.GetBookmarkFlag(Buffer: TRecordBuffer): TBookmarkFlag;
begin
  if Buffer = nil then
      Result := bfCurrent
  else
      Result := Bookmark_At(Buffer)^.Flag;
end;

procedure TZDB2DataSet.SetBookmarkFlag(Buffer: TRecordBuffer; Value: TBookmarkFlag);
begin
  if Buffer <> nil then
      Bookmark_At(Buffer)^.Flag := Value;
end;
{$ELSE}
function TZDB2DataSet.AllocRecordBuffer: TRecordBuffer;
begin
  { Same contract as the FPC branch: the record buffer is ours to allocate and it
    holds nothing but the bookmark, because field bytes are decoded per field on
    demand. }
  GetMem(Result, RecordSize);
  FillChar(Result^, RecordSize, 0);
end;

procedure TZDB2DataSet.FreeRecordBuffer(var Buffer: TRecordBuffer);
begin
  if Buffer <> nil then
      FreeMem(Buffer);
  Buffer := nil;
end;

function TZDB2DataSet.GetRecord(Buffer: TRecBuf; GetMode: TGetMode;
  DoCheck: Boolean): TGetResult;
begin
  Result := Do_Get_Record(GetMode);
  if Buffer <> 0 then
    begin
      { A fetched row is a real row, never the eof or bof marker an insert buffer
        carries; leaving the flag alone makes the RTL dispatch the next
        SetCurrentRecord to InternalLast, which parks the cursor past the end. }
      PZDB2Bookmark(Pointer(Buffer))^.Flag := bfCurrent;
      PZDB2Bookmark(Pointer(Buffer))^.Index := FActive_Index;
    end;
end;

function TZDB2DataSet.GetRecord(Buffer: TRecordBuffer; GetMode: TGetMode;
  DoCheck: Boolean): TGetResult;
begin
  Result := Do_Get_Record(GetMode);
  if Buffer <> nil then
    begin
      Bookmark_At(Buffer)^.Flag := bfCurrent;
      Bookmark_At(Buffer)^.Index := FActive_Index;
    end;
end;

procedure TZDB2DataSet.InternalSetToRecord(Buffer: TRecBuf);
begin
  if Buffer <> 0 then
      FActive_Index := PZDB2Bookmark(Pointer(Buffer))^.Index;
end;

procedure TZDB2DataSet.InternalSetToRecord(Buffer: TRecordBuffer);
begin
  if Buffer <> nil then
      FActive_Index := PZDB2Bookmark(Buffer)^.Index;
end;

procedure TZDB2DataSet.InternalGotoBookmark(Bookmark: TBookmark);
begin
  if Length(Bookmark) >= BookmarkSize then
      FActive_Index := PZDB2Bookmark(@Bookmark[0])^.Index;
end;

procedure TZDB2DataSet.InternalGotoBookmark(ABookmark: Pointer);
begin
  if ABookmark <> nil then
      FActive_Index := PZDB2Bookmark(ABookmark)^.Index;
end;

procedure TZDB2DataSet.GetBookmarkData(Buffer: TRecBuf; Data: TBookmark);
var
  n: Integer;
begin
  n := Length(Data);
  if (Buffer <> 0) and (n > 0) then
      Move(PZDB2Bookmark(Pointer(Buffer))^, Data[0],
        Int_Min(n, SizeOf(TZDB2Bookmark)));
end;

procedure TZDB2DataSet.GetBookmarkData(Buffer: TRecordBuffer; Data: TBookmark);
var
  n: Integer;
begin
  n := Length(Data);
  if (Buffer <> nil) and (n > 0) then
      Move(PZDB2Bookmark(Buffer)^, Data[0], Int_Min(n, SizeOf(TZDB2Bookmark)));
end;

procedure TZDB2DataSet.GetBookmarkData(Buffer: TRecordBuffer; Data: Pointer);
begin
  if (Buffer <> nil) and (Data <> nil) then
      PZDB2Bookmark(Data)^ := PZDB2Bookmark(Buffer)^;
end;

procedure TZDB2DataSet.SetBookmarkData(Buffer: TRecBuf; Data: TBookmark);
var
  n: Integer;
begin
  n := Length(Data);
  if (Buffer <> 0) and (n > 0) then
      Move(Data[0], PZDB2Bookmark(Pointer(Buffer))^, Int_Min(n, SizeOf(TZDB2Bookmark)));
end;

procedure TZDB2DataSet.SetBookmarkData(Buffer: TRecordBuffer; Data: TBookmark);
var
  n: Integer;
begin
  n := Length(Data);
  if (Buffer <> nil) and (n > 0) then
      Move(Data[0], PZDB2Bookmark(Buffer)^, Int_Min(n, SizeOf(TZDB2Bookmark)));
end;

procedure TZDB2DataSet.SetBookmarkData(Buffer: TRecordBuffer; Data: Pointer);
begin
  if (Buffer <> nil) and (Data <> nil) then
      PZDB2Bookmark(Buffer)^ := PZDB2Bookmark(Data)^;
end;

function TZDB2DataSet.GetBookmarkFlag(Buffer: TRecBuf): TBookmarkFlag;
begin
  if Buffer = 0 then
      Result := bfCurrent
  else
      Result := PZDB2Bookmark(Pointer(Buffer))^.Flag;
end;

function TZDB2DataSet.GetBookmarkFlag(Buffer: TRecordBuffer): TBookmarkFlag;
begin
  if Buffer = nil then
      Result := bfCurrent
  else
      Result := PZDB2Bookmark(Buffer)^.Flag;
end;

procedure TZDB2DataSet.SetBookmarkFlag(Buffer: TRecBuf; Value: TBookmarkFlag);
begin
  if Buffer <> 0 then
      PZDB2Bookmark(Pointer(Buffer))^.Flag := Value;
end;

procedure TZDB2DataSet.SetBookmarkFlag(Buffer: TRecordBuffer; Value: TBookmarkFlag);
begin
  if Buffer <> nil then
      PZDB2Bookmark(Buffer)^.Flag := Value;
end;
{$ENDIF}

procedure TZDB2DataSet.InternalFirst;
begin
  { Both RTLs use the same convention: First parks the cursor before the first
    row and then asks for the next one. FPC does it literally (InternalFirst, then
    a gmNext fetch), Delphi asks for gmFirst instead, so parking at -1 serves
    both and keeps RecNo honest for a single row table. }
  FActive_Index := -1;
end;

procedure TZDB2DataSet.InternalLast;
begin
  FActive_Index := Length(FIDs);
end;

function TZDB2DataSet.GetBookmark: TBookmark;
var
  bm: TZDB2Bookmark;
begin
  bm.Flag := bfCurrent;
  bm.Index := Active_Index;
  { Both runtimes hand out a bookmark as a byte array the caller releases
    itself: FPC 3.2.2 builds fcl-db without noautomatedbookmark, so its
    TBookmark is TBytes and its FreeBookmark is a no-op; Delphi 12+ uses
    TArray<Byte>. Nothing here allocates raw memory. }
  SetLength(Result, BookmarkSize);
  if BookmarkSize > 0 then
      PZDB2Bookmark(@Result[0])^ := bm;
end;

function TZDB2DataSet.BookmarkValid(ABookmark: TBookmark): Boolean;
var
  idx: Integer;
begin
  Result := False;
  if (ABookmark = nil) or (Length(ABookmark) < BookmarkSize) then
      exit;
  idx := PZDB2Bookmark(@ABookmark[0])^.Index;
  Result := (idx >= 0) and (idx < Length(FIDs));
end;

function TZDB2DataSet.CompareBookmarks(Bookmark1, Bookmark2: TBookmark): Integer;
var
  a, b: Integer;
begin
  Result := 0;
  if (Bookmark1 = nil) or (Bookmark2 = nil) then
      exit;
  if (Length(Bookmark1) < BookmarkSize) or (Length(Bookmark2) < BookmarkSize) then
      exit;
  a := PZDB2Bookmark(@Bookmark1[0])^.Index;
  b := PZDB2Bookmark(@Bookmark2[0])^.Index;
  if a < b then
      Result := -1
  else if a > b then
      Result := 1;
end;


{ Text encoding of a string field buffer is the one place where the two runtimes
  really do disagree, and getting it wrong corrupts every value that is not ASCII.

  Delphi 2009 and later define an ftString buffer, and the bytes behind
  TBlobField.AsString for a memo, as UTF-8. FPC keeps them in the codepage of the
  string type, which on a Chinese Windows is GBK. The storage layer always stores
  UTF-8, so the conversion happens here, once per runtime, instead of at every
  call site where it would be forgotten. }
function Text_From_Bytes(const Bytes: RawByteString): string;
begin
  {$IFDEF FPC}
  { The bytes are the text: handing them to a UTF-8 decoder would turn a correctly
    typed GBK value into replacement characters. }
  Result := string(Bytes);
  {$ELSE}
  Result := ZDB2UTF8ToString(Bytes);
  {$ENDIF}
end;

function Bytes_From_Text(const Text_: string): RawByteString;
var
  b: TBytes;
  ps: U_String;
begin
  {$IFDEF FPC}
  Result := RawByteString(Text_);
  { Untagged on purpose. A CP_UTF8 tag over these bytes used to be set here so a
    Variant would carry the encoding with it, but measurement on FPC 3.2.2 shows
    the tag costs more than it buys: two strings holding identical bytes compare
    equal when both are cp0/cp936 and unequal as soon as one is tagged CP_UTF8,
    and concatenating a tagged value with a plain literal converts it to the
    system code page - so '成都泵业' came back as ten bytes of GBK inside any
    statement built with '...' + value. Left untagged, every string operation in
    this layer is a byte operation, which is exactly what UTF-8 text wants. }
  {$ELSE}
  ps := Text_;
  b := ps.UTF8;
  Result := '';
  if Length(b) > 0 then
      SetString(Result, PAnsiChar(@b[0]), Length(b));
  { Delphi stores a RawByteString as UTF-8 bytes without a code page of its own,
    so nothing has to be tagged here: the bytes are the contract. }
  {$ENDIF}
end;

function Buffer_To_Text(const Bytes: RawByteString): string;
begin
  {$IFDEF FPC}
  Result := string(Bytes);
  {$ELSE}
  { AnsiString(Bytes) keeps the bytes and the system code page decides how they
    become Unicode, which is exactly how the RTL wrote them into the buffer. }
  Result := string(AnsiString(Bytes));
  {$ENDIF}
end;

function Text_To_Buffer(const Text_: string): RawByteString;
begin
  {$IFDEF FPC}
  Result := RawByteString(Text_);
  {$ELSE}
  Result := RawByteString(AnsiString(Text_));
  {$ENDIF}
end;

{$IFDEF ZDB2_TRACE_FIELD}
{ Diagnostic only, compiled in with -DZDB2_TRACE_FIELD and enabled at run time by
  setting ZDB2_TRACE_FILE. It dumps the raw bytes the RTL hands over on a
  string field, which is the only way to tell whether a mojibake value was
  damaged by the RTL before this layer ever saw it. Never part of a shipped
  build: the define is off by default. }
function ZDB2Hex_Of(const Bytes: RawByteString): string;
var
  i: Integer;
begin
  Result := '';
  for i := 1 to Length(Bytes) do
      Result := Result + IntToHex(Ord(Bytes[i]), 2) + ' ';
end;

procedure ZDB2Trace_Field(const Tag: string; Field: TField; Buffer: Pointer);
var
  hex: string;
  i, n: Integer;
  path_: string;
  fs: TFileStream;
  line: AnsiString;
begin
  path_ := GetEnvironmentVariable('ZDB2_TRACE_FILE');
  if (path_ = '') or (Field = nil) then
      exit;
  hex := '';
  if Buffer <> nil then
    begin
      n := Field.Size;
      if n <= 0 then
          n := 32;
      if n > 96 then
          n := 96;
      for i := 0 to n - 1 do
          hex := hex + IntToHex(Ord(PAnsiChar(Buffer)[i]), 2) + ' ';
    end;
  line := AnsiString(Format('[%s] field=%s type=%d size=%d bytes=%s',
    [Tag, Field.FieldName, Ord(Field.DataType), Field.Size, hex])) + sLineBreak;
  if FileExists(path_) then
      fs := TFileStream.Create(path_, fmOpenReadWrite or fmShareDenyNone)
  else
      fs := TFileStream.Create(path_, fmCreate or fmShareDenyNone);
  try
    fs.Seek(0, soEnd);
    fs.WriteBuffer(line[1], Length(line));
  finally
    fs.Free;
  end;
end;

procedure ZDB2Trace_Line(const Text_: string);
var
  path_: string;
  fs: TFileStream;
  line: AnsiString;
begin
  path_ := GetEnvironmentVariable('ZDB2_TRACE_FILE');
  if path_ = '' then
      exit;
  line := AnsiString(Text_) + sLineBreak;
  if FileExists(path_) then
      fs := TFileStream.Create(path_, fmOpenReadWrite or fmShareDenyNone)
  else
      fs := TFileStream.Create(path_, fmCreate or fmShareDenyNone);
  try
    fs.Seek(0, soEnd);
    fs.WriteBuffer(line[1], Length(line));
  finally
    fs.Free;
  end;
end;
{$ENDIF}

{ Text form of a value for a char shaped field. A GUID is already canonical text
  in its Variant; numeric kinds never reach this path because they are handled by
  their own branch. }
function Value_Text(const V: Variant): RawByteString;
begin
  Result := Bytes_From_Text(VarToStr(V));
end;

function TZDB2DataSet.Do_Get_Field_Data(Field: TField; Buffer: Pointer): Boolean;
var
  idx, i, n: Integer;
  vals: TZDB2ValueArray;
  err: string;
  s: RawByteString;
  v: Variant;
begin
  Result := False;
  if Field = nil then
      exit;
  { Which row this field buffer describes: the RTL hands over a bare field buffer
    with no record identity, so the identity has to come from the dataset's active
    record buffer. }
  idx := Active_Index;
  i := Field.FieldNo - 1;
  { While a row is being edited the controls must read back what was just typed,
    not what is still on disk: a grid cell would otherwise snap back to the old
    value on every repaint. }
  if FPending_Active and (State in [dsEdit, dsInsert]) then
    begin
      if (i < 0) or (i >= Length(FPending_Values)) then
          exit;
      v := FPending_Values[i];
    end
  else
    begin
      if not Values_At(idx, vals, err) then
          exit;
      if (i < 0) or (i >= Length(vals)) then
          exit;
      v := vals[i];
    end;
  { False means NULL. The RTL does not look at the buffer in that case. }
  if ZDB2IsNullValue(v) then
      exit;
  { A nil buffer is the RTL asking whether the value exists at all, which is what
    TField.GetIsNull does for every field kind (fcl-db fields.inc:758). Answering
    "no" there makes every non-null blob report itself as null. }
  Result := True;
  if Buffer = nil then
      exit;

  case Field.DataType of
    ftBoolean:
        PWordBool(Buffer)^ := VarAsType(v, varBoolean);
    ftSmallint:
        PSmallInt(Buffer)^ := SmallInt(VarAsType(v, varInteger));
    ftInteger:
        PInteger(Buffer)^ := VarAsType(v, varInteger);
    ftLargeint:
        PInt64(Buffer)^ := VarAsType(v, varInt64);
    ftFloat:
        PDouble(Buffer)^ := VarAsType(v, varDouble);
    ftCurrency:
        { Both RTLs declare TCurrencyField as a descendant of TFloatField with no
          buffer of its own, so what the field reads is a Double. Delphi kept a
          scaled Int64 here only in older releases; writing that into this buffer
          makes a control show a denormal such as 5.06E-319. }
        PDouble(Buffer)^ := VarAsType(v, varDouble);
    ftDate, ftTime, ftDateTime:
        PDouble(Buffer)^ := VarAsType(v, varDouble);
    ftMemo, ftBlob:
      begin
        { A blob field buffer carries a pointer to the bytes, not the bytes: the
          size is asked separately, through CreateBlobStream. Blob_Bytes decodes the
          value again into the dataset's own copy so the pointer stays valid after
          this call returns; nothing is measured or truncated here, which is the
          whole reason this kind was refused before. }
        if not Blob_Bytes(i, FBlob_Buffer) then
          begin
            Result := False;
            exit;
          end;
        { An empty blob is not null: it is a value of length zero, and pointing at
          nothing is how the buffer says that. }
        if Length(FBlob_Buffer) = 0 then
            PPointer(Buffer)^ := nil
        else
            PPointer(Buffer)^ := @FBlob_Buffer[0];
      end;
    ftGuid, ftString:
      begin
        { Value is UTF-8 in storage; the buffer is the RTL's code-page text. The
          conversion goes through Unicode once, here, and never at a call site. }
        s := Text_To_Buffer(Text_From_Bytes(Value_Text(v)));
        n := Length(s);
        {$IFDEF ZDB2_TRACE_FIELD}
        ZDB2Trace_Line(Format('  [get-prep] field=%s value_hex=%s buf_hex=%s n=%d size=%d',
          [Field.FieldName, ZDB2Hex_Of(Value_Text(v)), ZDB2Hex_Of(s), n, Field.Size]));
        {$ENDIF}
        { A char buffer is a NUL terminated string sized by the field, so an over
          long value is cut to what fits instead of written past the end. }
        if (Field.Size > 0) and (n > Field.Size) then
            n := Field.Size;
        if n > 0 then
            Move(s[1], Buffer^, n);
        PAnsiChar(Buffer)[n] := #0;
        {$IFDEF ZDB2_TRACE_FIELD}
        ZDB2Trace_Field('get', Field, Buffer);
        {$ENDIF}
      end;
  else
      { A field kind this layer does not decode: it exists in storage, so it was
        not NULL, but there is nothing to write into the buffer. }
      Result := False;
  end;
end;

{$IFDEF FPC}
function TZDB2DataSet.GetFieldData(Field: TField; Buffer: Pointer): Boolean;
begin
  Result := Do_Get_Field_Data(Field, Buffer);
end;

function TZDB2DataSet.GetFieldData(Field: TField; Buffer: Pointer;
  NativeFormat: Boolean): Boolean;
begin
  { The base class converts date and time columns through TDateTimeRec, which turns
    a plain TDateTime into nonsense. This dataset already hands out exactly the
    bytes the field class reads, so the native and the converted form are the same. }
  Result := Do_Get_Field_Data(Field, Buffer);
end;
{$ELSE}
function TZDB2DataSet.GetFieldData(Field: TField; var Buffer: TValueBuffer): Boolean;
begin
  { TValueBuffer is a byte array in Delphi 12+, so the address has to be taken. An
    empty array is how this RTL asks whether the value exists at all (TField.
    GetIsNull does exactly that), so it must not be answered with "null". }
  if Length(Buffer) = 0 then
      Result := Do_Get_Field_Data(Field, nil)
  else
      Result := Do_Get_Field_Data(Field, @Buffer[0]);
end;

function TZDB2DataSet.GetFieldData(Field: TField; var Buffer: TValueBuffer;
  NativeFormat: Boolean): Boolean;
begin
  { The base class converts date and time columns through TDateTimeRec, which turns
    a plain TDateTime into nonsense, and it does so in this very overload. This
    dataset already hands out exactly the bytes the field class reads, so the
    native and the converted form are the same and DataConvert is bypassed. }
  if Length(Buffer) = 0 then
      Result := Do_Get_Field_Data(Field, nil)
  else
      Result := Do_Get_Field_Data(Field, @Buffer[0]);
end;
{$ENDIF}

{ ------------------------------------------------------------- pending row }

procedure TZDB2DataSet.Clear_Pending;
begin
  SetLength(FPending_Values, 0);
  FPending_RowID := 0;
  FPending_Insert := False;
  FPending_Active := False;
end;

function TZDB2DataSet.Index_Of_ID(ID: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  if ID = 0 then
      exit;
  for i := 0 to Length(FIDs) - 1 do
    if FIDs[i] = ID then
      begin
        Result := i;
        exit;
      end;
end;

procedure TZDB2DataSet.Refresh_IDs(Seek_RowID: Int64);
var
  n: Integer;
begin
  { The cached row and the whole window are now stale by definition: a write just
    happened, and the row ids below are about to be rebuilt. }
  Reset_Row_Cache;
  if FMode = dmRemote then
    begin
      Remote_Refresh(Seek_RowID);
      exit;
    end;
  if FTable = nil then
    begin
      SetLength(FIDs, 0);
      FActive_Index := -1;
      exit;
    end;
  FTable.Get_IDs(FIDs, False);
  n := Length(FIDs);
  if n = 0 then
    begin
      FActive_Index := -1;
      exit;
    end;
  if Seek_RowID <> 0 then
    begin
      FActive_Index := Index_Of_ID(Seek_RowID);
      if FActive_Index >= 0 then
          exit;
    end;
  { The row that was asked for is gone: stay on the nearest surviving position
    instead of jumping to the first row, which is what a user perceives as "my
    place in the grid was lost". }
  if FActive_Index >= n then
      FActive_Index := n - 1;
  if FActive_Index < 0 then
      FActive_Index := 0;
end;

function TZDB2DataSet.Value_From_Buffer(Field: TField; Buffer: Pointer;
  out Value: Variant): Boolean;
var
  s: RawByteString;
begin
  Result := True;
  Value := Null;
  if Buffer = nil then
      exit;
  {$IFDEF ZDB2_TRACE_FIELD}
  ZDB2Trace_Field('set', Field, Buffer);
  {$ENDIF}
  case Field.DataType of
    ftBoolean:
        Value := PWordBool(Buffer)^ <> False;
    ftSmallint:
        Value := Integer(PSmallInt(Buffer)^);
    ftInteger:
        Value := PInteger(Buffer)^;
    ftLargeint:
        Value := PInt64(Buffer)^;
    ftFloat, ftCurrency, ftDate, ftTime, ftDateTime:
        Value := PDouble(Buffer)^;
    ftGuid, ftString:
      begin
        { The buffer holds code-page bytes; storage wants UTF-8. Without this the
          GBK bytes of a Chinese name were decoded as UTF-8 and the value came back
          as replacement characters on the next read. }
        s := RawByteString(StrPas(PAnsiChar(Buffer)));
        Value := Bytes_From_Text(Buffer_To_Text(s));
        {$IFDEF ZDB2_TRACE_FIELD}
        ZDB2Trace_Line(Format('  [set-post] field=%s buf_hex=%s stored_hex=%s',
          [Field.FieldName, ZDB2Hex_Of(s), ZDB2Hex_Of(Bytes_From_Text(Buffer_To_Text(s)))]));
        {$ENDIF}
      end;
  else
      Result := False;
  end;
end;

{ ---------------------------------------------------------- memo and blob }

function TZDB2DataSet.Blob_Bytes(Index: Integer; out Bytes: TBytes): Boolean;
var
  v: Variant;
  vals: TZDB2ValueArray;
  err: string;
  s: RawByteString;
  fields: TZDB2FieldDefArray;
begin
  Result := False;
  SetLength(Bytes, 0);
  if not IsCursorOpen then
      exit;
  fields := Fields_Of;
  if (Index < 0) or (Index >= Length(fields)) then
      exit;
  if FPending_Active and (State in [dsEdit, dsInsert]) then
    begin
      if Index >= Length(FPending_Values) then
          exit;
      v := FPending_Values[Index];
    end
  else
    begin
      if not Values_At(Active_Index, vals, err) then
          exit;
      if Index >= Length(vals) then
          exit;
      v := vals[Index];
    end;
  if ZDB2IsNullValue(v) then
      exit;
  case fields[Index].Kind of
    fkString:
        { A memo is text in the runtime's string encoding, so it goes through the
          same conversion a bounded string column does - otherwise a memo and a
          string column of the same text would disagree byte for byte. }
      begin
        s := Bytes_From_Text(VarToStr(v));
        SetLength(Bytes, Length(s));
        if Length(s) > 0 then
            Move(s[1], Bytes[0], Length(s));
        Result := True;
      end;
    fkBytes, fkBlob:
        Result := ZDB2VariantAsBytes(v, Bytes);
  end;
end;

procedure TZDB2DataSet.Store_Blob(Index: Integer; const Bytes: TBytes);
var
  s: RawByteString;
  fields: TZDB2FieldDefArray;
begin
  if not FPending_Active then
      DatabaseError('a memo or blob column can only be written while a row is ' +
      'being edited', Self);
  fields := Fields_Of;
  if (Index < 0) or (Index >= Length(FPending_Values)) then
      exit;
  if ffReadOnly in fields[Index].Flags then
      DatabaseError(Format('column "%s" is read only',
        [string(fields[Index].Name)]), Self);
  case fields[Index].Kind of
    fkString:
      begin
        s := '';
        if Length(Bytes) > 0 then
            SetString(s, PAnsiChar(@Bytes[0]), Length(Bytes));
        FPending_Values[Index] := Text_From_Bytes(s);
      end;
    fkBytes, fkBlob:
        FPending_Values[Index] := ZDB2BytesValue(Bytes);
  end;
  SetModified(True);
end;

function TZDB2DataSet.CreateBlobStream(Field: TField;
  Mode: TBlobStreamMode): TStream;
var
  i: Integer;
  seed: TBytes;
begin
  Result := nil;
  if (Field = nil) or (not IsCursorOpen) then
      exit;
  i := Field.FieldNo - 1;
  if (i < 0) or (i >= Length(Fields_Of)) then
      exit;
  { A read stream starts from what is currently visible, which is the pending row
    while a row is being edited: a control that opens a memo has to see the text
    the user is looking at. A write stream starts empty, because the RTL's setters
    replace the value rather than append to it. }
  if Mode = bmWrite then
      SetLength(seed, 0)
  else
      Blob_Bytes(i, seed);
  Result := TZDB2BlobStream.Create(Self, i, seed, Mode);
end;

function TZDB2DataSet.Version_At(Index: Integer): Integer;
var
  off: Integer;
  row: TZDB2Row;
  err: string;
begin
  Result := 0;
  if FMode = dmRemote then
    begin
      { Remote rows carry the version only inside a fetched window, and walking the
        cursor does not fetch one - a position read before any field read would
        report 0. Load the window when the position is outside it, which is the
        same one call the field read would make a moment later. }
      off := Index - FPage_Start;
      if (off < 0) or (off >= Length(FPage_Versions)) then
        begin
          if (Index < 0) or (Index >= FRemote_Total) then
              exit;
          if not Remote_Load_Page(Index, err) then
              exit;
          off := Index - FPage_Start;
        end;
      if (off >= 0) and (off < Length(FPage_Versions)) then
          Result := FPage_Versions[off];
      exit;
    end;
  { The local engine keeps the version on the row, so it is read from there; a
    missing row is reported as version 0 rather than as a failure, because this is
    an inspection call and callers use 0 to mean "no expectation". }
  if (FTable = nil) or (not FTable.Opened) then
      exit;
  row := FTable.Find_Row(ID_At(Index));
  if row <> nil then
      Result := row.Row_Version;
end;

constructor TZDB2BlobStream.Create(DataSet_: TZDB2DataSet; Index_: Integer;
  const Seed: TBytes; Mode_: TBlobStreamMode);
begin
  inherited Create;
  FDataSet := DataSet_;
  FIndex := Index_;
  FMode := Mode_;
  if Length(Seed) > 0 then
      WriteBuffer(Seed[0], Length(Seed));
  Position := 0;
end;

destructor TZDB2BlobStream.Destroy;
var
  b: TBytes;
begin
  { The value reaches the pending row here, when the caller releases the stream,
    because that is the moment both RTLs treat it as part of the record:
    TBlobField.LoadFromStream and every setter free the stream and only then tell
    the dataset the field changed. }
  if (FMode in [bmWrite, bmReadWrite]) and (FDataSet <> nil) then
    begin
      SetLength(b, Size);
      if Size > 0 then
          Move(Memory^, b[0], Size);
      FDataSet.Store_Blob(FIndex, b);
    end;
  FDataSet := nil;
  inherited Destroy;
end;

{ --------------------------------------------------------------- edit path }

function TZDB2DataSet.GetCanModify: Boolean;
begin
  { The table layer can insert, update and delete, so an open dataset is writable -
    unless the user asked for a read only view. ReadOnly is a TDataSet property
    that the RTL consults exactly here: returning True while ReadOnly is set let
    Edit/Insert/Post through and only the grid looked read only, which is the
    worst possible outcome (the write succeeded and nobody expected it).
    Whether a particular column may be written is decided per column, by the
    read-only flag in its schema. }
  Result := IsCursorOpen and (not FRead_Only);
end;

procedure TZDB2DataSet.InternalInsert;
var
  i: Integer;
  fields: TZDB2FieldDefArray;
begin
  if not IsCursorOpen then
      DatabaseError('the table is not open', Self);
  { A new row starts as all NULL: the row layer fills the declared defaults when
    the insert reaches it, so a default can never be silently baked into the edit
    buffer and then written back as if the user had typed it. }
  fields := Fields_Of;
  SetLength(FPending_Values, Length(fields));
  for i := 0 to Length(FPending_Values) - 1 do
      FPending_Values[i] := Null;
  FPending_RowID := 0;
  FPending_Insert := True;
  FPending_Active := True;
end;

procedure TZDB2DataSet.InternalEdit;
var
  err: string;
  idx: Integer;
  vals: TZDB2ValueArray;
begin
  if not IsCursorOpen then
      DatabaseError('the table is not open', Self);
  idx := Active_Index;
  SetLength(FPending_Values, 0);
  if not Values_At(idx, vals, err) then
      DatabaseError('cannot start editing: ' + err, Self);
  { A copy, not the array itself: Values_At may hand back the read cache, and the
    pending row is written into by every keystroke. Sharing it would make a
    cancelled edit stay visible and, worse, look already stored. }
  FPending_Values := Copy(vals, 0, Length(vals));
  FPending_RowID := ID_At(idx);
  if FPending_RowID = 0 then
      DatabaseError('the cursor is not on a row', Self);
  FPending_Insert := False;
  FPending_Active := True;
end;

procedure TZDB2DataSet.InternalPost;
var
  err: string;
  new_id: Int64;
  new_ver: Integer;
begin
  if not IsCursorOpen then
      DatabaseError('the table is not open', Self);
  if not FPending_Active then
      DatabaseError('no row was prepared for posting', Self);
  if FMode = dmRemote then
    begin
      { The server applies the same row layer, so the write semantics match the
        local path: an insert returns the new id, an update returns a new version.
        Expect_Version is passed as -1 ("last writer wins"), which is what the local
        path does too; -1 is the protocol's no-check value, 0 would mean "expect the
        row at version 0" and every real row would conflict. See Version_At for a
        caller that wants to enforce a version itself. }
      if FPending_Insert then
        begin
          new_id := 0;
          if not FRemote.Insert_Row(string(FTable_Name), FPending_Values, new_id,
            err) then
              DatabaseError('cannot insert: ' + err, Self);
          FPending_RowID := new_id;
          { A new row is the last one, so the cursor goes there; an update keeps the
            position, which is why the two calls differ. }
          Remote_Refresh(new_id);
        end
      else
        begin
          new_ver := 0;
          if not FRemote.Update_Row(string(FTable_Name), FPending_RowID,
            FPending_Values, -1, new_ver, err) then
              DatabaseError('cannot update: ' + err, Self);
          Remote_Refresh(0);
        end;
      Clear_Pending;
      exit;
    end;
  if FPending_Insert then
    begin
      new_id := 0;
      { Inside a transaction the write goes through the journal context, which
        applies it to the same table object and records its inverse. }
      if FTrans_Active then
        begin
          if not FTrans.Insert(FTable_Name, FPending_Values, new_id, err) then
              DatabaseError('cannot insert: ' + err, Self);
        end
      else
        if not FTable.Insert(FPending_Values, new_id, err) then
            DatabaseError('cannot insert: ' + err, Self);
      FPending_RowID := new_id;
      { Park the cursor on the row that was just written: after Post the RTL
        resyncs from the cursor, and landing anywhere else loses the user's place
        and, worse, hides the row they just created. }
      Refresh_IDs(new_id);
    end
  else
    begin
      if FTrans_Active then
        begin
          if not FTrans.Update(FTable_Name, FPending_RowID, FPending_Values, err) then
              DatabaseError('cannot update: ' + err, Self);
        end
      else
        if not FTable.Update(FPending_RowID, FPending_Values, new_ver, err) then
            DatabaseError('cannot update: ' + err, Self);
      Refresh_IDs(FPending_RowID);
    end;
  Clear_Pending;
end;

procedure TZDB2DataSet.InternalDelete;
var
  err: string;
  del_id: Int64;
  pos, n: Integer;
begin
  if not IsCursorOpen then
      DatabaseError('the table is not open', Self);
  pos := Active_Index;
  del_id := ID_At(pos);
  if del_id = 0 then
      DatabaseError('the cursor is not on a row', Self);
  if FMode = dmRemote then
    begin
      if not FRemote.Delete_Row(string(FTable_Name), del_id, err) then
          DatabaseError('cannot delete: ' + err, Self);
      Remote_Refresh(0);
      { Same landing rule as the local path below: stay where the deleted row stood,
        clamped to the last row. }
      if FRemote_Total = 0 then
          FActive_Index := -1
      else
        begin
          if pos > FRemote_Total - 1 then
              pos := FRemote_Total - 1;
          if pos < 0 then
              pos := 0;
          FActive_Index := pos;
        end;
      if Pointer(ActiveBuffer) <> nil then
          Bookmark_At(Pointer(ActiveBuffer))^.Index := FActive_Index;
      Clear_Pending;
      exit;
    end;
  if FTrans_Active then
    begin
      if not FTrans.Delete(FTable_Name, del_id, err) then
          DatabaseError('cannot delete: ' + err, Self);
    end
  else
    if not FTable.Delete(del_id, err) then
        DatabaseError('cannot delete: ' + err, Self);
  Refresh_IDs(0);
  n := Length(FIDs);
  { Keep the cursor where the deleted row stood, clamped to the last row. }
  if n = 0 then
      FActive_Index := -1
  else
    begin
      if pos > n - 1 then
          pos := n - 1;
      if pos < 0 then
          pos := 0;
      FActive_Index := pos;
    end;
  { The RTL calls SetCurrentRecord right after InternalDelete, and that reads the
    position back out of the active record buffer, which still carries the deleted
    row's index. Writing the new position into it is what keeps the grid on the
    row that took the deleted row's place instead of re-selecting the gap. }
  if Pointer(ActiveBuffer) <> nil then
      Bookmark_At(Pointer(ActiveBuffer))^.Index := FActive_Index;
  Clear_Pending;
end;

procedure TZDB2DataSet.InternalCancel;
begin
  { Nothing was written yet, so cancelling is dropping the pending row. }
  Clear_Pending;
end;

{$IFDEF FPC}
procedure TZDB2DataSet.SetFieldData(Field: TField; Buffer: Pointer);
begin
  SetFieldData(Field, Buffer, True);
end;

procedure TZDB2DataSet.SetFieldData(Field: TField; Buffer: Pointer;
  NativeFormat: Boolean);
var
  i: Integer;
  v: Variant;
begin
  if (Field = nil) or (not FPending_Active) then
      exit;
  i := Field.FieldNo - 1;
  if (i < 0) or (i >= Length(FPending_Values)) then
      exit;
  if ffReadOnly in Fields_Of[i].Flags then
      DatabaseError(Format('column "%s" is read only', [Field.FieldName]), Self);
  if not Value_From_Buffer(Field, Buffer, v) then
      DatabaseError(Format('column "%s" cannot be written by this dataset',
        [Field.FieldName]), Self);
  FPending_Values[i] := v;
  { Modified is what makes the RTL post on a cursor move instead of cancelling.
    Both RTLs keep this flag behind a protected SetModified, not a writable
    property. }
  SetModified(True);
end;
{$ELSE}
procedure TZDB2DataSet.SetFieldData(Field: TField; Buffer: TValueBuffer);
begin
  SetFieldData(Field, Buffer, True);
end;

procedure TZDB2DataSet.SetFieldData(Field: TField; Buffer: TValueBuffer;
  NativeFormat: Boolean);
var
  i: Integer;
  v: Variant;
  p: Pointer;
  fields: TZDB2FieldDefArray;
begin
  if (Field = nil) or (not FPending_Active) then
      exit;
  i := Field.FieldNo - 1;
  if (i < 0) or (i >= Length(FPending_Values)) then
      exit;
  fields := Fields_Of;
  if ffReadOnly in fields[i].Flags then
      DatabaseError(Format('column "%s" is read only', [Field.FieldName]), Self);
  { An empty buffer is how Delphi spells NULL; anything else carries the bytes. }
  if Length(Buffer) = 0 then
      p := nil
  else
      p := @Buffer[0];
  if not Value_From_Buffer(Field, p, v) then
      DatabaseError(Format('column "%s" cannot be written by this dataset',
        [Field.FieldName]), Self);
  FPending_Values[i] := v;
  SetModified(True);
end;
{$ENDIF}

end.

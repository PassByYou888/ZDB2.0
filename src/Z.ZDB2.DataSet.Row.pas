unit Z.ZDB2.DataSet.Row;
{ Row object of the ZDB2 relational layer.

  A row IS a Lite data object. TZDB2_Lite hands out a fresh Sequence_ID when the
  row is created, and the Lite engine stores the body as

      [Int64 Sequence_ID][48 byte row header][null bitmap][field payload]

  Keeping the row a first class Lite object buys three things for free: rowid
  lookup is O(1) through Lite_Sequence_Pool, delete/backup/flush/compact stay
  the engine's problem, and a row larger than one block is already handled by
  the block chain underneath.

  What this class adds on top of TZDB2_Lite_Data is exactly one thing: a cached
  copy of the 48 byte header plus the null bitmap. The cache exists for two
  concrete reasons, not for speed in general:

    1. The external header optimisation calls Encode_External_Header_Data while
       the engine is flushing. Reading the database from inside a flush would
       deadlock the queue, so the header must already be in memory at that
       moment. Caching it on write and on every read is what makes the flush
       path safe.

    2. Opening a table only needs header + bitmap per row (56 + bitmap bytes).
       With Extract_Lite_Position one scan restores flags, rowid, table id,
       payload size, checksum and row version for every row without touching a
       single field, so the table layer can build its row index without a full
       body read. The cache keeps whatever the scan was able to see.

  Everything here goes through TZDB2_Lite / TZDB2_Lite_Data and Z.MemoryStream.
  This unit must never mention TZDB2_Core_Space, TZDB2_Th_Queue or the thread
  engine: the whole point of sitting on the Lite layer is that those stay below
  us and cannot leak into the relational design. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.MemoryStream,
  Z.ZDB2.Thread.LiteData, Z.ZDB2.DataSet.Types;

type
  { One stored row. Create instances through TZDB2_Lite.Create_Lite_Data (which
    uses the class passed to TZDB2_Lite.Create), never call Create directly:
    only the Lite engine can assign a Sequence_ID that the id pool agrees with. }
  TZDB2Row = class(TZDB2_Lite_Data)
  private
    FHeader: TZDB2RowHeader; // last seen header; valid only when FHeader_Loaded
    FNullMap: TBytes; // copy of the null bitmap, empty when not seen yet
    FHeader_Loaded: Boolean; // header bytes were parsed at least once
    FBody_Complete: Boolean; // that parse saw the whole payload, not just its head
    procedure Reset_Cache;
    { Parse header + bitmap out of a prefix that starts at the row header (the
      8 byte Lite id must already be stripped by the caller). }
    function Cache_Prefix(const Bytes: TBytes; out Error_Text: string): Boolean;
    { Read 8 + 48 + bitmap bytes of the body and cache what came back. Short
      reads are legal: a row whose payload is smaller than the requested window
      simply returns fewer bytes. }
    function Fetch_Prefix(BitmapBytes: Integer; out Error_Text: string): Boolean;
    { Patch a small header field in place.
      Modify_Block addresses the *raw block*, which starts with the 8 byte Lite
      id, so a payload offset must be shifted by SizeOf(Int64). Getting this
      wrong silently rewrites the id instead of the flags, so the shift lives in
      exactly one place, here. }
    function Patch_Header_Field(Offset, Size: Integer; const Value; out Error_Text: string): Boolean;
    { Assemble the bytes of one row: 48 byte header + payload, with TableID and
      RowVersion stamped in. Shared by the sync and async stores so the two can
      never drift apart. Payload_Stream is handed back owned by the caller. }
    function Encode_Row_Body(const Fields: TZDB2FieldDefArray;
      const Values: TZDB2ValueArray; TableID: Int64; RowVersion: Integer;
      out Hdr: TZDB2RowHeader; out Body: TBytes; out Payload_Stream: TMS64;
      out Error_Text: string): Boolean;
  public
    property Header_Loaded: Boolean read FHeader_Loaded;
    property Body_Complete: Boolean read FBody_Complete;
    property Header: TZDB2RowHeader read FHeader;
    property Null_Map: TBytes read FNullMap;

    function Row_ID: Int64; // == Sequence_ID, kept as a name that reads better here
    function Table_ID: Int64;
    function Row_Version: Integer;
    function Is_Deleted: Boolean;
    { False for a row whose header was never stored: the position record exists,
      the row body does not. Only the crash-recovery path should ever see this. }
    function Is_Committed: Boolean;
    { NULL test straight from the cached bitmap. A field the cached bitmap does
      not cover counts as NULL, which is the safe answer for an index scan that
      only saw part of the row. }
    function Field_Is_Null(Index: Integer): Boolean;

    { Encode Values against Fields and store the row. TableID / RowVersion are
      stamped into the header by the caller (this layer has no idea what a table
      is). Returns False with a readable reason instead of raising. }
    function Store_Row(const Fields: TZDB2FieldDefArray; const Values: TZDB2ValueArray;
      TableID: Int64; RowVersion: Integer; out Error_Text: string): Boolean;

    { Same encoding, submitted without waiting. The synchronous Save_And_Free_Data
      costs one round trip to the IO thread - measured at ~30 ms per row, which is
      33 rows/s. The engine's own fast path is the async one (it is what FaceDB and
      the VideoDB tools use); the caller batches, applies back pressure through
      QueueNum, and flushes once. Returns False only when the row could not be
      encoded or the engine refused the submit; a *failed* save is reported later,
      by the row having no block id. }
    function Store_Row_Async(const Fields: TZDB2FieldDefArray; const Values: TZDB2ValueArray;
      TableID: Int64; RowVersion: Integer; out Error_Text: string): Boolean;

    { Read header + bitmap only. Fields may be empty, in which case the bitmap
      size is taken from the stored FieldCount; passing the schema lets the read
      ask for exactly 8 + 48 + bitmap bytes in one IO. }
    function Read_Header(const Fields: TZDB2FieldDefArray; out Error_Text: string): Boolean;

    { Read the whole row and decode it. Two IO calls at worst: prefix first (to
      learn PayloadSize), then the payload window. }
    function Read_Values(const Fields: TZDB2FieldDefArray; out Values: TZDB2ValueArray;
      out Error_Text: string): Boolean;

    { Decode a body that was fetched elsewhere - the batched reader fills one
      buffer per row from the async load and decodes here, so the decode rules
      stay in one place. Data starts with the 8 byte Lite id. }
    function Decode_Buffered(const Data: TBytes; const Fields: TZDB2FieldDefArray;
      out Values: TZDB2ValueArray; out Error_Text: string): Boolean;

    { Logical delete. Only the flag changes, the payload and its checksum are
      untouched, so an undelete is possible and a Compact pass can reclaim the
      space later. }
    function Set_Delete_Flag(Value: Boolean; out Error_Text: string): Boolean;
    { Row version bump for optimistic locking. Must be paired with a TxID stamp
      by the table layer; here it only records the number. }
    function Set_Row_Version(Value: Integer; out Error_Text: string): Boolean;

    { Lite hooks. }
    { Caches header + bitmap out of any full or partial body the engine hands us
      (full load, block load, position scan). Never fails: a body too short to
      parse only clears the cache, because the engine load path cannot report an
      error per row without aborting the whole scan. }
    function Decode_From_ZDB2_Data(Data_Source: TMem64; Update_: Boolean): TMS64; override;
    { Writes [Int64 Sequence_ID][header][bitmap] into the external header block.
      Only the id goes in when the header was never seen, which keeps old files
      readable and makes a header-less row degrade to plain Lite behaviour. }
    procedure Encode_External_Header_Data(Data_Source: TMem64); override;
    { Restores id + header + bitmap from the external header block. A legacy
      8-byte-only record leaves Header_Loaded False, which the table layer reads
      as "this database needs a body scan". }
    procedure Decode_External_Header_Data(Data_Source: TMem64); override;
  end;

  TZDB2Row_Class = class of TZDB2Row;

implementation

{ ------------------------------------------------------------ TZDB2Row cache }

procedure TZDB2Row.Reset_Cache;
begin
  FillChar(FHeader, SizeOf(FHeader), 0);
  SetLength(FNullMap, 0);
  FHeader_Loaded := False;
  FBody_Complete := False;
end;

function TZDB2Row.Cache_Prefix(const Bytes: TBytes; out Error_Text: string): Boolean;
var
  bmp, seen: Integer;
begin
  Result := False;
  Error_Text := '';
  if Length(Bytes) < ZDB2RowHeaderSize then
    begin
      Reset_Cache;
      Error_Text := Format('row header truncated: %d of %d bytes',
        [Length(Bytes), ZDB2RowHeaderSize]);
      exit;
    end;
  if not ZDB2DecodeRowHeader(Bytes, FHeader, Error_Text) then
    begin
      Reset_Cache;
      exit;
    end;
  FHeader_Loaded := True;

  { The bitmap size is derived from the stored field count, never from the
    schema we happen to have in hand: a row written under an older schema must
    still be readable, and its own header is the only truth about its layout. }
  bmp := ZDB2NullBitmapSize(FHeader.FieldCount);
  seen := Length(Bytes) - ZDB2RowHeaderSize;
  if (bmp > 0) and (seen >= bmp) then
    begin
      SetLength(FNullMap, bmp);
      Move(Bytes[ZDB2RowHeaderSize], FNullMap[0], bmp);
    end
  else
      SetLength(FNullMap, 0);

  { Complete means: everything the header promises was actually present. A
    position scan that asked for header + bitmap only will report False here,
    which is the honest answer - the fields were not read. }
  FBody_Complete := (seen >= FHeader.PayloadSize) and (Length(FNullMap) = bmp);
  Result := True;
end;

function TZDB2Row.Fetch_Prefix(BitmapBytes: Integer; out Error_Text: string): Boolean;
var
  m: TMS64;
  want: Int64;
  got: Integer;
  buf: TBytes;
begin
  Result := False;
  Error_Text := '';
  want := SizeOf(Int64) + ZDB2RowHeaderSize + BitmapBytes;
  m := TMS64.Create;
  try
    try
      if not Get_Position_Data(m, 0, want) then
        begin
          Error_Text := 'row body read failed';
          exit;
        end;
    except
      on e: Exception do
        begin
          Error_Text := 'row body read raised: ' + e.Message;
          exit;
        end;
    end;
    if m.Size <= SizeOf(Int64) then
      begin
        Error_Text := 'row body holds no row header';
        exit;
      end;
    got := Integer(m.Size - SizeOf(Int64));
    SetLength(buf, got);
    m.Position := SizeOf(Int64);
    if got > 0 then
        m.ReadPtr(@buf[0], got);
    Result := Cache_Prefix(buf, Error_Text);
  finally
    DisposeObject(m);
  end;
end;

function TZDB2Row.Patch_Header_Field(Offset, Size: Integer; const Value;
  out Error_Text: string): Boolean;
var
  patch: TMem64;
begin
  Result := False;
  Error_Text := '';
  { Guard: the patched field must sit inside the fixed header, otherwise a wrong
    offset would silently corrupt the first field of the payload. }
  if (Offset < 0) or (Size <= 0) or (Offset + Size > ZDB2RowHeaderSize) then
    begin
      Error_Text := Format('header patch out of range: offset %d size %d', [Offset, Size]);
      exit;
    end;
  patch := TMem64.Create;
  try
    patch.Size := Size;
    patch.Position := 0;
    patch.WritePtr(@Value, Size);
    try
      { Block 0 always holds the header: the header sits at payload offset 0..47
        and a table must use a block size of at least 4 KB, so it never spills.
        Offset is raw block, hence the +8 for the Lite id. }
      if not Modify_Block(0, SizeOf(Int64) + Offset, patch) then
        begin
          Error_Text := 'header patch was refused by the engine';
          exit;
        end;
    except
      on e: Exception do
        begin
          Error_Text := 'header patch raised: ' + e.Message;
          exit;
        end;
    end;
  finally
    DisposeObject(patch);
  end;
  Result := True;
end;

{ ------------------------------------------------------------- TZDB2Row read }

function TZDB2Row.Row_ID: Int64;
begin
  Result := Sequence_ID;
end;

function TZDB2Row.Table_ID: Int64;
begin
  Result := FHeader.TableID;
end;

function TZDB2Row.Row_Version: Integer;
begin
  Result := FHeader.RowVersion;
end;

function TZDB2Row.Is_Deleted: Boolean;
begin
  { A row whose header never loaded was never committed: the engine had written
    the position record for it, but the process died before the header landed, so
    the bytes are still zero. Reporting such a row as live is how a torn insert
    turns into an all-NULL record with id 0 in the grid, which is exactly what the
    crash drill found. A row we cannot describe has no right to be visible; it is
    reported as deleted and the table layer heals the on-disk flag on open. }
  Result := (not FHeader_Loaded) or ZDB2RowHeader_IsDeleted(FHeader);
end;

{ True only when the header is present and carries the row magic: the difference
  between "this row is deleted" and "this row was never written". The table layer
  needs the distinction to decide whether there is anything to repair. }
function TZDB2Row.Is_Committed: Boolean;
begin
  Result := FHeader_Loaded and (FHeader.Magic = ZDB2RowMagic);
end;

function TZDB2Row.Field_Is_Null(Index: Integer): Boolean;
begin
  if (Index < 0) or (Index >= FHeader.FieldCount) then
      exit(True);
  if Length(FNullMap) * 8 <= Index then
      exit(True);
  Result := (FNullMap[Index shr 3] and (1 shl (Index and 7))) <> 0;
end;

function TZDB2Row.Read_Header(const Fields: TZDB2FieldDefArray;
  out Error_Text: string): Boolean;
var
  bmp: Integer;
begin
  Error_Text := '';
  if Length(Fields) > 0 then
      bmp := ZDB2NullBitmapSize(Length(Fields))
  else
      bmp := 0;
  Result := Fetch_Prefix(bmp, Error_Text);
  { A schema in hand means the caller knows the shape it wants; a mismatch here
    is a schema/format problem and must be reported, not papered over. }
  if Result and (Length(Fields) > 0) and (FHeader.FieldCount <> Length(Fields)) then
    begin
      Error_Text := Format('row has %d fields, schema has %d',
        [FHeader.FieldCount, Length(Fields)]);
      Result := False;
    end;
end;

function TZDB2Row.Read_Values(const Fields: TZDB2FieldDefArray;
  out Values: TZDB2ValueArray; out Error_Text: string): Boolean;
var
  m: TMS64;
  body: TBytes;
  payload: TBytes;
  hdr: TZDB2RowHeader;
  got: Integer;
begin
  Result := False;
  SetLength(Values, 0);
  Error_Text := '';
  if Length(Fields) = 0 then
    begin
      Error_Text := 'decode without a schema';
      exit;
    end;

  if not Read_Header(Fields, Error_Text) then
      exit;

  { One IO for the whole body, sized from the header we just read. }
  m := TMS64.Create;
  try
    try
      if not Get_Position_Data(m, 0, SizeOf(Int64) + ZDB2RowHeaderSize + FHeader.PayloadSize) then
        begin
          Error_Text := 'row payload read failed';
          exit;
        end;
    except
      on e: Exception do
        begin
          Error_Text := 'row payload read raised: ' + e.Message;
          exit;
        end;
    end;
    if m.Size < SizeOf(Int64) + ZDB2RowHeaderSize then
      begin
        Error_Text := 'row payload is truncated';
        exit;
      end;
    got := Integer(m.Size - SizeOf(Int64));
    SetLength(body, got);
    m.Position := SizeOf(Int64);
    if got > 0 then
        m.ReadPtr(@body[0], got);
  finally
    DisposeObject(m);
  end;

  if Length(body) < ZDB2RowHeaderSize + FHeader.PayloadSize then
    begin
      Error_Text := Format('row body is %d bytes, header promises %d',
        [Length(body), ZDB2RowHeaderSize + FHeader.PayloadSize]);
      exit;
    end;

  SetLength(payload, FHeader.PayloadSize);
  if FHeader.PayloadSize > 0 then
      Move(body[ZDB2RowHeaderSize], payload[0], FHeader.PayloadSize);

  hdr := FHeader;
  Result := ZDB2DecodeRow(Fields, payload, hdr, Values, Error_Text);
  if Result then
    begin
      { Reading is also a chance to refresh the cache; the body was complete, so
        the external header written at the next flush will be precise. }
      FHeader := hdr;
      FBody_Complete := True;
    end;
end;

function TZDB2Row.Decode_Buffered(const Data: TBytes;
  const Fields: TZDB2FieldDefArray; out Values: TZDB2ValueArray;
  out Error_Text: string): Boolean;
var
  hdr: TZDB2RowHeader;
  payload: TBytes;
  body: TBytes;
begin
  Result := False;
  SetLength(Values, 0);
  Error_Text := '';
  if Length(Fields) = 0 then
    begin
      Error_Text := 'decode without a schema';
      exit;
    end;
  if Length(Data) < SizeOf(Int64) + ZDB2RowHeaderSize then
    begin
      Error_Text := 'row buffer is truncated';
      exit;
    end;

  SetLength(body, Length(Data) - SizeOf(Int64));
  Move(Data[SizeOf(Int64)], body[0], Length(body));
  Move(body[0], hdr, ZDB2RowHeaderSize);
  if not ZDB2RowHeader_IsValid(hdr) then
    begin
      Error_Text := 'row buffer carries an invalid header';
      exit;
    end;
  if Length(body) < ZDB2RowHeaderSize + hdr.PayloadSize then
    begin
      Error_Text := Format('row body is %d bytes, header promises %d',
        [Length(body), ZDB2RowHeaderSize + hdr.PayloadSize]);
      exit;
    end;
  if hdr.FieldCount <> Length(Fields) then
    begin
      Error_Text := Format('row has %d fields, schema has %d',
        [hdr.FieldCount, Length(Fields)]);
      exit;
    end;

  SetLength(payload, hdr.PayloadSize);
  if hdr.PayloadSize > 0 then
      Move(body[ZDB2RowHeaderSize], payload[0], hdr.PayloadSize);

  Result := ZDB2DecodeRow(Fields, payload, hdr, Values, Error_Text);
  if Result then
    begin
      FHeader := hdr;
      Cache_Prefix(body, Error_Text);
      FBody_Complete := True;
    end;
end;

{ ------------------------------------------------------------ TZDB2Row write }

function TZDB2Row.Store_Row(const Fields: TZDB2FieldDefArray;
  const Values: TZDB2ValueArray; TableID: Int64; RowVersion: Integer;
  out Error_Text: string): Boolean;
var
  hdr: TZDB2RowHeader;
  body: TBytes;
  ms: TMS64;
begin
  Result := False;
  Error_Text := '';
  if Sequence_ID <= 0 then
    begin
      { Storing a row without an id would make Lite treat the next write as an
        append of a new object and the id pool would disagree with the file. }
      Error_Text := 'row has no sequence id; create it through TZDB2_Lite.Create_Lite_Data';
      exit;
    end;

  ms := nil;
  if not Encode_Row_Body(Fields, Values, TableID, RowVersion, hdr, body, ms, Error_Text) then
      exit;

  { Encode_To_ZDB2_Data prepends the 8 byte Sequence_ID and takes ownership of
    ms (AutoFree_), Save_And_Free_Data takes ownership of the result. Nothing to
    free on either path, including failure. }
  try
    if not Save_And_Free_Data(Encode_To_ZDB2_Data(ms, True)) then
      begin
        Error_Text := 'ZDB2 refused to store the row';
        exit;
      end;
  except
    on e: Exception do
      begin
        Error_Text := 'ZDB2 store raised: ' + e.Message;
        exit;
      end;
  end;

  { Cache from the exact bytes we just wrote, so a flush right after an insert
    writes a correct external header without any read. }
  Cache_Prefix(body, Error_Text);
  FBody_Complete := True;
  Error_Text := '';
  Result := True;
end;

function TZDB2Row.Store_Row_Async(const Fields: TZDB2FieldDefArray;
  const Values: TZDB2ValueArray; TableID: Int64; RowVersion: Integer;
  out Error_Text: string): Boolean;
var
  hdr: TZDB2RowHeader;
  body: TBytes;
  ms: TMS64;
  data: TMem64;
begin
  Result := False;
  Error_Text := '';
  if Sequence_ID <= 0 then
    begin
      Error_Text := 'row has no sequence id; create it through TZDB2_Lite.Create_Lite_Data';
      exit;
    end;

  ms := nil;
  if not Encode_Row_Body(Fields, Values, TableID, RowVersion, hdr, body, ms, Error_Text) then
      exit;

  data := Encode_To_ZDB2_Data(ms, True);
  if data = nil then
    begin
      Error_Text := 'row body could not be wrapped for the engine';
      exit;
    end;

  { Fire and forget by design: the IO thread assigns the block id and calls
    Do_Async_Save_Result. Nothing here waits, which is the whole point - the
    synchronous path costs one IO round trip per row. A save that fails later
    shows up as a row with no block id, so the caller verifies after the flush. }
  Async_Save_And_Free_Data(data);

  Cache_Prefix(body, Error_Text);
  FBody_Complete := True;
  Error_Text := '';
  Result := True;
end;

function TZDB2Row.Encode_Row_Body(const Fields: TZDB2FieldDefArray;
  const Values: TZDB2ValueArray; TableID: Int64; RowVersion: Integer;
  out Hdr: TZDB2RowHeader; out Body: TBytes; out Payload_Stream: TMS64;
  out Error_Text: string): Boolean;
var
  payload: TBytes;
begin
  Result := False;
  Payload_Stream := nil;
  SetLength(Body, 0);
  Error_Text := '';

  FillChar(Hdr, SizeOf(Hdr), 0);
  if not ZDB2EncodeRow(Fields, Values, Hdr, payload, Error_Text) then
      exit;

  Hdr.RowID := Sequence_ID;
  Hdr.TableID := TableID;
  Hdr.RowVersion := RowVersion;

  SetLength(Body, ZDB2RowHeaderSize + Length(payload));
  Move(Hdr, Body[0], ZDB2RowHeaderSize);
  if Length(payload) > 0 then
      Move(payload[0], Body[ZDB2RowHeaderSize], Length(payload));

  Payload_Stream := TMS64.Create;
  try
    if Length(Body) > 0 then
        Payload_Stream.WritePtr(@Body[0], Length(Body));
  except
    DisposeObject(Payload_Stream);
    Payload_Stream := nil;
    Error_Text := 'row body could not be assembled';
    exit;
  end;
  Result := True;
end;

function TZDB2Row.Set_Delete_Flag(Value: Boolean; out Error_Text: string): Boolean;
var
  hdr: TZDB2RowHeader;
  flags: Word;
begin
  hdr := FHeader;
  ZDB2RowHeader_SetDeleted(hdr, Value);
  flags := hdr.Flags;
  { Offset 6 is Flags in the row header layout; see ZDB2RowHeader. }
  Result := Patch_Header_Field(6, SizeOf(Word), flags, Error_Text);
  if Result then
      FHeader.Flags := flags;
end;

function TZDB2Row.Set_Row_Version(Value: Integer; out Error_Text: string): Boolean;
var
  ver: Integer;
begin
  ver := Value;
  { Offset 36 is RowVersion; the checksum covers the payload, not the header, so
    bumping it can never invalidate the row. }
  Result := Patch_Header_Field(36, SizeOf(Integer), ver, Error_Text);
  if Result then
      FHeader.RowVersion := ver;
end;

{ ------------------------------------------------------------ TZDB2Row hooks }

function TZDB2Row.Decode_From_ZDB2_Data(Data_Source: TMem64; Update_: Boolean): TMS64;
var
  buf: TBytes;
  avail: Integer;
  err: string;
begin
  Result := inherited Decode_From_ZDB2_Data(Data_Source, Update_);
  { After the inherited call the stream sits right after the 8 byte Lite id, no
    matter whether the id was consumed (Update_=True) or skipped. }
  avail := Integer(Data_Source.Size - Data_Source.Position);
  if (avail <= 0) or (Data_Source.Size < SizeOf(Int64)) then
    begin
      Reset_Cache;
      exit;
    end;
  SetLength(buf, avail);
  Data_Source.ReadPtr(@buf[0], avail);
  if not Cache_Prefix(buf, err) then
      Reset_Cache
  else if Length(buf) < ZDB2RowHeaderSize + FHeader.PayloadSize then
      { A partial body (position scan) parsed its header but must not claim the
        payload is there. }
      FBody_Complete := False;
end;

procedure TZDB2Row.Encode_External_Header_Data(Data_Source: TMem64);
var
  bmp: Integer;
begin
  { The base contract is an 8 byte Sequence_ID in front; keep it, then append
    header + bitmap so a reopen can rebuild the index without body reads. }
  inherited Encode_External_Header_Data(Data_Source);
  if not FHeader_Loaded then
      exit;
  bmp := ZDB2NullBitmapSize(FHeader.FieldCount);
  Data_Source.WritePtr(@FHeader, ZDB2RowHeaderSize);
  if (bmp > 0) and (Length(FNullMap) >= bmp) then
      Data_Source.WritePtr(@FNullMap[0], bmp);
end;

procedure TZDB2Row.Decode_External_Header_Data(Data_Source: TMem64);
var
  buf: TBytes;
  avail: Integer;
  err: string;
begin
  inherited Decode_External_Header_Data(Data_Source);
  avail := Integer(Data_Source.Size - Data_Source.Position);
  if avail < ZDB2RowHeaderSize then
    begin
      { Legacy record written before this layer existed: id only. The table
        layer sees Header_Loaded=False and falls back to a body scan. The id
        itself was already restored by the inherited call. }
      Reset_Cache;
      exit;
    end;
  SetLength(buf, avail);
  Data_Source.ReadPtr(@buf[0], avail);
  if not Cache_Prefix(buf, err) then
      Reset_Cache;
end;

end.

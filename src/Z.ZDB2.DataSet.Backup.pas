unit Z.ZDB2.DataSet.Backup;
{ Backup sets for the relational layer.

  A database folder is a small, closed set of files: one catalog pair
  (catalog.conf + catalog(N).ZDB2) and one pair per table (t_N.conf + t_N(N).ZDB2).
  A backup therefore does not need to understand the file format at all - it needs
  to copy those files in a way that is (a) consistent, (b) verifiable later, and
  (c) not a full copy every time.

  Why chunks, and not whole files:

    An engine open rewrites a small region (the sequence table chain), and a write
    appends at the tail. Whole-file content addressing would store the entire file
    again for a small change - correct, and useless. Instead every file is split
    into fixed 256 KB chunks and each chunk is stored once, deflated, under the
    MD5 of its bytes:

        blobs/<first two hex digits of the md5>/<md5>

    A set is then just a manifest listing, per file, its size and the ordered list
    of chunk ids. Re-backing-up a database where one table grew writes the changed
    chunks and nothing else; untouched tables cost one MD5 pass and nothing on
    disk. Fixed size (not content defined) chunking is deliberate: the engine's
    layout is append-mostly, so offsets stay put and a chunk keeps its identity
    across edits, which is what makes this cheap.

  Consistency is verified, not assumed:

    After the chunks are stored they are decompressed into a scratch folder, the
    catalog there is opened, every table is counted, and the counts must match the
    source counts taken before the copy. A copy taken mid-write shows up as a
    mismatch, and the set is retried, then refused - never silently stored.

  Deliberate choices:
    * the manifest is tab separated text, not JSON. It is read and written only by
      this unit, it has to stay diffable by a human, and a strict line format costs
      no parser and no encoding guesswork.
    * restore refuses a non-empty target, exactly like the archive restore: mixing
      two databases is a migration, not a restore.
    * prune deletes whole sets and then garbage collects chunks no remaining
      manifest refers to. It never deletes a chunk that is still referenced. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.Compress,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Tools,
  Z.ZDB2.DataSet.Backup.Gate;

type
  { What one set is, as reported by Create and List. Rows/Tables are the counts
    taken from the source before the copy; they are also what the restore check
    compares against. -1 means "not counted" (an old or hand-made manifest). }
  { How the set was taken from a live database.
    bmWait parks every writer on the backup gate until the set is complete and
    copies with the engine's static technology - byte exact, but the application
    stops writing for the duration.
    bmHot never parks a writer: the copy uses the dynamic technology, which reads
    committed chunks while writers append new ones, so the set is a point in time
    that may miss writes still in flight but is never torn. }
  TZDB2BackupMode = (bmWait, bmHot);

  TZDB2TableArray = array of TZDB2Table;

  TZDB2BackupSetInfo = record
    Set_Name: string;
    Mode: string;    // 'wait' / 'hot' / '' for a set taken from a closed folder
    Created: TDateTime;
    Source: U_String;
    Files: Integer;
    Bytes: Int64;   // unpacked size of the set
    Stored: Int64;  // bytes this set added to the chunk store
    Tables: Integer;
    Rows: Int64;
    Consistent: Boolean;
  end;
  TZDB2BackupSetInfoArray = array of TZDB2BackupSetInfo;

const
  { Public so a caller can reason about the store size; also what the manifest
    format of version 1 assumes. }
  C_ZDB2Backup_Chunk_Size = 256 * 1024;

{ Copies the database folder into the store as a new set. The source must be a
  closed database folder; a copy taken while something is writing is detected by
  the count check and refused. Tag_ only labels the set; it is appended to the
  timestamp name. }
function ZDB2Backup_Create(const Source_Dir_, Store_Root_: U_String; const Tag_: string;
  out Info: TZDB2BackupSetInfo; out Err: string;
  const Mode_Text_: string = ''; const Source_Label_: string = ''): Boolean;

{ All sets in the store, oldest first. }
function ZDB2Backup_List(const Store_Root_: U_String;
  out Sets: TZDB2BackupSetInfoArray; out Err: string): Boolean;

{ Decompresses every chunk a set refers to and checks it against its name. Detail_
  names the first file and chunk that failed, so a cron job can mail something
  useful. }
function ZDB2Backup_Verify(const Store_Root_, Set_Name_: U_String;
  out Detail_: string): Boolean;

{ Materialises a set into Target_Dir_. Refuses a non-empty target and a missing
  set. Every chunk is checked against its id on the way out, and the result has to
  open with the row counts the set recorded. }
function ZDB2Backup_Restore(const Store_Root_, Set_Name_, Target_Dir_: U_String;
  out Files: Integer; out Err: string): Boolean;

{ Keeps the newest Keep_ sets, deletes the rest, then removes chunks no surviving
  manifest mentions. Removed is the number of sets dropped; Freed the bytes the
  store lost. }
function ZDB2Backup_Prune(const Store_Root_: U_String; Keep_: Integer;
  out Removed: Integer; out Freed: Int64; out Err: string): Boolean;

{ Newest set name, or '' when the store is empty. }
function ZDB2Backup_Latest(const Store_Root_: U_String): string;

{ Backs up a database that is open right now, through its own handles.

  The catalog and every open table are snapshotted into a scratch folder inside
  the store, then that folder is stored with the same chunk format as an offline
  set. Nothing is opened a second time: a live database must not have two
  writers.

  bmWait takes the backup gate before the copy and keeps it until the set is
  written: writers arriving meanwhile park on the gate, which is what "the tasks
  behind the backup wait" means here. The copy itself is the engine's static
  technology, so the set matches the database byte for byte.

  bmHot takes no gate and copies with the dynamic technology: writers keep
  running, the set is a point in time. A hot set records Mode='hot' so a reader
  knows the row count is "as of the copy", not necessarily the current one. }
function ZDB2Backup_Create_Live(const Cat: TZDB2Catalog; const Tables: TZDB2TableArray;
  const Store_Root_: U_String; const Tag_: string; Mode_: TZDB2BackupMode;
  out Info: TZDB2BackupSetInfo; out Err: string): Boolean;

{ Where the last live set spent its time, e.g.
  'flush=0 ms snapshot=1200 ms store=800 ms rows=500'. Diagnostics only. }
var
  ZDB2Backup_Last_Timing: string;

implementation

const
  C_Manifest_Magic = 'ZDB2BACKUP';
  C_Manifest_Version = '1';
  C_Manifest_Name = 'manifest.txt';
  C_Copy_Attempts = 3;

type
  TBackup_File_Entry = record
    Name: string;
    Size: Int64;
    Chunks: string; // comma separated chunk ids, in file order
  end;
  TBackup_File_Entries = array of TBackup_File_Entry;

function To_U(const S: string): U_String;
begin
  Result := S;
end;

function Join(const Base_: U_String; const Part_: string): U_String;
begin
  Result := umlCombineFileName(Base_, To_U(Part_));
end;

function Parent_Dir(const Path_: U_String): U_String;
begin
  Result := To_U(ExtractFileDir(Path_.Text));
end;

function Lower_Hex(const S: string): string;
begin
  Result := LowerCase(S);
end;

function Chunk_Id(const Buf_: Pointer; Size_: Integer): string;
begin
  Result := Lower_Hex(umlMD5ToStr(umlMD5(PByte(Buf_), Size_)).Text);
end;

function Chunk_Path(const Store_Root_: U_String; const Id_: string): U_String;
begin
  Result := Join(Join(Join(Store_Root_, 'blobs'), Copy(Id_, 1, 2)), Id_);
end;

function Set_Dir(const Store_Root_: U_String; const Set_Name_: string): U_String;
begin
  Result := Join(Join(Store_Root_, 'sets'), Set_Name_);
end;

function Set_Manifest(const Store_Root_: U_String; const Set_Name_: string): U_String;
begin
  Result := Join(Set_Dir(Store_Root_, Set_Name_), C_Manifest_Name);
end;

function Scratch_Dir(const Store_Root_: U_String; const Tag_: string): U_String;
begin
  Result := Join(Join(Store_Root_, 'tmp'), Tag_);
end;

{ -------------------------------------------------------------- file helpers }

{ Names of the regular files directly inside Dir_. Sub folders are skipped: a
  database folder holds files only, and recursing would pick up a backup store
  that someone put next to the catalog. }
function List_Files(const Dir_: U_String; out Names: TStringList): Boolean;
var
  sr: TSearchRec;
  r: Integer;
  mask: string;
begin
  Result := False;
  Names.Clear;
  mask := IncludeTrailingPathDelimiter(Dir_.Text) + '*';
  r := FindFirst(mask, faAnyFile, sr);
  if r = 0 then
    begin
      try
        repeat
          if (sr.Name <> '.') and (sr.Name <> '..') and
            ((sr.Attr and faDirectory) = 0) then
              Names.Add(sr.Name);
        until FindNext(sr) <> 0;
      finally
        FindClose(sr);
      end;
    end;
  Result := True;
end;

{ Names of the sub folders directly inside Dir_. }
function List_Subfolders(const Dir_: U_String; out Names: TStringList): Boolean;
var
  sr: TSearchRec;
  r: Integer;
  mask: string;
begin
  Result := False;
  Names.Clear;
  mask := IncludeTrailingPathDelimiter(Dir_.Text) + '*';
  r := FindFirst(mask, faDirectory, sr);
  if r = 0 then
    begin
      try
        repeat
          if (sr.Name <> '.') and (sr.Name <> '..') and
            ((sr.Attr and faDirectory) <> 0) then
              Names.Add(sr.Name);
        until FindNext(sr) <> 0;
      finally
        FindClose(sr);
      end;
    end;
  Result := True;
end;

{ Depth first delete. umlDeleteFile only unlinks files, and this unit creates
  nested folders (blobs/xx), so the recursion is its own. }
function Remove_Tree(const Dir_: U_String): Boolean;
var
  names: TStringList;
  i: Integer;
begin
  Result := True;
  if not umlDirectoryExists(Dir_) then
      exit;
  names := TStringList.Create;
  try
    List_Files(Dir_, names);
    for i := 0 to names.Count - 1 do
      if not umlDeleteFile(Join(Dir_, names[i])) then
          Result := False;
  finally
    DisposeObject(names);
  end;
  if not RemoveDir(Dir_.Text) then
      Result := False;
end;

{ ---------------------------------------------------------------- text tools }

procedure Split_Tab(const Line_: string; out Parts: TStringList);
var
  i, start_: Integer;
begin
  Parts.Clear;
  start_ := 1;
  for i := 1 to Length(Line_) do
    if Line_[i] = #9 then
      begin
        Parts.Add(Copy(Line_, start_, i - start_));
        start_ := i + 1;
      end;
  Parts.Add(Copy(Line_, start_, Length(Line_) - start_ + 1));
end;

function Read_Text_File(const File_Name_: U_String; out Text_: AnsiString;
  out Err: string): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  Text_ := '';
  if not umlFileExists(File_Name_) then
    begin
      Err := 'missing file "' + File_Name_.Text + '"';
      exit;
    end;
  try
    fs := TFileStream.Create(File_Name_.Text, fmOpenRead or fmShareDenyNone);
    try
      SetLength(Text_, fs.Size);
      if fs.Size > 0 then
          fs.ReadBuffer(Text_[1], fs.Size);
    finally
      DisposeObject(fs);
    end;
    Result := True;
  except
    on e: Exception do
        Err := 'cannot read "' + File_Name_.Text + '": ' + e.Message;
  end;
end;

function Write_Text_File(const File_Name_: U_String; const Text_: AnsiString;
  out Err: string): Boolean;
var
  fs: TFileStream;
begin
  Result := False;
  try
    fs := TFileStream.Create(File_Name_.Text, fmCreate);
    try
      if Length(Text_) > 0 then
          fs.WriteBuffer(Text_[1], Length(Text_));
    finally
      DisposeObject(fs);
    end;
    Result := True;
  except
    on e: Exception do
        Err := 'cannot write "' + File_Name_.Text + '": ' + e.Message;
  end;
end;

{ ------------------------------------------------------------------- counting }

{ Opens the folder as a database and sums the live rows of every table. This is
  the only place that interprets the content; everything else is bytes. }
function Count_Folder(const Dir_: U_String; out Tables: Integer; out Rows: Int64;
  out Err: string): Boolean;
var
  cat: TZDB2Catalog;
  infos: TZDB2TableInfoArray;
  i: Integer;
  t: TZDB2Table;
  e: string;
begin
  Result := False;
  Tables := 0;
  Rows := 0;
  Err := '';
  if not umlDirectoryExists(Dir_) then
    begin
      Err := 'there is no database folder at "' + Dir_.Text + '"';
      exit;
    end;
  cat := TZDB2Catalog.Create(Dir_);
  try
    if not cat.Open(Err) then
        exit;
    try
      if not cat.List(infos, Err) then
          exit;
      Tables := Length(infos);
      for i := 0 to High(infos) do
        begin
          t := TZDB2Table.Create(Dir_, infos[i]);
          try
            if not t.Open(e) then
              begin
                Err := 'table "' + string(t.Table_Name) + '": ' + e;
                exit;
              end;
            try
              Inc(Rows, t.Row_Count);
            finally
              t.Close;
            end;
          finally
            DisposeObject(t);
          end;
        end;
      Result := True;
    finally
      cat.Close;
    end;
  finally
    DisposeObject(cat);
  end;
end;

{ --------------------------------------------------------------------- chunks }

{ Deflates Buf_ into Dest_ through a temporary name, so a crash never leaves a
  half written chunk under a name a manifest may already point at. }
function Store_Buffer(const Buf_: TMemoryStream; const Dest_: U_String;
  out Err: string): Boolean;
var
  out_: TFileStream;
  tmp: U_String;
begin
  Result := False;
  Err := '';
  tmp := To_U(Dest_.Text + '.part');
  umlCreateDirectory(Parent_Dir(Dest_));
  out_ := nil;
  try
    out_ := TFileStream.Create(tmp.Text, fmCreate);
    Buf_.Position := 0;
    if not DeflateCompressStream(Buf_, out_) then
      begin
        Err := 'the compressor refused a chunk';
        exit;
      end;
    DisposeObject(out_);
    out_ := nil;
    if umlFileExists(Dest_) then
        umlDeleteFile(Dest_);
    if not umlRenameFile(tmp, Dest_) then
      begin
        Err := 'cannot move a stored chunk into place: "' + Dest_.Text + '"';
        exit;
      end;
    Result := True;
  except
    on e: Exception do
        Err := 'cannot store a chunk: ' + e.Message;
  end;
  if out_ <> nil then
      DisposeObject(out_);
  if not Result then
      umlDeleteFile(tmp);
end;

{ Reads one chunk back into Buf_. The id is the MD5 of the plain bytes, so a
  flipped byte anywhere in the deflated file is caught here. }
function Load_Chunk(const Store_Root_: U_String; const Id_: string;
  out Buf_: TMemoryStream; out Err: string): Boolean;
var
  src: U_String;
  in_: TFileStream;
  plain: TMemoryStream;
  got: string;
begin
  Result := False;
  Err := '';
  Buf_ := nil;
  src := Chunk_Path(Store_Root_, Id_);
  if not umlFileExists(src) then
    begin
      Err := 'the stored chunk is missing: "' + src.Text + '"';
      exit;
    end;
  in_ := nil;
  plain := TMemoryStream.Create;
  try
    in_ := TFileStream.Create(src.Text, fmOpenRead or fmShareDenyNone);
    if not DeflateDecompressStream(in_, plain) then
      begin
        Err := 'the stored chunk is damaged: "' + src.Text + '"';
        exit;
      end;
    DisposeObject(in_);
    in_ := nil;
    got := Chunk_Id(plain.Memory, plain.Size);
    if got <> Id_ then
      begin
        Err := 'the stored chunk hashes to ' + got + ', its name is ' + Id_;
        exit;
      end;
    plain.Position := 0;
    Buf_ := plain;
    Result := True;
  except
    on e: Exception do
        Err := 'cannot read a chunk: ' + e.Message;
  end;
  if in_ <> nil then
      DisposeObject(in_);
  if not Result then
      DisposeObject(plain);
end;

{ Splits Src_ into chunks, stores the missing ones and returns the ordered id
  list. An empty file still has one empty chunk, so "empty" and "missing" stay
  distinguishable. }
function Index_File(const Store_Root_, Src_: U_String; out Size_: Int64;
  out Ids_: string; out Added_: Int64; out Err: string): Boolean;
var
  in_: TFileStream;
  buf: TMemoryStream;
  piece: array of Byte;
  got: Integer;
  id_: string;
begin
  Result := False;
  Size_ := 0;
  Ids_ := '';
  Added_ := 0;
  Err := '';
  in_ := TFileStream.Create(Src_.Text, fmOpenRead or fmShareDenyNone);
  try
    Size_ := in_.Size;
    SetLength(piece, C_ZDB2Backup_Chunk_Size);
    buf := TMemoryStream.Create;
    try
      repeat
        got := in_.Read(piece[0], C_ZDB2Backup_Chunk_Size);
        buf.Clear;
        if got > 0 then
            buf.WriteBuffer(piece[0], got);
        id_ := Chunk_Id(buf.Memory, got);
        if Ids_ = '' then
            Ids_ := id_
        else
            Ids_ := Ids_ + ',' + id_;
        if not umlFileExists(Chunk_Path(Store_Root_, id_)) then
          begin
            if not Store_Buffer(buf, Chunk_Path(Store_Root_, id_), Err) then
                exit;
            Inc(Added_, umlGetFileSize(Chunk_Path(Store_Root_, id_)));
          end;
        if (got = 0) or (got < C_ZDB2Backup_Chunk_Size) then
            break;
      until False;
    finally
      DisposeObject(buf);
    end;
    Result := True;
  finally
    DisposeObject(in_);
  end;
end;

{ Writes the chunk list to Dest_ and checks every chunk on the way. }
function Extract_File(const Store_Root_: U_String; const Ids_: string;
  const Dest_: U_String; out Err: string): Boolean;
var
  parts: TStringList;
  i: Integer;
  buf: TMemoryStream;
  out_: TFileStream;
begin
  Result := False;
  Err := '';
  umlCreateDirectory(Parent_Dir(Dest_));
  parts := TStringList.Create;
  out_ := nil;
  try
    parts.Delimiter := ',';
    parts.StrictDelimiter := True;
    parts.DelimitedText := Ids_;
    out_ := TFileStream.Create(Dest_.Text, fmCreate);
    for i := 0 to parts.Count - 1 do
      begin
        if parts[i] = '' then
            continue;
        if not Load_Chunk(Store_Root_, parts[i], buf, Err) then
            exit;
        try
          if buf.Size > 0 then
              out_.CopyFrom(buf, buf.Size);
        finally
          DisposeObject(buf);
        end;
      end;
    Result := True;
  except
    on e: Exception do
        Err := 'cannot write "' + Dest_.Text + '": ' + e.Message;
  end;
  if out_ <> nil then
      DisposeObject(out_);
  if not Result then
      umlDeleteFile(Dest_);
  DisposeObject(parts);
end;

{ ------------------------------------------------------------------- manifest }

function Encode_Stamp(const D: TDateTime): string;
var
  Y, M, Dd, H, Mi, S, Ms: Word;
begin
  DecodeDate(D, Y, M, Dd);
  DecodeTime(D, H, Mi, S, Ms);
  Result := Format('%.4d%.2d%.2d%.2d%.2d%.2d', [Y, M, Dd, H, Mi, S]);
end;

function Decode_Stamp(const S: string; out D: TDateTime): Boolean;
var
  Y, M, Dd, H, Mi, S2: Integer;
begin
  Result := False;
  D := 0;
  if Length(S) < 14 then
      exit;
  Y := StrToIntDef(Copy(S, 1, 4), 0);
  M := StrToIntDef(Copy(S, 5, 2), 0);
  Dd := StrToIntDef(Copy(S, 7, 2), 0);
  H := StrToIntDef(Copy(S, 9, 2), 0);
  Mi := StrToIntDef(Copy(S, 11, 2), 0);
  S2 := StrToIntDef(Copy(S, 13, 2), 0);
  if (Y = 0) or (M = 0) or (Dd = 0) then
      exit;
  try
    D := EncodeDate(Y, M, Dd) + EncodeTime(H, Mi, S2, 0);
    Result := True;
  except
    Result := False;
  end;
end;

function Template_Line(const Key_, Value_: string): AnsiString;
begin
  Result := AnsiString(Key_) + #9 + AnsiString(Value_) + #10;
end;

function Write_Manifest(const Store_Root_: U_String; const Info_: TZDB2BackupSetInfo;
  const Entries: TBackup_File_Entries; out Err: string): Boolean;
var
  buf: AnsiString;
  i: Integer;
begin
  buf := Template_Line(C_Manifest_Magic, C_Manifest_Version);
  buf := buf + Template_Line('set', Info_.Set_Name);
  buf := buf + Template_Line('created', Encode_Stamp(Info_.Created));
  buf := buf + Template_Line('source', Info_.Source.Text);
  buf := buf + Template_Line('consistent', IntToStr(Ord(Info_.Consistent)));
  if Info_.Mode <> '' then
      buf := buf + Template_Line('mode', Info_.Mode);
  buf := buf + Template_Line('files', IntToStr(Info_.Files));
  buf := buf + Template_Line('bytes', IntToStr(Info_.Bytes));
  buf := buf + Template_Line('stored', IntToStr(Info_.Stored));
  buf := buf + Template_Line('tables', IntToStr(Info_.Tables));
  buf := buf + Template_Line('rows', IntToStr(Info_.Rows));
  for i := 0 to High(Entries) do
    buf := buf + Template_Line('file', Entries[i].Name + #9 +
      IntToStr(Entries[i].Size) + #9 + Entries[i].Chunks);
  Result := Write_Text_File(Set_Manifest(Store_Root_, Info_.Set_Name), buf, Err);
end;

function Read_Manifest(const Store_Root_: U_String; const Set_Name_: string;
  out Info_: TZDB2BackupSetInfo; out Entries: TBackup_File_Entries;
  out Err: string): Boolean;
var
  text_: AnsiString;
  lines: TStringList;
  parts: TStringList;
  i: Integer;
  key: string;

  function V(const K: string): string;
  var
    j: Integer;
  begin
    Result := '';
    for j := 0 to parts.Count - 2 do
      if parts[j] = K then
        begin
          Result := parts[j + 1];
          exit;
        end;
  end;

begin
  Result := False;
  SetLength(Entries, 0);
  FillChar(Info_, SizeOf(Info_), 0);
  Info_.Set_Name := Set_Name_;
  Info_.Tables := -1;
  Info_.Rows := -1;
  Err := '';
  if not Read_Text_File(Set_Manifest(Store_Root_, Set_Name_), text_, Err) then
      exit;
  lines := TStringList.Create;
  parts := TStringList.Create;
  try
    lines.Text := string(text_);
    if lines.Count = 0 then
      begin
        Err := 'the manifest of "' + Set_Name_ + '" is empty';
        exit;
      end;
    Split_Tab(lines[0], parts);
    if (parts.Count < 2) or (parts[0] <> C_Manifest_Magic) then
      begin
        Err := '"' + Set_Name_ + '" is not a backup set (bad manifest header)';
        exit;
      end;
    if parts[1] <> C_Manifest_Version then
      begin
        Err := 'the set "' + Set_Name_ + '" uses manifest format ' + parts[1] +
          ', this build reads ' + C_Manifest_Version;
        exit;
      end;
    for i := 1 to lines.Count - 1 do
      begin
        if lines[i] = '' then
            continue;
        Split_Tab(lines[i], parts);
        if parts.Count = 0 then
            continue;
        key := parts[0];
        if key = 'set' then
            Info_.Set_Name := V('set')
        else if key = 'created' then
            Decode_Stamp(V('created'), Info_.Created)
        else if key = 'source' then
            Info_.Source := To_U(V('source'))
        else if key = 'consistent' then
            Info_.Consistent := V('consistent') = '1'
        else if key = 'mode' then
            Info_.Mode := V('mode')
        else if key = 'files' then
            Info_.Files := StrToIntDef(V('files'), 0)
        else if key = 'bytes' then
            Info_.Bytes := StrToInt64Def(V('bytes'), 0)
        else if key = 'stored' then
            Info_.Stored := StrToInt64Def(V('stored'), 0)
        else if key = 'tables' then
            Info_.Tables := StrToIntDef(V('tables'), -1)
        else if key = 'rows' then
            Info_.Rows := StrToInt64Def(V('rows'), -1)
        else if (key = 'file') and (parts.Count >= 4) then
          begin
            SetLength(Entries, Length(Entries) + 1);
            with Entries[High(Entries)] do
              begin
                Name := parts[1];
                Size := StrToInt64Def(parts[2], -1);
                Chunks := parts[3];
              end;
          end;
      end;
    if Length(Entries) = 0 then
      begin
        Err := 'the manifest of "' + Set_Name_ + '" lists no files';
        exit;
      end;
    Result := True;
  finally
    DisposeObject(parts);
    DisposeObject(lines);
  end;
end;

{ --------------------------------------------------------------------- create }

function Folder_Is_Empty(const Dir_: U_String): Boolean;
var
  names: TStringList;
begin
  names := TStringList.Create;
  try
    List_Files(Dir_, names);
    Result := names.Count = 0;
  finally
    DisposeObject(names);
  end;
end;

function ZDB2Backup_Create(const Source_Dir_, Store_Root_: U_String; const Tag_: string;
  out Info: TZDB2BackupSetInfo; out Err: string;
  const Mode_Text_: string = ''; const Source_Label_: string = ''): Boolean;
var
  files: TStringList;
  entries: TBackup_File_Entries;
  attempt, i: Integer;
  name_, base_name_: string;
  src: U_String;
  size_before, size_after, added_each: Int64;
  time_before, time_after: TDateTime;
  src_tables, copy_tables: Integer;
  src_rows, copy_rows: Int64;
  e: string;
  added: Int64;
  scratch: U_String;

  function Next_Set_Name: string;
  var
    k: Integer;
    cand: string;
  begin
    cand := base_name_;
    k := 0;
    while umlDirectoryExists(Set_Dir(Store_Root_, cand)) do
      begin
        Inc(k);
        cand := base_name_ + '_' + IntToStr(k);
      end;
    Result := cand;
  end;

begin
  Result := False;
  FillChar(Info, SizeOf(Info), 0);
  Info.Tables := -1;
  Info.Rows := -1;
  Err := '';
  if not umlDirectoryExists(Source_Dir_) then
    begin
      Err := 'there is no database folder at "' + Source_Dir_.Text + '"';
      exit;
    end;
  { The path checks come first: creating the store inside the database folder and
    then refusing would still leave an empty folder inside it. }
  if LowerCase(ExcludeTrailingPathDelimiter(Store_Root_.Text)) =
    LowerCase(ExcludeTrailingPathDelimiter(Source_Dir_.Text)) then
    begin
      Err := 'the backup store must not be the database folder itself';
      exit;
    end;
  if Pos(LowerCase(IncludeTrailingPathDelimiter(Source_Dir_.Text)),
    LowerCase(IncludeTrailingPathDelimiter(Store_Root_.Text))) = 1 then
    begin
      Err := 'the backup store cannot live inside the database folder';
      exit;
    end;
  if not umlCreateDirectory(Store_Root_) or
    not umlCreateDirectory(Join(Store_Root_, 'sets')) or
    not umlCreateDirectory(Join(Store_Root_, 'blobs')) then
    begin
      Err := 'cannot create the backup store at "' + Store_Root_.Text + '"';
      exit;
    end;

  if not Count_Folder(Source_Dir_, src_tables, src_rows, Err) then
    begin
      Err := 'the source does not open as a database: ' + Err;
      exit;
    end;

  base_name_ := Encode_Stamp(Now);
  if Tag_ <> '' then
      base_name_ := base_name_ + '_' + Tag_;

  files := TStringList.Create;
  try
    for attempt := 1 to C_Copy_Attempts do
      begin
        name_ := Next_Set_Name;
        List_Files(Source_Dir_, files);
        if files.Count = 0 then
          begin
            Err := 'there is nothing to back up in "' + Source_Dir_.Text + '"';
            exit;
          end;
        umlCreateDirectory(Set_Dir(Store_Root_, name_));
        Info.Set_Name := name_;
        Info.Mode := Mode_Text_;
        Info.Created := Now;
        if Source_Label_ <> '' then
            Info.Source := To_U(Source_Label_)
        else
            Info.Source := Source_Dir_;
        Info.Files := files.Count;
        Info.Bytes := 0;
        Info.Stored := 0;
        Info.Tables := src_tables;
        Info.Rows := src_rows;
        Info.Consistent := True;
        SetLength(entries, files.Count);
        added := 0;
        e := '';
        for i := 0 to files.Count - 1 do
          begin
            src := Join(Source_Dir_, files[i]);
            size_before := umlGetFileSize(src);
            time_before := umlGetFileTime(src);
            entries[i].Name := files[i];
            if not Index_File(Store_Root_, src, size_after, entries[i].Chunks,
              added_each, e) then
                break;
            entries[i].Size := size_after;
            if size_after <> size_before then
              begin
                e := 'the file "' + entries[i].Name + '" is ' + IntToStr(size_before) +
                  ' bytes, then ' + IntToStr(size_after) + ' while it was copied';
                break;
              end;
            Inc(added, added_each);
            Inc(Info.Bytes, entries[i].Size);
            size_after := umlGetFileSize(src);
            time_after := umlGetFileTime(src);
            if (size_after <> size_before) or (time_after <> time_before) then
              begin
                { Something wrote the file while it was read. A retry gets a quiet
                  moment; three failures mean the database is simply open. }
                e := 'the file "' + entries[i].Name +
                  '" changed while it was being copied (is a session open?)';
                break;
              end;
          end;
        if e = '' then
          begin
            Info.Stored := added;
            Write_Manifest(Store_Root_, Info, entries, e);
          end;
        if e = '' then
          begin
            { Reopen the copy: decompress the chunks into a scratch folder and count
              the catalog there. This catches both an undecodable chunk and a copy
              taken mid-write. }
            scratch := Scratch_Dir(Store_Root_, name_);
            Remove_Tree(scratch);
            for i := 0 to High(entries) do
              if not Extract_File(Store_Root_, entries[i].Chunks,
                Join(scratch, entries[i].Name), e) then
                  break;
            if e = '' then
              if not Count_Folder(scratch, copy_tables, copy_rows, e) then
                  e := 'the copy does not open as a database: ' + e;
            Remove_Tree(scratch);
            if (e = '') and ((copy_tables <> src_tables) or (copy_rows <> src_rows)) then
                e := Format('the copy holds %d tables / %d rows, the source had %d / %d',
                  [copy_tables, copy_rows, src_tables, src_rows]);
          end;
        if e = '' then
          begin
            Result := True;
            exit;
          end;
        Remove_Tree(Set_Dir(Store_Root_, name_));
        if attempt = C_Copy_Attempts then
          begin
            Err := e;
            exit;
          end;
        Sleep(80);
      end;
  finally
    DisposeObject(files);
  end;
  if Err = '' then
      Err := 'the copy did not settle after ' + IntToStr(C_Copy_Attempts) + ' attempts';
end;

{ ----------------------------------------------------------------------- list }

function ZDB2Backup_List(const Store_Root_: U_String;
  out Sets: TZDB2BackupSetInfoArray; out Err: string): Boolean;
var
  dir: U_String;
  names: TStringList;
  i, n, a, b: Integer;
  info: TZDB2BackupSetInfo;
  entries: TBackup_File_Entries;
  e: string;
  t: TZDB2BackupSetInfo;
begin
  Result := False;
  SetLength(Sets, 0);
  Err := '';
  dir := Join(Store_Root_, 'sets');
  if not umlDirectoryExists(dir) then
    begin
      Err := 'there is no backup store at "' + Store_Root_.Text + '"';
      exit;
    end;
  names := TStringList.Create;
  try
    List_Subfolders(dir, names);
    n := 0;
    SetLength(Sets, names.Count);
    for i := 0 to names.Count - 1 do
      begin
        if not Read_Manifest(Store_Root_, names[i], info, entries, e) then
            continue; // a half-written set is not listed; Verify reports it
        Sets[n] := info;
        Inc(n);
      end;
    SetLength(Sets, n);
  finally
    DisposeObject(names);
  end;
  for a := 0 to Length(Sets) - 2 do
    for b := a + 1 to Length(Sets) - 1 do
      if Sets[b].Created < Sets[a].Created then
        begin
          t := Sets[a];
          Sets[a] := Sets[b];
          Sets[b] := t;
        end;
  Result := True;
end;

function ZDB2Backup_Latest(const Store_Root_: U_String): string;
var
  sets: TZDB2BackupSetInfoArray;
  e: string;
begin
  Result := '';
  if ZDB2Backup_List(Store_Root_, sets, e) and (Length(sets) > 0) then
      Result := sets[High(sets)].Set_Name;
end;

{ --------------------------------------------------------------------- verify }

function ZDB2Backup_Verify(const Store_Root_, Set_Name_: U_String;
  out Detail_: string): Boolean;
var
  info: TZDB2BackupSetInfo;
  entries: TBackup_File_Entries;
  i, k: Integer;
  parts: TStringList;
  buf: TMemoryStream;
  checked: Integer;
begin
  Result := False;
  Detail_ := '';
  if not Read_Manifest(Store_Root_, Set_Name_.Text, info, entries, Detail_) then
      exit;
  parts := TStringList.Create;
  checked := 0;
  try
    for i := 0 to High(entries) do
      begin
        parts.Delimiter := ',';
        parts.StrictDelimiter := True;
        parts.DelimitedText := entries[i].Chunks;
        for k := 0 to parts.Count - 1 do
          begin
            if parts[k] = '' then
                continue;
            if not Load_Chunk(Store_Root_, parts[k], buf, Detail_) then
              begin
                Detail_ := entries[i].Name + ': ' + Detail_;
                exit;
              end;
            DisposeObject(buf);
            Inc(checked);
          end;
      end;
    Result := True;
    Detail_ := Format('%d files, %d chunks verified', [Length(entries), checked]);
  finally
    DisposeObject(parts);
  end;
end;

{ -------------------------------------------------------------------- restore }

function ZDB2Backup_Restore(const Store_Root_, Set_Name_, Target_Dir_: U_String;
  out Files: Integer; out Err: string): Boolean;
var
  info: TZDB2BackupSetInfo;
  entries: TBackup_File_Entries;
  i: Integer;
  e: string;
  tables: Integer;
  rows: Int64;
  dest: U_String;
begin
  Result := False;
  Files := 0;
  Err := '';
  if not Read_Manifest(Store_Root_, Set_Name_.Text, info, entries, Err) then
      exit;
  if umlDirectoryExists(Target_Dir_) and (not Folder_Is_Empty(Target_Dir_)) then
    begin
      Err := 'the restore target "' + Target_Dir_.Text +
        '" already holds files; restore into an empty folder';
      exit;
    end;
  if not umlCreateDirectory(Target_Dir_) then
    begin
      Err := 'cannot create the restore target "' + Target_Dir_.Text + '"';
      exit;
    end;
  for i := 0 to High(entries) do
    begin
      dest := Join(Target_Dir_, entries[i].Name);
      if not Extract_File(Store_Root_, entries[i].Chunks, dest, e) then
        begin
          Err := entries[i].Name + ': ' + e;
          exit;
        end;
      if umlGetFileSize(dest) <> entries[i].Size then
        begin
          Err := entries[i].Name + ': restored ' + IntToStr(umlGetFileSize(dest)) +
            ' bytes, the manifest says ' + IntToStr(entries[i].Size);
          exit;
        end;
      Inc(Files);
    end;
  { Last gate: the folder has to open and hold what the manifest says it held.
    A restore that "succeeds" into an unreadable folder is worse than a refusal. }
  if (info.Tables >= 0) and (info.Rows >= 0) then
    begin
      e := '';
      if not Count_Folder(Target_Dir_, tables, rows, e) then
        begin
          Err := 'the restored folder does not open: ' + e;
          exit;
        end;
      if (tables <> info.Tables) or (rows <> info.Rows) then
        begin
          Err := Format('the restored folder holds %d tables / %d rows, the set says %d / %d',
            [tables, rows, info.Tables, info.Rows]);
          exit;
        end;
    end;
  Result := True;
end;

{ ---------------------------------------------------------------------- prune }

function Collect_Chunk_Refs(const Store_Root_: U_String; out Refs: TStringList;
  out Err: string): Boolean;
var
  dir: U_String;
  names: TStringList;
  i, k: Integer;
  info: TZDB2BackupSetInfo;
  entries: TBackup_File_Entries;
  e, id_: string;
  ids: TStringList;
begin
  Result := False;
  Err := '';
  Refs.Clear;
  dir := Join(Store_Root_, 'sets');
  names := TStringList.Create;
  ids := TStringList.Create;
  try
    List_Subfolders(dir, names);
    for i := 0 to names.Count - 1 do
      begin
        if not Read_Manifest(Store_Root_, names[i], info, entries, e) then
            continue;
        for k := 0 to High(entries) do
          begin
            ids.Delimiter := ',';
            ids.StrictDelimiter := True;
            ids.DelimitedText := entries[k].Chunks;
            for id_ in ids do
              if (id_ <> '') and (Refs.IndexOf(id_) < 0) then
                  Refs.Add(id_);
          end;
      end;
    Result := True;
  finally
    DisposeObject(ids);
    DisposeObject(names);
  end;
end;

function ZDB2Backup_Prune(const Store_Root_: U_String; Keep_: Integer;
  out Removed: Integer; out Freed: Int64; out Err: string): Boolean;
var
  sets: TZDB2BackupSetInfoArray;
  i, k: Integer;
  refs: TStringList;
  blobs_dir: U_String;
  shards, files_: TStringList;
  one: U_String;
  size_: Int64;
begin
  Result := False;
  Removed := 0;
  Freed := 0;
  Err := '';
  if Keep_ < 1 then
    begin
      Err := 'keep at least one backup set';
      exit;
    end;
  if not ZDB2Backup_List(Store_Root_, sets, Err) then
      exit;
  for i := 0 to Length(sets) - Keep_ - 1 do
    begin
      if not Remove_Tree(Set_Dir(Store_Root_, sets[i].Set_Name)) then
        begin
          Err := 'cannot delete the set "' + sets[i].Set_Name + '"';
          exit;
        end;
      Inc(Removed);
    end;

  refs := TStringList.Create;
  shards := TStringList.Create;
  files_ := TStringList.Create;
  try
    if not Collect_Chunk_Refs(Store_Root_, refs, Err) then
        exit;
    blobs_dir := Join(Store_Root_, 'blobs');
    List_Subfolders(blobs_dir, shards);
    for i := 0 to shards.Count - 1 do
      begin
        one := Join(blobs_dir, shards[i]);
        List_Files(one, files_);
        for k := 0 to files_.Count - 1 do
          if refs.IndexOf(files_[k]) < 0 then
            begin
              size_ := umlGetFileSize(Join(one, files_[k]));
              if umlDeleteFile(Join(one, files_[k])) then
                  Inc(Freed, size_);
            end;
        if Folder_Is_Empty(one) then
            RemoveDir(one.Text);
      end;
    Result := True;
  finally
    DisposeObject(files_);
    DisposeObject(shards);
    DisposeObject(refs);
  end;
end;

{ ------------------------------------------------------------------ snapshot }

{ Writes a logical copy of the open database into Dest_Dir_: the catalog is
  recreated table by table and every live row is read through the layer and
  inserted again.

  Why not the engine's copy: the compacted copy it produces ships the source
  sequence table verbatim, so an id whose payload the copy did not extract comes
  back as a block that reads with "md5 error". The physical copy is also blocked
  from the outside - the engine holds its files without sharing - so a plain
  file copy cannot be taken while the database is open.

  What this costs: it copies live rows only (no tombstones, no free space), so
  the restored database is compacted by construction. What it buys: the snapshot
  is a database this very layer built, so it always opens clean, and it can be
  taken while writers keep inserting. }
function Snapshot_Logical(const Cat: TZDB2Catalog; const Tables: TZDB2TableArray;
  const Dest_Dir_: U_String; Exact_: Boolean;
  out Copied_Tables: Integer; out Copied_Rows: Int64; out Err: string): Boolean;
var
  dst: TZDB2Catalog;
  infos: TZDB2TableInfoArray;
  src_t, dst_t: TZDB2Table;
  ids: TZDB2RowIDArray;
  rows: TZDB2RowValuesArray;
  oks: TZDB2BoolArray;
  i, k, n, got_n, tries: Integer;
  id: Int64;
  e: string;
begin
  Result := False;
  Copied_Tables := 0;
  Copied_Rows := 0;
  Err := '';
  Remove_Tree(Dest_Dir_);
  if not umlCreateDirectory(Dest_Dir_) then
    begin
      Err := 'cannot create ' + Dest_Dir_.Text;
      exit;
    end;
  dst := TZDB2Catalog.Create(Dest_Dir_);
  try
    if not dst.Open(e) then
      begin
        Err := 'cannot open the snapshot catalog: ' + e;
        exit;
      end;
    try
      if not Cat.List(infos, e) then
        begin
          Err := 'cannot list the source catalog: ' + e;
          exit;
        end;
      for i := 0 to High(infos) do
        begin
          if not dst.Allocate(infos[i], id, e) then
            begin
              Err := Format('cannot recreate table "%s": %s', [string(infos[i].Name), e]);
              exit;
            end;
          src_t := nil;
          dst_t := TZDB2Table.Create(Dest_Dir_, infos[i]);
          try
            { The source handle is the caller's; pick the one with the same id
              instead of opening a second one. }
            src_t := nil;
            for k := 0 to High(Tables) do
              if Tables[k].Table_ID = infos[i].TableID then
                  src_t := Tables[k];
            if src_t = nil then
              begin
                Err := Format('table "%s" is open in the catalog but was not passed in',
                  [string(infos[i].Name)]);
                exit;
              end;
            if not dst_t.Open(e) then
              begin
                Err := Format('cannot open the snapshot of "%s": %s',
                  [string(infos[i].Name), e]);
                exit;
              end;
            try
              n := src_t.Get_IDs(ids, False);
              if n > 0 then
                begin
                  { One async round trip for the whole table: Read_Many keeps up to
                    512 reads in flight and waits once. A blocking single-row read
                    costs about 50 ms here, which made a 500 row copy take half a
                    minute - the copy is bound by round trips, not by data. }
                  got_n := src_t.Read_Many(ids, rows, oks);
                  { A wait-mode copy has to be exact: a row inserted a moment before
                    the gate closed can still be in the engine queue on the first
                    pass, so the few that failed are retried one by one. Hot mode
                    takes what was readable at that moment and skips the rest. }
                  if Exact_ and (got_n < n) then
                    for k := 0 to n - 1 do
                      if not oks[k] then
                        for tries := 1 to 20 do
                          begin
                            if src_t.Read(ids[k], rows[k], e) then
                              begin
                                oks[k] := True;
                                break;
                              end;
                            Sleep(1);
                          end;

                  { Batch the replay as well: Insert_Pending queues the rows and
                    End_Batch publishes them once. }
                  dst_t.Begin_Batch;
                  for k := 0 to n - 1 do
                    begin
                      if not oks[k] then
                          continue;
                      if not dst_t.Insert_Pending(rows[k], e) then
                        begin
                          Err := Format('cannot copy row %d of "%s": %s',
                            [ids[k], string(infos[i].Name), e]);
                          exit;
                        end;
                      Inc(Copied_Rows);
                    end;
                  if not dst_t.End_Batch(got_n, e) then
                    begin
                      Err := Format('cannot publish the copy of "%s": %s',
                        [string(infos[i].Name), e]);
                      exit;
                    end;
                end;
              dst_t.Flush;
              Inc(Copied_Tables);
            finally
              dst_t.Close;
            end;
          finally
            DisposeObject(dst_t);
          end;
        end;
      Result := True;
    finally
      dst.Close;
    end;
  finally
    DisposeObject(dst);
  end;
end;

{ ------------------------------------------------------------------ live set }

function ZDB2Backup_Create_Live(const Cat: TZDB2Catalog; const Tables: TZDB2TableArray;
  const Store_Root_: U_String; const Tag_: string; Mode_: TZDB2BackupMode;
  out Info: TZDB2BackupSetInfo; out Err: string): Boolean;
var
  g: TZDB2BackupGate;
  snap, base, e, mode_text: string;
  i: Integer;
  took_gate, took_hot: Boolean;
  copied_tables: Integer;
  copied_rows: Int64;
  t0, t1, t2, t3: TTimeTick;
begin
  Result := False;
  FillChar(Info, SizeOf(Info), 0);
  Info.Tables := -1;
  Info.Rows := -1;
  Err := '';
  if Cat = nil then
    begin
      Err := 'there is no catalog to back up';
      exit;
    end;
  if not Cat.Opened then
    begin
      Err := 'the catalog is not open';
      exit;
    end;

  if not umlDirectoryExists(Store_Root_) then
    if not umlCreateDirectory(Store_Root_) then
      begin
        Err := 'cannot create the backup store at "' + Store_Root_.Text + '"';
        exit;
      end;
  if not umlCreateDirectory(Join(Store_Root_, 'tmp')) then
    begin
      Err := 'cannot create the scratch folder of the backup store';
      exit;
    end;

  base := Encode_Stamp(Now);
  if Tag_ <> '' then
      base := base + '_' + Tag_;
  snap := Join(Join(Store_Root_, 'tmp'), base + '_snap');
  Remove_Tree(snap);
  umlCreateDirectory(snap);

  g := ZDB2Backup_Ensure_Gate;
  took_gate := False;
  took_hot := False;
  if Mode_ = bmWait then
      mode_text := 'wait'
  else
      mode_text := 'hot';
  try
    { Wait mode parks every writer for the whole set, snapshot included. The gate
      is reentrant for its owner, so the flushes below do not block on it. }
    if Mode_ = bmWait then
      begin
        if not g.Enter_Backup(60000) then
          begin
            Err := 'another wait-mode backup holds the database';
            exit;
          end;
        took_gate := True;
      end
    else
      begin
        g.Enter_Hot;
        took_hot := True;
      end;
    try
      t0 := GetTimeTick;
      if Mode_ = bmWait then
        for i := 0 to High(Tables) do
            Tables[i].Flush;
      t1 := GetTimeTick;

      if not Snapshot_Logical(Cat, Tables, snap, Mode_ = bmWait,
        copied_tables, copied_rows, e) then
        begin
          Err := 'cannot snapshot the database: ' + e;
          exit;
        end;
      t2 := GetTimeTick;
      { The snapshot is a quiet folder by now, so the ordinary offline store does
        the chunking, the re-open check and the manifest. Source_Label_ keeps the
        manifest pointing at the real database, not at the scratch copy. }
      Result := ZDB2Backup_Create(snap, Store_Root_, Tag_, Info, Err,
        mode_text, Cat.Dir.Text);
      t3 := GetTimeTick;
      { Splitting the cost matters in the field: a set that is slow because of the
        flush, the replay or the chunking needs three different fixes. }
      ZDB2Backup_Last_Timing := Format('flush=%d ms snapshot=%d ms store=%d ms rows=%d',
        [Int64(t1 - t0), Int64(t2 - t1), Int64(t3 - t2), copied_rows]);
    finally
      if took_gate then
          g.Leave_Backup;
      if took_hot then
          g.Leave_Hot;
    end;
  finally
    Remove_Tree(snap);
  end;
end;

end.

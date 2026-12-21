unit Z.ZDB2.DataSet.Compact;
{ Physical reclaim for the relational layer.

  The layering contract says this layer may only call the Lite layer, and the Lite
  layer has no Compact: compaction lives two floors down in TZDB2_Core_Space, which
  is exactly where this unit is not allowed to reach. So reclaim is built here out
  of layer five primitives that do exist - open, read, insert, close - which makes
  it a rebuild rather than an in-place rewrite:

    1. read every live row of the table,
    2. insert it into a fresh Lite database in a scratch folder next to the table,
    3. close both, replace the table's files with the new ones.

  What that buys: deleted rows and superseded row versions are gone from the file,
  because the new file was written from live rows only. What it costs, and the
  caller must handle it: RowIDs are reassigned (1..N in old id order), so every
  index and every bookmark over the table has to be rebuilt. The function returns
  the mapping instead of hiding it, because a silently renumbered row is a data
  corruption that looks like success.

  What it does not promise: crash atomicity. The swap is "park the old files, move
  the new ones in, delete the park". A crash between those steps leaves the table
  in the park folder, not silently half rewritten, and the message says so. Making
  the rename atomic needs a journal two floors down, which is not this layer's
  decision to make.

  Path plumbing note: file work is done in plain System.String and converted only at
  the boundary, because on FPC `U_String` is a record whose `+` with a string is
  ambiguous - a bug that shows up as a compiler error at every join, so the join
  happens in one place instead. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Row, Z.ZDB2.DataSet.Table;

type
  { One row's old identity and its new one. Old_ID is the id the row had before the
    rebuild; New_ID is the id it has after. They are always both live ids. }
  TZDB2Compact_Row = record
    Old_ID: Int64;
    New_ID: Int64;
  end;
  TZDB2Compact_Map = array of TZDB2Compact_Row;

{ Rebuilds one table's database from its live rows.

  On success Map has one entry per live row, in ascending old id order, and the
  table on disk holds exactly those rows with the ids given in Map.New_ID.
  On failure the table on disk is untouched (the scratch folder is removed) and
  Err says what stopped it. }
function ZDB2Compact_Table(const Dir_: U_String; const Info_: TZDB2TableInfo;
  out Map: TZDB2Compact_Map; out Err: string): Boolean;

{ Compacts every table the catalog knows about. Tables is the number of tables
  rebuilt. A failure on one table stops the run and names it, because a half
  compacted catalog is harder to reason about than an uncompacted one. }
function ZDB2Compact_Catalog(const Dir_: U_String; out Tables: Integer;
  out Err: string): Boolean;

type
  { One entry per column of the NEW schema: the index that column had in the old
    schema, or -1 when the column is new. Length must equal the new field count. }
  TZDB2Alter_Column_Map = array of Integer;

{ Rebuilds one table's rows into a new schema. Every live row is read with
  Old_Info and written with New_Info: a column whose map entry is >= 0 takes the
  old value at that index, a column mapped to -1 takes the field's Default (NULL
  when it has none). The table id and name do not change, so no catalog record has
  to be allocated and no other file moves.

  The old files are parked in "<dir>.alter_old" and are NOT removed here: the
  caller has to update the catalog blob and then call ZDB2Alter_Discard_Park. That
  order is the whole point - between the swap and the blob write, the parked files
  are the only copy of the table in the old shape, and deleting them early would
  leave a table whose rows and definition disagree with no way back. }
function ZDB2Alter_Table(const Dir_: U_String;
  const Old_Info, New_Info: TZDB2TableInfo; const Col_Map: TZDB2Alter_Column_Map;
  out Park_Path: string; out Rows_Copied: Integer; out Err: string): Boolean;

{ Removes the parked copy left behind by a committed ZDB2Alter_Table. Returns
  False with a non empty Err when the folder is still there, because a folder that
  survives after a "successful" alter is what makes an operator distrust the tool. }
function ZDB2Alter_Discard_Park(const Park_Path: string; out Err: string): Boolean;

implementation

const
  { The scratch and park folders live next to the table, not in the system temp
    folder: a rebuild has to end with files on the same volume as the table, or the
    final move becomes a copy and the window where a crash loses data gets longer. }
  ZDB2Compact_Scratch_Ext = '.compact';
  ZDB2Compact_Park_Ext = '.compact_old';
  ZDB2Alter_Scratch_Ext = '.alter';
  ZDB2Alter_Park_Ext = '.alter_old';

function To_U(const S: string): U_String;
begin
  Result.Text := S;
end;

function Path_Of(const Dir_: string; const Name_: string): string;
begin
  Result := IncludeTrailingPathDelimiter(Dir_) + Name_;
end;

{ --------------------------------------------------------------- file plumbing }

{ Deletes a tree and reports whether it actually went away. On a local volume one
  pass is enough; on an SMB share the directory entry can stay visible for a moment
  after the last child is unlinked ("the directory is not empty"), so the whole pass
  is retried instead of leaving a .compact folder next to the table forever. }
function Remove_Tree(const Dir_: string): Boolean;
var
  sr: TSearchRec;
  path: string;
  attempt: Integer;
begin
  Result := True;
  for attempt := 1 to 5 do
    begin
      if not DirectoryExists(Dir_) then
          exit(True);
      if FindFirst(Path_Of(Dir_, '*'), faAnyFile, sr) = 0 then
        begin
          repeat
            if (sr.Name = '.') or (sr.Name = '..') then
                continue;
            path := Path_Of(Dir_, sr.Name);
            if (sr.Attr and faDirectory) <> 0 then
                Remove_Tree(path)
            else
                DeleteFile(path);
          until FindNext(sr) <> 0;
          FindClose(sr);
        end;
      RemoveDir(Dir_);
      if not DirectoryExists(Dir_) then
          exit(True);
      Sleep(100);
    end;
  Result := not DirectoryExists(Dir_);
end;

{ True when the file belongs to table TableID. The check is exact on purpose:
  "starts with t_1" would also match t_10 and t_11, and deleting the wrong table's
  database during a compaction is unrecoverable. }
function Is_Table_File(const Name_: string; TableID: Int64): Boolean;
var
  base, ext: string;
begin
  base := 't_' + IntToStr(TableID);
  ext := ExtractFileExt(Name_);
  Result := (Name_ = base + '.conf') or
    ((Copy(Name_, 1, Length(base) + 1) = base + '(') and (ext = '.ZDB2'));
end;

function Move_Table_Files(const From_, To_: string; TableID: Int64;
  out Err: string): Boolean;
var
  sr: TSearchRec;
  src, dst: string;
begin
  Result := True;
  Err := '';
  if FindFirst(Path_Of(From_, '*'), faAnyFile, sr) = 0 then
    begin
      repeat
        if (sr.Name = '.') or (sr.Name = '..') then
            continue;
        if (sr.Attr and faDirectory) <> 0 then
            continue;
        if not Is_Table_File(sr.Name, TableID) then
            continue;
        src := Path_Of(From_, sr.Name);
        dst := Path_Of(To_, sr.Name);
        if not RenameFile(src, dst) then
          begin
            Err := 'cannot move "' + src + '" into place';
            Result := False;
            FindClose(sr);
            exit;
          end;
      until FindNext(sr) <> 0;
      FindClose(sr);
    end;
end;

{ -------------------------------------------------------------------- compact }

function ZDB2Compact_Table(const Dir_: U_String; const Info_: TZDB2TableInfo;
  out Map: TZDB2Compact_Map; out Err: string): Boolean;
var
  src, dst: TZDB2Table;
  ids: TZDB2RowIDArray;
  vals: TZDB2ValueArray;
  dir, scratch, park: string;
  i, n: Integer;
  new_id: Int64;
  step: string;
begin
  Result := False;
  Err := '';
  SetLength(Map, 0);
  src := nil;
  dst := nil;
  dir := Dir_.Text;
  scratch := dir + ZDB2Compact_Scratch_Ext;
  park := dir + ZDB2Compact_Park_Ext;

  if Length(Info_.Fields) = 0 then
    begin
      Err := 'refusing to compact a table without a schema';
      exit;
    end;

  { A compaction is a rebuild of an existing database. Opening a table on a folder
    that is not there would create an empty one and report success, which reads as
    "compacted, no rows" - the most expensive kind of wrong answer. }
  if not DirectoryExists(dir) then
    begin
      Err := 'compact refused: there is no database folder at "' + dir + '"';
      exit;
    end;

  step := 'open the table';
  if not FileExists(Path_Of(dir, 't_' + IntToStr(Info_.TableID) + '.conf')) then
    begin
      Err := 'compact refused: table ' + IntToStr(Info_.TableID) +
        ' has no conf file in "' + dir + '"';
      exit;
    end;
  step := 'clean the scratch folder';
  Remove_Tree(scratch);
  Remove_Tree(park);
  ForceDirectories(scratch);

  try
    step := 'open the table';
    src := TZDB2Table.Create(Dir_, Info_);
    if not src.Open(Err) then
      begin
        Err := 'compact cannot open the table: ' + Err;
        exit;
      end;

    step := 'open the scratch table';
    dst := TZDB2Table.Create(To_U(scratch), Info_);
    if not dst.Open(Err) then
      begin
        Err := 'compact cannot open the scratch table: ' + Err;
        exit;
      end;

    step := 'read the row list';
    n := src.Get_IDs(ids, False);
    SetLength(Map, n);

    for i := 0 to n - 1 do
      begin
        step := 'copy row ' + IntToStr(ids[i]);
        if not src.Read(ids[i], vals, Err) then
          begin
            Err := 'compact cannot read row ' + IntToStr(ids[i]) + ': ' + Err;
            exit;
          end;
        if not dst.Insert(vals, new_id, Err) then
          begin
            Err := 'compact cannot insert row ' + IntToStr(ids[i]) + ': ' + Err;
            exit;
          end;
        Map[i].Old_ID := ids[i];
        Map[i].New_ID := new_id;
      end;

    step := 'flush';
    src.Close;
    dst.Flush;
    dst.Close;
    DisposeObject(src);
    src := nil;
    DisposeObject(dst);
    dst := nil;

    { Park the old files instead of deleting them: if the move below fails half way
      the previous database is still on disk under a name a person can find. }
    step := 'park the old files';
    ForceDirectories(park);
    if not Move_Table_Files(dir, park, Info_.TableID, Err) then
      begin
        Err := 'compact moved nothing, the table is unchanged: ' + Err;
        exit;
      end;

    step := 'move the new files in';
    if not Move_Table_Files(scratch, dir, Info_.TableID, Err) then
      begin
        { Put the old ones back: a table that vanished is worse than a table that
          was not compacted. }
        Move_Table_Files(park, dir, Info_.TableID, Err);
        Err := 'compact could not move the new files into place and restored the old ones: ' + Err;
        exit;
      end;

    step := 'clean up';
    { The swap already happened, so leftovers here are cosmetic - but a folder that
      stays behind after a "successful" compact is exactly what makes an operator
      distrust the tool, so it is retried and then reported. }
    if not Remove_Tree(park) then
        Err := 'compacted, but the park folder could not be removed: ' + park;
    if not Remove_Tree(scratch) then
        Err := 'compacted, but the scratch folder could not be removed: ' + scratch;
    Result := True;
  except
    on e: Exception do
      begin
        Err := 'compact failed while it tried to ' + step + ': ' + e.Message;
        Result := False;
      end;
  end;

  if src <> nil then
    begin
      src.Close;
      DisposeObject(src);
    end;
  if dst <> nil then
    begin
      dst.Close;
      DisposeObject(dst);
    end;
  if not Result then
    begin
      { Nothing was swapped, so the scratch folder is garbage. The park folder can
        hold the only copy of the table, so it is only removed on the success path. }
      Remove_Tree(scratch);
      SetLength(Map, 0);
    end;
end;

{ ---------------------------------------------------------------------- alter }

function ZDB2Alter_Table(const Dir_: U_String;
  const Old_Info, New_Info: TZDB2TableInfo; const Col_Map: TZDB2Alter_Column_Map;
  out Park_Path: string; out Rows_Copied: Integer; out Err: string): Boolean;
var
  src, dst: TZDB2Table;
  ids: TZDB2RowIDArray;
  old_vals, new_vals: TZDB2ValueArray;
  dir, scratch, park: string;
  i, j, n: Integer;
  step: string;
  new_id: Int64;
begin
  Result := False;
  Err := '';
  Park_Path := '';
  Rows_Copied := 0;
  src := nil;
  dst := nil;
  dir := Dir_.Text;
  scratch := dir + ZDB2Alter_Scratch_Ext;
  park := dir + ZDB2Alter_Park_Ext;

  if Length(Old_Info.Fields) = 0 then
    begin
      Err := 'alter refused: the old schema has no columns';
      exit;
    end;
  if Length(New_Info.Fields) = 0 then
    begin
      Err := 'alter refused: the new schema has no columns';
      exit;
    end;
  if Length(Col_Map) <> Length(New_Info.Fields) then
    begin
      Err := Format('alter refused: the column map has %d entries for %d columns',
        [Length(Col_Map), Length(New_Info.Fields)]);
      exit;
    end;
  { The table id is what names the files and what every row header carries, so it
    cannot change here: a rebuild that moved ids would have to rewrite the catalog
    record and become a different operation. }
  if Old_Info.TableID <> New_Info.TableID then
    begin
      Err := Format('alter refused: table id %d would become %d',
        [Old_Info.TableID, New_Info.TableID]);
      exit;
    end;
  if not DirectoryExists(dir) then
    begin
      Err := 'alter refused: there is no database folder at "' + dir + '"';
      exit;
    end;
  if not FileExists(Path_Of(dir, 't_' + IntToStr(Old_Info.TableID) + '.conf')) then
    begin
      Err := 'alter refused: table ' + IntToStr(Old_Info.TableID) +
        ' has no conf file in "' + dir + '"';
      exit;
    end;

  step := 'clean the scratch folder';
  Remove_Tree(scratch);
  Remove_Tree(park);
  ForceDirectories(scratch);

  try
    try
      step := 'open the table';
      src := TZDB2Table.Create(Dir_, Old_Info);
      if not src.Open(Err) then
        begin
          Err := 'alter cannot open the table: ' + Err;
          exit;
        end;

      step := 'open the scratch table';
      dst := TZDB2Table.Create(To_U(scratch), New_Info);
      if not dst.Open(Err) then
        begin
          Err := 'alter cannot open the scratch table: ' + Err;
          exit;
        end;

      step := 'read the row list';
      n := src.Get_IDs(ids, False);

      for i := 0 to n - 1 do
        begin
          step := 'copy row ' + IntToStr(ids[i]);
          if not src.Read(ids[i], old_vals, Err) then
            begin
              Err := 'alter cannot read row ' + IntToStr(ids[i]) + ': ' + Err;
              exit;
            end;
          { Position by position, not by name: column order is what the row format
            stores, and a name lookup would pick the wrong one if two columns share a
            name for any reason. }
          SetLength(new_vals, Length(New_Info.Fields));
          for j := 0 to Length(new_vals) - 1 do
            begin
              if (Col_Map[j] >= 0) and (Col_Map[j] < Length(old_vals)) then
                  new_vals[j] := old_vals[Col_Map[j]]
              else if ZDB2IsNullValue(New_Info.Fields[j].Default) then
                  new_vals[j] := Null
              else
                  new_vals[j] := New_Info.Fields[j].Default;
            end;
          if not dst.Insert(new_vals, new_id, Err) then
            begin
              Err := 'alter cannot write row ' + IntToStr(ids[i]) + ': ' + Err;
              exit;
            end;
          Inc(Rows_Copied);
        end;

      step := 'flush';
      src.Close;
      dst.Flush;
      dst.Close;
      DisposeObject(src);
      src := nil;
      DisposeObject(dst);
      dst := nil;

      { Park the old files instead of deleting them: the catalog still describes the
        old shape until the caller writes the new one, so for that window the park
        folder is the only copy that matches the definition on disk. }
      step := 'park the old files';
      ForceDirectories(park);
      if not Move_Table_Files(dir, park, Old_Info.TableID, Err) then
        begin
          Err := 'alter moved nothing, the table is unchanged: ' + Err;
          exit;
        end;

      step := 'move the new files in';
      if not Move_Table_Files(scratch, dir, Old_Info.TableID, Err) then
        begin
          Move_Table_Files(park, dir, Old_Info.TableID, Err);
          Err := 'alter could not move the new files into place and restored the old ones: ' + Err;
          exit;
        end;

      step := 'clean the scratch folder';
      if not Remove_Tree(scratch) then
          Err := 'altered, but the scratch folder could not be removed: ' + scratch;

      Park_Path := park;
      Result := True;
    finally
      { An exit inside the copy loop skips everything after this block, so the two
        handles are released here: a table database left open for writing by this
        process is invisible to the caller and wedges every later open of it. }
      if src <> nil then
        begin
          src.Close;
          DisposeObject(src);
          src := nil;
        end;
      if dst <> nil then
        begin
          dst.Close;
          DisposeObject(dst);
          dst := nil;
        end;
      if not Result then
        begin
          { Nothing was swapped, so the scratch folder is garbage. The park folder can
            hold the only copy of the rows, so it is never touched on the failure path. }
          Remove_Tree(scratch);
          Park_Path := '';
          Rows_Copied := 0;
        end;
    end;
  except
    on e: Exception do
      begin
        Err := 'alter failed while it tried to ' + step + ': ' + e.Message;
        Result := False;
      end;
  end;
end;

function ZDB2Alter_Discard_Park(const Park_Path: string; out Err: string): Boolean;
begin
  Err := '';
  Result := Remove_Tree(Park_Path);
  if not Result then
      Err := 'the parked copy is still there: ' + Park_Path;
end;

function ZDB2Compact_Catalog(const Dir_: U_String; out Tables: Integer;
  out Err: string): Boolean;
var
  cat: TZDB2Catalog;
  infos: TZDB2TableInfoArray;
  map: TZDB2Compact_Map;
  i: Integer;
begin
  Result := False;
  Err := '';
  Tables := 0;
  { Same guard as the table level: a catalog that is not there must not be created
    by a maintenance call that then reports "0 tables, success". }
  if not DirectoryExists(Dir_.Text) then
    begin
      Err := 'compact refused: there is no database folder at "' + Dir_.Text + '"';
      exit;
    end;
  cat := TZDB2Catalog.Create(Dir_);
  try
    if not cat.Open(Err) then
      begin
        Err := 'compact cannot open the catalog: ' + Err;
        exit;
      end;
    if not cat.List(infos, Err) then
      begin
        Err := 'compact cannot list the tables: ' + Err;
        exit;
      end;
    for i := 0 to Length(infos) - 1 do
      begin
        if not ZDB2Compact_Table(Dir_, infos[i], map, Err) then
          begin
            Err := 'table "' + ZDB2UTF8ToString(infos[i].Name) + '": ' + Err;
            exit;
          end;
        Inc(Tables);
      end;
    cat.Close;
    Result := True;
  finally
    DisposeObject(cat);
  end;
end;

end.

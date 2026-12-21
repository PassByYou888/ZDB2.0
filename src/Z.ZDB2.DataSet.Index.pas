unit Z.ZDB2.DataSet.Index;
{ In memory secondary index for one column of one ZDB2 table.

  Why in memory first: a sorted array of (key, RowID) is the structure every later
  step needs anyway - the SQL layer seeks with it, the grid sorts with it, and the
  persisted form (a ZDB2 side table of key blocks) is a serialization of exactly
  this array. Getting the comparison and the search right on a small structure is
  what makes the on disk version a storage problem instead of a semantics problem.

  The index never owns rows: it holds RowIDs and re-reads through TZDB2Table, so a
  deleted row disappears from the table scan that builds the index and a row that
  changes value is simply rebuilt. There is no reference from an index entry back
  into a cached row payload, which is what keeps a stale entry from being able to
  show a value that is no longer in the database.

  NULL ordering: NULLs sort last, ascending. That is one choice among several, but
  it has to be *a* choice written down, because a comparison that treats NULL as
  equal to anything makes a unique index reject every row that has no value, and a
  comparison that treats it as less than everything puts missing data at the top of
  every report. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Row, Z.ZDB2.DataSet.Table;

type
  TZDB2IndexEntry = record
    Key: Variant;
    RowID: Int64;
  end;
  TZDB2IndexEntryArray = array of TZDB2IndexEntry;

  TZDB2Index = class(TObject)
  private
    FTable: TZDB2Table;
    FColumn: Integer;
    FColumn_Name: RawByteString;
    FUnique: Boolean;
    FEntries: TZDB2IndexEntryArray;
    FCount: Integer;
    procedure Set_Count(Value: Integer);
    procedure Merge_Sort(Lo, Hi: Integer; var Buf: TZDB2IndexEntryArray);
    { First position whose key is not less than Key. }
    function Lower_Bound(const Key: Variant): Integer;
  public
    constructor Create(Table_: TZDB2Table; Column_: Integer; Unique_: Boolean);
    destructor Destroy; override;
    { Full scan. Returns False with a message when the column or the table cannot
      be read; the index is left empty rather than half built. }
    function Build(out Error_Text: string): Boolean;
    function Add(RowID: Int64; const Key: Variant; out Error_Text: string): Boolean;
    function Remove(RowID: Int64): Boolean;
    { Position and RowID of the first entry equal to Key. }
    function Find(const Key: Variant; out RowID: Int64): Boolean;
    { Every RowID equal to Key, in RowID ascending order. }
    function Find_All(const Key: Variant; out IDs: TZDB2RowIDArray): Integer;
    { Position of the first entry whose key is not less than Key: the start of a
      range scan. Count when every entry is smaller. }
    function Seek(const Key: Variant): Integer;
    function Entry_At(Index: Integer; out Key: Variant; out RowID: Int64): Boolean;
    property Table: TZDB2Table read FTable;
    property Column: Integer read FColumn;
    property Column_Name: RawByteString read FColumn_Name;
    property Unique: Boolean read FUnique;
    property Count: Integer read FCount;
  end;

{ Ascending, NULLs last. Shared with the future on disk index and with sorting in
  the dataset, so there is one answer to "which of these two comes first" in the
  whole layer instead of one per call site. }
function ZDB2CompareKeys(const A, B: Variant): Integer;

implementation

function Var_Kind(const V: Variant): Integer;
begin
  Result := VarType(V) and varTypeMask;
end;

function ZDB2CompareKeys(const A, B: Variant): Integer;
var
  na, nb: Boolean;
  ba, bb: Boolean;
  ia, ib: Int64;
  da, db: Double;
  sa, sb: string;
begin
  { NULL last, and two NULLs are equal to each other but never to a value. }
  na := ZDB2IsNullValue(A);
  nb := ZDB2IsNullValue(B);
  if na or nb then
    begin
      if na and nb then
          Result := 0
      else if na then
          Result := 1
      else
          Result := -1;
      exit;
    end;

  case Var_Kind(A) of
    varBoolean:
      begin
        ba := VarAsType(A, varBoolean);
        bb := VarAsType(B, varBoolean);
        if ba = bb then
            Result := 0
        else if ba then
            Result := 1
        else
            Result := -1;
        exit;
      end;
    varShortInt, varByte, varSmallint, varWord, varLongWord, varInteger, varInt64:
      begin
        { Widening every integer kind to Int64 keeps a mixed column comparable
          without a lossy round trip through Double. }
        ia := VarAsType(A, varInt64);
        ib := VarAsType(B, varInt64);
        if ia < ib then
            Result := -1
        else if ia > ib then
            Result := 1
        else
            Result := 0;
        exit;
      end;
    varSingle, varDouble, varCurrency, varDate:
      begin
        da := VarAsType(A, varDouble);
        db := VarAsType(B, varDouble);
        if da < db then
            Result := -1
        else if da > db then
            Result := 1
        else
            Result := 0;
        exit;
      end;
  end;

  { Everything else - text, and the canonical GUID text this layer stores - is
    compared as text. A case sensitive compare is deliberate: an index that folds
    case cannot answer "find 'ABC'" without a second full scan. }
  sa := VarToStr(A);
  sb := VarToStr(B);
  if sa < sb then
      Result := -1
  else if sa > sb then
      Result := 1
  else
      Result := 0;
end;

constructor TZDB2Index.Create(Table_: TZDB2Table; Column_: Integer;
  Unique_: Boolean);
begin
  inherited Create;
  FTable := Table_;
  FColumn := Column_;
  FUnique := Unique_;
  FCount := 0;
  SetLength(FEntries, 0);
  FColumn_Name := '';
  if (FTable <> nil) and FTable.Opened and (Column_ >= 0) and
    (Column_ < Length(FTable.Info.Fields)) then
      FColumn_Name := FTable.Info.Fields[Column_].Name;
end;

destructor TZDB2Index.Destroy;
begin
  SetLength(FEntries, 0);
  FCount := 0;
  inherited Destroy;
end;

procedure TZDB2Index.Set_Count(Value: Integer);
begin
  FCount := Value;
end;

function TZDB2Index.Entry_At(Index: Integer; out Key: Variant;
  out RowID: Int64): Boolean;
begin
  Result := False;
  Key := Null;
  RowID := 0;
  if (Index < 0) or (Index >= FCount) then
      exit;
  Key := FEntries[Index].Key;
  RowID := FEntries[Index].RowID;
  Result := True;
end;

function TZDB2Index.Lower_Bound(const Key: Variant): Integer;
var
  lo, hi, mid, c: Integer;
begin
  lo := 0;
  hi := FCount;
  { The loop invariant is the whole point: every entry below lo is smaller than
    Key, every entry from hi on is not smaller. That is what makes this usable both
    as a lookup and as the start of a range scan. }
  while lo < hi do
    begin
      mid := (lo + hi) div 2;
      c := ZDB2CompareKeys(FEntries[mid].Key, Key);
      if c < 0 then
          lo := mid + 1
      else
          hi := mid;
    end;
  Result := lo;
end;

function TZDB2Index.Seek(const Key: Variant): Integer;
begin
  Result := Lower_Bound(Key);
end;

function TZDB2Index.Find(const Key: Variant; out RowID: Int64): Boolean;
var
  pos: Integer;
begin
  RowID := 0;
  Result := False;
  pos := Lower_Bound(Key);
  if pos >= FCount then
      exit;
  if ZDB2CompareKeys(FEntries[pos].Key, Key) <> 0 then
      exit;
  RowID := FEntries[pos].RowID;
  Result := True;
end;

function TZDB2Index.Find_All(const Key: Variant; out IDs: TZDB2RowIDArray): Integer;
var
  pos, n: Integer;
begin
  SetLength(IDs, 0);
  Result := 0;
  pos := Lower_Bound(Key);
  n := 0;
  while (pos < FCount) and (ZDB2CompareKeys(FEntries[pos].Key, Key) = 0) do
    begin
      Inc(n);
      SetLength(IDs, n);
      IDs[n - 1] := FEntries[pos].RowID;
      Inc(pos);
    end;
  Result := n;
end;

procedure TZDB2Index.Merge_Sort(Lo, Hi: Integer; var Buf: TZDB2IndexEntryArray);
var
  mid, i, j, k: Integer;
begin
  if Hi - Lo < 1 then
      exit;
  mid := (Lo + Hi) div 2;
  Merge_Sort(Lo, mid, Buf);
  Merge_Sort(mid + 1, Hi, Buf);
  for i := Lo to Hi do
      Buf[i] := FEntries[i];
  i := Lo;
  j := mid + 1;
  k := Lo;
  while (i <= mid) and (j <= Hi) do
    begin
      { Taking from the left half on ties keeps equal keys in insertion order,
        which makes a rebuild reproducible: two runs over the same table produce
        byte identical entry arrays. }
      if ZDB2CompareKeys(Buf[i].Key, Buf[j].Key) <= 0 then
        begin
          FEntries[k] := Buf[i];
          Inc(i);
        end
      else
        begin
          FEntries[k] := Buf[j];
          Inc(j);
        end;
      Inc(k);
    end;
  while i <= mid do
    begin
      FEntries[k] := Buf[i];
      Inc(i);
      Inc(k);
    end;
  while j <= Hi do
    begin
      FEntries[k] := Buf[j];
      Inc(j);
      Inc(k);
    end;
end;

function TZDB2Index.Build(out Error_Text: string): Boolean;
var
  ids: TZDB2RowIDArray;
  vals: TZDB2ValueArray;
  n, i: Integer;
  buf: TZDB2IndexEntryArray;
begin
  Result := False;
  Error_Text := '';
  FCount := 0;
  SetLength(FEntries, 0);
  if (FTable = nil) or (not FTable.Opened) then
    begin
      Error_Text := 'the table is not open';
      exit;
    end;
  if (FColumn < 0) or (FColumn >= Length(FTable.Info.Fields)) then
    begin
      Error_Text := Format('column %d does not exist in table "%s"',
        [FColumn, string(FTable.Info.Name)]);
      exit;
    end;

  FTable.Get_IDs(ids, False);
  n := Length(ids);
  SetLength(FEntries, n);
  for i := 0 to n - 1 do
    begin
      if not FTable.Read(ids[i], vals, Error_Text) then
        begin
          { Half an index answers questions wrongly, and a wrong answer from an
            index is worse than no index: keep it empty and say why. }
          FCount := 0;
          SetLength(FEntries, 0);
          exit;
        end;
      FEntries[i].RowID := ids[i];
      if FColumn < Length(vals) then
          FEntries[i].Key := vals[FColumn]
      else
          FEntries[i].Key := Null;
    end;
  FCount := n;

  if FCount > 1 then
    begin
      SetLength(buf, FCount);
      Merge_Sort(0, FCount - 1, buf);
      SetLength(buf, 0);
    end;
  Result := True;
end;

function TZDB2Index.Add(RowID: Int64; const Key: Variant;
  out Error_Text: string): Boolean;
var
  pos, i: Integer;
begin
  Result := False;
  Error_Text := '';
  if FUnique and (not ZDB2IsNullValue(Key)) then
    begin
      { A unique index admits at most one row per value. NULLs are exempt because
        SQL says two NULLs are not equal, and because otherwise a column that is
        unique when present could hold only one row without a value. }
      pos := Lower_Bound(Key);
      if (pos < FCount) and (ZDB2CompareKeys(FEntries[pos].Key, Key) = 0) then
        begin
          Error_Text := Format('duplicate key for a unique index on "%s"',
            [string(FColumn_Name)]);
          exit;
        end;
    end;

  pos := Lower_Bound(Key);
  SetLength(FEntries, FCount + 1);
  for i := FCount downto pos + 1 do
      FEntries[i] := FEntries[i - 1];
  FEntries[pos].Key := Key;
  FEntries[pos].RowID := RowID;
  Inc(FCount);
  Result := True;
end;

function TZDB2Index.Remove(RowID: Int64): Boolean;
var
  i, j: Integer;
begin
  Result := False;
  for i := 0 to FCount - 1 do
    if FEntries[i].RowID = RowID then
      begin
        for j := i to FCount - 2 do
            FEntries[j] := FEntries[j + 1];
        Dec(FCount);
        SetLength(FEntries, FCount);
        Result := True;
        exit;
      end;
end;

end.

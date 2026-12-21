unit Z.ZDB2.DataSet.Trans;
{ Application level transactions for the relational layer.

  The storage engine has no transaction log, and this layer is not allowed to reach
  into it, so a transaction here is built the only honest way available above it:
  every write is applied immediately and its inverse is appended to an undo journal;
  Rollback replays the journal backwards.

  What that gives:
    * read-your-writes inside a transaction, because the write is really there;
    * a real rollback of the data. A rolled back insert is deleted, a rolled back
      update is rewritten with the values it had before, a rolled back delete is
      undeleted - the same row identity, not a copy with a new id.

  What it does not give, and the caller must know:
    * no crash atomicity. If the process dies mid transaction the writes stay and the
      journal is gone with it. A durable transaction needs a log two floors down.
    * no isolation. Another reader of the same table sees every write the moment it
      is made. There is one writer per table, which is a documented property of the
      engine, not something this unit can paper over.
    * no TxID stamping. The row header has a TxID field, but filling it belongs to
      the encoder in the table layer; a transaction that wrote a TxID nothing else
      maintained would look more durable than it is. TxID in the header stays 0.
    * rollback is not guaranteed to restore the original bytes. An update restores
      the old values through the normal update path, so the row version moves forward
      and the superseded payload stays as garbage until the next compact. Values are
      equal; file layout is not.

  Nesting is refused. A transaction that can join another one needs savepoints to be
  honest, and savepoints need the journal to be a tree - not a decision to take on
  the way past. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Row, Z.ZDB2.DataSet.Table;

type
  TZDB2TransOp = (toInsert, toUpdate, toDelete);

  { One undo step. Old_Values is only filled for toUpdate: it is the row as it was
    before the write, captured by reading it inside the same call that changes it. }
  TZDB2TransEntry = record
    Op: TZDB2TransOp;
    Table_Name: RawByteString;
    RowID: Int64;
    Old_Values: TZDB2ValueArray;
  end;
  TZDB2TransJournal = array of TZDB2TransEntry;

  TZDB2Trans = class(TCore_Object_Intermediate)
  private
    FDir: U_String;
    FCat: TZDB2Catalog;
    FTables: TStringList; { owns the open TZDB2Table objects, keyed by table name }
    { Names whose table object was handed in by the caller and is therefore not
      ours to close. Opening a second engine handle on the same table file would
      give two block writers one file, so a caller that already holds a table
      must lend it instead of letting us open our own. }
    FAttached: TStringList;
    FJournal: TZDB2TransJournal;
    FOpened: Boolean;
    FActive: Boolean;
    { False when the catalog was attached by the caller: closing an engine we do not
      own would break the caller's open handle. }
    FCat_Owned: Boolean;
    function Get_Journal_Count: Integer;
    function Get_Table_(const Name_: RawByteString; out Tab: TZDB2Table;
      out Err: string): Boolean;
    procedure Push(const Op_: TZDB2TransOp; const Name_: RawByteString;
      RowID: Int64; const Old_: TZDB2ValueArray);
    function Undo_One(const Entry_: TZDB2TransEntry; out Err: string): Boolean;
    function Require_Write(out Err: string): Boolean;
    procedure Close_Tables;
  public
    constructor Create(const Dir_: U_String);
    destructor Destroy; override;

    { Opens the catalog. Until this succeeds every write is refused, and a missing
      folder is refused rather than created: a typo in a path must not produce an
      empty database that then reports "no rows". }
    function Open(out Err: string): Boolean;
    { Closes the tables. An open transaction is rolled back first: dropping the
      journal of an uncommitted transaction leaves its writes in the file with
      nothing left to undo them. }
    procedure Close;

    function Begin_Trans(out Err: string): Boolean;
    function Commit(out Err: string): Boolean;
    function Rollback(out Err: string): Boolean;

    function Insert(const Name_: RawByteString; const Values: TZDB2ValueArray;
      out RowID: Int64; out Err: string): Boolean;
    function Update(const Name_: RawByteString; RowID: Int64;
      const Values: TZDB2ValueArray; out Err: string): Boolean;
    function Delete(const Name_: RawByteString; RowID: Int64;
      out Err: string): Boolean;

    { Reads bypass the journal on purpose: inside a transaction the table already
      holds the new values, so a read is just a read. }
    function Read(const Name_: RawByteString; RowID: Int64;
      out Values: TZDB2ValueArray; out Err: string): Boolean;
    function Table_Of(const Name_: RawByteString; out Tab: TZDB2Table;
      out Err: string): Boolean;

    { Lends an already open table to this context, so its writes and the caller's
      reads share one engine handle. The object stays the caller's: Close and
      Destroy never close it. Refused while a transaction is active, because a
      table that appears halfway through a transaction changes what the journal
      can undo. }
    function Attach_Table(const Name_: RawByteString; Tab: TZDB2Table;
      out Err: string): Boolean;

    { Lends an already open catalog, for the same reason as Attach_Table: one engine
      per file. The catalog stays the caller's and is never closed here. Refused
      once the context is open. }
    function Attach_Catalog(Cat: TZDB2Catalog; out Err: string): Boolean;

    property Dir: U_String read FDir;
    property Opened: Boolean read FOpened;
    property Active: Boolean read FActive;
    { Undo steps not yet discarded by a commit or consumed by a rollback. }
    property Journal_Count: Integer read Get_Journal_Count;
  end;

implementation

constructor TZDB2Trans.Create(const Dir_: U_String);
begin
  inherited Create;
  FDir := Dir_;
  { The catalog is created by Open, not here: a caller may lend its own through
    Attach_Catalog, and a context that built one anyway would then be holding two
    engine handles on the same catalog file. }
  FCat := nil;
  { Not owner of the table objects: they have to be Closed before they are freed,
    and a list that frees them behind our back cannot do that. }
  FTables := TStringList.Create;
  FTables.Sorted := True;
  FTables.Duplicates := dupError;
  FTables.CaseSensitive := False;
  FAttached := TStringList.Create;
  FAttached.Sorted := True;
  FAttached.Duplicates := dupIgnore;
  FAttached.CaseSensitive := False;
  SetLength(FJournal, 0);
  FOpened := False;
  FActive := False;
  FCat_Owned := True;
end;

destructor TZDB2Trans.Destroy;
begin
  if FOpened then
      Close;
  DisposeObject(FAttached);
  DisposeObject(FTables);
  { An attached catalog belongs to the caller; freeing it here would double free. }
  if FCat_Owned and (FCat <> nil) then
      DisposeObject(FCat);
  FCat := nil;
  inherited Destroy;
end;

function TZDB2Trans.Get_Journal_Count: Integer;
begin
  Result := Length(FJournal);
end;

procedure TZDB2Trans.Close_Tables;
var
  i: Integer;
begin
  for i := 0 to FTables.Count - 1 do
    if FTables.Objects[i] <> nil then
      begin
        { An attached table belongs to the caller, which still has a cursor on it;
          closing its engine here would pull the cursor out from under them. }
        if FAttached.IndexOf(FTables[i]) < 0 then
          begin
            TZDB2Table(FTables.Objects[i]).Close;
            DisposeObject(FTables.Objects[i]);
          end;
        FTables.Objects[i] := nil;
      end;
  FTables.Clear;
  FAttached.Clear;
end;

function TZDB2Trans.Attach_Catalog(Cat: TZDB2Catalog; out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if Cat = nil then
    begin
      Err := 'cannot attach a nil catalog';
      exit;
    end;
  if FOpened then
    begin
      Err := 'the transaction context is already open; attach before Open';
      exit;
    end;
  FCat := Cat;
  FCat_Owned := False;
  FOpened := True;
  Result := True;
end;

function TZDB2Trans.Open(out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if FOpened then
    begin
      Err := 'the transaction context is already open';
      exit;
    end;
  if not DirectoryExists(FDir.Text) then
    begin
      Err := 'there is no database folder at "' + FDir.Text + '"';
      exit;
    end;
  { Owned catalog only: an attached one is already open and already ours to use. }
  if FCat = nil then
    begin
      FCat := TZDB2Catalog.Create(FDir);
      FCat_Owned := True;
    end;
  { Re-opening an attached catalog would be a second Open on someone else's engine;
    if it is still open, the context simply joins it. }
  if (not FCat_Owned) and FCat.Opened then
    begin
      FOpened := True;
      Result := True;
      exit;
    end;
  if not FCat.Open(Err) then
    begin
      Err := 'cannot open the catalog: ' + Err;
      exit;
    end;
  FOpened := True;
  Result := True;
end;

procedure TZDB2Trans.Close;
var
  ignored: string;
begin
  if FActive then
    begin
      { The result is deliberately dropped: there is nobody left to tell, and leaving
        the transaction open would keep the tables locked while we close them. }
      if not Rollback(ignored) then
          ;
    end;
  Close_Tables;
  if FOpened then
    begin
      { Close the catalog only when it is ours. A borrowed one is dropped as a
        reference and never freed: the owner still holds it, and resetting the owner
        flag here would turn the next Destroy into a double free. }
      if FCat_Owned then
          FCat.Close
      else
          FCat := nil;
      FOpened := False;
      FCat_Owned := True;
    end;
  SetLength(FJournal, 0);
end;

function TZDB2Trans.Get_Table_(const Name_: RawByteString; out Tab: TZDB2Table;
  out Err: string): Boolean;
var
  idx: Integer;
  info: TZDB2TableInfo;
begin
  Result := False;
  Tab := nil;
  Err := '';
  if not FOpened then
    begin
      Err := 'the transaction context is not open';
      exit;
    end;
  idx := FTables.IndexOf(string(Name_));
  if (idx >= 0) and (FTables.Objects[idx] <> nil) then
    begin
      Tab := TZDB2Table(FTables.Objects[idx]);
      exit(True);
    end;
  { The schema comes from the catalog every time: a table that was dropped by
    someone else must not be opened from a stale definition. }
  if not FCat.Find(Name_, info, Err) then
    begin
      Err := 'no table named "' + string(Name_) + '"';
      exit;
    end;
  Tab := TZDB2Table.Create(FDir, info);
  if not Tab.Open(Err) then
    begin
      Err := 'cannot open table "' + string(Name_) + '": ' + Err;
      DisposeObject(Tab);
      Tab := nil;
      exit;
    end;
  FTables.AddObject(string(Name_), Tab);
  Result := True;
end;

function TZDB2Trans.Table_Of(const Name_: RawByteString; out Tab: TZDB2Table;
  out Err: string): Boolean;
begin
  Result := Get_Table_(Name_, Tab, Err);
end;

function TZDB2Trans.Attach_Table(const Name_: RawByteString; Tab: TZDB2Table;
  out Err: string): Boolean;
var
  idx: Integer;
begin
  Result := False;
  Err := '';
  if Tab = nil then
    begin
      Err := 'cannot attach a nil table';
      exit;
    end;
  if not FOpened then
    begin
      Err := 'the transaction context is not open';
      exit;
    end;
  if FActive then
    begin
      { The journal is already half written; a table that joins now would make the
        undo sequence depend on when the attach happened. }
      Err := 'a table cannot be attached while a transaction is active';
      exit;
    end;
  idx := FTables.IndexOf(string(Name_));
  if (idx >= 0) and (FTables.Objects[idx] <> nil) then
    begin
      if FTables.Objects[idx] = Tab then
          exit(True);
      Err := 'a different table object is already registered under "' +
        string(Name_) + '"';
      exit;
    end;
  FTables.AddObject(string(Name_), Tab);
  FAttached.Add(string(Name_));
  Result := True;
end;

function TZDB2Trans.Read(const Name_: RawByteString; RowID: Int64;
  out Values: TZDB2ValueArray; out Err: string): Boolean;
var
  tab: TZDB2Table;
begin
  Result := False;
  if not Get_Table_(Name_, tab, Err) then
      exit;
  Result := tab.Read(RowID, Values, Err);
end;

function TZDB2Trans.Begin_Trans(out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if not FOpened then
    begin
      Err := 'the transaction context is not open';
      exit;
    end;
  if FActive then
    begin
      { Nested transactions need savepoints; pretending to support them by sharing
        one journal means a nested rollback silently rolls back the outer work too. }
      Err := 'a transaction is already active in this context; nesting is not supported';
      exit;
    end;
  SetLength(FJournal, 0);
  FActive := True;
  Result := True;
end;

function TZDB2Trans.Require_Write(out Err: string): Boolean;
begin
  Result := False;
  Err := '';
  if not FOpened then
    begin
      Err := 'the transaction context is not open';
      exit;
    end;
  { Writes outside a transaction are allowed and are simply not journalled: they are
    single statements, which is what the SQL layer does and what a caller expects. }
  Result := True;
end;

procedure TZDB2Trans.Push(const Op_: TZDB2TransOp; const Name_: RawByteString;
  RowID: Int64; const Old_: TZDB2ValueArray);
var
  n: Integer;
begin
  n := Length(FJournal);
  SetLength(FJournal, n + 1);
  FJournal[n].Op := Op_;
  FJournal[n].Table_Name := Name_;
  FJournal[n].RowID := RowID;
  FJournal[n].Old_Values := Old_;
end;

function TZDB2Trans.Insert(const Name_: RawByteString; const Values: TZDB2ValueArray;
  out RowID: Int64; out Err: string): Boolean;
var
  tab: TZDB2Table;
begin
  Result := False;
  RowID := 0;
  if not Require_Write(Err) then
      exit;
  if not Get_Table_(Name_, tab, Err) then
      exit;
  if not tab.Insert(Values, RowID, Err) then
      exit;
  { Journalled after the write succeeded, with the id it actually got: an id guessed
    beforehand would produce an undo step that deletes the wrong row. }
  if FActive then
      Push(toInsert, Name_, RowID, nil);
  Result := True;
end;

function TZDB2Trans.Update(const Name_: RawByteString; RowID: Int64;
  const Values: TZDB2ValueArray; out Err: string): Boolean;
var
  tab: TZDB2Table;
  old: TZDB2ValueArray;
  ver: Integer;
begin
  Result := False;
  if not Require_Write(Err) then
      exit;
  if not Get_Table_(Name_, tab, Err) then
      exit;
  { Read the old row before touching it. If this read fails the update is refused,
    because an update we cannot undo is a write we must not make inside a
    transaction. }
  if FActive then
    if not tab.Read(RowID, old, Err) then
      begin
        Err := 'cannot read row ' + IntToStr(RowID) + ' before updating it: ' + Err;
        exit;
      end;
  if not tab.Update(RowID, Values, ver, Err) then
      exit;
  if FActive then
      Push(toUpdate, Name_, RowID, old);
  Result := True;
end;

function TZDB2Trans.Delete(const Name_: RawByteString; RowID: Int64;
  out Err: string): Boolean;
var
  tab: TZDB2Table;
begin
  Result := False;
  if not Require_Write(Err) then
      exit;
  if not Get_Table_(Name_, tab, Err) then
      exit;
  if not tab.Delete(RowID, Err) then
      exit;
  if FActive then
      Push(toDelete, Name_, RowID, nil);
  Result := True;
end;

function TZDB2Trans.Commit(out Err: string): Boolean;
var
  tab: TZDB2Table;
  i: Integer;
begin
  Result := False;
  Err := '';
  if not FActive then
    begin
      Err := 'commit without an active transaction';
      exit;
    end;
  { Flush before discarding the journal: a write that only lives in the queue and
    whose undo step is already gone is exactly the state a commit must not leave. }
  for i := 0 to FTables.Count - 1 do
    if FTables.Objects[i] <> nil then
      begin
        tab := TZDB2Table(FTables.Objects[i]);
        try
          tab.Flush;
        except
          on e: Exception do
            begin
              Err := 'flush of "' + FTables[i] + '" failed, the transaction stays open: ' +
                e.Message;
              exit;
            end;
        end;
      end;
  SetLength(FJournal, 0);
  FActive := False;
  Result := True;
end;

function TZDB2Trans.Undo_One(const Entry_: TZDB2TransEntry; out Err: string): Boolean;
var
  tab: TZDB2Table;
  ver: Integer;
begin
  Result := False;
  if not Get_Table_(Entry_.Table_Name, tab, Err) then
      exit;
  case Entry_.Op of
    toInsert:
      Result := tab.Delete(Entry_.RowID, Err);
    toUpdate:
      { Restoring through the normal update path keeps the row id, so anything that
        referred to this row (an index, a bookmark) still points at it. }
      Result := tab.Update(Entry_.RowID, Entry_.Old_Values, ver, Err);
    toDelete:
      Result := tab.Undelete(Entry_.RowID, Err);
  end;
  if (not Result) and (Err = '') then
      Err := 'the undo step was refused without a reason';
end;

function TZDB2Trans.Rollback(out Err: string): Boolean;
var
  i, failures: Integer;
  step_err: string;
begin
  Result := False;
  Err := '';
  if not FActive then
    begin
      Err := 'rollback without an active transaction';
      exit;
    end;
  failures := 0;
  { Backwards, because a later step may depend on an earlier one: an insert followed
    by an update has to be undone update-first, or the delete would run against a row
    that no longer matches what the update wrote. }
  for i := Length(FJournal) - 1 downto 0 do
    if not Undo_One(FJournal[i], step_err) then
      begin
        Inc(failures);
        Err := Format('undo step %d (row %d of "%s") failed: %s',
          [i, FJournal[i].RowID, string(FJournal[i].Table_Name), step_err]);
        { Carrying on is the only useful option: the remaining undo steps are
          independent rows, and stopping would leave more of the transaction applied
          than necessary. The count below tells the caller how bad it is. }
      end;
  SetLength(FJournal, 0);
  FActive := False;
  Result := failures = 0;
  if failures > 0 then
      Err := Format('%d of the undo steps failed, starting with: %s', [failures, Err]);
end;

end.

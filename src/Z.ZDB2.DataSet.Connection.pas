unit Z.ZDB2.DataSet.Connection;
{ A per-process handle cache for the relational layer.

  Why it exists: opening a table is proportional to its row count, not its size -
  one header read per row, 2.3 s for 100k rows. A form with a grid, two lookup
  tables and a detail panel therefore costs 4 x that at startup, and holds four
  copies of the same header set. A connection opens each table once and hands the
  same object to every dataset that asks for it.

  What it deliberately is not: a server. The cache is read only, because the
  engine's write handle is exclusive and two writers over one file are a design
  problem, not a caching problem. A writer needs its own dataset and its own
  exclusive open, which is exactly what the dataset already does when no
  connection is attached.

  Threading: the registry is locked, table objects are not. Use one dataset per
  thread, or serialize the datasets yourself - the same rule that applies without
  a connection. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, SyncObjs,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Row, Z.ZDB2.DataSet.Table;

type
  TZDB2_Connection_Entry = class(TObject)
  public
    Name_: RawByteString;
    Table: TZDB2Table;
    Info: TZDB2TableInfo;
    Ref_Count: Integer;
    destructor Destroy; override;
  end;

  TZDB2Connection = class(TCore_Object_Intermediate)
  private
    FDir: U_String;
    FRead_Only: Boolean;
    FOpened: Boolean;
    FCat: TZDB2Catalog;
    FEntries: TList;
    FGuard: TCriticalSection;
    FLoads: Integer;
    function Find_Entry(const Name_: RawByteString): TZDB2_Connection_Entry;
  public
    constructor Create(const Dir_: U_String);
    destructor Destroy; override;
    { Opens the catalog. Read_Only_ must be True: the connection exists to share
      readers, and a shared write handle would hand two datasets the same writer. }
    function Open(out Error_Text: string; Read_Only_: Boolean = True): Boolean;
    procedure Close;
    { Borrows the table for Name_, opening it on first use. Every successful call
      must be paired with Release_Table. }
    function Acquire_Table(const Name_: RawByteString; out Table: TZDB2Table;
      out Info: TZDB2TableInfo; out Error_Text: string): Boolean;
    procedure Release_Table(Table: TZDB2Table);
    property Dir: U_String read FDir;
    property Opened: Boolean read FOpened;
    property Read_Only: Boolean read FRead_Only;
    { How many table opens this connection has performed: the number a test (or a
      startup log) uses to prove the cache is doing its job. }
    property Table_Loads: Integer read FLoads;
    { Tables currently borrowed by at least one dataset. A connection whose
      datasets all closed must report zero, otherwise a Release was lost. }
    function Active_Tables: Integer;
  end;

implementation

destructor TZDB2_Connection_Entry.Destroy;
begin
  if Table <> nil then
    begin
      Table.Close;
      DisposeObject(Table);
    end;
  inherited Destroy;
end;

constructor TZDB2Connection.Create(const Dir_: U_String);
begin
  inherited Create;
  FDir := Dir_;
  FRead_Only := True;
  FOpened := False;
  FLoads := 0;
  FEntries := TList.Create;
  FGuard := TCriticalSection.Create;
end;

destructor TZDB2Connection.Destroy;
var
  i: Integer;
begin
  Close;
  for i := 0 to FEntries.Count - 1 do
      TZDB2_Connection_Entry(FEntries[i]).Free;
  DisposeObject(FEntries);
  DisposeObject(FGuard);
  inherited Destroy;
end;

function TZDB2Connection.Open(out Error_Text: string; Read_Only_: Boolean): Boolean;
begin
  Result := False;
  Error_Text := '';
  if FOpened then
      exit(True);
  if not Read_Only_ then
    begin
      Error_Text := 'a connection is a reader cache: open it read only, or give the ' +
        'writer its own dataset';
      exit;
    end;
  FCat := TZDB2Catalog.Create(FDir);
  if not FCat.Open(Error_Text, True) then
    begin
      DisposeObject(FCat);
      FCat := nil;
      exit;
    end;
  FRead_Only := True;
  FOpened := True;
  Result := True;
end;

procedure TZDB2Connection.Close;
var
  i: Integer;
begin
  { Datasets that closed properly released their tables; anything still referenced
    belongs to a caller that forgot, and freeing it here would pull the table out
    from under a live dataset. Those entries are left for the destructor. }
  if FCat <> nil then
    begin
      FCat.Close;
      DisposeObject(FCat);
      FCat := nil;
    end;
  FOpened := False;
  for i := FEntries.Count - 1 downto 0 do
      if TZDB2_Connection_Entry(FEntries[i]).Ref_Count <= 0 then
        begin
          TZDB2_Connection_Entry(FEntries[i]).Free;
          FEntries.Delete(i);
        end;
end;

function TZDB2Connection.Find_Entry(const Name_: RawByteString): TZDB2_Connection_Entry;
var
  i: Integer;
begin
  Result := nil;
  for i := 0 to FEntries.Count - 1 do
    if TZDB2_Connection_Entry(FEntries[i]).Name_ = Name_ then
        exit(TZDB2_Connection_Entry(FEntries[i]));
end;

function TZDB2Connection.Active_Tables: Integer;
var
  i: Integer;
begin
  Result := 0;
  FGuard.Enter;
  try
    for i := 0 to FEntries.Count - 1 do
      if TZDB2_Connection_Entry(FEntries[i]).Ref_Count > 0 then
          Inc(Result);
  finally
    FGuard.Leave;
  end;
end;

function TZDB2Connection.Acquire_Table(const Name_: RawByteString;
  out Table: TZDB2Table; out Info: TZDB2TableInfo; out Error_Text: string): Boolean;
var
  e: TZDB2_Connection_Entry;
  err: string;
begin
  Result := False;
  Table := nil;
  Error_Text := '';
  FillChar(Info, SizeOf(Info), 0);
  if not FOpened then
    begin
      Error_Text := 'the connection is not open';
      exit;
    end;
  FGuard.Enter;
  try
    e := Find_Entry(Name_);
    if e = nil then
      begin
        if not FCat.Find(Name_, Info, err) then
          begin
            Error_Text := 'cannot find table "' + string(Name_) + '": ' + err;
            exit;
          end;
        e := TZDB2_Connection_Entry.Create;
        e.Name_ := Name_;
        e.Info := Info;
        e.Table := TZDB2Table.Create(FDir, e.Info);
        if not e.Table.Open(err, True) then
          begin
            Error_Text := 'cannot open table "' + string(Name_) + '": ' + err;
            e.Free;
            exit;
          end;
        Inc(FLoads);
        FEntries.Add(e);
      end;
    Inc(e.Ref_Count);
    Table := e.Table;
    Info := e.Info;
    Result := True;
  finally
    FGuard.Leave;
  end;
end;

procedure TZDB2Connection.Release_Table(Table: TZDB2Table);
var
  i: Integer;
begin
  if Table = nil then
      exit;
  FGuard.Enter;
  try
    for i := 0 to FEntries.Count - 1 do
      if TZDB2_Connection_Entry(FEntries[i]).Table = Table then
        begin
          if TZDB2_Connection_Entry(FEntries[i]).Ref_Count > 0 then
              Dec(TZDB2_Connection_Entry(FEntries[i]).Ref_Count);
          exit;
        end;
  finally
    FGuard.Leave;
  end;
end;

end.

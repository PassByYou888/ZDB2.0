unit _1288_Core;

{ Purchase / sales / stock engine for a real shop, warehouse aware.

  Why this exists
  ---------------
  A shop with two shelves cannot answer "how many do we have" without saying
  which shelf, and cannot answer "what did we make" without knowing what the
  goods cost when they left. Both answers have to come out of the same numbers
  the counter writes, or the month ends with a stock count that does not match
  the money.

  The rules this unit enforces
  ---------------------------
  * Stock lives per warehouse (item + warehouse = one row of qty and value).
    The average cost is always value / qty and is never stored, so no edit can
    make quantity and money disagree.
  * A document has two stages. The entry desk saves a draft (st = 0) and the
    document centre approves it (st = 1). A draft never moves stock, so a
    half-typed purchase cannot show up on the shelf.
  * Approving writes the stock movement *and* a ledger row, so the running
    account can be read back and the book can be proved with one identity:
      sum(stock value) == sum(in qty * cost) - sum(out qty * cost).
  * A mistake is never deleted. The document centre posts a red document that
    walks the same numbers back at the cost they were booked at, and both
    halves stay in the book.
  * Four document kinds cover the work: RK purchase in, CK sales out, DB move
    between warehouses, PD stocktake adjustment.

  One access path
  ---------------
  Everything, reads included, goes through a single SQL session per book, kept
  alive for the life of the process. This is not an optimisation: the engine
  opens a thread backed table per name and tears that engine down on close, and
  its own source warns that doing so once per statement sooner or later wedges
  the marshal pool. A per call dataset was measured doing exactly that - the
  self test froze mid post. One session, statements only, no datasets.

  Everything is relative: the caller passes the book folder, and every file the
  application writes lands beside the exe.
}

{ Port notes (Delphi 13 / VCL -> Lazarus 4.8 / FPC 3.2.2 / LCL).

  The SQL session, the statements and every number are unchanged. Only the
  platform edges moved:

    - System.IOUtils (TFile / TDirectory) is gone. FPC's TEncoding converts through
      a UnicodeString, which decodes and re-encodes with the ANSI code page, so a
      Chinese line written that way lands in the file as mojibake. All text here
      is written as raw UTF-8 bytes (with a BOM for CSV) by the helpers below.
    - TDirectory.Delete cannot remove a folder on this share, so the recursive
      delete goes through the demo Kit.
    - DisposeObject -> FreeAndNil; Z.Define.inc is a Delphi include and is not
      used by FPC.
    - Z.PascalStrings is in the uses clause on purpose: without it FPC appends a
      #0 to U_String and every path the engine builds comes out empty. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Math, StrUtils, Variants,
  Z.PascalStrings, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL;

const
  { Every file this application writes starts with the exe name. }
  CS_Prefix = '_1288_POS_Pro';
  CS_Data_Folder = CS_Prefix + '_data';

  C_Item = 'item';
  C_Wh = 'warehouse';
  C_Partner = 'partner';
  C_Doc = 'doc';
  C_Line = 'dline';
  C_Stock = 'stock';
  C_Ledger = 'ledger';
  { Money actually received or paid. Documents only ever open a balance; without
    this table a customer who pays in full still owes us for ever. }
  C_Settle = 'settle';

  { Document kinds: goods in, goods out, warehouse transfer, stocktake. }
  DK_In = 'RK';
  DK_Out = 'CK';
  DK_Move = 'DB';
  DK_Adjust = 'PD';

  { Settlement directions: money received from a customer, money paid to a
    supplier. They are the only two ways a balance can go down. }
  SK_Receive = 'RC';
  SK_Pay = 'PY';

  { Document stage. Only ST_Posted has touched the shelf. }
  ST_Draft = 0;
  ST_Posted = 1;

type
  { One product. Sale_Price is what we charge; the cost is derived from stock. }
  TItem = record
    Id: Int64;
    Code, Name_, Spec, Unit_, Cate, Barcode, Memo: string;
    Sale_Price, Low_Qty: Double;
    Enabled: Integer;
  end;
  TItemArray = array of TItem;

  { One shelf. Keeper is the person responsible, which is what a stocktake
    dispute is actually about. }
  TWh = record
    Id: Int64;
    Code, Name_, Keeper, Addr: string;
    Enabled: Integer;
  end;
  TWhArray = array of TWh;

  { A partner is a supplier, a customer, or both. Kind_ decides the direction of
    the balance: 'S' we owe him, 'C' he owes us. }
  TPartner = record
    Id: Int64;
    Code, Kind_, Name_, Contact, Phone, Addr: string;
    Balance: Double;
  end;
  TPartnerArray = array of TPartner;

  { One document header. To_Wh_Id is used by DB only, Partner_Id by RK and CK
    only, Origin_Id by a red document (the document it undoes). }
  TDoc = record
    Id, Wh_Id, To_Wh_Id, Partner_Id, Origin_Id: Int64;
    No_, Kind_, Partner, Day, Note_, Op_User: string;
    Amount: Double;
    St, Red, Rev: Integer;
  end;
  TDocArray = array of TDoc;

  { One document line. Cost_ is the unit cost frozen when the line was approved,
    which is what makes a gross margin reportable a month later and a reversal
    exact. }
  TLine = record
    Id, Doc_Id, Item_Id: Int64;
    Qty, Price, Amount, Cost_: Double;
  end;
  TLineArray = array of TLine;

  { Stock on one shelf. Value is money, not a cached average. }
  TStock = record
    Id, Item_Id, Wh_Id: Int64;
    Qty, Value: Double;
  end;
  TStockArray = array of TStock;

  { One movement, written when a document is approved. The ledger is the audit
    trail a stocktake is checked against. }
  TLedger = record
    Id, Item_Id, Wh_Id: Int64;
    Day, No_, Kind_, Partner: string;
    Qty_In, Qty_Out, Unit_Cost, Amount: Double;
    Red: Integer;
  end;
  TLedgerArray = array of TLedger;

  { One settlement: money that really changed hands. St = 0 marks a voided
    entry, which stays in the list so the sequence has no hole and an auditor can
    see that a receipt was withdrawn. }
  TSettle = record
    Id, Partner_Id: Int64;
    No_, Kind_, Partner, Day, Memo, Op_User: string;
    Amount: Double;
    St: Integer;
  end;
  TSettleArray = array of TSettle;

  { The whole book in memory. Windows load this once per refresh and work from
    it; the database stays the source of truth and is re-read after every write. }
  TBook = record
    Items: TItemArray;
    Whs: TWhArray;
    Partners: TPartnerArray;
    Docs: TDocArray;
    Lines: TLineArray;
    Stocks: TStockArray;
    Ledgers: TLedgerArray;
    Settles: TSettleArray;
  end;

  { A line being typed on an entry desk, before it becomes a document row. }
  TDraftLine = record
    Item_Id: Int64;
    Name_, Unit_: string;
    Qty, Price, Cost_: Double;
  end;
  TDraftArray = array of TDraftLine;

  { A header being typed. The desk fills this and calls Save_Doc. }
  TDocHead = record
    Kind_: string;
    Wh_Id, To_Wh_Id, Partner_Id: Int64;
    Day, Note_, Op_User: string;
  end;

{ Files ----------------------------------------------------------------- }

{ Every text file this program writes goes through these four calls, and every
  one of them moves bytes. FPC's TEncoding.UTF8 goes through a UnicodeString,
  which turns Chinese into mojibake on a 936 code page machine, so it is never
  used here. Write_Bom_Text is the variant a spreadsheet wants. }
procedure Write_Raw_Text(const Path_, S: string);
procedure Write_Bom_Text(const Path_, S: string);
function Read_Text(const Path_: string): string;
procedure Append_Line(const Path_, S: string);

{ Numbers --------------------------------------------------------------- }

{ Fixed point from a scaled integer. The float formatters in this build pick up
  a different TFloatFormat from one of the Z units, so a locale with a comma
  decimal separator would otherwise split an SQL statement in half. }
function Fixed_Point(x: Double; Digits: Integer): string;
function Num4(x: Double): string;
function Num2(x: Double): string;
function Money(x: Double): string;
function Qty_S(x: Double): string;
function R2(x: Double): Double;
function Q(const S: string): string;
function Today_S: string;

{ Book --------------------------------------------------------------- }

{ The book this exe owns. Always a folder beside the exe, named from the prefix,
  so the whole application can be copied anywhere and still finds its data. }
function Book_Dir: string;

{ One session per book directory, kept for the life of the process. Call
  Book_Session_Close before the program ends, or before pointing at another
  folder for good. }
procedure Book_Session_Close;

{ ZDB2 keeps a crash-recovery snapshot per flush, named <table>.ZDB2.~SafeFlush(n).
  The snapshots are merged back into the table when it is opened, but the engine
  never removes the files afterwards, so a book folder grows by about a hundred
  of them per session. They are deleted here, and only after the session has been
  closed: by then the merge has already happened, so nothing recoverable is lost.
  Returns how many files were removed. }
function Sweep_Flush_Litter(const Dir_: string): Integer;

function Run_SQL(const Dir_, SQL_: string; out Msg_: string; out Affected_: Integer): Boolean;
function Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
function Load_Book(const Dir_: string; out B: TBook; out Err_: string): Boolean;

{ The shared session, for units that extend the book with their own tables.
  One session per folder is the engine's own rule, so retail code must read
  through this rather than opening a second one. }
function Book_Session(const Dir_: string; out Err_: string): TZDB2SQLSession;

{ Lookups return -1 when absent. }
function Find_Item(const B: TBook; Id: Int64): Integer;
function Find_Wh(const B: TBook; Id: Int64): Integer;
function Find_Partner(const B: TBook; Id: Int64): Integer;
function Find_Stock(const B: TBook; Item_Id, Wh_Id: Int64): Integer;
function Find_Doc(const B: TBook; Id: Int64): Integer;

function Qty_On(const B: TBook; Item_Id, Wh_Id: Int64): Double;
function Val_On(const B: TBook; Item_Id, Wh_Id: Int64): Double;
function Avg_On(const B: TBook; Item_Id, Wh_Id: Int64): Double;

{ Value of everything on every shelf. }
function Book_Value(const B: TBook): Double;
{ Quantity of one item across all warehouses. }
function Item_Qty(const B: TBook; Item_Id: Int64): Double;

{ Master data --------------------------------------------------------- }

function Save_Item(const Dir_: string; const It: TItem; out Err_, Msg_: string): Boolean;
function Save_Wh(const Dir_: string; const W: TWh; out Err_, Msg_: string): Boolean;
function Save_Partner(const Dir_: string; const P: TPartner; out Err_, Msg_: string): Boolean;

{ Stops or restarts a product or a shelf without touching its history. A product
  that has been bought or sold cannot be deleted, only put out of the way. }
function Set_Item_Enabled(const Dir_: string; Id: Int64; Enabled: Boolean; out Err_: string): Boolean;
function Set_Wh_Enabled(const Dir_: string; Id: Int64; Enabled: Boolean; out Err_: string): Boolean;

{ Documents ----------------------------------------------------------- }

{ Writes a header plus its lines with st = 0. Returns the new document id. }
function Save_Doc(const Dir_: string; const H: TDocHead; const D: TDraftArray;
  out Doc_Id: Int64; out No_, Err_: string): Boolean;

{ Approves a draft: moves stock, writes the ledger, settles the balance, writes
  the frozen unit cost back on every line, and only then stamps st = 1. }
function Post_Doc(const Dir_: string; Doc_Id: Int64; out Err_: string): Boolean;

{ Posts the opposite half of an approved document and marks the original. The
  red half carries the same kind plus red = 1, so the report can drop the pair
  without special cases. }
function Reverse_Doc(const Dir_: string; Doc_Id: Int64; out NewNo_, Err_: string): Boolean;

{ Removes a draft only. A posted document has to be reversed, never deleted. }
function Drop_Draft(const Dir_: string; Doc_Id: Int64; out Err_: string): Boolean;

{ Settlements --------------------------------------------------------- }

{ Money received from a customer (SK_Receive) or paid to a supplier (SK_Pay).
  Both push the partner balance down; a payment larger than the balance leaves a
  negative figure, which is a prepayment and is meant to be visible.
  S.No_ is filled in by the call, so a caller shows the number it got. }
function Save_Settle(const Dir_: string; var S: TSettle; out Err_, Msg_: string): Boolean;

{ Flips a settlement to st = 0 and puts the money back on the balance. The row
  is kept: a receipt that was withdrawn is a fact about the day it was withdrawn.
  Clearing a settlement that is already void is refused. }
function Void_Settle(const Dir_: string; Id: Int64; out Err_: string): Boolean;

{ What is still open for one partner, in the direction of that partner's kind. }
function Settle_Open(const B: TBook; Partner_Id: Int64): Double;

{ Reports ------------------------------------------------------------- }

{ Money that came in and went out in a date range, both sides of a reversed
  pair excluded. Cogs is what the goods that left had cost. }
procedure Range_Totals(const B: TBook; const From_, To_: string;
  out Purchase_, Sales_, Cogs_: Double);

{ Receivable from customers and payable to suppliers. }
procedure Partner_Totals(const B: TBook; out Receivable_, Payable_: Double);

{ CSV ----------------------------------------------------------------- }

function Export_Stock_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
function Export_Doc_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
function Export_Ledger_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
function Export_Settle_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;

{ Self test ----------------------------------------------------------- }

{ Rebuilds the book in the given folder from nothing and checks every number.
  The log lands beside the exe so a failure can be read without a debugger.
  Returns the failure count, which the exe uses as its exit code. }
function Pss_Self_Test(const Dir_, LogFile: string): Integer;

var
  { A file name here makes the engine describe every statement and every table
    it touches, appended and flushed immediately so a hang still leaves the last
    finished step behind. Empty in a normal run: the self test only turns it on
    when a book has to be diagnosed. }
  PSS_Debug_File: string;

procedure Trace_Mark(const S: string);

implementation

{ Files --------------------------------------------------------------- }

procedure Write_Raw_Text(const Path_, S: string);
var
  fs: TFileStream;
begin
  ForceDirectories(ExtractFilePath(Path_));
  fs := TFileStream.Create(Path_, fmCreate);
  try
    if Length(S) > 0 then
        fs.WriteBuffer(S[1], Length(S));
  finally
    fs.Free;
  end;
end;

procedure Write_Bom_Text(const Path_, S: string);
const
  BOM: array [0..2] of Byte = ($EF, $BB, $BF);
var
  fs: TFileStream;
begin
  ForceDirectories(ExtractFilePath(Path_));
  fs := TFileStream.Create(Path_, fmCreate);
  try
    fs.WriteBuffer(BOM, 3);
    if Length(S) > 0 then
        fs.WriteBuffer(S[1], Length(S));
  finally
    fs.Free;
  end;
end;

function Read_Text(const Path_: string): string;
var
  fs: TFileStream;
  n: Int64;
begin
  Result := '';
  if not FileExists(Path_) then
      exit;
  fs := TFileStream.Create(Path_, fmOpenRead or fmShareDenyWrite);
  try
    n := fs.Size;
    if n <= 0 then
        exit;
    SetLength(Result, n);
    fs.ReadBuffer(Result[1], n);
  finally
    fs.Free;
  end;
  if (Length(Result) >= 3) and (Byte(Result[1]) = $EF) and (Byte(Result[2]) = $BB)
    and (Byte(Result[3]) = $BF) then
      Delete(Result, 1, 3);
end;

procedure Append_Line(const Path_, S: string);
var
  fs: TFileStream;
  buf: string;
begin
  buf := S + sLineBreak;
  if FileExists(Path_) then
      fs := TFileStream.Create(Path_, fmOpenReadWrite or fmShareDenyWrite)
  else
      fs := TFileStream.Create(Path_, fmCreate);
  try
    fs.Seek(0, soEnd);
    fs.WriteBuffer(buf[1], Length(buf));
  finally
    fs.Free;
  end;
end;

{ Numbers ------------------------------------------------------------- }

function Fixed_Point(x: Double; Digits: Integer): string;
var
  v, scale: Int64;
  frac: string;
  neg: Boolean;
begin
  scale := 1;
  while Digits > 0 do
    begin
      scale := scale * 10;
      Dec(Digits);
    end;
  v := Round(x * scale);
  neg := v < 0;
  if neg then
      v := -v;
  frac := IntToStr(v mod scale);
  while Length(frac) < Length(IntToStr(scale)) - 1 do
      frac := '0' + frac;
  Result := IntToStr(v div scale) + '.' + frac;
  if neg then
      Result := '-' + Result;
end;

function Num4(x: Double): string;
begin
  Result := Fixed_Point(x, 4);
end;

function Num2(x: Double): string;
begin
  Result := Fixed_Point(x, 2);
end;

function Money(x: Double): string;
begin
  Result := Fixed_Point(x, 2);
end;

function Qty_S(x: Double): string;
var
  t: string;
begin
  Result := Fixed_Point(x, 3);
  { Trim trailing zeros so 10.000 reads as 10. }
  if Pos('.', Result) > 0 then
    begin
      while (Length(Result) > 1) and (Result[Length(Result)] = '0') do
          Delete(Result, Length(Result), 1);
      if Result[Length(Result)] = '.' then
          Delete(Result, Length(Result), 1);
    end;
  t := Result;
  if t = '-0' then
      Result := '0';
end;

function R2(x: Double): Double;
begin
  { Round half away from zero at the cent, through an integer, so the value that
    is stored is exactly the value that is displayed. }
  if x < 0 then
      Result := -Int(ABS(x) * 100 + 0.5) / 100
  else
      Result := Int(x * 100 + 0.5) / 100;
end;

function Q(const S: string): string;
begin
  Result := '''' + StringReplace(S, '''', '''''', [rfReplaceAll]) + '''';
end;

function Today_S: string;
begin
  Result := FormatDateTime('yyyy-mm-dd', Now);
end;

{ Debug trail --------------------------------------------------------- }

procedure Trace_Mark(const S: string);
begin
  if PSS_Debug_File = '' then
      exit;
  try
    Append_Line(PSS_Debug_File, S);
  except
  end;
end;

{ Session ------------------------------------------------------------- }

function Book_Dir: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + CS_Data_Folder;
end;

var
  FSess_Dir: string = '';
  FSess: TZDB2SQLSession = nil;
  { The folder the last session pointed at, kept so the exit path can clean it. }
  FLast_Dir: string = '';

procedure Book_Session_Close;
begin
  if FSess <> nil then
    begin
      try
        FSess.Close;
      except
      end;
      FreeAndNil(FSess);
    end;
  FSess_Dir := '';
  { The session is gone, so every snapshot in the folder is stale by now. }
  if umlTrimSpace(FLast_Dir) <> '' then
    try
      Sweep_Flush_Litter(FLast_Dir);
    except
    end;
end;

function Sweep_Flush_Litter(const Dir_: string): Integer;
var
  rec: TSearchRec;
  rr: Integer;
  mask: string;
begin
  Result := 0;
  if not DirectoryExists(Dir_) then
      exit;
  mask := IncludeTrailingPathDelimiter(Dir_) + '*~SafeFlush(*';
  rr := FindFirst(mask, faAnyFile, rec);
  while rr = 0 do
    begin
      if (rec.Name <> '.') and (rec.Name <> '..') then
        try
          if DeleteFile(IncludeTrailingPathDelimiter(Dir_) + rec.Name) then
              Inc(Result);
        except
        end;
      rr := FindNext(rec);
    end;
  FindClose(rec);
end;

{ The one entry point to the engine. A book under a different folder closes the
  previous session first, because the engine keeps one writer per directory and
  holding two would be a lock the next statement waits on. }
function Session_Of(const Dir_: string; out Err_: string): TZDB2SQLSession;
var
  d: string;
begin
  Result := nil;
  Err_ := '';
  d := ExcludeTrailingPathDelimiter(Dir_);
  FLast_Dir := d;
  if FSess <> nil then
    begin
      if SameText(FSess_Dir, d) then
          exit(FSess);
      Book_Session_Close;
    end;
  if not DirectoryExists(d) then
      ForceDirectories(d);
  FSess := TZDB2SQLSession.Create(d);
  try
    if not FSess.Open(Err_) then
      begin
        { One folder admits one writer. When the engine says the book is already
          open, its own sentence is long and reads like a fault; in practice it
          means another window of this program (or a previous copy) still holds
          the folder, which is what the keeper needs to be told. }
        if Pos('already open', Err_) > 0 then
            Err_ := '账套正被另一个本程序窗口使用：同一个数据目录只允许一个写入者。' +
              '请先关掉另一个窗口（或另一份拷贝）再试。原始信息：' + Err_;
        FreeAndNil(FSess);
        exit(nil);
      end;
  except
    on E: Exception do
      begin
        Err_ := E.ClassName + ': ' + E.Message;
        FreeAndNil(FSess);
        exit(nil);
      end;
  end;
  FSess_Dir := d;
  Result := FSess;
end;

{ SQL ----------------------------------------------------------------- }

{ Public wrapper around the private session cache. Retail units read through
  this, so a read never opens a second writer on the same folder. }
function Book_Session(const Dir_: string; out Err_: string): TZDB2SQLSession;
begin
  Result := Session_Of(Dir_, Err_);
end;

function Run_SQL(const Dir_, SQL_: string; out Msg_: string; out Affected_: Integer): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  err: string;
begin
  Result := False;
  Msg_ := '';
  Affected_ := 0;
  Trace_Mark('sql ' + Copy(SQL_, 1, 110));
  sess := Session_Of(Dir_, err);
  if sess = nil then
    begin
      Msg_ := err;
      exit;
    end;
  try
    Result := sess.Execute(SQL_, res);
    Msg_ := res.Message;
    Affected_ := res.Affected;
  except
    on E: Exception do
      begin
        Msg_ := E.ClassName + ': ' + E.Message;
        Result := False;
      end;
  end;
  Trace_Mark('    -> ' + BoolToStr(Result, True) + ' ' + Copy(Msg_, 1, 80));
end;

function Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;

  function Create_One(const SQL_: string): Boolean;
  begin
    Result := Run_SQL(Dir_, SQL_, msg, n);
    if not Result then
      begin
        { CREATE TABLE on an existing table answers "already exists"; that is the
          normal state of a book that has been used before, not a failure. }
        if Pos('exist', LowerCase(msg)) = 0 then
          begin
            Err_ := msg;
            exit;
          end;
        Result := True;
      end;
  end;

begin
  Result := False;
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);

  { A previous run that was killed leaves ZDB2 flush snapshots next to the
    tables. They are never read back, but they confuse anyone looking at the
    folder and grow with every crash, so they go before the first table opens. }
  Sweep_Flush_Litter(Dir_);

  if not Create_One('CREATE TABLE ' + C_Item +
    ' (id BIGINT, code STRING(20), name STRING(60), spec STRING(40), ' +
    'unit STRING(8), cate STRING(20), barcode STRING(32), sale_price CURRENCY, ' +
    'low_qty CURRENCY, enabled INT, memo STRING(80))') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Wh +
    ' (id BIGINT, code STRING(10), name STRING(30), keeper STRING(20), ' +
    'addr STRING(60), enabled INT)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Partner +
    ' (id BIGINT, code STRING(20), kind STRING(8), name STRING(60), ' +
    'contact STRING(20), phone STRING(24), addr STRING(60), balance CURRENCY)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Doc +
    ' (id BIGINT, doc_no STRING(20), kind STRING(4), wh_id BIGINT, to_wh_id BIGINT, ' +
    'partner_id BIGINT, partner STRING(60), day_ STRING(10), note STRING(80), ' +
    'amount CURRENCY, st INT, red INT, rev INT, origin_id BIGINT, op_user STRING(20))') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Line +
    ' (id BIGINT, doc_id BIGINT, item_id BIGINT, qty CURRENCY, price CURRENCY, ' +
    'amount CURRENCY, cost CURRENCY)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Stock +
    ' (id BIGINT, item_id BIGINT, wh_id BIGINT, qty CURRENCY, val CURRENCY)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Ledger +
    ' (id BIGINT, day_ STRING(10), doc_no STRING(20), kind STRING(4), item_id BIGINT, ' +
    'wh_id BIGINT, qty_in CURRENCY, qty_out CURRENCY, unit_cost CURRENCY, ' +
    'amount CURRENCY, partner STRING(60), red INT)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Settle +
    ' (id BIGINT, settle_no STRING(24), kind STRING(4), partner_id BIGINT, ' +
    'partner STRING(60), day_ STRING(10), amount CURRENCY, memo STRING(80), ' +
    'st INT, op_user STRING(20))') then
      exit;
  Result := True;
end;

{ Variant readers. A missing or null cell reads as zero or an empty string
  instead of raising, because a half filled row must not stop a window. }
function V_S(const V: Variant): string;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
      Result := ''
  else
      Result := VarToStr(V);
end;

function V_D(const V: Variant): Double;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
      Result := 0
  else
    try
      Result := VarAsType(V, varDouble);
    except
      Result := 0;
    end;
end;

function V_I(const V: Variant): Int64;
begin
  Result := Round(V_D(V));
end;

{ Reads the whole book with one statement per table, on the cached session. The
  column list is written out so the order never depends on the engine. }
function Load_Book(const Dir_: string; out B: TBook; out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  i, k, cnt: Integer;
  row: TZDB2SQLRow;

  { Runs one SELECT and hands back the result; false when the table is not there
    yet, which is the normal state of a brand new book. }
  function Select_All(const SQL_: string): Boolean;
  begin
    Result := False;
    if not sess.Execute(SQL_, res) then
      begin
        { A catalogue made by an interrupted first start has no tables yet; that
          is an empty book, not a fault to show the keeper. }
        if (Pos('not exist', LowerCase(res.Message)) > 0) or
           (Pos('no table', LowerCase(res.Message)) > 0) then
          begin
            SetLength(res.Rows, 0);
            Result := True;
          end
        else
            Err_ := SQL_ + ' -> ' + res.Message;
        exit;
      end;
    Result := True;
  end;

begin
  Result := False;
  Err_ := '';
  Trace_Mark('load_book ' + Dir_);
  SetLength(B.Items, 0);
  SetLength(B.Whs, 0);
  SetLength(B.Partners, 0);
  SetLength(B.Docs, 0);
  SetLength(B.Lines, 0);
  SetLength(B.Stocks, 0);
  SetLength(B.Ledgers, 0);
  SetLength(B.Settles, 0);

  { A folder without a catalogue has no book yet; an empty book is the right
    answer for the first start, not an error. }
  if not DirectoryExists(Dir_) then
      exit(True);
  if not FileExists(IncludeTrailingPathDelimiter(ExcludeTrailingPathDelimiter(Dir_)) + 'catalog.conf') then
      exit(True);

  sess := Session_Of(Dir_, Err_);
  if sess = nil then
      exit;

  if not Select_All('SELECT id, code, name, spec, unit, cate, barcode, sale_price, ' +
    'low_qty, enabled, memo FROM ' + C_Item) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Items, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Items[i].Id := V_I(row[k]); Inc(k);
      B.Items[i].Code := V_S(row[k]); Inc(k);
      B.Items[i].Name_ := V_S(row[k]); Inc(k);
      B.Items[i].Spec := V_S(row[k]); Inc(k);
      B.Items[i].Unit_ := V_S(row[k]); Inc(k);
      B.Items[i].Cate := V_S(row[k]); Inc(k);
      B.Items[i].Barcode := V_S(row[k]); Inc(k);
      B.Items[i].Sale_Price := V_D(row[k]); Inc(k);
      B.Items[i].Low_Qty := V_D(row[k]); Inc(k);
      B.Items[i].Enabled := V_I(row[k]); Inc(k);
      B.Items[i].Memo := V_S(row[k]);
    end;
  Trace_Mark(Format('  items=%d', [cnt]));

  if not Select_All('SELECT id, code, name, keeper, addr, enabled FROM ' + C_Wh) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Whs, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Whs[i].Id := V_I(row[k]); Inc(k);
      B.Whs[i].Code := V_S(row[k]); Inc(k);
      B.Whs[i].Name_ := V_S(row[k]); Inc(k);
      B.Whs[i].Keeper := V_S(row[k]); Inc(k);
      B.Whs[i].Addr := V_S(row[k]); Inc(k);
      B.Whs[i].Enabled := V_I(row[k]);
    end;
  Trace_Mark(Format('  whs=%d', [cnt]));

  if not Select_All('SELECT id, code, kind, name, contact, phone, addr, balance FROM ' + C_Partner) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Partners, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Partners[i].Id := V_I(row[k]); Inc(k);
      B.Partners[i].Code := V_S(row[k]); Inc(k);
      B.Partners[i].Kind_ := V_S(row[k]); Inc(k);
      B.Partners[i].Name_ := V_S(row[k]); Inc(k);
      B.Partners[i].Contact := V_S(row[k]); Inc(k);
      B.Partners[i].Phone := V_S(row[k]); Inc(k);
      B.Partners[i].Addr := V_S(row[k]); Inc(k);
      B.Partners[i].Balance := V_D(row[k]);
    end;
  Trace_Mark(Format('  partners=%d', [cnt]));

  if not Select_All('SELECT id, doc_no, kind, wh_id, to_wh_id, partner_id, partner, ' +
    'day_, note, amount, st, red, rev, origin_id, op_user FROM ' + C_Doc) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Docs, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Docs[i].Id := V_I(row[k]); Inc(k);
      B.Docs[i].No_ := V_S(row[k]); Inc(k);
      B.Docs[i].Kind_ := V_S(row[k]); Inc(k);
      B.Docs[i].Wh_Id := V_I(row[k]); Inc(k);
      B.Docs[i].To_Wh_Id := V_I(row[k]); Inc(k);
      B.Docs[i].Partner_Id := V_I(row[k]); Inc(k);
      B.Docs[i].Partner := V_S(row[k]); Inc(k);
      B.Docs[i].Day := V_S(row[k]); Inc(k);
      B.Docs[i].Note_ := V_S(row[k]); Inc(k);
      B.Docs[i].Amount := V_D(row[k]); Inc(k);
      B.Docs[i].St := V_I(row[k]); Inc(k);
      B.Docs[i].Red := V_I(row[k]); Inc(k);
      B.Docs[i].Rev := V_I(row[k]); Inc(k);
      B.Docs[i].Origin_Id := V_I(row[k]); Inc(k);
      B.Docs[i].Op_User := V_S(row[k]);
    end;
  Trace_Mark(Format('  docs=%d', [cnt]));

  if not Select_All('SELECT id, doc_id, item_id, qty, price, amount, cost FROM ' + C_Line) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Lines, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Lines[i].Id := V_I(row[k]); Inc(k);
      B.Lines[i].Doc_Id := V_I(row[k]); Inc(k);
      B.Lines[i].Item_Id := V_I(row[k]); Inc(k);
      B.Lines[i].Qty := V_D(row[k]); Inc(k);
      B.Lines[i].Price := V_D(row[k]); Inc(k);
      B.Lines[i].Amount := V_D(row[k]); Inc(k);
      B.Lines[i].Cost_ := V_D(row[k]);
    end;
  Trace_Mark(Format('  lines=%d', [cnt]));

  if not Select_All('SELECT id, item_id, wh_id, qty, val FROM ' + C_Stock) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Stocks, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Stocks[i].Id := V_I(row[k]); Inc(k);
      B.Stocks[i].Item_Id := V_I(row[k]); Inc(k);
      B.Stocks[i].Wh_Id := V_I(row[k]); Inc(k);
      B.Stocks[i].Qty := V_D(row[k]); Inc(k);
      B.Stocks[i].Value := V_D(row[k]);
    end;
  Trace_Mark(Format('  stocks=%d', [cnt]));

  if not Select_All('SELECT id, day_, doc_no, kind, item_id, wh_id, qty_in, qty_out, ' +
    'unit_cost, amount, partner, red FROM ' + C_Ledger) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Ledgers, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Ledgers[i].Id := V_I(row[k]); Inc(k);
      B.Ledgers[i].Day := V_S(row[k]); Inc(k);
      B.Ledgers[i].No_ := V_S(row[k]); Inc(k);
      B.Ledgers[i].Kind_ := V_S(row[k]); Inc(k);
      B.Ledgers[i].Item_Id := V_I(row[k]); Inc(k);
      B.Ledgers[i].Wh_Id := V_I(row[k]); Inc(k);
      B.Ledgers[i].Qty_In := V_D(row[k]); Inc(k);
      B.Ledgers[i].Qty_Out := V_D(row[k]); Inc(k);
      B.Ledgers[i].Unit_Cost := V_D(row[k]); Inc(k);
      B.Ledgers[i].Amount := V_D(row[k]); Inc(k);
      B.Ledgers[i].Partner := V_S(row[k]); Inc(k);
      B.Ledgers[i].Red := V_I(row[k]);
    end;
  Trace_Mark(Format('  ledgers=%d', [cnt]));

  if not Select_All('SELECT id, settle_no, kind, partner_id, partner, day_, amount, ' +
    'memo, st, op_user FROM ' + C_Settle) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Settles, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Settles[i].Id := V_I(row[k]); Inc(k);
      B.Settles[i].No_ := V_S(row[k]); Inc(k);
      B.Settles[i].Kind_ := V_S(row[k]); Inc(k);
      B.Settles[i].Partner_Id := V_I(row[k]); Inc(k);
      B.Settles[i].Partner := V_S(row[k]); Inc(k);
      B.Settles[i].Day := V_S(row[k]); Inc(k);
      B.Settles[i].Amount := V_D(row[k]); Inc(k);
      B.Settles[i].Memo := V_S(row[k]); Inc(k);
      B.Settles[i].St := V_I(row[k]); Inc(k);
      B.Settles[i].Op_User := V_S(row[k]);
    end;
  Trace_Mark(Format('  settles=%d', [cnt]));
  Result := True;
end;

function Find_Item(const B: TBook; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Items) - 1 do
    if B.Items[i].Id = Id then
        exit(i);
end;

function Find_Wh(const B: TBook; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Whs) - 1 do
    if B.Whs[i].Id = Id then
        exit(i);
end;

function Find_Partner(const B: TBook; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Partners) - 1 do
    if B.Partners[i].Id = Id then
        exit(i);
end;

function Find_Stock(const B: TBook; Item_Id, Wh_Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Stocks) - 1 do
    if (B.Stocks[i].Item_Id = Item_Id) and (B.Stocks[i].Wh_Id = Wh_Id) then
        exit(i);
end;

function Find_Doc(const B: TBook; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Docs) - 1 do
    if B.Docs[i].Id = Id then
        exit(i);
end;

function Qty_On(const B: TBook; Item_Id, Wh_Id: Int64): Double;
var
  i: Integer;
begin
  i := Find_Stock(B, Item_Id, Wh_Id);
  if i < 0 then
      Result := 0
  else
      Result := B.Stocks[i].Qty;
end;

function Val_On(const B: TBook; Item_Id, Wh_Id: Int64): Double;
var
  i: Integer;
begin
  i := Find_Stock(B, Item_Id, Wh_Id);
  if i < 0 then
      Result := 0
  else
      Result := B.Stocks[i].Value;
end;

function Avg_On(const B: TBook; Item_Id, Wh_Id: Int64): Double;
var
  q, v: Double;
begin
  q := Qty_On(B, Item_Id, Wh_Id);
  v := Val_On(B, Item_Id, Wh_Id);
  if q <= 0.0000001 then
      Result := 0
  else
      Result := v / q;
end;

function Book_Value(const B: TBook): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Stocks) - 1 do
      Result := Result + B.Stocks[i].Value;
end;

function Item_Qty(const B: TBook; Item_Id: Int64): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Stocks) - 1 do
    if B.Stocks[i].Item_Id = Item_Id then
        Result := Result + B.Stocks[i].Qty;
end;

{ Master data --------------------------------------------------------- }

function Next_Item_Id(const B: TBook): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Items) - 1 do
    if B.Items[i].Id > Result then
        Result := B.Items[i].Id;
  Inc(Result);
end;

function Next_Wh_Id(const B: TBook): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Whs) - 1 do
    if B.Whs[i].Id > Result then
        Result := B.Whs[i].Id;
  Inc(Result);
end;

function Next_Partner_Id(const B: TBook): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Partners) - 1 do
    if B.Partners[i].Id > Result then
        Result := B.Partners[i].Id;
  Inc(Result);
end;

function Save_Item(const Dir_: string; const It: TItem; out Err_, Msg_: string): Boolean;
var
  B: TBook;
  i, n: Integer;
  msg: string;
  id: Int64;
begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  if Trim(It.Code) = '' then
    begin
      Err_ := '商品编码不能为空';
      exit;
    end;
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;

  { The code is the key a person types, so it has to be unique. A different row
    with the same code is refused; the same row keeping its own code is fine. }
  for i := 0 to Length(B.Items) - 1 do
    if (B.Items[i].Code = It.Code) and (B.Items[i].Id <> It.Id) then
      begin
        Err_ := '编码 ' + It.Code + ' 已被 ' + B.Items[i].Name_ + ' 使用';
        exit;
      end;

  if It.Id > 0 then
    begin
      if not Run_SQL(Dir_, Format('UPDATE %s SET code = %s, name = %s, spec = %s, ' +
        'unit = %s, cate = %s, barcode = %s, sale_price = %s, low_qty = %s, ' +
        'enabled = %d, memo = %s WHERE id = %d',
        [C_Item, Q(It.Code), Q(It.Name_), Q(It.Spec), Q(It.Unit_), Q(It.Cate),
         Q(It.Barcode), Num4(It.Sale_Price), Num4(It.Low_Qty), It.Enabled,
         Q(It.Memo), It.Id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Msg_ := '已保存 ' + It.Name_;
      Result := True;
      exit;
    end;

  id := Next_Item_Id(B);
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, code, name, spec, unit, cate, ' +
    'barcode, sale_price, low_qty, enabled, memo) VALUES (%d, %s, %s, %s, %s, %s, ' +
    '%s, %s, %s, %d, %s)',
    [C_Item, id, Q(It.Code), Q(It.Name_), Q(It.Spec), Q(It.Unit_), Q(It.Cate),
     Q(It.Barcode), Num4(It.Sale_Price), Num4(It.Low_Qty), It.Enabled,
     Q(It.Memo)]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Msg_ := '已新增 ' + It.Name_;
  Result := True;
end;

function Save_Wh(const Dir_: string; const W: TWh; out Err_, Msg_: string): Boolean;
var
  B: TBook;
  i, n: Integer;
  msg: string;
  id: Int64;
begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  if Trim(W.Code) = '' then
    begin
      Err_ := '仓库编码不能为空';
      exit;
    end;
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  for i := 0 to Length(B.Whs) - 1 do
    if (B.Whs[i].Code = W.Code) and (B.Whs[i].Id <> W.Id) then
      begin
        Err_ := '仓库编码 ' + W.Code + ' 已存在';
        exit;
      end;

  if W.Id > 0 then
    begin
      if not Run_SQL(Dir_, Format('UPDATE %s SET code = %s, name = %s, keeper = %s, ' +
        'addr = %s, enabled = %d WHERE id = %d',
        [C_Wh, Q(W.Code), Q(W.Name_), Q(W.Keeper), Q(W.Addr), W.Enabled, W.Id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Msg_ := '已保存 ' + W.Name_;
      Result := True;
      exit;
    end;

  id := Next_Wh_Id(B);
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, code, name, keeper, addr, enabled) ' +
    'VALUES (%d, %s, %s, %s, %s, %d)',
    [C_Wh, id, Q(W.Code), Q(W.Name_), Q(W.Keeper), Q(W.Addr), W.Enabled]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Msg_ := '已新增 ' + W.Name_;
  Result := True;
end;

function Save_Partner(const Dir_: string; const P: TPartner; out Err_, Msg_: string): Boolean;
var
  B: TBook;
  i, n: Integer;
  msg: string;
  id: Int64;
begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  if Trim(P.Code) = '' then
    begin
      Err_ := '往来单位编码不能为空';
      exit;
    end;
  if (P.Kind_ <> 'S') and (P.Kind_ <> 'C') then
    begin
      Err_ := '往来单位类型只能是 S 或 C';
      exit;
    end;
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  for i := 0 to Length(B.Partners) - 1 do
    if (B.Partners[i].Code = P.Code) and (B.Partners[i].Id <> P.Id) then
      begin
        Err_ := '编码 ' + P.Code + ' 已被 ' + B.Partners[i].Name_ + ' 使用';
        exit;
      end;

  if P.Id > 0 then
    begin
      if not Run_SQL(Dir_, Format('UPDATE %s SET code = %s, kind = %s, name = %s, ' +
        'contact = %s, phone = %s, addr = %s WHERE id = %d',
        [C_Partner, Q(P.Code), Q(P.Kind_), Q(P.Name_), Q(P.Contact), Q(P.Phone),
         Q(P.Addr), P.Id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Msg_ := '已保存 ' + P.Name_;
      Result := True;
      exit;
    end;

  id := Next_Partner_Id(B);
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, code, kind, name, contact, phone, ' +
    'addr, balance) VALUES (%d, %s, %s, %s, %s, %s, %s, 0)',
    [C_Partner, id, Q(P.Code), Q(P.Kind_), Q(P.Name_), Q(P.Contact), Q(P.Phone),
     Q(P.Addr)]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Msg_ := '已新增 ' + P.Name_;
  Result := True;
end;

function Set_Item_Enabled(const Dir_: string; Id: Int64; Enabled: Boolean; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;
begin
  Err_ := '';
  Result := Run_SQL(Dir_, Format('UPDATE %s SET enabled = %d WHERE id = %d',
    [C_Item, Ord(Enabled), Id]), msg, n);
  if not Result then
      Err_ := msg;
end;

function Set_Wh_Enabled(const Dir_: string; Id: Int64; Enabled: Boolean; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;
begin
  Err_ := '';
  Result := Run_SQL(Dir_, Format('UPDATE %s SET enabled = %d WHERE id = %d',
    [C_Wh, Ord(Enabled), Id]), msg, n);
  if not Result then
      Err_ := msg;
end;

{ Documents ----------------------------------------------------------- }

const
  { Prefix of the document number per kind, so a number says what it is. }
  No_Prefix: array [0..3] of string = ('RK', 'CK', 'DB', 'PD');

function Kind_Index(const Kind_: string): Integer;
begin
  if Kind_ = DK_In then
      Result := 0
  else if Kind_ = DK_Out then
      Result := 1
  else if Kind_ = DK_Move then
      Result := 2
  else if Kind_ = DK_Adjust then
      Result := 3
  else
      Result := -1;
end;

function Next_Doc_No(const B: TBook; const Kind_: string): string;
var
  i, k, best: Integer;
  s: string;
begin
  k := Kind_Index(Kind_);
  if k < 0 then
      k := 0;
  best := 0;
  for i := 0 to Length(B.Docs) - 1 do
    if (B.Docs[i].Kind_ = Kind_) and (Copy(B.Docs[i].No_, 1, 2) = No_Prefix[k]) then
      begin
        s := Copy(B.Docs[i].No_, 3, MaxInt);
        if StrToIntDef(s, 0) > best then
            best := StrToIntDef(s, 0);
      end;
  Result := No_Prefix[k] + Format('%.4d', [best + 1]);
end;

function Max_Doc_Id(const B: TBook): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Docs) - 1 do
    if B.Docs[i].Id > Result then
        Result := B.Docs[i].Id;
  Inc(Result);
end;

function Max_Line_Id(const B: TBook): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Lines) - 1 do
    if B.Lines[i].Id > Result then
        Result := B.Lines[i].Id;
  Inc(Result);
end;

function Save_Doc(const Dir_: string; const H: TDocHead; const D: TDraftArray;
  out Doc_Id: Int64; out No_, Err_: string): Boolean;
var
  B: TBook;
  i, n: Integer;
  msg, partner: string;
  new_id, line_id: Int64;
  amount: Double;
begin
  Result := False;
  Doc_Id := 0;
  No_ := '';
  Err_ := '';
  Trace_Mark(Format('save_doc %s lines=%d wh=%d partner=%d',
    [H.Kind_, Length(D), H.Wh_Id, H.Partner_Id]));
  if Length(D) = 0 then
    begin
      Err_ := '单据没有明细，先加一行';
      exit;
    end;
  if Kind_Index(H.Kind_) < 0 then
    begin
      Err_ := '未知单据类型 ' + H.Kind_;
      exit;
    end;
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;

  if (H.Kind_ = DK_In) or (H.Kind_ = DK_Out) then
    begin
      if Find_Wh(B, H.Wh_Id) < 0 then
        begin
          Err_ := '请选择仓库';
          exit;
        end;
      if Find_Partner(B, H.Partner_Id) < 0 then
        begin
          Err_ := '请选择往来单位';
          exit;
        end;
    end
  else if H.Kind_ = DK_Move then
    begin
      if (Find_Wh(B, H.Wh_Id) < 0) or (Find_Wh(B, H.To_Wh_Id) < 0) then
        begin
          Err_ := '调拨需要来源仓和目标仓';
          exit;
        end;
      if H.Wh_Id = H.To_Wh_Id then
        begin
          Err_ := '调拨的来源仓和目标仓不能相同';
          exit;
        end;
    end
  else
    if Find_Wh(B, H.Wh_Id) < 0 then
      begin
        Err_ := '请选择盘点仓库';
        exit;
      end;

  for i := 0 to Length(D) - 1 do
    begin
      if Find_Item(B, D[i].Item_Id) < 0 then
        begin
          Err_ := '商品不存在';
          exit;
        end;
      if H.Kind_ = DK_Adjust then
        begin
          if D[i].Qty < 0 then
            begin
              Err_ := '盘点数量不能为负';
              exit;
            end;
        end
      else if D[i].Qty <= 0 then
        begin
          Err_ := '数量必须大于 0';
          exit;
        end;
      if (H.Kind_ = DK_In) or (H.Kind_ = DK_Out) then
        if D[i].Price <= 0 then
          begin
            Err_ := '单价必须大于 0';
            exit;
          end;
    end;

  if Find_Partner(B, H.Partner_Id) >= 0 then
      partner := B.Partners[Find_Partner(B, H.Partner_Id)].Name_
  else
      partner := '';

  amount := 0;
  if H.Kind_ <> DK_Adjust then
    for i := 0 to Length(D) - 1 do
        amount := amount + D[i].Qty * D[i].Price;
  amount := R2(amount);

  new_id := Max_Doc_Id(B);
  line_id := Max_Line_Id(B);
  No_ := Next_Doc_No(B, H.Kind_);

  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, doc_no, kind, wh_id, to_wh_id, ' +
    'partner_id, partner, day_, note, amount, st, red, rev, origin_id, op_user) ' +
    'VALUES (%d, %s, %s, %d, %d, %d, %s, %s, %s, %s, %d, 0, 0, 0, %s)',
    [C_Doc, new_id, Q(No_), Q(H.Kind_), H.Wh_Id, H.To_Wh_Id, H.Partner_Id,
     Q(partner), Q(H.Day), Q(H.Note_), Num4(amount), ST_Draft, Q(H.Op_User)]),
    msg, n) then
    begin
      Err_ := '单头写入失败：' + msg;
      exit;
    end;

  for i := 0 to Length(D) - 1 do
    if not Run_SQL(Dir_, Format('INSERT INTO %s (id, doc_id, item_id, qty, price, ' +
      'amount, cost) VALUES (%d, %d, %d, %s, %s, %s, %s)',
      [C_Line, line_id + i, new_id, D[i].Item_Id, Num4(D[i].Qty),
       Num4(D[i].Price), Num4(R2(D[i].Qty * D[i].Price)), Num4(D[i].Cost_)]), msg, n) then
      begin
        Err_ := '明细写入失败：' + msg;
        exit;
      end;

  Doc_Id := new_id;
  Result := True;
end;

{ Applies one movement to one shelf and writes the ledger row.

  Inbound adds qty and money; outbound subtracts qty and money at the cost it
  was valued at; both use the same unit cost that is written on the line, so the
  shelf value and the line can never disagree. }
function Move_One(const Dir_: string; var B: TBook; var Next_Stock_Id, Next_Ledger_Id: Int64;
  const Doc_: TDoc; const Line_: TLine; const Item_Id, Wh_Id: Int64;
  const Inbound: Boolean; const Unit_Cost: Double; out Err_: string): Boolean;
var
  si, n: Integer;
  msg: string;
  new_qty, new_val: Double;
begin
  Result := False;
  Err_ := '';
  Trace_Mark(Format('  move item=%d wh=%d in=%s qty=%s', [Item_Id, Wh_Id,
    BoolToStr(Inbound, True), Num2(Line_.Qty)]));
  si := Find_Stock(B, Item_Id, Wh_Id);
  if si < 0 then
    begin
      { A shelf that has never held this item gets its row here, not in a
        separate "prepare" step that could be forgotten. }
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, item_id, wh_id, qty, val) ' +
        'VALUES (%d, %d, %d, 0, 0)', [C_Stock, Next_Stock_Id, Item_Id, Wh_Id]), msg, n) then
        begin
          Err_ := '库存行创建失败：' + msg;
          exit;
        end;
      SetLength(B.Stocks, Length(B.Stocks) + 1);
      si := Length(B.Stocks) - 1;
      B.Stocks[si].Id := Next_Stock_Id;
      B.Stocks[si].Item_Id := Item_Id;
      B.Stocks[si].Wh_Id := Wh_Id;
      B.Stocks[si].Qty := 0;
      B.Stocks[si].Value := 0;
      Inc(Next_Stock_Id);
    end;

  if Inbound then
    begin
      new_qty := B.Stocks[si].Qty + Line_.Qty;
      new_val := B.Stocks[si].Value + Line_.Qty * Unit_Cost;
    end
  else
    begin
      new_qty := B.Stocks[si].Qty - Line_.Qty;
      new_val := B.Stocks[si].Value - Line_.Qty * Unit_Cost;
    end;

  { A shelf counted down to zero carries no money: a rounding residue would turn
    into an infinite average cost on the next issue. }
  if Abs(new_qty) < 0.0001 then
    begin
      new_qty := 0;
      new_val := 0;
    end;
  new_val := R2(new_val);
  B.Stocks[si].Qty := new_qty;
  B.Stocks[si].Value := new_val;

  if not Run_SQL(Dir_, Format('UPDATE %s SET qty = %s, val = %s WHERE id = %d',
    [C_Stock, Num4(new_qty), Num4(new_val), B.Stocks[si].Id]), msg, n) then
    begin
      Err_ := '库存更新失败：' + msg;
      exit;
    end;

  if Inbound then
    begin
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, day_, doc_no, kind, item_id, ' +
        'wh_id, qty_in, qty_out, unit_cost, amount, partner, red) VALUES ' +
        '(%d, %s, %s, %s, %d, %d, %s, 0, %s, %s, %s, %d)',
        [C_Ledger, Next_Ledger_Id, Q(Doc_.Day), Q(Doc_.No_), Q(Doc_.Kind_),
         Item_Id, Wh_Id, Num4(Line_.Qty), Num4(R2(Unit_Cost)),
         Num4(R2(Line_.Qty * Unit_Cost)), Q(Doc_.Partner), Doc_.Red]), msg, n) then
        begin
          Err_ := '台账写入失败：' + msg;
          exit;
        end;
    end
  else
    begin
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, day_, doc_no, kind, item_id, ' +
        'wh_id, qty_in, qty_out, unit_cost, amount, partner, red) VALUES ' +
        '(%d, %s, %s, %s, %d, %d, 0, %s, %s, %s, %s, %d)',
        [C_Ledger, Next_Ledger_Id, Q(Doc_.Day), Q(Doc_.No_), Q(Doc_.Kind_),
         Item_Id, Wh_Id, Num4(Line_.Qty), Num4(R2(Unit_Cost)),
         Num4(R2(Line_.Qty * Unit_Cost)), Q(Doc_.Partner), Doc_.Red]), msg, n) then
        begin
          Err_ := '台账写入失败：' + msg;
          exit;
        end;
    end;
  Inc(Next_Ledger_Id);
  Result := True;
end;

function Post_Doc(const Dir_: string; Doc_Id: Int64; out Err_: string): Boolean;
var
  B: TBook;
  di, i, n: Integer;
  msg: string;
  doc: TDoc;
  lines: TLineArray;
  need: array of Double;
  next_stock, next_ledger: Int64;
  unit_cost, delta, counted, have: Double;
  inbound: Boolean;
  from_wh, to_wh: Int64;
  pi: Integer;
begin
  Result := False;
  Err_ := '';
  Trace_Mark(Format('post_doc id=%d', [Doc_Id]));
  if not Load_Book(Dir_, B, Err_) then
      exit;
  di := Find_Doc(B, Doc_Id);
  if di < 0 then
    begin
      Err_ := '单据不存在';
      exit;
    end;
  doc := B.Docs[di];
  if doc.St <> ST_Draft then
    begin
      Err_ := doc.No_ + ' 不是草稿，不能重复过账';
      exit;
    end;

  SetLength(lines, 0);
  for i := 0 to Length(B.Lines) - 1 do
    if B.Lines[i].Doc_Id = Doc_Id then
      begin
        SetLength(lines, Length(lines) + 1);
        lines[Length(lines) - 1] := B.Lines[i];
      end;
  if Length(lines) = 0 then
    begin
      Err_ := '单据没有明细';
      exit;
    end;

  { Stock is checked against the sum per shelf, not line by line: two lines of
    eight of an item that has ten must fail as a whole. }
  SetLength(need, Length(B.Stocks));
  if doc.Kind_ = DK_Out then
    for i := 0 to Length(lines) - 1 do
      begin
        pi := Find_Stock(B, lines[i].Item_Id, doc.Wh_Id);
        if pi < 0 then
            Continue;
        need[pi] := need[pi] + lines[i].Qty;
      end;
  if doc.Kind_ = DK_Out then
    for i := 0 to Length(B.Stocks) - 1 do
      if (need[i] > 0) and (B.Stocks[i].Qty + 0.0001 < need[i]) then
        begin
          Err_ := Format('库存不足：%s 现有 %s，需要 %s',
            [B.Items[Find_Item(B, B.Stocks[i].Item_Id)].Name_,
             Qty_S(B.Stocks[i].Qty), Qty_S(need[i])]);
          exit;
        end;

  next_stock := 0;
  for i := 0 to Length(B.Stocks) - 1 do
    if B.Stocks[i].Id >= next_stock then
        next_stock := B.Stocks[i].Id + 1;
  next_ledger := 0;
  for i := 0 to Length(B.Ledgers) - 1 do
    if B.Ledgers[i].Id >= next_ledger then
        next_ledger := B.Ledgers[i].Id + 1;

  from_wh := doc.Wh_Id;
  to_wh := doc.To_Wh_Id;
  if (doc.Kind_ = DK_Move) and (doc.Red = 1) then
    begin
      { The red half of a transfer walks the goods back the other way. }
      from_wh := doc.To_Wh_Id;
      to_wh := doc.Wh_Id;
    end;

  for i := 0 to Length(lines) - 1 do
    begin
      Trace_Mark(Format('  line %d item=%d qty=%s cost=%s', [i, lines[i].Item_Id,
        Num2(lines[i].Qty), Num2(lines[i].Cost_)]));
      case Kind_Index(doc.Kind_) of
        0: begin
             { Purchase in. A red purchase is goods going back to the supplier,
               so it leaves the shelf at the price it came in at. }
             inbound := doc.Red = 0;
             if doc.Red = 1 then
                 unit_cost := lines[i].Cost_
             else
                 unit_cost := lines[i].Price;
             if not Move_One(Dir_, B, next_stock, next_ledger, doc, lines[i],
               lines[i].Item_Id, doc.Wh_Id, inbound, unit_cost, Err_) then
                 exit;
           end;
        1: begin
             { Sales out. A red sale is a customer bringing goods back, so it
               returns at the cost it left at, never at the price it was sold. }
             inbound := doc.Red = 1;
             if doc.Red = 1 then
                 unit_cost := lines[i].Cost_
             else
                 unit_cost := Avg_On(B, lines[i].Item_Id, doc.Wh_Id);
             if not Move_One(Dir_, B, next_stock, next_ledger, doc, lines[i],
               lines[i].Item_Id, doc.Wh_Id, inbound, unit_cost, Err_) then
                 exit;
           end;
        2: begin
             { Transfer: out of one shelf and into another at the same unit
               cost, so the total value in the company does not change. }
             unit_cost := Avg_On(B, lines[i].Item_Id, from_wh);
             if unit_cost <= 0 then
                 unit_cost := lines[i].Price;
             if not Move_One(Dir_, B, next_stock, next_ledger, doc, lines[i],
               lines[i].Item_Id, from_wh, False, unit_cost, Err_) then
                 exit;
             if not Move_One(Dir_, B, next_stock, next_ledger, doc, lines[i],
               lines[i].Item_Id, to_wh, True, unit_cost, Err_) then
                 exit;
           end;
        3: begin
             { Stocktake: the line carries the counted quantity, the book keeps
               the difference, valued at the shelf's own average. }
             counted := lines[i].Qty;
             have := Qty_On(B, lines[i].Item_Id, doc.Wh_Id);
             delta := counted - have;
             if Abs(delta) < 0.0001 then
                 Continue;
             unit_cost := Avg_On(B, lines[i].Item_Id, doc.Wh_Id);
             if unit_cost <= 0 then
                 unit_cost := lines[i].Price;
             lines[i].Qty := Abs(delta);
             inbound := delta > 0;
             if doc.Red = 1 then
                 inbound := not inbound;
             if not Move_One(Dir_, B, next_stock, next_ledger, doc, lines[i],
               lines[i].Item_Id, doc.Wh_Id, inbound, unit_cost, Err_) then
                 exit;
           end;
      end;

      { The frozen cost goes back on the line, so a later reversal and a later
        margin report both read the same number. A stocktake line keeps its
        counted quantity and gets the cost that was used to value the delta. }
      if not Run_SQL(Dir_, Format('UPDATE %s SET cost = %s WHERE id = %d',
        [C_Line, Num4(unit_cost), lines[i].Id]), msg, n) then
        begin
          Err_ := '成本回写失败：' + msg;
          exit;
        end;
    end;

  { Money owed follows the partner, not the paper: goods in from a supplier is
    money we owe, a red purchase is money we no longer owe; the mirror holds for
    a customer. }
  if ((doc.Kind_ = DK_In) or (doc.Kind_ = DK_Out)) and (doc.Partner_Id > 0) then
    begin
      pi := Find_Partner(B, doc.Partner_Id);
      if pi >= 0 then
        begin
          if doc.Red = 0 then
              delta := doc.Amount
          else
              delta := -doc.Amount;
          if not Run_SQL(Dir_, Format('UPDATE %s SET balance = %s WHERE id = %d',
            [C_Partner, Num4(B.Partners[pi].Balance + delta), doc.Partner_Id]), msg, n) then
            begin
              Err_ := '往来余额更新失败：' + msg;
              exit;
            end;
        end;
    end;

  if not Run_SQL(Dir_, Format('UPDATE %s SET st = %d WHERE id = %d',
    [C_Doc, ST_Posted, Doc_Id]), msg, n) then
    begin
      Err_ := '过账状态写入失败：' + msg;
      exit;
    end;

  Result := True;
end;

function Reverse_Doc(const Dir_: string; Doc_Id: Int64; out NewNo_, Err_: string): Boolean;
var
  B: TBook;
  di, i, k, n: Integer;
  msg: string;
  doc: TDoc;
  draft: TDraftArray;
  no: string;
  new_id, line_id: Int64;
begin
  Result := False;
  NewNo_ := '';
  Err_ := '';
  Trace_Mark(Format('reverse_doc id=%d', [Doc_Id]));
  if not Load_Book(Dir_, B, Err_) then
      exit;
  di := Find_Doc(B, Doc_Id);
  if di < 0 then
    begin
      Err_ := '单据不存在';
      exit;
    end;
  doc := B.Docs[di];
  if doc.St <> ST_Posted then
    begin
      Err_ := doc.No_ + ' 还没过账，删掉草稿就行';
      exit;
    end;
  if doc.Red = 1 then
    begin
      Err_ := '红字单不能再冲红';
      exit;
    end;
  if doc.Rev = 1 then
    begin
      Err_ := doc.No_ + ' 已经冲过红了';
      exit;
    end;
  if doc.Kind_ = DK_Adjust then
    begin
      { A stocktake line records the counted quantity, not the difference, so a
        red copy would let the same count be applied twice. The honest way to
        undo a count is to count again. }
      Err_ := doc.No_ + ' 是盘点单，请重新盘点调整，不能冲红';
      exit;
    end;

  k := 0;
  SetLength(draft, 0);
  for i := 0 to Length(B.Lines) - 1 do
    if B.Lines[i].Doc_Id = Doc_Id then
      begin
        SetLength(draft, k + 1);
        draft[k].Item_Id := B.Lines[i].Item_Id;
        draft[k].Name_ := '';
        draft[k].Unit_ := '';
        draft[k].Qty := B.Lines[i].Qty;
        draft[k].Price := B.Lines[i].Price;
        draft[k].Cost_ := B.Lines[i].Cost_;
        Inc(k);
      end;
  if k = 0 then
    begin
      Err_ := '原单没有明细';
      exit;
    end;

  new_id := Max_Doc_Id(B);
  line_id := Max_Line_Id(B);
  no := Next_Doc_No(B, doc.Kind_);
  NewNo_ := no;

  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, doc_no, kind, wh_id, to_wh_id, ' +
    'partner_id, partner, day_, note, amount, st, red, rev, origin_id, op_user) ' +
    'VALUES (%d, %s, %s, %d, %d, %d, %s, %s, %s, %s, %d, 1, 0, %d, %s)',
    [C_Doc, new_id, Q(no), Q(doc.Kind_), doc.Wh_Id, doc.To_Wh_Id, doc.Partner_Id,
     Q(doc.Partner), Q(doc.Day), Q('冲红 ' + doc.No_), Num4(doc.Amount), ST_Draft,
     doc.Id, Q(doc.Op_User)]), msg, n) then
    begin
      Err_ := '红字单头写入失败：' + msg;
      exit;
    end;

  for i := 0 to Length(draft) - 1 do
    if not Run_SQL(Dir_, Format('INSERT INTO %s (id, doc_id, item_id, qty, price, ' +
      'amount, cost) VALUES (%d, %d, %d, %s, %s, %s, %s)',
      [C_Line, line_id + i, new_id, draft[i].Item_Id, Num4(draft[i].Qty),
       Num4(draft[i].Price), Num4(R2(draft[i].Qty * draft[i].Price)),
       Num4(draft[i].Cost_)]), msg, n) then
      begin
        Err_ := '红字明细写入失败：' + msg;
        exit;
      end;

  if not Post_Doc(Dir_, new_id, Err_) then
    begin
      Err_ := '红字单 ' + no + ' 已生成但过账失败：' + Err_;
      exit;
    end;

  if not Run_SQL(Dir_, Format('UPDATE %s SET rev = 1 WHERE id = %d', [C_Doc, Doc_Id]), msg, n) then
    begin
      Err_ := '红字单 ' + no + ' 已过账，但原单标记失败：' + msg;
      exit;
    end;

  Result := True;
end;

function Drop_Draft(const Dir_: string; Doc_Id: Int64; out Err_: string): Boolean;
var
  B: TBook;
  di, n: Integer;
  msg: string;
begin
  Result := False;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  di := Find_Doc(B, Doc_Id);
  if di < 0 then
    begin
      Err_ := '单据不存在';
      exit;
    end;
  if B.Docs[di].St <> ST_Draft then
    begin
      Err_ := '只有草稿能删除，已过账的单据请用冲红';
      exit;
    end;
  if not Run_SQL(Dir_, Format('DELETE FROM %s WHERE doc_id = %d', [C_Line, Doc_Id]), msg, n) then
    begin
      Err_ := '删除明细失败：' + msg;
      exit;
    end;
  if not Run_SQL(Dir_, Format('DELETE FROM %s WHERE id = %d', [C_Doc, Doc_Id]), msg, n) then
    begin
      Err_ := '删除单头失败：' + msg;
      exit;
    end;
  Result := True;
end;

{ Settlements --------------------------------------------------------- }

function Max_Settle_Id(const B: TBook): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Settles) - 1 do
    if B.Settles[i].Id > Result then
        Result := B.Settles[i].Id;
end;

{ RC-202612-001 style. The month comes from the day being booked, not from the
  clock, so a receipt entered late for last month still sorts into last month. }
function Next_Settle_No(const B: TBook; const Kind_, Day: string): string;
var
  i, seq, v: Integer;
  head, ym: string;
begin
  ym := StringReplace(Day, '-', '', [rfReplaceAll]);
  if Length(ym) > 6 then
      ym := Copy(ym, 1, 6);
  head := Kind_ + '-' + ym + '-';
  seq := 0;
  for i := 0 to Length(B.Settles) - 1 do
    if Copy(B.Settles[i].No_, 1, Length(head)) = head then
      begin
        v := StrToIntDef(Copy(B.Settles[i].No_, Length(head) + 1, 8), 0);
        if v > seq then
            seq := v;
      end;
  Result := head + Format('%.3d', [seq + 1]);
end;

function Settle_Open(const B: TBook; Partner_Id: Int64): Double;
var
  pi: Integer;
begin
  pi := Find_Partner(B, Partner_Id);
  if pi < 0 then
      Result := 0
  else
      Result := B.Partners[pi].Balance;
end;

function Save_Settle(const Dir_: string; var S: TSettle; out Err_, Msg_: string): Boolean;
var
  B: TBook;
  pi, n: Integer;
  msg: string;
begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  if S.Amount <= 0 then
    begin
      Err_ := 'settlement amount must be greater than zero';
      exit;
    end;
  if (S.Kind_ <> SK_Receive) and (S.Kind_ <> SK_Pay) then
    begin
      Err_ := 'settlement direction must be RC (received) or PY (paid)';
      exit;
    end;
  pi := Find_Partner(B, S.Partner_Id);
  if pi < 0 then
    begin
      Err_ := 'partner not found';
      exit;
    end;
  { A receipt belongs to a customer and a payment to a supplier. Letting the two
    cross would make the receivable column of the balance report meaningless. }
  if (S.Kind_ = SK_Receive) and (B.Partners[pi].Kind_ <> 'C') then
    begin
      Err_ := 'only a customer can pay us: this partner is a supplier';
      exit;
    end;
  if (S.Kind_ = SK_Pay) and (B.Partners[pi].Kind_ <> 'S') then
    begin
      Err_ := 'only a supplier can be paid: this partner is a customer';
      exit;
    end;

  S.Partner := B.Partners[pi].Name_;
  if umlTrimSpace(S.Day) = '' then
      S.Day := Today_S;
  S.Id := Max_Settle_Id(B) + 1;
  S.No_ := Next_Settle_No(B, S.Kind_, S.Day);
  S.St := 1;

  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, settle_no, kind, partner_id, partner, ' +
    'day_, amount, memo, st, op_user) VALUES (%d, %s, %s, %d, %s, %s, %s, %s, 1, %s)',
    [C_Settle, S.Id, Q(S.No_), Q(S.Kind_), S.Partner_Id, Q(S.Partner), Q(S.Day),
     Num4(S.Amount), Q(S.Memo), Q(S.Op_User)]), msg, n) then
    begin
      Err_ := 'insert settlement failed: ' + msg;
      exit;
    end;

  { Both directions pay the balance down; the sign is decided by the partner
    kind, not by the settlement kind. }
  if not Run_SQL(Dir_, Format('UPDATE %s SET balance = %s WHERE id = %d',
    [C_Partner, Num4(B.Partners[pi].Balance - S.Amount), S.Partner_Id]), msg, n) then
    begin
      Err_ := 'update balance failed: ' + msg;
      exit;
    end;

  Msg_ := S.No_ + '  ' + Money(S.Amount);
  Result := True;
end;

function Void_Settle(const Dir_: string; Id: Int64; out Err_: string): Boolean;
var
  B: TBook;
  si, pi, n: Integer;
  msg: string;
begin
  Result := False;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  si := -1;
  for n := 0 to Length(B.Settles) - 1 do
    if B.Settles[n].Id = Id then
      begin
        si := n;
        Break;
      end;
  if si < 0 then
    begin
      Err_ := 'settlement not found';
      exit;
    end;
  if B.Settles[si].St <> 1 then
    begin
      Err_ := 'settlement is already void';
      exit;
    end;
  pi := Find_Partner(B, B.Settles[si].Partner_Id);
  if not Run_SQL(Dir_, Format('UPDATE %s SET st = 0 WHERE id = %d', [C_Settle, Id]), msg, n) then
    begin
      Err_ := 'void settlement failed: ' + msg;
      exit;
    end;
  { The money never left after all, so the balance goes back up. The row stays
    with st = 0: deleting it would renumber nothing but would hide the fact. }
  if pi >= 0 then
    if not Run_SQL(Dir_, Format('UPDATE %s SET balance = %s WHERE id = %d',
      [C_Partner, Num4(B.Partners[pi].Balance + B.Settles[si].Amount),
       B.Settles[si].Partner_Id]), msg, n) then
      begin
        Err_ := 'restore balance failed: ' + msg;
        exit;
      end;
  Result := True;
end;

{ Reports ------------------------------------------------------------- }

procedure Range_Totals(const B: TBook; const From_, To_: string;
  out Purchase_, Sales_, Cogs_: Double);
var
  i, j: Integer;
begin
  Purchase_ := 0;
  Sales_ := 0;
  Cogs_ := 0;
  for i := 0 to Length(B.Docs) - 1 do
    begin
      if B.Docs[i].St <> ST_Posted then
          Continue;
      { A reversed pair nets to zero: the original is dropped by Rev and its red
        twin by Red, so neither side of the pair reaches the report. }
      if (B.Docs[i].Red = 1) or (B.Docs[i].Rev = 1) then
          Continue;
      if (From_ <> '') and (B.Docs[i].Day < From_) then
          Continue;
      if (To_ <> '') and (B.Docs[i].Day > To_) then
          Continue;
      if B.Docs[i].Kind_ = DK_In then
          Purchase_ := Purchase_ + B.Docs[i].Amount
      else if B.Docs[i].Kind_ = DK_Out then
        begin
          Sales_ := Sales_ + B.Docs[i].Amount;
          { Cost of goods sold comes off the lines, where the unit cost was
            frozen when the goods left; today's average would answer a different
            question. }
          for j := 0 to Length(B.Lines) - 1 do
            if B.Lines[j].Doc_Id = B.Docs[i].Id then
                Cogs_ := Cogs_ + B.Lines[j].Qty * B.Lines[j].Cost_;
        end;
    end;
end;

procedure Partner_Totals(const B: TBook; out Receivable_, Payable_: Double);
var
  i: Integer;
begin
  Receivable_ := 0;
  Payable_ := 0;
  for i := 0 to Length(B.Partners) - 1 do
    if B.Partners[i].Kind_ = 'S' then
        Payable_ := Payable_ + B.Partners[i].Balance
    else
        Receivable_ := Receivable_ + B.Partners[i].Balance;
end;

{ CSV ----------------------------------------------------------------- }

function Csv_Cell(const S: string): string;
begin
  if (Pos(',', S) > 0) or (Pos('"', S) > 0) or (Pos(#13, S) > 0) or (Pos(#10, S) > 0) then
      Result := '"' + StringReplace(S, '"', '""', [rfReplaceAll]) + '"'
  else
      Result := S;
end;

function Save_Csv(const Path_: string; sl: TStringList; out Err_: string): Boolean;
begin
  Result := False;
  try
    ForceDirectories(ExtractFilePath(Path_));
    Write_Bom_Text(Path_, sl.Text);
    Result := True;
  except
    on E: Exception do
        Err_ := E.Message;
  end;
end;

function Export_Stock_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
var
  sl: TStringList;
  i, wi, ii: Integer;
  avg: Double;
begin
  Rows_ := 0;
  Err_ := '';
  sl := TStringList.Create;
  try
    sl.Add('仓库,编码,名称,规格,单位,数量,均价,金额,安全库存,预警');
    for i := 0 to Length(B.Stocks) - 1 do
      begin
        wi := Find_Wh(B, B.Stocks[i].Wh_Id);
        ii := Find_Item(B, B.Stocks[i].Item_Id);
        if (wi < 0) or (ii < 0) then
            Continue;
        if B.Stocks[i].Qty > 0 then
            avg := B.Stocks[i].Value / B.Stocks[i].Qty
        else
            avg := 0;
        sl.Add(Format('%s,%s,%s,%s,%s,%s,%s,%s,%s,%s',
          [Csv_Cell(B.Whs[wi].Name_), Csv_Cell(B.Items[ii].Code),
           Csv_Cell(B.Items[ii].Name_), Csv_Cell(B.Items[ii].Spec),
           Csv_Cell(B.Items[ii].Unit_), Num2(B.Stocks[i].Qty), Num2(avg),
           Num2(B.Stocks[i].Value), Num2(B.Items[ii].Low_Qty),
           IfThen((B.Items[ii].Low_Qty > 0) and (B.Stocks[i].Qty <= B.Items[ii].Low_Qty),
             '低', '')]));
        Inc(Rows_);
      end;
    Result := Save_Csv(Path_, sl, Err_);
  finally
    sl.Free;
  end;
end;

function Export_Doc_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
var
  sl: TStringList;
  i: Integer;
  state, w1, w2: string;
begin
  Rows_ := 0;
  Err_ := '';
  sl := TStringList.Create;
  try
    sl.Add('单号,类型,仓库,目标仓,往来单位,日期,金额,状态,备注');
    for i := 0 to Length(B.Docs) - 1 do
      begin
        if B.Docs[i].Red = 1 then
            state := '红字'
        else if B.Docs[i].Rev = 1 then
            state := '已冲红'
        else if B.Docs[i].St = ST_Posted then
            state := '已过账'
        else
            state := '草稿';
        w1 := '';
        w2 := '';
        if Find_Wh(B, B.Docs[i].Wh_Id) >= 0 then
            w1 := B.Whs[Find_Wh(B, B.Docs[i].Wh_Id)].Name_;
        if Find_Wh(B, B.Docs[i].To_Wh_Id) >= 0 then
            w2 := B.Whs[Find_Wh(B, B.Docs[i].To_Wh_Id)].Name_;
        sl.Add(Format('%s,%s,%s,%s,%s,%s,%s,%s,%s',
          [Csv_Cell(B.Docs[i].No_), Csv_Cell(B.Docs[i].Kind_), Csv_Cell(w1),
           Csv_Cell(w2), Csv_Cell(B.Docs[i].Partner), Csv_Cell(B.Docs[i].Day),
           Num2(B.Docs[i].Amount), Csv_Cell(state), Csv_Cell(B.Docs[i].Note_)]));
        Inc(Rows_);
      end;
    Result := Save_Csv(Path_, sl, Err_);
  finally
    sl.Free;
  end;
end;

function Export_Ledger_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
var
  sl: TStringList;
  i, ii, wi: Integer;
begin
  Rows_ := 0;
  Err_ := '';
  sl := TStringList.Create;
  try
    sl.Add('日期,单号,类型,仓库,编码,名称,入库,出库,单位成本,金额,往来单位,红字');
    for i := 0 to Length(B.Ledgers) - 1 do
      begin
        ii := Find_Item(B, B.Ledgers[i].Item_Id);
        wi := Find_Wh(B, B.Ledgers[i].Wh_Id);
        if ii < 0 then
            Continue;
        sl.Add(Format('%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s',
          [Csv_Cell(B.Ledgers[i].Day), Csv_Cell(B.Ledgers[i].No_),
           Csv_Cell(B.Ledgers[i].Kind_),
           Csv_Cell(IfThen(wi >= 0, B.Whs[wi].Name_, '')),
           Csv_Cell(B.Items[ii].Code), Csv_Cell(B.Items[ii].Name_),
           Num2(B.Ledgers[i].Qty_In), Num2(B.Ledgers[i].Qty_Out),
           Num2(B.Ledgers[i].Unit_Cost), Num2(B.Ledgers[i].Amount),
           Csv_Cell(B.Ledgers[i].Partner),
           IfThen(B.Ledgers[i].Red = 1, '红字', '')]));
        Inc(Rows_);
      end;
    Result := Save_Csv(Path_, sl, Err_);
  finally
    sl.Free;
  end;
end;

function Export_Settle_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
var
  sl: TStringList;
  i: Integer;
begin
  Rows_ := 0;
  Err_ := '';
  sl := TStringList.Create;
  try
    sl.Add('日期,单号,方向,往来单位,金额,摘要,状态');
    for i := 0 to Length(B.Settles) - 1 do
      begin
        sl.Add(Format('%s,%s,%s,%s,%s,%s,%s',
          [Csv_Cell(B.Settles[i].Day), Csv_Cell(B.Settles[i].No_),
           Csv_Cell(IfThen(B.Settles[i].Kind_ = SK_Receive, '收款', '付款')),
           Csv_Cell(B.Settles[i].Partner), Num2(B.Settles[i].Amount),
           Csv_Cell(B.Settles[i].Memo),
           IfThen(B.Settles[i].St = 1, '有效', '作废')]));
        Inc(Rows_);
      end;
    Result := Save_Csv(Path_, sl, Err_);
  finally
    sl.Free;
  end;
end;

{ Self test ----------------------------------------------------------- }

type
  TSelfCheck = record
    Pass_, Fail_: Integer;
    Log_: TStringList;
  end;

function Make_Wh(const Code, Name_, Keeper, Addr: string): TWh;
begin
  Result.Id := 0;
  Result.Code := Code;
  Result.Name_ := Name_;
  Result.Keeper := Keeper;
  Result.Addr := Addr;
  Result.Enabled := 1;
end;

function Make_Item(const Code, Name_, Spec, Unit_: string;
  Sale_Price, Low_Qty: Double): TItem;
begin
  Result.Id := 0;
  Result.Code := Code;
  Result.Name_ := Name_;
  Result.Spec := Spec;
  Result.Unit_ := Unit_;
  Result.Cate := '';
  Result.Barcode := '';
  Result.Memo := '';
  Result.Sale_Price := Sale_Price;
  Result.Low_Qty := Low_Qty;
  Result.Enabled := 1;
end;

function Make_Partner(const Code, Kind_, Name_, Contact, Phone: string): TPartner;
begin
  Result.Id := 0;
  Result.Code := Code;
  Result.Kind_ := Kind_;
  Result.Name_ := Name_;
  Result.Contact := Contact;
  Result.Phone := Phone;
  Result.Addr := '';
  Result.Balance := 0;
end;

procedure Chk(var S: TSelfCheck; const Cond: Boolean; const What_, Detail: string);
begin
  if Cond then
    begin
      Inc(S.Pass_);
      S.Log_.Add('PASS  ' + What_);
    end
  else
    begin
      Inc(S.Fail_);
      S.Log_.Add('FAIL  ' + What_ + '   [' + Detail + ']');
    end;
end;

function Id_Item(const B: TBook; const Code: string): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Items) - 1 do
    if B.Items[i].Code = Code then
        exit(B.Items[i].Id);
end;

function Id_Wh(const B: TBook; const Code: string): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Whs) - 1 do
    if B.Whs[i].Code = Code then
        exit(B.Whs[i].Id);
end;

function Id_Partner(const B: TBook; const Code: string): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Partners) - 1 do
    if B.Partners[i].Code = Code then
        exit(B.Partners[i].Id);
end;

function Add_Line(var A: TDraftArray; Item_Id: Int64; Qty, Price: Double): Integer;
begin
  Result := Length(A);
  SetLength(A, Result + 1);
  A[Result].Item_Id := Item_Id;
  A[Result].Name_ := '';
  A[Result].Unit_ := '';
  A[Result].Qty := Qty;
  A[Result].Price := Price;
  A[Result].Cost_ := 0;
end;

function Near(const a, b: Double): Boolean;
begin
  Result := Abs(a - b) < 0.02;
end;

function Pss_Self_Test(const Dir_, LogFile: string): Integer;
var
  S: TSelfCheck;
  B: TBook;
  D: TDraftArray;
  H: TDocHead;
  err, msg, no: string;
  a_id, b_id, c_id, w1, w2, s_id, cus_id: Int64;
  doc2, doc3, docid: Int64;
  purchase, sales, cogs, recv, payable: Double;
  rows, i: Integer;
  in_v, out_v: Double;
  ok: Boolean;
  sl: TStringList;
  st: TSettle;
  settle_id: Int64;

  function Reload: Boolean;
  begin
    Result := Load_Book(Dir_, B, err);
  end;

  { A fresh folder per run: the test must never read yesterday's numbers, and a
    mapped drive does not always allow removing the folder itself, so only the
    files inside are removed and the folder is reused. }
  procedure Clear_Folder(const Path_: string);
  var
    rec: TSearchRec;
    rr: Integer;
    base: string;
  begin
    if not DirectoryExists(Path_) then
      begin
        ForceDirectories(Path_);
        exit;
      end;
    base := IncludeTrailingPathDelimiter(Path_);
    rr := FindFirst(base + '*', faAnyFile, rec);
    if rr = 0 then
      try
        repeat
          if (rec.Name <> '.') and (rec.Name <> '..') then
            begin
              if (rec.Attr and faDirectory) <> 0 then
                  Clear_Folder(base + rec.Name)
              else
                try
                  DeleteFile(base + rec.Name);
                except
                end;
            end;
        until FindNext(rec) <> 0;
      finally
        FindClose(rec);
      end;
  end;

begin
  S.Pass_ := 0;
  S.Fail_ := 0;
  S.Log_ := TStringList.Create;
  try
    S.Log_.Add('PSS self test');
    S.Log_.Add('book: ' + Dir_);
    Trace_Mark('=== selftest begin');

    Clear_Folder(Dir_);
    Book_Session_Close;
    ok := Ensure_Schema(Dir_, err);
    Chk(S, ok, 'schema created', err);
    if not ok then
        exit(S.Fail_ + 1);

    { Master data. }
    ok := Save_Wh(Dir_, Make_Wh('W01', '主仓', '张三', '库房 A 区'), err, msg);
    Chk(S, ok, 'add warehouse 1', err + msg);
    ok := Save_Wh(Dir_, Make_Wh('W02', '门店仓', '李四', '门市后间'), err, msg);
    Chk(S, ok, 'add warehouse 2', err + msg);
    ok := Save_Item(Dir_, Make_Item('P001', '六角扳手', '8mm', '把', 150, 5), err, msg);
    Chk(S, ok, 'add item P001', err + msg);
    ok := Save_Item(Dir_, Make_Item('P002', '冲击钻', '800W', '台', 800, 2), err, msg);
    Chk(S, ok, 'add item P002', err + msg);
    ok := Save_Item(Dir_, Make_Item('P003', '切割片', '100mm', '片', 5, 50), err, msg);
    Chk(S, ok, 'add item P003', err + msg);
    ok := Save_Partner(Dir_, Make_Partner('S01', 'S', '恒达五金', '王经理', '028-88880001'), err, msg);
    Chk(S, ok, 'add supplier', err + msg);
    ok := Save_Partner(Dir_, Make_Partner('C01', 'C', '锦江装饰', '赵工', '028-88880002'), err, msg);
    Chk(S, ok, 'add customer', err + msg);

    { The same code twice has to be refused, otherwise the book has two rows a
      person cannot tell apart. }
    ok := Save_Item(Dir_, Make_Item('P001', '重名件', '', '个', 1, 0), err, msg);
    Chk(S, not ok, 'duplicate item code refused', err);

    ok := Reload;
    Chk(S, ok, 'book loads', err);
    if not ok then
        exit(S.Fail_ + 1);

    a_id := Id_Item(B, 'P001');
    b_id := Id_Item(B, 'P002');
    c_id := Id_Item(B, 'P003');
    w1 := Id_Wh(B, 'W01');
    w2 := Id_Wh(B, 'W02');
    s_id := Id_Partner(B, 'S01');
    cus_id := Id_Partner(B, 'C01');
    Chk(S, (a_id > 0) and (b_id > 0) and (c_id > 0), 'item ids resolved', '');
    Chk(S, (w1 > 0) and (w2 > 0), 'warehouse ids resolved', '');
    Chk(S, (s_id > 0) and (cus_id > 0), 'partner ids resolved', '');

    { Purchase into the main warehouse: 10 x 100 and 20 x 50. }
    SetLength(D, 0);
    Add_Line(D, a_id, 10, 100);
    Add_Line(D, b_id, 20, 50);
    H.Kind_ := DK_In;
    H.Wh_Id := w1;
    H.To_Wh_Id := 0;
    H.Partner_Id := s_id;
    H.Day := '2026-12-01';
    H.Note_ := '首批进货';
    H.Op_User := 'selftest';
    ok := Save_Doc(Dir_, H, D, docid, no, err);
    Chk(S, ok and (docid > 0), 'save purchase draft', err);
    ok := Post_Doc(Dir_, docid, err);
    Chk(S, ok, 'post purchase', err);

    Reload;
    Chk(S, Near(Qty_On(B, a_id, w1), 10) and Near(Val_On(B, a_id, w1), 1000),
      'stock A 10 / 1000 on W01',
      Qty_S(Qty_On(B, a_id, w1)) + ' / ' + Money(Val_On(B, a_id, w1)));
    Chk(S, Near(Qty_On(B, b_id, w1), 20) and Near(Val_On(B, b_id, w1), 1000),
      'stock B 20 / 1000 on W01', Money(Val_On(B, b_id, w1)));
    Chk(S, Near(Book_Value(B), 2000), 'book value 2000', Money(Book_Value(B)));
    Chk(S, Near(B.Partners[Find_Partner(B, s_id)].Balance, 2000),
      'payable 2000', Money(B.Partners[Find_Partner(B, s_id)].Balance));

    { Second purchase into the shop at a different price, which is exactly what
      makes a per warehouse average necessary. }
    SetLength(D, 0);
    Add_Line(D, a_id, 5, 120);
    H.Kind_ := DK_In;
    H.Wh_Id := w2;
    H.Partner_Id := s_id;
    H.Day := '2026-12-02';
    H.Note_ := '门店补货';
    ok := Save_Doc(Dir_, H, D, docid, no, err);
    Chk(S, ok, 'save purchase 2', err);
    ok := Post_Doc(Dir_, docid, err);
    Chk(S, ok, 'post purchase 2', err);

    Reload;
    Chk(S, Near(Qty_On(B, a_id, w2), 5) and Near(Val_On(B, a_id, w2), 600),
      'stock A 5 / 600 on W02', Money(Val_On(B, a_id, w2)));
    Chk(S, Near(Item_Qty(B, a_id), 15), 'item A total 15', Qty_S(Item_Qty(B, a_id)));
    Chk(S, Near(Book_Value(B), 2600), 'book value 2600', Money(Book_Value(B)));
    Chk(S, Near(Avg_On(B, a_id, w1), 100), 'avg A on W01 is 100', Num2(Avg_On(B, a_id, w1)));
    Chk(S, Near(Avg_On(B, a_id, w2), 120), 'avg A on W02 is 120', Num2(Avg_On(B, a_id, w2)));

    { Sale of 4 at 150 from the main warehouse. }
    SetLength(D, 0);
    Add_Line(D, a_id, 4, 150);
    H.Kind_ := DK_Out;
    H.Wh_Id := w1;
    H.Partner_Id := cus_id;
    H.Day := '2026-12-03';
    H.Note_ := '销售';
    ok := Save_Doc(Dir_, H, D, doc3, no, err);
    Chk(S, ok, 'save sale', err);
    ok := Post_Doc(Dir_, doc3, err);
    Chk(S, ok, 'post sale', err);

    Reload;
    Chk(S, Near(Qty_On(B, a_id, w1), 6) and Near(Val_On(B, a_id, w1), 600),
      'sale leaves 6 / 600 on W01', Money(Val_On(B, a_id, w1)));
    Chk(S, Near(B.Partners[Find_Partner(B, cus_id)].Balance, 600),
      'receivable 600', Money(B.Partners[Find_Partner(B, cus_id)].Balance));
    Chk(S, Near(Book_Value(B), 2200), 'book value 2200', Money(Book_Value(B)));

    Range_Totals(B, '2026-12-01', '2026-12-31', purchase, sales, cogs);
    Chk(S, Near(purchase, 2600), 'range purchase 2600', Money(purchase));
    Chk(S, Near(sales, 600), 'range sales 600', Money(sales));
    Chk(S, Near(cogs, 400), 'range cogs 400', Money(cogs));

    { Eight against six on the shelf has to be refused as a whole document. }
    SetLength(D, 0);
    Add_Line(D, a_id, 8, 150);
    H.Kind_ := DK_Out;
    H.Wh_Id := w1;
    H.Partner_Id := cus_id;
    H.Day := '2026-12-04';
    ok := Save_Doc(Dir_, H, D, docid, no, err);
    Chk(S, ok, 'save oversell draft', err);
    ok := Post_Doc(Dir_, docid, err);
    Chk(S, not ok, 'oversell refused', err);
    Reload;
    Chk(S, Near(Qty_On(B, a_id, w1), 6), 'stock untouched after refused post',
      Qty_S(Qty_On(B, a_id, w1)));
    Drop_Draft(Dir_, docid, err);

    { Transfer 2 to the shop; the company owns the same money before and after. }
    SetLength(D, 0);
    Add_Line(D, a_id, 2, 0);
    H.Kind_ := DK_Move;
    H.Wh_Id := w1;
    H.To_Wh_Id := w2;
    H.Partner_Id := 0;
    H.Day := '2026-12-05';
    H.Note_ := '调拨';
    ok := Save_Doc(Dir_, H, D, docid, no, err);
    Chk(S, ok, 'save transfer', err);
    ok := Post_Doc(Dir_, docid, err);
    Chk(S, ok, 'post transfer', err);

    Reload;
    Chk(S, Near(Qty_On(B, a_id, w1), 4) and Near(Val_On(B, a_id, w1), 400),
      'transfer leaves 4 / 400 on W01', Money(Val_On(B, a_id, w1)));
    Chk(S, Near(Qty_On(B, a_id, w2), 7) and Near(Val_On(B, a_id, w2), 800),
      'transfer puts 7 / 800 on W02', Money(Val_On(B, a_id, w2)));
    Chk(S, Near(Book_Value(B), 2200), 'transfer keeps book value 2200', Money(Book_Value(B)));

    { Stocktake on the shop: 7 on the book, 6 counted. }
    SetLength(D, 0);
    Add_Line(D, a_id, 6, 0);
    H.Kind_ := DK_Adjust;
    H.Wh_Id := w2;
    H.To_Wh_Id := 0;
    H.Partner_Id := 0;
    H.Day := '2026-12-06';
    H.Note_ := '月度盘点';
    ok := Save_Doc(Dir_, H, D, docid, no, err);
    Chk(S, ok, 'save stocktake', err);
    ok := Post_Doc(Dir_, docid, err);
    Chk(S, ok, 'post stocktake', err);
    ok := Reverse_Doc(Dir_, docid, no, err);
    Chk(S, not ok, 'stocktake cannot be reversed', err);

    Reload;
    Chk(S, Near(Qty_On(B, a_id, w2), 6), 'stocktake leaves 6 on W02',
      Qty_S(Qty_On(B, a_id, w2)));
    Chk(S, Near(Val_On(B, a_id, w2), 685.71), 'stocktake value 685.71',
      Money(Val_On(B, a_id, w2)));

    { The sale was a mistake: reverse it and the goods come back at the cost
      they left at, not at the price they were sold for. }
    ok := Reverse_Doc(Dir_, doc3, no, err);
    Chk(S, ok, 'reverse sale', err);
    Chk(S, no = 'CK0002', 'red sale numbered CK0002', no);

    Reload;
    Chk(S, Near(Qty_On(B, a_id, w1), 8) and Near(Val_On(B, a_id, w1), 800),
      'reversal returns 8 / 800 to W01', Money(Val_On(B, a_id, w1)));
    Chk(S, Near(B.Partners[Find_Partner(B, cus_id)].Balance, 0),
      'receivable back to 0', Money(B.Partners[Find_Partner(B, cus_id)].Balance));
    Chk(S, B.Docs[Find_Doc(B, doc3)].Rev = 1, 'original sale marked reversed', '');
    Range_Totals(B, '2026-12-01', '2026-12-31', purchase, sales, cogs);
    Chk(S, Near(sales, 0) and Near(cogs, 0), 'reversed pair out of the report',
      Money(sales) + ' / ' + Money(cogs));

    ok := Reverse_Doc(Dir_, doc3, no, err);
    Chk(S, not ok, 'double reversal refused', err);

    { The shop purchase goes back to the supplier: five out at the 120 it came
      in at, which is the whole point of freezing the cost on the line. }
    ok := Reverse_Doc(Dir_, 0, no, err);
    Chk(S, not ok, 'reverse of unknown document refused', err);
    Reload;
    doc2 := 0;
    for i := 0 to Length(B.Docs) - 1 do
      if (B.Docs[i].Kind_ = DK_In) and (B.Docs[i].Note_ = '门店补货') then
          doc2 := B.Docs[i].Id;
    Chk(S, doc2 > 0, 'shop purchase found', '');
    ok := Reverse_Doc(Dir_, doc2, no, err);
    Chk(S, ok, 'reverse shop purchase', err);
    Chk(S, no = 'RK0003', 'red purchase numbered RK0003', no);

    Reload;
    Chk(S, Near(Qty_On(B, a_id, w2), 1) and Near(Val_On(B, a_id, w2), 85.71),
      'red purchase leaves 1 / 85.71 on W02', Money(Val_On(B, a_id, w2)));
    Chk(S, Near(B.Partners[Find_Partner(B, s_id)].Balance, 2000),
      'payable back to 2000', Money(B.Partners[Find_Partner(B, s_id)].Balance));

    { A draft alone never moves stock, and a draft can be dropped. }
    SetLength(D, 0);
    Add_Line(D, c_id, 30, 4);
    H.Kind_ := DK_In;
    H.Wh_Id := w1;
    H.Partner_Id := s_id;
    H.Day := '2026-12-07';
    H.Note_ := '草稿';
    ok := Save_Doc(Dir_, H, D, docid, no, err);
    Chk(S, ok, 'save draft', err);
    Reload;
    Chk(S, Near(Qty_On(B, c_id, w1), 0), 'draft does not move stock',
      Qty_S(Qty_On(B, c_id, w1)));
    ok := Drop_Draft(Dir_, docid, err);
    Chk(S, ok, 'drop draft', err);
    Reload;
    Chk(S, Find_Doc(B, docid) < 0, 'draft gone', '');

    { A posted document cannot be deleted, only reversed. }
    ok := Drop_Draft(Dir_, doc2, err);
    Chk(S, not ok, 'posted document cannot be dropped', err);

    { The identity that proves the book: what the shelves hold is exactly what
      came in minus what went out, at the cost each movement was booked at. }
    in_v := 0;
    out_v := 0;
    for i := 0 to Length(B.Ledgers) - 1 do
      begin
        in_v := in_v + B.Ledgers[i].Qty_In * B.Ledgers[i].Unit_Cost;
        out_v := out_v + B.Ledgers[i].Qty_Out * B.Ledgers[i].Unit_Cost;
      end;
    Chk(S, Near(in_v - out_v, Book_Value(B)), 'shelf value equals ledger',
      Money(in_v - out_v) + ' vs ' + Money(Book_Value(B)));

    Partner_Totals(B, recv, payable);
    Chk(S, Near(recv, 0) and Near(payable, 2000), 'partner totals',
      Money(recv) + ' / ' + Money(payable));

    { Settlements: the only way a balance ever comes down. }
    st.Id := 0;
    st.Partner_Id := s_id;
    st.Kind_ := SK_Receive;
    st.Day := '2026-12-20';
    st.Amount := 100;
    st.Memo := '方向错误';
    st.Op_User := 'selftest';
    ok := Save_Settle(Dir_, st, err, msg);
    Chk(S, not ok, 'receipt from a supplier refused', err);

    st.Partner_Id := cus_id;
    st.Kind_ := SK_Pay;
    ok := Save_Settle(Dir_, st, err, msg);
    Chk(S, not ok, 'payment to a customer refused', err);

    st.Kind_ := SK_Pay;
    st.Partner_Id := s_id;
    st.Amount := 0;
    ok := Save_Settle(Dir_, st, err, msg);
    Chk(S, not ok, 'zero settlement refused', err);

    st.Amount := 500;
    st.Memo := '付货款';
    ok := Save_Settle(Dir_, st, err, msg);
    Chk(S, ok, 'pay supplier 500', err + msg);
    Chk(S, Copy(st.No_, 1, 3) = 'PY-', 'payment numbered PY-', st.No_);
    settle_id := st.Id;

    Reload;
    Chk(S, Near(Settle_Open(B, s_id), 1500), 'payable down to 1500',
      Money(Settle_Open(B, s_id)));
    Partner_Totals(B, recv, payable);
    Chk(S, Near(payable, 1500), 'partner totals follow the payment', Money(payable));

    ok := Void_Settle(Dir_, settle_id, err);
    Chk(S, ok, 'void the payment', err);
    Reload;
    Chk(S, Near(Settle_Open(B, s_id), 2000), 'void restores payable 2000',
      Money(Settle_Open(B, s_id)));
    ok := Void_Settle(Dir_, settle_id, err);
    Chk(S, not ok, 'double void refused', err);

    { A customer who pays before he owes leaves a negative receivable, which is
      exactly the advance payment the owner wants to see. }
    st.Partner_Id := cus_id;
    st.Kind_ := SK_Receive;
    st.Amount := 300;
    st.Memo := '预收';
    ok := Save_Settle(Dir_, st, err, msg);
    Chk(S, ok, 'advance receipt 300', err + msg);
    Chk(S, Copy(st.No_, 1, 3) = 'RC-', 'receipt numbered RC-', st.No_);
    Reload;
    Chk(S, Near(Settle_Open(B, cus_id), -300), 'advance shows as -300',
      Money(Settle_Open(B, cus_id)));

    ok := Export_Settle_Csv(IncludeTrailingPathDelimiter(Dir_) + 'settle.csv', B, rows, err);
    Chk(S, ok and (rows >= 2), 'export settlement csv', err + ' rows=' + IntToStr(rows));

    { CSV has to open in a spreadsheet on a Chinese Windows, so it is UTF-8 with
      a BOM and the text has to survive the round trip. }
    ok := Export_Stock_Csv(IncludeTrailingPathDelimiter(Dir_) + 'stock.csv', B, rows, err);
    Chk(S, ok and (rows >= 2), 'export stock csv', err + ' rows=' + IntToStr(rows));
    ok := Export_Doc_Csv(IncludeTrailingPathDelimiter(Dir_) + 'docs.csv', B, rows, err);
    Chk(S, ok and (rows >= 7), 'export doc csv', err + ' rows=' + IntToStr(rows));
    ok := Export_Ledger_Csv(IncludeTrailingPathDelimiter(Dir_) + 'ledger.csv', B, rows, err);
    Chk(S, ok and (rows >= 6), 'export ledger csv', err + ' rows=' + IntToStr(rows));

    sl := TStringList.Create;
    try
      sl.Text := Read_Text(IncludeTrailingPathDelimiter(Dir_) + 'stock.csv');
      Chk(S, (sl.Count > 1) and (Pos('主仓', sl.Text) > 0), 'csv keeps Chinese', '');
    finally
      sl.Free;
    end;

    { Number formatting, because every SQL statement is built by hand. }
    Chk(S, Fixed_Point(1234.567, 2) = '1234.57', 'fixed point rounds', Fixed_Point(1234.567, 2));
    Chk(S, Fixed_Point(-0.5, 2) = '-0.50', 'fixed point negative', Fixed_Point(-0.5, 2));
    Chk(S, Q('a''b') = '''a''''b''', 'quote escapes', Q('a''b'));
  finally
    Trace_Mark('=== selftest end');
    S.Log_.Add('');
    S.Log_.Add(Format('RESULT %d pass, %d fail', [S.Pass_, S.Fail_]));
    try
      ForceDirectories(ExtractFilePath(LogFile));
      Write_Raw_Text(LogFile, S.Log_.Text);
    except
    end;
    S.Log_.Free;
  end;
  Result := S.Fail_;
end;

end.
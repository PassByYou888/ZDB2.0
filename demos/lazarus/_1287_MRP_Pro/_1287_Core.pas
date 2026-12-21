unit _1287_Core;

{ 生产制造 ERP - data and rules.

  The shape follows what SAP PP, Odoo MRP and ERPNext all agree on, because that
  agreement is what a planner already knows:

    material master  ->  what we make, buy, or keep in stock
    bill of materials -> the recipe: components and quantities
    routing / operation / work center -> how it is made, where, and how long
    production order -> the instruction to make a quantity, with a snapshot of
                        the recipe and the route taken at release time
    issue / report / receipt -> what really happened, which is the only thing
                        that may touch stock and cost

  Two rules make the numbers trustworthy, and everything else follows from them:

    1. A document never reads the recipe again after it is created. The BOM and
       the routing are copied into the order as a snapshot, so changing a recipe
       tomorrow cannot rewrite the cost of what was made yesterday.
    2. Stock only moves through issue, receipt and adjustment. A report of work
       done (报工) moves time and quantity, not material, so a half-finished
       batch cannot silently consume components.

  Warehouses are fixed three-value places rather than rows: RM for raw material,
  WIP for what has been issued but not yet received, FG for finished goods. A
  small factory argues about those three, not about bin locations. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Math, StrUtils, Variants,
  Z.PascalStrings, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL;

type
  { FPC has no TArray<T>; every id list in this unit is the same shape, so one
    alias covers them and keeps the signatures readable. }
  TId_Array = array of Int64;

const
  CS_Prefix = '_1287_MRP_Pro';
  CS_Data_Folder = CS_Prefix + '_data';

  { The three places stock can be. They are codes, not table rows, because every
    report groups by them and a join on three values is a waste. }
  WH_RM = 'RM';
  WH_WIP = 'WIP';
  WH_FG = 'FG';
  { Stock that left the yard but is still ours: components handed to a
    subcontractor. Without this place the material would simply vanish from the
    balance while the vendor is working on it. }
  WH_SUB = 'SUB';

  { Order states. A released order is a promise to the floor; a running order is
    one that has been reported against; a done order has produced its quantity;
    a closed order is one whose leftover work in progress has been cleared. }
  MO_DRAFT = 0;
  MO_RELEASED = 1;
  MO_RUNNING = 2;
  MO_DONE = 3;
  MO_CLOSED = 4;

  { Kind of material, which decides how planning treats it. }
  MK_FG = 'F';   { finished good, sold }
  MK_SF = 'S';   { semi-finished, made and consumed }
  MK_RM = 'R';   { raw material, bought }
  MK_AX = 'A';   { auxiliary: consumables, packaging }

  { Source of supply. }
  MS_MAKE = 'M';
  MS_BUY = 'B';
  MS_OUT = 'O';  { subcontract, planned as a purchase }

  { Ledger kinds, so a stock card can be read without the document. }
  LK_ISSUE = 'ISSUE';
  LK_REPORT = 'REPORT';
  LK_RECEIPT = 'RECEIPT';
  LK_ADJ = 'ADJ';
  LK_RETURN = 'RETURN';

  C_Mat = 't_1287_mat';
  C_Bom = 't_1287_bom';
  C_BomLine = 't_1287_bomline';
  C_Wc = 't_1287_wc';
  C_Route = 't_1287_route';
  C_Op = 't_1287_op';
  C_Mo = 't_1287_mo';
  C_MoComp = 't_1287_mocomp';
  C_MoOp = 't_1287_moop';
  C_Issue = 't_1287_issue';
  C_IssueLine = 't_1287_issueline';
  C_Report = 't_1287_report';
  C_Receipt = 't_1287_receipt';
  C_Stock = 't_1287_stock';
  C_Ledger = 't_1287_ledger';
  C_Qc = 't_1287_qc';
  C_Sub = 't_1287_sub';
  C_SubLine = 't_1287_subline';
  { Co-products and by-products: what an order produces besides its own item. }
  C_Cop = 't_1287_cop';

  { Inspection kinds. IQC checks what a supplier delivered, IPQC checks the
    floor while an order runs, FQC checks the batch that is about to be shipped.
    They share one table because the record a quality engineer fills in is the
    same three numbers in all three cases: inspected, passed, failed. }
  QK_IN = 'IQC';
  QK_IP = 'IPQC';
  QK_FIN = 'FQC';

  { Subcontract order states. Draft is an agreed price; sent means the
    components have physically left for the vendor; done means the batch came
    back; closed is the final state after the last receipt. }
  SC_DRAFT = 0;
  SC_SENT = 1;
  SC_DONE = 2;
  SC_CLOSED = 3;

type
  { One material. Std_Cost is the rolled-up cost of making it (for a made item)
    or the purchase cost (for a bought one); it is written by the cost roll-up,
    never typed by hand on a made item, because a hand-typed standard cost is a
    number nobody can defend. }
  TMat = record
    Id: Int64;
    Code, Name_, Spec, Unit_: string;
    Kind_: string;
    Src: string;
    Std_Cost, Low_Qty: Double;
    Enabled: Integer;
    Memo: string;
  end;
  TMatArray = array of TMat;

  { BOM header. Qty is the base output the component lines refer to, so a recipe
    for 1000 bottles stores "per 1000" and a line of 2.5 means 2.5 per 1000. }
  TBom = record
    Id, Mat_Id: Int64;
    Ver: Integer;
    Qty: Double;
    Enabled: Integer;
    Memo: string;
  end;
  TBomArray = array of TBom;

  { One component. Loss is a percentage, because scrap on the floor is quoted
    that way ("we lose about 3% in cutting"), not as a multiplier. Op_Seq ties a
    component to the operation that consumes it; 0 means the first operation. }
  TBomLine = record
    Id, Bom_Id, Mat_Id: Int64;
    Qty, Loss: Double;
    Op_Seq: Integer;
  end;
  TBomLineArray = array of TBomLine;

  { A work center is where an operation runs: a machine, a line, or a bench with
    two people. Rate is money per hour, which is what turns reported minutes into
    cost. Cap_Day is how many units a day it can take, used by the load report. }
  TWc = record
    Id: Int64;
    Code, Name_, Dept: string;
    Cap_Day, Rate: Double;
    Enabled: Integer;
  end;
  TWcArray = array of TWc;

  TRoute = record
    Id, Mat_Id: Int64;
    Ver: Integer;
    Enabled: Integer;
  end;
  TRouteArray = array of TRoute;

  { One operation of a routing. Setup_Min happens once per order; Run_Min is per
    unit. Splitting them matters: a 30-minute setup on an order of 10 costs 3
    minutes a piece, on an order of 1000 it costs nothing. }
  TOp = record
    Id, Route_Id, Wc_Id: Int64;
    Seq: Integer;
    Name_: string;
    Setup_Min, Run_Min: Double;
    People: Integer;
  end;
  TOpArray = array of TOp;

  { Production order header. Amount fields are actuals and stay zero until the
    floor reports something. Done is the quantity received into FG, Scrap is what
    was reported as lost. }
  TMo = record
    Id: Int64;
    No_: string;
    Mat_Id, Bom_Id, Route_Id: Int64;
    Qty, Done, Scrap: Double;
    Day_, Start_Day, Due_Day: string;
    St: Integer;
    Mat_Cost, Op_Cost: Double;
    Src: string;
    Memo: string;
  end;
  TMoArray = array of TMo;

  { Order component: the BOM line frozen at release, scaled to the order
    quantity. Issued and Amount are what the store really handed over. }
  TMoComp = record
    Id, Mo_Id, Mat_Id: Int64;
    Need, Issued, Unit_Cost, Amount: Double;
    Op_Seq: Integer;
  end;
  TMoCompArray = array of TMoComp;

  { Order operation: the routing frozen at release. Plan_Min is the standard,
    Act_Min and the quantities are what the floor reported. }
  TMoOp = record
    Id, Mo_Id, Wc_Id: Int64;
    Seq: Integer;
    Name_: string;
    Plan_Min, Act_Min, Ok_Qty, Ng_Qty: Double;
    St: Integer;
  end;
  TMoOpArray = array of TMoOp;

  TIssue = record
    Id, Mo_Id: Int64;
    No_, Day_, Memo: string;
    St: Integer;
  end;
  TIssueArray = array of TIssue;

  TIssueLine = record
    Id, Issue_Id, Mat_Id: Int64;
    Qty, Unit_Cost, Amount: Double;
  end;
  TIssueLineArray = array of TIssueLine;

  { One shop-floor report against one operation: how many good, how many bad,
    how many minutes. This is the only place labour cost comes from. }
  TReport = record
    Id, Mo_Id, Wc_Id: Int64;
    No_: string;
    Seq: Integer;
    Day_: string;
    Ok_Qty, Ng_Qty, Act_Min: Double;
    Operator_: string;
    St: Integer;
  end;
  TReportArray = array of TReport;

  { Finished goods received against an order, with the cost that came with them.
    The cost is stored on the receipt, not recomputed later, so a cost report is
    reproducible a year after the prices changed. }
  TReceipt = record
    Id, Mo_Id: Int64;
    No_, Day_: string;
    Qty, Mat_Cost, Op_Cost, Unit_Cost: Double;
    St: Integer;
  end;
  TReceiptArray = array of TReceipt;

  TStock = record
    Id, Mat_Id: Int64;
    Wh: string;
    Qty, Value: Double;
  end;
  TStockArray = array of TStock;

  TLedger = record
    Id, Mat_Id: Int64;
    Wh, Day_, No_, Kind_: string;
    Qty_In, Qty_Out, Unit_Cost, Amount: Double;
  end;
  TLedgerArray = array of TLedger;

  { One inspection record. Chk is how many pieces were looked at, Ok how many
    passed; Ng is stored rather than derived so an old record keeps the number
    the inspector wrote even if the rule for failures changes later. }
  TQc = record
    Id, Mat_Id, Mo_Id: Int64;
    No_, Kind_, Ref_No, Lot_: string;
    Seq: Integer;
    Chk, Ok, Ng: Double;
    Defect, Checker, Day_, Memo: string;
  end;
  TQcArray = array of TQc;

  { An order given to a subcontractor: we hand over components, they hand back
    finished pieces, and their fee becomes part of the cost of those pieces.
    Comp_Cost is frozen at the moment the order is written, so a later price
    change on a raw material cannot rewrite what this batch already cost. }
  TSub = record
    Id: Int64;
    No_, Vendor: string;
    Mat_Id: Int64;
    Qty, Fee, Comp_Cost, Sent_Qty, Recv_Qty: Double;
    St: Integer;
    Day_, Due_Day, Memo: string;
  end;
  TSubArray = array of TSub;

  { One component line of a subcontract order, sized to the order quantity. }
  TSubLine = record
    Id, Sub_Id, Mat_Id: Int64;
    Qty, Unit_Cost, Amount: Double;
  end;
  TSubLineArray = array of TSubLine;

  { One co-product (or by-product) of a production order: what else comes out of
    the same run. Qty is the whole ordered quantity, Recv what has been put into
    the finished store so far, Unit_Cost the valuation frozen when the line was
    written - a later price change on that material must not restate a batch that
    has already been received. }
  TMoCop = record
    Id, Mo_Id, Mat_Id: Int64;
    Qty, Recv, Unit_Cost: Double;
    Memo: string;
  end;
  TMoCopArray = array of TMoCop;

  { Everything the book holds, read in one pass. Small enough for a factory book
    (tens of thousands of rows) and it makes every report a pure function. }
  TBook = record
    Mats: TMatArray;
    Boms: TBomArray;
    Bom_Lines: TBomLineArray;
    Wcs: TWcArray;
    Routes: TRouteArray;
    Ops: TOpArray;
    Mos: TMoArray;
    Mo_Comps: TMoCompArray;
    Mo_Ops: TMoOpArray;
    Issues: TIssueArray;
    Issue_Lines: TIssueLineArray;
    Reports: TReportArray;
    Receipts: TReceiptArray;
    Stocks: TStockArray;
    Ledgers: TLedgerArray;
    Qcs: TQcArray;
    Subs: TSubArray;
    Sub_Lines: TSubLineArray;
    Cops: TMoCopArray;
  end;
{ Numbers ------------------------------------------------------------- }

{ Fixed point formatting that never depends on the locale: a comma decimal
  separator would break every SQL statement this unit builds by hand. }
function Fixed_Point(x: Double; Digits: Integer): string;
function Num4(x: Double): string;
function Num2(x: Double): string;
function Money(x: Double): string;
function Qty_S(x: Double): string;
function R2(x: Double): Double;
function Q(const S: string): string;
function Today_S: string;

{ Debug trail --------------------------------------------------------- }

var
  { Empty means no trail. Set to a file name to have every statement and every
    table access appended, which is the only way to see where a hang stopped. }
  MRP_Debug_File: string;

  { Counters for the trail itself. They tell a run that stopped at the last
    written line apart from a run that kept going while the log silently refused
    further writes, which are two very different faults. }
  MRP_Trace_Ok: Integer;
  MRP_Trace_Fail: Integer;

procedure Trace_Mark(const S: string);

{ Session and schema --------------------------------------------------- }

function Book_Dir: string;
procedure Book_Session_Close;

{ When not empty, every open goes to this folder instead of the default one
  beside the exe. Set before the first form exists, so the engine never holds
  two books at once. }
var
  GM_Book_Dir: string = '';

{ Removes the engine's leftover flush snapshots. Safe to call at any time. }
function Sweep_Flush_Litter(const Dir_: string): Integer;

function Run_SQL(const Dir_, SQL_: string; out Msg_: string; out Affected_: Integer): Boolean;
function Ensure_Schema(const Dir_: string; out Err_: string): Boolean;

{ Heals a book written by the early build whose posting allocator could hand the
  same id to two stock rows inside one call. Ids are checked for duplicates, and
  when one is found the ledger is renumbered and the stock take is rebuilt out of
  it, so the balance is derived from the documents instead of from the damage.
  Fixed_ reports how many ledger rows were rewritten; 0 means nothing to do. }
function Repair_Book(const Dir_: string; out Fixed_: Integer; out Err_: string): Boolean;

function Load_Book(const Dir_: string; out B: TBook; out Err_: string): Boolean;

{ Lookups return -1 when absent. }
function Find_Mat(const B: TBook; Id: Int64): Integer;
function Find_Wc(const B: TBook; Id: Int64): Integer;
function Find_Bom(const B: TBook; Id: Int64): Integer;
{ The enabled BOM of a material, highest version first, or -1. }
function Bom_Of(const B: TBook; Mat_Id: Int64): Integer;
function Route_Of(const B: TBook; Mat_Id: Int64): Integer;
function Find_Mo(const B: TBook; Id: Int64): Integer;
function Find_Stock(const B: TBook; Mat_Id: Int64; const Wh_: string): Integer;

function Qty_On(const B: TBook; Mat_Id: Int64; const Wh_: string): Double;
function Val_On(const B: TBook; Mat_Id: Int64; const Wh_: string): Double;
function Avg_On(const B: TBook; Mat_Id: Int64; const Wh_: string): Double;
{ Money tied up in every warehouse. }
function Book_Value(const B: TBook): Double;
{ Quantity of one material across RM and FG, which is what a planner nets. }
function On_Hand(const B: TBook; Mat_Id: Int64): Double;

{ Master data --------------------------------------------------------- }

function Save_Mat(const Dir_: string; const M: TMat; out Err_, Msg_: string): Boolean;
function Save_Wc(const Dir_: string; const W: TWc; out Err_, Msg_: string): Boolean;
function Set_Mat_Enabled(const Dir_: string; Id: Int64; Enabled: Boolean; out Err_: string): Boolean;

{ Writes a BOM header and replaces its component lines in one transaction-sized
  operation. Out_Id is filled so the caller can point at the new recipe. }
function Save_Bom(const Dir_: string; const H: TBom; const Lines_: TBomLineArray;
  out Out_Id: Int64; out Err_: string): Boolean;
function Save_Route(const Dir_: string; const H: TRoute; const Ops_: TOpArray;
  out Out_Id: Int64; out Err_: string): Boolean;
function Delete_Bom(const Dir_: string; Id: Int64; out Err_: string): Boolean;

{ Cost ---------------------------------------------------------------- }

{ Cost of one material. For a bought item that is its stored standard cost; for
  a made item it is the BOM roll-up, computed on demand so a changed component
  price is reflected the next time someone looks. Visited guards a BOM that
  loops back on itself, which would otherwise recurse until the stack dies. }
function Mat_Cost(const B: TBook; Mat_Id: Int64): Double;
{ Material + operation cost of one unit out of one BOM. }
function Bom_Unit_Cost(const B: TBook; Bom_Id: Int64; out Mat_C_, Op_C_: Double): Double;
{ Rolls the standard cost of every made material into the master record. }
function Roll_Std_Cost(const Dir_: string; out Changed_: Integer; out Err_: string): Boolean;

{ Production orders --------------------------------------------------- }

{ Creates a draft order from the material's active BOM and routing, copying both
  as a snapshot scaled to Qty. Returns the new id and number. }
function Mo_Create(const Dir_: string; Mat_Id: Int64; Qty: Double;
  const Day_, Due_Day, Src, Memo_: string;
  out Mo_Id: Int64; out No_: string; out Err_: string): Boolean;

function Mo_Release(const Dir_: string; Mo_Id: Int64; out Err_: string): Boolean;

{ Hands over every component still short, at the current average cost of RM.
  Returns the value issued. }
function Mo_Issue(const Dir_: string; Mo_Id: Int64; out Value_: Double; out Err_: string): Boolean;

{ Reports one operation: good and bad quantity, minutes spent. Labour cost is
  minutes / 60 * the work center rate. }
function Mo_Report(const Dir_: string; Mo_Id: Int64; Seq: Integer;
  Ok_Qty, Ng_Qty, Act_Min: Double; const Operator_: string; out Err_: string): Boolean;

{ Receives finished goods. Material and labour cost are carried in proportion to
  the quantity received, so partial receipts each carry their share. }
function Mo_Receive(const Dir_: string; Mo_Id: Int64; Qty: Double;
  out Unit_Cost: Double; out Err_: string): Boolean;

{ Closes an order: any material still sitting in WIP for it goes back to RM at
  the value it was issued with, so the WIP account ends at zero. }
function Mo_Close(const Dir_: string; Mo_Id: Int64; out Err_: string): Boolean;

{ Analysis ------------------------------------------------------------ }

{ How much of each component is still missing, and the value of the gap. A gap
  is what a planner chases; a zero gap means the order can start tomorrow. }
function Mo_Shortage(const B: TBook; Mo_Id: Int64; out Short_Value: Double): Integer;
function Mo_Plan_Cost(const B: TBook; Mo_Id: Int64): Double;
function Mo_Progress(const B: TBook; Mo_Id: Int64): Double;

{ Quality ------------------------------------------------------------- }

{ Inspection document number; IQC/IPQC/FQC share the YYYYMM sequence of the
  kind so two inspectors working the same day cannot collide. }
function Next_Qc_No(const B: TBook; const Kind_: string): string;

{ Record one inspection. Ng is recomputed as Chk - Ok so the three numbers can
  never disagree; a negative difference is refused instead of being stored. }
function Qc_Save(const Dir_: string; const Qc: TQc; out Err_, Msg_: string): Boolean;

{ Pass rate over every inspection in the book, 0 when nothing was inspected.
  Returned as a ratio 0..1, not as a percentage, so callers format it. }
function Qc_Pass_Rate(const B: TBook): Double;

{ Subcontracting ------------------------------------------------------ }
{ The third way to get a part made: not on our floor (production order) and not
  bought off the shelf (purchase), but sent out with our material and bought
  back as a service. It needs its own document because the material is ours the
  whole time and the fee is only part of the cost. }

function Find_Sub(const B: TBook; Id: Int64): Integer;

{ SC + YYYYMM + 4 digits, the same shape as a production order number so both
  can be sorted in one document list. }
function Next_Sub_No(const B: TBook): string;

{ Write or rewrite a draft subcontract order. The component lines are frozen
  from the BOM of Mat_Id at the average cost currently on the shelf, which is
  the same price the store would charge an internal order. Returns the order id
  and number so the caller can address it without reloading the book. }
function Sub_Save(const Dir_: string; const S: TSub;
  out Id_: Int64; out No_, Err_, Msg_: string): Boolean;

{ Hand the frozen components to the vendor: raw material leaves RM and the same
  quantity and value appears in SUB. Every line is checked before anything is
  written, so a shortage cannot leave the store half emptied. }
function Sub_Send(const Dir_: string; Sub_Id: Int64; out Value_: Double;
  out Err_: string): Boolean;

{ Take finished pieces back. Components move out of SUB in proportion to the
  quantity received and the vendor fee is added in the same proportion, so the
  unit cost of the batch is (components + fee) / quantity. Partial receipts are
  normal and are what the quantity argument exists for. }
function Sub_Recv(const Dir_: string; Sub_Id: Int64; Qty: Double;
  out Unit_Cost, Value_: Double; out Err_: string): Boolean;

{ Close a subcontract order. Anything the vendor has not delivered is written
  off as work in progress and the components it would have consumed come back to
  RM at their frozen cost, so closing early does not quietly destroy material.
  Ret_Value reports the value that came back. }
function Sub_Close(const Dir_: string; Sub_Id: Int64;
  out Ret_Value: Double; out Err_: string): Boolean;

{ Quantity of an outsourced item that is sitting at a vendor right now. MRP has
  to count it, or it will plan a second order for parts that are already being
  made. }
function Sub_Wip_Of(const B: TBook; Mat_Id: Int64): Double;

{ Everything currently sitting at subcontractors, at frozen component cost. }
function Sub_Value_At_Vendor(const B: TBook): Double;

{ Co-products and by-products ----------------------------------------- }

{ Declare that an order also yields Mat_Id. Qty is for the whole order, and the
  valuation is the standard cost of that material at the moment the line is
  written - the same rule a receipt follows, so a later price change cannot
  restate a batch that is already in the store. A material can appear once per
  order; the second call updates the quantity instead of adding a second line. }
function Cop_Save(const Dir_: string; Mo_Id, Mat_Id: Int64; Qty: Double;
  const Memo_: string; out Id_, Err_: string): Boolean;

{ Remove a co-product line that has never been received; a line with stock in it
  is history and is refused. }
function Cop_Del(const Dir_: string; Cop_Id: Int64; out Err_: string): Boolean;

{ Receive everything still outstanding for the order, at the frozen valuation.
  Value goes into FG and the same amount is credited against the order's pool, so
  the main product's unit cost drops by what the by-product is worth instead of
  the two costs being counted separately. Returns how much quantity and value
  moved; a zero return with no error means there was nothing left to receive. }
function Cop_Recv(const Dir_: string; Mo_Id: Int64; out Qty_, Value_: Double;
  out Err_: string): Boolean;

{ Co-product quantity of an order that is still to be received. }
function Cop_Left(const B: TBook; Mo_Id: Int64): Double;

{ Value already credited to the order by co-product receipts. }
function Cop_Credit(const B: TBook; Mo_Id: Int64): Double;

{ Co-product quantity that open orders still promise, counted as supply by MRP. }
function Cop_Wip_Of(const B: TBook; Mat_Id: Int64): Double;
{ Exports ------------------------------------------------------------- }

function Export_Stock_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
function Export_Mo_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
function Export_Ledger_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;

{ Self test ----------------------------------------------------------- }

{ Builds a scratch book from nothing, runs a full make cycle and checks every
  number. Returns the failure count, which the exe uses as its exit code. }
function Mrp_Self_Test(const Dir_, LogFile: string): Integer;

implementation

{ File helpers ---------------------------------------------------------

  FPC's TEncoding goes through UnicodeString and would re-encode Chinese with the
  ANSI code page. These three write and read the UTF-8 bytes the strings already
  hold, so a CSV or a log opens correctly in Excel and in this program. }

function Write_Bom_Text(const Path_, Text_: string): Boolean;
var
  fs: TFileStream;
  bom: array[0..2] of Byte;
  n: Integer;
begin
  Result := False;
  try
    fs := TFileStream.Create(Path_, fmCreate);
    try
      bom[0] := $EF;
      bom[1] := $BB;
      bom[2] := $BF;
      fs.WriteBuffer(bom, 3);
      n := Length(Text_);
      if n > 0 then
          fs.WriteBuffer(Text_[1], n);
      Result := True;
    finally
      fs.Free;
    end;
  except
    Result := False;
  end;
end;

procedure Append_Utf8_Line(const Path_, Line_: string);
var
  fs: TFileStream;
  s: string;
  n: Integer;
begin
  try
    s := Line_ + #13#10;
    n := Length(s);
    if FileExists(Path_) then
        fs := TFileStream.Create(Path_, fmOpenReadWrite or fmShareDenyWrite)
    else
        fs := TFileStream.Create(Path_, fmCreate);
    try
      fs.Seek(0, soEnd);
      fs.WriteBuffer(s[1], n);
      Inc(MRP_Trace_Ok);
    finally
      fs.Free;
    end;
  except
    { a debug trail must never stop the program it reports on, but a line that
      never reached the file has to be counted, otherwise the last entry looks
      like the place where the run died }
    Inc(MRP_Trace_Fail);
  end;
end;

function Read_Text(const Path_: string): string;
var
  fs: TFileStream;
  n: Int64;
  skip, i: Integer;
  b: Byte;
begin
  Result := '';
  if not FileExists(Path_) then
      exit;
  fs := TFileStream.Create(Path_, fmOpenRead or fmShareDenyWrite);
  try
    skip := 0;
    if fs.Size >= 3 then
      begin
        for i := 0 to 2 do
          begin
            fs.ReadBuffer(b, 1);
            if (i = 0) and (b <> $EF) then
                Break;
            if (i = 1) and (b <> $BB) then
                Break;
            if (i = 2) and (b = $BF) then
                skip := 3;
          end;
        fs.Seek(0, soBeginning);
      end;
    n := fs.Size - skip;
    if skip > 0 then
        fs.Seek(skip, soBeginning);
    if n > 0 then
      begin
        SetLength(Result, n);
        fs.ReadBuffer(Result[1], n);
      end;
  finally
    fs.Free;
  end;
end;

procedure Delete_Tree(const Dir_: string);
var
  sr: TSearchRec;
  p: string;
begin
  if not DirectoryExists(Dir_) then
      exit;
  if FindFirst(IncludeTrailingPathDelimiter(Dir_) + '*', faAnyFile, sr) = 0 then
    try
      repeat
        if (sr.Name = '.') or (sr.Name = '..') then
            Continue;
        p := IncludeTrailingPathDelimiter(Dir_) + sr.Name;
        if (sr.Attr and faDirectory) <> 0 then
            Delete_Tree(p)
        else
          begin
            {$I-}
            SysUtils.DeleteFile(p);
            {$I+}
          end;
      until FindNext(sr) <> 0;
    finally
      FindClose(sr);
    end;
  { The share refuses to drop a directory now and then. An empty folder is
    harmless, so this failure is ignored rather than reported as a port bug. }
  {$I-}
  RemoveDir(Dir_);
  {$I+}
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
begin
  Result := Fixed_Point(x, 3);
  if Pos('.', Result) > 0 then
    begin
      while (Length(Result) > 1) and (Result[Length(Result)] = '0') do
          Delete(Result, Length(Result), 1);
      if Result[Length(Result)] = '.' then
          Delete(Result, Length(Result), 1);
    end;
  if Result = '-0' then
      Result := '0';
end;

function R2(x: Double): Double;
begin
  { Round half away from zero at the cent through an integer, so the stored value
    is exactly the value the screen shows and no cent appears from nowhere. }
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

function V_D(const V: Variant): Double;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
      Result := 0
  else
      Result := V;
end;

function V_I(const V: Variant): Int64;
begin
  Result := Round(V_D(V));
end;

function V_S(const V: Variant): string;
begin
  if VarIsNull(V) or VarIsEmpty(V) then
      Result := ''
  else
      Result := VarToStr(V);
end;

{ Debug --------------------------------------------------------------- }

procedure Trace_Mark(const S: string);
begin
  if MRP_Debug_File = '' then
      exit;
  try
    Append_Utf8_Line(MRP_Debug_File, S);
  except
  end;
end;

{ Session ------------------------------------------------------------- }

var
  FSess_Dir: string = '';
  FSess: TZDB2SQLSession = nil;
  { The folder the last session pointed at, kept so the exit path can clean it. }
  FLast_Dir: string = '';

function Book_Dir: string;
begin
  { A book chosen before the form exists. The engine holds a directory until the
    process ends, so opening the default book first and then pointing the form at
    another one leaves two books open and the second write fails with
    "File not open". The -seedshot switch sets this before CreateForm. }
  if GM_Book_Dir <> '' then
      exit(GM_Book_Dir);
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + CS_Data_Folder;
end;

procedure Book_Session_Close;
begin
  if FSess <> nil then
    begin
      try
        FSess.Close;
      except
      end;
      FreeAndNil(FSess);
      FSess := nil;
    end;
  FSess_Dir := '';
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

{ One entry point to the engine. A book in a different folder closes the previous
  session first: the engine keeps one writer per directory and holding two would
  be a lock the next statement waits on forever. }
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
        FreeAndNil(FSess);
        FSess := nil;
        exit(nil);
      end;
  except
    on E: Exception do
      begin
        Err_ := E.ClassName + ': ' + E.Message;
        FreeAndNil(FSess);
        FSess := nil;
        exit(nil);
      end;
  end;
  FSess_Dir := d;
  Result := FSess;
end;

{ SQL ----------------------------------------------------------------- }

function Run_SQL(const Dir_, SQL_: string; out Msg_: string; out Affected_: Integer): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  err: string;
begin
  Result := False;
  Msg_ := '';
  Affected_ := 0;
  Trace_Mark('sql ' + Copy(SQL_, 1, 120));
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
  Trace_Mark('    -> ' + BoolToStr(Result, True) + ' ' + Copy(Msg_, 1, 90));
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
        { CREATE TABLE on an existing table answers "already exists", which is the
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

  { A run that was killed leaves the engine's flush snapshots behind. They are
    never read back but they grow with every crash, so they go before any table
    is opened. }
  Sweep_Flush_Litter(Dir_);

  if not Create_One('CREATE TABLE ' + C_Mat +
    ' (id BIGINT, code STRING(20), name STRING(60), spec STRING(40), ' +
    'unit STRING(8), kind STRING(1), src STRING(1), std_cost CURRENCY, ' +
    'low_qty CURRENCY, enabled INT, memo STRING(80))') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Bom +
    ' (id BIGINT, mat_id BIGINT, ver INT, qty CURRENCY, enabled INT, memo STRING(80))') then
      exit;

  if not Create_One('CREATE TABLE ' + C_BomLine +
    ' (id BIGINT, bom_id BIGINT, mat_id BIGINT, qty CURRENCY, loss CURRENCY, op_seq INT)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Wc +
    ' (id BIGINT, code STRING(10), name STRING(30), dept STRING(30), ' +
    'cap_day CURRENCY, rate CURRENCY, enabled INT)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Route +
    ' (id BIGINT, mat_id BIGINT, ver INT, enabled INT)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Op +
    ' (id BIGINT, route_id BIGINT, seq INT, name STRING(40), wc_id BIGINT, ' +
    'setup_min CURRENCY, run_min CURRENCY, people INT)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Mo +
    ' (id BIGINT, mo_no STRING(24), mat_id BIGINT, bom_id BIGINT, route_id BIGINT, ' +
    'qty CURRENCY, done CURRENCY, scrap CURRENCY, day STRING(10), start_day STRING(10), ' +
    'due_day STRING(10), st INT, mat_cost CURRENCY, op_cost CURRENCY, src STRING(1), ' +
    'memo STRING(80))') then
      exit;

  if not Create_One('CREATE TABLE ' + C_MoComp +
    ' (id BIGINT, mo_id BIGINT, mat_id BIGINT, need CURRENCY, issued CURRENCY, ' +
    'unit_cost CURRENCY, amount CURRENCY, op_seq INT)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_MoOp +
    ' (id BIGINT, mo_id BIGINT, seq INT, name STRING(40), wc_id BIGINT, ' +
    'plan_min CURRENCY, act_min CURRENCY, ok_qty CURRENCY, ng_qty CURRENCY, st INT)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Issue +
    ' (id BIGINT, issue_no STRING(24), mo_id BIGINT, day STRING(10), memo STRING(80), st INT)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_IssueLine +
    ' (id BIGINT, issue_id BIGINT, mat_id BIGINT, qty CURRENCY, unit_cost CURRENCY, ' +
    'amount CURRENCY)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Report +
    ' (id BIGINT, rep_no STRING(24), mo_id BIGINT, seq INT, wc_id BIGINT, day STRING(10), ' +
    'ok_qty CURRENCY, ng_qty CURRENCY, act_min CURRENCY, op_user STRING(20), st INT)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Receipt +
    ' (id BIGINT, rec_no STRING(24), mo_id BIGINT, day STRING(10), qty CURRENCY, ' +
    'mat_cost CURRENCY, op_cost CURRENCY, unit_cost CURRENCY, st INT)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Stock +
    ' (id BIGINT, mat_id BIGINT, wh STRING(4), qty CURRENCY, value CURRENCY)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Ledger +
    ' (id BIGINT, mat_id BIGINT, wh STRING(4), day STRING(10), no STRING(24), ' +
    'kind STRING(8), qty_in CURRENCY, qty_out CURRENCY, unit_cost CURRENCY, ' +
    'amount CURRENCY)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Qc +
    ' (id BIGINT, qc_no STRING(24), kind STRING(8), ref_no STRING(24), ' +
    'mat_id BIGINT, mo_id BIGINT, op_seq INT, lot STRING(24), chk_qty CURRENCY, ' +
    'ok_qty CURRENCY, ng_qty CURRENCY, defect STRING(40), checker STRING(20), ' +
    'day STRING(10), memo STRING(80))') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Sub +
    ' (id BIGINT, sub_no STRING(24), vendor STRING(40), mat_id BIGINT, ' +
    'qty CURRENCY, fee CURRENCY, comp_cost CURRENCY, sent_qty CURRENCY, ' +
    'recv_qty CURRENCY, st INT, day STRING(10), due_day STRING(10), memo STRING(80))') then
      exit;

  if not Create_One('CREATE TABLE ' + C_SubLine +
    ' (id BIGINT, sub_id BIGINT, mat_id BIGINT, qty CURRENCY, ' +
    'unit_cost CURRENCY, amount CURRENCY)') then
      exit;

  if not Create_One('CREATE TABLE ' + C_Cop +
    ' (id BIGINT, mo_id BIGINT, mat_id BIGINT, qty CURRENCY, recv CURRENCY, ' +
    'unit_cost CURRENCY, memo STRING(80))') then
      exit;

  Result := True;
end;

function Repair_Book(const Dir_: string; out Fixed_: Integer; out Err_: string): Boolean;
var
  B: TBook;
  i, n: Integer;
  msg, key: string;
  keys: TStringList;
  qty_acc, val_acc: array of Double;
  mat_acc: array of Int64;
  wh_s: array of string;
  id: Int64;
  stock_ids, led_ids: TId_Array;

  { A sorted list of the ids: a repeat means two rows own the same number, and an
    UPDATE by that number then writes both of them. }
  function Has_Dup(const List: TId_Array): Boolean;
  var
    k: Integer;
    s: TStringList;
  begin
    Result := False;
    Trace_Mark('rep: dup enter n=' + IntToStr(Length(List)));
    s := TStringList.Create;
    try
      for k := 0 to High(List) do
          s.Add(IntToStr(List[k]));
      Trace_Mark('rep: dup filled');
      s.Sort;
      Trace_Mark('rep: dup sorted');
      for k := 1 to s.Count - 1 do
        if s[k] = s[k - 1] then
            exit(True);
      Trace_Mark('rep: dup none');
    finally
      s.Free;
    end;
  end;

begin
  Result := False;
  Fixed_ := 0;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  Trace_Mark('rep: loaded');

  SetLength(stock_ids, Length(B.Stocks));
  for i := 0 to Length(B.Stocks) - 1 do
      stock_ids[i] := B.Stocks[i].Id;
  Trace_Mark('rep: stock ids n=' + IntToStr(Length(stock_ids)));
  SetLength(led_ids, Length(B.Ledgers));
  for i := 0 to Length(B.Ledgers) - 1 do
      led_ids[i] := B.Ledgers[i].Id;
  Trace_Mark('rep: ledger ids n=' + IntToStr(Length(led_ids)));

  if not (Has_Dup(stock_ids) or Has_Dup(led_ids)) then
    begin
      Trace_Mark('rep: no duplicate id');
      Result := True;
      exit;
    end;
  Trace_Mark('rep: duplicate id seen');
  Trace_Mark(Format('repair: duplicate ids found, stock rows=%d ledger rows=%d',
    [Length(B.Stocks), Length(B.Ledgers)]));

  { The ledger is the document trail, so every row is kept and only the ids are
    reassigned. Stock is not a document at all - it is the sum of the ledger - so
    it is thrown away and recomputed from it. }
  { The engine refuses a DELETE without a WHERE clause on purpose; "WHERE 1 = 1"
    is how it wants a deliberate full wipe spelled. }
  if not Run_SQL(Dir_, 'DELETE FROM ' + C_Ledger + ' WHERE 1 = 1', msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  id := 0;
  for i := 0 to Length(B.Ledgers) - 1 do
    begin
      Inc(id);
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, mat_id, wh, day, no, kind, ' +
        'qty_in, qty_out, unit_cost, amount) VALUES (%d, %d, %s, %s, %s, %s, %s, %s, %s, %s)',
        [C_Ledger, id, B.Ledgers[i].Mat_Id, Q(B.Ledgers[i].Wh), Q(B.Ledgers[i].Day_),
         Q(B.Ledgers[i].No_), Q(B.Ledgers[i].Kind_), Num4(B.Ledgers[i].Qty_In),
         Num4(B.Ledgers[i].Qty_Out), Num4(B.Ledgers[i].Unit_Cost),
         Num4(B.Ledgers[i].Amount)]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Inc(Fixed_);
    end;

  if not Run_SQL(Dir_, 'DELETE FROM ' + C_Stock + ' WHERE 1 = 1', msg, n) then
    begin
      Err_ := msg;
      exit;
    end;

  SetLength(qty_acc, 0);
  SetLength(val_acc, 0);
  SetLength(mat_acc, 0);
  SetLength(wh_s, 0);
  keys := TStringList.Create;
  try
    keys.Sorted := True;
    keys.Duplicates := dupIgnore;
    for i := 0 to Length(B.Ledgers) - 1 do
      begin
        key := IntToStr(B.Ledgers[i].Mat_Id) + '|' + B.Ledgers[i].Wh;
        n := keys.IndexOf(key);
        if n < 0 then
          begin
            SetLength(qty_acc, Length(qty_acc) + 1);
            SetLength(val_acc, Length(val_acc) + 1);
            SetLength(mat_acc, Length(mat_acc) + 1);
            SetLength(wh_s, Length(wh_s) + 1);
            n := Length(qty_acc) - 1;
            qty_acc[n] := 0;
            val_acc[n] := 0;
            mat_acc[n] := B.Ledgers[i].Mat_Id;
            wh_s[n] := B.Ledgers[i].Wh;
            keys.AddObject(key, TObject(NativeInt(n)));
          end
        else
            n := NativeInt(keys.Objects[n]);
        qty_acc[n] := qty_acc[n] + B.Ledgers[i].Qty_In - B.Ledgers[i].Qty_Out;
        val_acc[n] := val_acc[n] + B.Ledgers[i].Amount;
      end;

    id := 0;
    for i := 0 to Length(qty_acc) - 1 do
      begin
        { A pair that nets to nothing is not a balance; dropping it keeps the stock
          table honest instead of full of zero rows left by cancelled moves. }
        if (ABS(qty_acc[i]) < 0.0001) and (ABS(val_acc[i]) < 0.005) then
            Continue;
        Inc(id);
        if not Run_SQL(Dir_, Format('INSERT INTO %s (id, mat_id, wh, qty, value) ' +
          'VALUES (%d, %d, %s, %s, %s)',
          [C_Stock, id, mat_acc[i], Q(wh_s[i]), Num4(qty_acc[i]),
           Num4(val_acc[i])]), msg, n) then
          begin
            Err_ := msg;
            exit;
          end;
      end;
  finally
    keys.Free;
  end;

  Result := True;
end;

function Load_Book(const Dir_: string; out B: TBook; out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  i, k, cnt: Integer;
  row: TZDB2SQLRow;

  { One SELECT, and a missing table means an empty book rather than an error. }
  function Select_All(const SQL_: string): Boolean;
  begin
    Result := False;
    { Names the table being read, so a failure in the middle of a fourteen table
      load is not just "cannot read the book" with no idea which one. }
    Trace_Mark('  select ' + Copy(SQL_, 1, 70));
    if not sess.Execute(SQL_, res) then
      begin
        if Pos('not exist', LowerCase(res.Message)) > 0 then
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
  SetLength(B.Mats, 0);
  SetLength(B.Boms, 0);
  SetLength(B.Bom_Lines, 0);
  SetLength(B.Wcs, 0);
  SetLength(B.Routes, 0);
  SetLength(B.Ops, 0);
  SetLength(B.Mos, 0);
  SetLength(B.Mo_Comps, 0);
  SetLength(B.Mo_Ops, 0);
  SetLength(B.Issues, 0);
  SetLength(B.Issue_Lines, 0);
  SetLength(B.Reports, 0);
  SetLength(B.Receipts, 0);
  SetLength(B.Stocks, 0);
  SetLength(B.Ledgers, 0);
  SetLength(B.Qcs, 0);

  if not DirectoryExists(Dir_) then
      exit(True);
  if not FileExists(IncludeTrailingPathDelimiter(ExcludeTrailingPathDelimiter(Dir_)) + 'catalog.conf') then
      exit(True);

  sess := Session_Of(Dir_, Err_);
  if sess = nil then
      exit;

  if not Select_All('SELECT id, code, name, spec, unit, kind, src, std_cost, ' +
    'low_qty, enabled, memo FROM ' + C_Mat) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Mats, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Mats[i].Id := V_I(row[k]); Inc(k);
      B.Mats[i].Code := V_S(row[k]); Inc(k);
      B.Mats[i].Name_ := V_S(row[k]); Inc(k);
      B.Mats[i].Spec := V_S(row[k]); Inc(k);
      B.Mats[i].Unit_ := V_S(row[k]); Inc(k);
      B.Mats[i].Kind_ := V_S(row[k]); Inc(k);
      B.Mats[i].Src := V_S(row[k]); Inc(k);
      B.Mats[i].Std_Cost := V_D(row[k]); Inc(k);
      B.Mats[i].Low_Qty := V_D(row[k]); Inc(k);
      B.Mats[i].Enabled := V_I(row[k]); Inc(k);
      B.Mats[i].Memo := V_S(row[k]);
    end;
  Trace_Mark(Format('  mats=%d', [cnt]));

  if not Select_All('SELECT id, mat_id, ver, qty, enabled, memo FROM ' + C_Bom) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Boms, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Boms[i].Id := V_I(row[k]); Inc(k);
      B.Boms[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Boms[i].Ver := V_I(row[k]); Inc(k);
      B.Boms[i].Qty := V_D(row[k]); Inc(k);
      B.Boms[i].Enabled := V_I(row[k]); Inc(k);
      B.Boms[i].Memo := V_S(row[k]);
    end;

  if not Select_All('SELECT id, bom_id, mat_id, qty, loss, op_seq FROM ' + C_BomLine) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Bom_Lines, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Bom_Lines[i].Id := V_I(row[k]); Inc(k);
      B.Bom_Lines[i].Bom_Id := V_I(row[k]); Inc(k);
      B.Bom_Lines[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Bom_Lines[i].Qty := V_D(row[k]); Inc(k);
      B.Bom_Lines[i].Loss := V_D(row[k]); Inc(k);
      B.Bom_Lines[i].Op_Seq := V_I(row[k]);
    end;

  if not Select_All('SELECT id, code, name, dept, cap_day, rate, enabled FROM ' + C_Wc) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Wcs, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Wcs[i].Id := V_I(row[k]); Inc(k);
      B.Wcs[i].Code := V_S(row[k]); Inc(k);
      B.Wcs[i].Name_ := V_S(row[k]); Inc(k);
      B.Wcs[i].Dept := V_S(row[k]); Inc(k);
      B.Wcs[i].Cap_Day := V_D(row[k]); Inc(k);
      B.Wcs[i].Rate := V_D(row[k]); Inc(k);
      B.Wcs[i].Enabled := V_I(row[k]);
    end;

  if not Select_All('SELECT id, mat_id, ver, enabled FROM ' + C_Route) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Routes, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Routes[i].Id := V_I(row[k]); Inc(k);
      B.Routes[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Routes[i].Ver := V_I(row[k]); Inc(k);
      B.Routes[i].Enabled := V_I(row[k]);
    end;

  if not Select_All('SELECT id, route_id, seq, name, wc_id, setup_min, run_min, ' +
    'people FROM ' + C_Op) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Ops, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Ops[i].Id := V_I(row[k]); Inc(k);
      B.Ops[i].Route_Id := V_I(row[k]); Inc(k);
      B.Ops[i].Seq := V_I(row[k]); Inc(k);
      B.Ops[i].Name_ := V_S(row[k]); Inc(k);
      B.Ops[i].Wc_Id := V_I(row[k]); Inc(k);
      B.Ops[i].Setup_Min := V_D(row[k]); Inc(k);
      B.Ops[i].Run_Min := V_D(row[k]); Inc(k);
      B.Ops[i].People := V_I(row[k]);
    end;

  if not Select_All('SELECT id, mo_no, mat_id, bom_id, route_id, qty, done, scrap, ' +
    'day, start_day, due_day, st, mat_cost, op_cost, src, memo FROM ' + C_Mo) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Mos, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Mos[i].Id := V_I(row[k]); Inc(k);
      B.Mos[i].No_ := V_S(row[k]); Inc(k);
      B.Mos[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Mos[i].Bom_Id := V_I(row[k]); Inc(k);
      B.Mos[i].Route_Id := V_I(row[k]); Inc(k);
      B.Mos[i].Qty := V_D(row[k]); Inc(k);
      B.Mos[i].Done := V_D(row[k]); Inc(k);
      B.Mos[i].Scrap := V_D(row[k]); Inc(k);
      B.Mos[i].Day_ := V_S(row[k]); Inc(k);
      B.Mos[i].Start_Day := V_S(row[k]); Inc(k);
      B.Mos[i].Due_Day := V_S(row[k]); Inc(k);
      B.Mos[i].St := V_I(row[k]); Inc(k);
      B.Mos[i].Mat_Cost := V_D(row[k]); Inc(k);
      B.Mos[i].Op_Cost := V_D(row[k]); Inc(k);
      B.Mos[i].Src := V_S(row[k]); Inc(k);
      B.Mos[i].Memo := V_S(row[k]);
    end;
  Trace_Mark(Format('  mos=%d', [cnt]));

  if not Select_All('SELECT id, mo_id, mat_id, need, issued, unit_cost, amount, ' +
    'op_seq FROM ' + C_MoComp) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Mo_Comps, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Mo_Comps[i].Id := V_I(row[k]); Inc(k);
      B.Mo_Comps[i].Mo_Id := V_I(row[k]); Inc(k);
      B.Mo_Comps[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Mo_Comps[i].Need := V_D(row[k]); Inc(k);
      B.Mo_Comps[i].Issued := V_D(row[k]); Inc(k);
      B.Mo_Comps[i].Unit_Cost := V_D(row[k]); Inc(k);
      B.Mo_Comps[i].Amount := V_D(row[k]); Inc(k);
      B.Mo_Comps[i].Op_Seq := V_I(row[k]);
    end;

  if not Select_All('SELECT id, mo_id, seq, name, wc_id, plan_min, act_min, ok_qty, ' +
    'ng_qty, st FROM ' + C_MoOp) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Mo_Ops, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Mo_Ops[i].Id := V_I(row[k]); Inc(k);
      B.Mo_Ops[i].Mo_Id := V_I(row[k]); Inc(k);
      B.Mo_Ops[i].Seq := V_I(row[k]); Inc(k);
      B.Mo_Ops[i].Name_ := V_S(row[k]); Inc(k);
      B.Mo_Ops[i].Wc_Id := V_I(row[k]); Inc(k);
      B.Mo_Ops[i].Plan_Min := V_D(row[k]); Inc(k);
      B.Mo_Ops[i].Act_Min := V_D(row[k]); Inc(k);
      B.Mo_Ops[i].Ok_Qty := V_D(row[k]); Inc(k);
      B.Mo_Ops[i].Ng_Qty := V_D(row[k]); Inc(k);
      B.Mo_Ops[i].St := V_I(row[k]);
    end;

  if not Select_All('SELECT id, issue_no, mo_id, day, memo, st FROM ' + C_Issue) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Issues, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Issues[i].Id := V_I(row[k]); Inc(k);
      B.Issues[i].No_ := V_S(row[k]); Inc(k);
      B.Issues[i].Mo_Id := V_I(row[k]); Inc(k);
      B.Issues[i].Day_ := V_S(row[k]); Inc(k);
      B.Issues[i].Memo := V_S(row[k]); Inc(k);
      B.Issues[i].St := V_I(row[k]);
    end;

  if not Select_All('SELECT id, issue_id, mat_id, qty, unit_cost, amount FROM ' +
    C_IssueLine) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Issue_Lines, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Issue_Lines[i].Id := V_I(row[k]); Inc(k);
      B.Issue_Lines[i].Issue_Id := V_I(row[k]); Inc(k);
      B.Issue_Lines[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Issue_Lines[i].Qty := V_D(row[k]); Inc(k);
      B.Issue_Lines[i].Unit_Cost := V_D(row[k]); Inc(k);
      B.Issue_Lines[i].Amount := V_D(row[k]);
    end;

  if not Select_All('SELECT id, rep_no, mo_id, seq, wc_id, day, ok_qty, ng_qty, ' +
    'act_min, op_user, st FROM ' + C_Report) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Reports, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Reports[i].Id := V_I(row[k]); Inc(k);
      B.Reports[i].No_ := V_S(row[k]); Inc(k);
      B.Reports[i].Mo_Id := V_I(row[k]); Inc(k);
      B.Reports[i].Seq := V_I(row[k]); Inc(k);
      B.Reports[i].Wc_Id := V_I(row[k]); Inc(k);
      B.Reports[i].Day_ := V_S(row[k]); Inc(k);
      B.Reports[i].Ok_Qty := V_D(row[k]); Inc(k);
      B.Reports[i].Ng_Qty := V_D(row[k]); Inc(k);
      B.Reports[i].Act_Min := V_D(row[k]); Inc(k);
      B.Reports[i].Operator_ := V_S(row[k]); Inc(k);
      B.Reports[i].St := V_I(row[k]);
    end;

  if not Select_All('SELECT id, rec_no, mo_id, day, qty, mat_cost, op_cost, ' +
    'unit_cost, st FROM ' + C_Receipt) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Receipts, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Receipts[i].Id := V_I(row[k]); Inc(k);
      B.Receipts[i].No_ := V_S(row[k]); Inc(k);
      B.Receipts[i].Mo_Id := V_I(row[k]); Inc(k);
      B.Receipts[i].Day_ := V_S(row[k]); Inc(k);
      B.Receipts[i].Qty := V_D(row[k]); Inc(k);
      B.Receipts[i].Mat_Cost := V_D(row[k]); Inc(k);
      B.Receipts[i].Op_Cost := V_D(row[k]); Inc(k);
      B.Receipts[i].Unit_Cost := V_D(row[k]); Inc(k);
      B.Receipts[i].St := V_I(row[k]);
    end;

  if not Select_All('SELECT id, mat_id, wh, qty, value FROM ' + C_Stock) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Stocks, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Stocks[i].Id := V_I(row[k]); Inc(k);
      B.Stocks[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Stocks[i].Wh := V_S(row[k]); Inc(k);
      B.Stocks[i].Qty := V_D(row[k]); Inc(k);
      B.Stocks[i].Value := V_D(row[k]);
    end;

  if not Select_All('SELECT id, mat_id, wh, day, no, kind, qty_in, qty_out, ' +
    'unit_cost, amount FROM ' + C_Ledger) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Ledgers, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Ledgers[i].Id := V_I(row[k]); Inc(k);
      B.Ledgers[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Ledgers[i].Wh := V_S(row[k]); Inc(k);
      B.Ledgers[i].Day_ := V_S(row[k]); Inc(k);
      B.Ledgers[i].No_ := V_S(row[k]); Inc(k);
      B.Ledgers[i].Kind_ := V_S(row[k]); Inc(k);
      B.Ledgers[i].Qty_In := V_D(row[k]); Inc(k);
      B.Ledgers[i].Qty_Out := V_D(row[k]); Inc(k);
      B.Ledgers[i].Unit_Cost := V_D(row[k]); Inc(k);
      B.Ledgers[i].Amount := V_D(row[k]);
    end;

  if not Select_All('SELECT id, qc_no, kind, ref_no, mat_id, mo_id, op_seq, lot, ' +
    'chk_qty, ok_qty, ng_qty, defect, checker, day, memo FROM ' + C_Qc) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Qcs, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Qcs[i].Id := V_I(row[k]); Inc(k);
      B.Qcs[i].No_ := V_S(row[k]); Inc(k);
      B.Qcs[i].Kind_ := V_S(row[k]); Inc(k);
      B.Qcs[i].Ref_No := V_S(row[k]); Inc(k);
      B.Qcs[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Qcs[i].Mo_Id := V_I(row[k]); Inc(k);
      B.Qcs[i].Seq := V_I(row[k]); Inc(k);
      B.Qcs[i].Lot_ := V_S(row[k]); Inc(k);
      B.Qcs[i].Chk := V_D(row[k]); Inc(k);
      B.Qcs[i].Ok := V_D(row[k]); Inc(k);
      B.Qcs[i].Ng := V_D(row[k]); Inc(k);
      B.Qcs[i].Defect := V_S(row[k]); Inc(k);
      B.Qcs[i].Checker := V_S(row[k]); Inc(k);
      B.Qcs[i].Day_ := V_S(row[k]); Inc(k);
      B.Qcs[i].Memo := V_S(row[k]);
    end;

  if not Select_All('SELECT id, sub_no, vendor, mat_id, qty, fee, comp_cost, ' +
    'sent_qty, recv_qty, st, day, due_day, memo FROM ' + C_Sub) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Subs, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Subs[i].Id := V_I(row[k]); Inc(k);
      B.Subs[i].No_ := V_S(row[k]); Inc(k);
      B.Subs[i].Vendor := V_S(row[k]); Inc(k);
      B.Subs[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Subs[i].Qty := V_D(row[k]); Inc(k);
      B.Subs[i].Fee := V_D(row[k]); Inc(k);
      B.Subs[i].Comp_Cost := V_D(row[k]); Inc(k);
      B.Subs[i].Sent_Qty := V_D(row[k]); Inc(k);
      B.Subs[i].Recv_Qty := V_D(row[k]); Inc(k);
      B.Subs[i].St := V_I(row[k]); Inc(k);
      B.Subs[i].Day_ := V_S(row[k]); Inc(k);
      B.Subs[i].Due_Day := V_S(row[k]); Inc(k);
      B.Subs[i].Memo := V_S(row[k]);
    end;

  if not Select_All('SELECT id, sub_id, mat_id, qty, unit_cost, amount FROM ' + C_SubLine) then
      exit;
  cnt := Length(res.Rows);
  SetLength(B.Sub_Lines, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Sub_Lines[i].Id := V_I(row[k]); Inc(k);
      B.Sub_Lines[i].Sub_Id := V_I(row[k]); Inc(k);
      B.Sub_Lines[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Sub_Lines[i].Qty := V_D(row[k]); Inc(k);
      B.Sub_Lines[i].Unit_Cost := V_D(row[k]); Inc(k);
      B.Sub_Lines[i].Amount := V_D(row[k]);
    end;

  if not Select_All('SELECT id, mo_id, mat_id, qty, recv, unit_cost, memo FROM ' + C_Cop) then
      exit;
  Trace_Mark('  cop: select returned');
  cnt := Length(res.Rows);
  SetLength(B.Cops, cnt);
  for i := 0 to cnt - 1 do
    begin
      row := res.Rows[i];
      k := 0;
      B.Cops[i].Id := V_I(row[k]); Inc(k);
      B.Cops[i].Mo_Id := V_I(row[k]); Inc(k);
      B.Cops[i].Mat_Id := V_I(row[k]); Inc(k);
      B.Cops[i].Qty := V_D(row[k]); Inc(k);
      B.Cops[i].Recv := V_D(row[k]); Inc(k);
      B.Cops[i].Unit_Cost := V_D(row[k]); Inc(k);
      B.Cops[i].Memo := V_S(row[k]);
    end;

  Trace_Mark('  cop: rows copied');
  Result := True;
end;
{ Id allocation ------------------------------------------------------- }
{ Ids come from the loaded book rather than a sequence table: the tables are
  small, the book is already in memory, and a max+1 cannot drift from the data
  the way a sequence row can. }

function Next_Id(const B: TBook; const Tbl_: string): Int64;
var
  i: Integer;
  m: Int64;
begin
  m := 0;
  { Only one guard can match, so a flat sequence is enough. It also avoids the
    dangling-else trap a long if/else chain of for loops falls into: the else
    would bind to the inner if and the loop would end up nested in itself. }
  if Tbl_ = C_Mat then
    begin
      for i := 0 to Length(B.Mats) - 1 do
        if B.Mats[i].Id > m then
            m := B.Mats[i].Id;
    end;
  if Tbl_ = C_Bom then
    begin
      for i := 0 to Length(B.Boms) - 1 do
        if B.Boms[i].Id > m then
            m := B.Boms[i].Id;
    end;
  if Tbl_ = C_BomLine then
    begin
      for i := 0 to Length(B.Bom_Lines) - 1 do
        if B.Bom_Lines[i].Id > m then
            m := B.Bom_Lines[i].Id;
    end;
  if Tbl_ = C_Wc then
    begin
      for i := 0 to Length(B.Wcs) - 1 do
        if B.Wcs[i].Id > m then
            m := B.Wcs[i].Id;
    end;
  if Tbl_ = C_Route then
    begin
      for i := 0 to Length(B.Routes) - 1 do
        if B.Routes[i].Id > m then
            m := B.Routes[i].Id;
    end;
  if Tbl_ = C_Op then
    begin
      for i := 0 to Length(B.Ops) - 1 do
        if B.Ops[i].Id > m then
            m := B.Ops[i].Id;
    end;
  if Tbl_ = C_Mo then
    begin
      for i := 0 to Length(B.Mos) - 1 do
        if B.Mos[i].Id > m then
            m := B.Mos[i].Id;
    end;
  if Tbl_ = C_MoComp then
    begin
      for i := 0 to Length(B.Mo_Comps) - 1 do
        if B.Mo_Comps[i].Id > m then
            m := B.Mo_Comps[i].Id;
    end;
  if Tbl_ = C_MoOp then
    begin
      for i := 0 to Length(B.Mo_Ops) - 1 do
        if B.Mo_Ops[i].Id > m then
            m := B.Mo_Ops[i].Id;
    end;
  if Tbl_ = C_Issue then
    begin
      for i := 0 to Length(B.Issues) - 1 do
        if B.Issues[i].Id > m then
            m := B.Issues[i].Id;
    end;
  if Tbl_ = C_IssueLine then
    begin
      for i := 0 to Length(B.Issue_Lines) - 1 do
        if B.Issue_Lines[i].Id > m then
            m := B.Issue_Lines[i].Id;
    end;
  if Tbl_ = C_Report then
    begin
      for i := 0 to Length(B.Reports) - 1 do
        if B.Reports[i].Id > m then
            m := B.Reports[i].Id;
    end;
  if Tbl_ = C_Receipt then
    begin
      for i := 0 to Length(B.Receipts) - 1 do
        if B.Receipts[i].Id > m then
            m := B.Receipts[i].Id;
    end;
  if Tbl_ = C_Stock then
    begin
      for i := 0 to Length(B.Stocks) - 1 do
        if B.Stocks[i].Id > m then
            m := B.Stocks[i].Id;
    end;
  if Tbl_ = C_Ledger then
    begin
      for i := 0 to Length(B.Ledgers) - 1 do
        if B.Ledgers[i].Id > m then
            m := B.Ledgers[i].Id;
    end;
  if Tbl_ = C_Qc then
    begin
      for i := 0 to Length(B.Qcs) - 1 do
        if B.Qcs[i].Id > m then
            m := B.Qcs[i].Id;
    end;
  if Tbl_ = C_Sub then
    begin
      for i := 0 to Length(B.Subs) - 1 do
        if B.Subs[i].Id > m then
            m := B.Subs[i].Id;
    end;
  if Tbl_ = C_SubLine then
    begin
      for i := 0 to Length(B.Sub_Lines) - 1 do
        if B.Sub_Lines[i].Id > m then
            m := B.Sub_Lines[i].Id;
    end;
  if Tbl_ = C_Cop then
    begin
      for i := 0 to Length(B.Cops) - 1 do
        if B.Cops[i].Id > m then
            m := B.Cops[i].Id;
    end;
  Result := m + 1;
end;

{ Lookups ------------------------------------------------------------- }

function Find_Mat(const B: TBook; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Mats) - 1 do
    if B.Mats[i].Id = Id then
        exit(i);
end;

function Find_Wc(const B: TBook; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Wcs) - 1 do
    if B.Wcs[i].Id = Id then
        exit(i);
end;

function Find_Bom(const B: TBook; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Boms) - 1 do
    if B.Boms[i].Id = Id then
        exit(i);
end;

function Bom_Of(const B: TBook; Mat_Id: Int64): Integer;
var
  i, best: Integer;
begin
  Result := -1;
  best := -1;
  for i := 0 to Length(B.Boms) - 1 do
    if (B.Boms[i].Mat_Id = Mat_Id) and (B.Boms[i].Enabled = 1) then
      if B.Boms[i].Ver > best then
        begin
          best := B.Boms[i].Ver;
          Result := i;
        end;
end;

function Route_Of(const B: TBook; Mat_Id: Int64): Integer;
var
  i, best: Integer;
begin
  Result := -1;
  best := -1;
  for i := 0 to Length(B.Routes) - 1 do
    if (B.Routes[i].Mat_Id = Mat_Id) and (B.Routes[i].Enabled = 1) then
      if B.Routes[i].Ver > best then
        begin
          best := B.Routes[i].Ver;
          Result := i;
        end;
end;

function Find_Mo(const B: TBook; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Mos) - 1 do
    if B.Mos[i].Id = Id then
        exit(i);
end;

function Find_Stock(const B: TBook; Mat_Id: Int64; const Wh_: string): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Stocks) - 1 do
    if (B.Stocks[i].Mat_Id = Mat_Id) and (B.Stocks[i].Wh = Wh_) then
        exit(i);
end;

function Qty_On(const B: TBook; Mat_Id: Int64; const Wh_: string): Double;
var
  i: Integer;
begin
  Result := 0;
  i := Find_Stock(B, Mat_Id, Wh_);
  if i >= 0 then
      Result := B.Stocks[i].Qty;
end;

function Val_On(const B: TBook; Mat_Id: Int64; const Wh_: string): Double;
var
  i: Integer;
begin
  Result := 0;
  i := Find_Stock(B, Mat_Id, Wh_);
  if i >= 0 then
      Result := B.Stocks[i].Value;
end;

function Avg_On(const B: TBook; Mat_Id: Int64; const Wh_: string): Double;
var
  q, v: Double;
begin
  Result := 0;
  q := Qty_On(B, Mat_Id, Wh_);
  v := Val_On(B, Mat_Id, Wh_);
  if q > 0.000001 then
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

function On_Hand(const B: TBook; Mat_Id: Int64): Double;
begin
  { Work in progress is not available to plan with: it has already been eaten by
    an order that has not finished. Only RM and FG count as on hand. }
  Result := Qty_On(B, Mat_Id, WH_RM) + Qty_On(B, Mat_Id, WH_FG);
end;

{ Stock movement ------------------------------------------------------ }

{ The only function that writes stock. Every posting goes through here so the
  ledger and the balance can never disagree: a movement writes one stock row and
  one ledger row with the same value. }
{ The book a posting writes into was loaded before the first write, so Next_Id
  keeps returning the same number for the whole call. Two rows inserted in one
  pass - the two components of a kit going into WIP, or two components going out
  to a vendor - therefore shared an id, and every later UPDATE ... WHERE id = N
  hit both rows at once. These hints are the little bit of state that turns
  Next_Id into a usable allocator for the duration of a posting session; ids may
  end up with gaps, which is harmless. }
var
  GId_Hint_Stock: Int64;
  GId_Hint_Ledger: Int64;

function Alloc_Id(const B: TBook; const Tbl_: string; var Hint: Int64): Int64;
begin
  Result := Next_Id(B, Tbl_);
  if Result <= Hint then
      Result := Hint + 1;
  Hint := Result;
end;

function Post_Move(const Dir_: string; const B: TBook; Mat_Id: Int64;
  const Wh_, Day_, No_, Kind_: string; Qty_In, Qty_Out, Unit_Cost: Double;
  out Err_: string): Boolean;
var
  msg: string;
  n: Integer;
  st: Integer;
  new_q, new_v, amt: Double;
  id: Int64;
begin
  Result := False;
  Err_ := '';
  if (Qty_In = 0) and (Qty_Out = 0) then
    begin
      Result := True;
      exit;
    end;
  st := Find_Stock(B, Mat_Id, Wh_);
  if st >= 0 then
    begin
      new_q := B.Stocks[st].Qty + Qty_In - Qty_Out;
      new_v := B.Stocks[st].Value + Qty_In * Unit_Cost - Qty_Out * Unit_Cost;
      if not Run_SQL(Dir_, Format('UPDATE %s SET qty = %s, value = %s WHERE id = %d',
        [C_Stock, Num4(new_q), Num4(new_v), B.Stocks[st].Id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
    end
  else
    begin
      new_q := Qty_In - Qty_Out;
      new_v := (Qty_In - Qty_Out) * Unit_Cost;
      id := Alloc_Id(B, C_Stock, GId_Hint_Stock);
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, mat_id, wh, qty, value) ' +
        'VALUES (%d, %d, %s, %s, %s)',
        [C_Stock, id, Mat_Id, Q(Wh_), Num4(new_q), Num4(new_v)]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
    end;

  amt := R2((Qty_In - Qty_Out) * Unit_Cost);
  id := Alloc_Id(B, C_Ledger, GId_Hint_Ledger);
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, mat_id, wh, day, no, kind, ' +
    'qty_in, qty_out, unit_cost, amount) VALUES (%d, %d, %s, %s, %s, %s, %s, %s, %s, %s)',
    [C_Ledger, id, Mat_Id, Q(Wh_), Q(Day_), Q(No_), Q(Kind_),
     Num4(Qty_In), Num4(Qty_Out), Num4(Unit_Cost), Num4(amt)]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Result := True;
end;

{ Master data --------------------------------------------------------- }

function Save_Mat(const Dir_: string; const M: TMat; out Err_, Msg_: string): Boolean;
var
  B: TBook;
  i, n: Integer;
  msg: string;
  id: Int64;
begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  if Trim(M.Code) = '' then
    begin
      Err_ := '物料编码不能为空';
      exit;
    end;
  if Trim(M.Name_) = '' then
    begin
      Err_ := '物料名称不能为空';
      exit;
    end;
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  for i := 0 to Length(B.Mats) - 1 do
    if (B.Mats[i].Code = M.Code) and (B.Mats[i].Id <> M.Id) then
      begin
        Err_ := '编码 ' + M.Code + ' 已被 ' + B.Mats[i].Name_ + ' 使用';
        exit;
      end;

  if M.Id > 0 then
    begin
      if not Run_SQL(Dir_, Format('UPDATE %s SET code = %s, name = %s, spec = %s, ' +
        'unit = %s, kind = %s, src = %s, std_cost = %s, low_qty = %s, enabled = %d, ' +
        'memo = %s WHERE id = %d',
        [C_Mat, Q(M.Code), Q(M.Name_), Q(M.Spec), Q(M.Unit_), Q(M.Kind_), Q(M.Src),
         Num4(M.Std_Cost), Num4(M.Low_Qty), M.Enabled, Q(M.Memo), M.Id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Msg_ := '已保存 ' + M.Name_;
      Result := True;
      exit;
    end;

  id := Next_Id(B, C_Mat);
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, code, name, spec, unit, kind, src, ' +
    'std_cost, low_qty, enabled, memo) VALUES (%d, %s, %s, %s, %s, %s, %s, %s, %s, %d, %s)',
    [C_Mat, id, Q(M.Code), Q(M.Name_), Q(M.Spec), Q(M.Unit_), Q(M.Kind_), Q(M.Src),
     Num4(M.Std_Cost), Num4(M.Low_Qty), M.Enabled, Q(M.Memo)]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Msg_ := '已新增 ' + M.Name_;
  Result := True;
end;

function Save_Wc(const Dir_: string; const W: TWc; out Err_, Msg_: string): Boolean;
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
      Err_ := '工作中心编码不能为空';
      exit;
    end;
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  for i := 0 to Length(B.Wcs) - 1 do
    if (B.Wcs[i].Code = W.Code) and (B.Wcs[i].Id <> W.Id) then
      begin
        Err_ := '编码 ' + W.Code + ' 已被 ' + B.Wcs[i].Name_ + ' 使用';
        exit;
      end;

  if W.Id > 0 then
    begin
      if not Run_SQL(Dir_, Format('UPDATE %s SET code = %s, name = %s, dept = %s, ' +
        'cap_day = %s, rate = %s, enabled = %d WHERE id = %d',
        [C_Wc, Q(W.Code), Q(W.Name_), Q(W.Dept), Num4(W.Cap_Day), Num4(W.Rate),
         W.Enabled, W.Id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Msg_ := '已保存 ' + W.Name_;
      Result := True;
      exit;
    end;

  id := Next_Id(B, C_Wc);
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, code, name, dept, cap_day, rate, ' +
    'enabled) VALUES (%d, %s, %s, %s, %s, %s, %d)',
    [C_Wc, id, Q(W.Code), Q(W.Name_), Q(W.Dept), Num4(W.Cap_Day), Num4(W.Rate),
     W.Enabled]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Msg_ := '已新增 ' + W.Name_;
  Result := True;
end;

function Set_Mat_Enabled(const Dir_: string; Id: Int64; Enabled: Boolean; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;
  v: Integer;
begin
  Err_ := '';
  if Enabled then
      v := 1
  else
      v := 0;
  Result := Run_SQL(Dir_, Format('UPDATE %s SET enabled = %d WHERE id = %d',
    [C_Mat, v, Id]), msg, n);
  if not Result then
      Err_ := msg;
end;

{ A BOM is replaced wholesale: header written, old lines deleted, new lines
  inserted. Piecemeal line editing would let a half-saved recipe reach the floor,
  and a recipe is the one thing that must never be half-saved. }
function Save_Bom(const Dir_: string; const H: TBom; const Lines_: TBomLineArray;
  out Out_Id: Int64; out Err_: string): Boolean;
var
  B: TBook;
  i, n, seq: Integer;
  msg: string;
  bom_id, line_id: Int64;
begin
  Result := False;
  Err_ := '';
  Out_Id := 0;
  if H.Mat_Id <= 0 then
    begin
      Err_ := '请先选择母件物料';
      exit;
    end;
  if H.Qty <= 0 then
    begin
      Err_ := '基准数量必须大于 0';
      exit;
    end;
  if Length(Lines_) = 0 then
    begin
      Err_ := 'BOM 至少要有一个组件';
      exit;
    end;
  for i := 0 to Length(Lines_) - 1 do
    begin
      if Lines_[i].Mat_Id <= 0 then
        begin
          Err_ := '第 ' + IntToStr(i + 1) + ' 行没有选择组件';
          exit;
        end;
      if Lines_[i].Qty <= 0 then
        begin
          Err_ := '第 ' + IntToStr(i + 1) + ' 行用量必须大于 0';
          exit;
        end;
    end;

  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;

  if H.Id > 0 then
    begin
      bom_id := H.Id;
      if not Run_SQL(Dir_, Format('UPDATE %s SET mat_id = %d, ver = %d, qty = %s, ' +
        'enabled = %d, memo = %s WHERE id = %d',
        [C_Bom, H.Mat_Id, H.Ver, Num4(H.Qty), H.Enabled, Q(H.Memo), bom_id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      if not Run_SQL(Dir_, Format('DELETE FROM %s WHERE bom_id = %d', [C_BomLine, bom_id]),
        msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
    end
  else
    begin
      bom_id := Next_Id(B, C_Bom);
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, mat_id, ver, qty, enabled, memo) ' +
        'VALUES (%d, %d, %d, %s, %d, %s)',
        [C_Bom, bom_id, H.Mat_Id, H.Ver, Num4(H.Qty), H.Enabled, Q(H.Memo)]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
    end;

  line_id := Next_Id(B, C_BomLine);
  for i := 0 to Length(Lines_) - 1 do
    begin
      seq := Lines_[i].Op_Seq;
      if seq < 0 then
          seq := 0;
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, bom_id, mat_id, qty, loss, ' +
        'op_seq) VALUES (%d, %d, %d, %s, %s, %d)',
        [C_BomLine, line_id, bom_id, Lines_[i].Mat_Id, Num4(Lines_[i].Qty),
         Num4(Lines_[i].Loss), seq]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Inc(line_id);
    end;
  Out_Id := bom_id;
  Result := True;
end;

function Save_Route(const Dir_: string; const H: TRoute; const Ops_: TOpArray;
  out Out_Id: Int64; out Err_: string): Boolean;
var
  B: TBook;
  i, n: Integer;
  msg: string;
  route_id, op_id: Int64;
begin
  Result := False;
  Err_ := '';
  Out_Id := 0;
  if H.Mat_Id <= 0 then
    begin
      Err_ := '请先选择物料';
      exit;
    end;
  for i := 0 to Length(Ops_) - 1 do
    if Ops_[i].Wc_Id <= 0 then
      begin
        Err_ := '第 ' + IntToStr(i + 1) + ' 道工序没有选择工作中心';
        exit;
      end;

  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;

  if H.Id > 0 then
    begin
      route_id := H.Id;
      if not Run_SQL(Dir_, Format('UPDATE %s SET mat_id = %d, ver = %d, enabled = %d ' +
        'WHERE id = %d', [C_Route, H.Mat_Id, H.Ver, H.Enabled, route_id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      if not Run_SQL(Dir_, Format('DELETE FROM %s WHERE route_id = %d', [C_Op, route_id]),
        msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
    end
  else
    begin
      route_id := Next_Id(B, C_Route);
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, mat_id, ver, enabled) ' +
        'VALUES (%d, %d, %d, %d)', [C_Route, route_id, H.Mat_Id, H.Ver, H.Enabled]),
        msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
    end;

  op_id := Next_Id(B, C_Op);
  for i := 0 to Length(Ops_) - 1 do
    begin
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, route_id, seq, name, wc_id, ' +
        'setup_min, run_min, people) VALUES (%d, %d, %d, %s, %d, %s, %s, %d)',
        [C_Op, op_id, route_id, Ops_[i].Seq, Q(Ops_[i].Name_), Ops_[i].Wc_Id,
         Num4(Ops_[i].Setup_Min), Num4(Ops_[i].Run_Min), Ops_[i].People]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Inc(op_id);
    end;
  Out_Id := route_id;
  Result := True;
end;

function Delete_Bom(const Dir_: string; Id: Int64; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;
begin
  Err_ := '';
  if not Run_SQL(Dir_, Format('DELETE FROM %s WHERE bom_id = %d', [C_BomLine, Id]), msg, n) then
    begin
      Err_ := msg;
      exit(False);
    end;
  Result := Run_SQL(Dir_, Format('DELETE FROM %s WHERE id = %d', [C_Bom, Id]), msg, n);
  if not Result then
      Err_ := msg;
end;

{ Cost ---------------------------------------------------------------- }

function Mat_Cost_Visit(const B: TBook; Mat_Id: Int64; var Seen: TId_Array): Double;
var
  i, mi, bi, k: Integer;
  bom: Integer;
  hit: Boolean;
  mat_c, op_c, line_q, total: Double;
  sub: Double;
begin
  Result := 0;
  mi := Find_Mat(B, Mat_Id);
  if mi < 0 then
      exit;

  { A bought item costs what the master says. That is the only number the system
    can know without a purchase history, and it is what SAP calls the moving
    average price placeholder. }
  if B.Mats[mi].Src <> MS_MAKE then
      exit(B.Mats[mi].Std_Cost);

  { A BOM that eventually contains its own product would recurse forever; the
    guard stops at the second visit and values the sub-assembly at its stored
    standard cost instead. }
  hit := False;
  for k := 0 to Length(Seen) - 1 do
    if Seen[k] = Mat_Id then
        hit := True;
  if hit then
      exit(B.Mats[mi].Std_Cost);
  SetLength(Seen, Length(Seen) + 1);
  Seen[High(Seen)] := Mat_Id;

  bom := Bom_Of(B, Mat_Id);
  if bom < 0 then
      exit(B.Mats[mi].Std_Cost);

  total := 0;
  for i := 0 to Length(B.Bom_Lines) - 1 do
    if B.Bom_Lines[i].Bom_Id = B.Boms[bom].Id then
      begin
        { Loss is a percentage of the component, so 2% on 100 gives 102. }
        line_q := B.Bom_Lines[i].Qty * (1 + B.Bom_Lines[i].Loss / 100);
        sub := Mat_Cost_Visit(B, B.Bom_Lines[i].Mat_Id, Seen);
        total := total + line_q * sub;
      end;

  { Operation cost per unit: setup is spread over the BOM base quantity, run time
    is per unit. That is why the base quantity exists at all. }
  bi := -1;
  for k := 0 to Length(B.Routes) - 1 do
    if (B.Routes[k].Mat_Id = Mat_Id) and (B.Routes[k].Enabled = 1) then
      if (bi < 0) or (B.Routes[k].Ver > B.Routes[bi].Ver) then
          bi := k;
  if (bi >= 0) and (B.Boms[bom].Qty > 0) then
    for i := 0 to Length(B.Ops) - 1 do
      if B.Ops[i].Route_Id = B.Routes[bi].Id then
        begin
          k := Find_Wc(B, B.Ops[i].Wc_Id);
          if k >= 0 then
              total := total + (B.Ops[i].Setup_Min / B.Boms[bom].Qty + B.Ops[i].Run_Min)
                / 60 * B.Wcs[k].Rate;
        end;

  Result := R2(total);
end;

function Mat_Cost(const B: TBook; Mat_Id: Int64): Double;
var
  seen: TId_Array;
begin
  SetLength(seen, 0);
  Result := Mat_Cost_Visit(B, Mat_Id, seen);
end;

function Bom_Unit_Cost(const B: TBook; Bom_Id: Int64; out Mat_C_, Op_C_: Double): Double;
var
  bi, i, k: Integer;
  sub, q: Double;
  route: Integer;
begin
  Mat_C_ := 0;
  Op_C_ := 0;
  Result := 0;
  bi := Find_Bom(B, Bom_Id);
  if bi < 0 then
      exit;
  for i := 0 to Length(B.Bom_Lines) - 1 do
    if B.Bom_Lines[i].Bom_Id = Bom_Id then
      begin
        q := B.Bom_Lines[i].Qty * (1 + B.Bom_Lines[i].Loss / 100);
        sub := Mat_Cost(B, B.Bom_Lines[i].Mat_Id);
        Mat_C_ := Mat_C_ + q * sub;
      end;
  Mat_C_ := R2(Mat_C_);
  if B.Boms[bi].Qty > 0 then
    begin
      route := Route_Of(B, B.Boms[bi].Mat_Id);
      if route >= 0 then
        for i := 0 to Length(B.Ops) - 1 do
          if B.Ops[i].Route_Id = B.Routes[route].Id then
            begin
              k := Find_Wc(B, B.Ops[i].Wc_Id);
              if k >= 0 then
                  Op_C_ := Op_C_ + (B.Ops[i].Setup_Min / B.Boms[bi].Qty + B.Ops[i].Run_Min)
                    / 60 * B.Wcs[k].Rate;
            end;
    end;
  Op_C_ := R2(Op_C_);
  Result := R2(Mat_C_ + Op_C_);
end;

function Roll_Std_Cost(const Dir_: string; out Changed_: Integer; out Err_: string): Boolean;
var
  B: TBook;
  i, n: Integer;
  msg: string;
  c: Double;
begin
  Result := False;
  Changed_ := 0;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  for i := 0 to Length(B.Mats) - 1 do
    if B.Mats[i].Src = MS_MAKE then
      begin
        c := Mat_Cost(B, B.Mats[i].Id);
        if ABS(c - B.Mats[i].Std_Cost) > 0.004 then
          begin
            if not Run_SQL(Dir_, Format('UPDATE %s SET std_cost = %s WHERE id = %d',
              [C_Mat, Num4(c), B.Mats[i].Id]), msg, n) then
              begin
                Err_ := msg;
                exit;
              end;
            Inc(Changed_);
          end;
      end;
  Result := True;
end;

{ Production orders --------------------------------------------------- }

function Next_Mo_No(const B: TBook): string;
var
  i, v, m: Integer;
  pfx: string;
begin
  pfx := 'MO' + FormatDateTime('yyyymm', Now);
  m := 0;
  for i := 0 to Length(B.Mos) - 1 do
    if Copy(B.Mos[i].No_, 1, Length(pfx)) = pfx then
      begin
        v := StrToIntDef(Copy(B.Mos[i].No_, Length(pfx) + 1, 4), 0);
        if v > m then
            m := v;
      end;
  Result := pfx + Format('%.4d', [m + 1]);
end;

function Next_Doc_No(const B: TBook; const Pfx: string; Kind_: Integer): string;
var
  i, v, m: Integer;
  p: string;
begin
  p := Pfx + FormatDateTime('yyyymm', Now);
  m := 0;
  if Kind_ = 1 then
    begin
      for i := 0 to Length(B.Issues) - 1 do
        if Copy(B.Issues[i].No_, 1, Length(p)) = p then
          begin
            v := StrToIntDef(Copy(B.Issues[i].No_, Length(p) + 1, 4), 0);
            if v > m then
                m := v;
          end;
    end
  else if Kind_ = 2 then
    begin
      for i := 0 to Length(B.Receipts) - 1 do
        if Copy(B.Receipts[i].No_, 1, Length(p)) = p then
          begin
            v := StrToIntDef(Copy(B.Receipts[i].No_, Length(p) + 1, 4), 0);
            if v > m then
                m := v;
          end;
    end
  else
    begin
      for i := 0 to Length(B.Reports) - 1 do
        if Copy(B.Reports[i].No_, 1, Length(p)) = p then
          begin
            v := StrToIntDef(Copy(B.Reports[i].No_, Length(p) + 1, 4), 0);
            if v > m then
                m := v;
          end;
    end;
  Result := p + Format('%.4d', [m + 1]);
end;

function Mo_Create(const Dir_: string; Mat_Id: Int64; Qty: Double;
  const Day_, Due_Day, Src, Memo_: string;
  out Mo_Id: Int64; out No_: string; out Err_: string): Boolean;
var
  B: TBook;
  mi, bi, ri, i, n: Integer;
  msg: string;
  id, comp_id, op_id: Int64;
  scale, need, plan_min: Double;
  d: string;
  ops_found: Boolean;
begin
  Result := False;
  Mo_Id := 0;
  No_ := '';
  Err_ := '';
  if Qty <= 0 then
    begin
      Err_ := '生产数量必须大于 0';
      exit;
    end;
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;

  mi := Find_Mat(B, Mat_Id);
  if mi < 0 then
    begin
      Err_ := '物料不存在';
      exit;
    end;
  bi := Bom_Of(B, Mat_Id);
  if bi < 0 then
    begin
      Err_ := '物料 ' + B.Mats[mi].Name_ + ' 没有启用的 BOM，无法下达生产';
      exit;
    end;
  ri := Route_Of(B, Mat_Id);

  id := Next_Id(B, C_Mo);
  No_ := Next_Mo_No(B);
  d := Day_;
  if Trim(d) = '' then
      d := Today_S;
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, mo_no, mat_id, bom_id, route_id, ' +
    'qty, done, scrap, day, start_day, due_day, st, mat_cost, op_cost, src, memo) ' +
    'VALUES (%d, %s, %d, %d, %d, %s, 0, 0, %s, %s, %s, %d, 0, 0, %s, %s)',
    [C_Mo, id, Q(No_), Mat_Id, B.Boms[bi].Id, B.Boms[bi].Id,
     Num4(Qty), Q(d), Q(d), Q(Due_Day), MO_DRAFT, Q(Src), Q(Memo_)]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;

  if ri >= 0 then
    begin
      if not Run_SQL(Dir_, Format('UPDATE %s SET route_id = %d WHERE id = %d',
        [C_Mo, B.Routes[ri].Id, id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
    end;

  { The recipe is scaled to the order quantity and frozen. From here on the order
    is a closed world: a BOM edit tomorrow does not touch it. }
  scale := Qty / B.Boms[bi].Qty;
  comp_id := Next_Id(B, C_MoComp);
  for i := 0 to Length(B.Bom_Lines) - 1 do
    if B.Bom_Lines[i].Bom_Id = B.Boms[bi].Id then
      begin
        need := R2(B.Bom_Lines[i].Qty * (1 + B.Bom_Lines[i].Loss / 100) * scale);
        if not Run_SQL(Dir_, Format('INSERT INTO %s (id, mo_id, mat_id, need, issued, ' +
          'unit_cost, amount, op_seq) VALUES (%d, %d, %d, %s, 0, 0, 0, %d)',
          [C_MoComp, comp_id, id, B.Bom_Lines[i].Mat_Id, Num4(need),
           B.Bom_Lines[i].Op_Seq]), msg, n) then
          begin
            Err_ := msg;
            exit;
          end;
        Inc(comp_id);
      end;

  ops_found := False;
  if ri >= 0 then
    begin
      op_id := Next_Id(B, C_MoOp);
      for i := 0 to Length(B.Ops) - 1 do
        if B.Ops[i].Route_Id = B.Routes[ri].Id then
          begin
            plan_min := R2(B.Ops[i].Setup_Min + B.Ops[i].Run_Min * Qty);
            if not Run_SQL(Dir_, Format('INSERT INTO %s (id, mo_id, seq, name, wc_id, ' +
              'plan_min, act_min, ok_qty, ng_qty, st) ' +
              'VALUES (%d, %d, %d, %s, %d, %s, 0, 0, 0, 0)',
              [C_MoOp, op_id, id, B.Ops[i].Seq, Q(B.Ops[i].Name_), B.Ops[i].Wc_Id,
               Num4(plan_min)]), msg, n) then
              begin
                Err_ := msg;
                exit;
              end;
            Inc(op_id);
            ops_found := True;
          end;
    end;
  if not ops_found then
      { An order without a routing is legal - some products are made at a bench
        nobody booked - but it is worth saying so rather than silently having no
        operation to report against. }
      Trace_Mark('mo ' + No_ + ': created without operations');

  Mo_Id := id;
  Result := True;
end;

function Mo_Release(const Dir_: string; Mo_Id: Int64; out Err_: string): Boolean;
var
  B: TBook;
  mi: Integer;
  msg: string;
  n: Integer;
  comps: Integer;
begin
  Result := False;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  mi := Find_Mo(B, Mo_Id);
  if mi < 0 then
    begin
      Err_ := '生产订单不存在';
      exit;
    end;
  if B.Mos[mi].St <> MO_DRAFT then
    begin
      Err_ := '只有草稿状态的订单可以下达';
      exit;
    end;
  comps := 0;
  for n := 0 to Length(B.Mo_Comps) - 1 do
    if B.Mo_Comps[n].Mo_Id = Mo_Id then
        Inc(comps);
  if comps = 0 then
    begin
      Err_ := '订单没有用料明细，先补 BOM 再下达';
      exit;
    end;

  if not Run_SQL(Dir_, Format('UPDATE %s SET st = %d WHERE id = %d',
    [C_Mo, MO_RELEASED, Mo_Id]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Result := True;
end;

function Mo_Issue(const Dir_: string; Mo_Id: Int64; out Value_: Double; out Err_: string): Boolean;
var
  B: TBook;
  mi, i, n, st_i: Integer;
  msg: string;
  issue_id, line_id: Int64;
  no: string;
  d: string;
  short_q, cost, amt, total: Double;
  done_any: Boolean;
begin
  Result := False;
  Value_ := 0;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  mi := Find_Mo(B, Mo_Id);
  if mi < 0 then
    begin
      Err_ := '生产订单不存在';
      exit;
    end;
  { Issuing after work has started is normal on a real floor: the bench reports
    five pieces done and only then walks to the store for the rest of the batch.
    So a running order can still draw material; only a draft (no promise yet) or
    a finished order (nothing left to consume) cannot. }
  if (B.Mos[mi].St <> MO_RELEASED) and (B.Mos[mi].St <> MO_RUNNING) then
    begin
      Err_ := '只有已下达或生产中的订单可以领料';
      exit;
    end;

  { Every line is checked before anything is written, so a partial issue cannot
    leave the store half emptied with no document to explain it. }
  done_any := False;
  for i := 0 to Length(B.Mo_Comps) - 1 do
    if B.Mo_Comps[i].Mo_Id = Mo_Id then
      begin
        short_q := B.Mo_Comps[i].Need - B.Mo_Comps[i].Issued;
        if short_q > 0.0001 then
          begin
            if Qty_On(B, B.Mo_Comps[i].Mat_Id, WH_RM) + 0.0001 < short_q then
              begin
                st_i := Find_Mat(B, B.Mo_Comps[i].Mat_Id);
                if st_i >= 0 then
                    Err_ := '原料不足：' + B.Mats[st_i].Name_ + ' 需 ' + Qty_S(short_q) +
                      '，仓库只有 ' + Qty_S(Qty_On(B, B.Mo_Comps[i].Mat_Id, WH_RM))
                else
                    Err_ := '原料不足';
                exit;
              end;
            done_any := True;
          end;
      end;
  if not done_any then
    begin
      Err_ := '该订单已经全部领料';
      exit;
    end;

  d := Today_S;
  no := Next_Doc_No(B, 'IS', 1);
  issue_id := Next_Id(B, C_Issue);
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, issue_no, mo_id, day, memo, st) ' +
    'VALUES (%d, %s, %d, %s, %s, 1)',
    [C_Issue, issue_id, Q(no), Mo_Id, Q(d), Q(B.Mos[mi].No_)]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;

  line_id := Next_Id(B, C_IssueLine);
  total := 0;
  for i := 0 to Length(B.Mo_Comps) - 1 do
    if B.Mo_Comps[i].Mo_Id = Mo_Id then
      begin
        short_q := R2(B.Mo_Comps[i].Need - B.Mo_Comps[i].Issued);
        if short_q > 0.0001 then
          begin
            { Cost leaves at the average of what is actually on the shelf, which is
              the only defensible price for a material nobody bought today. }
            cost := Avg_On(B, B.Mo_Comps[i].Mat_Id, WH_RM);
            amt := R2(short_q * cost);
            if not Post_Move(Dir_, B, B.Mo_Comps[i].Mat_Id, WH_RM, d, no, LK_ISSUE,
              0, short_q, cost, Err_) then
                exit;
            if not Post_Move(Dir_, B, B.Mo_Comps[i].Mat_Id, WH_WIP, d, no, LK_ISSUE,
              short_q, 0, cost, Err_) then
                exit;
            if not Run_SQL(Dir_, Format('INSERT INTO %s (id, issue_id, mat_id, qty, ' +
              'unit_cost, amount) VALUES (%d, %d, %d, %s, %s, %s)',
              [C_IssueLine, line_id, issue_id, B.Mo_Comps[i].Mat_Id, Num4(short_q),
               Num4(cost), Num4(amt)]), msg, n) then
              begin
                Err_ := msg;
                exit;
              end;
            Inc(line_id);
            if not Run_SQL(Dir_, Format('UPDATE %s SET issued = %s, unit_cost = %s, ' +
              'amount = amount + %s WHERE id = %d',
              [C_MoComp, Num4(B.Mo_Comps[i].Need), Num4(cost), Num4(amt),
               B.Mo_Comps[i].Id]), msg, n) then
              begin
                Err_ := msg;
                exit;
              end;
            total := total + amt;
          end;
      end;

  if not Run_SQL(Dir_, Format('UPDATE %s SET mat_cost = %s, st = %d WHERE id = %d',
    [C_Mo, Num4(B.Mos[mi].Mat_Cost + total), MO_RUNNING, Mo_Id]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Value_ := R2(total);
  Result := True;
end;

function Mo_Report(const Dir_: string; Mo_Id: Int64; Seq: Integer;
  Ok_Qty, Ng_Qty, Act_Min: Double; const Operator_: string; out Err_: string): Boolean;
var
  B: TBook;
  mi, i, oi, wi: Integer;
  msg: string;
  n: Integer;
  rep_id: Int64;
  no: string;
  d: string;
  op_cost: Double;
begin
  Result := False;
  Err_ := '';
  if (Ok_Qty < 0) or (Ng_Qty < 0) or (Act_Min < 0) then
    begin
      Err_ := '报工数量与工时不能为负';
      exit;
    end;
  if (Ok_Qty + Ng_Qty) <= 0 then
    begin
      Err_ := '报工数量必须大于 0';
      exit;
    end;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  mi := Find_Mo(B, Mo_Id);
  if mi < 0 then
    begin
      Err_ := '生产订单不存在';
      exit;
    end;
  if (B.Mos[mi].St <> MO_RELEASED) and (B.Mos[mi].St <> MO_RUNNING) then
    begin
      Err_ := '只有已下达或生产中的订单可以报工';
      exit;
    end;

  oi := -1;
  for i := 0 to Length(B.Mo_Ops) - 1 do
    if (B.Mo_Ops[i].Mo_Id = Mo_Id) and (B.Mo_Ops[i].Seq = Seq) then
        oi := i;
  if oi < 0 then
    begin
      Err_ := '订单没有第 ' + IntToStr(Seq) + ' 道工序';
      exit;
    end;

  d := Today_S;
  no := Next_Doc_No(B, 'RP', 3);
  rep_id := Next_Id(B, C_Report);
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, rep_no, mo_id, seq, wc_id, day, ' +
    'ok_qty, ng_qty, act_min, op_user, st) VALUES (%d, %s, %d, %d, %d, %s, %s, %s, %s, %s, 1)',
    [C_Report, rep_id, Q(no), Mo_Id, Seq, B.Mo_Ops[oi].Wc_Id, Q(d), Num4(Ok_Qty),
     Num4(Ng_Qty), Num4(Act_Min), Q(Operator_)]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;

  if not Run_SQL(Dir_, Format('UPDATE %s SET act_min = %s, ok_qty = %s, ng_qty = %s, ' +
    'st = 2 WHERE id = %d',
    [C_MoOp, Num4(B.Mo_Ops[oi].Act_Min + Act_Min),
     Num4(B.Mo_Ops[oi].Ok_Qty + Ok_Qty), Num4(B.Mo_Ops[oi].Ng_Qty + Ng_Qty),
     B.Mo_Ops[oi].Id]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;

  { Labour cost is minutes at the work center rate. A work center with no rate
    contributes time but no money, which is honest: nobody priced the bench. }
  op_cost := 0;
  wi := Find_Wc(B, B.Mo_Ops[oi].Wc_Id);
  if wi >= 0 then
      op_cost := R2(Act_Min / 60 * B.Wcs[wi].Rate);

  if not Run_SQL(Dir_, Format('UPDATE %s SET op_cost = %s, scrap = %s, st = %d WHERE id = %d',
    [C_Mo, Num4(B.Mos[mi].Op_Cost + op_cost), Num4(B.Mos[mi].Scrap + Ng_Qty),
     MO_RUNNING, Mo_Id]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Result := True;
end;

function Mo_Receive(const Dir_: string; Mo_Id: Int64; Qty: Double;
  out Unit_Cost: Double; out Err_: string): Boolean;
var
  B: TBook;
  mi, i, n: Integer;
  msg: string;
  rec_id: Int64;
  no, d: string;
  mat_part, op_part, total_cost, unit_c: Double;
  wip_val, take_val, take_q: Double;
  credit_all, pool_all, eff_pool, cum_done, cum_target: Double;
  left_q: Double;
  new_st: Integer;
begin
  Result := False;
  Unit_Cost := 0;
  Err_ := '';
  if Qty <= 0 then
    begin
      Err_ := '入库数量必须大于 0';
      exit;
    end;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  mi := Find_Mo(B, Mo_Id);
  if mi < 0 then
    begin
      Err_ := '生产订单不存在';
      exit;
    end;
  if (B.Mos[mi].St <> MO_RELEASED) and (B.Mos[mi].St <> MO_RUNNING) then
    begin
      Err_ := '只有已下达或生产中的订单可以入库';
      exit;
    end;

  { An empty pool means neither material was issued nor time was reported, so a
    receipt here would drop goods into FG at zero value - the only number the
    accounts will ever see for this batch - with nothing on screen to explain
    why. Refuse, and name the two clicks that actually fill the pool. }
  if R2(B.Mos[mi].Mat_Cost + B.Mos[mi].Op_Cost) <= 0.0001 then
    begin
      Err_ := '该单还没有成本：请先在「订单执行台」点“领料”把材料计入，' +
        '或点“报工”把工时计入，再做入库';
      exit;
    end;
  left_q := B.Mos[mi].Qty - B.Mos[mi].Done;
  if Qty > left_q + 0.0001 then
    begin
      Err_ := '入库数量超过订单剩余 ' + Qty_S(left_q);
      exit;
    end;

  { The last main receipt waits until every co-product of the batch is in the
    store. Allowing it earlier would hand the whole cost pool to the main product
    and then add the by-product value on top of it, which invents value nobody
    spent. }
  if (Qty >= left_q - 0.0001) and (Cop_Left(B, Mo_Id) > 0.0001) then
    begin
      Err_ := Format('副产物还有 %s 未入库，请先在「副产物/联产品」台登记入库，再做主产品的最后一次入库',
        [Qty_S(Cop_Left(B, Mo_Id))]);
      exit;
    end;

  { Cost is carried in proportion to the quantity received, so partial receipts
    add up to exactly the order cost and no cent is lost or invented.

    Two things have already left the pool when a receipt happens: the value of
    the receipts before this one, and the value of any co-product that came out
    of the same run. What is left is spread over the quantity still to be
    received, which is the only formulation that stays exact when a by-product is
    received between two partial receipts - the credit lands on the quantity that
    has not been costed yet and never restates a receipt already in the book. }
  credit_all := Cop_Credit(B, Mo_Id);
  pool_all := R2(B.Mos[mi].Mat_Cost + B.Mos[mi].Op_Cost);
  cum_done := 0;
  for i := 0 to Length(B.Receipts) - 1 do
    if B.Receipts[i].Mo_Id = Mo_Id then
        cum_done := cum_done + B.Receipts[i].Mat_Cost + B.Receipts[i].Op_Cost;
  eff_pool := R2(pool_all - cum_done - credit_all);
  if eff_pool < 0 then
      eff_pool := 0;
  cum_target := B.Mos[mi].Qty - B.Mos[mi].Done;
  if (cum_target > 0) and (Qty < cum_target - 0.0001) then
      total_cost := R2(eff_pool * Qty / cum_target)
  else
      { The receipt that finishes the order takes what is left, so rounding can
        never leave a cent stranded in a closed order. }
      total_cost := eff_pool;
  if total_cost < 0 then
      total_cost := 0;
  { The split between material and labour is only bookkeeping - the order's
    total is what the accounts read - so it follows the pool's own mix. }
  if pool_all > 0 then
      mat_part := R2(total_cost * B.Mos[mi].Mat_Cost / pool_all)
  else
      mat_part := total_cost;
  op_part := R2(total_cost - mat_part);
  unit_c := R2(total_cost / Qty);

  d := Today_S;
  no := Next_Doc_No(B, 'RC', 2);
  rec_id := Next_Id(B, C_Receipt);
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, rec_no, mo_id, day, qty, mat_cost, ' +
    'op_cost, unit_cost, st) VALUES (%d, %s, %d, %s, %s, %s, %s, %s, 1)',
    [C_Receipt, rec_id, Q(no), Mo_Id, Q(d), Num4(Qty), Num4(mat_part),
     Num4(op_part), Num4(unit_c)]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;

  { WIP gives up value at the same rate it gives up quantity; if WIP holds less
    value than the formula wants (a correction somebody made by hand) the whole
    remaining WIP goes, so the account can never go negative. }
  wip_val := 0;
  for i := 0 to Length(B.Mo_Comps) - 1 do
    if B.Mo_Comps[i].Mo_Id = Mo_Id then
        wip_val := wip_val + Val_On(B, B.Mo_Comps[i].Mat_Id, WH_WIP);
  take_val := total_cost;
  if take_val > wip_val then
      take_val := wip_val;
  if wip_val > 0 then
    for i := 0 to Length(B.Mo_Comps) - 1 do
      if B.Mo_Comps[i].Mo_Id = Mo_Id then
        begin
          take_q := Qty_On(B, B.Mo_Comps[i].Mat_Id, WH_WIP) *
            (take_val / wip_val);
          if take_q > 0 then
            if not Post_Move(Dir_, B, B.Mo_Comps[i].Mat_Id, WH_WIP, d, no, LK_RECEIPT,
              0, take_q, Avg_On(B, B.Mo_Comps[i].Mat_Id, WH_WIP), Err_) then
                exit;
        end;

  if not Post_Move(Dir_, B, B.Mos[mi].Mat_Id, WH_FG, d, no, LK_RECEIPT,
    Qty, 0, unit_c, Err_) then
      exit;

  { The order is finished exactly when the received quantity reaches the ordered
    quantity; a rounding tolerance keeps 9.999999 from staying open forever. }
  if B.Mos[mi].Done + Qty >= B.Mos[mi].Qty - 0.0001 then
      new_st := MO_DONE
  else
      new_st := MO_RUNNING;
  if not Run_SQL(Dir_, Format('UPDATE %s SET done = %s, st = %d WHERE id = %d',
    [C_Mo, Num4(B.Mos[mi].Done + Qty), new_st, Mo_Id]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Unit_Cost := unit_c;
  Result := True;
end;

function Mo_Close(const Dir_: string; Mo_Id: Int64; out Err_: string): Boolean;
var
  B: TBook;
  mi, i, n: Integer;
  msg: string;
  d: string;
  q, v: Double;
begin
  Result := False;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  mi := Find_Mo(B, Mo_Id);
  if mi < 0 then
    begin
      Err_ := '生产订单不存在';
      exit;
    end;
  if B.Mos[mi].St = MO_CLOSED then
    begin
      Err_ := '订单已经关闭';
      exit;
    end;

  d := Today_S;
  { Whatever is left in WIP belongs to the store again. Returning it at the value
    it carries (not at today's price) is what keeps the issue/receipt closed. }
  for i := 0 to Length(B.Mo_Comps) - 1 do
    if B.Mo_Comps[i].Mo_Id = Mo_Id then
      begin
        q := Qty_On(B, B.Mo_Comps[i].Mat_Id, WH_WIP);
        if q > 0.0001 then
          begin
            v := Avg_On(B, B.Mo_Comps[i].Mat_Id, WH_WIP);
            if not Post_Move(Dir_, B, B.Mo_Comps[i].Mat_Id, WH_WIP, d, B.Mos[mi].No_,
              LK_RETURN, 0, q, v, Err_) then
                exit;
            if not Post_Move(Dir_, B, B.Mo_Comps[i].Mat_Id, WH_RM, d, B.Mos[mi].No_,
              LK_RETURN, q, 0, v, Err_) then
                exit;
          end;
      end;

  if not Run_SQL(Dir_, Format('UPDATE %s SET st = %d WHERE id = %d',
    [C_Mo, MO_CLOSED, Mo_Id]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Result := True;
end;

{ Analysis ------------------------------------------------------------ }

function Mo_Shortage(const B: TBook; Mo_Id: Int64; out Short_Value: Double): Integer;
var
  i, mi: Integer;
  short_q, cost: Double;
begin
  Result := 0;
  Short_Value := 0;
  for i := 0 to Length(B.Mo_Comps) - 1 do
    if B.Mo_Comps[i].Mo_Id = Mo_Id then
      begin
        short_q := B.Mo_Comps[i].Need - B.Mo_Comps[i].Issued;
        if short_q > 0.0001 then
          begin
            if Qty_On(B, B.Mo_Comps[i].Mat_Id, WH_RM) + 0.0001 < short_q then
              begin
                Inc(Result);
                mi := Find_Mat(B, B.Mo_Comps[i].Mat_Id);
                if mi >= 0 then
                    cost := B.Mats[mi].Std_Cost
                else
                    cost := 0;
                Short_Value := Short_Value + short_q * cost;
              end;
          end;
      end;
  Short_Value := R2(Short_Value);
end;

function Mo_Plan_Cost(const B: TBook; Mo_Id: Int64): Double;
var
  mi: Integer;
  mat_c, op_c: Double;
begin
  Result := 0;
  mi := Find_Mo(B, Mo_Id);
  if mi < 0 then
      exit;
  if B.Mos[mi].Bom_Id > 0 then
    begin
      { Unit cost from the frozen BOM, times what the order asks for. The BOM is
        looked up by the id stored on the order, so an order created last month
        is priced with last month's recipe. }
      Bom_Unit_Cost(B, B.Mos[mi].Bom_Id, mat_c, op_c);
      Result := R2((mat_c + op_c) * B.Mos[mi].Qty);
    end;
end;

function Mo_Progress(const B: TBook; Mo_Id: Int64): Double;
var
  mi: Integer;
begin
  Result := 0;
  mi := Find_Mo(B, Mo_Id);
  if mi < 0 then
      exit;
  if B.Mos[mi].Qty > 0 then
      Result := B.Mos[mi].Done / B.Mos[mi].Qty * 100;
end;

{ Exports ------------------------------------------------------------- }

function Export_Stock_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
var
  sl: TStringList;
  i, mi: Integer;
begin
  Result := False;
  Rows_ := 0;
  Err_ := '';
  sl := TStringList.Create;
  try
    sl.Add('物料编码,物料名称,仓库,数量,金额,均价');
    for i := 0 to Length(B.Stocks) - 1 do
      begin
        mi := Find_Mat(B, B.Stocks[i].Mat_Id);
        if mi >= 0 then
            sl.Add(Format('%s,%s,%s,%s,%s,%s',
              [B.Mats[mi].Code, B.Mats[mi].Name_, B.Stocks[i].Wh,
               Qty_S(B.Stocks[i].Qty), Money(B.Stocks[i].Value),
               Money(Avg_On(B, B.Stocks[i].Mat_Id, B.Stocks[i].Wh))]));
        Inc(Rows_);
      end;
    try
      Write_Bom_Text(Path_, sl.Text);
      Result := True;
    except
      on E: Exception do
          Err_ := E.Message;
    end;
  finally
    sl.Free;
  end;
end;

function Export_Mo_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
var
  sl: TStringList;
  i, mi: Integer;
  st: string;
begin
  Result := False;
  Rows_ := 0;
  Err_ := '';
  sl := TStringList.Create;
  try
    sl.Add('生产订单,物料,数量,已入库,状态,材料成本,人工成本,单位成本,交期');
    for i := 0 to Length(B.Mos) - 1 do
      begin
        mi := Find_Mat(B, B.Mos[i].Mat_Id);
        case B.Mos[i].St of
          MO_DRAFT: st := '草稿';
          MO_RELEASED: st := '已下达';
          MO_RUNNING: st := '生产中';
          MO_DONE: st := '已完工';
        else
          st := '已关闭';
        end;
        if mi >= 0 then
            sl.Add(Format('%s,%s,%s,%s,%s,%s,%s,%s,%s',
              [B.Mos[i].No_, B.Mats[mi].Name_, Qty_S(B.Mos[i].Qty),
               Qty_S(B.Mos[i].Done), st, Money(B.Mos[i].Mat_Cost),
               Money(B.Mos[i].Op_Cost),
               Money(R2((B.Mos[i].Mat_Cost + B.Mos[i].Op_Cost) /
                 Max(0.0001, B.Mos[i].Done))), B.Mos[i].Due_Day]));
        Inc(Rows_);
      end;
    try
      Write_Bom_Text(Path_, sl.Text);
      Result := True;
    except
      on E: Exception do
          Err_ := E.Message;
    end;
  finally
    sl.Free;
  end;
end;

function Export_Ledger_Csv(const Path_: string; const B: TBook; out Rows_: Integer; out Err_: string): Boolean;
var
  sl: TStringList;
  i, mi: Integer;
begin
  Result := False;
  Rows_ := 0;
  Err_ := '';
  sl := TStringList.Create;
  try
    sl.Add('日期,单号,类型,物料,仓库,入库,出库,单价,金额');
    for i := 0 to Length(B.Ledgers) - 1 do
      begin
        mi := Find_Mat(B, B.Ledgers[i].Mat_Id);
        if mi >= 0 then
            sl.Add(Format('%s,%s,%s,%s,%s,%s,%s,%s,%s',
              [B.Ledgers[i].Day_, B.Ledgers[i].No_, B.Ledgers[i].Kind_,
               B.Mats[mi].Name_, B.Ledgers[i].Wh, Qty_S(B.Ledgers[i].Qty_In),
               Qty_S(B.Ledgers[i].Qty_Out), Money(B.Ledgers[i].Unit_Cost),
               Money(B.Ledgers[i].Amount)]));
        Inc(Rows_);
      end;
    try
      Write_Bom_Text(Path_, sl.Text);
      Result := True;
    except
      on E: Exception do
          Err_ := E.Message;
    end;
  finally
    sl.Free;
  end;
end;

{ Quality ------------------------------------------------------------- }

function Next_Qc_No(const B: TBook; const Kind_: string): string;
var
  i, v, m: Integer;
  p: string;
begin
  { The kind is part of the prefix, so IQC and FQC keep separate counters and a
    record can be filed by number alone. }
  p := Kind_ + FormatDateTime('yyyymm', Now);
  m := 0;
  for i := 0 to Length(B.Qcs) - 1 do
    if Copy(B.Qcs[i].No_, 1, Length(p)) = p then
      begin
        v := StrToIntDef(Copy(B.Qcs[i].No_, Length(p) + 1, 4), 0);
        if v > m then
            m := v;
      end;
  Result := p + Format('%.4d', [m + 1]);
end;

function Qc_Save(const Dir_: string; const Qc: TQc; out Err_, Msg_: string): Boolean;
var
  B: TBook;
  i: Integer;
  msg: string;
  n: Integer;
  id: Int64;
  ng: Double;
  no: string;
begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  if (Qc.Kind_ <> QK_IN) and (Qc.Kind_ <> QK_IP) and (Qc.Kind_ <> QK_FIN) then
    begin
      Err_ := '检验类别无效，只能是 IQC / IPQC / FQC';
      exit;
    end;
  if Qc.Mat_Id <= 0 then
    begin
      Err_ := '请先选择物料';
      exit;
    end;
  if Qc.Chk <= 0 then
    begin
      Err_ := '检验数量必须大于零';
      exit;
    end;
  if Qc.Ok < 0 then
    begin
      Err_ := '合格数量不能为负';
      exit;
    end;
  { Ng is not taken from the caller: Chk - Ok is the only self-consistent value,
    and a negative result means the inspector typed a pass count above the
    sample size, which must be corrected rather than stored. }
  ng := Qc.Chk - Qc.Ok;
  if ng < -0.0001 then
    begin
      Err_ := Format('合格数 %s 超过检验数 %s', [Qty_S(Qc.Ok), Qty_S(Qc.Chk)]);
      exit;
    end;
  if ng < 0 then
      ng := 0;

  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;

  id := Qc.Id;
  no := Trim(Qc.No_);
  if (id > 0) and (no = '') then
    begin
      for i := 0 to Length(B.Qcs) - 1 do
        if B.Qcs[i].Id = id then
            no := B.Qcs[i].No_;
    end;
  if no = '' then
      no := Next_Qc_No(B, Qc.Kind_);

  if id > 0 then
    begin
      if not Run_SQL(Dir_, Format('UPDATE %s SET qc_no = %s, kind = %s, ref_no = %s, ' +
        'mat_id = %d, mo_id = %d, op_seq = %d, lot = %s, chk_qty = %s, ok_qty = %s, ' +
        'ng_qty = %s, defect = %s, checker = %s, day = %s, memo = %s WHERE id = %d',
        [C_Qc, Q(no), Q(Qc.Kind_), Q(Qc.Ref_No), Qc.Mat_Id, Qc.Mo_Id, Qc.Seq,
         Q(Qc.Lot_), Num4(Qc.Chk), Num4(Qc.Ok), Num4(ng), Q(Qc.Defect),
         Q(Qc.Checker), Q(Qc.Day_), Q(Qc.Memo), id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Msg_ := '已保存检验单 ' + no;
      Result := True;
      exit;
    end;

  id := Next_Id(B, C_Qc);
  if not Run_SQL(Dir_, Format('INSERT INTO %s (id, qc_no, kind, ref_no, mat_id, mo_id, ' +
    'op_seq, lot, chk_qty, ok_qty, ng_qty, defect, checker, day, memo) VALUES ' +
    '(%d, %s, %s, %s, %d, %d, %d, %s, %s, %s, %s, %s, %s, %s, %s)',
    [C_Qc, id, Q(no), Q(Qc.Kind_), Q(Qc.Ref_No), Qc.Mat_Id, Qc.Mo_Id, Qc.Seq,
     Q(Qc.Lot_), Num4(Qc.Chk), Num4(Qc.Ok), Num4(ng), Q(Qc.Defect),
     Q(Qc.Checker), Q(Qc.Day_), Q(Qc.Memo)]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Msg_ := '已新增检验单 ' + no;
  Result := True;
end;

function Qc_Pass_Rate(const B: TBook): Double;
var
  i: Integer;
  chk, ok: Double;
begin
  chk := 0;
  ok := 0;
  for i := 0 to Length(B.Qcs) - 1 do
    begin
      chk := chk + B.Qcs[i].Chk;
      ok := ok + B.Qcs[i].Ok;
    end;
  if chk <= 0 then
      exit(0);
  Result := ok / chk;
end;

{ Subcontracting ------------------------------------------------------ }

function Find_Sub(const B: TBook; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Subs) - 1 do
    if B.Subs[i].Id = Id then
      exit(i);
end;

function Next_Sub_No(const B: TBook): string;
var
  i, v, m: Integer;
  pfx: string;
begin
  pfx := 'SC' + FormatDateTime('yyyymm', Now);
  m := 0;
  for i := 0 to Length(B.Subs) - 1 do
    if Copy(B.Subs[i].No_, 1, Length(pfx)) = pfx then
      begin
        v := StrToIntDef(Copy(B.Subs[i].No_, Length(pfx) + 1, 4), 0);
        if v > m then
            m := v;
      end;
  Result := pfx + Format('%.4d', [m + 1]);
end;

function Sub_Save(const Dir_: string; const S: TSub;
  out Id_: Int64; out No_, Err_, Msg_: string): Boolean;
var
  B: TBook;
  mi, bi, si, i, n: Integer;
  msg: string;
  sid, line_id: Int64;
  scale, need, cost, amt, total: Double;
  d: string;
begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  Id_ := S.Id;
  No_ := S.No_;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  if S.Qty <= 0 then
    begin
      Err_ := '外协数量必须大于 0';
      exit;
    end;
  if Trim(S.Vendor) = '' then
    begin
      Err_ := '请填写外协厂商';
      exit;
    end;
  mi := Find_Mat(B, S.Mat_Id);
  if mi < 0 then
    begin
      Err_ := '请选择要外协加工的物料';
      exit;
    end;
  bi := Bom_Of(B, S.Mat_Id);
  if bi < 0 then
    begin
      Err_ := '物料 ' + B.Mats[mi].Name_ + ' 没有启用的 BOM，无法确定外协用料';
      exit;
    end;
  if B.Boms[bi].Qty <= 0 then
    begin
      Err_ := '物料 ' + B.Mats[mi].Name_ + ' 的 BOM 基准产量无效';
      exit;
    end;

  d := S.Day_;
  if Trim(d) = '' then
      d := Today_S;

  { Components are frozen and priced at what is on the shelf today, exactly the
    way an internal order prices them, so the two ways of making the same part
    can be compared. }
  scale := S.Qty / B.Boms[bi].Qty;
  total := 0;
  for i := 0 to Length(B.Bom_Lines) - 1 do
    if B.Bom_Lines[i].Bom_Id = B.Boms[bi].Id then
      begin
        need := R2(B.Bom_Lines[i].Qty * (1 + B.Bom_Lines[i].Loss / 100) * scale);
        cost := Avg_On(B, B.Bom_Lines[i].Mat_Id, WH_RM);
        { A component nobody has bought yet has no average; the standard cost is
          then the only price the book knows for it. }
        if cost <= 0 then
            cost := Mat_Cost(B, B.Bom_Lines[i].Mat_Id);
        total := total + R2(need * cost);
      end;
  if total <= 0 then
    begin
      Err_ := '物料 ' + B.Mats[mi].Name_ + ' 的 BOM 没有可用明细，无法建立外协单';
      exit;
    end;

  if S.Id <> 0 then
    begin
      si := Find_Sub(B, S.Id);
      if si < 0 then
        begin
          Err_ := '外协单不存在';
          exit;
        end;
      if B.Subs[si].St <> SC_DRAFT then
        begin
          Err_ := '只有草稿状态的外协单可以修改';
          exit;
        end;
      No_ := B.Subs[si].No_;
      if not Run_SQL(Dir_, Format('DELETE FROM %s WHERE sub_id = %d',
        [C_SubLine, S.Id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      if not Run_SQL(Dir_, Format('UPDATE %s SET vendor = %s, mat_id = %d, qty = %s, ' +
        'fee = %s, comp_cost = %s, day = %s, due_day = %s, memo = %s WHERE id = %d',
        [C_Sub, Q(S.Vendor), S.Mat_Id, Num4(S.Qty), Num4(S.Fee), Num4(R2(total)),
         Q(d), Q(S.Due_Day), Q(S.Memo), S.Id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
    end
  else
    begin
      No_ := Next_Sub_No(B);
      Id_ := Next_Id(B, C_Sub);
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, sub_no, vendor, mat_id, qty, ' +
        'fee, comp_cost, sent_qty, recv_qty, st, day, due_day, memo) ' +
        'VALUES (%d, %s, %s, %d, %s, %s, %s, 0, 0, %d, %s, %s, %s)',
        [C_Sub, Id_, Q(No_), Q(S.Vendor), S.Mat_Id, Num4(S.Qty), Num4(S.Fee),
         Num4(R2(total)), SC_DRAFT, Q(d), Q(S.Due_Day), Q(S.Memo)]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
    end;

  sid := Id_;
  line_id := Next_Id(B, C_SubLine);
  for i := 0 to Length(B.Bom_Lines) - 1 do
    if B.Bom_Lines[i].Bom_Id = B.Boms[bi].Id then
      begin
        need := R2(B.Bom_Lines[i].Qty * (1 + B.Bom_Lines[i].Loss / 100) * scale);
        cost := Avg_On(B, B.Bom_Lines[i].Mat_Id, WH_RM);
        if cost <= 0 then
            cost := Mat_Cost(B, B.Bom_Lines[i].Mat_Id);
        amt := R2(need * cost);
        if not Run_SQL(Dir_, Format('INSERT INTO %s (id, sub_id, mat_id, qty, ' +
          'unit_cost, amount) VALUES (%d, %d, %d, %s, %s, %s)',
          [C_SubLine, line_id, sid, B.Bom_Lines[i].Mat_Id, Num4(need), Num4(cost),
           Num4(amt)]), msg, n) then
          begin
            Err_ := msg;
            exit;
          end;
        Inc(line_id);
      end;

  Msg_ := '外协单 ' + No_ + ' 已保存，用料成本 ' + Money(R2(total));
  Result := True;
end;

function Sub_Send(const Dir_: string; Sub_Id: Int64; out Value_: Double;
  out Err_: string): Boolean;
var
  B: TBook;
  si, i, mi, n: Integer;
  msg: string;
  d: string;
  take, cost, total: Double;
begin
  Result := False;
  Value_ := 0;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  si := Find_Sub(B, Sub_Id);
  if si < 0 then
    begin
      Err_ := '外协单不存在';
      exit;
    end;
  if B.Subs[si].St <> SC_DRAFT then
    begin
      Err_ := '只有草稿外协单可以发料';
      exit;
    end;

  { Every line is checked first: a shortage found halfway through would leave
    half the components at the vendor and no document that says why. }
  total := 0;
  for i := 0 to Length(B.Sub_Lines) - 1 do
    if B.Sub_Lines[i].Sub_Id = Sub_Id then
      begin
        if Qty_On(B, B.Sub_Lines[i].Mat_Id, WH_RM) + 0.0001 < B.Sub_Lines[i].Qty then
          begin
            mi := Find_Mat(B, B.Sub_Lines[i].Mat_Id);
            if mi >= 0 then
                Err_ := '原料不足：' + B.Mats[mi].Name_ + ' 需 ' +
                  Qty_S(B.Sub_Lines[i].Qty) + '，仓库只有 ' +
                  Qty_S(Qty_On(B, B.Sub_Lines[i].Mat_Id, WH_RM))
            else
                Err_ := '原料不足';
            exit;
          end;
        total := total + B.Sub_Lines[i].Amount;
      end;
  if total <= 0 then
    begin
      Err_ := '该外协单没有用料明细';
      exit;
    end;

  d := Today_S;
  for i := 0 to Length(B.Sub_Lines) - 1 do
    if B.Sub_Lines[i].Sub_Id = Sub_Id then
      begin
        take := B.Sub_Lines[i].Qty;
        cost := B.Sub_Lines[i].Unit_Cost;
        if not Post_Move(Dir_, B, B.Sub_Lines[i].Mat_Id, WH_RM, d, B.Subs[si].No_,
          LK_ISSUE, 0, take, cost, Err_) then
            exit;
        if not Post_Move(Dir_, B, B.Sub_Lines[i].Mat_Id, WH_SUB, d, B.Subs[si].No_,
          LK_ISSUE, take, 0, cost, Err_) then
            exit;
      end;

  if not Run_SQL(Dir_, Format('UPDATE %s SET sent_qty = qty, st = %d WHERE id = %d',
    [C_Sub, SC_SENT, Sub_Id]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Value_ := R2(total);
  Result := True;
end;

function Sub_Recv(const Dir_: string; Sub_Id: Int64; Qty: Double;
  out Unit_Cost, Value_: Double; out Err_: string): Boolean;
var
  B: TBook;
  si, i, n, st_new: Integer;
  msg, d: string;
  left, ratio, take, mat_amt, fee_share, u_cost: Double;
begin
  Result := False;
  Unit_Cost := 0;
  Value_ := 0;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  si := Find_Sub(B, Sub_Id);
  if si < 0 then
    begin
      Err_ := '外协单不存在';
      exit;
    end;
  if B.Subs[si].St <> SC_SENT then
    begin
      Err_ := '只有已发料的外协单可以收回';
      exit;
    end;
  if B.Subs[si].Qty <= 0 then
    begin
      Err_ := '外协单数量无效';
      exit;
    end;
  if Qty <= 0 then
    begin
      Err_ := '收回数量必须大于 0';
      exit;
    end;
  left := R2(B.Subs[si].Qty - B.Subs[si].Recv_Qty);
  if left <= 0 then
    begin
      Err_ := '该外协单已经全部收回';
      exit;
    end;
  if Qty - left > 0.0001 then
    begin
      Err_ := '收回数量超过未收回数量 ' + Qty_S(left);
      exit;
    end;

  { Everything is proportional to the share of the batch coming back, so three
    partial receipts cost exactly what one full receipt would have cost. }
  ratio := Qty / B.Subs[si].Qty;
  mat_amt := 0;
  for i := 0 to Length(B.Sub_Lines) - 1 do
    if B.Sub_Lines[i].Sub_Id = Sub_Id then
        mat_amt := mat_amt + R2(R2(B.Sub_Lines[i].Qty * ratio) * B.Sub_Lines[i].Unit_Cost);
  fee_share := R2(B.Subs[si].Fee * ratio);
  u_cost := R2((mat_amt + fee_share) / Qty);

  d := Today_S;
  for i := 0 to Length(B.Sub_Lines) - 1 do
    if B.Sub_Lines[i].Sub_Id = Sub_Id then
      begin
        take := R2(B.Sub_Lines[i].Qty * ratio);
        if take > 0 then
          if not Post_Move(Dir_, B, B.Sub_Lines[i].Mat_Id, WH_SUB, d, B.Subs[si].No_,
            LK_RECEIPT, 0, take, B.Sub_Lines[i].Unit_Cost, Err_) then
              exit;
      end;

  if not Post_Move(Dir_, B, B.Subs[si].Mat_Id, WH_FG, d, B.Subs[si].No_,
    LK_RECEIPT, Qty, 0, u_cost, Err_) then
      exit;

  st_new := SC_SENT;
  if B.Subs[si].Recv_Qty + Qty >= B.Subs[si].Qty - 0.0001 then
      st_new := SC_DONE;
  if not Run_SQL(Dir_, Format('UPDATE %s SET recv_qty = %s, st = %d WHERE id = %d',
    [C_Sub, Num4(R2(B.Subs[si].Recv_Qty + Qty)), st_new, Sub_Id]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;

  Unit_Cost := u_cost;
  Value_ := R2(Qty * u_cost);
  Result := True;
end;

function Sub_Close(const Dir_: string; Sub_Id: Int64;
  out Ret_Value: Double; out Err_: string): Boolean;
var
  B: TBook;
  si, i, n: Integer;
  msg, d: string;
  back_ratio, take, ret_v: Double;
  st_new: Integer;
begin
  Result := False;
  Ret_Value := 0;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  si := Find_Sub(B, Sub_Id);
  if si < 0 then
    begin
      Err_ := '外协单不存在';
      exit;
    end;
  if B.Subs[si].St = SC_CLOSED then
    begin
      Err_ := '该外协单已经关单';
      exit;
    end;
  if B.Subs[si].Qty <= 0 then
    begin
      Err_ := '外协单数量无效';
      exit;
    end;

  { A draft never sent anything, so closing it is just a state change. }
  if B.Subs[si].St = SC_DRAFT then
    begin
      if not Run_SQL(Dir_, Format('UPDATE %s SET st = %d WHERE id = %d',
        [C_Sub, SC_CLOSED, Sub_Id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Result := True;
      exit;
    end;

  { Everything that did not come back consumed no material. Its share of the
    components is still at the vendor and has to be walked back into RM at the
    frozen cost, otherwise those sheets and screws would vanish from the balance
    the moment the order is closed. }
  ret_v := 0;
  if B.Subs[si].Recv_Qty + 0.0001 < B.Subs[si].Qty then
    begin
      back_ratio := (B.Subs[si].Qty - B.Subs[si].Recv_Qty) / B.Subs[si].Qty;
      d := Today_S;
      for i := 0 to Length(B.Sub_Lines) - 1 do
        if B.Sub_Lines[i].Sub_Id = Sub_Id then
          begin
            take := R2(B.Sub_Lines[i].Qty * back_ratio);
            if take > 0 then
              begin
                if not Post_Move(Dir_, B, B.Sub_Lines[i].Mat_Id, WH_SUB, d,
                  B.Subs[si].No_, LK_RETURN, 0, take, B.Sub_Lines[i].Unit_Cost,
                  Err_) then
                    exit;
                if not Post_Move(Dir_, B, B.Sub_Lines[i].Mat_Id, WH_RM, d,
                  B.Subs[si].No_, LK_RETURN, take, 0, B.Sub_Lines[i].Unit_Cost,
                  Err_) then
                    exit;
                ret_v := ret_v + R2(take * B.Sub_Lines[i].Unit_Cost);
              end;
          end;
    end;

  { sent_qty now means "really consumed"; keeping the issued figure would show
    material at a vendor for a closed order. }
  st_new := SC_CLOSED;
  if not Run_SQL(Dir_, Format('UPDATE %s SET sent_qty = recv_qty, st = %d WHERE id = %d',
    [C_Sub, st_new, Sub_Id]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Ret_Value := R2(ret_v);
  Result := True;
end;

function Sub_Wip_Of(const B: TBook; Mat_Id: Int64): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Subs) - 1 do
    if (B.Subs[i].Mat_Id = Mat_Id) and (B.Subs[i].St = SC_SENT) then
        Result := Result + Max(0, B.Subs[i].Qty - B.Subs[i].Recv_Qty);
end;

function Sub_Value_At_Vendor(const B: TBook): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Stocks) - 1 do
    if B.Stocks[i].Wh = WH_SUB then
        Result := Result + B.Stocks[i].Value;
  Result := R2(Result);
end;
function Find_Cop(const B: TBook; Id: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(B.Cops) - 1 do
    if B.Cops[i].Id = Id then
        exit(i);
end;

function Cop_Left(const B: TBook; Mo_Id: Int64): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Cops) - 1 do
    if B.Cops[i].Mo_Id = Mo_Id then
        Result := Result + Max(0, B.Cops[i].Qty - B.Cops[i].Recv);
  Result := R2(Result);
end;

function Cop_Credit(const B: TBook; Mo_Id: Int64): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Cops) - 1 do
    if B.Cops[i].Mo_Id = Mo_Id then
        Result := Result + B.Cops[i].Recv * B.Cops[i].Unit_Cost;
  Result := R2(Result);
end;

{ Quantity of a co-product that open orders still promise, which is supply the
  planner has to count for the same reason it counts what sits at a vendor. }
function Cop_Wip_Of(const B: TBook; Mat_Id: Int64): Double;
var
  i, mi: Integer;
begin
  Result := 0;
  for i := 0 to Length(B.Cops) - 1 do
    if B.Cops[i].Mat_Id = Mat_Id then
      begin
        mi := Find_Mo(B, B.Cops[i].Mo_Id);
        if (mi >= 0) and ((B.Mos[mi].St = MO_RELEASED) or (B.Mos[mi].St = MO_RUNNING)) then
            Result := Result + Max(0, B.Cops[i].Qty - B.Cops[i].Recv);
      end;
  Result := R2(Result);
end;

function Cop_Save(const Dir_: string; Mo_Id, Mat_Id: Int64; Qty: Double;
  const Memo_: string; out Id_, Err_: string): Boolean;
var
  B: TBook;
  i, ci, mi, n: Integer;
  msg: string;
  id: Int64;
  cost: Double;
begin
  Result := False;
  Id_ := '';
  Err_ := '';
  if Qty <= 0 then
    begin
      Err_ := '副产物数量必须大于 0';
      exit;
    end;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  mi := Find_Mo(B, Mo_Id);
  if mi < 0 then
    begin
      Err_ := '生产订单不存在';
      exit;
    end;
  { A closed order cannot take a new co-product: its pool has already been
    distributed to the receipts and a late credit could only distort them. }
  if (B.Mos[mi].St < MO_RELEASED) or (B.Mos[mi].St = MO_CLOSED) then
    begin
      Err_ := '只有已下达、生产中或已完工的订单可以登记副产物';
      exit;
    end;
  if Mat_Id = B.Mos[mi].Mat_Id then
    begin
      Err_ := '副产物不能是订单本身的产品';
      exit;
    end;
  if Find_Mat(B, Mat_Id) < 0 then
    begin
      Err_ := '副产物物料不存在';
      exit;
    end;

  cost := R2(Mat_Cost(B, Mat_Id));

  ci := -1;
  for i := 0 to Length(B.Cops) - 1 do
    if (B.Cops[i].Mo_Id = Mo_Id) and (B.Cops[i].Mat_Id = Mat_Id) then
        ci := i;

  if ci >= 0 then
    begin
      if B.Cops[ci].Recv > Qty + 0.0001 then
        begin
          Err_ := Format('已经入库 %s，产出量不能再改小', [Qty_S(B.Cops[ci].Recv)]);
          exit;
        end;
      if not Run_SQL(Dir_, Format('UPDATE %s SET qty = %s, unit_cost = %s, memo = %s WHERE id = %d',
        [C_Cop, Num4(Qty), Num4(cost), Q(Memo_), B.Cops[ci].Id]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Id_ := IntToStr(B.Cops[ci].Id);
    end
  else
    begin
      id := Next_Id(B, C_Cop);
      if not Run_SQL(Dir_, Format('INSERT INTO %s (id, mo_id, mat_id, qty, recv, unit_cost, memo) ' +
        'VALUES (%d, %d, %d, %s, 0, %s, %s)',
        [C_Cop, id, Mo_Id, Mat_Id, Num4(Qty), Num4(cost), Q(Memo_)]), msg, n) then
        begin
          Err_ := msg;
          exit;
        end;
      Id_ := IntToStr(id);
    end;
  Result := True;
end;

function Cop_Del(const Dir_: string; Cop_Id: Int64; out Err_: string): Boolean;
var
  B: TBook;
  i, n: Integer;
  msg: string;
begin
  Result := False;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  i := Find_Cop(B, Cop_Id);
  if i < 0 then
    begin
      Err_ := '副产物记录不存在';
      exit;
    end;
  if B.Cops[i].Recv > 0.0001 then
    begin
      Err_ := Format('已经入库 %s，只能保留这条记录', [Qty_S(B.Cops[i].Recv)]);
      exit;
    end;
  if not Run_SQL(Dir_, Format('DELETE FROM %s WHERE id = %d', [C_Cop, Cop_Id]), msg, n) then
    begin
      Err_ := msg;
      exit;
    end;
  Result := True;
end;

function Cop_Recv(const Dir_: string; Mo_Id: Int64; out Qty_, Value_: Double;
  out Err_: string): Boolean;
var
  B: TBook;
  i, mi, n: Integer;
  msg, d, no: string;
  q, v: Double;
begin
  Result := False;
  Qty_ := 0;
  Value_ := 0;
  Err_ := '';
  if not Load_Book(Dir_, B, Err_) then
      exit;
  mi := Find_Mo(B, Mo_Id);
  if mi < 0 then
    begin
      Err_ := '生产订单不存在';
      exit;
    end;
  if (B.Mos[mi].St <> MO_RELEASED) and (B.Mos[mi].St <> MO_RUNNING) then
    begin
      Err_ := '只有已下达或生产中的订单可以登记副产物入库';
      exit;
    end;
  if Cop_Left(B, Mo_Id) <= 0.0001 then
    begin
      { Nothing to receive is not a failure: the caller asked for "everything
        outstanding" and zero is the honest answer. }
      Result := True;
      exit;
    end;

  d := Today_S;
  no := Next_Doc_No(B, 'CP', 2);
  for i := 0 to Length(B.Cops) - 1 do
    if B.Cops[i].Mo_Id = Mo_Id then
      begin
        q := R2(B.Cops[i].Qty - B.Cops[i].Recv);
        if q > 0.0001 then
          begin
            v := R2(q * B.Cops[i].Unit_Cost);
            if not Post_Move(Dir_, B, B.Cops[i].Mat_Id, WH_FG, d, no, LK_RECEIPT,
              q, 0, B.Cops[i].Unit_Cost, Err_) then
                exit;
            if not Run_SQL(Dir_, Format('UPDATE %s SET recv = qty WHERE id = %d',
              [C_Cop, B.Cops[i].Id]), msg, n) then
              begin
                Err_ := msg;
                exit;
              end;
            Qty_ := Qty_ + q;
            Value_ := Value_ + v;
          end;
      end;
  Qty_ := R2(Qty_);
  Value_ := R2(Value_);

  { Receiving the by-product can be the last thing a batch was waiting for: the
    whole main quantity is already in the store and nothing is outstanding. }
  if not Load_Book(Dir_, B, Err_) then
      exit;
  mi := Find_Mo(B, Mo_Id);
  if (mi >= 0) and (B.Mos[mi].St = MO_RUNNING) and
    (B.Mos[mi].Done >= B.Mos[mi].Qty - 0.0001) and (Cop_Left(B, Mo_Id) <= 0.0001) then
    if not Run_SQL(Dir_, Format('UPDATE %s SET st = %d WHERE id = %d',
      [C_Mo, MO_DONE, Mo_Id]), msg, n) then
      begin
        Err_ := msg;
        exit;
      end;
  Result := True;
end;

{ Self test ----------------------------------------------------------- }

function Mrp_Self_Test(const Dir_, LogFile: string): Integer;
var
  sl: TStringList;
  fails: Integer;
  B: TBook;
  err, msg: string;
  m: TMat;
  w: TWc;
  lines_: TBomLineArray;
  ops_: TOpArray;
  bom_h: TBom;
  route_h: TRoute;
  mo_id, bom_a, bom_b, route_a, route_b: Int64;
  no: string;
  mat_a, mat_b, mat_c, mat_d, wc1, wc2: Int64;
  v: Double;
  sub_o: TSub;
  sub_id: Int64;
  sub_no: string;
  sc_unit, sc_val, c0, d0: Double;
  dup_found: Boolean;
  i, gap, n: Integer;
  unit_c: Double;
  qc: TQc;
  cop_mo: Int64;
  cop_unit, cop_q, cop_v, fg_c0: Double;
  cop_id: string;

  procedure Chk(Ok_: Boolean; const Name_, Detail_: string);
  begin
    if Ok_ then
        sl.Add('PASS  ' + Name_ + '  ' + Detail_)
    else
      begin
        Inc(fails);
        sl.Add('FAIL  ' + Name_ + '  ' + Detail_);
      end;
  end;

  function Id_Of(const Code_: string): Int64;
  var
    k: Integer;
  begin
    Result := 0;
    for k := 0 to Length(B.Mats) - 1 do
      if B.Mats[k].Code = Code_ then
          Result := B.Mats[k].Id;
  end;

begin
  Result := 0;
  fails := 0;
  sl := TStringList.Create;
  try
    sl.Add('demo 1287 production - core self test');
    sl.Add('dir: ' + Dir_);
    sl.Add('');

    Book_Session_Close;
    if DirectoryExists(Dir_) then
        Delete_Tree(Dir_);
    ForceDirectories(Dir_);
    Chk(Ensure_Schema(Dir_, err), 'schema created', err);

    { Raw materials are bought, so their cost is a stored number. }
    m.Id := 0; m.Code := 'C'; m.Name_ := '钢板'; m.Spec := '1mm';
    m.Unit_ := '张'; m.Kind_ := MK_RM; m.Src := MS_BUY; m.Std_Cost := 10;
    m.Low_Qty := 20; m.Enabled := 1; m.Memo := '';
    Chk(Save_Mat(Dir_, m, err, msg), 'material C', err + msg);
    m.Code := 'D'; m.Name_ := '螺丝'; m.Unit_ := '个'; m.Std_Cost := 5; m.Low_Qty := 100;
    Chk(Save_Mat(Dir_, m, err, msg), 'material D', err + msg);

    { The semi-finished part is made, so its cost has to come from its own BOM. }
    m.Id := 0; m.Code := 'B'; m.Name_ := '支架'; m.Spec := ''; m.Unit_ := '件';
    m.Kind_ := MK_SF; m.Src := MS_MAKE; m.Std_Cost := 0; m.Low_Qty := 0;
    Chk(Save_Mat(Dir_, m, err, msg), 'material B', err + msg);
    m.Code := 'A'; m.Name_ := '机箱'; m.Spec := '标准'; m.Unit_ := '台';
    m.Kind_ := MK_FG; m.Src := MS_MAKE; m.Std_Cost := 0; m.Low_Qty := 0;
    Chk(Save_Mat(Dir_, m, err, msg), 'material A', err + msg);

    w.Id := 0; w.Code := 'WC1'; w.Name_ := '装配线'; w.Dept := '一车间';
    w.Cap_Day := 50; w.Rate := 60; w.Enabled := 1;
    Chk(Save_Wc(Dir_, w, err, msg), 'work center WC1', err + msg);
    w.Code := 'WC2'; w.Name_ := '机加中心'; w.Dept := '二车间'; w.Cap_Day := 80; w.Rate := 120;
    Chk(Save_Wc(Dir_, w, err, msg), 'work center WC2', err + msg);

    if not Load_Book(Dir_, B, err) then
      begin
        Chk(False, 'reload master data', err);
        sl.Add('');
        sl.Add(Format('RESULT  %d failure(s)', [fails]));
        Write_Bom_Text(LogFile, sl.Text);
        Result := fails;
        exit;
      end;
    mat_a := Id_Of('A');
    mat_b := Id_Of('B');
    mat_c := Id_Of('C');
    mat_d := Id_Of('D');
    wc1 := 0;
    wc2 := 0;
    for i := 0 to Length(B.Wcs) - 1 do
      if B.Wcs[i].Code = 'WC1' then
          wc1 := B.Wcs[i].Id
      else if B.Wcs[i].Code = 'WC2' then
          wc2 := B.Wcs[i].Id;
    Chk((mat_a > 0) and (mat_b > 0) and (wc1 > 0) and (wc2 > 0), 'ids resolved',
      IntToStr(mat_a) + '/' + IntToStr(mat_b));

    { B = 2 x C + 1 x D, machined 10 min at 120/h -> 20 yuan }
    SetLength(lines_, 2);
    lines_[0].Id := 0; lines_[0].Mat_Id := mat_c; lines_[0].Qty := 2;
    lines_[0].Loss := 0; lines_[0].Op_Seq := 10;
    lines_[1].Id := 0; lines_[1].Mat_Id := mat_d; lines_[1].Qty := 1;
    lines_[1].Loss := 0; lines_[1].Op_Seq := 10;
    bom_h.Id := 0; bom_h.Mat_Id := mat_b; bom_h.Ver := 1; bom_h.Qty := 1;
    bom_h.Enabled := 1; bom_h.Memo := '';
    Chk(Save_Bom(Dir_, bom_h, lines_, bom_b, err), 'BOM for B', err);

    SetLength(ops_, 1);
    ops_[0].Id := 0; ops_[0].Seq := 10; ops_[0].Name_ := '机加工';
    ops_[0].Wc_Id := wc2; ops_[0].Setup_Min := 0; ops_[0].Run_Min := 10; ops_[0].People := 1;
    route_h.Id := 0; route_h.Mat_Id := mat_b; route_h.Ver := 1; route_h.Enabled := 1;
    Chk(Save_Route(Dir_, route_h, ops_, route_b, err), 'routing for B', err);

    { A = 1 x B + 2 x D, assembled 20 min at 60/h with 30 min setup -> 50 yuan }
    SetLength(lines_, 2);
    lines_[0].Id := 0; lines_[0].Mat_Id := mat_b; lines_[0].Qty := 1;
    lines_[0].Loss := 0; lines_[0].Op_Seq := 10;
    lines_[1].Id := 0; lines_[1].Mat_Id := mat_d; lines_[1].Qty := 2;
    lines_[1].Loss := 0; lines_[1].Op_Seq := 20;
    bom_h.Id := 0; bom_h.Mat_Id := mat_a; bom_h.Ver := 1; bom_h.Qty := 1;
    bom_h.Enabled := 1; bom_h.Memo := '';
    Chk(Save_Bom(Dir_, bom_h, lines_, bom_a, err), 'BOM for A', err);

    SetLength(ops_, 2);
    ops_[0].Id := 0; ops_[0].Seq := 10; ops_[0].Name_ := '组装';
    ops_[0].Wc_Id := wc1; ops_[0].Setup_Min := 30; ops_[0].Run_Min := 20; ops_[0].People := 2;
    ops_[1].Id := 0; ops_[1].Seq := 20; ops_[1].Name_ := '锁螺丝';
    ops_[1].Wc_Id := wc1; ops_[1].Setup_Min := 0; ops_[1].Run_Min := 5; ops_[1].People := 1;
    route_h.Id := 0; route_h.Mat_Id := mat_a; route_h.Ver := 1; route_h.Enabled := 1;
    Chk(Save_Route(Dir_, route_h, ops_, route_a, err), 'routing for A', err);

    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload recipes', err);

    { B: 2*10 + 1*5 + 10/60*120 = 20 + 5 + 20 = 45 }
    Chk(ABS(Mat_Cost(B, mat_b) - 45) < 0.01, 'B costs 45', Money(Mat_Cost(B, mat_b)));
    { A: 1*45 + 2*5 + (30/1 + 20)/60*60 + (0 + 5)/60*60 = 45 + 10 + 50 + 5 = 110 }
    Chk(ABS(Mat_Cost(B, mat_a) - 110) < 0.01, 'A costs 110', Money(Mat_Cost(B, mat_a)));

    Chk(Roll_Std_Cost(Dir_, gap, err), 'roll standard cost', err + ' changed=' + IntToStr(gap));
    if Load_Book(Dir_, B, err) then
        Chk(ABS(B.Mats[Find_Mat(B, mat_a)].Std_Cost - 110) < 0.01,
          'roll wrote A back to the master', Money(B.Mats[Find_Mat(B, mat_a)].Std_Cost));

    { Stock in: 100 sheets at 10 and 100 screws at 5, through the adjustment path
      that the store desk uses. }
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload before stock', err);
    Chk(Post_Move(Dir_, B, mat_c, WH_RM, Today_S, 'OPEN', LK_ADJ, 100, 0, 10, err),
      'stock in C', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after C', err);
    Chk(Post_Move(Dir_, B, mat_d, WH_RM, Today_S, 'OPEN', LK_ADJ, 100, 0, 5, err),
      'stock in D', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after D', err);
    Chk(Post_Move(Dir_, B, mat_b, WH_RM, Today_S, 'OPEN', LK_ADJ, 10, 0, 45, err),
      'stock in B', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after B', err);
    Chk(ABS(Qty_On(B, mat_c, WH_RM) - 100) < 0.001, '100 sheets on the shelf',
      Qty_S(Qty_On(B, mat_c, WH_RM)));
    Chk(ABS(Book_Value(B) - (1000 + 500 + 450)) < 0.01, 'book value 1950',
      Money(Book_Value(B)));

    { ---- the make cycle: 10 units of A ---- }
    Chk(Mo_Create(Dir_, mat_a, 10, Today_S, Today_S, 'M', '自检订单', mo_id, no, err),
      'create order', err);
    Chk(mo_id > 0, 'order id', IntToStr(mo_id));
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload order', err);
    Chk(Length(B.Mo_Comps) = 2, 'two components in the snapshot',
      IntToStr(Length(B.Mo_Comps)));
    Chk(Length(B.Mo_Ops) = 2, 'two operations in the snapshot', IntToStr(Length(B.Mo_Ops)));
    for i := 0 to Length(B.Mo_Comps) - 1 do
      if B.Mo_Comps[i].Mat_Id = mat_b then
          Chk(ABS(B.Mo_Comps[i].Need - 10) < 0.001, 'needs 10 brackets',
            Qty_S(B.Mo_Comps[i].Need))
      else if B.Mo_Comps[i].Mat_Id = mat_d then
          Chk(ABS(B.Mo_Comps[i].Need - 20) < 0.001, 'needs 20 screws',
            Qty_S(B.Mo_Comps[i].Need));
    for i := 0 to Length(B.Mo_Ops) - 1 do
      if B.Mo_Ops[i].Seq = 10 then
          Chk(ABS(B.Mo_Ops[i].Plan_Min - (30 + 200)) < 0.01, 'op 10 plans 230 min',
            Qty_S(B.Mo_Ops[i].Plan_Min));

    Chk(Mo_Release(Dir_, mo_id, err), 'release order', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload released', err);
    Chk(B.Mos[Find_Mo(B, mo_id)].St = MO_RELEASED, 'state is released',
      IntToStr(B.Mos[Find_Mo(B, mo_id)].St));

    { A receipt taken before any material was issued and before any time was
      reported would value the goods at zero, which is worse than a refusal:
      the store would look correct and the batch would be free. The guard has
      to stop it and leave FG untouched. }
    Chk(not Mo_Receive(Dir_, mo_id, 1, unit_c, err), 'no receipt without a cost pool', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after refused receipt', err);
    Chk(ABS(Qty_On(B, mat_a, WH_FG)) < 0.001, 'FG untouched by the refused receipt',
      Qty_S(Qty_On(B, mat_a, WH_FG)));

    Chk(Mo_Issue(Dir_, mo_id, v, err), 'issue materials', err);
    Chk(ABS(v - (10 * 45 + 20 * 5)) < 0.01, 'issued value 550', Money(v));
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload issued', err);
    Chk(ABS(Qty_On(B, mat_b, WH_RM)) < 0.001, 'brackets left the store',
      Qty_S(Qty_On(B, mat_b, WH_RM)));
    Chk(ABS(Qty_On(B, mat_b, WH_WIP) - 10) < 0.001, 'brackets in WIP',
      Qty_S(Qty_On(B, mat_b, WH_WIP)));
    Chk(ABS(Qty_On(B, mat_d, WH_RM) - 80) < 0.001, '80 screws left',
      Qty_S(Qty_On(B, mat_d, WH_RM)));
    Chk(B.Mos[Find_Mo(B, mo_id)].St = MO_RUNNING, 'state is running',
      IntToStr(B.Mos[Find_Mo(B, mo_id)].St));

    Chk(Mo_Report(Dir_, mo_id, 10, 10, 0, 210, '张三', err), 'report op 10', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload reported', err);
    Chk(ABS(B.Mos[Find_Mo(B, mo_id)].Op_Cost - 210) < 0.01, 'labour 210 at 60/h',
      Money(B.Mos[Find_Mo(B, mo_id)].Op_Cost));
    Chk(Mo_Report(Dir_, mo_id, 20, 10, 1, 60, '李四', err), 'report op 20', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload reported 2', err);
    Chk(ABS(B.Mos[Find_Mo(B, mo_id)].Op_Cost - 270) < 0.01, 'labour 270 total',
      Money(B.Mos[Find_Mo(B, mo_id)].Op_Cost));
    Chk(ABS(B.Mos[Find_Mo(B, mo_id)].Scrap - 1) < 0.001, 'one unit scrapped',
      Qty_S(B.Mos[Find_Mo(B, mo_id)].Scrap));

    Chk(Mo_Receive(Dir_, mo_id, 10, unit_c, err), 'receive 10', err);
    Chk(ABS(unit_c - 82) < 0.01, 'unit cost 82 = (550+270)/10', Money(unit_c));
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload received', err);
    Chk(ABS(Qty_On(B, mat_a, WH_FG) - 10) < 0.001, '10 finished goods',
      Qty_S(Qty_On(B, mat_a, WH_FG)));
    Chk(ABS(Val_On(B, mat_a, WH_FG) - 820) < 0.01, 'finished goods worth 820',
      Money(Val_On(B, mat_a, WH_FG)));
    Chk(B.Mos[Find_Mo(B, mo_id)].St = MO_DONE, 'state is done',
      IntToStr(B.Mos[Find_Mo(B, mo_id)].St));
    { WIP must be empty: everything issued has been received. }
    v := 0;
    for i := 0 to Length(B.Mo_Comps) - 1 do
      if B.Mo_Comps[i].Mo_Id = mo_id then
          v := v + Val_On(B, B.Mo_Comps[i].Mat_Id, WH_WIP);
    Chk(ABS(v) < 0.02, 'WIP is empty after the receipt', Money(v));

    Chk(Mo_Close(Dir_, mo_id, err), 'close order', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload closed', err);
    Chk(B.Mos[Find_Mo(B, mo_id)].St = MO_CLOSED, 'state is closed',
      IntToStr(B.Mos[Find_Mo(B, mo_id)].St));

    { ---- shortage: an order nobody can start ---- }
    Chk(Mo_Create(Dir_, mat_a, 50, Today_S, Today_S, 'M', '缺料订单', mo_id, no, err),
      'create a big order', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload big order', err);
    gap := Mo_Shortage(B, mo_id, v);
    Chk(gap >= 1, 'shortage detected', IntToStr(gap) + ' line(s)');
    Chk(v > 0, 'shortage has a value', Money(v));

    { ---- partial receipt carries its share of cost ---- }
    Chk(Mo_Release(Dir_, mo_id, err), 'release big order', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload big released', err);
    Chk(Mo_Report(Dir_, mo_id, 10, 5, 0, 100, '张三', err), 'report on big order', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload big reported', err);
    Chk(Mo_Issue(Dir_, mo_id, v, err) or (Pos('不足', err) > 0), 'issue is guarded', err);

    { ---- quality: one incoming inspection that must add up ---- }
    FillChar(qc, SizeOf(qc), 0);
    qc.Kind_ := QK_IN;
    { The lot hangs off the document that brought the material in. The scratch
      book has no purchase module, so the opening balance IS the receipt; linking
      the inspection to it is what makes the lot show up on the trace screen. }
    qc.Ref_No := 'OPEN';
    qc.Mat_Id := mat_c;
    qc.Lot_ := 'L20261208';
    qc.Chk := 100;
    qc.Ok := 98;
    qc.Defect := '划伤';
    qc.Checker := '王五';
    qc.Day_ := Today_S;
    Chk(Qc_Save(Dir_, qc, err, msg), 'save IQC record', err + msg);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after IQC', err);
    Chk(Length(B.Qcs) = 1, 'one inspection on file', IntToStr(Length(B.Qcs)));
    if Length(B.Qcs) = 1 then
      begin
        Chk(ABS(B.Qcs[0].Ng - 2) < 0.0001, 'two pieces failed', Qty_S(B.Qcs[0].Ng));
        Chk(Copy(B.Qcs[0].No_, 1, 3) = QK_IN, 'number carries the kind', B.Qcs[0].No_);
      end;
    Chk(ABS(Qc_Pass_Rate(B) - 0.98) < 0.0001, 'pass rate is 98%',
      Num4(Qc_Pass_Rate(B) * 100));

    { A pass count above the sample size is a typo, not a negative scrap. }
    FillChar(qc, SizeOf(qc), 0);
    qc.Kind_ := QK_IN;
    qc.Mat_Id := mat_c;
    qc.Chk := 10;
    qc.Ok := 11;
    Chk(not Qc_Save(Dir_, qc, err, msg), 'pass above sample is refused', err);

    { ---- subcontract: components go out, finished pieces come back ---- }
    { B = 2 x C + 1 x D, so ten brackets need twenty sheets and ten screws. The
      vendor charges 100 for the batch, which must show up inside the unit cost
      of what comes back, not in some separate account nobody reads. }
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload before subcontract', err);
    c0 := Qty_On(B, mat_c, WH_RM);
    d0 := Qty_On(B, mat_d, WH_RM);
    FillChar(sub_o, SizeOf(sub_o), 0);
    sub_o.Vendor := '成都精工';
    sub_o.Mat_Id := mat_b;
    sub_o.Qty := 10;
    sub_o.Fee := 100;
    sub_o.Day_ := Today_S;
    sub_o.Due_Day := Today_S;
    sub_o.Memo := '自检外协';
    Chk(Sub_Save(Dir_, sub_o, sub_id, sub_no, err, msg), 'create subcontract order', err + msg);
    Chk(sub_id > 0, 'subcontract id', IntToStr(sub_id));
    Chk(Copy(sub_no, 1, 2) = 'SC', 'subcontract number prefix', sub_no);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload subcontract', err);
    Chk(Length(B.Subs) = 1, 'one subcontract on file', IntToStr(Length(B.Subs)));
    Chk(Length(B.Sub_Lines) = 2, 'two frozen component lines',
      IntToStr(Length(B.Sub_Lines)));
    Chk(ABS(B.Subs[0].Comp_Cost - 250) < 0.01, 'components worth 250',
      Money(B.Subs[0].Comp_Cost));

    Chk(Sub_Send(Dir_, sub_id, sc_val, err), 'send components to the vendor', err);
    Chk(ABS(sc_val - 250) < 0.01, 'sent value 250', Money(sc_val));
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after send', err);
    Chk(ABS(Qty_On(B, mat_c, WH_RM) - (c0 - 20)) < 0.001, 'twenty sheets left the store',
      Qty_S(Qty_On(B, mat_c, WH_RM)));
    Chk(ABS(Qty_On(B, mat_d, WH_RM) - (d0 - 10)) < 0.001, 'ten screws left the store',
      Qty_S(Qty_On(B, mat_d, WH_RM)));
    Chk(ABS(Sub_Value_At_Vendor(B) - 250) < 0.01, 'material at the vendor is still ours',
      Money(Sub_Value_At_Vendor(B)));
    Chk(B.Subs[Find_Sub(B, sub_id)].St = SC_SENT, 'state is sent',
      IntToStr(B.Subs[Find_Sub(B, sub_id)].St));

    Chk(Sub_Recv(Dir_, sub_id, 10, sc_unit, sc_val, err), 'receive the batch', err);
    Chk(ABS(sc_unit - 35) < 0.01, 'unit cost 35 = (250 + 100) / 10', Money(sc_unit));
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after receipt', err);
    Chk(ABS(Qty_On(B, mat_b, WH_FG) - 10) < 0.001, 'ten brackets in finished goods',
      Qty_S(Qty_On(B, mat_b, WH_FG)));
    Chk(ABS(Val_On(B, mat_b, WH_FG) - 350) < 0.01, 'finished goods worth 350',
      Money(Val_On(B, mat_b, WH_FG)));
    Chk(ABS(Sub_Value_At_Vendor(B)) < 0.01, 'nothing left at the vendor',
      Money(Sub_Value_At_Vendor(B)));
    Chk(B.Subs[Find_Sub(B, sub_id)].St = SC_DONE, 'state is done',
      IntToStr(B.Subs[Find_Sub(B, sub_id)].St));

    { A second receipt of the same batch would double the finished goods. }
    Chk(not Sub_Recv(Dir_, sub_id, 10, sc_unit, sc_val, err),
      'a full batch cannot be received twice', err);
    Chk(Sub_Close(Dir_, sub_id, sc_val, err), 'close the subcontract order', err);
    Chk(ABS(sc_val) < 0.01, 'a full batch leaves nothing to return', Money(sc_val));
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after close', err);
    Chk(B.Subs[Find_Sub(B, sub_id)].St = SC_CLOSED, 'state is closed',
      IntToStr(B.Subs[Find_Sub(B, sub_id)].St));

    { ---- closing early: the unbuilt part comes back as material ---- }
    { A vendor that only delivers six of ten has consumed six tenths of the
      components; the other four tenths must walk back into the store. }
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload before early close', err);
    c0 := Qty_On(B, mat_c, WH_RM);
    d0 := Qty_On(B, mat_d, WH_RM);
    FillChar(sub_o, SizeOf(sub_o), 0);
    sub_o.Vendor := '成都精工';
    sub_o.Mat_Id := mat_b;
    sub_o.Qty := 10;
    sub_o.Fee := 100;
    sub_o.Day_ := Today_S;
    sub_o.Due_Day := Today_S;
    sub_o.Memo := '自检提前关单';
    Chk(Sub_Save(Dir_, sub_o, sub_id, sub_no, err, msg), 'second subcontract order', err + msg);
    Chk(Sub_Send(Dir_, sub_id, sc_val, err), 'send the second batch', err);
    Chk(Sub_Recv(Dir_, sub_id, 6, sc_unit, sc_val, err), 'receive six of ten', err);
    Chk(ABS(sc_unit - 35) < 0.01, 'six pieces still cost 35 each', Money(sc_unit));
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after six', err);
    Chk(ABS(Qty_On(B, mat_c, WH_RM) - (c0 - 20)) < 0.001, 'all sheets went out at send',
      Qty_S(Qty_On(B, mat_c, WH_RM)));
    Chk(ABS(Sub_Value_At_Vendor(B) - 100) < 0.01, 'four tenths left at the vendor',
      Money(Sub_Value_At_Vendor(B)));
    Chk(Sub_Close(Dir_, sub_id, sc_val, err), 'close before the batch is complete', err);
    Chk(ABS(sc_val - 100) < 0.01, 'leftover worth 100 came back', Money(sc_val));
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after early close', err);
    { Sheets: 20 sent, 12 consumed by six pieces, 8 back. Screws: 10 sent, 6 used, 4 back. }
    Chk(ABS(Qty_On(B, mat_c, WH_RM) - (c0 - 12)) < 0.001, 'eight sheets came back',
      Qty_S(Qty_On(B, mat_c, WH_RM)));
    Chk(ABS(Qty_On(B, mat_d, WH_RM) - (d0 - 6)) < 0.001, 'four screws came back',
      Qty_S(Qty_On(B, mat_d, WH_RM)));
    Chk(ABS(Sub_Value_At_Vendor(B)) < 0.01, 'nothing left at the vendor after closing',
      Money(Sub_Value_At_Vendor(B)));
    Chk(ABS(Sub_Wip_Of(B, mat_b)) < 0.001, 'no outsourced work in progress left',
      Qty_S(Sub_Wip_Of(B, mat_b)));

    { ---- ids must be unique, or one UPDATE rewrites two rows ---- }
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload before id check', err);
    dup_found := False;
    for i := 0 to Length(B.Stocks) - 1 do
      for n := i + 1 to Length(B.Stocks) - 1 do
        if B.Stocks[i].Id = B.Stocks[n].Id then
            dup_found := True;
    for i := 0 to Length(B.Ledgers) - 1 do
      for n := i + 1 to Length(B.Ledgers) - 1 do
        if B.Ledgers[i].Id = B.Ledgers[n].Id then
            dup_found := True;
    Chk(not dup_found, 'stock and ledger ids are unique',
      IntToStr(Length(B.Stocks)) + ' stock rows');

    { ---- repair: a duplicated id must be healed from the ledger ---- }
    { The damage the early allocator could do is simulated here: a stock row that
      steals an existing id and a value nobody posted. Repair must notice, throw
      the stock take away and rebuild it from the documents. }
    v := Book_Value(B);
    Trace_Mark('st: before dup insert');
    Chk(Run_SQL(Dir_, Format('INSERT INTO %s (id, mat_id, wh, qty, value) ' +
      'VALUES (%d, %d, %s, 0, 999)', [C_Stock, B.Stocks[0].Id, mat_c, Q('RM')]),
      msg, n), 'inject a duplicate stock id', msg);
    Trace_Mark('st: before repair');
    Chk(Repair_Book(Dir_, n, err), 'repair the damaged book', err);
    Trace_Mark('st: after repair, fixed=' + IntToStr(n));
    Chk(n > 0, 'repair rewrote the ledger', IntToStr(n) + ' row(s)');
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after repair', err);
    Trace_Mark('st: after reload');
    Chk(ABS(Book_Value(B) - v) < 0.01, 'repaired balance equals the documents',
      Money(Book_Value(B)) + ' vs ' + Money(v));
    Trace_Mark('st: after balance check');
    dup_found := False;
    for i := 0 to Length(B.Stocks) - 1 do
      for n := i + 1 to Length(B.Stocks) - 1 do
        if B.Stocks[i].Id = B.Stocks[n].Id then
            dup_found := True;
    Chk(not dup_found, 'no duplicate ids survive the repair',
      IntToStr(Length(B.Stocks)) + ' stock rows');

    { ---- co-products: the same run also yields something else ---- }
    { Two boxes and, out of the same sheets, two pieces of scrap worth 10 each.
      The scrap valuation comes off the order's pool, so the boxes must end up
      costing less than the material and labour that went in. }
    Chk(Mo_Create(Dir_, mat_b, 2, Today_S, Today_S, MS_MAKE, '副产物自检',
      cop_mo, no, err), 'co-product order created', err + no);
    Chk(Mo_Release(Dir_, cop_mo, err), 'release the co-product order', err);
    Chk(Mo_Issue(Dir_, cop_mo, v, err), 'issue for the co-product order', err);
    Chk(Mo_Report(Dir_, cop_mo, 10, 2, 0, 40, '李四', err), 'report both pieces', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload before co-product', err);
    i := Find_Mo(B, cop_mo);
    cop_v := 0;
    if i >= 0 then
        cop_v := R2(B.Mos[i].Mat_Cost + B.Mos[i].Op_Cost);

    Chk(Cop_Save(Dir_, cop_mo, mat_c, 2, '边角料', cop_id, err), 'declare scrap of the run', err);
    Chk(Cop_Save(Dir_, cop_mo, mat_c, 3, '边角料', cop_id, err), 'same material updates the line', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after co-product line', err);
    Chk(Length(B.Cops) = 1, 'one co-product line on file', IntToStr(Length(B.Cops)));
    Chk(ABS(Cop_Left(B, cop_mo) - 3) < 0.001, 'three pieces promised after update',
      Qty_S(Cop_Left(B, cop_mo)));
    Chk(Cop_Save(Dir_, cop_mo, mat_c, 2, '边角料', cop_id, err), 'set the quantity back to two', err);
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload before receipts', err);
    fg_c0 := Qty_On(B, mat_c, WH_FG);

    { The batch cannot be booked into stock whole while the scrap is still
      unaccounted for: that would hand the whole pool to the boxes. }
    Chk(not Mo_Receive(Dir_, cop_mo, 2, cop_unit, err), 'the full receipt waits for the by-product', err);
    Chk(Pos('副产物', err) > 0, 'and says which one is missing', err);

    Chk(Cop_Recv(Dir_, cop_mo, cop_q, cop_unit, err), 'receive the by-product', err);
    Chk(ABS(cop_q - 2) < 0.001, 'two sheets came out', Qty_S(cop_q));
    Chk(ABS(cop_unit - 20) < 0.01, 'the scrap is worth 20', Money(cop_unit));
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after the by-product', err);
    Chk(ABS(Qty_On(B, mat_c, WH_FG) - (fg_c0 + 2)) < 0.001, 'sheets landed in the finished store',
      Qty_S(Qty_On(B, mat_c, WH_FG)));
    Chk(ABS(Cop_Credit(B, cop_mo) - 20) < 0.01, 'twenty credited to the order',
      Money(Cop_Credit(B, cop_mo)));
    Chk(ABS(Cop_Wip_Of(B, mat_c)) < 0.001, 'no co-product promised any more',
      Qty_S(Cop_Wip_Of(B, mat_c)));
    Chk(ABS(Cop_Left(B, cop_mo)) < 0.001, 'nothing left to receive', Qty_S(Cop_Left(B, cop_mo)));

    Chk(Mo_Receive(Dir_, cop_mo, 1, cop_unit, err), 'receive the first box', err);
    Chk(ABS(cop_unit - R2((cop_v - 20) / 2)) < 0.01, 'the first box carries the credit',
      Money(cop_unit) + ' of ' + Money(cop_v));
    Chk(Mo_Receive(Dir_, cop_mo, 1, cop_unit, err), 'the last box goes through now', err);
    Chk(ABS(cop_unit - R2((cop_v - 20) / 2)) < 0.01, 'the last box costs the same', Money(cop_unit));
    if not Load_Book(Dir_, B, err) then
        Chk(False, 'reload after the last box', err);
    i := Find_Mo(B, cop_mo);
    Chk((i >= 0) and (B.Mos[i].St = MO_DONE), 'the order completes on the last box',
      IntToStr(i));
    { Two receipts must add up to the pool minus the credit, to the cent. }
    cop_q := 0;
    for n := 0 to Length(B.Receipts) - 1 do
      if B.Receipts[n].Mo_Id = cop_mo then
          cop_q := cop_q + B.Receipts[n].Mat_Cost + B.Receipts[n].Op_Cost;
    Chk(ABS(cop_q - (cop_v - 20)) < 0.01, 'the receipts add up to the pool minus the scrap',
      Money(cop_q) + ' vs ' + Money(cop_v - 20));

    i := -1;
    for n := 0 to Length(B.Cops) - 1 do
      if B.Cops[n].Mo_Id = cop_mo then
          i := n;
    if i >= 0 then
        Chk(not Cop_Del(Dir_, B.Cops[i].Id, err), 'a received co-product line cannot be deleted', err)
    else
        Chk(False, 'the co-product line is still on file', '');
    sl.Add('');
    sl.Add(Format('RESULT  %d failure(s)', [fails]));
    try
      Write_Bom_Text(LogFile, sl.Text);
    except
    end;
    Result := fails;
  finally
    sl.Free;
  end;
end;

end.

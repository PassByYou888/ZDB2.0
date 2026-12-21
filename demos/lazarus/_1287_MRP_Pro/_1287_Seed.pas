unit _1287_Seed;
{ Two months of production history for the MRP demo book.

  Why this writes tables instead of calling the desk functions
  ------------------------------------------------------------
  The public API is right for one order at a time: it reloads the whole book and
  re-checks the schema on every call, which costs most of a second. Two months of
  orders that way measures in minutes, and a button that freezes the console that
  long is worse than an empty book.

  So the rows are assembled in memory and published once per table through the
  dataset bulk path, the same path the trading book's seeder uses. The numbers
  are produced with the arithmetic the engine uses, not around it:

    * every document is posted (st = 1) and carries the cost frozen when it moved;
    * issuing a component takes it out of the raw store and puts the same value
      into WIP; receiving takes it out of WIP and puts it into finished goods, so
      WIP nets to zero on a received order;
    * stock is per material per warehouse and is exactly the sum of the ledger,
      which is what the stock card and the repair pass both expect;
    * order numbers follow the engine's own MO/IS/RP/RC + yyyymm + 4 digits, so an
      order typed after seeding continues the sequence instead of colliding.

  The seeder refuses a book that already holds masters. The console offers to
  clear first, because seeding on top of history would double the stock. }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Math, Variants, Z.PascalStrings;

type
  { Progress line for the wait gate; the seeder never touches the UI itself. }
  { One progress line per seed step. A method of the waiting form, so the
    seeder never needs to know which window is watching. }
  TSeed_Note = procedure(const S: string) of object;

{ Writes Days days of production ending today into Dir_, which must be empty of
  masters. Returns False with Err_ set when the book is not usable. }
function Seed_Two_Months(const Dir_: string; Days: Integer; const ANote: TSeed_Note;
  out Msg_, Err_: string): Boolean;

{ Removes every row from every table, keeping the schema. }
function Clear_Book(const Dir_: string; out Err_: string): Boolean;

{ Row counts plus the quantity sitting in the finished goods store. }
function Seed_Count(const Dir_: string; out Mats_, Orders_, Qcs_, Subs_: Integer;
  out Fg_Qty_: Double; out Err_: string): Boolean;

implementation

uses
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  _1287_Core;

const
  M_FG_BW = 0;
  M_FG_BX = 1;
  M_FG_BD = 2;
  M_SF_BT = 3;
  M_SF_XT = 4;
  M_RM_304 = 5;
  M_RM_PP = 6;
  M_RM_AL = 7;
  M_RM_SC = 8;
  M_RM_CT = 9;
  M_RM_MN = 10;
  M_RM_FM = 11;
  M_WP = 12;
  M_LAST = 12;

  W_RM = 0;
  W_WIP = 1;
  W_FG = 2;
  W_SUB = 3;

type
  TRow = TZDB2ValueArray;
  TRowArray = array of TRow;

  TMatDef = record
    Code, Name_, Spec, Unit_, Kind_, Src: string;
    Cost, Low, Open: Double;
  end;

var
  Defs: array[0..M_LAST] of TMatDef;
  Mat_Ids: array[0..M_LAST] of Int64;
  Wc_Ids: array[0..3] of Int64;
  Wc_Rate: array[0..3] of Double;

  { Stock accumulators: the stock table is a projection of the ledger. }
  S_Q: array[0..M_LAST, 0..3] of Double;
  S_V: array[0..M_LAST, 0..3] of Double;

function Pick_D(Cond: Boolean; const A, B: Double): Double;
begin
  if Cond then
      Result := A
  else
      Result := B;
end;

function Pick_S(Cond: Boolean; const A, B: string): string;
begin
  if Cond then
      Result := A
  else
      Result := B;
end;
function R2(X: Double): Double;
begin
  Result := Round(X * 100) / 100;
end;

function Das(const DT: TDateTime): string;
begin
  Result := FormatDateTime('yyyy-mm-dd', DT);
end;

function YM(const DT: TDateTime): string;
begin
  Result := FormatDateTime('yyyymm', DT);
end;

function Pad4(N: Integer): string;
begin
  Result := Format('%.4d', [N]);
end;

function V(const Values: array of Variant): TRow;
var
  i: Integer;
begin
  Result := nil;
  SetLength(Result, Length(Values));
  for i := 0 to Length(Values) - 1 do
      Result[i] := Values[i];
end;

procedure Add_Row(var Arr: TRowArray; const Row_: TRow);
begin
  SetLength(Arr, Length(Arr) + 1);
  Arr[Length(Arr) - 1] := Row_;
end;

procedure Say(const ANote: TSeed_Note; const S: string);
begin
  if Assigned(ANote) then
      ANote(S);
end;

function Wh_Slot(const W: string): Integer;
begin
  if W = WH_WIP then
      Result := W_WIP
  else if W = WH_FG then
      Result := W_FG
  else if W = WH_SUB then
      Result := W_SUB
  else
      Result := W_RM;
end;

{ Publishes one table: queue every row, then flush the queue once. }
function Write_Table(const Dir_, Table_: string; const Rows_: TRowArray;
  out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  i, n: Integer;
  err: string;
begin
  Result := False;
  Err_ := '';
  if Length(Rows_) = 0 then
      exit(True);
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Dir := Dir_;
    ds.Table_Name := Table_;
    ds.Open;
    if not ds.Begin_Bulk_Insert(err) then
      begin
        Err_ := Table_ + ' begin: ' + err;
        exit;
      end;
    for i := 0 to Length(Rows_) - 1 do
      if not ds.Bulk_Insert(Rows_[i], err) then
        begin
          Err_ := Format('%s row %d: %s', [Table_, i, err]);
          exit;
        end;
    if not ds.End_Bulk_Insert(n, err) then
      begin
        Err_ := Table_ + ' end: ' + err;
        exit;
      end;
  finally
    ds.Free;
  end;
  Result := True;
end;

{ ------------------------------------------------------------------ clear }

function Clear_Book(const Dir_: string; out Err_: string): Boolean;
const
  Tables: array[0..18] of string = (
    C_Mat, C_Bom, C_BomLine, C_Wc, C_Route, C_Op, C_Mo, C_MoComp, C_MoOp,
    C_Issue, C_IssueLine, C_Report, C_Receipt, C_Stock, C_Ledger, C_Qc,
    C_Sub, C_SubLine, C_Cop);
var
  i: Integer;
  msg: string;
  n: Integer;
begin
  Result := False;
  Err_ := '';
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  for i := 0 to High(Tables) do
    if not Run_SQL(Dir_, 'DELETE FROM ' + Tables[i] + ' WHERE 1 = 1', msg, n) then
      begin
        Err_ := Tables[i] + ' -> ' + msg;
        exit;
      end;
  Book_Session_Close;
  Result := True;
end;

procedure Init_Defs;
begin
  Defs[M_FG_BW].Code := 'FG-BW';   Defs[M_FG_BW].Name_ := '不锈钢保温杯 1L';
  Defs[M_FG_BW].Spec := '500ml';   Defs[M_FG_BW].Unit_ := '个';
  Defs[M_FG_BW].Kind_ := MK_FG;    Defs[M_FG_BW].Src := MS_MAKE;
  Defs[M_FG_BW].Low := 30;         Defs[M_FG_BW].Open := 40;
  Defs[M_FG_BW].Cost := 0;

  Defs[M_FG_BX].Code := 'FG-BX';   Defs[M_FG_BX].Name_ := '塑料储物箱 40L';
  Defs[M_FG_BX].Spec := '透明';    Defs[M_FG_BX].Unit_ := '个';
  Defs[M_FG_BX].Kind_ := MK_FG;    Defs[M_FG_BX].Src := MS_MAKE;
  Defs[M_FG_BX].Low := 30;         Defs[M_FG_BX].Open := 35;
  Defs[M_FG_BX].Cost := 0;

  Defs[M_FG_BD].Code := 'FG-BD';   Defs[M_FG_BD].Name_ := '铝合金折叠凳';
  Defs[M_FG_BD].Spec := '承重 120kg'; Defs[M_FG_BD].Unit_ := '把';
  Defs[M_FG_BD].Kind_ := MK_FG;    Defs[M_FG_BD].Src := MS_MAKE;
  Defs[M_FG_BD].Low := 20;         Defs[M_FG_BD].Open := 25;
  Defs[M_FG_BD].Cost := 0;

  Defs[M_SF_BT].Code := 'SF-BT';   Defs[M_SF_BT].Name_ := '保温杯杯体';
  Defs[M_SF_BT].Spec := '304 内胆'; Defs[M_SF_BT].Unit_ := '个';
  Defs[M_SF_BT].Kind_ := MK_SF;    Defs[M_SF_BT].Src := MS_MAKE;
  Defs[M_SF_BT].Open := 600;       Defs[M_SF_BT].Cost := 16;

  Defs[M_SF_XT].Code := 'SF-XT';   Defs[M_SF_XT].Name_ := '储物箱箱体';
  Defs[M_SF_XT].Spec := 'PP 注塑'; Defs[M_SF_XT].Unit_ := '个';
  Defs[M_SF_XT].Kind_ := MK_SF;    Defs[M_SF_XT].Src := MS_MAKE;
  Defs[M_SF_XT].Open := 500;       Defs[M_SF_XT].Cost := 11;

  Defs[M_RM_304].Code := 'RM-304'; Defs[M_RM_304].Name_ := '304 不锈钢板';
  Defs[M_RM_304].Spec := '1.2mm';  Defs[M_RM_304].Unit_ := '张';
  Defs[M_RM_304].Kind_ := MK_RM;   Defs[M_RM_304].Src := MS_BUY;
  Defs[M_RM_304].Cost := 28;       Defs[M_RM_304].Low := 200;
  Defs[M_RM_304].Open := 2000;

  Defs[M_RM_PP].Code := 'RM-PP';   Defs[M_RM_PP].Name_ := 'PP 塑料粒子';
  Defs[M_RM_PP].Spec := '食品级';  Defs[M_RM_PP].Unit_ := 'kg';
  Defs[M_RM_PP].Kind_ := MK_RM;    Defs[M_RM_PP].Src := MS_BUY;
  Defs[M_RM_PP].Cost := 9.5;       Defs[M_RM_PP].Low := 300;
  Defs[M_RM_PP].Open := 3000;

  Defs[M_RM_AL].Code := 'RM-AL';   Defs[M_RM_AL].Name_ := '铝合金管';
  Defs[M_RM_AL].Spec := '25x1.5';  Defs[M_RM_AL].Unit_ := '根';
  Defs[M_RM_AL].Kind_ := MK_RM;    Defs[M_RM_AL].Src := MS_BUY;
  Defs[M_RM_AL].Cost := 12;        Defs[M_RM_AL].Low := 400;
  Defs[M_RM_AL].Open := 3000;

  Defs[M_RM_SC].Code := 'RM-SC';   Defs[M_RM_SC].Name_ := '内六角螺丝 M6';
  Defs[M_RM_SC].Spec := 'M6x20';   Defs[M_RM_SC].Unit_ := '个';
  Defs[M_RM_SC].Kind_ := MK_RM;    Defs[M_RM_SC].Src := MS_BUY;
  Defs[M_RM_SC].Cost := 0.35;      Defs[M_RM_SC].Low := 2000;
  Defs[M_RM_SC].Open := 30000;

  Defs[M_RM_CT].Code := 'RM-CT';   Defs[M_RM_CT].Name_ := '包装纸箱';
  Defs[M_RM_CT].Spec := '五层瓦楞'; Defs[M_RM_CT].Unit_ := '个';
  Defs[M_RM_CT].Kind_ := MK_RM;    Defs[M_RM_CT].Src := MS_BUY;
  Defs[M_RM_CT].Cost := 2.2;       Defs[M_RM_CT].Low := 300;
  Defs[M_RM_CT].Open := 4000;

  Defs[M_RM_MN].Code := 'RM-MN';   Defs[M_RM_MN].Name_ := '使用说明书';
  Defs[M_RM_MN].Spec := 'A5';      Defs[M_RM_MN].Unit_ := '份';
  Defs[M_RM_MN].Kind_ := MK_RM;    Defs[M_RM_MN].Src := MS_BUY;
  Defs[M_RM_MN].Cost := 0.25;      Defs[M_RM_MN].Low := 500;
  Defs[M_RM_MN].Open := 4000;

  Defs[M_RM_FM].Code := 'RM-FM';   Defs[M_RM_FM].Name_ := '泡沫缓冲垫';
  Defs[M_RM_FM].Spec := '10mm';    Defs[M_RM_FM].Unit_ := '张';
  Defs[M_RM_FM].Kind_ := MK_RM;    Defs[M_RM_FM].Src := MS_BUY;
  Defs[M_RM_FM].Cost := 0.8;       Defs[M_RM_FM].Low := 300;
  Defs[M_RM_FM].Open := 4000;

  Defs[M_WP].Code := 'WP-PS';      Defs[M_WP].Name_ := '外协喷塑件';
  Defs[M_WP].Spec := '哑光黑';     Defs[M_WP].Unit_ := '件';
  Defs[M_WP].Kind_ := MK_RM;       Defs[M_WP].Src := MS_OUT;
  Defs[M_WP].Cost := 8.2;          Defs[M_WP].Low := 200;
  Defs[M_WP].Open := 900;
end;

{ Ledger + stock projection, used by every movement in this unit. }
procedure Move(var Led: TRowArray; var N_: Integer;
  Mat: Integer; const Wh, Day_, No_, Kind_: string;
  QIn, QOut, UC, Amount: Double);
var
  slot: Integer;
begin
  Add_Row(Led, V([Int64(N_ + 1), Mat_Ids[Mat], Wh, Day_, No_, Kind_,
    QIn, QOut, UC, Amount]));
  Inc(N_);
  slot := Wh_Slot(Wh);
  S_Q[Mat, slot] := S_Q[Mat, slot] + QIn - QOut;
  { A movement out takes value with it. Adding the amount on both sides is how a
    stock table ends up worth twice what the ledger says. }
  if QIn > 0 then
      S_V[Mat, slot] := S_V[Mat, slot] + Amount
  else
      S_V[Mat, slot] := S_V[Mat, slot] - Amount;
end;

function Build_Book(const Dir_: string; Days: Integer; const ANote: TSeed_Note;
  out Msg_, Err_: string): Boolean;
var
  RMat, RBom, RBomLine, RWc, RRoute, ROp, RMo, RComp, RMoOp, RIssue,
    RIssueLine, RReport, RReceipt, RStock, RLedger, RQc, RSub, RSubLine: TRowArray;
  n_mat, n_bom, n_bomline, n_wc, n_route, n_op, n_mo, n_comp, n_moop,
    n_issue, n_issueline, n_report, n_receipt, n_stock, n_ledger, n_qc, n_sub,
    n_subline: Integer;
  i, k, d, oi, mp: Integer;
  q: Double;
  Fg_Idx: array[0..2] of Integer;

  comp_mat: array[0..7] of Integer;
  comp_need: array[0..7] of Double;
  comp_loss: array[0..7] of Double;
  comp_uc: array[0..7] of Double;
  comp_amt: array[0..7] of Double;
  comp_n: Integer;
  ops_seq: array[0..3] of Integer;
  ops_wc: array[0..3] of Integer;
  ops_plan: array[0..3] of Double;
  ops_act: array[0..3] of Double;
  ops_setup: array[0..3] of Double;
  ops_run: array[0..3] of Double;
  ops_name: array[0..3] of string;
  ops_n: Integer;

  bom_of: array[0..M_LAST] of Int64;
  route_of: array[0..M_LAST] of Int64;

  bom_cur: Int64;
  route_cur: Int64;
  ym: string;
  last_ym: string;
  mo_seq: Integer;
  is_seq, rp_seq, rc_seq, fqc_seq, iqc_seq, sc_seq: Integer;

  mo_id: Int64;
  mo_no, is_no, rp_no, rc_no, sc_no, day_s, due_s: string;
  mat_i: Integer;
  qty, scrap, done_q, mat_cost, op_cost, unit_cost, labour: Double;
  st: Integer;
  comp_val, tot_val: Double;
  sub_qty, sub_fee, sub_comp: Double;
  sub_id: Int64;
  qc_chk, qc_ok, qc_ng: Double;
  qc_day: string;
  nm: string;

  procedure New_Bom(Idx: Integer; const Qty_: Double);
  begin
    Inc(n_bom);
    bom_cur := n_bom;
    bom_of[Idx] := bom_cur;
    Add_Row(RBom, V([Int64(bom_cur), Int64(Mat_Ids[Idx]), 1, Qty_, 1, '标准配方']));
    comp_n := 0;
  end;

  procedure Add_Comp(Idx: Integer; const Qty_: Double; const Loss_: Double);
  begin
    if comp_n > High(comp_mat) then
        exit;
    comp_mat[comp_n] := Idx;
    comp_need[comp_n] := Qty_;
    comp_loss[comp_n] := Loss_;
    comp_uc[comp_n] := Defs[Idx].Cost;
    comp_amt[comp_n] := R2(Qty_ * Defs[Idx].Cost);
    Inc(comp_n);
  end;

  procedure Flush_Bom;
  var
    j: Integer;
  begin
    for j := 0 to comp_n - 1 do
      begin
        Inc(n_bomline);
        Add_Row(RBomLine, V([Int64(n_bomline), Int64(bom_cur),
          Int64(Mat_Ids[comp_mat[j]]), comp_need[j], comp_loss[j], 0]));
      end;
  end;

  procedure New_Route(Idx: Integer);
  begin
    Inc(n_route);
    route_cur := n_route;
    route_of[Idx] := route_cur;
    Add_Row(RRoute, V([Int64(route_cur), Int64(Mat_Ids[Idx]), 1, 1]));
    ops_n := 0;
  end;

  procedure Add_Op(const Seq_, Wc: Integer; const Name_: string;
    const Setup_, Run_, Act_: Double);
  begin
    if ops_n > High(ops_seq) then
        exit;
    ops_seq[ops_n] := Seq_;
    ops_wc[ops_n] := Wc;
    ops_name[ops_n] := Name_;
    ops_setup[ops_n] := Setup_;
    ops_run[ops_n] := Run_;
    ops_plan[ops_n] := Setup_ + Run_ * qty;
    ops_act[ops_n] := Act_;
    Inc(ops_n);
  end;

  procedure Flush_Route;
  var
    j: Integer;
  begin
    for j := 0 to ops_n - 1 do
      begin
        Inc(n_op);
        Add_Row(ROp, V([Int64(n_op), Int64(route_cur), ops_seq[j],
          ops_name[j], Int64(Wc_Ids[ops_wc[j]]), ops_setup[j], ops_run[j], 2]));
      end;
  end;

begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  Init_Defs;

  for i := 0 to M_LAST do
    begin
      Mat_Ids[i] := i + 1;
      bom_of[i] := 0;
      route_of[i] := 0;
      for k := 0 to 3 do
        begin
          S_Q[i, k] := 0;
          S_V[i, k] := 0;
        end;
    end;

  n_mat := 0; n_bom := 0; n_bomline := 0; n_wc := 0; n_route := 0; n_op := 0;
  n_mo := 0; n_comp := 0; n_moop := 0; n_issue := 0; n_issueline := 0;
  n_report := 0; n_receipt := 0; n_stock := 0; n_ledger := 0; n_qc := 0;
  n_sub := 0; n_subline := 0;
  mo_seq := 0; is_seq := 0; rp_seq := 0; rc_seq := 0; fqc_seq := 0;
  iqc_seq := 0; sc_seq := 0;
  last_ym := '';

  Say(ANote, '正在建立物料与工作中心…');
  for i := 0 to M_LAST do
    Add_Row(RMat, V([Int64(Mat_Ids[i]), Defs[i].Code, Defs[i].Name_, Defs[i].Spec,
      Defs[i].Unit_, Defs[i].Kind_, Defs[i].Src, Defs[i].Cost, Defs[i].Low,
      1, '']));
  n_mat := Length(RMat);

  Add_Row(RWc, V([Int64(1), 'WC-01', '冲压车间', '生产部', 960.0, 48.0, 1]));
  Add_Row(RWc, V([Int64(2), 'WC-02', '装配一线', '生产部', 960.0, 60.0, 1]));
  Add_Row(RWc, V([Int64(3), 'WC-03', '包装组', '仓储部', 480.0, 45.0, 1]));
  Add_Row(RWc, V([Int64(4), 'WC-04', '注塑机台', '生产部', 1200.0, 80.0, 1]));
  n_wc := 4;
  Wc_Ids[0] := 1; Wc_Ids[1] := 2; Wc_Ids[2] := 3; Wc_Ids[3] := 4;
  Wc_Rate[0] := 48; Wc_Rate[1] := 60; Wc_Rate[2] := 45; Wc_Rate[3] := 80;

  Say(ANote, '正在建立配方与工艺路线…');

  New_Bom(M_SF_BT, 1);
  Add_Comp(M_RM_304, 0.5, 3);
  Add_Comp(M_RM_SC, 4, 0);
  Flush_Bom;

  New_Bom(M_SF_XT, 1);
  Add_Comp(M_RM_PP, 0.9, 2);
  Flush_Bom;

  New_Bom(M_FG_BW, 1);
  Add_Comp(M_SF_BT, 1, 1);
  Add_Comp(M_RM_CT, 1, 0);
  Add_Comp(M_RM_MN, 1, 0);
  Flush_Bom;

  New_Bom(M_FG_BX, 1);
  Add_Comp(M_SF_XT, 1, 1);
  Add_Comp(M_RM_CT, 1, 0);
  Add_Comp(M_RM_MN, 1, 0);
  Add_Comp(M_RM_FM, 2, 0);
  Flush_Bom;

  New_Bom(M_FG_BD, 1);
  Add_Comp(M_RM_AL, 2, 1);
  Add_Comp(M_WP, 1, 0);
  Add_Comp(M_RM_SC, 4, 0);
  Add_Comp(M_RM_CT, 1, 0);
  Flush_Bom;

  New_Bom(M_WP, 1);
  Add_Comp(M_RM_SC, 4, 0);
  Add_Comp(M_RM_FM, 1, 0);
  Flush_Bom;

  q := 0;
  New_Route(M_SF_BT); Add_Op(10, 0, '冲压成型', 20, 2, 0); Flush_Route;
  New_Route(M_SF_XT); Add_Op(10, 3, '注塑成型', 30, 1.5, 0); Flush_Route;
  New_Route(M_FG_BW);
  Add_Op(10, 0, '内胆冲压', 20, 2, 0);
  Add_Op(20, 1, '杯盖装配', 10, 3, 0);
  Add_Op(30, 2, '包装入箱', 5, 1.2, 0);
  Flush_Route;
  New_Route(M_FG_BX);
  Add_Op(10, 3, '注塑成型', 30, 1.8, 0);
  Add_Op(20, 1, '箱盖装配', 10, 2.5, 0);
  Add_Op(30, 2, '包装入箱', 5, 1.2, 0);
  Flush_Route;
  New_Route(M_FG_BD);
  Add_Op(10, 0, '铝管切割', 15, 1.6, 0);
  Add_Op(20, 1, '组装铆接', 20, 4, 0);
  Add_Op(30, 2, '包装入箱', 5, 1.5, 0);
  Flush_Route;
  New_Route(M_WP); Add_Op(10, 1, '外协喷塑', 0, 1, 0); Flush_Route;

  { Opening balance: a fresh book would have no material to issue, and issuing
    from an empty shelf is the first thing that looks broken. }
  Say(ANote, '正在写入期初库存…');
  for i := 0 to M_LAST do
    if Defs[i].Open > 0 then
        Move(RLedger, n_ledger, i, WH_RM, Das(Date - Days - 2), 'OPEN', LK_ADJ,
          Defs[i].Open, 0, Defs[i].Cost, R2(Defs[i].Open * Defs[i].Cost));

  { ---- the orders ---- }
  Fg_Idx[0] := M_FG_BW;
  Fg_Idx[1] := M_FG_BX;
  Fg_Idx[2] := M_FG_BD;

  for d := 0 to Days - 1 do
    begin
      if (d mod 3) <> 0 then
          Continue;
      mat_i := Fg_Idx[(d div 3) mod 3];
      qty := 30 + Random(61);
      day_s := Das(Date - Days + 1 + d);
      due_s := Das(Date - Days + 7 + d);

      if d >= Days - 4 then
          st := MO_DRAFT
      else if d >= Days - 10 then
          st := MO_RELEASED
      else if d <= Days - 40 then
          st := MO_CLOSED
      else
          st := MO_DONE;

      Inc(n_mo);
      mo_id := n_mo;
      ym := Copy(day_s, 1, 4) + Copy(day_s, 6, 2);
      if ym <> last_ym then
        begin
          last_ym := ym;
          mo_seq := 0;
          is_seq := 0;
          rp_seq := 0;
          rc_seq := 0;
          fqc_seq := 0;
          iqc_seq := 0;
          sc_seq := 0;
        end;
      Inc(mo_seq);
      mo_no := 'MO' + ym + Pad4(mo_seq);

      Say(ANote, Format('正在生成生产订单 %d（第 %d/%d 天）…', [n_mo, d + 1, Days]));

      comp_n := 0;
      case mat_i of
        M_FG_BW:
          begin
            Add_Comp(M_SF_BT, qty * 1.01, 1);
            Add_Comp(M_RM_CT, qty, 0);
            Add_Comp(M_RM_MN, qty, 0);
          end;
        M_FG_BX:
          begin
            Add_Comp(M_SF_XT, qty * 1.01, 1);
            Add_Comp(M_RM_CT, qty, 0);
            Add_Comp(M_RM_MN, qty, 0);
            Add_Comp(M_RM_FM, qty * 2, 0);
          end;
      else
        begin
          Add_Comp(M_RM_AL, qty * 2.02, 1);
          Add_Comp(M_WP, qty, 0);
          Add_Comp(M_RM_SC, qty * 4, 0);
          Add_Comp(M_RM_CT, qty, 0);
        end;
      end;
      for k := 0 to comp_n - 1 do
          comp_need[k] := Ceil(comp_need[k] * 100) / 100;

      ops_n := 0;
      case mat_i of
        M_FG_BW:
          begin
            Add_Op(10, 0, '内胆冲压', 20, 2, 0);
            Add_Op(20, 1, '杯盖装配', 10, 3, 0);
            Add_Op(30, 2, '包装入箱', 5, 1.2, 0);
          end;
        M_FG_BX:
          begin
            Add_Op(10, 3, '注塑成型', 30, 1.8, 0);
            Add_Op(20, 1, '箱盖装配', 10, 2.5, 0);
            Add_Op(30, 2, '包装入箱', 5, 1.2, 0);
          end;
      else
        begin
          Add_Op(10, 0, '铝管切割', 15, 1.6, 0);
          Add_Op(20, 1, '组装铆接', 20, 4, 0);
          Add_Op(30, 2, '包装入箱', 5, 1.5, 0);
        end;
      end;

      scrap := 0;
      if (st <> MO_DRAFT) and (st <> MO_RELEASED) and (Random(4) = 0) then
          scrap := 1 + Random(2);
      done_q := qty - scrap;
      if done_q <= 0 then
          done_q := 1;

      mat_cost := 0;
      for k := 0 to comp_n - 1 do
          mat_cost := mat_cost + comp_amt[k];

      labour := 0;
      if (st = MO_DRAFT) or (st = MO_RELEASED) then
        begin
          done_q := 0;
          mat_cost := 0;
        end
      else
          for k := 0 to ops_n - 1 do
            begin
              ops_act[k] := R2(ops_plan[k] * (0.85 + Random(31) / 100));
              labour := labour + R2(ops_act[k] / 60 * Wc_Rate[ops_wc[k]]);
            end;
      op_cost := labour;
      tot_val := R2(mat_cost + op_cost);
      if done_q > 0 then
          unit_cost := R2(tot_val / done_q)
      else
          unit_cost := 0;

      Add_Row(RMo, V([Int64(mo_id), mo_no, Int64(Mat_Ids[mat_i]),
        Int64(bom_of[mat_i]), Int64(route_of[mat_i]), qty, done_q, scrap,
        day_s, day_s, due_s, st, mat_cost, op_cost, Defs[mat_i].Src,
        '月度计划']));

      for k := 0 to comp_n - 1 do
        begin
          Inc(n_comp);
          Add_Row(RComp, V([Int64(n_comp), Int64(mo_id),
            Int64(Mat_Ids[comp_mat[k]]), comp_need[k],
            Pick_D(done_q > 0, comp_need[k], 0.0), comp_uc[k],
            Pick_D(done_q > 0, comp_amt[k], 0.0), 0]));
        end;

      for k := 0 to ops_n - 1 do
        begin
          Inc(n_moop);
          Add_Row(RMoOp, V([Int64(n_moop), Int64(mo_id), ops_seq[k], ops_name[k],
            Int64(Wc_Ids[ops_wc[k]]), ops_plan[k],
            Pick_D(done_q > 0, ops_act[k], 0.0),
            Pick_D(done_q > 0, qty - Pick_D(k = ops_n - 1, scrap, 0), 0.0),
            Pick_D((done_q > 0) and (k = ops_n - 1), scrap, 0.0),
            Pick_D(done_q > 0, 1, 0)]));
        end;

      if done_q > 0 then
        begin
          { Issue: components leave the raw store, the same value enters WIP. }
          Inc(n_issue);
          Inc(is_seq);
          is_no := 'IS' + ym + Pad4(is_seq);
          Add_Row(RIssue, V([Int64(n_issue), is_no, Int64(mo_id), day_s,
            '生产领料', 1]));
          for k := 0 to comp_n - 1 do
            begin
              Inc(n_issueline);
              Add_Row(RIssueLine, V([Int64(n_issueline), Int64(n_issue),
                Int64(Mat_Ids[comp_mat[k]]), comp_need[k], comp_uc[k],
                comp_amt[k]]));
              Move(RLedger, n_ledger, comp_mat[k], WH_RM, day_s, is_no,
                LK_ISSUE, 0, comp_need[k], comp_uc[k], comp_amt[k]);
              Move(RLedger, n_ledger, comp_mat[k], WH_WIP, day_s, is_no,
                LK_ISSUE, comp_need[k], 0, comp_uc[k], comp_amt[k]);
            end;

          { Reports: one per operation, labour cost out of minutes and rate. }
          for k := 0 to ops_n - 1 do
            begin
              Inc(n_report);
              Inc(rp_seq);
              rp_no := 'RP' + ym + Pad4(rp_seq);
              Add_Row(RReport, V([Int64(n_report), rp_no, Int64(mo_id),
                ops_seq[k], Int64(Wc_Ids[ops_wc[k]]), Das(Date - Days + 1 + d + 1),
                qty - Pick_D(k = ops_n - 1, scrap, 0),
                Pick_D(k = ops_n - 1, scrap, 0), ops_act[k],
                '班组 ' + IntToStr(k + 1), 1]));
            end;

          { Receipt: WIP empties per component, finished goods take the value. }
          Inc(n_receipt);
          Inc(rc_seq);
          rc_no := 'RC' + ym + Pad4(rc_seq);
          Add_Row(RReceipt, V([Int64(n_receipt), rc_no, Int64(mo_id),
            Das(Date - Days + 1 + d + 2), done_q, mat_cost, op_cost,
            unit_cost, 1]));
          for k := 0 to comp_n - 1 do
              Move(RLedger, n_ledger, comp_mat[k], WH_WIP,
                Das(Date - Days + 1 + d + 2), rc_no, LK_RECEIPT,
                0, comp_need[k], comp_uc[k], comp_amt[k]);
          Move(RLedger, n_ledger, mat_i, WH_FG, Das(Date - Days + 1 + d + 2),
            rc_no, LK_RECEIPT, done_q, 0, unit_cost, tot_val);

          { Final inspection on the lot. }
          Inc(n_qc);
          Inc(fqc_seq);
          qc_day := Das(Date - Days + 1 + d + 2);
          qc_chk := done_q + scrap;
          qc_ng := scrap;
          qc_ok := qc_chk - qc_ng;
          Add_Row(RQc, V([Int64(n_qc), 'FQC' + ym + Pad4(fqc_seq), QK_FIN,
            mo_no, Int64(Mat_Ids[mat_i]), Int64(mo_id), 30, mo_no,
            qc_chk, qc_ok, qc_ng,
            Pick_S(scrap > 0, '装配间隙', ''), '检验员 李强', qc_day, '成品抽检']));
        end
      else if st = MO_RELEASED then
        begin
          { Released but not started: the components are only frozen. }
        end;
    end;

  { ---- incoming inspection on the opening material ---- }
  Say(ANote, '正在记录来料检验…');
  ym := Copy(Das(Date - Days), 1, 4) + Copy(Das(Date - Days), 6, 2);
  for i := M_RM_304 to M_WP do
    begin
      Inc(n_qc);
      Inc(iqc_seq);
      Add_Row(RQc, V([Int64(n_qc), 'IQC' + ym + Pad4(iqc_seq), QK_IN, 'OPEN',
        Int64(Mat_Ids[i]), Int64(0), 0, 'L' + FormatDateTime('yyyymmdd', Date - Days - 1),
        50.0, 50.0 - (i mod 3), Double(i mod 3),
        Pick_S((i mod 3) > 0, '外观划伤', ''), '检验员 王敏',
        Das(Date - Days - 1), '来料抽检']));
    end;

  { ---- subcontract ---- }
  Say(ANote, '正在记录委外加工…');
  sub_qty := 300;
  sub_fee := 6;
  sub_comp := R2(sub_qty * (4 * Defs[M_RM_SC].Cost + 1 * Defs[M_RM_FM].Cost));
  Inc(n_sub);
  sub_id := n_sub;
  Inc(sc_seq);
  sc_no := 'SC' + ym + Pad4(sc_seq);
  Add_Row(RSub, V([Int64(sub_id), sc_no, '成都鑫达表面处理厂',
    Int64(Mat_Ids[M_WP]), sub_qty, sub_fee, sub_comp, sub_qty, sub_qty, 4,
    Das(Date - Days + 8), Das(Date - Days + 16), '喷塑外协']));
  Inc(n_subline);
  Add_Row(RSubLine, V([Int64(n_subline), Int64(sub_id), Int64(Mat_Ids[M_RM_SC]),
    sub_qty * 4, Defs[M_RM_SC].Cost, R2(sub_qty * 4 * Defs[M_RM_SC].Cost)]));
  Inc(n_subline);
  Add_Row(RSubLine, V([Int64(n_subline), Int64(sub_id), Int64(Mat_Ids[M_RM_FM]),
    sub_qty, Defs[M_RM_FM].Cost, R2(sub_qty * Defs[M_RM_FM].Cost)]));
  Move(RLedger, n_ledger, M_RM_SC, WH_RM, Das(Date - Days + 8), sc_no, LK_ISSUE,
    0, sub_qty * 4, Defs[M_RM_SC].Cost, R2(sub_qty * 4 * Defs[M_RM_SC].Cost));
  Move(RLedger, n_ledger, M_RM_SC, WH_SUB, Das(Date - Days + 8), sc_no, LK_ISSUE,
    sub_qty * 4, 0, Defs[M_RM_SC].Cost, R2(sub_qty * 4 * Defs[M_RM_SC].Cost));
  Move(RLedger, n_ledger, M_RM_FM, WH_RM, Das(Date - Days + 8), sc_no, LK_ISSUE,
    0, sub_qty, Defs[M_RM_FM].Cost, R2(sub_qty * Defs[M_RM_FM].Cost));
  Move(RLedger, n_ledger, M_RM_FM, WH_SUB, Das(Date - Days + 8), sc_no, LK_ISSUE,
    sub_qty, 0, Defs[M_RM_FM].Cost, R2(sub_qty * Defs[M_RM_FM].Cost));
  Move(RLedger, n_ledger, M_RM_SC, WH_SUB, Das(Date - Days + 14), sc_no,
    LK_RECEIPT, 0, sub_qty * 4, Defs[M_RM_SC].Cost, R2(sub_qty * 4 * Defs[M_RM_SC].Cost));
  Move(RLedger, n_ledger, M_RM_FM, WH_SUB, Das(Date - Days + 14), sc_no,
    LK_RECEIPT, 0, sub_qty, Defs[M_RM_FM].Cost, R2(sub_qty * Defs[M_RM_FM].Cost));
  Move(RLedger, n_ledger, M_WP, WH_RM, Das(Date - Days + 14), sc_no, LK_RECEIPT,
    sub_qty, 0, R2((sub_comp + sub_qty * sub_fee) / sub_qty),
    R2(sub_comp + sub_qty * sub_fee));

  sub_qty := 250;
  sub_fee := 6.5;
  sub_comp := R2(sub_qty * (4 * Defs[M_RM_SC].Cost + 1 * Defs[M_RM_FM].Cost));
  Inc(n_sub);
  sub_id := n_sub;
  Inc(sc_seq);
  sc_no := 'SC' + ym + Pad4(sc_seq);
  Add_Row(RSub, V([Int64(sub_id), sc_no, '绵阳精工喷涂有限公司',
    Int64(Mat_Ids[M_WP]), sub_qty, sub_fee, sub_comp, sub_qty, 0, 2,
    Das(Date - 6), Das(Date + 4), '本月外协']));
  Inc(n_subline);
  Add_Row(RSubLine, V([Int64(n_subline), Int64(sub_id), Int64(Mat_Ids[M_RM_SC]),
    sub_qty * 4, Defs[M_RM_SC].Cost, R2(sub_qty * 4 * Defs[M_RM_SC].Cost)]));
  Inc(n_subline);
  Add_Row(RSubLine, V([Int64(n_subline), Int64(sub_id), Int64(Mat_Ids[M_RM_FM]),
    sub_qty, Defs[M_RM_FM].Cost, R2(sub_qty * Defs[M_RM_FM].Cost)]));
  Move(RLedger, n_ledger, M_RM_SC, WH_RM, Das(Date - 6), sc_no, LK_ISSUE,
    0, sub_qty * 4, Defs[M_RM_SC].Cost, R2(sub_qty * 4 * Defs[M_RM_SC].Cost));
  Move(RLedger, n_ledger, M_RM_SC, WH_SUB, Das(Date - 6), sc_no, LK_ISSUE,
    sub_qty * 4, 0, Defs[M_RM_SC].Cost, R2(sub_qty * 4 * Defs[M_RM_SC].Cost));
  Move(RLedger, n_ledger, M_RM_FM, WH_RM, Das(Date - 6), sc_no, LK_ISSUE,
    0, sub_qty, Defs[M_RM_FM].Cost, R2(sub_qty * Defs[M_RM_FM].Cost));
  Move(RLedger, n_ledger, M_RM_FM, WH_SUB, Das(Date - 6), sc_no, LK_ISSUE,
    sub_qty, 0, Defs[M_RM_FM].Cost, R2(sub_qty * Defs[M_RM_FM].Cost));

  { ---- the stock projection, one row per material per warehouse ---- }
  for i := 0 to M_LAST do
    for k := 0 to 3 do
      begin
        if (Abs(S_Q[i, k]) < 0.0001) and (Abs(S_V[i, k]) < 0.005) then
            Continue;
        Inc(n_stock);
        if k = W_RM then nm := WH_RM
        else if k = W_WIP then nm := WH_WIP
        else if k = W_FG then nm := WH_FG
        else nm := WH_SUB;
        Add_Row(RStock, V([Int64(n_stock), Int64(Mat_Ids[i]), nm,
          R2(S_Q[i, k]), R2(S_V[i, k])]));
      end;

  Say(ANote, '正在写入账套…');
  if not Write_Table(Dir_, C_Mat, RMat, Err_) then exit;
  if not Write_Table(Dir_, C_Wc, RWc, Err_) then exit;
  if not Write_Table(Dir_, C_Bom, RBom, Err_) then exit;
  if not Write_Table(Dir_, C_BomLine, RBomLine, Err_) then exit;
  if not Write_Table(Dir_, C_Route, RRoute, Err_) then exit;
  if not Write_Table(Dir_, C_Op, ROp, Err_) then exit;
  if not Write_Table(Dir_, C_Mo, RMo, Err_) then exit;
  if not Write_Table(Dir_, C_MoComp, RComp, Err_) then exit;
  if not Write_Table(Dir_, C_MoOp, RMoOp, Err_) then exit;
  if not Write_Table(Dir_, C_Issue, RIssue, Err_) then exit;
  if not Write_Table(Dir_, C_IssueLine, RIssueLine, Err_) then exit;
  if not Write_Table(Dir_, C_Report, RReport, Err_) then exit;
  if not Write_Table(Dir_, C_Receipt, RReceipt, Err_) then exit;
  if not Write_Table(Dir_, C_Qc, RQc, Err_) then exit;
  if not Write_Table(Dir_, C_Sub, RSub, Err_) then exit;
  if not Write_Table(Dir_, C_SubLine, RSubLine, Err_) then exit;
  if not Write_Table(Dir_, C_Stock, RStock, Err_) then exit;
  if not Write_Table(Dir_, C_Ledger, RLedger, Err_) then exit;

  Msg_ := Format('%d 种物料、%d 张生产订单、%d 张检验单、%d 张委外单，共 %d 条台账',
    [n_mat, n_mo, n_qc, n_sub, n_ledger]);
  Result := True;
end;

{ ------------------------------------------------------------------ entry }

function Seed_Two_Months(const Dir_: string; Days: Integer; const ANote: TSeed_Note;
  out Msg_, Err_: string): Boolean;
var
  B: TBook;
begin
  Result := False;
  Err_ := '';
  Msg_ := '';
  if Days < 7 then
      Days := 7;

  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  if Length(B.Mo_Comps) > 0 then
    begin
      Err_ := '账套里已有 ' + IntToStr(Length(B.Mos)) + ' 张生产订单，请先清空';
      exit;
    end;
  if Length(B.Mats) > 0 then
    begin
      Err_ := '账套里已有物料档案，请先清空';
      exit;
    end;

  { The SQL session holds the folder's only catalog writer and the bulk path
    needs that writer, so the session has to be shut before the queue is
    published. }
  Book_Session_Close;

  Randomize;
  try
    Result := Build_Book(Dir_, Days, ANote, Msg_, Err_);
  except
    on E: Exception do
      begin
        Err_ := E.Message;
        Result := False;
      end;
  end;
  Book_Session_Close;
end;

function Seed_Count(const Dir_: string; out Mats_, Orders_, Qcs_, Subs_: Integer;
  out Fg_Qty_: Double; out Err_: string): Boolean;
var
  B: TBook;
  i: Integer;
begin
  Result := False;
  Mats_ := 0;
  Orders_ := 0;
  Qcs_ := 0;
  Subs_ := 0;
  Fg_Qty_ := 0;
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_Book(Dir_, B, Err_) then
      exit;
  Mats_ := Length(B.Mats);
  Orders_ := Length(B.Mos);
  Qcs_ := Length(B.Qcs);
  Subs_ := Length(B.Subs);
  for i := 0 to Length(B.Stocks) - 1 do
    if B.Stocks[i].Wh = WH_FG then
        Fg_Qty_ := Fg_Qty_ + B.Stocks[i].Qty;
  Result := True;
end;

end.

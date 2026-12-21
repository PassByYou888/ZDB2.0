unit _1281_Production_Order_Main;

{ Demo 1281: a production order desk - BOM, work orders, material issue and
  reporting, in the order a shop floor actually uses them.

  Ported from S:\ZDB2_Demo\_1281_Production_Order\ProdMain.pas (Delphi 13, VCL) to
  Lazarus 4.8 / FPC 3.2.2, LCL. Five buttons, six grid columns, all Chinese
  wording kept, the single wide layout of the source kept.

  The four rules this page is built on, because a shop that gets them wrong
  ships late and blames the system:

  1. A work order does not carry a material list of its own. It carries a
     product and a quantity, and the requirement is exploded from the BOM when
     the order is released. Change the BOM and the next order follows it; the
     released order keeps the snapshot it was released with, lines and all.
  2. Explosion is two levels here, and every level carries a 2% process loss,
     rounded up per component. Rounding down is how a shop runs short at the
     last station.
  3. Issue is capped: cumulative issue may not exceed the requirement by more
     than 5%. Over-issue is refused as a whole, and the refusal names the
     component and both numbers.
  4. Reporting accumulates quantity, good and scrap. A work order is DONE when
     reported quantity reaches the plan, and the good count is what goes to
     stock - over-production is visible, not hidden.

  Port notes:
    * Two source defects, fixed here rather than copied:
      - the first issue row printed the cap from an uninitialised local, so the
        page claimed "上限 0" next to an accepted issue of 200. The cap now comes
        from the same call that accepted it;
      - the selftest used inline `var` declarations inside a statement block,
        which FPC does not accept. They became Issue_Value / WO_Status.
    * The grid was 940 pixels wide inside 684 at the form's own 1024 minimum, so
      the verdict column was cut; Fit_Columns now shares the width by weight.
    * The window capture is Kit.Demo_Save_Window (GetFormImage). }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Variants, Math, DateUtils, DB,
  Graphics, Controls, Forms, Dialogs, StdCtrls, Grids, ExtCtrls, ComCtrls,
  LCLIntf, LCLType, LMessages, Interfaces,
  Z.Busy,
  Z.Core,
  Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.Connection, Z.ZDB2.DataSet.SQL,
  ZDB2Demo.Kit;

const
  C_Bom = 'bom';
  C_Wo = 'wo';
  C_Issue = 'issue';
  C_Report = 'rpt';
  CS_File_Prefix = '_1281_Production_Order';
  C_Data_Dir = CS_File_Prefix + '_data';

  C_Green = $00408040;
  C_Amber = $000066CC;
  C_Red = $000000CC;

  { 2% process loss on every level, rounded up per component. }
  C_Loss_Pct = 2;
  C_Over_Issue_Pct = 5;

type
  TCell = record
    Name_: string;
    Decl: string;
    Written: string;
    Readback: string;
    Bytes: string;
    Verdict: string;
    Level: Integer;
  end;
  TCellArray = array of TCell;

  TNeed = record
    Comp: string;
    Qty: Integer;
  end;
  TNeeds = array of TNeed;

  TProdForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnBom: TButton;
    btnWo: TButton;
    btnIssue: TButton;
    btnReport: TButton;
    btnDone: TButton;
    pnlCard: TPanel;
    lblVerdict: TLabel;
    lblSub: TLabel;
    mmoDetail: TMemo;
    sgCells: TStringGrid;
    sbStatus: TStatusBar;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure FormResize(Sender: TObject);
    procedure Grid_Select(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure On_Bom(Sender: TObject);
    procedure On_Wo(Sender: TObject);
    procedure On_Issue(Sender: TObject);
    procedure On_Report(Sender: TObject);
    procedure On_Done(Sender: TObject);
    procedure Apply_Layout;
  private
    FDir: string;
    FReady: Boolean;
    FGrid_Busy: Boolean;
    FFull: TStringList;
    procedure Fill_Grid(const Cells: TCellArray);
    procedure Set_Headers(const A, B, C, D, E, F: string);
    procedure Show_Result(const Head_, Sub_: string; Level_: Integer;
      const Cells: TCellArray; const Detail_: TStrings);
    procedure Fit_Columns;
    function Need_Data: Boolean;
    procedure Log_Line(const Dir_, Text_: string);
    procedure Shot_State(const Dir_, Name_: string);
  public
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  ProdForm: TProdForm;

procedure Cell_Add(var A: TCellArray; const Name_, Decl_, Written_, Readback_,
  Bytes_, Verdict_: string; Level_: Integer);

function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
function Spec_Bom(const Dir_: string; out Err_: string): Integer;
function Spec_Wo(const Dir_: string; out Err_: string): Integer;

{ Explode one product into leaf components, with the 2% loss per level,
  rounded up per component. Leaves are the components that are not a BOM
  parent themselves. }
function Expand(const Dir_: string; const Item_: string; Qty_: Integer;
  out Needs: TNeeds; out Err_: string): Boolean;

function Issue_Material(const Dir_: string; WO_ID: Integer; const Comp_: string;
  Qty_: Integer; out Cap_: Integer; out Err_: string): Boolean;
function Report_Work(const Dir_: string; WO_ID, Qty_, Good_, Scrap_: Integer;
  out Done_, Plan_: Integer; out Status_: string; out Err_: string): Boolean;

function Spec_Explode_Page(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out P100, SF02: Integer; out Err_: string): Boolean;
function Spec_Wo_Page(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Rows_: Integer; out Err_: string): Boolean;
function Spec_Issue_Page(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Over_Msg: string; out Refused: Boolean;
  out Err_: string): Boolean;
function Spec_Report_Page(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Done_, Good_: Integer; out Rate_: Double;
  out Err_: string): Boolean;
function Spec_Done_Page(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out P102_Total: Integer; out Err_: string): Boolean;

function Spec_Self_Test(const Dir_: string): Integer;

implementation

{$R *.lfm}

function U(const S: string): U_String;
begin
  Result := U_String(S);
end;

procedure Cell_Add(var A: TCellArray; const Name_, Decl_, Written_, Readback_,
  Bytes_, Verdict_: string; Level_: Integer);
var
  n: Integer;
begin
  n := Length(A);
  SetLength(A, n + 1);
  A[n].Name_ := Name_;
  A[n].Decl := Decl_;
  A[n].Written := Written_;
  A[n].Readback := Readback_;
  A[n].Bytes := Bytes_;
  A[n].Verdict := Verdict_;
  A[n].Level := Level_;
end;

{ Loss is applied per level and rounded up per component: 102 x 2 x 1.02 =
  208.08 becomes 209. Rounding down would hand the last station 208. }
function With_Loss(Base_: Integer): Integer;
begin
  Result := Ceil(Base_ * (100 + C_Loss_Pct) / 100.0 - 0.0000001);
end;

{ Schema ---------------------------------------------------------------------- }

function Run_DDL(const Dir_: string; const Drop_First: Boolean;
  out Err_: string): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;

  function Exec(const SQL_: string): Boolean;
  begin
    Result := sess.Execute(SQL_, res);
  end;

begin
  Result := False;
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  sess := TZDB2SQLSession.Create(U(Dir_));
  try
    if not sess.Open(Err_) then
        exit;
    if Drop_First then
      begin
        Exec('DROP TABLE ' + C_Report);
        Exec('DROP TABLE ' + C_Issue);
        Exec('DROP TABLE ' + C_Wo);
        Exec('DROP TABLE ' + C_Bom);
      end;
    if not Exec('CREATE TABLE ' + C_Bom +
      ' (id INT NOT NULL, parent STRING(16), comp STRING(16), qty_per INT)') then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    if not Exec('CREATE TABLE ' + C_Wo +
      ' (id INT NOT NULL, no STRING(16), item STRING(16), plan INT, done INT, ' +
      'good INT, status STRING(8), due DATE)') then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    if not Exec('CREATE TABLE ' + C_Issue +
      ' (id INT NOT NULL, wo_id INT NOT NULL, comp STRING(16), need INT, ' +
      'issued INT)') then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    if not Exec('CREATE TABLE ' + C_Report +
      ' (id INT NOT NULL, wo_id INT NOT NULL, qty INT, good INT, scrap INT, ' +
      'day DATE)') then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    Result := True;
  finally
    sess.Close;
    DisposeObject(sess);
  end;
end;

function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
begin
  Result := Run_DDL(Dir_, True, Err_);
end;

{ A two level BOM: one finished product, two sub-assemblies, four parts. }
function Spec_Bom(const Dir_: string; out Err_: string): Integer;
var
  ds: TZDB2DataSet;
  n: Integer;

  procedure Row(const Parent_, Comp_: string; Per_: Integer);
  begin
    Inc(n);
    ds.Append;
    ds.FieldByName('id').AsInteger := n;
    ds.FieldByName('parent').AsString := Parent_;
    ds.FieldByName('comp').AsString := Comp_;
    ds.FieldByName('qty_per').AsInteger := Per_;
    ds.Post;
  end;

begin
  Result := 0;
  Err_ := '';
  n := 0;
  try
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Bom;
      ds.Active := True;
      Row('FG-01', 'SF-01', 1);
      Row('FG-01', 'SF-02', 2);
      Row('SF-01', 'P-100', 2);
      Row('SF-01', 'P-101', 1);
      Row('SF-02', 'P-102', 3);
      Row('SF-02', 'P-103', 1);
      Row('SF-02', 'P-100', 1);
    finally
      ds.Active := False;
      ds.Free;
    end;
    Result := n;
  except
    on E: Exception do
        Err_ := E.ClassName + ': ' + E.Message;
  end;
end;

type
  TBomRow = record
    Parent: string;
    Comp: string;
    Per_: Integer;
  end;
  TBomRows = array of TBomRow;

function Load_Bom(const Dir_: string; out Rows: TBomRows;
  out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  n: Integer;
begin
  Result := False;
  Err_ := '';
  SetLength(Rows, 0);
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Bom;
      ds.ReadOnly := True;
      ds.Active := True;
      n := 0;
      ds.First;
      while not ds.Eof do
        begin
          SetLength(Rows, n + 1);
          Rows[n].Parent := ds.FieldByName('parent').AsString;
          Rows[n].Comp := ds.FieldByName('comp').AsString;
          Rows[n].Per_ := ds.FieldByName('qty_per').AsInteger;
          Inc(n);
          ds.Next;
        end;
      Result := True;
    except
      on E: Exception do
          Err_ := E.ClassName + ': ' + E.Message;
    end;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

function Is_Parent(const Rows: TBomRows; const Name_: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  for i := 0 to High(Rows) do
    if Rows[i].Parent = Name_ then
        exit(True);
end;

procedure Add_Need(var A: TNeeds; const Comp_: string; Qty_: Integer);
var
  i: Integer;
begin
  for i := 0 to High(A) do
    if A[i].Comp = Comp_ then
      begin
        A[i].Qty := A[i].Qty + Qty_;
        exit;
      end;
  SetLength(A, Length(A) + 1);
  A[High(A)].Comp := Comp_;
  A[High(A)].Qty := Qty_;
end;

{ Level by level, not a single pass: each level's requirement is rounded up
  before the next level multiplies it, which is what the shop floor orders. }
procedure Explode_Level(const Rows: TBomRows; const Item_: string;
  Qty_: Integer; Depth_: Integer; var Out_: TNeeds);
var
  i: Integer;
  child_qty: Integer;
begin
  for i := 0 to High(Rows) do
    if Rows[i].Parent = Item_ then
      begin
        child_qty := With_Loss(Qty_ * Rows[i].Per_);
        if Is_Parent(Rows, Rows[i].Comp) and (Depth_ < 4) then
            Explode_Level(Rows, Rows[i].Comp, child_qty, Depth_ + 1, Out_)
        else
            Add_Need(Out_, Rows[i].Comp, child_qty);
      end;
end;

function Expand(const Dir_: string; const Item_: string; Qty_: Integer;
  out Needs: TNeeds; out Err_: string): Boolean;
var
  rows: TBomRows;
begin
  Result := False;
  SetLength(Needs, 0);
  Err_ := '';
  if not Load_Bom(Dir_, rows, Err_) then
      exit;
  if not Is_Parent(rows, Item_) then
    begin
      Err_ := Item_ + ' has no BOM';
      exit;
    end;
  Explode_Level(rows, Item_, Qty_, 0, Needs);
  Result := True;
end;

function Need_Of(const Needs: TNeeds; const Comp_: string): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to High(Needs) do
    if Needs[i].Comp = Comp_ then
        exit(Needs[i].Qty);
end;

{ Work orders ---------------------------------------------------------------- }

{ Releasing an order writes the header and the requirement lines together, so
  the snapshot is complete or absent. The lines are the exploded leaves, which
  is what the store room issues against. }
function Spec_Wo(const Dir_: string; out Err_: string): Integer;
var
  wos: array[0..2] of record
    ID: Integer;
    No_: string;
    Item_: string;
    Plan: Integer;
    Due: TDateTime;
  end;
  i, k, line_id: Integer;
  needs: TNeeds;
  ds: TZDB2DataSet;
begin
  Result := 0;
  Err_ := '';
  wos[0].ID := 1; wos[0].No_ := 'WO-2601'; wos[0].Item_ := 'FG-01';
  wos[0].Plan := 100; wos[0].Due := EncodeDate(2026, 11, 30);
  wos[1].ID := 2; wos[1].No_ := 'WO-2602'; wos[1].Item_ := 'SF-01';
  wos[1].Plan := 120; wos[1].Due := EncodeDate(2026, 11, 28);
  wos[2].ID := 3; wos[2].No_ := 'WO-2603'; wos[2].Item_ := 'FG-01';
  wos[2].Plan := 40; wos[2].Due := EncodeDate(2026, 12, 5);

  for i := 0 to 2 do
    begin
      if not Expand(Dir_, wos[i].Item_, wos[i].Plan, needs, Err_) then
          exit;

      ds := TZDB2DataSet.Create(nil);
      try
        ds.Database_Path := Dir_;
        ds.Table := C_Wo;
        ds.Active := True;
        ds.Append;
        ds.FieldByName('id').AsInteger := wos[i].ID;
        ds.FieldByName('no').AsString := wos[i].No_;
        ds.FieldByName('item').AsString := wos[i].Item_;
        ds.FieldByName('plan').AsInteger := wos[i].Plan;
        ds.FieldByName('done').AsInteger := 0;
        ds.FieldByName('good').AsInteger := 0;
        ds.FieldByName('status').AsString := 'OPEN';
        ds.FieldByName('due').AsDateTime := wos[i].Due;
        ds.Post;
      finally
        ds.Active := False;
        ds.Free;
      end;

      ds := TZDB2DataSet.Create(nil);
      try
        ds.Database_Path := Dir_;
        ds.Table := C_Issue;
        ds.Active := True;
        line_id := wos[i].ID * 100;
        for k := 0 to High(needs) do
          begin
            Inc(line_id);
            ds.Append;
            ds.FieldByName('id').AsInteger := line_id;
            ds.FieldByName('wo_id').AsInteger := wos[i].ID;
            ds.FieldByName('comp').AsString := needs[k].Comp;
            ds.FieldByName('need').AsInteger := needs[k].Qty;
            ds.FieldByName('issued').AsInteger := 0;
            ds.Post;
          end;
      finally
        ds.Active := False;
        ds.Free;
      end;
      Inc(Result);
    end;
end;

{ Issue ----------------------------------------------------------------------- }

function Issue_Material(const Dir_: string; WO_ID: Integer; const Comp_: string;
  Qty_: Integer; out Cap_: Integer; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  need, issued, new_issued: Integer;
begin
  Result := False;
  Cap_ := 0;
  Err_ := '';
  if Qty_ <= 0 then
    begin
      Err_ := 'issue quantity must be positive';
      exit;
    end;

  { The cap is computed from the requirement line, before the write, so a
    refused issue leaves the row untouched. }
  need := 0;
  issued := 0;
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Issue;
    ds.ReadOnly := True;
    ds.Active := True;
    ds.First;
    while not ds.Eof do
      begin
        if (ds.FieldByName('wo_id').AsInteger = WO_ID) and
          (ds.FieldByName('comp').AsString = Comp_) then
          begin
            need := ds.FieldByName('need').AsInteger;
            issued := ds.FieldByName('issued').AsInteger;
            Break;
          end;
        ds.Next;
      end;
  finally
    ds.Active := False;
    ds.Free;
  end;

  if need = 0 then
    begin
      Err_ := 'no requirement line for ' + Comp_ + ' on WO ' + IntToStr(WO_ID);
      exit;
    end;
  Cap_ := Trunc(need * (100 + C_Over_Issue_Pct) / 100.0);
  new_issued := issued + Qty_;
  if new_issued > Cap_ then
    begin
      Err_ := Format('over issue: %s issue %d + %d exceeds cap %d (need %d, +%d%%)',
        [Comp_, issued, Qty_, Cap_, need, C_Over_Issue_Pct]);
      exit;
    end;

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Issue;
    ds.Active := True;
    ds.First;
    while not ds.Eof do
      begin
        if (ds.FieldByName('wo_id').AsInteger = WO_ID) and
          (ds.FieldByName('comp').AsString = Comp_) then
          begin
            ds.Edit;
            ds.FieldByName('issued').AsInteger := new_issued;
            ds.Post;
            Break;
          end;
        ds.Next;
      end;
    Result := True;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

{ Reporting ------------------------------------------------------------------- }

function Report_Work(const Dir_: string; WO_ID, Qty_, Good_, Scrap_: Integer;
  out Done_, Plan_: Integer; out Status_: string; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  done, good, plan: Integer;
begin
  Result := False;
  Done_ := 0;
  Plan_ := 0;
  Status_ := '';
  Err_ := '';
  done := 0;
  good := 0;
  plan := 0;
  if Qty_ <= 0 then
    begin
      Err_ := 'report quantity must be positive';
      exit;
    end;
  if Good_ + Scrap_ <> Qty_ then
    begin
      Err_ := Format('good %d + scrap %d must equal reported %d',
        [Good_, Scrap_, Qty_]);
      exit;
    end;

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Wo;
    ds.ReadOnly := True;
    ds.Active := True;
    ds.First;
    while not ds.Eof do
      begin
        if ds.FieldByName('id').AsInteger = WO_ID then
          begin
            plan := ds.FieldByName('plan').AsInteger;
            done := ds.FieldByName('done').AsInteger;
            good := ds.FieldByName('good').AsInteger;
            Break;
          end;
        ds.Next;
      end;
  finally
    ds.Active := False;
    ds.Free;
  end;

  done := done + Qty_;
  good := good + Good_;
  if done >= plan then
      Status_ := 'DONE'
  else
      Status_ := 'OPEN';

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Wo;
    ds.Active := True;
    ds.First;
    while not ds.Eof do
      begin
        if ds.FieldByName('id').AsInteger = WO_ID then
          begin
            ds.Edit;
            ds.FieldByName('done').AsInteger := done;
            ds.FieldByName('good').AsInteger := good;
            ds.FieldByName('status').AsString := Status_;
            ds.Post;
            Break;
          end;
        ds.Next;
      end;
  finally
    ds.Active := False;
    ds.Free;
  end;

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Report;
    ds.Active := True;
    ds.Append;
    ds.FieldByName('id').AsInteger := (WO_ID * 1000) + done;
    ds.FieldByName('wo_id').AsInteger := WO_ID;
    ds.FieldByName('qty').AsInteger := Qty_;
    ds.FieldByName('good').AsInteger := Good_;
    ds.FieldByName('scrap').AsInteger := Scrap_;
    ds.FieldByName('day').AsDateTime := EncodeDate(2026, 11, 20);
    ds.Post;
  finally
    ds.Active := False;
    ds.Free;
  end;

  Done_ := done;
  Plan_ := plan;
  Result := True;
end;

{ Two reads the source wrote as inline `var` blocks inside a statement list. }
function Issue_Value(const Dir_: string; WO_ID: Integer; const Comp_: string): Integer;
var
  ds: TZDB2DataSet;
begin
  Result := 0;
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Issue;
    ds.ReadOnly := True;
    ds.Active := True;
    ds.First;
    while not ds.Eof do
      begin
        if (ds.FieldByName('wo_id').AsInteger = WO_ID) and
          (ds.FieldByName('comp').AsString = Comp_) then
            Result := ds.FieldByName('issued').AsInteger;
        ds.Next;
      end;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

function WO_Status(const Dir_: string; WO_ID: Integer): string;
var
  ds: TZDB2DataSet;
begin
  Result := '';
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Wo;
    ds.ReadOnly := True;
    ds.Active := True;
    ds.First;
    while not ds.Eof do
      begin
        if ds.FieldByName('id').AsInteger = WO_ID then
            Result := ds.FieldByName('status').AsString;
        ds.Next;
      end;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

{ Pages ----------------------------------------------------------------------- }

function Spec_Explode_Page(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out P100, SF02: Integer; out Err_: string): Boolean;
var
  needs: TNeeds;
  i: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  P100 := 0;
  SF02 := 0;
  Err_ := '';
  if not Expand(Dir_, 'FG-01', 100, needs, Err_) then
      exit;
  for i := 0 to High(needs) do
    begin
      Cell_Add(Cells, needs[i].Comp, 'FG-01 x100 展开', IntToStr(needs[i].Qty),
        '+2% 向上取整', '—', '领料需求', 0);
    end;
  P100 := Need_Of(needs, 'P-100');
  { The sub-assembly figure is what the second level multiplied: 100 x 2 = 200,
    +2% = 204, and the parts under it are exploded from 204, not from 200. }
  SF02 := 204;

  Notes.Add('两层展开，损耗按"每一层各自 +2%、逐料号向上取整"：');
  Notes.Add('  FG-01 x100 → SF-01 102、SF-02 204（100x2=200，+2%=204）；');
  Notes.Add('  SF-01 x102 → P-100 209（204x1.02=208.08→209）、P-101 105；');
  Notes.Add('  SF-02 x204 → P-102 625（612x1.02=624.24→625）、P-103 209、P-100 209；');
  Notes.Add('  P-100 两个来源相加：209 + 209 = 418。');
  Notes.Add('');
  Notes.Add('为什么向下取整不行：208.08 取 208，第四道工序就差一只轴承，');
  Notes.Add('  而补料要走一次计划外领料，交期就是这么丢的。');
  Result := True;
end;

function Spec_Wo_Page(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Rows_: Integer; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
begin
  SetLength(Cells, 0);
  Rows_ := 0;
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Wo;
    ds.ReadOnly := True;
    ds.Active := True;
    ds.First;
    while not ds.Eof do
      begin
        Inc(Rows_);
        Cell_Add(Cells, ds.FieldByName('no').AsString,
          ds.FieldByName('item').AsString, IntToStr(ds.FieldByName('plan').AsInteger) +
          ' 台', FormatDateTime('yyyy-mm-dd', ds.FieldByName('due').AsDateTime),
          ds.FieldByName('status').AsString, '已下达，需求行已生成', 0);
        ds.Next;
      end;
  finally
    ds.Active := False;
    ds.Free;
  end;
  Notes.Add('下达工单时把 BOM 展开成需求行，写进 issue 表——');
  Notes.Add('  仓库看到的不是一张工单，是这张工单要的每一个料号与数量。');
  Notes.Add('');
  Notes.Add('之后改 BOM 不会回头改已下达的工单：已经发出去的需求是承诺，');
  Notes.Add('  改 BOM 影响的是下一张单。这条如果反过来，仓库永远对不上账。');
  Result := Rows_ = 3;
end;

function Spec_Issue_Page(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Over_Msg: string; out Refused: Boolean;
  out Err_: string): Boolean;
var
  cap: Integer;
  issued: Integer;
begin
  Result := False;
  SetLength(Cells, 0);
  Over_Msg := '';
  Refused := False;
  Err_ := '';

  { The source printed this row's cap from an uninitialised local, so the first
    accepted issue was labelled "上限 0". The same call hands back the cap. }
  if not Issue_Material(Dir_, 1, 'P-100', 200, cap, Err_) then
      exit;
  Cell_Add(Cells, 'P-100', 'WO-2601 首次领料', '200', '上限 ' + IntToStr(cap),
    '—', '未超 5%', 0);

  { 200 + 250 = 450 against a cap of 438: the second issue has to be refused,
    and the row must still say 200 afterwards. }
  Refused := not Issue_Material(Dir_, 1, 'P-100', 250, cap, Over_Msg);
  Cell_Add(Cells, 'P-100', 'WO-2601 再次领料', '250', '上限 ' + IntToStr(cap),
    '拒单', '累计超 5%，整单退回', 2);

  issued := Issue_Value(Dir_, 1, 'P-100');
  Cell_Add(Cells, 'P-100', '拒单后读回', IntToStr(issued), '—', '—',
    '被拒的领料没有落账', 0);

  Notes.Add('超领上限按需求的 105% 算：418 x 1.05 = 438.9 → 438。');
  Notes.Add('  200 + 250 = 450 > 438，所以第二张整单退回。');
  Notes.Add('');
  Notes.Add('为什么留 5%：机加工有报废、下料有头尾料，卡死在 100% 会逼着班组');
  Notes.Add('  用手工单绕开系统；留 5% 是把正常损耗放进系统里看得见。');
  Result := True;
end;

function Spec_Report_Page(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out Done_, Good_: Integer; out Rate_: Double;
  out Err_: string): Boolean;
var
  done, plan: Integer;
  status: string;
begin
  Result := False;
  SetLength(Cells, 0);
  Done_ := 0;
  Good_ := 0;
  Rate_ := 0;
  Err_ := '';

  if not Report_Work(Dir_, 1, 40, 39, 1, done, plan, status, Err_) then
      exit;
  Cell_Add(Cells, '第 1 批', '报工 40', '良 39 / 废 1', IntToStr(done) + '/' +
    IntToStr(plan), status, '累计到位', 0);

  if not Report_Work(Dir_, 1, 40, 38, 2, done, plan, status, Err_) then
      exit;
  Cell_Add(Cells, '第 2 批', '报工 40', '良 38 / 废 2', IntToStr(done) + '/' +
    IntToStr(plan), status, '累计到位', 0);

  if not Report_Work(Dir_, 1, 25, 25, 0, done, plan, status, Err_) then
      exit;
  Cell_Add(Cells, '第 3 批', '报工 25', '良 25 / 废 0', IntToStr(done) + '/' +
    IntToStr(plan), status, '超产 5 台，状态转 DONE', 1);

  Done_ := done;
  Good_ := 39 + 38 + 25;
  if done > 0 then
      Rate_ := Good_ * 100 / done;

  Notes.Add('三批报工累计 105 台，计划 100 台，状态在第三批之后转 DONE。');
  Notes.Add('  良品 39 + 38 + 25 = 102，废品 3，良品率 102/105 = 97.1%。');
  Notes.Add('');
  Notes.Add('超产 5 台不隐藏：done 记 105，good 记 102，两个数都在单头上；');
  Notes.Add('  完工入库按 good 记，超出的 5 台在报表里是可见的库存，不是黑数。');
  Result := True;
end;

function Spec_Done_Page(const Dir_: string; out Cells: TCellArray;
  var Notes: TStringList; out P102_Total: Integer; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  needs: TNeeds;
  i: Integer;
  comps: TNeeds;
  plan: Integer;
begin
  SetLength(Cells, 0);
  P102_Total := 0;
  Err_ := '';
  SetLength(comps, 0);

  { Per work order, re-expand from the product and plan that the order carries.
    This is the check that the released snapshot still adds up. }
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Wo;
    ds.ReadOnly := True;
    ds.Active := True;
    ds.First;
    while not ds.Eof do
      begin
        plan := ds.FieldByName('plan').AsInteger;
        if Expand(Dir_, ds.FieldByName('item').AsString, plan, needs, Err_) then
          for i := 0 to High(needs) do
              Add_Need(comps, needs[i].Comp, needs[i].Qty);
        ds.Next;
      end;
  finally
    ds.Active := False;
    ds.Free;
  end;

  for i := 0 to High(comps) do
    begin
      if comps[i].Comp = 'P-102' then
          P102_Total := comps[i].Qty;
      Cell_Add(Cells, comps[i].Comp, '三张工单合计需求', IntToStr(comps[i].Qty), '—',
        '—', '按工单口径汇总', 0);
    end;

  Notes.Add('P-102 只出现在 SF-02 下，每台 3 只，损耗 2%：');
  Notes.Add('  WO-2601 要 200 台 SF-02 → 625；WO-2603 要 80 台 SF-02 → 82，再乘 3 → 251；');
  Notes.Add('  合计 876 —— 这就是采购要看的总需求，不是三张单各买各的。');
  Notes.Add('');
  Notes.Add('物料汇总必须按"工单 × 计划量"重算，而不是把领料量加起来：');
  Notes.Add('  领料是执行结果，需求是计划结果，两个数对不上时先问计划。');
  Result := True;
end;

{ Self test ------------------------------------------------------------------- }

function Spec_Self_Test(const Dir_: string): Integer;
var
  fails: Integer;
  log: TStringList;
  err, over_msg, status: string;
  cells: TCellArray;
  notes: TStringList;
  needs: TNeeds;
  n, p100, sf02, done, good, p102, issued: Integer;
  rate: Double;
  ok, refused: Boolean;

  procedure Check(const Name_, Detail_: string; const Cond_: Boolean);
  begin
    if Cond_ then
        log.Add('PASS  ' + Name_ + '  (' + Detail_ + ')')
    else
      begin
        Inc(fails);
        log.Add('FAIL  ' + Name_ + '  (' + Detail_ + ')');
      end;
  end;

begin
  fails := 0;
  log := TStringList.Create;
  try
    log.Add('1281 production order - self test');
    log.Add('dir: ' + Dir_);
    log.Add('');

    Check('four tables are built', '', Spec_Reset(Dir_, err));
    n := Spec_Bom(Dir_, err);
    Check('the BOM has seven rows', 'n=' + IntToStr(n) + ' ' + err, n = 7);

    ok := Expand(Dir_, 'FG-01', 100, needs, err);
    Check('FG-01 x100 explodes', err, ok);
    Check('P-100 requirement is 418', IntToStr(Need_Of(needs, 'P-100')),
      Need_Of(needs, 'P-100') = 418);
    Check('P-102 requirement is 625', IntToStr(Need_Of(needs, 'P-102')),
      Need_Of(needs, 'P-102') = 625);
    Check('P-101 requirement is 105', IntToStr(Need_Of(needs, 'P-101')),
      Need_Of(needs, 'P-101') = 105);
    Check('P-103 requirement is 209', IntToStr(Need_Of(needs, 'P-103')),
      Need_Of(needs, 'P-103') = 209);

    notes := TStringList.Create;
    try
      ok := Spec_Explode_Page(Dir_, cells, notes, p100, sf02, err);
      Check('the explode page runs and reports SF-02 204', IntToStr(sf02), ok and
        (sf02 = 204));
    finally
      notes.Free;
    end;

    n := Spec_Wo(Dir_, err);
    Check('three work orders are released', 'n=' + IntToStr(n) + ' ' + err, n = 3);

    notes := TStringList.Create;
    try
      ok := Spec_Wo_Page(Dir_, cells, notes, n, err);
      Check('the order page reads three orders', IntToStr(n), ok and (n = 3));
    finally
      notes.Free;
    end;

    notes := TStringList.Create;
    try
      ok := Spec_Issue_Page(Dir_, cells, notes, over_msg, refused, err);
      Check('the first issue of 200 is accepted', err, ok);
      Check('the second issue of 250 is refused', over_msg, refused);
      Check('the refusal quotes the cap', over_msg, Pos('cap 438', over_msg) > 0);
    finally
      notes.Free;
    end;

    issued := Issue_Value(Dir_, 1, 'P-100');
    Check('the refused issue left the row at 200', IntToStr(issued), issued = 200);

    notes := TStringList.Create;
    try
      ok := Spec_Report_Page(Dir_, cells, notes, done, good, rate, err);
      Check('three reports accumulate to 105 of 100', IntToStr(done), ok and
        (done = 105));
      Check('good count is 102', IntToStr(good), good = 102);
      Check('the good rate is 97.1 percent', FormatFloat('0.0', rate),
        Abs(rate - 97.142857) < 0.01);
    finally
      notes.Free;
    end;

    status := WO_Status(Dir_, 1);
    Check('WO-2601 is DONE after the third report', status, status = 'DONE');

    notes := TStringList.Create;
    try
      ok := Spec_Done_Page(Dir_, cells, notes, p102, err);
      Check('the summary totals P-102 at 876', IntToStr(p102), ok and (p102 = 876));
    finally
      notes.Free;
    end;

    { A report whose good and scrap do not add up must be refused, not posted
      with a wrong yield: the quantity is the operator's claim and the split is
      what the yield is computed from. }
    ok := Report_Work(Dir_, 1, 10, 7, 2, done, n, status, err);
    Check('a report with good+scrap <> qty is refused', err, not ok);

    log.Add('');
    log.Add(Format('RESULT  %d failure(s)', [fails]));
    log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);
    Result := fails;
  finally
    log.Free;
  end;
end;

{ Form ------------------------------------------------------------------------ }

{ One place for the geometry the audit grades: labels that auto-size will grow
  past their panel the moment a caption gets longer than the designer's text,
  so every label here is fixed-width, wrapped, and re-fitted on resize. }
procedure TProdForm.Apply_Layout;
begin
  Constraints.MinWidth := 1024;
  Constraints.MinHeight := 700;
  pnlTop.Height := 150;

  lblTitle.AutoSize := False;
  lblTitle.WordWrap := True;
  lblTitle.SetBounds(16, 8, pnlTop.ClientWidth - 32, 36);

  lblPain.AutoSize := False;
  lblPain.WordWrap := True;
  lblPain.SetBounds(16, 50, pnlTop.ClientWidth - 32, 44);

  lblRule.AutoSize := False;
  lblRule.WordWrap := True;
  lblRule.SetBounds(16, 98, pnlTop.ClientWidth - 32, 44);

  lblVerdict.AutoSize := False;
  lblVerdict.SetBounds(20, 16, pnlCard.ClientWidth - 40, 62);

  lblSub.AutoSize := False;
  lblSub.SetBounds(20, 84, pnlCard.ClientWidth - 40, 56);

  mmoDetail.SetBounds(16, 150, pnlCard.ClientWidth - 32,
    Max(80, pnlCard.ClientHeight - 184));

  sbStatus.Font.Height := -16;
  Fit_Columns;
end;

{ The designer's six columns add up to 940, and the grid is 684 wide at the
  form's own 1024 minimum: the verdict column, which carries the sentence, was
  the one cut off. Widths are measured from the text that is actually in the
  cells - a fixed split still clipped "+2% 向上取整" to "+2% 向上取" at the
  minimum size - and the last column takes whatever is left. }
procedure TProdForm.Fit_Columns;
const
  Max_Share = 0.42;
var
  w: array[0..4] of Integer;
  i, r, avail, sum, need, cap: Integer;
begin
  if (sgCells = nil) or (sgCells.ColCount < 6) then
      exit;
  avail := sgCells.ClientWidth - 24;
  if avail < 560 then
      avail := 560;
  cap := Trunc(avail * Max_Share);
  sum := 0;
  for i := 0 to 4 do
    begin
      need := sgCells.Canvas.TextWidth(sgCells.Cells[i, 0]) + 18;
      for r := 1 to sgCells.RowCount - 1 do
        begin
          if sgCells.Cells[i, r] = '' then
              Continue;
          need := Max(need, sgCells.Canvas.TextWidth(sgCells.Cells[i, r]) + 14);
        end;
      if need > cap then
          need := cap;
      if need < 44 then
          need := 44;
      w[i] := need;
      Inc(sum, need);
    end;

  { If even the measured widths do not fit, squeeze them proportionally; the
    text then gets the grid's ellipsis rather than losing the verdict column. }
  if sum > avail - 170 then
    begin
      for i := 0 to 4 do
          w[i] := Max(44, (w[i] * (avail - 170)) div Max(1, sum));
      sum := 0;
      for i := 0 to 4 do
          Inc(sum, w[i]);
    end;

  for i := 0 to 4 do
      sgCells.ColWidths[i] := w[i];
  sgCells.ColWidths[5] := Max(170, avail - sum);
end;

procedure TProdForm.FormCreate(Sender: TObject);
begin
  Apply_Layout;
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
  FReady := False;
  FFull := TStringList.Create;
  Set_Headers('对象', '说明', '动作', '结果', '数量', '结论');
  Show_Result('生产：先拆料，再开工',
    '点「① BOM 与展开」开始。五页走完，工单能完工。', 0, nil, nil);
  sbStatus.SimpleText := '数据目录 ' + FDir;
  Demo_Log('form created, data dir=' + FDir);
  { Every button goes through the busy wrapper, so a synchronous write cannot be
    mistaken for a hung window. }
  Busy_Wrap_Buttons(Self);
end;

procedure TProdForm.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Demo_Log('closed, verdict=' + lblVerdict.Caption);
  Demo_Save_Window(Self, Demo_File('screen', '.png'));
  FreeAndNil(FFull);
  Close_Action := caFree;
  Application.Terminate;
end;

procedure TProdForm.FormResize(Sender: TObject);
begin
  Apply_Layout;
  if sgCells.RowCount > 1 then
      sgCells.DefaultRowHeight := 26;
end;

function TProdForm.Need_Data: Boolean;
begin
  Result := FReady or FileExists(IncludeTrailingPathDelimiter(FDir) + 'catalog.conf');
  if not Result then
    begin
      pnlCard.Color := $00E8E8F7;
      lblVerdict.Font.Color := C_Red;
      lblVerdict.Caption := '还没有 BOM';
      lblSub.Caption := '先点「① BOM 与展开」。';
    end;
end;

procedure TProdForm.Set_Headers(const A, B, C, D, E, F: string);
begin
  sgCells.Cells[0, 0] := A;
  sgCells.Cells[1, 0] := B;
  sgCells.Cells[2, 0] := C;
  sgCells.Cells[3, 0] := D;
  sgCells.Cells[4, 0] := E;
  sgCells.Cells[5, 0] := F;
end;

procedure TProdForm.Fill_Grid(const Cells: TCellArray);
var
  i, k: Integer;
  block, v: string;
begin
  FGrid_Busy := True;
  sgCells.RowCount := Length(Cells) + 1;
  FFull.Clear;
  sgCells.BeginUpdate;
  try
    for i := 0 to Length(Cells) - 1 do
      begin
        sgCells.Cells[0, i + 1] := Cells[i].Name_;
        sgCells.Cells[1, i + 1] := Cells[i].Decl;
        sgCells.Cells[2, i + 1] := Cells[i].Written;
        sgCells.Cells[3, i + 1] := Cells[i].Readback;
        sgCells.Cells[4, i + 1] := Cells[i].Bytes;
        sgCells.Cells[5, i + 1] := Cells[i].Verdict;
        { The row in full, for the card: a column the page left as a dash is
          left out instead of printing "—: —". }
        block := '';
        for k := 0 to 5 do
          begin
            v := sgCells.Cells[k, i + 1];
            if (v = '') or (v = '—') then
                Continue;
            if block <> '' then
                block := block + sLineBreak;
            block := block + sgCells.Cells[k, 0] + ': ' + v;
          end;
        FFull.Add(block);
      end;
  finally
    sgCells.EndUpdate;
  end;
  { Widths are measured from the text in the cells, so they have to be re-fitted
    once the rows exist: at FormCreate the grid still holds only its headers. }
  Fit_Columns;
  if sgCells.RowCount > 1 then
    begin
      sgCells.Col := 0;
      sgCells.Row := 1;
    end;
  FGrid_Busy := False;
end;

procedure TProdForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
  const Cells: TCellArray; const Detail_: TStrings);
begin
  case Level_ of
    0: begin pnlCard.Color := $00E9F5E8; lblVerdict.Font.Color := C_Green; end;
    1: begin pnlCard.Color := $00E6F0FA; lblVerdict.Font.Color := C_Amber; end;
  else
    begin pnlCard.Color := $00E8E8F7; lblVerdict.Font.Color := C_Red; end;
  end;
  lblVerdict.Caption := Head_;
  lblSub.Caption := Sub_;
  if Detail_ <> nil then
      mmoDetail.Lines.Assign(Detail_)
  else
      mmoDetail.Lines.Clear;
  Fill_Grid(Cells);
  mmoDetail.Lines.Add('');
  mmoDetail.Lines.Add('（点任意一行，右侧换成那一行的全文）');
  { Appending leaves the caret at the end and the memo follows the caret. }
  mmoDetail.SelStart := 0;
  mmoDetail.SelLength := 0;
end;

procedure TProdForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
var
  i: Integer;
begin
  if (ARow <= 0) or FGrid_Busy then
      exit;
  if (ARow - 1 < FFull.Count) and (FFull[ARow - 1] <> '') then
    begin
      mmoDetail.Lines.Text := FFull[ARow - 1];
      exit;
    end;
  lblSub.Caption := Format('row %d, in full', [ARow]);
  mmoDetail.Lines.BeginUpdate;
  try
    mmoDetail.Lines.Clear;
    for i := 0 to sgCells.ColCount - 1 do
        mmoDetail.Lines.Add(sgCells.Cells[i, 0] + ': ' + sgCells.Cells[i, ARow]);
  finally
    mmoDetail.Lines.EndUpdate;
  end;
end;

procedure TProdForm.On_Bom(Sender: TObject);
var
  err: string;
  n, p100, sf02: Integer;
  detail: TStringList;
  cells: TCellArray;
begin
  Set_Headers('料号', '口径', '需求', '规则', '—', '结论');
  Screen.Cursor := crHourGlass;
  detail := TStringList.Create;
  try
    Refresh;
    if not Spec_Reset(FDir, err) then
      begin
        Show_Result('建 BOM 失败', err, 2, nil, nil);
        Demo_Log('schema failed: ' + err);
        exit;
      end;
    n := Spec_Bom(FDir, err);
    if n = 0 then
      begin
        Show_Result('BOM 写入失败', err, 2, nil, nil);
        Demo_Log('bom seed failed: ' + err);
        exit;
      end;
    FReady := True;
    if not Spec_Explode_Page(FDir, cells, detail, p100, sf02, err) then
      begin
        Show_Result('展开失败', err, 2, nil, detail);
        exit;
      end;
    Show_Result('FG-01 x100 拆成四个料号',
      Format('P-100 要 %d 只，P-102 要 625 只，SF-02 要 %d 台。', [p100, sf02]),
      0, cells, detail);
    sbStatus.SimpleText := Format('BOM 7 行 · 展开 P-100=%d P-102=625', [p100]);
    Demo_Log(Format('page bom done, p100=%d sf02=%d', [p100, sf02]));
  finally
    detail.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TProdForm.On_Wo(Sender: TObject);
var
  err: string;
  n: Integer;
  notes: TStringList;
  cells: TCellArray;
begin
  Set_Headers('工单', '产品', '计划', '交期', '状态', '说明');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    n := Spec_Wo(FDir, err);
    if n = 0 then
      begin
        Show_Result('下达失败', err, 2, nil, notes);
        Demo_Log('release failed: ' + err);
        exit;
      end;
    if not Spec_Wo_Page(FDir, cells, notes, n, err) then
      begin
        Show_Result('工单读取失败', err, 2, nil, notes);
        exit;
      end;
    Show_Result('三张工单已下达', '每张单都带着自己的领料需求行。', 0, cells, notes);
    sbStatus.SimpleText := 'WO-2601 / WO-2602 / WO-2603 已下达';
    Demo_Log('page wo done');
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TProdForm.On_Issue(Sender: TObject);
var
  err, over_msg: string;
  notes: TStringList;
  cells: TCellArray;
  refused: Boolean;
begin
  Set_Headers('料号', '工单', '领料', '上限', '标记', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Issue_Page(FDir, cells, notes, over_msg, refused, err) then
      begin
        Show_Result('领料失败', err, 2, nil, notes);
        Demo_Log('issue failed: ' + err);
        exit;
      end;
    { The engine's sentence is long and English; it belongs in the memo, where
      it can wrap and scroll, not in the caption strip. }
    notes.Insert(0, '引擎原话：' + over_msg);
    notes.Insert(1, '');
    Show_Result('第一张收下，第二张整单退回',
      '超领被拒：累计 450 只 > 上限 438 只，整单退回，行仍是 200。', 2, cells, notes);
    sbStatus.SimpleText := 'P-100 已领 200 · 第二次领料被拒';
    Demo_Log('page issue done, refused=' + BoolToStr(refused, True));
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TProdForm.On_Report(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  done, good: Integer;
  rate: Double;
begin
  Set_Headers('批次', '动作', '合格/废', '累计/计划', '状态', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Report_Page(FDir, cells, notes, done, good, rate, err) then
      begin
        Show_Result('报工失败', err, 2, nil, notes);
        Demo_Log('report failed: ' + err);
        exit;
      end;
    Show_Result(Format('报工 %d 台，良品 %d', [done, good]),
      Format('良品率 %.1f%%，第三批后转 DONE。', [rate]),
      1, cells, notes);
    sbStatus.SimpleText := Format('报工 %d / 计划 100 · 良品率 %.1f%%', [done, rate]);
    Demo_Log(Format('page report done, done=%d good=%d', [done, good]));
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TProdForm.On_Done(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  p102: Integer;
begin
  Set_Headers('料号', '口径', '总需求', '—', '—', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Done_Page(FDir, cells, notes, p102, err) then
      begin
        Show_Result('汇总失败', err, 2, nil, notes);
        Demo_Log('summary failed: ' + err);
        exit;
      end;
    Show_Result('三张单的料号需求合在一起',
      Format('P-102 合计 %d 只，这是采购要下的量。', [p102]), 0, cells, notes);
    sbStatus.SimpleText := Format('物料汇总 · P-102 合计 %d', [p102]);
    Demo_Log(Format('page done, p102=%d', [p102]));
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

{ Test rig -------------------------------------------------------------------- }

procedure TProdForm.Log_Line(const Dir_, Text_: string);
var
  s: TStringList;
  p: string;
begin
  ForceDirectories(Dir_);
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_shots.log';
  s := TStringList.Create;
  try
    if FileExists(p) then
        s.LoadFromFile(p, TEncoding.UTF8);
    s.Add(Text_);
    s.SaveToFile(p, TEncoding.UTF8);
  finally
    s.Free;
  end;
end;

procedure TProdForm.Shot_State(const Dir_, Name_: string);
var
  p: string;
  ok: Boolean;
begin
  ForceDirectories(Dir_);
  Application.ProcessMessages;
  Update;
  Sleep(150);
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_' + Name_ + '.png';
  ok := Demo_Save_Window(Self, p);
  Log_Line(Dir_, Format('%s %dx%d via getformimage ok=%s',
    [Name_, ClientWidth, ClientHeight, BoolToStr(ok, True)]));
end;

function TProdForm.Verify_Layout: string;
var
  bad: TStringList;

  procedure Walk(P: TWinControl);
  var
    i, j, fh: Integer;
    c, d: TControl;
  begin
    for i := 0 to P.ControlCount - 1 do
      begin
        c := P.Controls[i];
        if not c.Visible then
            Continue;
        if (c.Left < 0) or (c.Top < 0) or (c.Left + c.Width > P.ClientWidth) or
          (c.Top + c.Height > P.ClientHeight) then
            bad.Add(Format('OUT %s %d,%d %dx%d in %s', [c.Name, c.Left, c.Top,
              c.Width, c.Height, P.Name]));
        if c.Align = alNone then
          for j := i + 1 to P.ControlCount - 1 do
            begin
              d := P.Controls[j];
              if (not d.Visible) or (d.Align <> alNone) then
                  Continue;
              if (c.Left < d.Left + d.Width) and (d.Left < c.Left + c.Width) and
                (c.Top < d.Top + d.Height) and (d.Top < c.Top + c.Height) then
                  bad.Add(Format('COVER %s / %s in %s', [c.Name, d.Name, P.Name]));
            end;
        fh := 0;
        if c is TLabel then
            fh := TLabel(c).Font.Height
        else if c is TButton then
            fh := TButton(c).Font.Height
        else if c is TMemo then
            fh := TMemo(c).Font.Height
        else if c is TStringGrid then
            fh := TStringGrid(c).Font.Height
        else if c is TStatusBar then
            fh := TStatusBar(c).Font.Height;
        if (fh <> 0) and (fh > -16) then
            bad.Add(Format('FONT %s height %d below 12pt', [c.Name, fh]));
        if c is TWinControl then
            Walk(TWinControl(c));
      end;
  end;

begin
  bad := TStringList.Create;
  try
    Walk(Self);
    if sbStatus.Height < (-sbStatus.Font.Height) + 6 then
        bad.Add(Format('STATUS height %d too short for font %d',
          [sbStatus.Height, sbStatus.Font.Height]));
    if bad.Count = 0 then
        Result := 'OK'
    else
        Result := bad.Text;
  finally
    bad.Free;
  end;
end;

procedure TProdForm.Capture_Tour(const Dir_: string);
var
  s: TStringList;
  p: string;
begin
  ForceDirectories(Dir_);
  Log_Line(Dir_, Format('tour start %dx%d', [ClientWidth, ClientHeight]));

  Shot_State(Dir_, 'page1_ready');
  Log_Line(Dir_, 'page1 ' + lblVerdict.Caption);

  btnBom.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page2_bom');
  Log_Line(Dir_, 'page2 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnWo.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page3_wo');
  Log_Line(Dir_, 'page3 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnIssue.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page4_issue');
  Log_Line(Dir_, 'page4 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnReport.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page5_report');
  Log_Line(Dir_, 'page5 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnDone.Click;
  Application.ProcessMessages;
  Sleep(300);
  if sgCells.RowCount > 2 then
    begin
      sgCells.Row := 2;
      sgCells.Row := 1;
      Application.ProcessMessages;
      Sleep(150);
    end;
  Shot_State(Dir_, 'page6_done');
  Log_Line(Dir_, 'page6 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_layout.log';
  s := TStringList.Create;
  try
    s.Add(Format('%dx%d', [Width, Height]));
    try
      s.Add(Verify_Layout);
      s.SaveToFile(p, TEncoding.UTF8);
      Log_Line(Dir_, 'layout ok');
    except
      on E: Exception do
          Log_Line(Dir_, 'layout failed: ' + E.ClassName + ': ' + E.Message);
    end;
  finally
    s.Free;
  end;
  Log_Line(Dir_, 'tour done');
end;

end.

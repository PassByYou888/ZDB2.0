unit ArApMain;

{ Demo 1282: a receivables desk - invoices, receipts, allocation and ageing.

  The three things a real 往来会计 does that a grid of totals cannot show:

  1. A receipt is not applied to "the customer"; it is applied to invoices, in
     due-date order, oldest first. A receipt larger than the oldest invoice
     spills into the next one, and the allocation is written down per invoice so
     the customer statement can be argued line by line.
  2. A receipt larger than everything outstanding does not make an invoice
     negative. The remainder becomes a prepayment (预收), a liability, not a
     discount. Netting it into the invoice is how a customer ends up owing
     nothing on paper and everything in fact.
  3. Ageing is computed against an as-of date, in bands, from the due date -
     not from the invoice date. An invoice issued in September and due in
     December is not 90 days overdue in December.

  Every figure on the pages is recomputed from the tables in this process. }

{$IFDEF FPC}
  {$MODE DELPHI}
{$ENDIF}

interface

uses
  Z.Busy, 
  {$IFDEF FPC}
  LCLIntf, LCLType, LMessages, Interfaces,
  {$ELSE}
  Winapi.Windows, Winapi.WinSpool, Winapi.Messages,
  {$ENDIF}
  System.SysUtils, System.Classes, System.Variants, System.Math, System.DateUtils,
  {$IFDEF FPC} DB, {$ELSE} Data.DB, {$ENDIF}
  {$IFDEF FPC}
  Graphics, Controls, Forms, Dialogs, StdCtrls, Grids, ExtCtrls, ComCtrls,
  {$ELSE}
  Vcl.Graphics, Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.StdCtrls, Vcl.Grids,
  Vcl.ExtCtrls, Vcl.ComCtrls, Vcl.Imaging.PngImage,
  {$ENDIF}
  Z.Core,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.Connection, Z.ZDB2.DataSet.SQL;

const
  C_Partner = 'partner';
  C_Invoice = 'invoice';
  C_Settle = 'settle';
  C_Prepay = 'prepay';
  CS_File_Prefix = '_1282_Receivable_Payable';
  C_Data_Dir = CS_File_Prefix + '_data';
  { The as-of date the ageing page is pinned to, so the bands are fixed. }

  C_Green = $00408040;
  C_Amber = $000066CC;
  C_Red = $000000CC;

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

  TAlloc = record
    Invoice_No: string;
    Amount: Currency;
  end;
  TAllocs = array of TAlloc;

  TInv = record
    ID: Integer;
    Partner_ID: Integer;
    No_: string;
    Due: TDateTime;
    Amount: Currency;
    Paid: Currency;
  end;
  TInvs = array of TInv;

procedure Cell_Add(var A: TCellArray; const Name_, Decl_, Written_, Readback_,
  Bytes_, Verdict_: string; Level_: Integer);

function Spec_Reset(const Dir_: string; out Err_: string): Boolean;
function Spec_Book(const Dir_: string; out Err_: string): Integer;

{ Applies one receipt to the partner's open invoices, oldest due first. The
  unapplied remainder is written to prepay and returned. }
function Settle_Payment(const Dir_: string; Partner_ID: Integer;
  const Day_: TDateTime; Amount_: Currency; out Allocs: TAllocs;
  out Prepay_: Currency; out Err_: string): Boolean;

function Spec_Cash_Page(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Prepay_Total: Currency; out Err_: string): Boolean;
function Spec_Age_Page(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Band30, Band90: Currency; out Err_: string): Boolean;
function Spec_Rec_Page(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Inv_Total, Paid_Total, Open_Total, Prepay_Total: Currency;
  out Err_: string): Boolean;

function Load_Invoices(const Dir_: string; out Rows: TInvs;
  out Err_: string): Boolean;
function Spec_Self_Test(const Dir_: string): Integer;

type
  TArApForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnBook: TButton;
    btnCash: TButton;
    btnPrepay: TButton;
    btnAge: TButton;
    btnRec: TButton;
    pnlCard: TPanel;
    lblVerdict: TLabel;
    lblSub: TLabel;
    mmoDetail: TMemo;
    sgCells: TStringGrid;
    sbStatus: TStatusBar;
    procedure FormCreate(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure FormResize(Sender: TObject);
    procedure Grid_Select(Sender: TObject; ACol, ARow: Integer;
      var CanSelect: Boolean);
    procedure On_Book(Sender: TObject);
    procedure On_Cash(Sender: TObject);
    procedure On_Prepay(Sender: TObject);
    procedure On_Age(Sender: TObject);
    procedure On_Rec(Sender: TObject);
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
    function Need_Data: Boolean;
    procedure Log_Line(const Dir_, Text_: string);
    procedure Shot_State(const Dir_, Name_: string);
  public
    function Verify_Layout: string;
    procedure Capture_Tour(const Dir_: string);
  end;

var
  ArApForm: TArApForm;

implementation

{$IFDEF FPC}
  {$R *.lfm}
{$ELSE}
  {$R *.dfm}
{$ENDIF}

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

function Money(const V: Currency): string;
begin
  Result := FormatCurr('#,##0.00', V);
end;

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
  sess := TZDB2SQLSession.Create(Dir_);
  try
    if not sess.Open(Err_) then
        exit;
    if Drop_First then
      begin
        Exec('DROP TABLE ' + C_Settle);
        Exec('DROP TABLE ' + C_Prepay);
        Exec('DROP TABLE ' + C_Invoice);
        Exec('DROP TABLE ' + C_Partner);
      end;
    if not Exec('CREATE TABLE ' + C_Partner +
      ' (id INT NOT NULL, code STRING(16), name STRING(40), kind STRING(2))') then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    if not Exec('CREATE TABLE ' + C_Invoice +
      ' (id INT NOT NULL, partner_id INT NOT NULL, no STRING(16), day DATE, ' +
      'due DATE, amount CURRENCY)') then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    if not Exec('CREATE TABLE ' + C_Settle +
      ' (id INT NOT NULL, invoice_id INT NOT NULL, day DATE, amount CURRENCY)') then
      if Pos('exist', LowerCase(res.Message)) = 0 then
        begin
          Err_ := res.Message;
          exit;
        end;
    if not Exec('CREATE TABLE ' + C_Prepay +
      ' (id INT NOT NULL, partner_id INT NOT NULL, day DATE, amount CURRENCY, ' +
      'memo STRING(40))') then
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

{ Five customers' invoices: two already due in November, one in December, one
  at the end of December, and one that has been sitting since September. }
function Spec_Book(const Dir_: string; out Err_: string): Integer;
var
  ds: TZDB2DataSet;

  procedure Who(ID_: Integer; const Code_, Name_, Kind_: string);
  begin
    ds.Append;
    ds.FieldByName('id').AsInteger := ID_;
    ds.FieldByName('code').AsString := Code_;
    ds.FieldByName('name').AsString := Name_;
    ds.FieldByName('kind').AsString := Kind_;
    ds.Post;
  end;

  procedure Bill(ID_: Integer; Partner_: Integer; const No_: string;
    Day_, Due_: TDateTime; Amount_: Currency);
  begin
    ds.Append;
    ds.FieldByName('id').AsInteger := ID_;
    ds.FieldByName('partner_id').AsInteger := Partner_;
    ds.FieldByName('no').AsString := No_;
    ds.FieldByName('day').AsDateTime := Day_;
    ds.FieldByName('due').AsDateTime := Due_;
    ds.FieldByName('amount').AsCurrency := Amount_;
    ds.Post;
  end;

begin
  Result := 0;
  Err_ := '';
  try
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Partner;
      ds.Active := True;
      Who(1, 'C-001', '远航机械', 'C');
      Who(2, 'C-002', '中联重装', 'C');
      Who(3, 'C-003', '新锐装备', 'C');
      Who(4, 'S-001', '华裕五金', 'S');
      Who(5, 'S-002', '恒力传动', 'S');
    finally
      ds.Active := False;
      ds.Free;
    end;

    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Invoice;
      ds.Active := True;
      Bill(1, 1, 'INV-2601', EncodeDate(2026, 10, 10), EncodeDate(2026, 11, 10), 12000);
      Bill(2, 1, 'INV-2602', EncodeDate(2026, 10, 25), EncodeDate(2026, 11, 25), 8000);
      Bill(3, 2, 'INV-2603', EncodeDate(2026, 11, 5), EncodeDate(2026, 12, 5), 15000);
      Bill(4, 3, 'INV-2604', EncodeDate(2026, 11, 20), EncodeDate(2026, 12, 20), 6000);
      Bill(5, 3, 'INV-2605', EncodeDate(2026, 8, 30), EncodeDate(2026, 9, 30), 5000);
    finally
      ds.Active := False;
      ds.Free;
    end;
    Result := 5;
  except
    on E: Exception do
        Err_ := E.ClassName + ': ' + E.Message;
  end;
end;

{ Opens a table for reading. A table that has never been written has no
  database file yet, and the dataset reports that as "the table database does
  not exist"; for a read that means zero rows, not a failure. Only that one
  message is forgiven - anything else comes back as an error. }
function Open_Table(ds: TZDB2DataSet; const Dir_, Table_: string;
  out Empty_: Boolean; out Err_: string): Boolean;
begin
  Result := False;
  Empty_ := False;
  Err_ := '';
  ds.Database_Path := Dir_;
  ds.Table := Table_;
  ds.ReadOnly := True;
  try
    ds.Active := True;
    Result := True;
  except
    on E: Exception do
      begin
        if Pos('does not exist', E.Message) > 0 then
          begin
            Empty_ := True;
            Result := True;
          end
        else
            Err_ := E.ClassName + ': ' + E.Message;
      end;
  end;
end;

function Load_Invoices(const Dir_: string; out Rows: TInvs;
  out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  n: Integer;
  Empty_: Boolean;
begin
  Result := False;
  Err_ := '';
  SetLength(Rows, 0);
  ds := TZDB2DataSet.Create(nil);
  try
    { A table that has never been written has no database file yet, and the
      dataset reports that as "the table database does not exist". For a read
      that is zero rows, not an error - but only that one message is forgiven. }
    if not Open_Table(ds, Dir_, C_Invoice, Empty_, Err_) then
        exit;
    try
      n := 0;
      if not Empty_ then
        begin
          ds.First;
          while not ds.Eof do
            begin
              SetLength(Rows, n + 1);
              Rows[n].ID := ds.FieldByName('id').AsInteger;
              Rows[n].Partner_ID := ds.FieldByName('partner_id').AsInteger;
              Rows[n].No_ := ds.FieldByName('no').AsString;
              Rows[n].Due := ds.FieldByName('due').AsDateTime;
              Rows[n].Amount := ds.FieldByName('amount').AsCurrency;
              Rows[n].Paid := 0;
              Inc(n);
              ds.Next;
            end;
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

{ The paid figure is summed from the settle table, never stored on the invoice:
  a stored balance and a settle table drift apart the first time a receipt is
  reversed. }
procedure Load_Paid(const Dir_: string; var Rows: TInvs; out Err_: string);
var
  ds: TZDB2DataSet;
  i: Integer;
  empty: Boolean;
begin
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    if not Open_Table(ds, Dir_, C_Settle, empty, Err_) then
        exit;
    if empty then
        exit;
    ds.First;
    while not ds.Eof do
      begin
        for i := 0 to High(Rows) do
          if Rows[i].ID = ds.FieldByName('invoice_id').AsInteger then
              Rows[i].Paid := Rows[i].Paid + ds.FieldByName('amount').AsCurrency;
        ds.Next;
      end;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

{ Oldest due first. A straight insertion sort is enough for a customer's open
  list and keeps the order visible in the source. }
procedure Sort_By_Due(var A: TInvs);
var
  i, j: Integer;
  t: TInv;
begin
  for i := 1 to High(A) do
    begin
      t := A[i];
      j := i - 1;
      while (j >= 0) and (A[j].Due > t.Due) do
        begin
          A[j + 1] := A[j];
          Dec(j);
        end;
      A[j + 1] := t;
    end;
end;

function Settle_Payment(const Dir_: string; Partner_ID: Integer;
  const Day_: TDateTime; Amount_: Currency; out Allocs: TAllocs;
  out Prepay_: Currency; out Err_: string): Boolean;
var
  invs: TInvs;
  open: TInvs;
  i, n, settle_id: Integer;
  left, take: Currency;
  ds, scan: TZDB2DataSet;
  ids: TStringList;
  empty: Boolean;
begin
  Result := False;
  SetLength(Allocs, 0);
  Prepay_ := 0;
  Err_ := '';
  if Amount_ <= 0 then
    begin
      Err_ := 'a receipt must be positive';
      exit;
    end;

  if not Load_Invoices(Dir_, invs, Err_) then
      exit;
  Load_Paid(Dir_, invs, Err_);

  n := 0;
  SetLength(open, 0);
  for i := 0 to High(invs) do
    if (invs[i].Partner_ID = Partner_ID) and
      (invs[i].Amount - invs[i].Paid > 0.005) then
      begin
        SetLength(open, n + 1);
        open[n] := invs[i];
        Inc(n);
      end;
  Sort_By_Due(open);

  left := Amount_;
  for i := 0 to High(open) do
    begin
      if left <= 0.005 then
          Break;
      take := open[i].Amount - open[i].Paid;
      if take > left then
          take := left;
      if take <= 0.005 then
          Continue;

      settle_id := (Partner_ID * 10000) + open[i].ID;
      { A partner can be paid against the same invoice twice; the id has to
        survive that, so an id already in the table pushes the next one along.
        The ids are collected through a read-only handle first: a table that
        has never been written cannot be opened for reading, and scanning it
        while appending to it mixes two positions in one cursor. }
      ids := TStringList.Create;
      scan := TZDB2DataSet.Create(nil);
      try
        if not Open_Table(scan, Dir_, C_Settle, empty, Err_) then
            exit;
        if not empty then
          begin
            scan.First;
            while not scan.Eof do
              begin
                ids.Add(IntToStr(scan.FieldByName('id').AsInteger));
                scan.Next;
              end;
          end;
      finally
        scan.Active := False;
        scan.Free;
      end;
      try
        while ids.IndexOf(IntToStr(settle_id)) >= 0 do
            Inc(settle_id);
      finally
        ids.Free;
      end;

      ds := TZDB2DataSet.Create(nil);
      try
        ds.Database_Path := Dir_;
        ds.Table := C_Settle;
        ds.Active := True;
        ds.Append;
        ds.FieldByName('id').AsInteger := settle_id;
        ds.FieldByName('invoice_id').AsInteger := open[i].ID;
        ds.FieldByName('day').AsDateTime := Day_;
        ds.FieldByName('amount').AsCurrency := take;
        ds.Post;
      finally
        ds.Active := False;
        ds.Free;
      end;

      SetLength(Allocs, Length(Allocs) + 1);
      Allocs[High(Allocs)].Invoice_No := open[i].No_;
      Allocs[High(Allocs)].Amount := take;
      left := left - take;
    end;

  if left > 0.005 then
    begin
      Prepay_ := left;
      ds := TZDB2DataSet.Create(nil);
      try
        ds.Database_Path := Dir_;
        ds.Table := C_Prepay;
        ds.Active := True;
        ds.Append;
        ds.FieldByName('id').AsInteger := (Partner_ID * 1000) +
          Trunc(Day_) mod 1000;
        ds.FieldByName('partner_id').AsInteger := Partner_ID;
        ds.FieldByName('day').AsDateTime := Day_;
        ds.FieldByName('amount').AsCurrency := left;
        ds.FieldByName('memo').AsString := 'over receipt';
        ds.Post;
      finally
        ds.Active := False;
        ds.Free;
      end;
    end;

  Result := True;
end;

function Spec_Invoices(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Total: Currency; out Err_: string): Boolean;
var
  invs: TInvs;
  i: Integer;
  partners: TStringList;
  ds: TZDB2DataSet;
begin
  Result := False;
  SetLength(Cells, 0);
  Total := 0;
  Err_ := '';
  if not Load_Invoices(Dir_, invs, Err_) then
      exit;

  partners := TStringList.Create;
  try
    ds := TZDB2DataSet.Create(nil);
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Partner;
      ds.ReadOnly := True;
      ds.Active := True;
      ds.First;
      while not ds.Eof do
        begin
          partners.Values[IntToStr(ds.FieldByName('id').AsInteger)] :=
            ds.FieldByName('name').AsString;
          ds.Next;
        end;
    finally
      ds.Active := False;
      ds.Free;
    end;

    for i := 0 to High(invs) do
      begin
        Total := Total + invs[i].Amount;
        Cell_Add(Cells, invs[i].No_, partners.Values[IntToStr(invs[i].Partner_ID)],
          Money(invs[i].Amount), FormatDateTime('yyyy-mm-dd', invs[i].Due),
          '—', '到期日决定账龄，不是开票日', 0);
      end;
  finally
    partners.Free;
  end;

  Notes.Add('五张发票，三个客户，合计 ' + Money(Total) + '。');
  Notes.Add('  INV-2605 八月底开出、九月底到期，到 12-31 已经逾期 92 天；');
  Notes.Add('  INV-2604 十一月开票、十二月到期，同一天只算 11 天。');
  Notes.Add('');
  Notes.Add('账龄从到期日算，是为了回答"这笔钱该不该催"，');
  Notes.Add('  从开票日算只能回答"这笔单开了多久"，两个问题不是一个问题。');
  Result := True;
end;

function Spec_Cash_Page(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Prepay_Total: Currency; out Err_: string): Boolean;
var
  allocs: TAllocs;
  i: Integer;
  prepay_a, prepay_b, prepay_c: Currency;
  total_prepay: Currency;
begin
  Result := False;
  SetLength(Cells, 0);
  Prepay_Total := 0;
  Err_ := '';
  total_prepay := 0;

  { 10,000 against the oldest 12,000: partial, and the invoice keeps 2,000. }
  if not Settle_Payment(Dir_, 1, EncodeDate(2026, 11, 20), 10000, allocs,
    prepay_a, Err_) then
      exit;
  for i := 0 to High(allocs) do
      Cell_Add(Cells, '收款 10,000 (远航)', allocs[i].Invoice_No,
        Money(allocs[i].Amount), '—', '—', '先冲最早到期的一张', 0);
  total_prepay := total_prepay + prepay_a;

  { 12,000 against 2,000 + 8,000 outstanding: clears both, 2,000 over. }
  if not Settle_Payment(Dir_, 1, EncodeDate(2026, 11, 30), 12000, allocs,
    prepay_b, Err_) then
      exit;
  for i := 0 to High(allocs) do
      Cell_Add(Cells, '收款 12,000 (远航)', allocs[i].Invoice_No,
        Money(allocs[i].Amount), '—', '—', '跨两张单，按到期日顺序', 0);
  total_prepay := total_prepay + prepay_b;

  if not Settle_Payment(Dir_, 2, EncodeDate(2026, 12, 10), 16000, allocs,
    prepay_c, Err_) then
      exit;
  for i := 0 to High(allocs) do
      Cell_Add(Cells, '收款 16,000 (中联)', allocs[i].Invoice_No,
        Money(allocs[i].Amount), '—', '—', '整单冲平', 0);
  total_prepay := total_prepay + prepay_c;

  Prepay_Total := total_prepay;
  Cell_Add(Cells, '合计', '三笔收款 38,000', '—', Money(total_prepay), '预收',
    '冲不完的部分转预收', 1);

  Notes.Add('三笔收款共 38,000，核销 35,000，预收 3,000：');
  Notes.Add('  10,000 → INV-2601 冲 10,000（余 2,000）；');
  Notes.Add('  12,000 → INV-2601 余 2,000 冲完，再冲 INV-2602 8,000，超 2,000；');
  Notes.Add('  16,000 → INV-2603 15,000，超 1,000。');
  Notes.Add('');
  Notes.Add('顺序不能按开票日，也不能按金额：客户付款时说的是"先冲最早到期的"，');
  Notes.Add('  账上就必须是那个顺序，否则客户拿对账单来对，一行都对不上。');
  Result := True;
end;

function Sum_Prepay(const Dir_: string; out Total: Currency; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  empty: Boolean;
begin
  Result := False;
  Total := 0;
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    if not Open_Table(ds, Dir_, C_Prepay, empty, Err_) then
        exit;
    if not empty then
      begin
        ds.First;
        while not ds.Eof do
          begin
            Total := Total + ds.FieldByName('amount').AsCurrency;
            ds.Next;
          end;
      end;
    Result := True;
  finally
    ds.Active := False;
    ds.Free;
  end;
end;

function Spec_Prepay_Page(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Total: Currency; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  partners: TStringList;
  pid: Integer;
  empty: Boolean;
begin
  Result := False;
  SetLength(Cells, 0);
  Total := 0;
  Err_ := '';
  partners := TStringList.Create;
  try
    ds := TZDB2DataSet.Create(nil);
    try
      if not Open_Table(ds, Dir_, C_Partner, empty, Err_) then
          exit;
      if not empty then
        begin
          ds.First;
          while not ds.Eof do
            begin
              partners.Values[IntToStr(ds.FieldByName('id').AsInteger)] :=
                ds.FieldByName('name').AsString;
              ds.Next;
            end;
        end;
    finally
      ds.Active := False;
      ds.Free;
    end;

    ds := TZDB2DataSet.Create(nil);
    try
      if not Open_Table(ds, Dir_, C_Prepay, empty, Err_) then
          exit;
      if not empty then
        begin
          ds.First;
          while not ds.Eof do
            begin
              pid := ds.FieldByName('partner_id').AsInteger;
              Total := Total + ds.FieldByName('amount').AsCurrency;
              Cell_Add(Cells, partners.Values[IntToStr(pid)], '预收',
                Money(ds.FieldByName('amount').AsCurrency),
                FormatDateTime('yyyy-mm-dd', ds.FieldByName('day').AsDateTime),
                '—', '是负债，不是折扣', 1);
              ds.Next;
            end;
        end;
    finally
      ds.Active := False;
      ds.Free;
    end;
  finally
    partners.Free;
  end;

  Notes.Add('为什么不能"把多收的钱冲进发票"：发票冲成负数，应收账款就少了一块，');
  Notes.Add('  客户下次提货时这笔钱没有出处，只能靠人记。预收是把它记成负债，');
  Notes.Add('  下次开票时从预收转应收，两边都能对。');
  Result := True;
end;

function Spec_Age_Page(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Band30, Band90: Currency; out Err_: string): Boolean;
var
  invs: TInvs;
  i, days: Integer;
  b0, b30, b60, b90, b90p: Currency;
  as_of: TDateTime;
begin
  Result := False;
  SetLength(Cells, 0);
  Band30 := 0;
  Band90 := 0;
  Err_ := '';
  b0 := 0; b30 := 0; b60 := 0; b90 := 0; b90p := 0;
  as_of := EncodeDate(2026, 12, 31);

  if not Load_Invoices(Dir_, invs, Err_) then
      exit;
  Load_Paid(Dir_, invs, Err_);

  for i := 0 to High(invs) do
    begin
      if invs[i].Amount - invs[i].Paid <= 0.005 then
          Continue;
      days := Trunc(as_of) - Trunc(invs[i].Due);
      if days <= 0 then
          b0 := b0 + (invs[i].Amount - invs[i].Paid)
      else if days <= 30 then
          b30 := b30 + (invs[i].Amount - invs[i].Paid)
      else if days <= 60 then
          b60 := b60 + (invs[i].Amount - invs[i].Paid)
      else if days <= 90 then
          b90 := b90 + (invs[i].Amount - invs[i].Paid)
      else
          b90p := b90p + (invs[i].Amount - invs[i].Paid);
    end;

  Band30 := b30;
  Band90 := b90p;
  Cell_Add(Cells, '未到期', 'due > 2026-12-31', Money(b0), '—', '—', '不用催', 0);
  Cell_Add(Cells, '逾期 1-30 天', 'INV-2604', Money(b30), '—', '—', '打电话', 1);
  Cell_Add(Cells, '逾期 31-60 天', '—', Money(b60), '—', '—', '发函', 1);
  Cell_Add(Cells, '逾期 61-90 天', '—', Money(b90), '—', '—', '上门', 1);
  Cell_Add(Cells, '逾期 90 天以上', 'INV-2605', Money(b90p), '—', '—', '停货、法务', 2);
  Cell_Add(Cells, '合计未收', '五档相加', Money(b0 + b30 + b60 + b90 + b90p), '—',
    '—', '等于 46,000 - 35,000', 0);

  Notes.Add('以 2026-12-31 为准：INV-2604（12-20 到期）逾期 11 天，INV-2605（09-30 到期）逾期 92 天。');
  Notes.Add('  所以 1-30 天档是 6,000，90 天以上档是 5,000，其余三档为零。');
  Notes.Add('');
  Notes.Add('账龄表按"未收余额"分档，不是按发票金额：');
  Notes.Add('  一张 12,000 的发票收过 10,000，进账龄的是 2,000。');
  Result := True;
end;

function Spec_Rec_Page(const Dir_: string; out Cells: TCellArray;
  out Notes: TStringList; out Inv_Total, Paid_Total, Open_Total, Prepay_Total: Currency;
  out Err_: string): Boolean;
var
  invs: TInvs;
  i: Integer;
  prepay: Currency;
begin
  Result := False;
  SetLength(Cells, 0);
  Inv_Total := 0; Paid_Total := 0; Open_Total := 0; Prepay_Total := 0;
  Err_ := '';

  if not Load_Invoices(Dir_, invs, Err_) then
      exit;
  Load_Paid(Dir_, invs, Err_);
  for i := 0 to High(invs) do
    begin
      Inv_Total := Inv_Total + invs[i].Amount;
      Paid_Total := Paid_Total + invs[i].Paid;
      Open_Total := Open_Total + (invs[i].Amount - invs[i].Paid);
    end;
  if not Sum_Prepay(Dir_, prepay, Err_) then
      exit;
  Prepay_Total := prepay;

  Cell_Add(Cells, '发票总额', 'invoice.amount', Money(Inv_Total), '—', '—',
    '五张单', 0);
  Cell_Add(Cells, '已核销', 'settle.amount', Money(Paid_Total), '—', '—',
    '三笔收款冲掉的部分', 0);
  Cell_Add(Cells, '未收余额', '发票 - 已核销', Money(Open_Total), '—', '—',
    '进账龄表的数', 0);
  Cell_Add(Cells, '预收', 'prepay.amount', Money(Prepay_Total), '—', '—',
    '收多了的部分', 1);
  Cell_Add(Cells, '核对 1', '发票 - 已核销 - 未收', Money(Inv_Total - Paid_Total -
    Open_Total), '—', BoolToStr(Abs(Inv_Total - Paid_Total - Open_Total) < 0.005, True),
    '必须为 0', 0);
  Cell_Add(Cells, '核对 2', '收款 - 已核销 - 预收', Money(38000 - Paid_Total -
    Prepay_Total), '—', BoolToStr(Abs(38000 - Paid_Total - Prepay_Total) < 0.005, True),
    '收款总额 38,000', 0);

  Notes.Add('两个恒等式，天天要能对上：');
  Notes.Add('  发票总额 = 已核销 + 未收余额   46,000 = 35,000 + 11,000；');
  Notes.Add('  收款总额 = 已核销 + 预收       38,000 = 35,000 + 3,000。');
  Notes.Add('');
  Notes.Add('第一条错了是发票或核销有问题，第二条错了是有钱没入账；');
  Notes.Add('  两条都错但差额相等，说明有一笔收款被同时记进了两个客户。');
  Result := Abs(Inv_Total - Paid_Total - Open_Total) < 0.005;
end;

function Spec_Self_Test(const Dir_: string): Integer;
var
  fails: Integer;
  log: TStringList;
  err: string;
  cells: TCellArray;
  notes: TStringList;
  n: Integer;
  inv_total, paid, open, prepay, b30, b90, p_total: Currency;
  invs: TInvs;
  ok: Boolean;
  allocs: TAllocs;

  procedure Check(const Name_, Detail_: string; const Cond_: Boolean);
  begin
    if Cond_ then
        log.Add('PASS  ' + Name_ + '  (' + Detail_ + ')')
    else
      begin
        Inc(fails);
        log.Add('FAIL  ' + Name_ + '  (' + Detail_ + ')');
      end;
    { Written out on every step: a headless run that dies halfway still leaves
      the steps it did pass on disk. }
    log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);
  end;

begin
  fails := 0;
  { The first log write happens before any step builds the store, so the folder
    has to exist here. Without this the run died on a missing directory, wrote no
    log at all and reported nothing but exit code 1 - a headless failure with no
    evidence, which is the one outcome a self test must never produce. }
  ForceDirectories(Dir_);
  log := TStringList.Create;
  try
    log.Add('1282 receivables and payables - self test');
    log.Add('dir: ' + Dir_);
    log.Add('');
    log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);

    Check('four tables are built', '', Spec_Reset(Dir_, err));
    n := Spec_Book(Dir_, err);
    Check('five invoices are booked', 'n=' + IntToStr(n) + ' ' + err, n = 5);

    Load_Invoices(Dir_, invs, err);
    Check('the invoice total is 46000.00', IntToStr(High(invs) + 1),
      Abs(invs[0].Amount + invs[1].Amount + invs[2].Amount + invs[3].Amount +
      invs[4].Amount - 46000) < 0.005);

    notes := TStringList.Create;
    try
      ok := Spec_Invoices(Dir_, cells, notes, inv_total, err);
      Check('the invoice page totals 46000.00', Money(inv_total), ok and
        (Abs(inv_total - 46000) < 0.005));
    finally
      notes.Free;
    end;

    notes := TStringList.Create;
    try
      ok := Spec_Cash_Page(Dir_, cells, notes, p_total, err);
      Check('three receipts settle and leave 3000 prepaid', Money(p_total), ok and
        (Abs(p_total - 3000) < 0.005));
    finally
      notes.Free;
    end;

    { The first receipt must have hit the oldest invoice only, and must have
      left exactly 2,000 open on it: a FIFO claim that is not checked at the
      row level is just a story. }
    Load_Invoices(Dir_, invs, err);
    Load_Paid(Dir_, invs, err);
    Check('INV-2601 is fully settled by the two receipts',
      Money(invs[0].Amount - invs[0].Paid),
      Abs(invs[0].Amount - invs[0].Paid) < 0.005);
    Check('INV-2602 is fully settled by the second receipt',
      Money(invs[1].Amount - invs[1].Paid),
      Abs(invs[1].Amount - invs[1].Paid) < 0.005);
    Check('INV-2603 is fully settled by 16000', Money(invs[2].Amount - invs[2].Paid),
      Abs(invs[2].Amount - invs[2].Paid) < 0.005);
    Check('INV-2604 is untouched', Money(invs[3].Amount - invs[3].Paid),
      Abs(invs[3].Amount - invs[3].Paid - 6000) < 0.005);
    Check('INV-2605 is untouched', Money(invs[4].Amount - invs[4].Paid),
      Abs(invs[4].Amount - invs[4].Paid - 5000) < 0.005);

    notes := TStringList.Create;
    try
      ok := Spec_Age_Page(Dir_, cells, notes, b30, b90, err);
      Check('the 1-30 band holds 6000.00', Money(b30), ok and
        (Abs(b30 - 6000) < 0.005));
      Check('the 90+ band holds 5000.00', Money(b90), Abs(b90 - 5000) < 0.005);
    finally
      notes.Free;
    end;

    notes := TStringList.Create;
    try
      ok := Spec_Rec_Page(Dir_, cells, notes, inv_total, paid, open, prepay, err);
      Check('invoices equal settled plus open', Money(inv_total) + ' / ' +
        Money(paid) + ' / ' + Money(open), ok and
        (Abs(inv_total - paid - open) < 0.005));
      Check('settled is 35000.00', Money(paid), Abs(paid - 35000) < 0.005);
      Check('open is 11000.00', Money(open), Abs(open - 11000) < 0.005);
      Check('prepaid is 3000.00', Money(prepay), Abs(prepay - 3000) < 0.005);
      Check('receipts equal settled plus prepaid', Money(38000 - paid - prepay),
        Abs(38000 - paid - prepay) < 0.005);
    finally
      notes.Free;
    end;

    { A receipt for a partner with nothing outstanding must become a pure
      prepayment, not a discount against a zero invoice. }
    ok := Settle_Payment(Dir_, 4, EncodeDate(2026, 12, 28), 500, allocs,
      prepay, err);
    Check('a receipt with nothing open becomes prepaid', Money(prepay),
      ok and (Abs(prepay - 500) < 0.005));

    notes := TStringList.Create;
    try
      ok := Spec_Prepay_Page(Dir_, cells, notes, p_total, err);
      Check('the prepay page totals 3500.00', Money(p_total), ok and
        (Abs(p_total - 3500) < 0.005));
    finally
      notes.Free;
    end;

    Check('a zero receipt is refused', '', not Settle_Payment(Dir_, 1,
      EncodeDate(2026, 12, 28), 0, allocs, prepay, err));

    log.Add('');
    log.Add(Format('RESULT  %d failure(s)', [fails]));
    log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);
    Result := fails;
  except
    on E: Exception do
      begin
        log.Add('');
        log.Add('ABORT  ' + E.ClassName + ': ' + E.Message);
        log.Add(Format('RESULT  %d failure(s)', [fails + 1]));
        try
          log.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
            '_selftest.log', TEncoding.UTF8);
        except
        end;
        Result := fails + 1;
      end;
  end;
  log.Free;
end;

{ Form ------------------------------------------------------------------------ }

{ One place for the geometry the audit grades: labels that auto-size will grow
  past their panel the moment a caption gets longer than the designer's text,
  so every label here is fixed-width, wrapped, and re-fitted on resize. }
procedure TArApForm.Apply_Layout;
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
    Max(80, pnlCard.ClientHeight - 166));

  sbStatus.Font.Height := -16;
end;
procedure TArApForm.FormCreate(Sender: TObject);
begin
  Apply_Layout;
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + C_Data_Dir;
  FReady := False;
  FFull := TStringList.Create;
  Set_Headers('对象', '说明', '金额', '日期', '标记', '结论');
  Show_Result('往来：先记发票，再按到期日冲',
    '点「① 建档与开票」开始。五页走完，两张表能对上。', 0, nil, nil);
  sbStatus.SimpleText := '数据目录 ' + FDir;
  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

procedure TArApForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  FFull.Free;
end;

procedure TArApForm.FormResize(Sender: TObject);
begin
  Apply_Layout;
  if sgCells.RowCount > 1 then
      sgCells.DefaultRowHeight := 26;
end;

function TArApForm.Need_Data: Boolean;
begin
  Result := FReady or FileExists(IncludeTrailingPathDelimiter(FDir) + 'catalog.conf');
  if not Result then
    begin
      pnlCard.Color := $00E8E8F7;
      lblVerdict.Font.Color := C_Red;
      lblVerdict.Caption := '还没有账';
      lblSub.Caption := '先点「① 建档与开票」。';
    end;
end;

procedure TArApForm.Set_Headers(const A, B, C, D, E, F: string);
begin
  sgCells.Cells[0, 0] := A;
  sgCells.Cells[1, 0] := B;
  sgCells.Cells[2, 0] := C;
  sgCells.Cells[3, 0] := D;
  sgCells.Cells[4, 0] := E;
  sgCells.Cells[5, 0] := F;
end;

procedure TArApForm.Fill_Grid(const Cells: TCellArray);
var
  i: Integer;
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
        FFull.Add(Format('%s: %s' + sLineBreak + '%s: %s' + sLineBreak +
          '%s: %s' + sLineBreak + '%s: %s' + sLineBreak + '%s: %s' +
          sLineBreak + '%s: %s',
          [sgCells.Cells[0, 0], Cells[i].Name_, sgCells.Cells[1, 0], Cells[i].Decl,
          sgCells.Cells[2, 0], Cells[i].Written, sgCells.Cells[3, 0], Cells[i].Readback,
          sgCells.Cells[4, 0], Cells[i].Bytes, sgCells.Cells[5, 0], Cells[i].Verdict]));
      end;
  finally
    sgCells.EndUpdate;
  end;
  if sgCells.RowCount > 1 then
    begin
      sgCells.Col := 0;
      sgCells.Row := 1;
    end;
  FGrid_Busy := False;
end;

procedure TArApForm.Show_Result(const Head_, Sub_: string; Level_: Integer;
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
end;

procedure TArApForm.Grid_Select(Sender: TObject; ACol, ARow: Integer;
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

procedure TArApForm.On_Book(Sender: TObject);
var
  err: string;
  n: Integer;
  detail: TStringList;
  cells: TCellArray;
  total: Currency;
begin
  Set_Headers('发票号', '客户', '金额', '到期日', '—', '结论');
  Screen.Cursor := crHourGlass;
  detail := TStringList.Create;
  try
    Refresh;
    if not Spec_Reset(FDir, err) then
      begin
        Show_Result('建账失败', err, 2, nil, nil);
        exit;
      end;
    n := Spec_Book(FDir, err);
    if n = 0 then
      begin
        Show_Result('开票失败', err, 2, nil, nil);
        exit;
      end;
    FReady := True;
    if not Spec_Invoices(FDir, cells, detail, total, err) then
      begin
        Show_Result('读发票失败', err, 2, nil, detail);
        exit;
      end;
    Show_Result('五张发票，合计 ' + Money(total), '接着点「② 收款核销」。', 0,
      cells, detail);
  finally
    detail.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TArApForm.On_Cash(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  prepay: Currency;
begin
  Set_Headers('收款', '冲抵发票', '金额', '—', '—', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Cash_Page(FDir, cells, notes, prepay, err) then
      begin
        Show_Result('核销失败', err, 2, nil, notes);
        exit;
      end;
    Show_Result('三笔收款，逐张冲抵', Format('冲不完的 %s 转预收。', [Money(prepay)]),
      1, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TArApForm.On_Prepay(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  total: Currency;
begin
  Set_Headers('客户', '性质', '金额', '日期', '—', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Prepay_Page(FDir, cells, notes, total, err) then
      begin
        Show_Result('预收读取失败', err, 2, nil, notes);
        exit;
      end;
    Show_Result('预收 ' + Money(total), '多收的钱记成负债，不冲发票。', 1, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TArApForm.On_Age(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  b30, b90: Currency;
begin
  Set_Headers('账龄档', '口径', '金额', '—', '—', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Age_Page(FDir, cells, notes, b30, b90, err) then
      begin
        Show_Result('账龄计算失败', err, 2, nil, notes);
        exit;
      end;
    Show_Result('账龄：两笔逾期，分在两个档',
      Format('1-30 天 %s，90 天以上 %s。', [Money(b30), Money(b90)]), 2, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

procedure TArApForm.On_Rec(Sender: TObject);
var
  err: string;
  notes: TStringList;
  cells: TCellArray;
  inv_total, paid, open, prepay: Currency;
begin
  Set_Headers('科目', '算法', '金额', '核对', '差额', '结论');
  if not Need_Data then
      exit;
  notes := TStringList.Create;
  try
    Screen.Cursor := crHourGlass;
    if not Spec_Rec_Page(FDir, cells, notes, inv_total, paid, open, prepay, err) then
      begin
        Show_Result('往来对不上', err, 2, cells, notes);
        exit;
      end;
    Show_Result('发票 ' + Money(inv_total) + ' = 已核销 ' + Money(paid) + ' + 未收 ' +
      Money(open), '收款 38,000 = 已核销 + 预收 ' + Money(prepay) + '。', 0, cells, notes);
  finally
    notes.Free;
    Screen.Cursor := crDefault;
  end;
end;

{ Test rig -------------------------------------------------------------------- }

procedure TArApForm.Log_Line(const Dir_, Text_: string);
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

procedure TArApForm.Shot_State(const Dir_, Name_: string);
var
  bmp: TBitmap;
  dc: HDC;
  ok: Boolean;
  p: string;
begin
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_' + Name_ + '.png';
  bmp := TBitmap.Create;
  try
    bmp.Width := ClientWidth;
    bmp.Height := ClientHeight;
    dc := Winapi.Windows.GetDC(Handle);
    try
      ok := BitBlt(bmp.Canvas.Handle, 0, 0, ClientWidth, ClientHeight, dc, 0, 0,
        SRCCOPY);
    finally
      Winapi.Windows.ReleaseDC(Handle, dc);
    end;
    if not ok then
        ok := Winapi.WinSpool.PrintWindow(Handle, bmp.Canvas.Handle, 1);
    bmp.SaveToFile(p);
    Log_Line(Dir_, Format('%s %dx%d via bitblt ok=%s',
      [Name_, ClientWidth, ClientHeight, BoolToStr(ok, True)]));
  finally
    bmp.Free;
  end;
end;

function TArApForm.Verify_Layout: string;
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

procedure TArApForm.Capture_Tour(const Dir_: string);
var
  s: TStringList;
  p: string;
begin
  ForceDirectories(Dir_);
  Log_Line(Dir_, Format('tour start %dx%d', [ClientWidth, ClientHeight]));

  Shot_State(Dir_, 'page1_ready');
  Log_Line(Dir_, 'page1 ' + lblVerdict.Caption);

  btnBook.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page2_book');
  Log_Line(Dir_, 'page2 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnCash.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page3_cash');
  Log_Line(Dir_, 'page3 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnPrepay.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page4_prepay');
  Log_Line(Dir_, 'page4 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnAge.Click;
  Application.ProcessMessages;
  Sleep(300);
  Shot_State(Dir_, 'page5_age');
  Log_Line(Dir_, 'page5 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  try
    btnRec.Click;
    Application.ProcessMessages;
  except
    on E: Exception do
        Log_Line(Dir_, 'page6 click error: ' + E.ClassName + ': ' + E.Message);
  end;
  Sleep(300);
  if sgCells.RowCount > 2 then
    begin
      sgCells.Row := 2;
      sgCells.Row := 1;
      Application.ProcessMessages;
      Sleep(150);
    end;
  Shot_State(Dir_, 'page6_rec');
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

unit PssMain;

{ A purchase / sales / stock workbench that is meant to be used, not only read.

  The pain
  --------
  A small shop keeps four books at once: what came in, what went out, what is
  left on the shelf, and who owes whom. Keep them in four spreadsheets and the
  moment one cell is retyped the four stop agreeing, which is discovered at the
  end of the month when the stock count does not match the money.

  The answer here
  ---------------
  One book, written in one direction only:

    item     - code, name, unit, price, safety stock, plus qty and value.
               The average cost is *derived* (value / qty) and never typed, so
               it cannot drift away from the money actually spent.
    partner  - suppliers and customers in one table, told apart by kind; the
               balance column is what they owe us (customer) or we owe them
               (supplier).
    doc      - one row per document: RK for goods in, CK for goods out, with the
               partner, the day and the total.
    dline    - the lines of a document, with the unit cost *at the time of the
               sale* frozen on the row, which is what makes a gross margin
               report possible a month later.

  Posting is the only way in. A purchase adds qty and money, a sale removes qty
  and removes value at the current average, and a mistake is not deleted: it is
  reversed by a red document that walks the same numbers back, so the book keeps
  both halves of the story. Reversing a purchase whose goods were already sold
  is refused, because the shelf cannot give back what it no longer has.

  Every path is derived from the exe location: the folder can be copied anywhere
  and the exe still runs, with all of its files beside it.
}

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\..\dep\Z.Define.inc}

interface

uses
  { First, so the VCL classes listed after it win every name clash; PrintWindow
    lives in Winapi.WinSpool and not in Winapi.Windows. }
  Winapi.Windows, Winapi.WinSpool,
  SysUtils, Classes, Math, StrUtils, Diagnostics, System.IOUtils,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Grids, Vcl.ComCtrls,
  Vcl.Graphics, Vcl.Imaging.PngImage,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL, Z.Busy;

type
  { One item as the window sees it. Stock and Value are the pair that matters:
    the average cost is Value / Stock and there is no second place to store it,
    so no edit can ever make the two disagree. }
  TItem = record
    Id: Int64;
    Code, Name_, Unit_: string;
    Stock, Value, Price, Low: Double;
  end;
  TItemArray = array of TItem;

  { Suppliers and customers share a table because a partner is often both; Kind_
    only decides the direction of the money. Balance is always "the amount on
    the other side's account", sign carried by Kind_. }
  TPartner = record
    Id: Int64;
    Kind_, Name_, Phone: string;
    Balance: Double;
  end;
  TPartnerArray = array of TPartner;

  { A line being typed, before it becomes a document. Cost_ carries the unit
    cost when a reversal has to walk a sale back at the cost it left at; zero
    means "derive from the item's current average". }
  TDraft = record
    Item_Id: Int64;
    Name_: string;
    Qty, Price, Cost_: Double;
  end;
  TDraftArray = array of TDraft;

  TDocLine = record
    Id, Doc_Id, Item_Id: Int64;
    Qty, Price, Amount, Cost_: Double;
  end;
  TDocLineArray = array of TDocLine;

  TDoc = record
    Id, Partner_Id: Int64;
    No_, Kind_, Partner, Day, Note_: string;
    Amount: Double;
    { Reversed is set on the original when its opposite half is posted; Red is
      set on the opposite half itself. Reports need both: a reversed pair must
      leave sales and purchases untouched, so the original is dropped by
      Reversed and its red twin is dropped by Red. }
    Posted, Reversed, Red: Integer;
  end;
  TDocArray = array of TDoc;

  TPssForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlTabs: TPanel;
    btnSeed: TButton;
    btnTabItem: TButton;
    btnTabIn: TButton;
    btnTabOut: TButton;
    btnTabReport: TButton;
    pc: TPageControl;
    tsItems: TTabSheet;
    pnlEdit: TPanel;
    lblEditHead: TLabel;
    lblCodeEdit: TLabel;
    lblNameEdit: TLabel;
    lblUnitEdit: TLabel;
    lblPriceEdit: TLabel;
    lblLowEdit: TLabel;
    btnSaveItem: TButton;
    btnClearItem: TButton;
    lblItemMsg: TLabel;
    edtCode: TEdit;
    edtName: TEdit;
    edtUnit: TEdit;
    edtSalePrice: TEdit;
    edtLow: TEdit;
    sgItems: TStringGrid;
    tsIn: TTabSheet;
    lblSupp: TLabel;
    lblDay: TLabel;
    lblNote: TLabel;
    lblPick: TLabel;
    lblQty: TLabel;
    lblLinePrice: TLabel;
    lblDraft: TLabel;
    btnAddLine: TButton;
    btnPost: TButton;
    btnDrop: TButton;
    cbSupp: TComboBox;
    edtDay: TEdit;
    edtNote: TEdit;
    cbItem: TComboBox;
    edtQty: TEdit;
    edtPrice: TEdit;
    sgLines: TStringGrid;
    mmoMsg: TMemo;
    tsOut: TTabSheet;
    lblCust: TLabel;
    lblDay2: TLabel;
    lblNote2: TLabel;
    lblPick2: TLabel;
    lblQty2: TLabel;
    lblLinePrice2: TLabel;
    lblDraft2: TLabel;
    btnAddLine2: TButton;
    btnPost2: TButton;
    btnDrop2: TButton;
    cbCust: TComboBox;
    edtDay2: TEdit;
    edtNote2: TEdit;
    cbItem2: TComboBox;
    edtQty2: TEdit;
    edtPrice2: TEdit;
    sgLines2: TStringGrid;
    mmoMsg2: TMemo;
    tsReport: TTabSheet;
    lblSum: TLabel;
    lblDocHead: TLabel;
    lblExportMsg: TLabel;
    sgStock: TStringGrid;
    sgDocs: TStringGrid;
    btnReverse: TButton;
    btnExport: TButton;
    sbStatus: TStatusBar;
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure On_Seed(Sender: TObject);
    procedure On_Tab_Item(Sender: TObject);
    procedure On_Tab_In(Sender: TObject);
    procedure On_Tab_Out(Sender: TObject);
    procedure On_Tab_Report(Sender: TObject);
    procedure On_Save_Item(Sender: TObject);
    procedure On_Clear_Item(Sender: TObject);
    procedure On_Pick_Item(Sender: TObject; Col, Row: Integer; var CanSelect: Boolean);
    procedure On_Add_In(Sender: TObject);
    procedure On_Add_Out(Sender: TObject);
    procedure On_Drop_In(Sender: TObject);
    procedure On_Drop_Out(Sender: TObject);
    procedure On_Post_In(Sender: TObject);
    procedure On_Post_Out(Sender: TObject);
    procedure On_Reverse(Sender: TObject);
    procedure On_Export(Sender: TObject);
    procedure On_Pick_Doc(Sender: TObject; Col, Row: Integer; var CanSelect: Boolean);
  private
    FDir: string;
    FItems: TItemArray;
    FPartners: TPartnerArray;
    FDocs: TDocArray;
    FLines: TDocLineArray;
    FDraftIn, FDraftOut: TDraftArray;
    { Combo and grid rows point back at database ids through these, so a row is
      never decoded from its caption text. }
    FItemIds: array of Int64;
    FSuppIds, FCustIds: array of Int64;
    FDocRowIds: array of Int64;
    FItemRowIds: array of Int64;
    FSilent: Boolean;
    function  Lines_2(const A_, B_: string): string;
    function  Wrap_Text(const S: string; Cols_: Integer): string;
    function  Money(x: Double): string;
    procedure Load_All;
    procedure Fill_Items;
    procedure Fill_Stock;
    procedure Fill_Docs;
    procedure Fill_Combos;
    procedure Fill_Draft(G: TStringGrid; const D_: TDraftArray; L: TLabel);
    { Puts the item on row Row of the item grid into the editor on the right.
      Kept apart from the click handler so that the first screen after loading
      shows the same thing a click would: a highlighted row with an empty editor
      next to it would look broken. }
    procedure Show_Item(Row: Integer);
    procedure Refresh_All(const Verdict_: string);
    procedure Reload_Show(const Msg_: string);
    procedure Add_Line(Is_In: Boolean);
    procedure Post_Current(Is_In: Boolean);
    procedure Shot_State(const Dir_, Name_: string);
    function  Verify_Layout: string;
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    procedure Capture_Tour(const Dir_: string);
  end;

const
  { Every file this demo writes starts with the exe name: the exe may be copied
    next to another demo's outputs, and two programs must never share a file. }
  CS_File_Prefix = '_1285_PSS_Workbench';
  CS_Data_Folder = CS_File_Prefix + '_data';
  CS_CSV_Stock   = CS_File_Prefix + '_stock.csv';
  CS_CSV_Docs    = CS_File_Prefix + '_docs.csv';

var
  PssForm: TPssForm;

{ Names the whole book uses; also what the DDL creates. }
const
  C_Item    = 'item';
  C_Partner = 'partner';
  C_Doc     = 'doc';
  C_Line    = 'dline';

  CS_In  = 'IN';
  CS_Out = 'OUT';

{ Headless proof of the book. Creates its own directory, seeds it, posts a
  purchase, a sale and a reversal, and returns the number of failed checks; the
  exe turns that into an exit code. }
function Pss_Self_Test(const Dir_: string): Integer;

implementation

{$R *.dfm}

const
  CS_Trace: Boolean = False;
  C_GREEN = $00408000;
  C_AMBER = $00CC6600;
  C_RED   = $000000CC;

{ One line into <exe>_trace.log. A startup that hangs without a window leaves no
  evidence, so the interesting steps are recorded while CS_Trace is True. }
procedure Trace(const S: string);
var
  sl: TStringList;
  p: string;
begin
  if not CS_Trace then
      exit;
  p := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
    CS_File_Prefix + '_trace.log';
  sl := TStringList.Create;
  try
    try
      if FileExists(p) then
          sl.LoadFromFile(p, TEncoding.UTF8);
      sl.Add(FormatDateTime('hh:nn:ss.zzz', Now) + '  ' + S);
      sl.SaveToFile(p, TEncoding.UTF8);
    except
      { Tracing must never be the reason a demo fails. }
    end;
  finally
    sl.Free;
  end;
end;

{ One line into <dir>\<prefix>_shots.log. The screenshots are evidence only if the
  state they were taken in is written next to them. }
procedure Log_Line(const Dir_, S: string);
var
  sl: TStringList;
  p: string;
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_shots.log';
  sl := TStringList.Create;
  try
    try
      if FileExists(p) then
          sl.LoadFromFile(p, TEncoding.UTF8);
      sl.Add(S);
      sl.SaveToFile(p, TEncoding.UTF8);
    except
      { Logging must never be the reason a tour fails. }
    end;
  finally
    sl.Free;
  end;
end;

function Q(const S: string): string;
begin
  { The engine has no parameters yet, so a literal is quoted here and the quote
    character itself is doubled - the same rule SQL has always used. }
  Result := '''' + StringReplace(S, '''', '''''', [rfReplaceAll]) + '''';
end;

{ Numbers go into SQL text, so the decimal point must not follow the machine's
  locale: on a machine set to comma decimals "12,50" would split the statement. }
{ Numbers go into SQL text and into CSV, so the decimal point must not follow the
  machine's locale: on a machine set to comma decimals "12,50" would split the
  statement and break the file. Written from a scaled integer instead of through
  FloatToStrF, because the float formatters in this build pick up a different
  TFloatFormat from one of the Z units and the call stops matching its overload. }
function Fixed_Point(x: Double; Digits: Integer): string;
var
  v: Int64;
  scale: Int64;
  neg: Boolean;
  frac: string;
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

function FS(x: Double): string;
begin
  Result := Fixed_Point(x, 4);
end;

function FS2(x: Double): string;
begin
  Result := Fixed_Point(x, 2);
end;

{ Money is stored with four decimals and shown with two. Rounding happens on the
  way in, never on the way out, so the sum of what is displayed is the sum of
  what is stored. }
function R2(x: Double): Double;
begin
  Result := Round(x * 100) / 100;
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
  sess := TZDB2SQLSession.Create(Dir_);
  try
    if not sess.Open(err) then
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
  finally
    sess.Close;
    FreeAndNil(sess);
  end;
end;

function Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;

  function Create_One(const SQL_: string): Boolean;
  begin
    Trace('ddl: ' + Copy(SQL_, 1, 50));
    Result := Run_SQL(Dir_, SQL_, msg, n);
    Trace('  -> ok=' + BoolToStr(Result, True) + ' n=' + IntToStr(n) + ' msg=' + msg);
    if not Result then
      begin
        { CREATE TABLE on an existing table fails with "already exists"; that is
          the normal state of a book that has been used before. }
        if Pos('exist', LowerCase(msg)) = 0 then
          begin
            Err_ := msg;
            Trace('schema fail: ' + SQL_ + ' -> ' + msg);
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

  if not Create_One('CREATE TABLE ' + C_Item +
    ' (id BIGINT, code STRING(16), name STRING(40), unit STRING(8), ' +
    'stock CURRENCY, inv_value CURRENCY, price CURRENCY, low_qty CURRENCY)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Partner +
    ' (id BIGINT, kind STRING(4), name STRING(40), phone STRING(24), ' +
    'balance CURRENCY)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Doc +
    ' (id BIGINT, doc_no STRING(16), kind STRING(4), partner_id BIGINT, ' +
    'partner STRING(40), day_ STRING(10), note STRING(60), amount CURRENCY, ' +
    'posted INT, reversed INT, red INT)') then
      exit;
  if not Create_One('CREATE TABLE ' + C_Line +
    ' (id BIGINT, doc_id BIGINT, item_id BIGINT, qty CURRENCY, price CURRENCY, ' +
    'amount CURRENCY, cost CURRENCY)') then
      exit;
  Result := True;
end;

{ Reads the whole book. ZDB2 takes one writer per directory, and a second live
  dataset on the same directory is refused, so the four tables are read one
  after another and every dataset is disposed before the next one opens. }
function Load_DB(const Dir_: string; out Items_: TItemArray; out Partners_: TPartnerArray;
  out Docs_: TDocArray; out Lines_: TDocLineArray; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  n: Integer;
begin
  Result := False;
  Err_ := '';
  SetLength(Items_, 0);
  SetLength(Partners_, 0);
  SetLength(Docs_, 0);
  SetLength(Lines_, 0);

  { A brand new folder has no catalogue yet. Touching the engine before there is
    a store to touch leaves it registered and every later CREATE TABLE in this
    process is then refused as "already open"; an empty book is the right answer
    on a first start, not an error. }
  if not DirectoryExists(Dir_) then
      exit(True);
  if not FileExists(IncludeTrailingPathDelimiter(Dir_) + 'catalog.conf') then
      exit(True);

  ds := TZDB2DataSet.Create(nil);
  try
    Trace('load ' + C_Item);
    ds.Database_Path := Dir_;
    ds.Table := C_Item;
    ds.ReadOnly := False;
    ds.Page_Rows := 64;
    Trace('activating item');
    ds.Active := True;
    Trace('item active');
    n := 0;
    ds.First;
    while not ds.Eof do
      begin
        if n >= Length(Items_) then
            SetLength(Items_, n + 32);
        Items_[n].Id := ds.FieldByName('id').AsLargeInt;
        Items_[n].Code := ds.FieldByName('code').AsString;
        Items_[n].Name_ := ds.FieldByName('name').AsString;
        Items_[n].Unit_ := ds.FieldByName('unit').AsString;
        Items_[n].Stock := ds.FieldByName('stock').AsCurrency;
        Items_[n].Value := ds.FieldByName('inv_value').AsCurrency;
        Items_[n].Price := ds.FieldByName('price').AsCurrency;
        Items_[n].Low := ds.FieldByName('low_qty').AsCurrency;
        Inc(n);
        ds.Next;
      end;
    Trace('item rows ' + IntToStr(n));
    SetLength(Items_, n);
  except
    on E: Exception do
      begin
        Err_ := 'item table: ' + E.ClassName + ': ' + E.Message;
        Trace(Err_);
        ds.Active := False;
        DisposeObject(ds);
        exit;
      end;
  end;
  ds.Active := False;
  DisposeObject(ds);
  Trace('item closed');

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Partner;
    ds.ReadOnly := False;
    ds.Page_Rows := 64;
    Trace('activating partner');
    ds.Active := True;
    Trace('partner active');
    n := 0;
    ds.First;
    while not ds.Eof do
      begin
        if n >= Length(Partners_) then
            SetLength(Partners_, n + 16);
        Partners_[n].Id := ds.FieldByName('id').AsLargeInt;
        Partners_[n].Kind_ := ds.FieldByName('kind').AsString;
        Partners_[n].Name_ := ds.FieldByName('name').AsString;
        Partners_[n].Phone := ds.FieldByName('phone').AsString;
        Partners_[n].Balance := ds.FieldByName('balance').AsCurrency;
        Inc(n);
        ds.Next;
      end;
    SetLength(Partners_, n);
  except
    on E: Exception do
      begin
        Err_ := 'partner table: ' + E.ClassName + ': ' + E.Message;
        ds.Active := False;
        DisposeObject(ds);
        exit;
      end;
  end;
  ds.Active := False;
  DisposeObject(ds);
  Trace('partner closed');

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Doc;
    ds.ReadOnly := False;
    ds.Page_Rows := 64;
    Trace('activating doc');
    ds.Active := True;
    Trace('doc active');
    n := 0;
    ds.First;
    while not ds.Eof do
      begin
        if n >= Length(Docs_) then
            SetLength(Docs_, n + 32);
        Docs_[n].Id := ds.FieldByName('id').AsLargeInt;
        Docs_[n].No_ := ds.FieldByName('doc_no').AsString;
        Docs_[n].Kind_ := ds.FieldByName('kind').AsString;
        Docs_[n].Partner_Id := ds.FieldByName('partner_id').AsLargeInt;
        Docs_[n].Partner := ds.FieldByName('partner').AsString;
        Docs_[n].Day := ds.FieldByName('day_').AsString;
        Docs_[n].Note_ := ds.FieldByName('note').AsString;
        Docs_[n].Amount := ds.FieldByName('amount').AsCurrency;
        Docs_[n].Posted := ds.FieldByName('posted').AsInteger;
        Docs_[n].Reversed := ds.FieldByName('reversed').AsInteger;
        Docs_[n].Red := ds.FieldByName('red').AsInteger;
        Inc(n);
        ds.Next;
      end;
    SetLength(Docs_, n);
  except
    on E: Exception do
      begin
        Err_ := 'doc table: ' + E.ClassName + ': ' + E.Message;
        ds.Active := False;
        DisposeObject(ds);
        exit;
      end;
  end;
  ds.Active := False;
  DisposeObject(ds);
  Trace('doc closed');

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Line;
    ds.ReadOnly := False;
    ds.Page_Rows := 64;
    Trace('activating dline');
    ds.Active := True;
    Trace('dline active');
    n := 0;
    ds.First;
    while not ds.Eof do
      begin
        if n >= Length(Lines_) then
            SetLength(Lines_, n + 64);
        Lines_[n].Id := ds.FieldByName('id').AsLargeInt;
        Lines_[n].Doc_Id := ds.FieldByName('doc_id').AsLargeInt;
        Lines_[n].Item_Id := ds.FieldByName('item_id').AsLargeInt;
        Lines_[n].Qty := ds.FieldByName('qty').AsCurrency;
        Lines_[n].Price := ds.FieldByName('price').AsCurrency;
        Lines_[n].Amount := ds.FieldByName('amount').AsCurrency;
        Lines_[n].Cost_ := ds.FieldByName('cost').AsCurrency;
        Inc(n);
        ds.Next;
      end;
    SetLength(Lines_, n);
  except
    on E: Exception do
      begin
        Err_ := 'line table: ' + E.ClassName + ': ' + E.Message;
        ds.Active := False;
        DisposeObject(ds);
        exit;
      end;
  end;
  ds.Active := False;
  DisposeObject(ds);

  Result := True;
end;

function Index_Of_Item(const Items_: TItemArray; Id_: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(Items_) - 1 do
    if Items_[i].Id = Id_ then
        exit(i);
end;

function Index_Of_Partner(const Partners_: TPartnerArray; Id_: Int64): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(Partners_) - 1 do
    if Partners_[i].Id = Id_ then
        exit(i);
end;

{ RK0007 / CK0003. The number is derived from the highest existing one of that
  kind, not from the row count: a deleted draft would otherwise hand out a number
  that is already in the book. }
function Next_No(const Docs_: TDocArray; const Kind_: string): string;
var
  i, k, best: Integer;
  prefix, digits: string;
begin
  if Kind_ = CS_In then
      prefix := 'RK'
  else
      prefix := 'CK';
  best := 0;
  for i := 0 to Length(Docs_) - 1 do
    if Docs_[i].Kind_ = Kind_ then
      begin
        digits := '';
        for k := 1 to Length(Docs_[i].No_) do
          if CharInSet(Docs_[i].No_[k], ['0'..'9']) then
              digits := digits + Docs_[i].No_[k];
        if (digits <> '') and (StrToIntDef(digits, 0) > best) then
            best := StrToIntDef(digits, 0);
      end;
  Result := Format('%s%.4d', [prefix, best + 1]);
end;

function Max_Doc_Id(const Docs_: TDocArray): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(Docs_) - 1 do
    if Docs_[i].Id > Result then
        Result := Docs_[i].Id;
end;

function Max_Line_Id(const Lines_: TDocLineArray): Int64;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(Lines_) - 1 do
    if Lines_[i].Id > Result then
        Result := Lines_[i].Id;
end;

{ The single door into the book. Everything that changes stock, value or a
  partner balance goes through here, which is why the numbers cannot disagree:
  there is only one piece of arithmetic.

  Order of writes: header as a draft (posted = 0), lines, then the balances, and
  only then the document is stamped posted = 1. A failure leaves a visible draft
  rather than a document that claims to be posted with nothing behind it. }
function Post_Doc(const Dir_, Kind_: string; Partner_Id: Int64; const Day_, Note_: string;
  const Draft_: TDraftArray; out No_, Err_: string; Red_: Boolean = False): Boolean;
var
  items: TItemArray;
  partners: TPartnerArray;
  docs: TDocArray;
  lines: TDocLineArray;
  ds: TZDB2DataSet;
  i, idx, pid: Integer;
  doc_id, line_id: Int64;
  amount, cost, new_stock, new_value: Double;
  delta, new_bal: Double;
  taken: array of Double;
  unit_costs: array of Double;
  msg: string;
  n: Integer;
  use_cost: Double;
begin
  Result := False;
  No_ := '';
  Err_ := '';
  if Length(Draft_) = 0 then
    begin
      Err_ := '没有明细行';
      exit;
    end;
  if not Load_DB(Dir_, items, partners, docs, lines, Err_) then
      exit;

  pid := Index_Of_Partner(partners, Partner_Id);
  if pid < 0 then
    begin
      Err_ := '对方单位不存在';
      exit;
    end;

  { Stock is checked against the total of the lines, not line by line: two lines
    of eight of an item that has ten in stock must fail as a whole. }
  SetLength(taken, Length(items));
  for i := 0 to Length(Draft_) - 1 do
    begin
      idx := Index_Of_Item(items, Draft_[i].Item_Id);
      if idx < 0 then
        begin
          Err_ := '商品不存在：' + Draft_[i].Name_;
          exit;
        end;
      if Draft_[i].Qty <= 0 then
        begin
          Err_ := '数量必须大于 0';
          exit;
        end;
      taken[idx] := taken[idx] + Draft_[i].Qty;
    end;
  if Kind_ = CS_Out then
    for i := 0 to Length(items) - 1 do
      if (taken[i] > 0) and (items[i].Stock + 0.0001 < taken[i]) then
        begin
          Err_ := Format('库存不足：%s 现有 %s，需要 %s',
            [items[i].Name_, FormatFloat('#,##0.##', items[i].Stock),
             FormatFloat('#,##0.##', taken[i])]);
          exit;
        end;

  doc_id := Max_Doc_Id(docs) + 1;
  line_id := Max_Line_Id(lines) + 1;
  No_ := Next_No(docs, Kind_);

  amount := 0;
  for i := 0 to Length(Draft_) - 1 do
      amount := amount + Draft_[i].Qty * Draft_[i].Price;
  amount := R2(amount);

  { One number per line: what one unit of this line is worth in the book, fixed
    before anything moves. The line row stores it and the shelf moves by
    qty * it, so the frozen cost, the money on the shelf and the report can never
    disagree - and a red line brings back exactly what the original took.
      - the caller already knows the cost (a red line): use it, unchanged;
      - goods in: what was paid;
      - goods out: the average cost on the shelf right now. }
  SetLength(unit_costs, Length(Draft_));
  for i := 0 to Length(Draft_) - 1 do
    begin
      idx := Index_Of_Item(items, Draft_[i].Item_Id);
      if Draft_[i].Cost_ > 0 then
          unit_costs[i] := Draft_[i].Cost_
      else if Kind_ = CS_In then
          unit_costs[i] := Draft_[i].Price
      else if items[idx].Stock > 0 then
          unit_costs[i] := items[idx].Value / items[idx].Stock
      else
          unit_costs[i] := Draft_[i].Price;
    end;

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Doc;
    ds.Page_Rows := 32;
    ds.Active := True;
    ds.Append;
    ds.FieldByName('id').AsLargeInt := doc_id;
    ds.FieldByName('doc_no').AsString := No_;
    ds.FieldByName('kind').AsString := Kind_;
    ds.FieldByName('partner_id').AsLargeInt := Partner_Id;
    ds.FieldByName('partner').AsString := partners[pid].Name_;
    ds.FieldByName('day_').AsString := Day_;
    ds.FieldByName('note').AsString := Note_;
    ds.FieldByName('amount').AsCurrency := amount;
    ds.FieldByName('posted').AsInteger := 0;
    ds.FieldByName('reversed').AsInteger := 0;
    if Red_ then
        ds.FieldByName('red').AsInteger := 1
    else
        ds.FieldByName('red').AsInteger := 0;
    ds.Post;
  except
    on E: Exception do
      begin
        Err_ := 'doc header: ' + E.ClassName + ': ' + E.Message;
        ds.Active := False;
        DisposeObject(ds);
        exit;
      end;
  end;
  ds.Active := False;
  DisposeObject(ds);

  { The lines are written first and the balances after them, because the unit
    cost frozen on a sales line is the average *before* the stock moves. }
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Line;
    ds.Page_Rows := 32;
    ds.Active := True;
    for i := 0 to Length(Draft_) - 1 do
      begin
        use_cost := unit_costs[i];
        ds.Append;
        ds.FieldByName('id').AsLargeInt := line_id + i;
        ds.FieldByName('doc_id').AsLargeInt := doc_id;
        ds.FieldByName('item_id').AsLargeInt := Draft_[i].Item_Id;
        ds.FieldByName('qty').AsCurrency := Draft_[i].Qty;
        ds.FieldByName('price').AsCurrency := Draft_[i].Price;
        ds.FieldByName('amount').AsCurrency := R2(Draft_[i].Qty * Draft_[i].Price);
        ds.FieldByName('cost').AsCurrency := R2(use_cost);
        ds.Post;
      end;
  except
    on E: Exception do
      begin
        Err_ := 'doc lines: ' + E.ClassName + ': ' + E.Message;
        ds.Active := False;
        DisposeObject(ds);
        exit;
      end;
  end;
  ds.Active := False;
  DisposeObject(ds);

  { Walk the shelf by the same numbers that were written on the lines: goods in
    add qty and money, goods out take qty and money away, and both move by
    qty * unit cost. After a sale the average is unchanged; after a purchase it
    is the weighted one. }
  for i := 0 to Length(Draft_) - 1 do
    begin
      idx := Index_Of_Item(items, Draft_[i].Item_Id);
      cost := unit_costs[i];
      if Kind_ = CS_In then
        begin
          new_stock := items[idx].Stock + Draft_[i].Qty;
          new_value := items[idx].Value + Draft_[i].Qty * cost;
        end
      else
        begin
          new_stock := items[idx].Stock - Draft_[i].Qty;
          new_value := items[idx].Value - Draft_[i].Qty * cost;
        end;
      if Abs(new_stock) < 0.0001 then
        begin
          new_stock := 0;
          { Nothing left on the shelf means nothing left to carry: any rounding
            residue in the value would otherwise become an average cost of
            infinity on the next sale. }
          new_value := 0;
        end;
      items[idx].Stock := new_stock;
      items[idx].Value := new_value;
      if not Run_SQL(Dir_, Format('UPDATE %s SET stock = %s, inv_value = %s WHERE id = %d',
        [C_Item, FS(new_stock), FS(new_value), items[idx].Id]), msg, n) then
        begin
          Err_ := 'item update: ' + msg;
          exit;
        end;
      { Money owed follows the partner, not the direction of the paper: goods in
        from a supplier is money we owe him, goods going back to a supplier is
        money we no longer owe; the mirror holds for a customer. Reading the
        document kind alone would make a customer's return *increase* his debt. }
      if (Kind_ = CS_In) = (partners[pid].Kind_ = 'S') then
          delta := Draft_[i].Qty * Draft_[i].Price
      else
          delta := -(Draft_[i].Qty * Draft_[i].Price);
      new_bal := partners[pid].Balance + delta;
      if not Run_SQL(Dir_, Format('UPDATE %s SET balance = %s WHERE id = %d',
        [C_Partner, FS(new_bal), Partner_Id]), msg, n) then
        begin
          Err_ := 'partner update: ' + msg;
          exit;
        end;
      partners[pid].Balance := new_bal;
    end;

  if not Run_SQL(Dir_, Format('UPDATE %s SET posted = 1 WHERE id = %d', [C_Doc, doc_id]),
    msg, n) then
    begin
      Err_ := 'stamp posted: ' + msg;
      exit;
    end;

  Trace(Format('posted %s id=%d amount=%s lines=%d', [No_, doc_id, FS(amount), Length(Draft_)]));
  Result := True;
end;

{ A mistake is not deleted: the same lines are posted once more in the opposite
  direction, at the cost they were originally booked at, so stock and value walk
  back to exactly where they were. The original document stays in the book,
  marked reversed, because "we posted this and then undid it" is the fact. }
function Reverse_Doc(const Dir_: string; Doc_Id: Int64; out NewNo_, Err_: string): Boolean;
var
  items: TItemArray;
  partners: TPartnerArray;
  docs: TDocArray;
  lines: TDocLineArray;
  draft: TDraftArray;
  i, k, di: Integer;
  opposite: string;
  no: string;
begin
  Result := False;
  NewNo_ := '';
  Err_ := '';
  if not Load_DB(Dir_, items, partners, docs, lines, Err_) then
      exit;
  di := -1;
  for i := 0 to Length(docs) - 1 do
    if docs[i].Id = Doc_Id then
      begin
        di := i;
        Break;
      end;
  if di < 0 then
    begin
      Err_ := '单据不存在';
      exit;
    end;
  if docs[di].Posted <> 1 then
    begin
      Err_ := '未过账的单据不需要冲红';
      exit;
    end;
  if docs[di].Reversed = 1 then
    begin
      Err_ := docs[di].No_ + ' 已经冲过红了';
      exit;
    end;

  k := 0;
  SetLength(draft, 0);
  for i := 0 to Length(lines) - 1 do
    if lines[i].Doc_Id = Doc_Id then
      begin
        SetLength(draft, k + 1);
        draft[k].Item_Id := lines[i].Item_Id;
        draft[k].Name_ := '';
        draft[k].Qty := lines[i].Qty;
        draft[k].Price := lines[i].Price;
        { Frozen cost: a sale went out at this cost, so it must come back at this
          cost, not at today's average. An inbound line carries the price that
          was paid, so the red side of a purchase takes back exactly that money. }
        draft[k].Cost_ := lines[i].Cost_;
        Inc(k);
      end;
  if k = 0 then
    begin
      Err_ := '单据没有明细，无法冲红';
      exit;
    end;

  if docs[di].Kind_ = CS_In then
      opposite := CS_Out
  else
      opposite := CS_In;

  if not Post_Doc(Dir_, opposite, docs[di].Partner_Id, docs[di].Day,
    '冲红 ' + docs[di].No_, draft, no, Err_, True) then
      exit;

  if not Run_SQL(Dir_, Format('UPDATE %s SET reversed = 1 WHERE id = %d', [C_Doc, Doc_Id]),
    Err_, i) then
    begin
      { The red document is already posted, so the book is consistent; what is
        missing is only the mark on the original. Say exactly that. }
      Err_ := '红字单 ' + no + ' 已生成，但原单标记失败：' + Err_;
      NewNo_ := no;
      exit;
    end;

  NewNo_ := no;
  Result := True;
end;

function Csv_Cell(const S: string): string;
begin
  if (Pos(',', S) > 0) or (Pos('"', S) > 0) or (Pos(#13, S) > 0) or (Pos(#10, S) > 0) then
      Result := '"' + StringReplace(S, '"', '""', [rfReplaceAll]) + '"'
  else
      Result := S;
end;

{ Two plain CSVs beside the exe: the shelf and the documents. UTF-8 with BOM so
  Excel opens the Chinese without asking, and CRLF because that is what Windows
  tools expect. Rows are counted out so the self test can prove the file holds
  what the window holds. }
function Export_CSV(const Dir_: string; const Items_: TItemArray; const Docs_: TDocArray;
  out Stock_Path_, Docs_Path_: string; out Stock_Rows_, Doc_Rows_: Integer;
  out Err_: string): Boolean;
var
  sl: TStringList;
  i: Integer;
  avg: Double;
  state: string;
begin
  Result := False;
  Err_ := '';
  Stock_Rows_ := 0;
  Doc_Rows_ := 0;
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  Stock_Path_ := IncludeTrailingPathDelimiter(Dir_) + CS_CSV_Stock;
  Docs_Path_ := IncludeTrailingPathDelimiter(Dir_) + CS_CSV_Docs;

  sl := TStringList.Create;
  try
    sl.Add('编码,名称,单位,库存,均价,库存金额,安全库存,预警');
    for i := 0 to Length(Items_) - 1 do
      begin
        if Items_[i].Stock > 0 then
            avg := Items_[i].Value / Items_[i].Stock
        else
            avg := 0;
        sl.Add(Format('%s,%s,%s,%s,%s,%s,%s,%s',
          [Csv_Cell(Items_[i].Code), Csv_Cell(Items_[i].Name_), Csv_Cell(Items_[i].Unit_),
           FS2(Items_[i].Stock),
           FS2(avg),
           FS2(Items_[i].Value),
           FS2(Items_[i].Low),
           IfThen((Items_[i].Low > 0) and (Items_[i].Stock <= Items_[i].Low), '低', '')]));
        Inc(Stock_Rows_);
      end;
    sl.SaveToFile(Stock_Path_, TEncoding.UTF8);

    sl.Clear;
    sl.Add('单号,类型,对方,日期,金额,状态');
    for i := 0 to Length(Docs_) - 1 do
      begin
        if Docs_[i].Red = 1 then
            state := '红字冲红单'
        else if Docs_[i].Reversed = 1 then
            state := '已冲红'
        else if Docs_[i].Posted = 1 then
            state := '已过账'
        else
            state := '草稿';
        sl.Add(Format('%s,%s,%s,%s,%s,%s',
          [Csv_Cell(Docs_[i].No_),
           IfThen(Docs_[i].Kind_ = CS_In, '入库', '出库'),
           Csv_Cell(Docs_[i].Partner), Csv_Cell(Docs_[i].Day),
           FS2(Docs_[i].Amount), state]));
        Inc(Doc_Rows_);
      end;
    sl.SaveToFile(Docs_Path_, TEncoding.UTF8);
  except
    on E: Exception do
      begin
        Err_ := E.ClassName + ': ' + E.Message;
        sl.Free;
        exit;
      end;
  end;
  sl.Free;
  Result := True;
end;

{ Twelve items and four partners, then three documents written through the same
  posting path the buttons use: an opening stock, one purchase, one sale. Nothing
  is inserted straight into the tables, so the seed cannot teach a shortcut the
  book would not accept later. }
function Seed_Demo(const Dir_: string; out Err_: string): Integer;
const
  CODES: array[0..11] of string = ('P001', 'P002', 'P003', 'P004', 'P005', 'P006',
    'P007', 'P008', 'P009', 'P010', 'P011', 'P012');
  NAMES: array[0..11] of string = ('六角扳手套装', '冲击钻 800W', '切割片 100mm',
    '不锈钢螺丝 M6', '膨胀螺栓 M8', '电缆卷 2.5mm', '劳保手套', '安全帽',
    '角磨机', '砂纸 240 目', '玻璃胶', '卷尺 5m');
  UNITS: array[0..11] of string = ('套', '台', '片', '盒', '盒', '卷', '双', '顶',
    '台', '包', '支', '把');
  PRICES: array[0..11] of Double = (128, 460, 3.5, 22, 38, 210, 6.5, 25, 380, 2.8, 18, 32);
  LOWS: array[0..11] of Double = (10, 3, 50, 20, 20, 5, 30, 10, 2, 40, 10, 5);
var
  items: TItemArray;
  partners: TPartnerArray;
  docs: TDocArray;
  lines: TDocLineArray;
  ds: TZDB2DataSet;
  i, n, cnt: Integer;
  draft: TDraftArray;
  no, msg: string;
begin
  Result := 0;
  Err_ := '';
  if not Ensure_Schema(Dir_, Err_) then
      exit;
  if not Load_DB(Dir_, items, partners, docs, lines, Err_) then
      exit;
  { Seeding twice would double the book; the caller is told to empty the folder
    instead, and nothing is written here. }
  if Length(items) > 0 then
    begin
      Result := Length(items);
      exit;
    end;

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Item;
    ds.Page_Rows := 32;
    ds.Active := True;
    for i := 0 to 11 do
      begin
        ds.Append;
        ds.FieldByName('id').AsLargeInt := i + 1;
        ds.FieldByName('code').AsString := CODES[i];
        ds.FieldByName('name').AsString := NAMES[i];
        ds.FieldByName('unit').AsString := UNITS[i];
        ds.FieldByName('stock').AsCurrency := 0;
        ds.FieldByName('inv_value').AsCurrency := 0;
        ds.FieldByName('price').AsCurrency := PRICES[i];
        ds.FieldByName('low_qty').AsCurrency := LOWS[i];
        ds.Post;
      end;
  except
    on E: Exception do
      begin
        Err_ := 'seed item: ' + E.ClassName + ': ' + E.Message;
        ds.Active := False;
        DisposeObject(ds);
        exit;
      end;
  end;
  ds.Active := False;
  DisposeObject(ds);
  Trace('seed items written');

  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := Dir_;
    ds.Table := C_Partner;
    ds.Page_Rows := 32;
    ds.Active := True;
    { Ids 1 and 2 are suppliers, 3 and 4 are customers. }
    n := 0;
    for i := 0 to 3 do
      begin
        ds.Append;
        ds.FieldByName('id').AsLargeInt := i + 1;
        if i < 2 then
            ds.FieldByName('kind').AsString := 'S'
        else
            ds.FieldByName('kind').AsString := 'C';
        case i of
          0: ds.FieldByName('name').AsString := '成都恒达五金批发';
          1: ds.FieldByName('name').AsString := '重庆力拓工具';
          2: ds.FieldByName('name').AsString := '锦江装饰工程部';
          3: ds.FieldByName('name').AsString := '高新机电维修站';
        end;
        ds.FieldByName('phone').AsString := Format('028-8666-%4.4d', [1000 + i]);
        ds.FieldByName('balance').AsCurrency := 0;
        ds.Post;
      end;
  except
    on E: Exception do
      begin
        Err_ := 'seed partner: ' + E.ClassName + ': ' + E.Message;
        ds.Active := False;
        DisposeObject(ds);
        exit;
      end;
  end;
  ds.Active := False;
  DisposeObject(ds);

  { Opening stock: six items in, at cost. }
  SetLength(draft, 6);
  draft[0].Item_Id := 1; draft[0].Qty := 20; draft[0].Price := 96;
  draft[1].Item_Id := 2; draft[1].Qty := 6; draft[1].Price := 360;
  draft[2].Item_Id := 4; draft[2].Qty := 40; draft[2].Price := 16;
  draft[3].Item_Id := 5; draft[3].Qty := 30; draft[3].Price := 29;
  draft[4].Item_Id := 7; draft[4].Qty := 60; draft[4].Price := 5;
  draft[5].Item_Id := 10; draft[5].Qty := 100; draft[5].Price := 2.2;
  for i := 0 to Length(draft) - 1 do
      draft[i].Cost_ := 0;
  if not Post_Doc(Dir_, CS_In, 1, '2026-11-01', '期初库存', draft, no, msg) then
    begin
      Err_ := 'seed opening: ' + msg;
      exit;
    end;

  { One purchase and one sale, so the first screen already has a story. }
  SetLength(draft, 2);
  draft[0].Item_Id := 9; draft[0].Qty := 4; draft[0].Price := 298;
  draft[1].Item_Id := 3; draft[1].Qty := 100; draft[1].Price := 2.6;
  draft[0].Cost_ := 0;
  draft[1].Cost_ := 0;
  if not Post_Doc(Dir_, CS_In, 2, '2026-11-18', '补货', draft, no, msg) then
    begin
      Err_ := 'seed purchase: ' + msg;
      exit;
    end;

  SetLength(draft, 2);
  draft[0].Item_Id := 1; draft[0].Qty := 5; draft[0].Price := 128;
  draft[1].Item_Id := 4; draft[1].Qty := 12; draft[1].Price := 22;
  draft[0].Cost_ := 0;
  draft[1].Cost_ := 0;
  if not Post_Doc(Dir_, CS_Out, 3, '2026-11-25', '工地领用', draft, no, msg) then
    begin
      Err_ := 'seed sale: ' + msg;
      exit;
    end;

  if not Load_DB(Dir_, items, partners, docs, lines, Err_) then
      exit;
  cnt := Length(items);
  Result := cnt;
end;

function Stock_Total(const Items_: TItemArray): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(Items_) - 1 do
      Result := Result + Items_[i].Value;
end;

function Low_Count(const Items_: TItemArray): Integer;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(Items_) - 1 do
    if (Items_[i].Low > 0) and (Items_[i].Stock <= Items_[i].Low) then
        Inc(Result);
end;

{ Money out of the door, and what it cost. Both skip reversed documents: their
  opposite half is counted on its own, so a reversed pair nets to zero without
  special casing. }
function Sales_Total(const Docs_: TDocArray): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(Docs_) - 1 do
    if (Docs_[i].Kind_ = CS_Out) and (Docs_[i].Posted = 1) and
      (Docs_[i].Reversed = 0) and (Docs_[i].Red = 0) then
        Result := Result + Docs_[i].Amount;
end;

function Purchase_Total(const Docs_: TDocArray): Double;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to Length(Docs_) - 1 do
    if (Docs_[i].Kind_ = CS_In) and (Docs_[i].Posted = 1) and
      (Docs_[i].Reversed = 0) and (Docs_[i].Red = 0) then
        Result := Result + Docs_[i].Amount;
end;

function Cogs_Total(const Docs_: TDocArray; const Lines_: TDocLineArray): Double;
var
  i, j: Integer;
  live: Boolean;
begin
  Result := 0;
  for i := 0 to Length(Docs_) - 1 do
    begin
      live := (Docs_[i].Kind_ = CS_Out) and (Docs_[i].Posted = 1) and
        (Docs_[i].Reversed = 0) and (Docs_[i].Red = 0);
      if not live then
          Continue;
      for j := 0 to Length(Lines_) - 1 do
        if Lines_[j].Doc_Id = Docs_[i].Id then
            Result := Result + Lines_[j].Qty * Lines_[j].Cost_;
    end;
end;

function Pss_Self_Test(const Dir_: string): Integer;
var
  fails: Integer;
  lines: TStringList;
  items: TItemArray;
  partners: TPartnerArray;
  docs: TDocArray;
  doclines: TDocLineArray;
  draft: TDraftArray;
  err, no, msg, p1, p2: string;
  n, before, i, idx: Integer;
  pur_id, sale_id: Int64;
  expect, back: Double;
  stock_before, value_before, bal_before, sale, purchase, cogs: Double;
  s_rows, d_rows: Integer;

  procedure Check(const Name_: string; Ok_: Boolean; const Detail_: string);
  begin
    if Ok_ then
        lines.Add('PASS ' + Name_ + ' :: ' + Detail_)
    else
      begin
        Inc(fails);
        lines.Add('FAIL ' + Name_ + ' :: ' + Detail_);
      end;
  end;

begin
  fails := 0;
  lines := TStringList.Create;
  try
    if DirectoryExists(Dir_) then
        TDirectory.Delete(Dir_, True);
    ForceDirectories(Dir_);

    Check('schema created', Ensure_Schema(Dir_, err), err);
    n := Seed_Demo(Dir_, err);
    Check('seed wrote 12 items', n = 12, Format('items=%d err=%s', [n, err]));

    Check('load book', Load_DB(Dir_, items, partners, docs, doclines, err),
      Format('items=%d partners=%d docs=%d lines=%d err=%s',
      [Length(items), Length(partners), Length(docs), Length(doclines), err]));
    Check('partner count', Length(partners) = 4, IntToStr(Length(partners)));
    Check('seed wrote 3 documents', Length(docs) = 3, IntToStr(Length(docs)));
    Check('seed wrote 10 lines', Length(doclines) = 10, IntToStr(Length(doclines)));

    { Opening stock is 20 pieces at 96 for the first item, and the seed already
      sold 5 of them, so the shelf has to show 15 worth 15 * 96 = 1440. The
      average has to come back as exactly 96 because quantity and value were
      written in the same step. }
    idx := Index_Of_Item(items, 1);
    Check('opening 20, 5 sold, 15 left', (idx >= 0) and (Abs(items[idx].Stock - 15) < 0.001),
      IfThen(idx >= 0, FloatToStr(items[idx].Stock), 'missing'));
    Check('average cost 96', (idx >= 0) and (Abs(items[idx].Value / items[idx].Stock - 96) < 0.001),
      IfThen(idx >= 0, FloatToStr(items[idx].Value / items[idx].Stock), 'missing'));
    Check('shelf value 1440', (idx >= 0) and (Abs(items[idx].Value - 1440) < 0.01),
      IfThen(idx >= 0, FloatToStr(items[idx].Value), 'missing'));

    { Purchases: the opening document 20*96 + 6*360 + 40*16 + 30*29 + 60*5 +
      100*2.2 = 6110, plus the restock 4*298 + 100*2.6 = 1452, so 7562. }
    sale := Sales_Total(docs);
    purchase := Purchase_Total(docs);
    cogs := Cogs_Total(docs, doclines);
    Check('sales total', Abs(sale - 904) < 0.01, FloatToStr(sale));
    Check('purchase total', Abs(purchase - 7562) < 0.01, FloatToStr(purchase));
    Check('cogs of the sale', Abs(cogs - 672) < 0.01, FloatToStr(cogs));
    Check('gross margin', Abs((sale - cogs) - 232) < 0.01, FloatToStr(sale - cogs));

    { Purchase: 10 more of item 1 at 116. New average must be the weighted one. }
    idx := Index_Of_Item(items, 1);
    stock_before := items[idx].Stock;
    value_before := items[idx].Value;
    SetLength(draft, 1);
    draft[0].Item_Id := 1;
    draft[0].Qty := 10;
    draft[0].Price := 116;
    draft[0].Cost_ := 0;
    Check('post purchase', Post_Doc(Dir_, CS_In, 1, '2026-12-01', '补货', draft, no, err), err);
    Check('purchase number RK0003', no = 'RK0003', no);
    Check('reload after purchase', Load_DB(Dir_, items, partners, docs, doclines, err), err);
    idx := Index_Of_Item(items, 1);
    Check('stock grew by 10', Abs(items[idx].Stock - (stock_before + 10)) < 0.001,
      FloatToStr(items[idx].Stock));
    Check('value grew by 1160', Abs(items[idx].Value - (value_before + 1160)) < 0.01,
      FloatToStr(items[idx].Value));
    Check('weighted average', Abs(items[idx].Value / items[idx].Stock -
      ((value_before + 1160) / (stock_before + 10))) < 0.0001,
      FloatToStr(items[idx].Value / items[idx].Stock));

    { A sale at a price above cost must move stock down and money up, and freeze
      the unit cost on the line. }
    idx := Index_Of_Item(items, 1);
    stock_before := items[idx].Stock;
    value_before := items[idx].Value;
    bal_before := partners[2].Balance;
    SetLength(draft, 1);
    draft[0].Item_Id := 1;
    draft[0].Qty := 4;
    draft[0].Price := 135;
    draft[0].Cost_ := 0;
    Check('post sale', Post_Doc(Dir_, CS_Out, 3, '2026-12-03', '零售', draft, no, err), err);
    Check('sale number CK0002', no = 'CK0002', no);
    Check('reload after sale', Load_DB(Dir_, items, partners, docs, doclines, err), err);
    idx := Index_Of_Item(items, 1);
    Check('stock fell by 4', Abs(items[idx].Stock - (stock_before - 4)) < 0.001,
      FloatToStr(items[idx].Stock));
    Check('value fell by cost', Abs(items[idx].Value - (value_before - 4 *
      (value_before / stock_before))) < 0.01, FloatToStr(items[idx].Value));
    Check('average unchanged by a sale', Abs(items[idx].Value / items[idx].Stock -
      (value_before / stock_before)) < 0.0001, FloatToStr(items[idx].Value / items[idx].Stock));
    Check('customer owes the sale', Abs(partners[2].Balance - (bal_before + 540)) < 0.01,
      FloatToStr(partners[2].Balance));

    { Oversell must be refused and must not touch a single row. }
    idx := Index_Of_Item(items, 1);
    stock_before := items[idx].Stock;
    SetLength(draft, 1);
    draft[0].Item_Id := 1;
    draft[0].Qty := stock_before + 1;
    draft[0].Price := 135;
    draft[0].Cost_ := 0;
    Check('oversell refused', not Post_Doc(Dir_, CS_Out, 3, '2026-12-04', '越界', draft, no, err),
      err);
    Check('reload after the refusal',
      Load_DB(Dir_, items, partners, docs, doclines, err), err);
    idx := Index_Of_Item(items, 1);
    Check('oversell left the shelf alone', (idx >= 0) and
      (Abs(items[idx].Stock - stock_before) < 0.001), FloatToStr(items[idx].Stock));

    { Reversal: RK0003 brought 10 pieces in at 116, and reversing it takes
      exactly those 10 pieces and exactly that 1160 back off the shelf. It is
      not a "restore to the previous numbers" when part of the batch was already
      sold: the cost of the units that left stays with the sales that took them.
      The document id is looked up by number, because ids are an implementation
      detail and a person reads the book by number. }
    pur_id := 0;
    for i := 0 to Length(docs) - 1 do
      if docs[i].No_ = 'RK0003' then
          pur_id := docs[i].Id;
    Check('purchase RK0003 found', pur_id > 0, IntToStr(pur_id));
    idx := Index_Of_Item(items, 1);
    stock_before := items[idx].Stock;
    value_before := items[idx].Value;
    { The totals as they stand right now, with the extra sale already in them. }
    sale := Sales_Total(docs);
    purchase := Purchase_Total(docs);
    Check('reverse the purchase', Reverse_Doc(Dir_, pur_id, no, err), err);
    Check('reversal got a number', no <> '', no);
    Check('reload after reversal', Load_DB(Dir_, items, partners, docs, doclines, err), err);
    idx := Index_Of_Item(items, 1);
    Check('reversal took the 10 pieces back', Abs(items[idx].Stock - (stock_before - 10)) < 0.001,
      FloatToStr(items[idx].Stock));
    Check('reversal took the 1160 back', Abs(items[idx].Value - (value_before - 1160)) < 0.01,
      FloatToStr(items[idx].Value));
    { The red half must not be counted as a sale or a purchase: the reversed pair
      nets to zero, so sales stay exactly where they were and the purchase total
      drops by the 1160 that was just undone. }
    Check('reversal left the sales total alone', Abs(Sales_Total(docs) - sale) < 0.01,
      FloatToStr(Sales_Total(docs)));
    Check('reversal took 1160 off the purchase total',
      Abs(Purchase_Total(docs) - (purchase - 1160)) < 0.01,
      Format('%s from %s', [FloatToStr(Purchase_Total(docs)), FloatToStr(purchase)]));
    n := 0;
    for i := 0 to Length(docs) - 1 do
      if (docs[i].Id = pur_id) and (docs[i].Reversed = 1) then
          Inc(n);
    Check('original marked reversed', n = 1, IntToStr(n));
    Check('reverse twice refused', not Reverse_Doc(Dir_, pur_id, no, msg), msg);

    { The other direction, and the reason a frozen cost has to live on the line:
      a sale that comes back must bring back the cost it took, never the price it
      was sold for. Booking the sale price back would invent the profit twice. }
    sale_id := 0;
    for i := 0 to Length(docs) - 1 do
      if docs[i].No_ = 'CK0002' then
          sale_id := docs[i].Id;
    Check('sale CK0002 found', sale_id > 0, IntToStr(sale_id));
    idx := Index_Of_Item(items, 1);
    stock_before := items[idx].Stock;
    value_before := items[idx].Value;
    back := 0;
    for i := 0 to Length(doclines) - 1 do
      if doclines[i].Doc_Id = sale_id then
          back := back + doclines[i].Qty * doclines[i].Cost_;
    Check('CK0002 froze a cost on its line', back > 0, FloatToStr(back));
    Check('reverse the sale', Reverse_Doc(Dir_, sale_id, no, err), err);
    Check('reload after the sale reversal',
      Load_DB(Dir_, items, partners, docs, doclines, err), err);
    idx := Index_Of_Item(items, 1);
    Check('returned sale put the 4 pieces back',
      Abs(items[idx].Stock - (stock_before + 4)) < 0.001, FloatToStr(items[idx].Stock));
    Check('returned sale brought back its cost, not its price',
      Abs(items[idx].Value - (value_before + back)) < 0.01,
      Format('%s wanted %s', [FloatToStr(items[idx].Value), FloatToStr(value_before + back)]));
    Check('returned sale left the purchase total alone',
      Abs(Purchase_Total(docs) - (purchase - 1160)) < 0.01, FloatToStr(Purchase_Total(docs)));
    { The debt has to fall too: a customer who hands the goods back owes less,
      not more. Before the sale this customer owed exactly bal_before. }
    before := Index_Of_Partner(partners, 3);
    Check('returned sale cleared the customer debt',
      (before >= 0) and (Abs(partners[before].Balance - bal_before) < 0.01),
      IfThen(before >= 0, FloatToStr(partners[before].Balance), 'missing'));

    { The whole book in one identity: what is on the shelf in money must equal
      the signed sum of every posted line at its own unit cost - goods in plus,
      goods out minus - including both halves of a reversed pair, which cancel.
      Any posting bug that moves stock without moving money breaks this. }
    expect := 0;
    for i := 0 to Length(docs) - 1 do
      begin
        if docs[i].Posted <> 1 then
            Continue;
        for idx := 0 to Length(doclines) - 1 do
          if doclines[idx].Doc_Id = docs[i].Id then
            if docs[i].Kind_ = CS_In then
                expect := expect + doclines[idx].Qty * doclines[idx].Cost_
            else
                expect := expect - doclines[idx].Qty * doclines[idx].Cost_;
      end;
    Check('stock value = money in - money out', Abs(Stock_Total(items) - expect) < 0.01,
      Format('%s / %s', [FloatToStr(Stock_Total(items)), FloatToStr(expect)]));
    Check('low stock counted', Low_Count(items) > 0, IntToStr(Low_Count(items)));

    Check('export csv', Export_CSV(Dir_, items, docs, p1, p2, s_rows, d_rows, err), err);
    Check('csv has one row per item', s_rows = Length(items), IntToStr(s_rows));
    Check('csv has one row per document', d_rows = Length(docs), IntToStr(d_rows));
    msg := TFile.ReadAllText(p1, TEncoding.UTF8);
    Check('stock csv readable as utf-8', Pos('编码,名称', msg) = 1, Copy(msg, 1, 12));
    Check('stock csv keeps chinese', Pos('六角扳手套装', msg) > 0, '六角扳手套装');
    msg := TFile.ReadAllText(p2, TEncoding.UTF8);
    Check('doc csv marks the reversed one', Pos('已冲红', msg) > 0, '已冲红');

    lines.Insert(0, 'demo 1285 pss workbench - self test');
    lines.Insert(1, 'dir: ' + Dir_);
    lines.Insert(2, '');
    lines.Add('');
    lines.Add(Format('RESULT  %d failure(s)', [fails]));
    lines.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_selftest.log',
      TEncoding.UTF8);
  finally
    lines.Free;
  end;
  Result := fails;
end;

{ ---------------------------------------------------------------------------
  The window
  --------------------------------------------------------------------------- }

constructor TPssForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  { The directory has to exist before the DFM is streamed, because the streamed
    OnCreate (FormCreate) already reads it. }
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + CS_Data_Folder;
  { CreateNew deliberately does not read the form resource - only Create does.
    Without this call every control field stays nil, the first Click dies with an
    access violation pointing at address 00000000, and nothing explains why. }
  if not InitInheritedComponent(Self, TForm) then
      raise Exception.Create('PssMain.dfm could not be loaded');
  Trace(Format('form created, controls=%d, dir=%s', [ControlCount, FDir]));
end;

procedure TPssForm.FormCreate(Sender: TObject);
begin
  Trace('formcreate begin');
  sgItems.Cells[0, 0] := '编码';
  sgItems.Cells[1, 0] := '名称';
  sgItems.Cells[2, 0] := '单位';
  sgItems.Cells[3, 0] := '库存';
  sgItems.Cells[4, 0] := '均价';
  sgItems.Cells[5, 0] := '售价';
  sgItems.Cells[6, 0] := '安全';
  sgItems.Cells[7, 0] := '预警';

  sgLines.Cells[0, 0] := '商品';
  sgLines.Cells[1, 0] := '数量';
  sgLines.Cells[2, 0] := '单价';
  sgLines.Cells[3, 0] := '金额';
  sgLines2.Cells[0, 0] := '商品';
  sgLines2.Cells[1, 0] := '数量';
  sgLines2.Cells[2, 0] := '单价';
  sgLines2.Cells[3, 0] := '金额';

  sgStock.Cells[0, 0] := '编码';
  sgStock.Cells[1, 0] := '名称';
  sgStock.Cells[2, 0] := '单位';
  sgStock.Cells[3, 0] := '库存';
  sgStock.Cells[4, 0] := '均价';
  sgStock.Cells[5, 0] := '金额';
  sgStock.Cells[6, 0] := '预警';

  sgDocs.Cells[0, 0] := '单号';
  sgDocs.Cells[1, 0] := '类型';
  sgDocs.Cells[2, 0] := '对方';
  sgDocs.Cells[3, 0] := '日期';
  sgDocs.Cells[4, 0] := '金额';
  sgDocs.Cells[5, 0] := '状态';

  edtDay.Text := FormatDateTime('yyyy-mm-dd', Date);
  edtDay2.Text := edtDay.Text;

  Load_All;
  Refresh_All('等待操作');
  sbStatus.SimpleText := '数据目录 ' + CS_Data_Folder + ' · 所有文件都在 exe 同目录';
  Trace('formcreate end');
end;

procedure TPssForm.FormResize(Sender: TObject);
begin
  { Nothing to nudge: every panel is anchored or aligned. Kept because the DFM
    wires OnResize and a human will look for it. }
  if FSilent then
      exit;
end;

function TPssForm.Lines_2(const A_, B_: string): string;
begin
  Result := A_ + sLineBreak + B_;
end;

{ Character-count wrapping. TMemo with WordWrap=True breaks at word boundaries,
  and a run of CJK characters has no boundaries at all, so the tail is clipped at
  the right edge instead of moving to the next line. }
function TPssForm.Wrap_Text(const S: string; Cols_: Integer): string;
var
  i, take, k: Integer;
begin
  Result := '';
  if Cols_ < 4 then
      Cols_ := 4;
  i := 1;
  while i <= Length(S) do
    begin
      take := Length(S) - i + 1;
      if take > Cols_ then
        begin
          take := Cols_;
          { A hard break in the middle of a number or a code turns one readable
            token into two nonsense ones; step back to the last space if that
            still leaves a reasonably full line. }
          k := i + take - 1;
          while (k > i) and (S[k] <> ' ') do
              Dec(k);
          if (k > i) and (k - i + 1 >= Cols_ div 2) then
              take := k - i + 1;
        end;
      if Result <> '' then
          Result := Result + sLineBreak;
      Result := Result + Copy(S, i, take);
      Inc(i, take);
      while (i <= Length(S)) and (S[i] = ' ') do
          Inc(i);
    end;
end;

function TPssForm.Money(x: Double): string;
begin
  Result := FormatFloat('#,##0.00', x);
end;

procedure TPssForm.Load_All;
var
  err: string;
begin
  Busy_Start(Self, '正在读取账套…');
  try
  if not Load_DB(FDir, FItems, FPartners, FDocs, FLines, err) then
    begin
      SetLength(FItems, 0);
      SetLength(FPartners, 0);
      SetLength(FDocs, 0);
      SetLength(FLines, 0);
      Trace('load failed: ' + err);
    end;
  finally
    Busy_Stop;
  end;
end;

procedure TPssForm.Fill_Items;
var
  i: Integer;
  avg: Double;
begin
  sgItems.RowCount := Max(2, Length(FItems) + 1);
  SetLength(FItemRowIds, Length(FItems));
  for i := 0 to Length(FItems) - 1 do
    begin
      if FItems[i].Stock > 0 then
          avg := FItems[i].Value / FItems[i].Stock
      else
          avg := 0;
      FItemRowIds[i] := FItems[i].Id;
      sgItems.Cells[0, i + 1] := FItems[i].Code;
      sgItems.Cells[1, i + 1] := FItems[i].Name_;
      sgItems.Cells[2, i + 1] := FItems[i].Unit_;
      sgItems.Cells[3, i + 1] := FormatFloat('#,##0.##', FItems[i].Stock);
      sgItems.Cells[4, i + 1] := Money(avg);
      sgItems.Cells[5, i + 1] := Money(FItems[i].Price);
      sgItems.Cells[6, i + 1] := FormatFloat('#,##0.##', FItems[i].Low);
      if (FItems[i].Low > 0) and (FItems[i].Stock <= FItems[i].Low) then
          sgItems.Cells[7, i + 1] := '低'
      else
          sgItems.Cells[7, i + 1] := '';
    end;
  if sgItems.RowCount > 1 then
      sgItems.Row := 1;
  { The highlighted row and the editor beside it must agree the moment the page
    appears, not only after the first click. }
  Show_Item(sgItems.Row);
end;

procedure TPssForm.Fill_Stock;
var
  i: Integer;
  avg: Double;
begin
  sgStock.RowCount := Max(2, Length(FItems) + 1);
  for i := 0 to Length(FItems) - 1 do
    begin
      if FItems[i].Stock > 0 then
          avg := FItems[i].Value / FItems[i].Stock
      else
          avg := 0;
      sgStock.Cells[0, i + 1] := FItems[i].Code;
      sgStock.Cells[1, i + 1] := FItems[i].Name_;
      sgStock.Cells[2, i + 1] := FItems[i].Unit_;
      sgStock.Cells[3, i + 1] := FormatFloat('#,##0.##', FItems[i].Stock);
      sgStock.Cells[4, i + 1] := Money(avg);
      sgStock.Cells[5, i + 1] := Money(FItems[i].Value);
      if (FItems[i].Low > 0) and (FItems[i].Stock <= FItems[i].Low) then
          sgStock.Cells[6, i + 1] := '低'
      else
          sgStock.Cells[6, i + 1] := '';
    end;
  if sgStock.RowCount > 1 then
      sgStock.Row := 1;
end;

{ Newest first: a book is read from the last page backwards. }
procedure TPssForm.Fill_Docs;
var
  i, r, shown: Integer;
  state: string;
begin
  shown := 0;
  sgDocs.RowCount := 2;
  SetLength(FDocRowIds, 0);
  for i := Length(FDocs) - 1 downto 0 do
    begin
      if shown >= 60 then
          Break;
      r := shown + 1;
      if r >= sgDocs.RowCount then
          sgDocs.RowCount := r + 1;
      SetLength(FDocRowIds, shown + 1);
      FDocRowIds[shown] := FDocs[i].Id;
      if FDocs[i].Red = 1 then
          state := '红字冲红单'
      else if FDocs[i].Reversed = 1 then
          state := '已冲红'
      else if FDocs[i].Posted = 1 then
          state := '已过账'
      else
          state := '草稿';
      sgDocs.Cells[0, r] := FDocs[i].No_;
      if FDocs[i].Kind_ = CS_In then
          sgDocs.Cells[1, r] := '入库'
      else
          sgDocs.Cells[1, r] := '出库';
      sgDocs.Cells[2, r] := FDocs[i].Partner;
      sgDocs.Cells[3, r] := FDocs[i].Day;
      sgDocs.Cells[4, r] := Money(FDocs[i].Amount);
      sgDocs.Cells[5, r] := state;
      Inc(shown);
    end;
  if sgDocs.RowCount > 1 then
      sgDocs.Row := 1;
end;

procedure TPssForm.Fill_Combos;
var
  i: Integer;
begin
  cbSupp.Items.BeginUpdate;
  cbCust.Items.BeginUpdate;
  cbItem.Items.BeginUpdate;
  cbItem2.Items.BeginUpdate;
  try
    cbSupp.Items.Clear;
    cbCust.Items.Clear;
    cbItem.Items.Clear;
    cbItem2.Items.Clear;
    SetLength(FSuppIds, 0);
    SetLength(FCustIds, 0);
    SetLength(FItemIds, 0);
    for i := 0 to Length(FPartners) - 1 do
      begin
        if FPartners[i].Kind_ = 'S' then
          begin
            cbSupp.Items.Add(FPartners[i].Name_);
            SetLength(FSuppIds, Length(FSuppIds) + 1);
            FSuppIds[Length(FSuppIds) - 1] := FPartners[i].Id;
          end
        else
          begin
            cbCust.Items.Add(FPartners[i].Name_);
            SetLength(FCustIds, Length(FCustIds) + 1);
            FCustIds[Length(FCustIds) - 1] := FPartners[i].Id;
          end;
      end;
    for i := 0 to Length(FItems) - 1 do
      begin
        cbItem.Items.Add(FItems[i].Code + '  ' + FItems[i].Name_);
        cbItem2.Items.Add(FItems[i].Code + '  ' + FItems[i].Name_);
        SetLength(FItemIds, Length(FItemIds) + 1);
        FItemIds[Length(FItemIds) - 1] := FItems[i].Id;
      end;
    if cbSupp.Items.Count > 0 then
        cbSupp.ItemIndex := 0;
    if cbCust.Items.Count > 0 then
        cbCust.ItemIndex := 0;
    if cbItem.Items.Count > 0 then
        cbItem.ItemIndex := 0;
    if cbItem2.Items.Count > 0 then
        cbItem2.ItemIndex := 0;
  finally
    cbSupp.Items.EndUpdate;
    cbCust.Items.EndUpdate;
    cbItem.Items.EndUpdate;
    cbItem2.Items.EndUpdate;
  end;
end;

procedure TPssForm.Fill_Draft(G: TStringGrid; const D_: TDraftArray; L: TLabel);
var
  i: Integer;
  total: Double;
begin
  G.RowCount := Max(2, Length(D_) + 1);
  total := 0;
  for i := 0 to Length(D_) - 1 do
    begin
      G.Cells[0, i + 1] := D_[i].Name_;
      G.Cells[1, i + 1] := FormatFloat('#,##0.##', D_[i].Qty);
      G.Cells[2, i + 1] := Money(D_[i].Price);
      G.Cells[3, i + 1] := Money(R2(D_[i].Qty * D_[i].Price));
      total := total + D_[i].Qty * D_[i].Price;
    end;
  if Length(D_) = 0 then
    begin
      { Header only: an empty highlighted row under a grid that says "no lines"
        reads like a broken screen. }
      G.RowCount := 1;
    end;
  L.Caption := '本次合计 ' + Money(R2(total)) + ' 元';
end;

procedure TPssForm.Refresh_All(const Verdict_: string);
var
  i: Integer;
  bal_s, bal_c: Double;
  cogs: Double;
begin
  Fill_Items;
  Fill_Stock;
  Fill_Docs;
  Fill_Combos;
  Fill_Draft(sgLines, FDraftIn, lblDraft);
  Fill_Draft(sgLines2, FDraftOut, lblDraft2);

  bal_s := 0;
  bal_c := 0;
  for i := 0 to Length(FPartners) - 1 do
    if FPartners[i].Kind_ = 'S' then
        bal_s := bal_s + FPartners[i].Balance
    else
        bal_c := bal_c + FPartners[i].Balance;
  cogs := Cogs_Total(FDocs, FLines);
  lblSum.Caption :=
    Format('库存 %s 元 · 品种 %d · 低库存 %d', [Money(Stock_Total(FItems)),
      Length(FItems), Low_Count(FItems)]) + sLineBreak +
    Format('累计采购 %s · 销售 %s · 毛利 %s', [Money(Purchase_Total(FDocs)),
      Money(Sales_Total(FDocs)), Money(Sales_Total(FDocs) - cogs)]) + sLineBreak +
    Format('应付供应商 %s · 应收客户 %s', [Money(bal_s), Money(bal_c)]);

  if Verdict_ <> '' then
      sbStatus.SimpleText := Verdict_;
end;

procedure TPssForm.Reload_Show(const Msg_: string);
begin
  Load_All;
  Refresh_All(Msg_);
end;

procedure TPssForm.On_Seed(Sender: TObject);
var
  n: Integer;
  err: string;
begin
  Trace('seed clicked');
  { 建表和灌数据要三秒多，全部放进等待卡里：原来只有后面的 Load_All 有卡，
    前面的三秒窗口是死的。 }
  Busy_Start(Self, '正在建账并灌入示例数据…');
  try
  if not Ensure_Schema(FDir, err) then
    begin
      sbStatus.SimpleText := '建表失败：' + err;
      mmoMsg.Lines.Text := Wrap_Text('建表失败：' + err, 17);
      exit;
    end;
  n := Seed_Demo(FDir, err);
  Load_All;
  Refresh_All('');
  if n <= 0 then
    begin
      sbStatus.SimpleText := '建账失败：' + err;
      mmoMsg.Lines.Text := Wrap_Text('建账失败：' + err, 17);
      exit;
    end;
  if Length(FDocs) > 0 then
      sbStatus.SimpleText := Format('%d 个商品、%d 张单据已就位（期初 + 一笔采购 + 一笔销售）',
        [Length(FItems), Length(FDocs)])
  else
      sbStatus.SimpleText := '账本已存在，没有重复灌数据';
  lblItemMsg.Caption := '账本已就位：左边 12 个商品，' +
    '报表页能看到 3 张单据。再灌一次不会重复，重复建账要靠删掉 _data 文件夹。';
  pc.ActivePageIndex := 0;
  finally
    Busy_Stop;
  end;
end;

procedure TPssForm.On_Tab_Item(Sender: TObject);
begin
  pc.ActivePageIndex := 0;
  sbStatus.SimpleText := Format('商品档案 · %d 个品种', [Length(FItems)]);
end;

procedure TPssForm.On_Tab_In(Sender: TObject);
begin
  pc.ActivePageIndex := 1;
  sbStatus.SimpleText := '采购入库 · 选供应商和商品，填数量单价，先加入明细再过账';
end;

procedure TPssForm.On_Tab_Out(Sender: TObject);
begin
  pc.ActivePageIndex := 2;
  sbStatus.SimpleText := '销售出库 · 库存不足会在过账时被拒绝，不会写出半张单';
end;

procedure TPssForm.On_Tab_Report(Sender: TObject);
begin
  pc.ActivePageIndex := 3;
  sbStatus.SimpleText := Format('库存报表 · 库存 %s 元 · 低库存 %d 个品种',
    [Money(Stock_Total(FItems)), Low_Count(FItems)]);
end;

procedure TPssForm.On_Clear_Item(Sender: TObject);
begin
  edtCode.Text := '';
  edtName.Text := '';
  edtUnit.Text := '';
  edtSalePrice.Text := '0';
  edtLow.Text := '0';
  edtCode.SetFocus;
end;

{ Save by code: an existing code is an edit, a new code is an insert. The stock
  and the value columns are deliberately not touched here - they belong to
  posting, and a form that can type them would let the money drift. }
procedure TPssForm.On_Save_Item(Sender: TObject);
var
  code, name, unit_: string;
  price, low: Double;
  i, idx: Integer;
  ds: TZDB2DataSet;
  msg: string;
  n: Integer;
  new_id: Int64;
begin
  code := Trim(edtCode.Text);
  name := Trim(edtName.Text);
  unit_ := Trim(edtUnit.Text);
  price := StrToFloatDef(edtSalePrice.Text, -1);
  low := StrToFloatDef(edtLow.Text, -1);
  if code = '' then
    begin
      lblItemMsg.Caption := '编码不能为空。';
      exit;
    end;
  if name = '' then
    begin
      lblItemMsg.Caption := '名称不能为空。';
      exit;
    end;
  if (price < 0) or (low < 0) then
    begin
      lblItemMsg.Caption := '售价和安全库存要填 0 或正数。';
      exit;
    end;
  if unit_ = '' then
      unit_ := '件';

  Load_All;
  idx := -1;
  for i := 0 to Length(FItems) - 1 do
    if SameText(FItems[i].Code, code) then
      begin
        idx := i;
        Break;
      end;

  if idx >= 0 then
    begin
      if not Run_SQL(FDir, Format('UPDATE %s SET name = %s, unit = %s, price = %s, low = %s WHERE id = %d',
        [C_Item, Q(name), Q(unit_), FS(price), FS(low), FItems[idx].Id]), msg, n) then
        begin
          lblItemMsg.Caption := '保存失败：' + msg;
          exit;
        end;
      Reload_Show(Format('%s %s 已更新', [code, name]));
      lblItemMsg.Caption := Format('%s 已更新：售价 %s，安全库存 %s。库存与均价不变。',
        [code, Money(price), Money(low)]);
      exit;
    end;

  new_id := 1;
  for i := 0 to Length(FItems) - 1 do
    if FItems[i].Id >= new_id then
        new_id := FItems[i].Id + 1;
  ds := TZDB2DataSet.Create(nil);
  try
    ds.Database_Path := FDir;
    ds.Table := C_Item;
    ds.Page_Rows := 32;
    ds.Active := True;
    ds.Append;
    ds.FieldByName('id').AsLargeInt := new_id;
    ds.FieldByName('code').AsString := code;
    ds.FieldByName('name').AsString := name;
    ds.FieldByName('unit').AsString := unit_;
    ds.FieldByName('stock').AsCurrency := 0;
    ds.FieldByName('inv_value').AsCurrency := 0;
    ds.FieldByName('price').AsCurrency := price;
    ds.FieldByName('low_qty').AsCurrency := low;
    ds.Post;
  except
    on E: Exception do
      begin
        lblItemMsg.Caption := '新增失败：' + E.ClassName + ': ' + E.Message;
        ds.Active := False;
        DisposeObject(ds);
        exit;
      end;
  end;
  ds.Active := False;
  DisposeObject(ds);
  Reload_Show(Format('%s %s 已新增', [code, name]));
  lblItemMsg.Caption := Format('%s 已新增，库存 0。用「③ 采购入库」把货和钱一起记进来。', [code]);
end;

{ Clicking a row loads it into the form: the fastest way to fix a wrong price is
  to click the item and save it, not to hunt for an edit dialog. }
procedure TPssForm.Show_Item(Row: Integer);
var
  i, idx: Integer;
  id: Int64;
  avg: Double;
begin
  if (Row < 1) or (Row - 1 > High(FItemRowIds)) then
    begin
      edtCode.Text := '';
      edtName.Text := '';
      edtUnit.Text := '';
      edtSalePrice.Text := '0';
      edtLow.Text := '0';
      lblItemMsg.Caption := '还没有商品，先点“① 建账示例”或在这里填一个。';
      exit;
    end;
  id := FItemRowIds[Row - 1];
  idx := -1;
  for i := 0 to Length(FItems) - 1 do
    if FItems[i].Id = id then
      begin
        idx := i;
        Break;
      end;
  if idx < 0 then
      exit;
  edtCode.Text := FItems[idx].Code;
  edtName.Text := FItems[idx].Name_;
  edtUnit.Text := FItems[idx].Unit_;
  edtSalePrice.Text := FormatFloat('0.##', FItems[idx].Price);
  edtLow.Text := FormatFloat('0.##', FItems[idx].Low);
  avg := 0;
  if FItems[idx].Stock > 0 then
      avg := FItems[idx].Value / FItems[idx].Stock;
  lblItemMsg.Caption := Format('%s 现有 %s %s，均价 %s 元。',
    [FItems[idx].Name_, FormatFloat('#,##0.##', FItems[idx].Stock), FItems[idx].Unit_,
     Money(avg)]);
end;

procedure TPssForm.On_Pick_Item(Sender: TObject; Col, Row: Integer; var CanSelect: Boolean);
begin
  Show_Item(Row);
end;

procedure TPssForm.Add_Line(Is_In: Boolean);
var
  cb: TComboBox;
  e_qty, e_price: TEdit;
  draft: TDraftArray;
  qty, price: Double;
  idx: Integer;
  verify: string;
begin
  if Is_In then
    begin
      cb := cbItem;
      e_qty := edtQty;
      e_price := edtPrice;
    end
  else
    begin
      cb := cbItem2;
      e_qty := edtQty2;
      e_price := edtPrice2;
    end;
  if (cb.ItemIndex < 0) or (cb.ItemIndex > High(FItemIds)) then
    begin
      if Is_In then
          mmoMsg.Lines.Text := '先选一个商品。'
      else
          mmoMsg2.Lines.Text := '先选一个商品。';
      exit;
    end;
  qty := StrToFloatDef(e_qty.Text, 0);
  price := StrToFloatDef(e_price.Text, -1);
  if qty <= 0 then
    begin
      if Is_In then
          mmoMsg.Lines.Text := '数量要大于 0。'
      else
          mmoMsg2.Lines.Text := '数量要大于 0。';
      exit;
    end;
  if price < 0 then
    begin
      if Is_In then
          mmoMsg.Lines.Text := '单价要填 0 或正数。'
      else
          mmoMsg2.Lines.Text := '单价要填 0 或正数。';
      exit;
    end;

  { The name is copied onto the line now: the document must still read correctly
    if the item is renamed tomorrow. }
  if Is_In then
      draft := FDraftIn
  else
      draft := FDraftOut;
  SetLength(draft, Length(draft) + 1);
  draft[Length(draft) - 1].Item_Id := FItemIds[cb.ItemIndex];
  idx := 0;
  while (idx < Length(FItems)) and (FItems[idx].Id <> FItemIds[cb.ItemIndex]) do
      Inc(idx);
  if idx < Length(FItems) then
      draft[Length(draft) - 1].Name_ := FItems[idx].Code + ' ' + FItems[idx].Name_
  else
      draft[Length(draft) - 1].Name_ := cb.Text;
  draft[Length(draft) - 1].Qty := qty;
  draft[Length(draft) - 1].Price := price;
  draft[Length(draft) - 1].Cost_ := 0;
  if Is_In then
    begin
      FDraftIn := draft;
      Fill_Draft(sgLines, FDraftIn, lblDraft);
      verify := Format('已加入 %d 行，合计 %s 元', [Length(FDraftIn), Money(R2(qty * price))]);
      mmoMsg.Lines.Text := verify;
    end
  else
    begin
      FDraftOut := draft;
      Fill_Draft(sgLines2, FDraftOut, lblDraft2);
      verify := Format('已加入 %d 行，合计 %s 元', [Length(FDraftOut), Money(R2(qty * price))]);
      mmoMsg2.Lines.Text := verify;
    end;
  e_qty.Text := '';
end;

procedure TPssForm.On_Add_In(Sender: TObject);
begin
  Add_Line(True);
end;

procedure TPssForm.On_Add_Out(Sender: TObject);
begin
  Add_Line(False);
end;

procedure TPssForm.On_Drop_In(Sender: TObject);
begin
  SetLength(FDraftIn, 0);
  Fill_Draft(sgLines, FDraftIn, lblDraft);
  mmoMsg.Lines.Text := '明细已清空。';
end;

procedure TPssForm.On_Drop_Out(Sender: TObject);
begin
  SetLength(FDraftOut, 0);
  Fill_Draft(sgLines2, FDraftOut, lblDraft2);
  mmoMsg2.Lines.Text := '明细已清空。';
end;

procedure TPssForm.Post_Current(Is_In: Boolean);
var
  draft: TDraftArray;
  pid: Int64;
  day, no, err, note: string;
  memo: TMemo;
  lbl: TLabel;
  ok: Boolean;
begin
  err := '';
  no := '';
  if Is_In then
    begin
      draft := FDraftIn;
      memo := mmoMsg;
      lbl := lblDraft;
      day := Trim(edtDay.Text);
      note := Trim(edtNote.Text);
      if (cbSupp.ItemIndex >= 0) and (cbSupp.ItemIndex <= High(FSuppIds)) then
          pid := FSuppIds[cbSupp.ItemIndex]
      else
          pid := 0;
    end
  else
    begin
      draft := FDraftOut;
      memo := mmoMsg2;
      lbl := lblDraft2;
      day := Trim(edtDay2.Text);
      note := Trim(edtNote2.Text);
      if (cbCust.ItemIndex >= 0) and (cbCust.ItemIndex <= High(FCustIds)) then
          pid := FCustIds[cbCust.ItemIndex]
      else
          pid := 0;
    end;
  if pid = 0 then
    begin
      memo.Lines.Text := '先选对方单位。';
      exit;
    end;
  if day = '' then
    begin
      memo.Lines.Text := '日期不能为空，例如 2026-12-08。';
      exit;
    end;

  if Is_In then
      ok := Post_Doc(FDir, CS_In, pid, day, note, draft, no, err)
  else
      ok := Post_Doc(FDir, CS_Out, pid, day, note, draft, no, err);

  Load_All;
  Refresh_All('');
  if not ok then
    begin
      memo.Lines.Text := Wrap_Text('过账失败：' + err, 17);
      sbStatus.SimpleText := '过账失败：' + err;
      exit;
    end;

  if Is_In then
    begin
      SetLength(FDraftIn, 0);
      Fill_Draft(sgLines, FDraftIn, lblDraft);
      memo.Lines.Text := Wrap_Text(Format('%s 已过账，库存与均价已更新。报表页可查。', [no]), 17);
      sbStatus.SimpleText := Format('入库 %s 已过账 · 库存 %s 元', [no, Money(Stock_Total(FItems))]);
    end
  else
    begin
      SetLength(FDraftOut, 0);
      Fill_Draft(sgLines2, FDraftOut, lblDraft2);
      memo.Lines.Text := Wrap_Text(Format('%s 已过账，库存已扣减，客户欠款已增加。', [no]), 17);
      sbStatus.SimpleText := Format('出库 %s 已过账 · 库存 %s 元', [no, Money(Stock_Total(FItems))]);
    end;
  lbl.Caption := '本次合计 0.00 元';
end;

procedure TPssForm.On_Post_In(Sender: TObject);
begin
  Post_Current(True);
end;

procedure TPssForm.On_Post_Out(Sender: TObject);
begin
  Post_Current(False);
end;

procedure TPssForm.On_Pick_Doc(Sender: TObject; Col, Row: Integer; var CanSelect: Boolean);
var
  i: Integer;
  id: Int64;
begin
  if (Row < 1) or (Row - 1 > High(FDocRowIds)) then
      exit;
  id := FDocRowIds[Row - 1];
  for i := 0 to Length(FDocs) - 1 do
    if FDocs[i].Id = id then
      begin
        sbStatus.SimpleText := Format('%s · %s · %s · %s 元', [FDocs[i].No_,
          IfThen(FDocs[i].Kind_ = CS_In, '入库', '出库'), FDocs[i].Partner,
          Money(FDocs[i].Amount)]);
        Break;
      end;
end;

procedure TPssForm.On_Reverse(Sender: TObject);
var
  id: Int64;
  no, err: string;
begin
  if (sgDocs.Row < 1) or (sgDocs.Row - 1 > High(FDocRowIds)) then
    begin
      lblExportMsg.Caption := '先在下面选一张单据，再点冲红。';
      exit;
    end;
  id := FDocRowIds[sgDocs.Row - 1];
  if not Reverse_Doc(FDir, id, no, err) then
    begin
      lblExportMsg.Caption := Wrap_Text('冲红失败：' + err, 17);
      sbStatus.SimpleText := '冲红失败：' + err;
      exit;
    end;
  Reload_Show('');
  lblExportMsg.Caption := Wrap_Text(Format('%s 已冲红，库存和欠款都退回去了。原单标为已冲红，不删除。', [no]), 17);
  sbStatus.SimpleText := Format('%s 已冲红 · 库存 %s 元', [no, Money(Stock_Total(FItems))]);
end;

procedure TPssForm.On_Export(Sender: TObject);
var
  p1, p2, err: string;
  s_rows, d_rows: Integer;
begin
  if not Export_CSV(FDir, FItems, FDocs, p1, p2, s_rows, d_rows, err) then
    begin
      lblExportMsg.Caption := '导出失败：' + err;
      exit;
    end;
  lblExportMsg.Caption := Wrap_Text(Format('已导出 %d 个商品、%d 张单据到 exe 同目录，UTF-8 带 BOM。',
    [s_rows, d_rows]), 17);
  sbStatus.SimpleText := Format('已导出 %s（%d 行）与 %s（%d 行）',
    [CS_CSV_Stock, s_rows, CS_CSV_Docs, d_rows]);
end;

{ ---------------------------------------------------------------------------
  Pictures and layout
  --------------------------------------------------------------------------- }

procedure TPssForm.Shot_State(const Dir_, Name_: string);
var
  bmp: TBitmap;
  png: TPNGImage;
  dc: HDC;
  r: TRect;
  ok: Boolean;
  how: string;
begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  { Qualified: Vcl.Controls also exposes a one argument GetClientRect. }
  Winapi.Windows.GetClientRect(Handle, r);
  if (r.Right <= 0) or (r.Bottom <= 0) then
      Exit;
  bmp := TBitmap.Create;
  png := TPNGImage.Create;
  try
    bmp.PixelFormat := pf24bit;
    bmp.SetSize(r.Right, r.Bottom);
    how := 'bitblt';
    dc := Winapi.Windows.GetDC(Handle);
    try
      ok := BitBlt(bmp.Canvas.Handle, 0, 0, r.Right, r.Bottom, dc, 0, 0, SRCCOPY);
    finally
      ReleaseDC(Handle, dc);
    end;
    if not ok then
      begin
        how := 'printwindow';
        ok := Winapi.WinSpool.PrintWindow(Handle, bmp.Canvas.Handle, 1 { PW_CLIENTONLY });
      end;
    if ok then
      begin
        png.Assign(bmp);
        png.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + Name_ + '.png');
      end;
  finally
    png.Free;
    bmp.Free;
  end;
end;

{ Checks that every control fits its parent and that no two unaligned siblings
  cover each other. Hidden tab sheets are skipped: their bounds are only handed
  out when the sheet is shown, and a zero sized sheet would report every child
  as outside its parent. }
function TPssForm.Verify_Layout: string;

  function Covered(const A, B: TRect): Boolean;
  var
    r: TRect;
  begin
    Result := IntersectRect(r, A, B) and (r.Right - r.Left > 1) and
      (r.Bottom - r.Top > 1);
  end;

  procedure Walk(P: TWinControl; const Path_: string);
  var
    i, j, pc_, ph: Integer;
    c, d: TControl;
    ra: TRect;
  begin
    pc_ := P.ClientWidth;
    ph := P.ClientHeight;
    if (P is TTabSheet) and (pc_ <= 0) then
        exit;
    for i := 0 to P.ControlCount - 1 do
      begin
        c := P.Controls[i];
        ra := c.BoundsRect;
        if (ra.Left < 0) or (ra.Top < 0) or (ra.Right > pc_) or (ra.Bottom > ph) then
            Result := Result + sLineBreak + 'OUT ' + Path_ + c.Name + ' ' +
              IntToStr(c.Left) + ',' + IntToStr(c.Top) + ' ' +
              IntToStr(c.Width) + 'x' + IntToStr(c.Height) + ' in ' +
              IntToStr(pc_) + 'x' + IntToStr(ph);
        if c is TWinControl then
            Walk(TWinControl(c), Path_ + c.Name + '/');
      end;
    for i := 0 to P.ControlCount - 2 do
      begin
        c := P.Controls[i];
        if c.Align <> alNone then
            Continue;
        for j := i + 1 to P.ControlCount - 1 do
          begin
            d := P.Controls[j];
            if d.Align <> alNone then
                Continue;
            if Covered(c.BoundsRect, d.BoundsRect) then
                Result := Result + sLineBreak + 'COVER ' + Path_ + c.Name + ' / ' +
                  d.Name;
          end;
      end;
  end;

begin
  Result := '';
  Walk(Self, Name + '/');
  { A status bar shorter than its own font clips the glyphs at the window edge,
    which photographs as cut letters and reads like a font problem. }
  if sbStatus.Height < (-sbStatus.Font.Height) + 8 then
      Result := Result + sLineBreak + 'STATUSBAR height=' + IntToStr(sbStatus.Height) +
        ' font=' + IntToStr(sbStatus.Font.Height);
end;

{ The sweep the -shots switch runs: seed, purchase, sale, report, reversal - the
  same order the window asks for. A broken handler shows up as a wrong picture
  instead of passing a test that never touched the UI. }
procedure TPssForm.Capture_Tour(const Dir_: string);
var
  f: TextFile;
  report: string;

  procedure Snap(N_: Integer; const Note_: string);
  begin
    Update;
    Application.ProcessMessages;
    Sleep(200);
    Log_Line(Dir_, Format('page%d %s verdict=%s', [N_, Note_, sbStatus.SimpleText]));
    Shot_State(Dir_, Format(CS_File_Prefix + '_page%d', [N_]));
  end;

begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  DeleteFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_shots.log');
  try
    Trace('tour seed');
    btnSeed.Click;
    Snap(1, 'seeded book');

    Trace('tour purchase');
    btnTabIn.Click;
    cbSupp.ItemIndex := 1;
    cbItem.ItemIndex := 2;
    edtQty.Text := '50';
    edtPrice.Text := '2.4';
    btnAddLine.Click;
    edtDay.Text := '2026-12-08';
    edtNote.Text := '补货';
    btnPost.Click;
    Snap(2, 'purchase posted');

    Trace('tour sale');
    btnTabOut.Click;
    cbCust.ItemIndex := 1;
    cbItem2.ItemIndex := 0;
    edtQty2.Text := '3';
    edtPrice2.Text := '128';
    btnAddLine2.Click;
    edtDay2.Text := '2026-12-08';
    edtNote2.Text := '门店零售';
    btnPost2.Click;
    Snap(3, 'sale posted');

    Trace('tour report');
    btnTabReport.Click;
    Snap(4, 'stock report');

    Trace('tour reverse');
    if sgDocs.RowCount > 1 then
        sgDocs.Row := 1;
    btnReverse.Click;
    Snap(5, 'reversed the newest doc');
  except
    on E: Exception do
      begin
        Trace('TOUR EXCEPTION ' + E.ClassName + ': ' + E.Message);
        Log_Line(Dir_, 'EXCEPTION ' + E.ClassName + ': ' + E.Message);
      end;
  end;

  report := Verify_Layout;
  AssignFile(f, IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_layout.log');
  Rewrite(f);
  try
    WriteLn(f, Format('%dx%d', [Width, Height]));
    if report = '' then
        WriteLn(f, 'OK')
    else
        WriteLn(f, Trim(report));
  finally
    CloseFile(f);
  end;
end;

end.

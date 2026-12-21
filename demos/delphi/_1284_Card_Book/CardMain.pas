unit CardMain;

{ A business card book, and the relation behind every card.

  The pain
  --------
  A phone book stores numbers. A card book has to store people, and a person
  keeps moving: he changes company, keeps the old mobile, answers two mails,
  and the only thing that never changes is that he once worked somewhere with
  somebody. Flatten all of that into one row and the history is gone the moment
  the company field is overwritten.

  The answer here
  ---------------
  Two tables, one rule:

    card  - who this person is *now*; exactly one row per card, org/title are
            the current values and nothing else lives here.
    rel   - what happened *before*; one row per event (worked at, introduced by,
            same circle). Moving somebody to a new company is one UPDATE on
            card plus one INSERT into rel, and the old company survives in rel
            instead of being overwritten.

  The duplicate rule is printed in the window, the same way the merge demo does
  it: same normalised mobile means the same person (two cards, one human); same
  normalised name with a different mobile means two different people who happen
  to share a name. Both are reported, never merged automatically.

  Every path is derived from the exe location, so the folder can be copied
  anywhere and the exe still runs.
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
  { One card as the window sees it: the row plus the history rows that point at
    it, already resolved, so painting a screen costs no extra query. Declared in
    the interface because the form holds arrays of them. }
  TCardView = record
    Id: Int64;
    Name_, Org_, Title_, Mobile, Tel, Mail, Tags, Note_, Updated: string;
  end;

  TRelView = record
    Id, Card_Id: Int64;
    Kind_, Target_, Since_: string;
  end;

  TCardArray = array of TCardView;
  TRelArray = array of TRelView;
  TIntArray = array of Int64;

  TCardBookForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnSeed: TButton;
    edtSearch: TEdit;
    btnSearch: TButton;
    btnMove: TButton;
    btnDup: TButton;
    btnExport: TButton;
    lblHint: TLabel;
    sgRows: TStringGrid;
    pnlCard: TPanel;
    lblVerdict: TLabel;
    lblSub: TLabel;
    mmoDetail: TMemo;
    sbStatus: TStatusBar;
    pnlEmpty: TPanel;
    lblEmpty: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure On_Seed(Sender: TObject);
    procedure On_Search(Sender: TObject);
    procedure On_Move(Sender: TObject);
    procedure On_Dup(Sender: TObject);
    procedure On_Export(Sender: TObject);
    procedure On_Pick(Sender: TObject; Col, Row: Integer; var CanSelect: Boolean);
  private
    FDir: string;
    FAdjusting: Boolean;
    { True while the code moves the grid cursor to follow the detail panel. The
      move raises OnSelectCell, which would call straight back into Show_Card. }
    FSync: Boolean;
    FCards: TCardArray;
    FRels: TRelArray;
    FShown: TIntArray;
    function  Lines_2(const A_, B_: string): string;
    procedure Load_All;
    procedure Fill_Grid(const Ids_: TIntArray);
    procedure Sync_Row(Id_: Int64);
    procedure Show_Card(Id_: Int64);
    procedure Refresh_View(const Head_, Sub_: string; Level_: Integer);
    procedure Shot_State(const Dir_, Name_: string);
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    { Every control against its parent's client area, plus sibling overlap. The
      designer only ever shows one size, so a clipped or covered layout is caught
      here instead of by a user with a different monitor. }
    function  Verify_Layout: string;
    { Seed, search, move, duplicate check, export - one screenshot per state. }
    procedure Capture_Tour(const Dir_: string);
  end;

var
  CardBookForm: TCardBookForm;

{ Appends one line to <exe>_trace.log. A startup that hangs without a window to
  look at leaves no evidence, so the interesting steps are recorded there while
  CS_Trace is True; flip it off once the flow is proven. }
procedure Trace(const S: string);

const
  { Every file this demo writes starts with the exe name: the exe may be copied
    next to another demo's outputs, and two programs must never share a file. }
  CS_File_Prefix = '_1284_Card_Book';
  CS_Data_Folder = CS_File_Prefix + '_data';
  CS_VCARD_Name  = CS_File_Prefix + '_cards.vcf';

  C_Card = 'card';
  C_Rel  = 'rel';

{ The whole matching rule, in one place, callable from the self test. }
function Norm_Text(const S: string): string;
function Norm_Phone(const S: string): string;

function Card_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
function Card_Seed(const Dir_: string; out Err_: string): Integer;
function Card_Load(const Dir_: string; out Cards_: TCardArray; out Rels_: TRelArray;
  out Err_: string): Boolean;
function Card_Search(const Cards_: TCardArray; const Key_: string; out Ids_: TIntArray): Integer;
function Card_Move(const Dir_: string; Id_: Int64; const NewOrg_: string;
  out Err_: string): Boolean;
function Card_Dup_Report(const Cards_: TCardArray; out Same_Person_: TStringList;
  out Same_Name_: TStringList): Integer;
function Card_Export_VCard(const Dir_: string; const Cards_: TCardArray;
  const Rels_: TRelArray; out Path_: string; out Count_: Integer; out Err_: string): Boolean;
function Card_Self_Test(const Dir_: string): Integer;

implementation

{$R *.dfm}

const
  C_GREEN = $00408000;
  C_AMBER = $00CC6600;
  C_RED = $000000CC;

{ One switch for all diagnostics; a shipped demo can leave it off and the code
  stays in place for the next person who has to explain a hang. }
const
  CS_Trace: Boolean = False;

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

{ Character-count wrapping. TMemo with WordWrap=True breaks at word boundaries,
  and a run of CJK characters has no boundaries at all, so the tail is clipped at
  the right edge instead of moving to the next line. Breaking the text here keeps
  every character visible no matter what the control decides. }
function Wrap_Text(const S: string; Cols_: Integer): string;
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
          { A hard break in the middle of "138-0013-8000" or of a file name turns
            one readable token into two nonsense ones. Step back to the last space
            in the window, but only if that still leaves a reasonably full line. }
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

{ Full width characters live in U+FF01..U+FF5E and map to ASCII by subtracting
  0xFEE0; the ideographic space U+3000 maps to a plain space. Doing this first
  means every later comparison sees one alphabet. }
function Norm_Text(const S: string): string;
var
  i: Integer;
  c: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
    begin
      c := S[i];
      if (Ord(c) >= $FF01) and (Ord(c) <= $FF5E) then
          c := Chr(Ord(c) - $FEE0)
      else if Ord(c) = $3000 then
          c := ' ';
      { Separators inside a name carry no identity: "Zhang Wei" and "ZhangWei"
        are the same person far more often than they are two. }
      if CharInSet(c, [' ', '-', '_', '.', '(', ')', '''']) then
          Continue;
      Result := Result + LowerCase(c);
    end;
end;

{ Digits only, and the last eleven of them: 138-0013-8000, 13800138000 and
  +86 138 0013 8000 are one number. An empty mobile stays empty - two cards
  with no mobile are not the same person. }
function Norm_Phone(const S: string): string;
var
  i: Integer;
  c: Char;
  digits: string;
begin
  digits := '';
  for i := 1 to Length(S) do
    begin
      c := S[i];
      if (Ord(c) >= $FF10) and (Ord(c) <= $FF19) then
          c := Chr(Ord(c) - $FEE0);
      if CharInSet(c, ['0'..'9']) then
          digits := digits + c;
    end;
  if Length(digits) > 11 then
      digits := Copy(digits, Length(digits) - 10, 11);
  Result := digits;
end;

function Q(const S: string): string;
begin
  { The engine has no parameters yet, so a literal is quoted here and the quote
    character itself is doubled - the same rule SQL has always used. }
  Result := '''' + StringReplace(S, '''', '''''', [rfReplaceAll]) + '''';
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
    FreeAndNil(sess);
  end;
end;

function Card_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;

  function Create_One(const SQL_: string): Boolean;
  begin
    Trace('create: ' + Copy(SQL_, 1, 60));
    Result := Run_SQL(Dir_, SQL_, msg, n);
    Trace(Format('create result=%s affected=%d msg=%s', [BoolToStr(Result, True), n, msg]));
    if not Result then
      begin
        { The engine answers "already exists" in its own words; that is not a
          failure here, because the demo is opened repeatedly. }
        if Pos('exist', LowerCase(msg)) = 0 then
          begin
            Err_ := msg;
            exit;
          end;
        Result := True;
      end;
  end;

begin
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  Trace('ensure_schema begin dir=' + Dir_);
  Result := Create_One('CREATE TABLE ' + C_Card +
    ' (id BIGINT, name STRING, org STRING, title STRING, mobile STRING,' +
    ' tel STRING, mail STRING, tags STRING, note STRING, updated STRING)');
  if not Result then
      exit;
  Result := Create_One('CREATE TABLE ' + C_Rel +
    ' (id BIGINT, card_id BIGINT, kind STRING, target STRING, since_ STRING)');
end;

{ Twelve cards, eight relations. Deliberate traps, because a card book that
  only contains clean data proves nothing:
    #6  Chen Chen shares #1's mobile       -> same human, two cards
    #7  Zhang Wei is a different person    -> same name, different mobile
    #3  has no landline, #6 has no company -> blanks must not break the view }
function Card_Seed(const Dir_: string; out Err_: string): Integer;
const
  N: array[0..11] of string = (
    '张伟', '李雷', '韩梅梅', 'Ada Lovelace',
    '王芳', '陈晨', '张伟', 'Grace Hopper',
    '刘洋', '赵敏', '孙强', '周婷');
  O: array[0..11] of string = (
    '成都云图科技', '成都云图科技', '成都锦江贸易', 'Analytical Engine',
    '成都锦江贸易', '独立顾问', '重庆恒达物流', 'Navy Systems',
    '成都云图科技', '成都锦江贸易', '重庆恒达物流', '成都云图科技');
  T: array[0..11] of string = (
    '技术总监', '采购经理', '销售总监', 'Chief Analyst',
    '财务主管', '独立顾问', '运营经理', 'Rear Admiral',
    '前端工程师', '采购助理', '车队长', '人事专员');
  M: array[0..11] of string = (
    '138-0013-8000', '139-0000-1111', '137-0000-2222', '136-0000-3333',
    '135-0000-4444', '13800138000', '131-0000-5555', '130-0000-6666',
    '189-0000-7777', '188-0000-8888', '187-0000-9999', '186-0000-1234');
  L: array[0..11] of string = (
    '028-8888-0001', '028-8888-0002', '', '',
    '028-8666-0003', '', '', '',
    '', '', '', '');
  E: array[0..11] of string = (
    'zhangwei@yuntu.cn', 'lilei@yuntu.cn', 'hanmm@jjtrade.com', 'ada@ae.co.uk',
    'wangfang@jjtrade.com', 'chenchen@free.cn', 'zhangwei@hengda.cn', 'grace@navy.mil',
    'liuyang@yuntu.cn', 'zhaomin@jjtrade.com', 'sunqiang@hengda.cn', 'zhouting@yuntu.cn');
  G: array[0..11] of string = (
    '供应商;技术', '客户;采购', '客户;销售', '顾问;算法',
    '客户;财务', '顾问', '客户;物流', '顾问;编译',
    '供应商;技术', '客户;采购', '客户;物流', '供应商;人事');
  K: array[0..11] of string = (
    '云图技术负责人，三年老供应商', '对接采购，季度结算', '贸易公司销售口，攻新客户',
    '算法顾问，邮件优先', '贸易公司财务口', '自由顾问，与 #1 共用手机号',
    '同名不同人：重庆恒达运营', '编译原理顾问，只接邮件',
    '云图前端，技术对接', '锦江贸易采购助理', '恒达车队长，调度接口', '云图人事，入职流程');
  { kind, card_id, target, since - the history that must survive the move. }
  RK: array[0..7] of string = ('任职', '任职', '介绍', '任职', '同圈', '任职', '同圈', '介绍');
  RC: array[0..7] of Integer = (6, 1, 3, 9, 5, 7, 11, 12);
  RT: array[0..7] of string = ('成都云图科技', '重庆恒达物流', '李雷', '成都锦江贸易',
    '成都财务圈', '成都云图科技', '重庆物流圈', '韩梅梅');
  RS: array[0..7] of string = ('2019-2021', '2016-2018', '2021-03', '2018-2020',
    '2022', '2017-2019', '2020', '2023-05');
var
  dsC, dsR: TZDB2DataSet;
  i: Integer;
begin
  Result := 0;
  Err_ := '';
  { One table at a time, and each dataset is closed and released before the next
    one opens. The engine keeps a write lock on the catalog per process, so two
    live writers are refused with "already open for writing" and the second table
    silently ends up missing. Sequential is the only shape that works. }
  dsC := TZDB2DataSet.Create(nil);
  try
    dsC.Database_Path := Dir_;
    dsC.Table := C_Card;
    dsC.Page_Rows := 32;
    dsC.Active := True;
    dsC.DisableControls;
    try
      for i := 0 to 11 do
        begin
          dsC.Append;
          dsC.FieldByName('id').AsLargeInt := i + 1;
          dsC.FieldByName('name').AsString := N[i];
          dsC.FieldByName('org').AsString := O[i];
          dsC.FieldByName('title').AsString := T[i];
          dsC.FieldByName('mobile').AsString := M[i];
          dsC.FieldByName('tel').AsString := L[i];
          dsC.FieldByName('mail').AsString := E[i];
          dsC.FieldByName('tags').AsString := G[i];
          dsC.FieldByName('note').AsString := K[i];
          dsC.FieldByName('updated').AsString := '2024-01-01';
          dsC.Post;
          Inc(Result);
        end;
    finally
      dsC.EnableControls;
      dsC.Active := False;
    end;
  except
    on E: Exception do
        Err_ := 'card table: ' + E.ClassName + ': ' + E.Message;
  end;
  DisposeObject(dsC);

  dsR := TZDB2DataSet.Create(nil);
  try
    dsR.Database_Path := Dir_;
    dsR.Table := C_Rel;
    dsR.Page_Rows := 32;
    dsR.Active := True;
    dsR.DisableControls;
    try
      for i := 0 to 7 do
        begin
          dsR.Append;
          dsR.FieldByName('id').AsLargeInt := i + 1;
          dsR.FieldByName('card_id').AsLargeInt := RC[i];
          dsR.FieldByName('kind').AsString := RK[i];
          dsR.FieldByName('target').AsString := RT[i];
          dsR.FieldByName('since_').AsString := RS[i];
          dsR.Post;
        end;
    finally
      dsR.EnableControls;
      dsR.Active := False;
    end;
  except
    on E: Exception do
        Err_ := 'rel table: ' + E.ClassName + ': ' + E.Message;
  end;
  DisposeObject(dsR);
end;

function Card_Load(const Dir_: string; out Cards_: TCardArray; out Rels_: TRelArray;
  out Err_: string): Boolean;
var
  dsC, dsR: TZDB2DataSet;
  n: Integer;
begin
  Result := False;
  Err_ := '';
  SetLength(Cards_, 0);
  SetLength(Rels_, 0);

  { Sequential, same reason as seeding: a second live dataset on the same
    database directory is refused, and a half-loaded card book is worse than an
    error. Both tables are read before the caller sees a true result. }
  dsC := TZDB2DataSet.Create(nil);
  try
    dsC.Database_Path := Dir_;
    dsC.Table := C_Card;
    dsC.ReadOnly := True;
    dsC.Page_Rows := 32;
    dsC.Active := True;
    n := 0;
    dsC.First;
    while not dsC.Eof do
      begin
        if n >= Length(Cards_) then
            SetLength(Cards_, n + 32);
        Cards_[n].Id := dsC.FieldByName('id').AsLargeInt;
        Cards_[n].Name_ := dsC.FieldByName('name').AsString;
        Cards_[n].Org_ := dsC.FieldByName('org').AsString;
        Cards_[n].Title_ := dsC.FieldByName('title').AsString;
        Cards_[n].Mobile := dsC.FieldByName('mobile').AsString;
        Cards_[n].Tel := dsC.FieldByName('tel').AsString;
        Cards_[n].Mail := dsC.FieldByName('mail').AsString;
        Cards_[n].Tags := dsC.FieldByName('tags').AsString;
        Cards_[n].Note_ := dsC.FieldByName('note').AsString;
        Cards_[n].Updated := dsC.FieldByName('updated').AsString;
        Inc(n);
        dsC.Next;
      end;
    SetLength(Cards_, n);
  except
    on E: Exception do
      begin
        Err_ := 'card table: ' + E.ClassName + ': ' + E.Message;
        dsC.Active := False;
        DisposeObject(dsC);
        exit;
      end;
  end;
  dsC.Active := False;
  DisposeObject(dsC);

  dsR := TZDB2DataSet.Create(nil);
  try
    dsR.Database_Path := Dir_;
    dsR.Table := C_Rel;
    dsR.ReadOnly := True;
    dsR.Page_Rows := 32;
    dsR.Active := True;
    n := 0;
    dsR.First;
    while not dsR.Eof do
      begin
        if n >= Length(Rels_) then
            SetLength(Rels_, n + 32);
        Rels_[n].Id := dsR.FieldByName('id').AsLargeInt;
        Rels_[n].Card_Id := dsR.FieldByName('card_id').AsLargeInt;
        Rels_[n].Kind_ := dsR.FieldByName('kind').AsString;
        Rels_[n].Target_ := dsR.FieldByName('target').AsString;
        Rels_[n].Since_ := dsR.FieldByName('since_').AsString;
        Inc(n);
        dsR.Next;
      end;
    SetLength(Rels_, n);
  except
    on E: Exception do
      begin
        Err_ := 'rel table: ' + E.ClassName + ': ' + E.Message;
        dsR.Active := False;
        DisposeObject(dsR);
        exit;
      end;
  end;
  dsR.Active := False;
  DisposeObject(dsR);
  Result := True;
end;

{ Substring, case folded, over the fields an operator would actually search:
  name, company, title, mobile digits, mail, tags, note. Returns the ids in table
  order so the grid reads like the table, not like a ranking. }
function Card_Search(const Cards_: TCardArray; const Key_: string; out Ids_: TIntArray): Integer;
var
  i, n: Integer;
  k, hay: string;
begin
  SetLength(Ids_, 0);
  Result := 0;
  k := Trim(Key_);
  if k = '' then
    begin
      SetLength(Ids_, Length(Cards_));
      for i := 0 to Length(Cards_) - 1 do
          Ids_[i] := Cards_[i].Id;
      Result := Length(Cards_);
      exit;
    end;
  k := LowerCase(k);
  n := 0;
  SetLength(Ids_, Length(Cards_));
  for i := 0 to Length(Cards_) - 1 do
    begin
      hay := LowerCase(Cards_[i].Name_ + ' ' + Cards_[i].Org_ + ' ' + Cards_[i].Title_ +
        ' ' + Cards_[i].Mobile + ' ' + Norm_Phone(Cards_[i].Mobile) + ' ' +
        Cards_[i].Tel + ' ' + Cards_[i].Mail + ' ' + Cards_[i].Tags + ' ' +
        Cards_[i].Note_);
      if Pos(k, hay) > 0 then
        begin
          Ids_[n] := Cards_[i].Id;
          Inc(n);
        end;
    end;
  SetLength(Ids_, n);
  Result := n;
end;

{ Moving a person is one UPDATE plus one INSERT. The old company is not lost:
  it becomes a rel row, which is exactly the row an auditor asks for two years
  later ("where did this contact come from?"). }
function Card_Move(const Dir_: string; Id_: Int64; const NewOrg_: string;
  out Err_: string): Boolean;
var
  msg, old_org: string;
  n, i: Integer;
  rows: TCardArray;
  rels: TRelArray;
  ok: Boolean;
begin
  Result := False;
  Err_ := '';
  if not Card_Load(Dir_, rows, rels, Err_) then
      exit;
  old_org := '';
  for i := 0 to Length(rows) - 1 do
    if rows[i].Id = Id_ then
        old_org := rows[i].Org_;
  if old_org = '' then
    begin
      Err_ := Format('card #%d not found', [Id_]);
      exit;
    end;
  if SameText(Trim(old_org), Trim(NewOrg_)) then
    begin
      Err_ := 'already at this company';
      exit;
    end;

  ok := Run_SQL(Dir_, Format('INSERT INTO %s (id, card_id, kind, target, since_) VALUES (%d, %d, %s, %s, %s)',
    [C_Rel, Length(rels) + 1, Id_, Q('任职'), Q(old_org), Q('2024-01-01')]), msg, n);
  if not ok then
    begin
      Err_ := msg;
      exit;
    end;

  ok := Run_SQL(Dir_, Format('UPDATE %s SET org = %s, updated = %s WHERE id = %d',
    [C_Card, Q(NewOrg_), Q('2024-06-01'), Id_]), msg, n);
  if not ok then
    begin
      Err_ := msg;
      exit;
    end;
  Result := True;
end;

{ Two answers that must never be mixed:
    same mobile  -> one human, two cards      (a merge candidate)
    same name    -> two humans, one label     (nothing to merge)
  Both lists are returned so the window can print them as two separate facts. }
function Card_Dup_Report(const Cards_: TCardArray; out Same_Person_: TStringList;
  out Same_Name_: TStringList): Integer;
var
  i, j, n: Integer;
  a, b: string;
begin
  Same_Person_ := TStringList.Create;
  Same_Name_ := TStringList.Create;
  n := 0;
  for i := 0 to Length(Cards_) - 2 do
    for j := i + 1 to Length(Cards_) - 1 do
      begin
        a := Norm_Phone(Cards_[i].Mobile);
        b := Norm_Phone(Cards_[j].Mobile);
        { An empty mobile is not evidence of anything. }
        if (a <> '') and (a = b) then
          begin
            { Both names first, the shared number last: the detail panel wraps at
              eighteen characters, and a phone number broken in half is unreadable
              while a pair of names broken after the slash still parses. }
            Same_Person_.Add(Format('#%d %s / #%d %s　同号 %s',
              [Cards_[i].Id, Cards_[i].Name_, Cards_[j].Id, Cards_[j].Name_,
               Cards_[i].Mobile]));
            Inc(n);
          end
        else if (Norm_Text(Cards_[i].Name_) <> '') and
          (Norm_Text(Cards_[i].Name_) = Norm_Text(Cards_[j].Name_)) then
            Same_Name_.Add(Format('#%d %s %s / #%d %s %s',
              [Cards_[i].Id, Cards_[i].Name_, Cards_[i].Org_,
               Cards_[j].Id, Cards_[j].Name_, Cards_[j].Org_]));
      end;
  Result := n;
end;

{ vCard 3.0, plain text, UTF-8 with BOM: the one format Outlook, iOS contacts and
  every phone on the market will import without a dialog asking about encoding. }
function Card_Export_VCard(const Dir_: string; const Cards_: TCardArray;
  const Rels_: TRelArray; out Path_: string; out Count_: Integer; out Err_: string): Boolean;
var
  sb: TStringBuilder;
  i, j: Integer;
  p: string;
begin
  Result := False;
  Count_ := 0;
  Err_ := '';
  Path_ := IncludeTrailingPathDelimiter(Dir_) + CS_VCARD_Name;
  sb := TStringBuilder.Create;
  try
    try
      for i := 0 to Length(Cards_) - 1 do
        begin
          sb.Append('BEGIN:VCARD').Append(sLineBreak);
          sb.Append('VERSION:3.0').Append(sLineBreak);
          sb.Append('FN:').Append(Cards_[i].Name_).Append(sLineBreak);
          sb.Append('ORG:').Append(Cards_[i].Org_).Append(sLineBreak);
          if Cards_[i].Title_ <> '' then
              sb.Append('TITLE:').Append(Cards_[i].Title_).Append(sLineBreak);
          if Cards_[i].Mobile <> '' then
              sb.Append('TEL;TYPE=CELL:').Append(Cards_[i].Mobile).Append(sLineBreak);
          if Cards_[i].Tel <> '' then
              sb.Append('TEL;TYPE=WORK:').Append(Cards_[i].Tel).Append(sLineBreak);
          if Cards_[i].Mail <> '' then
              sb.Append('EMAIL:').Append(Cards_[i].Mail).Append(sLineBreak);
          if Cards_[i].Tags <> '' then
              sb.Append('CATEGORIES:').Append(Cards_[i].Tags).Append(sLineBreak);
          if Cards_[i].Note_ <> '' then
              sb.Append('NOTE:').Append(Cards_[i].Note_).Append(sLineBreak);
          { The history travels with the card as X- lines: not standard vCard, but
            ignored by importers and readable by whoever opens the file. }
          for j := 0 to Length(Rels_) - 1 do
            if Rels_[j].Card_Id = Cards_[i].Id then
                sb.Append('X-RELATION:').Append(Rels_[j].Kind_).Append(' ')
                  .Append(Rels_[j].Target_).Append(' ').Append(Rels_[j].Since_)
                  .Append(sLineBreak);
          sb.Append('END:VCARD').Append(sLineBreak);
          Inc(Count_);
        end;
      p := sb.ToString;
      TFile.WriteAllText(Path_, p, TEncoding.UTF8);
      Result := True;
    except
      on E: Exception do
          Err_ := E.ClassName + ': ' + E.Message;
    end;
  finally
    sb.Free;
  end;
end;

{ ------------------------------------------------------------------ self test }

function Card_Self_Test(const Dir_: string): Integer;
var
  lines: TStringList;
  fails: Integer;
  cards: TCardArray;
  rels: TRelArray;
  err: string;
  ids: TIntArray;
  sp, sn: TStringList;
  n, i, before: Integer;
  vp: string;
  vcount: Integer;
  raw: string;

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

    Check('schema created', Card_Ensure_Schema(Dir_, err), err);
    n := Card_Seed(Dir_, err);
    Check('seed wrote 12 cards', n = 12, Format('rows=%d err=%s', [n, err]));

    Check('load both tables', Card_Load(Dir_, cards, rels, err),
      Format('cards=%d rels=%d err=%s', [Length(cards), Length(rels), err]));
    Check('card count', Length(cards) = 12, IntToStr(Length(cards)));
    Check('relation count', Length(rels) = 8, IntToStr(Length(rels)));

    { Search is the only way an operator reaches a card, so it is tested as a
      count, not as "it did not crash". }
    { Four cards are at 成都云图科技 (#1 #2 #9 #12) and the keyword is matched
      against the card fields only, never against the relation history. }
    n := Card_Search(cards, '云图', ids);
    Check('search 云图 hits 4', n = 4, Format('hits=%d', [n]));
    n := Card_Search(cards, '采购', ids);
    Check('search 采购 hits 2', n = 2, Format('hits=%d', [n]));
    n := Card_Search(cards, '13800138000', ids);
    Check('search by bare digits finds both cards', n = 2, Format('hits=%d', [n]));
    n := Card_Search(cards, '', ids);
    Check('empty keyword returns everything', n = 12, Format('hits=%d', [n]));

    { The duplicate rule, both branches. }
    Card_Dup_Report(cards, sp, sn);
    try
      Check('one same-mobile pair', sp.Count = 1, sp.Text);
      Check('one same-name pair', sn.Count = 1, sn.Text);
      Check('same-mobile pair is 1 and 6',
        (sp.Count = 1) and (Pos('#1', sp[0]) > 0) and (Pos('#6', sp[0]) > 0), sp.Text);
    finally
      sp.Free;
      sn.Free;
    end;

    { Move #3 to a new company: card changes, history grows by one, old company
      survives in rel. These three facts are the whole design. }
    before := Length(rels);
    Check('move card 3', Card_Move(Dir_, 3, '成都云图科技', err), err);
    Check('reload after move', Card_Load(Dir_, cards, rels, err), err);
    Check('relation grew by one', Length(rels) = before + 1,
      Format('before=%d after=%d', [before, Length(rels)]));
    Check('current org updated', cards[2].Org_ = '成都云图科技', cards[2].Org_);
    n := 0;
    for i := 0 to Length(rels) - 1 do
      if (rels[i].Card_Id = 3) and (rels[i].Kind_ = '任职') and
         (rels[i].Target_ = '成都锦江贸易') then
          Inc(n);
    Check('old company kept in rel', n = 1, Format('rows=%d', [n]));
    { Moving to the company it already sits at must be refused, not written twice. }
    Check('move to same company refused', not Card_Move(Dir_, 3, '成都云图科技', err), err);

    { Export: file must exist, be UTF-8 with BOM, and hold one VCARD per card. }
    Check('export vcard', Card_Export_VCard(Dir_, cards, rels, vp, vcount, err), err);
    Check('vcard has 12 entries', vcount = 12, IntToStr(vcount));
    Check('vcard file exists', FileExists(vp), vp);
    raw := TFile.ReadAllText(vp, TEncoding.UTF8);
    Check('vcard readable as utf-8', Pos('BEGIN:VCARD', raw) = 1, Copy(raw, 1, 20));
    Check('vcard carries history', Pos('X-RELATION:', raw) > 0, 'x-relation');
    Check('vcard keeps chinese name', Pos('张伟', raw) > 0, '张伟');

    lines.Insert(0, 'demo 1284 card book - self test');
    lines.Insert(1, 'dir: ' + Dir_);
    lines.Insert(2, '');
    lines.Add('');
    lines.Add(Format('RESULT  %d failure(s)', [fails]));
    TFile.WriteAllText(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_selftest.log',
      lines.Text, TEncoding.UTF8);
    Result := fails;
  finally
    lines.Free;
  end;
end;

{ ---------------------------------------------------------------------- window }

constructor TCardBookForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  { The directory has to exist before the DFM is streamed, because the streamed
    OnCreate (FormCreate) already reads it. }
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + CS_Data_Folder;
  { CreateNew deliberately does not read the form resource - only Create does.
    Without this call every control field stays nil, the first Click dies with an
    access violation pointing at address 00000000, and nothing explains why. }
  if not InitInheritedComponent(Self, TForm) then
      raise Exception.Create('CardMain.dfm could not be loaded');
  if Assigned(btnSeed) then
      Trace(Format('form created, controls=%d, dir=%s', [ControlCount, FDir]))
  else
      Trace('form created WITHOUT controls - the DFM did not assign the fields');
end;

procedure TCardBookForm.FormCreate(Sender: TObject);
begin
  Trace('formcreate begin');
  sgRows.Cells[0, 0] := '编号';
  sgRows.Cells[1, 0] := '姓名';
  sgRows.Cells[2, 0] := '公司';
  sgRows.Cells[3, 0] := '职位';
  sgRows.Cells[4, 0] := '手机';
  sgRows.Cells[5, 0] := '标签';
  Load_All;
  Trace(Format('formcreate loaded cards=%d rels=%d', [Length(FCards), Length(FRels)]));
  Fill_Grid(nil);
  Refresh_View('等待操作',
    Lines_2('点「① 建账发卡」灌 12 张名片，', '再点「② 找人」或直接在框里输入关键词。'), 0);
  sbStatus.SimpleText := '数据目录 ' + CS_Data_Folder;
  Trace('formcreate end');
end;

procedure TCardBookForm.FormResize(Sender: TObject);
begin
  { The grid owns the middle; the card keeps its 360 pixels and the status bar
    its own height, so only the grid needs a nudge here. Nothing else moves. }
  if FAdjusting then
      exit;
  FAdjusting := True;
  try
    sgRows.DefaultRowHeight := 24;
  finally
    FAdjusting := False;
  end;
end;

procedure TCardBookForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Action := caFree;
  { The pump lives in the .dpr and tests this flag, so the window ends it here. }
  Application.Terminate;
end;

procedure TCardBookForm.Load_All;
var
  err: string;
begin
  Busy_Start(Self, '正在读取账套…');
  try
  { Do not touch the engine before there is a store to touch. Opening a database
    directory that has no catalog leaves it registered for the rest of the
    process, and every later CREATE TABLE in the same run is then refused as
    "already open for writing". A first start has no data: that is the normal
    case, not an error. }
  if not DirectoryExists(FDir) then
    begin
      SetLength(FCards, 0);
      SetLength(FRels, 0);
      exit;
    end;
  if not FileExists(IncludeTrailingPathDelimiter(FDir) + 'catalog.conf') then
    begin
      SetLength(FCards, 0);
      SetLength(FRels, 0);
      exit;
    end;
  if not Card_Load(FDir, FCards, FRels, err) then
    begin
      SetLength(FCards, 0);
      SetLength(FRels, 0);
    end;
  finally
    Busy_Stop;
  end;
end;

{ The grid shows either everything or a search result; both are just id lists, so
  one painter covers both and the two cannot drift apart. }
procedure TCardBookForm.Fill_Grid(const Ids_: TIntArray);
var
  i, j, r: Integer;
  use_all: Boolean;
begin
  use_all := Length(Ids_) = 0;
  if use_all then
    begin
      SetLength(FShown, Length(FCards));
      for i := 0 to Length(FCards) - 1 do
          FShown[i] := i;
    end
  else
    begin
      { Copy the ids into indexes once, so painting stays a pure array walk. }
      SetLength(FShown, 0);
      for i := 0 to Length(Ids_) - 1 do
        for j := 0 to Length(FCards) - 1 do
          if FCards[j].Id = Ids_[i] then
            begin
              SetLength(FShown, Length(FShown) + 1);
              FShown[Length(FShown) - 1] := j;
              Break;
            end;
    end;

  sgRows.RowCount := Max(2, Length(FShown) + 1);
  for i := 0 to Length(FShown) - 1 do
    begin
      r := i + 1;
      j := FShown[i];
      sgRows.Cells[0, r] := IntToStr(FCards[j].Id);
      sgRows.Cells[1, r] := FCards[j].Name_;
      sgRows.Cells[2, r] := FCards[j].Org_;
      sgRows.Cells[3, r] := FCards[j].Title_;
      sgRows.Cells[4, r] := FCards[j].Mobile;
      sgRows.Cells[5, r] := FCards[j].Tags;
    end;
  pnlEmpty.Visible := Length(FShown) = 0;
  if Length(FShown) = 0 then
      lblEmpty.Caption := '还没有名片，点「① 建账发卡」';
  { Leave the cursor on the first data row instead of clearing it: with goRowSelect
    a grid whose current row is the fixed header repaints that header twice. The
    move is made quietly - On_Pick would otherwise load a card and overwrite the
    report the caller is about to write into the detail panel. }
  if sgRows.RowCount > 1 then
    begin
      FSync := True;
      try
        sgRows.Col := 0;
        sgRows.Row := 1;
      finally
        FSync := False;
      end;
    end;
end;

{ Move the grid cursor onto the card the detail panel is showing. After a search,
  a move or a duplicate report the detail panel is driven from code, and a cursor
  left on somebody else reads as if the panel belongs to the highlighted row. }
procedure TCardBookForm.Sync_Row(Id_: Int64);
var
  i: Integer;
begin
  if FSync then
      exit;
  for i := 0 to Length(FShown) - 1 do
    if FCards[FShown[i]].Id = Id_ then
      begin
        FSync := True;
        try
          if sgRows.Row <> i + 1 then
              sgRows.Row := i + 1;
        finally
          FSync := False;
        end;
        Exit;
      end;
end;

procedure TCardBookForm.Show_Card(Id_: Int64);
var
  i, j, rels: Integer;
  c: TCardView;
  found: Boolean;
begin
  found := False;
  { Default() and not FillChar: this record owns strings, and zeroing managed
    fields behind the compiler's back leaks the reference counts. }
  c := Default(TCardView);
  for i := 0 to Length(FCards) - 1 do
    if FCards[i].Id = Id_ then
      begin
        c.Id := FCards[i].Id;
        c.Name_ := FCards[i].Name_;
        c.Org_ := FCards[i].Org_;
        c.Title_ := FCards[i].Title_;
        c.Mobile := FCards[i].Mobile;
        c.Tel := FCards[i].Tel;
        c.Mail := FCards[i].Mail;
        c.Tags := FCards[i].Tags;
        c.Note_ := FCards[i].Note_;
        c.Updated := FCards[i].Updated;
        found := True;
        Break;
      end;
  if not found then
      exit;

  Sync_Row(c.Id);

  lblVerdict.Caption := c.Name_ + ' · ' + c.Org_;
  lblSub.Caption := Lines_2(c.Title_ + '　' + c.Tags,
    '手机 ' + IfThen(c.Mobile = '', '（空）', c.Mobile));

  mmoDetail.Lines.BeginUpdate;
  try
    mmoDetail.Lines.Clear;
    mmoDetail.Lines.Add('编号　#' + IntToStr(c.Id));
    mmoDetail.Lines.Add('公司　' + IfThen(c.Org_ = '', '（空）', c.Org_));
    mmoDetail.Lines.Add('职位　' + IfThen(c.Title_ = '', '（空）', c.Title_));
    mmoDetail.Lines.Add('手机　' + IfThen(c.Mobile = '', '（空）', c.Mobile));
    mmoDetail.Lines.Add('座机　' + IfThen(c.Tel = '', '（空）', c.Tel));
    mmoDetail.Lines.Add('邮箱　' + IfThen(c.Mail = '', '（空）', c.Mail));
    mmoDetail.Lines.Add('标签　' + IfThen(c.Tags = '', '（空）', c.Tags));
    mmoDetail.Lines.Add('更新　' + c.Updated);
    mmoDetail.Lines.Add('');
    mmoDetail.Lines.Add('备注');
    mmoDetail.Lines.Add(Wrap_Text('　' + c.Note_, 18));
    mmoDetail.Lines.Add('');
    { The history is the reason this demo exists: without it the card is only a
      phone number with a name attached. }
    rels := 0;
    for j := 0 to Length(FRels) - 1 do
      if FRels[j].Card_Id = c.Id then
          Inc(rels);
    mmoDetail.Lines.Add(Format('关系历史（%d 条）', [rels]));
    for j := 0 to Length(FRels) - 1 do
      if FRels[j].Card_Id = c.Id then
          mmoDetail.Lines.Add(Format('　%s %s · %s',
            [FRels[j].Kind_, FRels[j].Target_, FRels[j].Since_]));
    if rels = 0 then
        mmoDetail.Lines.Add('　（无：换过公司才有历史）');
  finally
    mmoDetail.Lines.EndUpdate;
  end;
end;

procedure TCardBookForm.Refresh_View(const Head_, Sub_: string; Level_: Integer);
begin
  case Level_ of
    0: begin pnlCard.Color := $00E9F5E8; lblVerdict.Font.Color := C_GREEN; end;
    1: begin pnlCard.Color := $00FAF0E6; lblVerdict.Font.Color := C_AMBER; end;
  else
    begin pnlCard.Color := $00E8E8F7; lblVerdict.Font.Color := C_RED; end;
  end;
  lblVerdict.Caption := Head_;
  lblSub.Caption := Sub_;
end;

function TCardBookForm.Lines_2(const A_, B_: string): string;
begin
  Result := A_ + sLineBreak + B_;
end;

procedure TCardBookForm.On_Pick(Sender: TObject; Col, Row: Integer; var CanSelect: Boolean);
var
  id: Int64;
begin
  { The cursor move issued by Sync_Row raises this event; the panel is already
    showing that card, so re-entering here would only repaint the same text. }
  if FSync then
      exit;
  if (Row < 1) or (Row > Length(FShown)) then
      exit;
  id := FCards[FShown[Row - 1]].Id;
  Show_Card(id);
  sbStatus.SimpleText := Format('选中 #%d · 表内 %d 张 · 关系 %d 条 · 数据在 %s',
    [id, Length(FCards), Length(FRels), CS_Data_Folder]);
end;

procedure TCardBookForm.On_Seed(Sender: TObject);
var
  n: Integer;
  err: string;
begin
  Trace('onseed begin');
  if not Card_Ensure_Schema(FDir, err) then
    begin
      Trace('ensure schema failed: ' + err);
      Refresh_View('建表失败', err, 2);
      exit;
    end;
  Trace('schema ok');
  Load_All;
  if Length(FCards) > 0 then
    begin
      Refresh_View('已经有名片了',
        Lines_2(Format('表里已有 %d 张。', [Length(FCards)]),
          '想从头再看：关掉窗口，删掉 _1284_Card_Book_data 文件夹，再打开。'), 1);
      Fill_Grid(nil);
      exit;
    end;
  n := Card_Seed(FDir, err);
  Trace(Format('seed returned %d err=%s', [n, err]));
  Load_All;
  Fill_Grid(nil);
  if n = 0 then
    begin
      { Reported on screen, never as a modal box: a dialog blocks the -shots
        sweep with nobody there to dismiss it, and the demo then looks hung. }
      Refresh_View('灌数据失败', IfThen(err = '', '引擎没有返回错误信息', err), 2);
      mmoDetail.Lines.Clear;
      mmoDetail.Lines.Add('Card_Seed wrote 0 rows.');
      mmoDetail.Lines.Add(err);
      exit;
    end;
  Refresh_View(Format('%d 张名片已就位', [n]),
    Lines_2('其中 #6 与 #1 同手机（同一个人），', '#7 与 #1 同名（两个人）。'), 0);
  { Nothing is selected yet, so the detail panel would be a blank white slab and
    the window would look half loaded. Explain the two tables instead. }
  mmoDetail.Lines.Clear;
  mmoDetail.Lines.Add('左表存「现在」：这个人今天在哪。');
  mmoDetail.Lines.Add('关系表存「以前」：在哪家公司认识的、');
  mmoDetail.Lines.Add('谁介绍的、和谁同圈。');
  mmoDetail.Lines.Add('');
  mmoDetail.Lines.Add('点任意一行，右侧列出他换过的公司。');
  mmoDetail.Lines.Add('点「④ 查重」看上面埋的两处陷阱。');
  sbStatus.SimpleText := Format('表内 %d 张 · 关系 %d 条 · 数据在 %s',
    [Length(FCards), Length(FRels), CS_Data_Folder]);
end;

procedure TCardBookForm.On_Search(Sender: TObject);
var
  ids: TIntArray;
  n: Integer;
  k: string;
begin
  Load_All;
  if Length(FCards) = 0 then
    begin
      Refresh_View('表是空的', '先点「① 建账发卡」。', 1);
      Fill_Grid(nil);
      exit;
    end;
  k := Trim(edtSearch.Text);
  n := Card_Search(FCards, k, ids);
  Fill_Grid(ids);
  if k = '' then
      Refresh_View(Format('全部 %d 张', [n]),
        Lines_2('关键词是空的，所以整本都列出来。', '输入公司、姓名、标签或手机再点找人。'), 0)
  else
      Refresh_View(Format('找到 %d 张', [n]),
        Lines_2('关键词：「' + k + '」', '姓名/公司/职位/手机/邮箱/标签/备注 都参与匹配'),
        IfThen(n = 0, 2, 0));
  sbStatus.SimpleText := Format('命中 %d / %d 张 · 数据在 %s',
    [n, Length(FCards), CS_Data_Folder]);
  if n > 0 then
      Show_Card(FCards[FShown[0]].Id);
end;

procedure TCardBookForm.On_Move(Sender: TObject);
var
  id: Int64;
  err: string;
begin
  Load_All;
  if Length(FCards) = 0 then
    begin
      Refresh_View('表是空的', '先点「① 建账发卡」。', 1);
      exit;
    end;
  { Acts on the selected row; with nothing selected it acts on #3, the card the
    seed deliberately gave a movable history. }
  id := 3;
  if (sgRows.Row >= 1) and (sgRows.Row <= Length(FShown)) then
      id := FCards[FShown[sgRows.Row - 1]].Id;

  if not Card_Move(FDir, id, '成都云图科技', err) then
    begin
      if err = 'already at this company' then
          Refresh_View('已经在这家公司',
            Lines_2(Format('#%d 现在就在成都云图科技。', [id]), '换一张再试，或者点「④ 查重」。'), 1)
      else
          Refresh_View('换公司失败', err, 2);
      exit;
    end;
  Load_All;
  Fill_Grid(nil);
  Show_Card(id);
  Refresh_View(Format('#%d 换了公司', [id]),
    Lines_2('名片上的公司是「现在」，', '关系表里留着「以前」——两行都在'), 0);
  sbStatus.SimpleText := Format('#%d 已改到成都云图科技 · 关系 %d 条 · 数据在 %s',
    [id, Length(FRels), CS_Data_Folder]);
end;

procedure TCardBookForm.On_Dup(Sender: TObject);
var
  i, np, nn: Integer;
  sp, sn: TStringList;
  n: Integer;
begin
  Load_All;
  if Length(FCards) = 0 then
    begin
      Refresh_View('表是空的', '先点「① 建账发卡」。', 1);
      exit;
    end;
  n := Card_Dup_Report(FCards, sp, sn);
  { The counts are copied out before the lists are released: reading Count from a
    freed TStringList is a use-after-free that only shows up on the status bar,
    long after the lists are gone. }
  np := sp.Count;
  nn := sn.Count;
  try
    mmoDetail.Lines.BeginUpdate;
    try
      mmoDetail.Lines.Clear;
      mmoDetail.Lines.Add(Format('同号 %d 对（同一个人，两张卡）', [np]));
      for i := 0 to sp.Count - 1 do
          mmoDetail.Lines.Add(Wrap_Text('　' + sp[i], 18));
      mmoDetail.Lines.Add('');
      mmoDetail.Lines.Add(Format('同名 %d 对（两个人，一个名字）', [nn]));
      for i := 0 to sn.Count - 1 do
          mmoDetail.Lines.Add(Wrap_Text('　' + sn[i], 18));
      mmoDetail.Lines.Add('');
      mmoDetail.Lines.Add('规则：手机去掉符号取后 11 位；');
      mmoDetail.Lines.Add('姓名全角转半角、去空格与标点、转小写。');
      mmoDetail.Lines.Add('同号才可能是同一个人；同名不是。');
    finally
      mmoDetail.Lines.EndUpdate;
    end;
  finally
    sp.Free;
    sn.Free;
  end;
  Fill_Grid(nil);
  Refresh_View(Format('查重：%d 对同号', [n]),
    Lines_2('同号 = 同一个人被录了两张卡，', '同名 = 两个人重名，不能合并'), IfThen(n > 0, 1, 0));
  sbStatus.SimpleText := Format('同号 %d 对 · 同名 %d 对 · 数据在 %s',
    [np, nn, CS_Data_Folder]);
end;

procedure TCardBookForm.On_Export(Sender: TObject);
var
  p: string;
  cnt: Integer;
  err: string;
begin
  Load_All;
  if Length(FCards) = 0 then
    begin
      Refresh_View('表是空的', '先点「① 建账发卡」。', 1);
      exit;
    end;
  if not Card_Export_VCard(IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))),
    FCards, FRels, p, cnt, err) then
    begin
      Refresh_View('导出失败', err, 2);
      exit;
    end;
  Refresh_View(Format('已导出 %d 张', [cnt]),
    Lines_2(CS_VCARD_Name, 'UTF-8 带 BOM，Outlook 直接导入'), 0);
  mmoDetail.Lines.Clear;
  mmoDetail.Lines.Add('导出文件：' + CS_VCARD_Name);
  mmoDetail.Lines.Add('张数：' + IntToStr(cnt));
  mmoDetail.Lines.Add('编码：UTF-8 with BOM');
  mmoDetail.Lines.Add('');
  mmoDetail.Lines.Add('每张卡带 X-RELATION 行，');
  mmoDetail.Lines.Add('关系历史跟着卡片一起走。');
  sbStatus.SimpleText := Format('已写 %s · %d 张 · 数据在 %s',
    [CS_VCARD_Name, cnt, CS_Data_Folder]);
end;

{ One line per event into <exe prefix>_shots.log beside the PNGs. Without it a
  white rectangle cannot be told apart from a capture that never ran.

  UTF-8, the same as the self test log: the verdict line is Chinese, and one demo
  must not write two encodings. }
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
    if FileExists(p) then
        sl.LoadFromFile(p, TEncoding.UTF8);
    sl.Add(S);
    sl.SaveToFile(p, TEncoding.UTF8);
  finally
    sl.Free;
  end;
end;

{ Renders the client area into one PNG and reports which grab produced it.

  BitBlt from GetDC(Handle) copies what the window has painted; PrintWindow asks
  the window to draw itself and can come back as a white rectangle before the
  window has been painted into the desktop surface. Client DC rather than window
  DC, so the picture has no caption and no resize border to trim. }
procedure TCardBookForm.Shot_State(const Dir_, Name_: string);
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
    Log_Line(Dir_, Format('%s %dx%d via %s ok=%s',
      [Name_, r.Right, r.Bottom, how, BoolToStr(ok, True)]));
  finally
    png.Free;
    bmp.Free;
  end;
end;

{ Checks that every control fits its parent and that no two unaligned siblings
  cover each other. Aligned children are exempt from the overlap pass, because
  sharing edges is what alTop and alClient mean, but they still have to fit. }
function TCardBookForm.Verify_Layout: string;

  function Covered(const A, B: TRect): Boolean;
  var
    r: TRect;
  begin
    Result := IntersectRect(r, A, B) and (r.Right - r.Left > 1) and
      (r.Bottom - r.Top > 1);
  end;

  procedure Walk(P: TWinControl; const Path_: string);
  var
    i, j, pc, ph: Integer;
    c, d: TControl;
    ra: TRect;
  begin
    pc := P.ClientWidth;
    ph := P.ClientHeight;
    for i := 0 to P.ControlCount - 1 do
      begin
        c := P.Controls[i];
        ra := c.BoundsRect;
        if (ra.Left < 0) or (ra.Top < 0) or (ra.Right > pc) or (ra.Bottom > ph) then
            Result := Result + sLineBreak + 'OUT ' + Path_ + c.Name + ' ' +
              IntToStr(c.Left) + ',' + IntToStr(c.Top) + ' ' +
              IntToStr(c.Width) + 'x' + IntToStr(c.Height) + ' in ' +
              IntToStr(pc) + 'x' + IntToStr(ph);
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
  if sbStatus.Height < (-sbStatus.Font.Height) + 6 then
      Result := Result + sLineBreak + 'STATUSBAR height=' + IntToStr(sbStatus.Height) +
        ' font=' + IntToStr(sbStatus.Font.Height);
end;

{ The sweep the -shots switch runs: seed, search, move, duplicate check, export -
  the same order the window asks for. A broken handler shows up as a wrong
  picture instead of passing a test that never touched the UI. }
procedure TCardBookForm.Capture_Tour(const Dir_: string);
var
  report: string;
  f: TextFile;

  procedure Snap(N_: Integer; const Note_: string);
  begin
    Update;
    Application.ProcessMessages;
    Sleep(150);
    Log_Line(Dir_, Format('page%d %s verdict=%s', [N_, Note_, lblVerdict.Caption]));
    Shot_State(Dir_, Format(CS_File_Prefix + '_page%d', [N_]));
  end;

begin
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  DeleteFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_shots.log');

  { One failure inside this sweep used to raise an exception dialog, and with no
    mouse in the loop the run simply froze with nothing written. Every step is
    logged, and anything thrown is recorded as text instead of as a dialog. }
  try
    Trace('tour seed');
    btnSeed.Click;
    Snap(1, 'seeded cards');
    Trace('tour search');
    edtSearch.Text := '云图';
    btnSearch.Click;
    Snap(2, 'search 云图');
    Trace('tour move');
    { Move a card that really has somewhere to go. #1 already sits at 云图, so
      clicking 换公司 with it selected would answer "already at this company" and
      photograph a refusal instead of the history this demo is about. }
    edtSearch.Text := '韩梅梅';
    btnSearch.Click;
    btnMove.Click;
    Snap(3, 'card moved to a new company');
    Trace('tour dup');
    btnDup.Click;
    Snap(4, 'duplicate report');
    Trace('tour export');
    btnExport.Click;
    Snap(5, 'exported vcard');
  except
    on E: Exception do
      begin
        Trace('TOUR EXCEPTION ' + E.ClassName + ': ' + E.Message);
        Log_Line(Dir_, 'EXCEPTION ' + E.ClassName + ': ' + E.Message);
      end;
  end;

  { Picture and layout report must describe the same pixels. }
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

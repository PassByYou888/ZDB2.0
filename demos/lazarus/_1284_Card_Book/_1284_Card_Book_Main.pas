unit _1284_Card_Book_Main;

{ Demo 1284: a business card book, and the relation behind every card.

  Ported from S:\ZDB2_Demo\_1284_Card_Book\CardMain.pas (Delphi 13, VCL) to
  Lazarus 4.8 / FPC 3.2.2, LCL. Five buttons, one search box, six grid columns,
  the Chinese wording of the source kept.

  The subject is the difference between "who this person is now" and "how we met":

    card - one row per person, org / title are the current values;
    rel  - one row per event (worked at, introduced by, same circle).

  Moving somebody is one UPDATE on card plus one INSERT into rel, so the old
  company survives instead of being overwritten. The duplicate rule is two
  separate facts: the same normalised mobile means one human with two cards, the
  same normalised name means two humans who share a name.

  Port notes:
    * In FPC a string is UTF-8, so Ord(S[i]) is a byte. The normalisers and the
      memo wrapper therefore walk code points with Kit.Demo_Utf8_Next; a byte
      loop would map nothing and could cut a character in half.
    * System.IOUtils is not available: the self test clears its folder with
      Kit.Demo_Delete_Tree, and the vCard is written and read as raw bytes (with
      a BOM, which the test strips before looking at the first line).
    * The window capture is Kit.Demo_Save_Window (GetFormImage).
    * The grid measures its columns from the text in the cells and ellipsises
      what does not fit; the full card is one click away in the panel, which is
      what the source's hint line promised. }

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, StrUtils, Math,
  Graphics, Controls, Forms, Dialogs, StdCtrls, Grids, ExtCtrls, ComCtrls,
  LCLIntf, LCLType, LMessages, Interfaces,
  Z.Busy,
  Z.Core,
  Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL,
  ZDB2Demo.Kit;

const
  { Every file this demo writes starts with the exe name: the exe may be copied
    next to another demo's outputs, and two programs must never share a file. }
  CS_File_Prefix = '_1284_Card_Book';
  CS_Data_Folder = CS_File_Prefix + '_data';
  CS_VCARD_Name = CS_File_Prefix + '_cards.vcf';

  C_Card = 'card';
  C_Rel = 'rel';

  C_GREEN = $00408000;
  C_AMBER = $00CC6600;
  C_RED = $000000CC;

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

{ The whole matching rule, in one place, callable from the self test. }
function Norm_Text(const S: string): string;
function Norm_Phone(const S: string): string;

function Card_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
function Card_Seed(const Dir_: string; out Err_: string): Integer;
function Card_Load(const Dir_: string; out Cards_: TCardArray; out Rels_: TRelArray;
  out Err_: string): Boolean;
function Card_Search(const Cards_: TCardArray; const Key_: string;
  out Ids_: TIntArray): Integer;
function Card_Move(const Dir_: string; Id_: Int64; const NewOrg_: string;
  out Err_: string): Boolean;
function Card_Dup_Report(const Cards_: TCardArray; out Same_Person_: TStringList;
  out Same_Name_: TStringList): Integer;
function Card_Export_VCard(const Dir_: string; const Cards_: TCardArray;
  const Rels_: TRelArray; out Path_: string; out Count_: Integer;
  out Err_: string): Boolean;
function Card_Self_Test(const Dir_: string): Integer;

type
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
    procedure FormShow(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormClose(Sender: TObject; var Close_Action: TCloseAction);
    procedure On_Seed(Sender: TObject);
    procedure On_Search(Sender: TObject);
    procedure On_Move(Sender: TObject);
    procedure On_Dup(Sender: TObject);
    procedure On_Export(Sender: TObject);
    procedure On_Pick(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
  private
    FDir: string;
    { True while the code moves the grid cursor to follow the detail panel. The
      move raises OnSelectCell, which would call straight back into Show_Card. }
    FSync: Boolean;
    FCards: TCardArray;
    FRels: TRelArray;
    FShown: TIntArray;
    function Lines_2(const A_, B_: string): string;
    procedure Load_All;
    procedure Fill_Grid(const Ids_: TIntArray);
    procedure Paint_Rows;
    procedure Sync_Row(Id_: Int64);
    procedure Show_Card(Id_: Int64);
    procedure Refresh_View(const Head_, Sub_: string; Level_: Integer);
    procedure Shot_State(const Dir_, Name_: string);
    procedure Apply_Layout;
    procedure Fit_Columns;
    function Fit_Text(const S: string; Max_W: Integer): string;
  public
    function Verify_Layout: string;
    { Seed, search, move, duplicate check, export - one screenshot per state. }
    procedure Capture_Tour(const Dir_: string);
  end;

var
  CardBookForm: TCardBookForm;

implementation

{$R *.lfm}

{ Text helpers --------------------------------------------------------------- }

{ Character-count wrapping. TMemo with WordWrap=True breaks at word boundaries,
  and a run of CJK characters has no boundaries at all, so the tail is clipped at
  the right edge instead of moving to the next line. Breaking the text here keeps
  every character visible no matter what the control decides. Counting is by code
  point, because a byte count would split a Chinese character. }
function Wrap_Text(const S: string; Cols_: Integer): string;
var
  i, p, n_chars: Integer;
  cp: Cardinal;
  line: string;
begin
  Result := '';
  if Cols_ < 4 then
      Cols_ := 4;
  line := '';
  n_chars := 0;
  i := 1;
  while i <= Length(S) do
    begin
      p := i;
      if not Demo_Utf8_Next(S, i, cp) then
          Break;
      if n_chars >= Cols_ then
        begin
          Result := Result + line + sLineBreak;
          line := '';
          n_chars := 0;
        end;
      line := line + Copy(S, p, i - p);
      Inc(n_chars);
    end;
  Result := Result + line;
end;

{ Full width characters live in U+FF01..U+FF5E and map to ASCII by subtracting
  0xFEE0; the ideographic space U+3000 maps to a plain space. Doing this first
  means every later comparison sees one alphabet. }
function Norm_Text(const S: string): string;
var
  i: Integer;
  cp: Cardinal;
  ch: string;
begin
  Result := '';
  i := 1;
  while i <= Length(S) do
    begin
      if not Demo_Utf8_Next(S, i, cp) then
          Break;
      if (cp >= $FF01) and (cp <= $FF5E) then
          cp := cp - $FEE0
      else if cp = $3000 then
          cp := Ord(' ');
      { Separators inside a name carry no identity: "Zhang Wei" and "ZhangWei"
        are the same person far more often than they are two. }
      if (cp < $80) and CharInSet(Chr(cp), [' ', '-', '_', '.', '(', ')', '''']) then
          Continue;
      if (cp >= Ord('A')) and (cp <= Ord('Z')) then
          cp := cp + 32;
      Result := Result + Demo_Utf8_FromCodePoint(Cardinal(cp));
    end;
end;

{ Digits only, and the last eleven of them: 138-0013-8000, 13800138000 and
  +86 138 0013 8000 are one number. An empty mobile stays empty - two cards with
  no mobile are not the same person. }
function Norm_Phone(const S: string): string;
var
  i: Integer;
  cp: Cardinal;
  digits: string;
begin
  digits := '';
  i := 1;
  while i <= Length(S) do
    begin
      if not Demo_Utf8_Next(S, i, cp) then
          Break;
      if (cp >= $FF10) and (cp <= $FF19) then
          cp := cp - $FEE0;
      if (cp >= Ord('0')) and (cp <= Ord('9')) then
          digits := digits + Chr(cp);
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

function Run_SQL(const Dir_, SQL_: string; out Msg_: string;
  out Affected_: Integer): Boolean;
var
  sess: TZDB2SQLSession;
  res: TZDB2SQLResult;
  err: string;
begin
  Result := False;
  Msg_ := '';
  Affected_ := 0;
  sess := TZDB2SQLSession.Create(U_String(Dir_));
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
    DisposeObject(sess);
  end;
end;

{ Schema --------------------------------------------------------------------- }

function Card_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;

  function Create_One(const SQL_: string): Boolean;
  begin
    Result := Run_SQL(Dir_, SQL_, msg, n);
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
  Result := Create_One('CREATE TABLE ' + C_Card +
    ' (id BIGINT, name STRING, org STRING, title STRING, mobile STRING,' +
    ' tel STRING, mail STRING, tags STRING, note STRING, updated STRING)');
  if not Result then
      exit;
  Result := Create_One('CREATE TABLE ' + C_Rel +
    ' (id BIGINT, card_id BIGINT, kind STRING, target STRING, since_ STRING)');
end;

{ Twelve cards, eight relations. Deliberate traps, because a card book that only
  contains clean data proves nothing:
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
function Card_Search(const Cards_: TCardArray; const Key_: string;
  out Ids_: TIntArray): Integer;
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
      hay := LowerCase(Cards_[i].Name_ + ' ' + Cards_[i].Org_ + ' ' +
        Cards_[i].Title_ + ' ' + Cards_[i].Mobile + ' ' +
        Norm_Phone(Cards_[i].Mobile) + ' ' + Cards_[i].Tel + ' ' +
        Cards_[i].Mail + ' ' + Cards_[i].Tags + ' ' + Cards_[i].Note_);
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

  ok := Run_SQL(Dir_, Format('INSERT INTO %s (id, card_id, kind, target, since_) ' +
    'VALUES (%d, %d, %s, %s, %s)',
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

{ Raw byte write and read: FPC has no TFile.WriteAllText, and a BOM is wanted for
  the vCard, so the caller adds it. }
procedure Write_Raw(const Path_, Text_: string; const With_Bom: Boolean);
var
  fs: TFileStream;
  bom: array[0..2] of Byte = ($EF, $BB, $BF);
begin
  fs := TFileStream.Create(Path_, fmCreate);
  try
    if With_Bom then
        fs.WriteBuffer(bom, 3);
    if Length(Text_) > 0 then
        fs.WriteBuffer(Text_[1], Length(Text_));
  finally
    fs.Free;
  end;
end;

function Read_Raw(const Path_: string): string;
var
  fs: TFileStream;
  n: Int64;
begin
  Result := '';
  fs := TFileStream.Create(Path_, fmOpenRead or fmShareDenyNone);
  try
    n := fs.Size;
    if n <= 0 then
        exit;
    SetLength(Result, n);
    fs.ReadBuffer(Result[1], n);
  finally
    fs.Free;
  end;
end;

{ vCard 3.0, plain text, UTF-8 with BOM: the one format Outlook, iOS contacts and
  every phone on the market will import without a dialog asking about encoding. }
function Card_Export_VCard(const Dir_: string; const Cards_: TCardArray;
  const Rels_: TRelArray; out Path_: string; out Count_: Integer;
  out Err_: string): Boolean;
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
      Write_Raw(Path_, p, True);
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
  vp, raw: string;
  vcount: Integer;
  ok_load: Boolean;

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
    Demo_Delete_Tree(Dir_);
    ForceDirectories(Dir_);

    Check('schema created', Card_Ensure_Schema(Dir_, err), err);
    n := Card_Seed(Dir_, err);
    Check('seed wrote 12 cards', n = 12, Format('rows=%d err=%s', [n, err]));

    { FPC evaluates the arguments before the call, so a count formatted inline    
      would report the arrays from before the load. Load first, then describe. }
    ok_load := Card_Load(Dir_, cards, rels, err);
    Check('load both tables', ok_load,
      Format('cards=%d rels=%d err=%s', [Length(cards), Length(rels), err]));
    Check('card count', Length(cards) = 12, IntToStr(Length(cards)));
    Check('relation count', Length(rels) = 8, IntToStr(Length(rels)));

    { Search is the only way an operator reaches a card, so it is tested as a
      count, not as "it did not crash". Four cards are at 成都云图科技
      (#1 #2 #9 #12) and the keyword is matched against the card fields only,
      never against the relation history. }
    n := Card_Search(cards, '云图', ids);
    Check('search 云图 hits 4', n = 4, Format('hits=%d', [n]));
    n := Card_Search(cards, '采购', ids);
    Check('search 采购 hits 2', n = 2, Format('hits=%d', [n]));
    n := Card_Search(cards, '13800138000', ids);
    Check('search by bare digits finds both cards', n = 2, Format('hits=%d', [n]));
    n := Card_Search(cards, '', ids);
    Check('empty keyword returns everything', n = 12, Format('hits=%d', [n]));

    { The normalisers are the duplicate rule; a byte loop that does nothing still
      passes "same name" checks, so the full width and padding cases are explicit. }
    Check('norm_text folds full width and padding',
      Norm_Text('Ｚｈａｎｇ　Ｗｅｉ') = 'zhangwei',
      Norm_Text('Ｚｈａｎｇ　Ｗｅｉ'));
    Check('norm_phone keeps the last eleven digits',
      Norm_Phone('+86 138-0013-8000') = '13800138000',
      Norm_Phone('+86 138-0013-8000'));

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
    raw := Read_Raw(vp);
    Check('vcard starts with a utf-8 bom',
      (Length(raw) > 3) and (Byte(raw[1]) = $EF) and (Byte(raw[2]) = $BB) and
      (Byte(raw[3]) = $BF), Format('bytes=%.3s', [Copy(raw, 1, 3)]));
    if (Length(raw) > 3) then
        raw := Copy(raw, 4, MaxInt);
    Check('vcard readable as utf-8', Pos('BEGIN:VCARD', raw) = 1, Copy(raw, 1, 20));
    Check('vcard carries history', Pos('X-RELATION:', raw) > 0, 'x-relation');
    Check('vcard keeps chinese name', Pos('张伟', raw) > 0, '张伟');

    lines.Insert(0, 'demo 1284 card book - self test');
    lines.Insert(1, 'dir: ' + Dir_);
    lines.Insert(2, '');
    lines.Add('');
    lines.Add(Format('RESULT  %d failure(s)', [fails]));
    lines.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);
    Result := fails;
  finally
    lines.Free;
  end;
end;

{ ---------------------------------------------------------------------- window }

procedure TCardBookForm.Apply_Layout;
var
  Row_Top, Grid_W, Grid_H: Integer;
begin
  Constraints.MinWidth := 1024;
  Constraints.MinHeight := 700;
  pnlTop.Height := 130;

  lblTitle.AutoSize := False;
  lblTitle.WordWrap := True;
  lblTitle.SetBounds(16, 8, pnlTop.ClientWidth - 32, 36);

  lblPain.AutoSize := False;
  lblPain.WordWrap := True;
  lblPain.SetBounds(16, 50, pnlTop.ClientWidth - 32, 26);

  lblRule.AutoSize := False;
  lblRule.WordWrap := True;
  lblRule.SetBounds(16, 86, pnlTop.ClientWidth - 32, 26);

  lblVerdict.AutoSize := False;
  lblVerdict.WordWrap := True;
  lblVerdict.SetBounds(18, 14, pnlCard.ClientWidth - 36, 66);

  lblSub.AutoSize := False;
  lblSub.WordWrap := True;
  lblSub.SetBounds(18, 88, pnlCard.ClientWidth - 36, 72);

  mmoDetail.Anchors := [];
  mmoDetail.SetBounds(18, 170, pnlCard.ClientWidth - 36,
    Max(80, pnlCard.ClientHeight - 188));
  mmoDetail.Anchors := [akLeft, akTop, akRight, akBottom];

  lblHint.Left := pnlButtons.ClientWidth - lblHint.Width - 20;

  sbStatus.Font.Height := -16;
  { The grid and the empty panel are laid out by hand instead of by alClient.
    A control that is not visible takes no part in the parent's alignment pass,
    so an alClient grid that starts hidden keeps its design-time width for the
    rest of the run; the columns were then measured at 690 while the window was
    1280 wide, and the phone column carried an ellipsis nobody could explain. }
  Row_Top := pnlTop.Height + pnlButtons.Height;
  Grid_W := ClientWidth - pnlCard.Width;
  Grid_H := ClientHeight - Row_Top - sbStatus.Height;
  if Grid_W < 200 then
      Grid_W := 200;
  if Grid_H < 120 then
      Grid_H := 120;
  sgRows.Anchors := [];
  sgRows.SetBounds(0, Row_Top, Grid_W, Grid_H);
  sgRows.Anchors := [akLeft, akTop];
  pnlEmpty.Anchors := [];
  pnlEmpty.SetBounds(0, Row_Top, Grid_W, Grid_H);
  pnlEmpty.Anchors := [akLeft, akTop];
  Demo_Log(Format('layout cw=%d ch=%d card=%d grid=%d,%d %dx%d',
    [ClientWidth, ClientHeight, pnlCard.Width, sgRows.Left, sgRows.Top,
     sgRows.ClientWidth, sgRows.ClientHeight]));
  { Measure and repaint here, not only when the rows are filled: the grid gets its
    final width after the form has been sized, and a search result must survive a
    resize unchanged. }
  Paint_Rows;
end;

{ Widths are measured from the text in the cells: the company column carries
  "Analytical Engine" and "成都云图科技", and a fixed 148 clipped both.

  When the six needs do not fit, the two long free-text columns give way first
  (company, then title) and only then the name and the mobile, each down to a
  floor below which the column stops being useful. The id and the tag column are
  cheap and keep their width - an id clipped to "1…" is worse than a company name
  clipped, because the id is how the operator names the card. }
procedure TCardBookForm.Fit_Columns;
const
  Max_Share = 0.34;
  Tag_Min = 132;
  { The narrowest the tag column may become while lending width to the others. }
  Tag_Keep = 120;
  { Shrink priority: company, title, name, mobile, id. }
  Order: array[0..4] of Integer = (2, 3, 1, 4, 0);
  Floor: array[0..4] of Integer = (44, 84, 96, 96, 108);
var
  w: array[0..4] of Integer;
  i, k, r, avail, sum, need, cap, excess, cut, rest, flex, tag_pick,
  floor_sum, keep, tag_cur, take: Integer;
  need_at: array[0..4] of Integer;
begin
  if (sgRows = nil) or (sgRows.ColCount < 6) then
      exit;
  avail := sgRows.ClientWidth - 4;
  if avail < 520 then
      avail := 520;
  cap := Trunc(avail * Max_Share);
  sum := 0;
  for i := 0 to 4 do
    begin
      need := sgRows.Canvas.TextWidth(sgRows.Cells[i, 0]) + 20;
      for r := 1 to sgRows.RowCount - 1 do
        begin
          if sgRows.Cells[i, r] = '' then
              Continue;
          need := Max(need, sgRows.Canvas.TextWidth(sgRows.Cells[i, r]) + 14);
        end;
      { The id column is four digits at most; giving it the measured width keeps
        it from stealing space from a company name. }
      if need > cap then
          need := cap;
      { Remember the honest need before the cap: the lending pass below has to
        know how much a column is short, not how much it asked for. }
      need_at[i] := need;
      if need < Floor[i] then
          need := Floor[i];
      w[i] := need;
      Inc(sum, need);
    end;
  { The mobile column is served first: it is a fixed shape - thirteen characters
    of digits and dashes - and half a phone number is useless, while a shortened
    company name is not. What is left goes to the three free-text columns in
    proportion to what each one asked for, which makes the table look like a table
    instead of six narrow columns against a wall of white. When even that does not
    fit, the longest column gives way first and stops at its floor. }
  tag_pick := Max(Tag_Min, avail div 5);
  rest := avail - w[0] - tag_pick;
  if rest < 0 then
      rest := 0;
  keep := Min(rest, w[4]);
  Dec(rest, keep);
  flex := w[1] + w[2] + w[3];
  if flex <= 0 then
      flex := 1;
  floor_sum := Floor[1] + Floor[2] + Floor[3];
  if rest >= floor_sum then
    begin
      for i := 1 to 3 do
          w[i] := Max(Floor[i], (rest * w[i]) div flex);
    end
  else
    begin
      excess := floor_sum - rest;
      for k := 0 to 4 do
        begin
          if excess <= 0 then
              Break;
          i := Order[k];
          if i = 4 then
              Continue;
          cut := Min(excess, Max(0, w[i] - Floor[i]));
          Dec(w[i], cut);
          Dec(excess, cut);
        end;
    end;
  w[4] := Max(Floor[4], keep);
  { Last pass: a column that still needs more than this share gives it lends from
    the tag column, which holds short values and reads fine a little narrower.
    Truncating "Analytical Engine" while the tag column has a hundred pixels of
    white in it is the kind of defect a user spots at once and cannot explain. }
  tag_cur := avail - w[0] - w[1] - w[2] - w[3] - w[4];
  for k := 0 to 4 do
    begin
      i := Order[k];
      if w[i] >= need_at[i] then
          Continue;
      take := Min(need_at[i] - w[i], Max(0, tag_cur - Tag_Keep));
      if take > 0 then
        begin
          Inc(w[i], take);
          Dec(tag_cur, take);
        end;
    end;
  sum := 0;
  for i := 0 to 4 do
    begin
      sgRows.ColWidths[i] := w[i];
      Inc(sum, w[i]);
    end;
  sgRows.ColWidths[5] := Max(120, avail - sum);
  Demo_Log(Format('fit avail=%d cols=%d,%d,%d,%d,%d,%d', [avail,
    sgRows.ColWidths[0], sgRows.ColWidths[1], sgRows.ColWidths[2],
    sgRows.ColWidths[3], sgRows.ColWidths[4], sgRows.ColWidths[5]]));
end;

{ The grid does not wrap a cell, so anything that does not fit ends with an
  ellipsis instead of being cut mid character; a click on the row shows the whole
  card in the panel. Walked per code point, because a byte offset would split a
  Chinese character. }
function TCardBookForm.Fit_Text(const S: string; Max_W: Integer): string;
var
  i, n, last, w, cut: Integer;
begin
  if (S = '') or (Max_W <= 8) then
    begin
      Result := S;
      exit;
    end;
  n := Length(S);
  i := 1;
  last := 1;
  cut := n;
  while i <= n do
    begin
      if (Byte(S[i]) and $C0) <> $80 then
          last := i;
      if sgRows.Canvas.TextWidth(Copy(S, 1, i)) > Max_W then
        begin
          cut := last - 1;
          if cut < 1 then
              cut := 1;
          exit(Copy(S, 1, cut) + '…');
        end;
      Inc(i);
    end;
  Result := S;
end;

procedure TCardBookForm.FormCreate(Sender: TObject);
begin
  Demo_Log('formcreate begin');
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + CS_Data_Folder;
  Demo_Log('formcreate apply layout');
  Apply_Layout;
  Demo_Log('formcreate layout done');
  sgRows.Cells[0, 0] := '编号';
  sgRows.Cells[1, 0] := '姓名';
  sgRows.Cells[2, 0] := '公司';
  sgRows.Cells[3, 0] := '职位';
  sgRows.Cells[4, 0] := '手机';
  sgRows.Cells[5, 0] := '标签';
  Load_All;
  Fill_Grid(nil);
  Refresh_View('等待操作',
    Lines_2('点「① 建账发卡」灌 12 张名片，', '再点「② 找人」或直接在框里输入关键词。'), 0);
  sbStatus.SimpleText := '数据目录 ' + CS_Data_Folder;
  Demo_Log('form created, cards=' + IntToStr(Length(FCards)) +
    ' rels=' + IntToStr(Length(FRels)) + ' dir=' + FDir);
  Busy_Wrap_Buttons(Self);
end;

procedure TCardBookForm.FormShow(Sender: TObject);
begin
  { The window is sized before it is shown, so this is the first moment the grid
    has its real width. Everything measured earlier was measured at design size. }
  Apply_Layout;
end;

procedure TCardBookForm.FormResize(Sender: TObject);
begin
  Apply_Layout;
end;

procedure TCardBookForm.FormClose(Sender: TObject; var Close_Action: TCloseAction);
begin
  Demo_Log('closed, verdict=' + lblVerdict.Caption);
  Demo_Save_Window(Self, Demo_File('screen', '.png'));
  Close_Action := caFree;
  { The pump lives in the .lpr and tests this flag, so the window ends it here. }
  Application.Terminate;
end;

procedure TCardBookForm.Load_All;
var
  err: string;
begin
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
      { A table the catalog knows and that was never written cannot be read: the
        engine answers "the table database does not exist". Straight after CREATE
        that is the normal state of an empty store, not a defect worth a red card. }
      if Pos('does not exist', err) > 0 then
          Demo_Log('store is empty: ' + err)
      else
          Demo_Log('load failed: ' + err);
      SetLength(FCards, 0);
      SetLength(FRels, 0);
    end;
end;

{ The grid shows either everything or a search result; both are just id lists, so
  one painter covers both and the two cannot drift apart. }
procedure TCardBookForm.Fill_Grid(const Ids_: TIntArray);
var
  i, j: Integer;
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
  Paint_Rows;

  { Two alClient siblings would split the free area instead of covering it, so  
    exactly one of them is visible at a time: the grid when there is something to  
    show, the plain white panel with one sentence when there is not. }
  pnlEmpty.Visible := Length(FShown) = 0;
  sgRows.Visible := not pnlEmpty.Visible;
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

{ Writes the visible rows from the card array, then narrows each cell to its
  column. It reads the array, never the cells, so it can be run again after a
  resize: the ellipsis added on the previous pass is not part of the source text.
  Without this the columns were measured once, at the width the grid happened to
  have while the form was still being laid out - the phone column kept an ellipsis
  on a window wide enough to show it, and the header stopped halfway across. }
procedure TCardBookForm.Paint_Rows;
var
  i, j, r: Integer;
  src_text: string;
begin
  if not Assigned(sgRows) then
      exit;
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
  Fit_Columns;
  for i := 0 to Length(FShown) - 1 do
    begin
      r := i + 1;
      for j := 0 to 5 do
        begin
          src_text := sgRows.Cells[j, r];
          sgRows.Cells[j, r] := Fit_Text(src_text, sgRows.ColWidths[j] - 12);
          { A silent ellipsis is how a column defect hides. Say which column and
            which row lost text, so the log answers "is anything cut?" without a
            screenshot. }
          if (sgRows.Cells[j, r] <> src_text) and (sgRows.ClientWidth > 620) then
              Demo_Log(Format('clipped col=%d row=%d width=%d text=%s',
                [j, r, sgRows.ColWidths[j], src_text]));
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
  i, j, rel_count: Integer;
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
    { The history is the reason this demo exists: without it the card is only a
      phone number with a name attached. It is written before the free-text note
      because at the 1024x700 minimum the panel holds twelve lines and a note of
      three or four would push the history below the fold - the one block the
      window exists to show must not be the block that needs scrolling. }
    rel_count := 0;
    for j := 0 to Length(FRels) - 1 do
      if FRels[j].Card_Id = c.Id then
          Inc(rel_count);
    mmoDetail.Lines.Add(Format('关系历史（%d 条）', [rel_count]));
    for j := 0 to Length(FRels) - 1 do
      if FRels[j].Card_Id = c.Id then
          mmoDetail.Lines.Add(Format('　%s %s · %s',
            [FRels[j].Kind_, FRels[j].Target_, FRels[j].Since_]));
    if rel_count = 0 then
        mmoDetail.Lines.Add('　（无：换过公司才有历史）');
    mmoDetail.Lines.Add('');
    mmoDetail.Lines.Add('备注');
    mmoDetail.Lines.Add(Wrap_Text('　' + c.Note_, 16));
  finally
    mmoDetail.Lines.EndUpdate;
  end;
  mmoDetail.SelStart := 0;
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

procedure TCardBookForm.On_Pick(Sender: TObject; ACol, ARow: Integer;
  var CanSelect: Boolean);
var
  id: Int64;
begin
  { The cursor move issued by Sync_Row raises this event; the panel is already
    showing that card, so re-entering here would only repaint the same text. }
  if FSync then
      exit;
  if (ARow < 1) or (ARow > Length(FShown)) then
      exit;
  id := FCards[FShown[ARow - 1]].Id;
  Show_Card(id);
  sbStatus.SimpleText := Format('选中 #%d · 表内 %d 张 · 关系 %d 条 · 数据在 %s',
    [id, Length(FCards), Length(FRels), CS_Data_Folder]);
end;

procedure TCardBookForm.On_Seed(Sender: TObject);
var
  n: Integer;
  err: string;
begin
  if not Card_Ensure_Schema(FDir, err) then
    begin
      Demo_Log('ensure schema failed: ' + err);
      Refresh_View('建表失败', err, 2);
      exit;
    end;
  Load_All;
  if Length(FCards) > 0 then
    begin
      Refresh_View('已经有名片了',
        Lines_2(Format('表里已有 %d 张。', [Length(FCards)]),
          '想从头再看：关掉窗口，删掉 ' + CS_Data_Folder + ' 文件夹，再打开。'), 1);
      Fill_Grid(nil);
      exit;
    end;
  n := Card_Seed(FDir, err);
  Demo_Log(Format('seed returned %d err=%s', [n, err]));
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
  mmoDetail.Lines.Add('左表存现在，右表存以前。');
  mmoDetail.Lines.Add('现在：今天在哪家公司。');
  mmoDetail.Lines.Add('以前：哪家公司认识的、');
  mmoDetail.Lines.Add('谁介绍的、和谁同圈。');
  mmoDetail.Lines.Add('');
  mmoDetail.Lines.Add('点任意一行看整张卡。');
  mmoDetail.Lines.Add('点「④ 查重」看两处陷阱。');
  mmoDetail.SelStart := 0;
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
            Lines_2(Format('#%d 现在就在成都云图科技。', [id]),
              '换一张再试，或者点「④ 查重」。'), 1)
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
  i, np, nn, n: Integer;
  sp, sn: TStringList;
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
          mmoDetail.Lines.Add(Wrap_Text('　' + sp[i], 16));
      mmoDetail.Lines.Add('');
      mmoDetail.Lines.Add(Format('同名 %d 对（两个人，一个名字）', [nn]));
      for i := 0 to sn.Count - 1 do
          mmoDetail.Lines.Add(Wrap_Text('　' + sn[i], 16));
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
  mmoDetail.SelStart := 0;
  Fill_Grid(nil);
  Refresh_View(Format('查重：%d 对同号', [n]),
    Lines_2('同号 = 同一个人被录了两张卡，', '同名 = 两个人重名，不能合并'),
    IfThen(n > 0, 1, 0));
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
  mmoDetail.SelStart := 0;
  sbStatus.SimpleText := Format('已写 %s · %d 张 · 数据在 %s',
    [CS_VCARD_Name, cnt, CS_Data_Folder]);
end;

{ Test rig -------------------------------------------------------------------- }

procedure TCardBookForm.Shot_State(const Dir_, Name_: string);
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
  Demo_Log(Format('shot %s %dx%d ok=%s',
    [Name_, ClientWidth, ClientHeight, BoolToStr(ok, True)]));
end;

{ Checks that every control fits its parent and that no two unaligned siblings
  cover each other, and that no font is below 12 pt. Aligned children are exempt
  from the overlap pass, because sharing edges is what alTop and alClient mean. }
function TCardBookForm.Verify_Layout: string;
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
        else if c is TEdit then
            fh := TEdit(c).Font.Height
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

{ The sweep the -shots switch runs: seed, search, move, duplicate check, export -
  the same order the window asks for. A broken handler shows up as a wrong picture
  instead of passing a test that never touched the UI. }
procedure TCardBookForm.Capture_Tour(const Dir_: string);
var
  s: TStringList;
  p: string;
begin
  ForceDirectories(Dir_);
  Demo_Log(Format('tour start %dx%d', [ClientWidth, ClientHeight]));
  { The sweep has to start from a known state. A second run otherwise photographs
    the leftovers of the first: "已经有名片了" instead of a fresh seed, and a move
    that answers "已经在这家公司". }
  if DirectoryExists(FDir) then
      Demo_Delete_Tree(FDir);
  SetLength(FCards, 0);
  SetLength(FRels, 0);
  SetLength(FShown, 0);
  Fill_Grid(nil);

  btnSeed.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page1_seeded');
  Demo_Log('page1 ' + lblVerdict.Caption);

  edtSearch.Text := '云图';
  btnSearch.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page2_search');
  Demo_Log('page2 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  { Move a card that really has somewhere to go. #1 already sits at 云图, so
    clicking 换公司 with it selected would answer "already at this company" and
    photograph a refusal instead of the history this demo is about. }
  edtSearch.Text := '韩梅梅';
  btnSearch.Click;
  Application.ProcessMessages;
  Sleep(250);
  btnMove.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page3_moved');
  Demo_Log('page3 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnDup.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page4_dup');
  Demo_Log('page4 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  btnExport.Click;
  Application.ProcessMessages;
  Sleep(400);
  Shot_State(Dir_, 'page5_export');
  Demo_Log('page5 ' + lblVerdict.Caption + ' :: ' + lblSub.Caption);

  p := IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix + '_layout.log';
  s := TStringList.Create;
  try
    s.Add(Format('%dx%d', [ClientWidth, ClientHeight]));
    s.Add(Verify_Layout);
    s.SaveToFile(p, TEncoding.UTF8);
  finally
    s.Free;
  end;
  Demo_Log('tour done');
end;

end.

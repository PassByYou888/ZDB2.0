unit MergeMain;

{ Duplicate customers, and the merge that does not lose the loser.

  The pain
  --------
  A customer is written three times: "Zhang Wei / 138-0013-8000",
  "zhangwei / 13800138000", "ZHANG WEI / 138 0013 8000". Reports count three
  people, sales calls the same person three times, and every fix is manual. The
  hard part is not finding the duplicates - it is merging them without deleting
  anything, because the duplicate row may be the one an invoice points at.

  The answer here
  ---------------
  Rows are never deleted. The winner keeps its identity; every loser gets
  merged_into = <winner id>. Reports then read only rows with merged_into = 0,
  while invoices that reference a loser still resolve - to a row that still
  exists. Merging twice is harmless: the second pass finds nothing left to do.

  The key is explicit
  -------------------
  Two rows are the same customer when a normalised (name, phone) matches.
  Normalising means: full-width to half-width, lower case, drop spaces and
  punctuation inside names, keep digits only inside phone numbers. That rule is
  one function, printed in the window, so an operator can disagree with it and
  see exactly which pair it called equal.
}

{$DEFINE FPC_DELPHI_MODE}
{$I ..\..\..\dep\Z.Define.inc}

interface

uses
  Z.Busy, 
  { First, so the VCL classes listed after it win every name clash; PrintWindow
    lives in Winapi.WinSpool and not in Winapi.Windows. }
  Winapi.Windows, Winapi.WinSpool,
  SysUtils, Classes, Math, StrUtils, Diagnostics, System.IOUtils,
  Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Grids, Vcl.ComCtrls,
  Vcl.Graphics, Vcl.Imaging.PngImage,
  Z.Core, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset,
  Z.ZDB2.DataSet.SQL;

type
  TMergeForm = class(TForm)
    pnlTop: TPanel;
    lblTitle: TLabel;
    lblPain: TLabel;
    lblRule: TLabel;
    pnlButtons: TPanel;
    btnSeed: TButton;
    btnFind: TButton;
    btnMerge: TButton;
    lblHint: TLabel;
    pnlCard: TPanel;
    lblVerdict: TLabel;
    lblSub: TLabel;
    mmoGroups: TMemo;
    sgRows: TStringGrid;
    sbStatus: TStatusBar;
    pnlEmpty: TPanel;
    lblEmpty: TLabel;
    procedure FormCreate(Sender: TObject);
    procedure FormResize(Sender: TObject);
    procedure FormClose(Sender: TObject; var Action: TCloseAction);
    procedure On_Seed(Sender: TObject);
    procedure On_Find(Sender: TObject);
    procedure On_Merge(Sender: TObject);
  private
    FDir: string;
    FAdjusting: Boolean;
    { TLabel cannot break a Chinese sentence, so the card subtitle is authored
      as two short lines; every call site passes them through Lines_2. }
    function Lines_2(const A_, B_: string): string;
    procedure Refresh_View(const Head_, Sub_: string; Level_: Integer);
    procedure Shot_State(const Dir_, Name_: string);
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    { Every control against its parent's client area, plus sibling overlap. The
      designer only ever shows one size, so a clipped or covered layout is caught
      here instead of by a user with a different monitor. }
    function  Verify_Layout: string;
    { Clicks seed, find, merge in that order, one screenshot per state. }
    procedure Capture_Tour(const Dir_: string);
  end;

var
  MergeForm: TMergeForm;

const
  { Every file this demo writes starts with the exe name: the exe may be copied
    next to another demo's outputs, and two programs must never share a file. }
  CS_File_Prefix = '_1263_Customer_Merge_Demo';
  CS_Data_Folder = CS_File_Prefix + '_data';

  C_Customers = 'customers';

type
  TCustomer = record
    Id: Int64;
    Name_: string;
    Phone: string;
    City: string;
    Merged: Int64;
    Key: string;
    Master: Int64;
  end;

  TCustomers = array of TCustomer;

{ The whole duplicate rule, in one place, callable from the self test. }
function Merge_Norm_Text(const S: string): string;
function Merge_Norm_Phone(const S: string): string;
function Merge_Key(const Name_, Phone_: string): string;

function Merge_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
function Merge_Seed(const Dir_: string; out Err_: string): Integer;
function Merge_Load(const Dir_: string; out Rows_: TCustomers; out Err_: string): Boolean;
function Merge_Group(const Rows_: TCustomers; out Groups_: Integer; out Dups_: Integer): Integer;
function Merge_Apply(const Dir_: string; out Err_: string): Integer;
function Merge_Self_Test(const Dir_: string): Integer;

implementation

{$R *.dfm}

const
  C_GREEN = $00408000;
  C_AMBER = $00CC6600;
  C_RED = $000000CC;

{ Full width characters live in U+FF01..U+FF5E and map to ASCII by subtracting
  0xFEE0; the ideographic space U+3000 maps to a plain space. Doing this first
  means every later comparison sees one alphabet. }
function Merge_Norm_Text(const S: string): string;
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
  +86 138 0013 8000 are one number. }
function Merge_Norm_Phone(const S: string): string;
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

function Merge_Key(const Name_, Phone_: string): string;
begin
  Result := Merge_Norm_Text(Name_) + '|' + Merge_Norm_Phone(Phone_);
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

function Merge_Ensure_Schema(const Dir_: string; out Err_: string): Boolean;
var
  msg: string;
  n: Integer;
begin
  Err_ := '';
  if not DirectoryExists(Dir_) then
      ForceDirectories(Dir_);
  { merged_into = 0 means "this row is a customer"; any other value is the id of
    the row it was folded into. Zero rather than NULL keeps the comparison in the
    dataset a plain integer test. }
  Result := Run_SQL(Dir_, 'CREATE TABLE ' + C_Customers +
    ' (id BIGINT, name STRING, phone STRING, city STRING, merged_into BIGINT)', msg, n);
  if not Result then
    begin
      if Pos('exist', LowerCase(msg)) = 0 then
        begin
          Err_ := msg;
          exit;
        end;
      Result := True;
    end;
end;

{ Twelve rows, five customers: the same person entered with different casing,
  spacing, dash style and full-width digits. Deterministic, so the self test can
  state exact counts. }
function Merge_Seed(const Dir_: string; out Err_: string): Integer;
const
  Names: array[0..11] of string = (
    'Zhang Wei', 'zhangwei', 'ZHANG WEI',
    '李雷', '李 雷', '李雷 ',
    'Ada Lovelace', 'ada lovelace', 'ADA  LOVELACE',
    'Ken Thompson', 'ken thompson', 'Grace Hopper');
  Phones: array[0..11] of string = (
    '138-0013-8000', '13800138000', '138 0013 8000',
    '139-0000-1111', '13900001111', '139 0000 1111',
    '137-0000-2222', '13700002222', '137 0000 2222',
    '136-0000-3333', '13600003333', '135-0000-4444');
  Cities: array[0..11] of string = (
    '成都', '成都', 'Chengdu',
    '北京', '北京', 'Beijing',
    '上海', '上海', 'Shanghai',
    '武汉', 'Wuhan', '杭州');
var
  ds: TZDB2DataSet;
  i: Integer;
begin
  Result := 0;
  Err_ := '';
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Customers;
      ds.Page_Rows := 32;
      ds.Active := True;
      ds.DisableControls;
      try
        for i := 0 to 11 do
          begin
            ds.Append;
            ds.FieldByName('id').AsLargeInt := i + 1;
            ds.FieldByName('name').AsString := Names[i];
            ds.FieldByName('phone').AsString := Phones[i];
            ds.FieldByName('city').AsString := Cities[i];
            ds.FieldByName('merged_into').AsLargeInt := 0;
            ds.Post;
            Inc(Result);
          end;
      finally
        ds.EnableControls;
      end;
    except
      on E: Exception do
          Err_ := E.ClassName + ': ' + E.Message;
    end;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
end;

function Merge_Load(const Dir_: string; out Rows_: TCustomers; out Err_: string): Boolean;
var
  ds: TZDB2DataSet;
  n: Integer;
  r: TCustomer;
begin
  Result := False;
  Err_ := '';
  SetLength(Rows_, 0);
  ds := TZDB2DataSet.Create(nil);
  try
    try
      ds.Database_Path := Dir_;
      ds.Table := C_Customers;
      ds.ReadOnly := True;
      ds.Page_Rows := 32;
      ds.Active := True;
      n := 0;
      ds.First;
      while not ds.Eof do
        begin
          r.Id := ds.FieldByName('id').AsLargeInt;
          r.Name_ := ds.FieldByName('name').AsString;
          r.Phone := ds.FieldByName('phone').AsString;
          r.City := ds.FieldByName('city').AsString;
          r.Merged := ds.FieldByName('merged_into').AsLargeInt;
          r.Key := Merge_Key(r.Name_, r.Phone);
          r.Master := r.Id;
          if n >= Length(Rows_) then
              SetLength(Rows_, n + 32);
          Rows_[n] := r;
          Inc(n);
          ds.Next;
        end;
      SetLength(Rows_, n);
      Result := True;
    except
      on E: Exception do
          Err_ := E.ClassName + ': ' + E.Message;
    end;
  finally
    ds.Active := False;
    DisposeObject(ds);
  end;
end;

{ Marks every row with the master of its group: the lowest id among the rows that
  share a key and have not been merged yet. Groups_ counts distinct keys, not
  rows - counting rows here made twelve rows report twelve customers, which is
  exactly the bug this demo exists to fix. }
function Merge_Group(const Rows_: TCustomers; out Groups_: Integer; out Dups_: Integer): Integer;
var
  i, j: Integer;
  key_: string;
  master: Int64;
  seen: TStringList;
begin
  Groups_ := 0;
  Dups_ := 0;
  seen := TStringList.Create;
  try
    seen.Sorted := True;
    seen.Duplicates := dupIgnore;
    for i := 0 to Length(Rows_) - 1 do
      begin
        if Rows_[i].Merged <> 0 then
            Continue;
        key_ := Rows_[i].Key;
        if seen.IndexOf(key_) < 0 then
          begin
            seen.Add(key_);
            Inc(Groups_);
          end;
        master := Rows_[i].Id;
        { A second pass over the same key is what makes the winner the lowest id
          regardless of iteration order. }
        for j := 0 to Length(Rows_) - 1 do
          if (Rows_[j].Merged = 0) and (Rows_[j].Key = key_) and (Rows_[j].Id < master) then
              master := Rows_[j].Id;
        Rows_[i].Master := master;
        if Rows_[i].Id <> master then
            Inc(Dups_);
      end;
  finally
    seen.Free;
  end;
  Result := Groups_;
end;

{ Writes merged_into for the losers only. One UPDATE per loser, because the
  engine has no multi-row UPDATE yet; twelve rows hide that cost, a million would
  not, and that is a gap worth fixing in the engine rather than here. }
function Merge_Apply(const Dir_: string; out Err_: string): Integer;
var
  rows: TCustomers;
  i, groups, dups, affected: Integer;
  msg: string;
  ok: Boolean;
begin
  Result := 0;
  Err_ := '';
  if not Merge_Load(Dir_, rows, Err_) then
      exit;
  Merge_Group(rows, groups, dups);
  for i := 0 to Length(rows) - 1 do
    begin
      if (rows[i].Merged = 0) and (rows[i].Master <> rows[i].Id) then
        begin
          ok := Run_SQL(Dir_, Format('UPDATE %s SET merged_into = %d WHERE id = %d',
            [C_Customers, rows[i].Master, rows[i].Id]), msg, affected);
          if not ok then
            begin
              Err_ := msg;
              exit;
            end;
          Inc(Result);
        end;
    end;
end;

{ ------------------------------------------------------------------ self test }

function Merge_Self_Test(const Dir_: string): Integer;
var
  lines: TStringList;
  fails, n, groups, dups, merged, active, total: Integer;
  rows: TCustomers;
  err: string;
  ok: Boolean;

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

  function Count_Active: Integer;
  var
    r: TCustomers;
    e2: string;
    i: Integer;
  begin
    Result := 0;
    if not Merge_Load(Dir_, r, e2) then
        exit;
    for i := 0 to Length(r) - 1 do
      if r[i].Merged = 0 then
          Inc(Result);
  end;

begin
  fails := 0;
  lines := TStringList.Create;
  try
    if DirectoryExists(Dir_) then
        TDirectory.Delete(Dir_, True);
    ForceDirectories(Dir_);

    { The rule itself first: if the key is wrong, every later count is noise. }
    Check('key ignores case and spaces',
      Merge_Key('Zhang Wei', '138-0013-8000') = Merge_Key('zhangwei', '13800138000'),
      Merge_Key('Zhang Wei', '138-0013-8000') + ' vs ' + Merge_Key('zhangwei', '13800138000'));
    Check('key handles full width digits',
      Merge_Key('李雷', '１３９-００００-１１１１') = Merge_Key('李 雷', '13900001111'),
      Merge_Key('李雷', '１３９-００００-１１１１'));
    Check('key keeps different people apart',
      Merge_Key('Ada Lovelace', '13700002222') <> Merge_Key('Ken Thompson', '13700002222'),
      'name is part of the key');

    ok := Merge_Ensure_Schema(Dir_, err);
    Check('schema created', ok, err);
    n := Merge_Seed(Dir_, err);
    Check('seeded 12 rows', n = 12, Format('seeded=%d %s', [n, err]));

    ok := Merge_Load(Dir_, rows, err);
    Check('load reads 12 rows', ok and (Length(rows) = 12),
      Format('rows=%d %s', [Length(rows), err]));
    { Diagnostic: the exact key of every row, so a split group can be read off
      the log instead of guessed. Kept in the log on purpose - it is the audit
      trail for the rule. }
    for n := 0 to Length(rows) - 1 do
        lines.Add(Format('KEY %d [%s]', [rows[n].Id, rows[n].Key]));

    Merge_Group(rows, groups, dups);
    Check('found 5 customers', groups = 5, Format('groups=%d', [groups]));
    Check('found 7 duplicates', dups = 7, Format('dups=%d', [dups]));

    merged := Merge_Apply(Dir_, err);
    Check('merge wrote 7 links', merged = 7, Format('merged=%d %s', [merged, err]));
    active := Count_Active;
    Check('5 rows remain active', active = 5, Format('active=%d', [active]));

    total := Length(rows);
    Check('no row was deleted', total = 12, Format('rows=%d', [total]));

    { Second click: nothing left to merge, and nothing doubled. }
    merged := Merge_Apply(Dir_, err);
    Check('second merge is a no-op', merged = 0, Format('merged=%d %s', [merged, err]));
    active := Count_Active;
    Check('still 5 active after second merge', active = 5, Format('active=%d', [active]));

    ok := Merge_Load(Dir_, rows, err);
    Check('all 12 rows still on disk', ok and (Length(rows) = 12),
      Format('rows=%d', [Length(rows)]));

    if fails = 0 then
        lines.Add('RESULT=PASS')
    else
        lines.Add(Format('RESULT=FAIL (%d)', [fails]));
    lines.SaveToFile(IncludeTrailingPathDelimiter(Dir_) + CS_File_Prefix +
      '_selftest.log', TEncoding.UTF8);
  finally
    lines.Free;
  end;
  Result := fails;
end;

{ ---------------------------------------------------------------- presentation }

constructor TMergeForm.CreateNew(AOwner: TComponent; Dummy: Integer = 0);
begin
  { Streams the DFM only; the streamed OnCreate runs FormCreate once. }
  inherited CreateNew(AOwner, Dummy);
  if not InitInheritedComponent(Self, TForm) then
      raise Exception.Create('MergeMain.dfm could not be loaded');
end;

procedure TMergeForm.FormCreate(Sender: TObject);
begin
  FDir := IncludeTrailingPathDelimiter(ExtractFilePath(Application.ExeName)) + CS_Data_Folder;
  sgRows.Cells[0, 0] := '编号';
  sgRows.Cells[1, 0] := '姓名';
  sgRows.Cells[2, 0] := '电话';
  sgRows.Cells[3, 0] := '城市';
  sgRows.Cells[4, 0] := '归并结果';
  Refresh_View('等待操作', '点「① 载入示例客户」，再点「② 找出重复」。', 0);
  { 每个按钮点下去先上等待卡，避免老代码里的同步 SQL 让窗口看着像卡死。 }
  Busy_Wrap_Buttons(Self);
end;

procedure TMergeForm.FormResize(Sender: TObject);
const
  { Widths taken from the longest value each column has to show: an order
    number of three digits, a phone number of thirteen characters, a city name
    and the four character result word. Only the name column grows, because it
    is the only one whose content has no natural maximum. }
  COrder = 52;
  CPhone = 132;
  CCity = 96;
  CResult = 88;
var
  rest: Integer;
begin
  if FAdjusting or (sgRows = nil) or (sgRows.ColCount < 5) then
      exit;
  FAdjusting := True;
  try
    rest := sgRows.ClientWidth - COrder - CPhone - CCity - CResult - 4;
    if rest < 160 then
        rest := 160;
    sgRows.ColWidths[0] := COrder;
    sgRows.ColWidths[1] := rest;
    sgRows.ColWidths[2] := CPhone;
    sgRows.ColWidths[3] := CCity;
    sgRows.ColWidths[4] := CResult;
  finally
    FAdjusting := False;
  end;
end;

procedure TMergeForm.FormClose(Sender: TObject; var Action: TCloseAction);
begin
  Action := caFree;
  { The pump lives in the .dpr and tests this flag, so the window ends it here. }
  Application.Terminate;
end;

{ The number at the top answers "how many customers do I actually have"; the
  list under it answers "which ones did you fold, and into whom". }
{ The card is 360 pixels wide and TLabel cannot break a Chinese sentence, so the
  subtitle is written as short lines here instead of relying on WordWrap. Keeping
  the text authored is also what makes the card look the same on every machine. }
function TMergeForm.Lines_2(const A_, B_: string): string;
begin
  Result := A_ + sLineBreak + B_;
end;

procedure TMergeForm.Refresh_View(const Head_, Sub_: string; Level_: Integer);
var
  rows: TCustomers;
  err: string;
  i, groups, dups, active, total, r, j, same: Integer;
  key_shown: TStringList;
begin
  case Level_ of
    0: begin pnlCard.Color := $00E9F5E8; lblVerdict.Font.Color := C_GREEN; end;
    1: begin pnlCard.Color := $00FAF0E6; lblVerdict.Font.Color := C_AMBER; end;
  else
    begin pnlCard.Color := $00E8E8F7; lblVerdict.Font.Color := C_RED; end;
  end;
  lblVerdict.Caption := Head_;
  lblSub.Caption := Sub_;
  mmoGroups.Lines.Clear;

  if not Merge_Load(FDir, rows, err) then
    begin
      sgRows.RowCount := 2;
      pnlEmpty.Visible := True;
      { First run: the catalog is simply not there yet. Do not open with the raw
        engine sentence; say which button to press. }
      lblEmpty.Caption := '还没有数据：点上面「① 载入示例客户」';
      mmoGroups.Lines.Add('还没有数据（首次运行）');
      mmoGroups.Lines.Add('点上面「① 载入示例客户」。');
      mmoGroups.Lines.Add('');
      mmoGroups.Lines.Add('引擎原文：' + err);
      exit;
    end;

  active := 0;
  for i := 0 to Length(rows) - 1 do
    if rows[i].Merged = 0 then
        Inc(active);
  total := Length(rows);
  { The customer count is what the operator asked for, so it is computed for
    every screen, not only for the group list. Before a merge the two numbers
    differ (twelve rows, five customers), and that gap is the whole point of the
    demo. }
  groups := 0;
  dups := 0;
  if total > 0 then
      Merge_Group(rows, groups, dups);

  sgRows.RowCount := Max(2, total + 1);
  for i := 0 to total - 1 do
    begin
      r := i + 1;
      sgRows.Cells[0, r] := IntToStr(rows[i].Id);
      sgRows.Cells[1, r] := rows[i].Name_;
      sgRows.Cells[2, r] := rows[i].Phone;
      sgRows.Cells[3, r] := rows[i].City;
      if rows[i].Merged = 0 then
          sgRows.Cells[4, r] := '主记录'
      else
          sgRows.Cells[4, r] := '已并入 #' + IntToStr(rows[i].Merged);
    end;
  pnlEmpty.Visible := total = 0;
  if total = 0 then
      lblEmpty.Caption := '还没有客户，点「① 载入示例客户」';

  { One line per real customer: which row survives and how many raw rows belong
    to it. That is the audit view of the rule, without reading twelve rows. }
  mmoGroups.Lines.BeginUpdate;
  try
    if total > 0 then
      begin
        key_shown := TStringList.Create;
        try
          for i := 0 to Length(rows) - 1 do
            begin
              if (rows[i].Merged <> 0) or (rows[i].Key = '') then
                  Continue;
              if key_shown.IndexOf(rows[i].Key) >= 0 then
                  Continue;
              key_shown.Add(rows[i].Key);
              same := 0;
              for j := 0 to Length(rows) - 1 do
                if rows[j].Key = rows[i].Key then
                    Inc(same);
              { Two lines per group on purpose: the card is 360 pixels wide, and
                one long line would be clipped at the right edge. }
              mmoGroups.Lines.Add(Format('#%d %s', [rows[i].Id, rows[i].Name_]));
              mmoGroups.Lines.Add(Format('    %s · %d 条', [rows[i].Phone, same]));
            end;
        finally
          key_shown.Free;
        end;
      end;
  finally
    mmoGroups.Lines.EndUpdate;
  end;

  { Selection is not information here; clear it so no row looks special. }
  { Leave the cursor on the first data row instead of clearing it. With goRowSelect
    a grid whose current row is the fixed header paints that header a second time
    at the top of the data area, and row -1 breaks the same paint. }
  if sgRows.RowCount > 1 then
    begin
      sgRows.Col := 0;
      sgRows.Row := 1;
    end;
  sbStatus.SimpleText := Format('表内 %d 条记录 · 有效主记录 %d · 实际客户 %d · 数据在 %s',
    [total, active, groups, CS_Data_Folder]);
end;

procedure TMergeForm.On_Seed(Sender: TObject);
var
  n: Integer;
  err: string;
  rows: TCustomers;
begin
  if not Merge_Ensure_Schema(FDir, err) then
    begin
      Refresh_View('建表失败', err, 2);
      exit;
    end;
  if Merge_Load(FDir, rows, err) and (Length(rows) > 0) then
    begin
      Refresh_View('已经有数据了',
        Lines_2(Format('表里已有 %d 条记录。', [Length(rows)]),
          '想从头再看一遍：关掉窗口，删掉 _1263_Customer_Merge_Demo_data 文件夹，再打开。'), 1);
      exit;
    end;
  n := Merge_Seed(FDir, err);
  Refresh_View('12 条记录已就位',
    Lines_2('同一个客户被录了三次：', '大小写、空格、横线、全角数字都不一样'), 0);
  if err <> '' then
      mmoGroups.Lines.Add('灌数据出错：' + err);
end;

procedure TMergeForm.On_Find(Sender: TObject);
var
  rows: TCustomers;
  err: string;
  groups, dups: Integer;
begin
  if not Merge_Load(FDir, rows, err) then
    begin
      Refresh_View('读表失败', err, 2);
      exit;
    end;
  if Length(rows) = 0 then
    begin
      Refresh_View('表是空的', '先点「① 载入示例客户」。', 1);
      exit;
    end;
  Merge_Group(rows, groups, dups);
  Refresh_View(Format('%d 条记录 = %d 个客户', [Length(rows), groups]),
    Lines_2(Format('有 %d 条是重复记录。', [dups]),
      '点「③ 合并重复」把它们并到主记录上'),
    IfThen(dups > 0, 1, 0));
end;

procedure TMergeForm.On_Merge(Sender: TObject);
var
  merged: Integer;
  err: string;
  active, i, j, cnt: Integer;
  rows: TCustomers;
begin
  merged := Merge_Apply(FDir, err);
  if err <> '' then
    begin
      Refresh_View('合并失败', err, 2);
      exit;
    end;
  active := 0;
  if Merge_Load(FDir, rows, err) then
    for i := 0 to Length(rows) - 1 do
      if rows[i].Merged = 0 then
          Inc(active);
  if merged = 0 then
      Refresh_View('没有可合并的了',
        Lines_2(Format('现在就是 %d 个客户。', [active]),
          '再点也不会有变化'), 1)
  else
      begin
        Refresh_View(Format('已合并 %d 条', [merged]),
          Lines_2(Format('剩下 %d 个客户；被合并的行没有删除，', [active]),
            '只是指向了主记录'), 0);
        { The list from step 2 is stale once rows are merged: each group now
          reads "how many rows point at this master". Replace it. }
        if Length(rows) > 0 then
          begin
            mmoGroups.Lines.BeginUpdate;
            try
              mmoGroups.Lines.Clear;
              for i := 0 to Length(rows) - 1 do
                if rows[i].Merged = 0 then
                  begin
                    cnt := 0;
                    for j := 0 to Length(rows) - 1 do
                      if rows[j].Merged = rows[i].Id then
                          Inc(cnt);
                    mmoGroups.Lines.Add(Format('#%d %s', [rows[i].Id, rows[i].Name_]));
                    if cnt > 0 then
                        mmoGroups.Lines.Add(Format('    并入 %d 条', [cnt]))
                    else
                        mmoGroups.Lines.Add('    没有重复');
                  end;
            finally
              mmoGroups.Lines.EndUpdate;
            end;
          end;
      end;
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

  BitBlt from GetDC(Handle) copies what the window has painted and is the method
  that worked here from inside the process; PrintWindow asks the window to draw
  itself and can come back as a white rectangle before the window has been painted
  into the desktop surface. Client DC rather than window DC, so the picture has no
  caption and no resize border to trim. }
procedure TMergeForm.Shot_State(const Dir_, Name_: string);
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
function TMergeForm.Verify_Layout: string;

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

{ The sweep the -shots switch runs: seed, find, merge - the same order the window
  asks for. A broken handler shows up as a wrong picture instead of passing a test
  that never touched the UI. }
procedure TMergeForm.Capture_Tour(const Dir_: string);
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

  btnSeed.Click;
  Snap(1, 'seeded customers');
  btnFind.Click;
  Snap(2, 'duplicates found');
  btnMerge.Click;
  Snap(3, 'merged');
  { Second merge: nothing left to do, and the window has to say so instead of
    reporting zero work as a failure. }
  btnMerge.Click;
  Snap(4, 'merge repeated');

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

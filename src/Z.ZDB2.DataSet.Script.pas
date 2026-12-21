unit Z.ZDB2.DataSet.Script;
{ A script runner for maintenance work: one text file, many statements, one pass.

  Two kinds of statement share the file. Everything that starts with a statement
  keyword of the SQL layer (CREATE, DROP, INSERT, SELECT, UPDATE, DELETE) is handed
  to TZDB2SQLSession unchanged. Everything that starts with a maintenance keyword
  (BACKUP, RESTORE, COMPACT, EXPORT, IMPORT, MIGRATE, ECHO) is executed by the tool
  layer instead. The split is by first token, so a typo cannot silently become a
  no-op: an unknown first word is an error that names the line.

  Why the two kinds cannot run at the same time: the SQL session keeps one Lite
  engine per table open for its whole life, and Compact/Backup/Restore are file
  level operations that need no engine open at all - a compact against a folder that
  another engine still holds is a corrupt database waiting to happen. So the runner
  drops the SQL session before a maintenance statement and reopens it lazily after
  it. That is the only reason the runner owns both a session and a statement list.

  Lexing is Z.Parsing's TTextParsing in tsC style, the same call the SQL unit makes,
  which means the string rule is the C rule everywhere in the script: a backslash
  escapes the next character. That has one practical consequence worth stating up
  front instead of discovering at 2am: a Windows path written with single
  backslashes loses them, so paths are written with forward slashes, or with doubled
  backslashes. Both forms are asserted in the test.

  Statement separation is not lexing: a ';' ends a statement only when it is outside
  a literal, a -- line comment and a /* */ block comment. Block comments do not
  nest, because nothing in this codebase nests them and pretending to would accept
  a file that another tool reads differently.

  Deliberately absent: transactions. BEGIN/COMMIT/ROLLBACK would need the SQL
  statements to run through TZDB2Trans, and TZDB2Trans opens its own table handles -
  the same double-engine problem as above, one layer down. A script that needs
  atomicity calls the API, whose contract is already asserted in 08_tx. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.ListEngine, Z.Parsing,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Row, Z.ZDB2.DataSet.Table,
  Z.ZDB2.DataSet.SQL, Z.ZDB2.DataSet.Compact, Z.ZDB2.DataSet.Tools;

type
  { What one statement was and what it did. Line is the 1-based line in the script
    where the statement starts, which is the only coordinate a person reading a
    failed nightly log actually has. }
  TZDB2ScriptKind = (skSQL, skBackup, skRestore, skCompact, skExport, skImport,
    skMigrate, skEcho, skVerify, skRepair, skCheckpoint);

  TZDB2ScriptStep = record
    Line: Integer;
    Kind: TZDB2ScriptKind;
    Command: string;
    Text_: string;
    Ok: Boolean;
    Affected: Integer;
    Message: string;
  end;
  TZDB2ScriptSteps = array of TZDB2ScriptStep;

  TZDB2Script = class(TCore_Object_Intermediate)
  private
    FDir: U_String;
    FSteps: TZDB2ScriptSteps;
    FErr: string;
    FStop_On_Error: Boolean;
    FSQL: TZDB2SQLSession;
    FLast_Rows: Integer;
    FLast_Query: Boolean;
    function Ensure_SQL: Boolean;
    procedure Drop_SQL;
    function Run_SQL(const Part: string; out Affected: Integer;
      out Msg: string): Boolean;
    function Run_Maintenance_Core(const Part: string; out Kind: TZDB2ScriptKind;
      out Affected: Integer; out Msg: string): Boolean;
    function Run_Maintenance(const Part: string; out Kind: TZDB2ScriptKind;
      out Affected: Integer; out Msg: string): Boolean;
  public
    constructor Create(const Dir_: U_String);
    destructor Destroy; override;
    { Runs every statement in Text_. Returns False when any statement failed and
      FErr names the line and the reason; Step entries up to that point are kept, so
      a caller can see how far a nightly job got before it stopped. }
    function Run(const Text_: string): Boolean;
    function Run_File(const File_Name: U_String): Boolean;
    { One statement, run exactly as Run would run it, but reported on its own.
      The procedural layer above (Z.ZDB2.DataSet.Script.Lang) calls this once
      per statement and owns the control flow itself. }
    function Execute_Statement(const Text_: string; out Kind: TZDB2ScriptKind;
      out Affected: Integer; out Msg: string): Boolean;
    { A SELECT executed inside the script's own session, results handed back.
      The rows are a snapshot: the caller may modify the table it is walking. }
    function Query(const SQL_: string; out Cols: TZDB2SQLNames;
      out Rows: TZDB2SQLRows; out Msg: string): Boolean;
    { Rows produced by the last SQL statement, which is 0 for everything but a
      SELECT. Kept so a caller can report "N rows" without re-running. }
    property Last_Rows: Integer read FLast_Rows;
    { True when the last SQL statement was a SELECT, whatever its row count. }
    property Last_Query: Boolean read FLast_Query;
    property Dir: U_String read FDir;
    property Steps: TZDB2ScriptSteps read FSteps;
    property Error_Text: string read FErr;
    { True by default: a maintenance script that keeps going after a failed backup
      is not a maintenance script, it is a series of unrelated accidents. }
    property Stop_On_Error: Boolean read FStop_On_Error write FStop_On_Error;
  end;

{ One-shot forms. Dir_ is where relative paths in the script resolve. }
function ZDB2Run_Script(const Dir_: U_String; const Text_: string;
  out Steps: TZDB2ScriptSteps; out Err: string): Boolean;
function ZDB2Run_Script_File(const Dir_: U_String; const File_Name: U_String;
  out Steps: TZDB2ScriptSteps; out Err: string): Boolean;

implementation

type
  TZDB2ScriptPart = record
    Text_: string;
    Line: Integer;
  end;
  TZDB2ScriptParts = array of TZDB2ScriptPart;

  TZDB2ScriptTokenKind = (skWord, skNumber, skString, skSymbol, skEnd);
  TZDB2ScriptToken = record
    Kind: TZDB2ScriptTokenKind;
    Text_: string;
  end;
  TZDB2ScriptTokens = array of TZDB2ScriptToken;

{ ------------------------------------------------------------------ helpers }

function To_U(const S: string): U_String;
begin
  Result := U_String(S);
end;

function Is_Blank_Char(C: Char): Boolean;
begin
  Result := C in [#0 .. ' '];
end;

function Is_Absolute_Path(const P: string): Boolean;
begin
  Result := False;
  if P = '' then
      exit;
  if P[1] in ['/', '\'] then
      exit(True);
  { "X:" and "X:/..." and a UNC "\\server" (already covered above). }
  Result := (Length(P) >= 2) and (P[2] = ':') and (P[1] in ['a' .. 'z', 'A' .. 'Z']);
end;

{ A script is written once and may be run anywhere, so both separators are
  accepted on every platform: '\' means a separator even on Unix (where it is a
  legal file name character, so the script author has to be taken at their word)
  and '/' means one on Windows. Everything is folded to the native separator
  before it reaches the file system. }
function Normalize_Separators(const P: string): string;
var
  i: Integer;
begin
  Result := P;
  for i := 1 to Length(Result) do
    if (Result[i] = '/') or (Result[i] = '\') then
        Result[i] := PathDelim;
end;

{ Relative paths resolve against the script's folder, so the same script can be
  copied to another machine with the database and still work. Absolute paths are
  taken as written, because a backup destination outside the folder is a normal
  thing to want. }
function Resolve_Path(const Base, P: string): string;
begin
  if Is_Absolute_Path(P) then
      Result := Normalize_Separators(P)
  else
      Result := umlCombineFileName(Base, Normalize_Separators(P)).Text;
end;

function Load_UTF8_Text(const File_Name: string; out Text_: string;
  out Err: string): Boolean;
var
  fs: TFileStream;
  buf: TBytes;
  n: Int64;
begin
  Result := False;
  Text_ := '';
  Err := '';
  if not FileExists(File_Name) then
    begin
      Err := 'there is no script file at "' + File_Name + '"';
      exit;
    end;
  fs := TFileStream.Create(File_Name, fmOpenRead or fmShareDenyWrite);
  try
    n := fs.Size;
    if n > 64 * 1024 * 1024 then
      begin
        Err := 'the script file is larger than 64 MB';
        exit;
      end;
    SetLength(buf, n);
    if n > 0 then
        fs.ReadBuffer(buf[0], n);
  finally
    DisposeObject(fs);
  end;
  { A script saved by an editor on Windows usually starts with a BOM. It is not
    part of the first statement and would make the first word unreadable. }
  if (Length(buf) >= 3) and (buf[0] = $EF) and (buf[1] = $BB) and (buf[2] = $BF) then
      begin
        Delete(buf, 0, 3);
      end;
  Text_ := ZDB2UTF8ToString(buf);
  Result := True;
end;

{ ------------------------------------------------------------- statement split }

procedure Add_Part(var Parts: TZDB2ScriptParts; var Count: Integer;
  const Src: string; A_Start, A_Stop, A_Line: Integer);
var
  body: string;
  p, ln: Integer;
begin
  if A_Stop < A_Start then
      exit;
  { The cut happens at the ';', so everything between two statements - blank lines
    and whole comment blocks - would otherwise be reported as part of the next one,
    and the line number would point at the comment instead of the statement. Skipping
    whitespace and leading comments here is what makes "line 40" mean line 40 in the
    file a person has in front of them. }
  p := A_Start;
  ln := A_Line;
  while True do
    begin
      while (p <= A_Stop) and Is_Blank_Char(Src[p]) do
        begin
          if Src[p] = #10 then
              Inc(ln);
          Inc(p);
        end;
      if (p < A_Stop) and (Src[p] = '-') and (Src[p + 1] = '-') then
        begin
          while (p <= A_Stop) and (not (Src[p] in [#10, #13])) do
              Inc(p);
          continue;
        end;
      if (p < A_Stop) and (Src[p] = '/') and (Src[p + 1] = '*') then
        begin
          Inc(p, 2);
          while p <= A_Stop do
            begin
              if Src[p] = #10 then
                  Inc(ln);
              if (Src[p] = '*') and (p < A_Stop) and (Src[p + 1] = '/') then
                begin
                  Inc(p, 2);
                  break;
                end;
              Inc(p);
            end;
          continue;
        end;
      break;
    end;
  if p > A_Stop then
      exit;
  body := Trim(Copy(Src, p, A_Stop - p + 1));
  if body = '' then
      exit;
  SetLength(Parts, Count + 1);
  Parts[Count].Text_ := body;
  Parts[Count].Line := ln;
  Inc(Count);
end;

{ Splits on ';' outside literals and comments. Line numbers are counted here
  because this pass is the only one that sees the raw bytes: after a split the
  statement text no longer knows where it came from. }
function Split_Statements(const S: string; out Parts: TZDB2ScriptParts;
  out Err: string): Boolean;
var
  i, n, start, start_line, line, len: Integer;
  c: Char;
begin
  Result := False;
  Err := '';
  SetLength(Parts, 0);
  n := 0;
  len := Length(S);
  i := 1;
  start := 1;
  start_line := 1;
  line := 1;
  while i <= len do
    begin
      c := S[i];
      if c = '''' then
        begin
          Inc(i);
          while i <= len do
            begin
              if S[i] = #10 then
                  Inc(line);
              if S[i] = '\' then
                begin
                  Inc(i);
                  if (i <= len) and (S[i] = #10) then
                      Inc(line);
                  Inc(i);
                  continue;
                end;
              if S[i] = '''' then
                begin
                  Inc(i);
                  break;
                end;
              Inc(i);
            end;
          continue;
        end;
      if (c = '-') and (i < len) and (S[i + 1] = '-') then
        begin
          while (i <= len) and (not (S[i] in [#10, #13])) do
              Inc(i);
          continue;
        end;
      if (c = '/') and (i < len) and (S[i + 1] = '*') then
        begin
          Inc(i, 2);
          while i <= len do
            begin
              if S[i] = #10 then
                  Inc(line);
              if (S[i] = '*') and (i < len) and (S[i + 1] = '/') then
                begin
                  Inc(i, 2);
                  break;
                end;
              Inc(i);
            end;
          continue;
        end;
      if c = ';' then
        begin
          Add_Part(Parts, n, S, start, i - 1, start_line);
          Inc(i);
          start := i;
          start_line := line;
          continue;
        end;
      if c = #10 then
          Inc(line);
      Inc(i);
    end;
  Add_Part(Parts, n, S, start, len, start_line);
  Result := True;
end;

{ ------------------------------------------------------------------ directive lexing }

function Is_Noise_Run(const S: string): Boolean;
var
  i: Integer;
begin
  Result := True;
  for i := 1 to Length(S) do
    if Ord(S[i]) > 32 then
        exit(False);
end;

{ Same rule as the SQL unit: the literal's meaning is whatever the lexer says it is,
  so the escape handling is the lexer's own Translate_C_Decl_To_Text rather than a
  second copy of it. }
function Unquote_Directive(const Raw: string): string;
var
  decl, body: TP_String;
  b: TBytes;
begin
  Result := '';
  if Raw = '' then
      exit;
  decl.UTF8 := BytesOf(Raw);
  body := TTextParsing.Translate_C_Decl_To_Text(decl);
  b := body.UTF8;
  Result := ZDB2UTF8ToString(b);
end;

{ Directive tokens come from the same lexer the SQL unit uses, with the same
  special symbols, so a '--' inside a directive line behaves exactly like a '--'
  inside a statement. Literals keep the lexer's quoting rule and are stored without
  their quotes. }

{ The same door the SQL unit takes, for the same reason: on FPC the token's
  TP_String is UTF-16 and .Text writes it through the system ANSI code page, so a
  Chinese literal would arrive as GBK bytes to be decoded as UTF-8 and become
  replacement characters. .UTF8 keeps the bytes the lexer saw. }
function Token_Text(const S: TP_String): string;
{$IFDEF FPC}
var
  b: TBytes;
begin
  Result := '';
  b := S.UTF8;
  if Length(b) = 0 then
      exit;
  SetLength(Result, Length(b));
  Move(b[0], Result[1], Length(b));
  { Untagged on purpose, for the reason written out in the SQL unit's Token_Text:
    a CP_UTF8 tag makes this text compare unequal to an equally encoded literal and
    makes concatenation convert it to the system code page. }
end;
{$ELSE}
begin
  Result := S.Text;
end;
{$ENDIF}
function Tokenize_Directive(const S: string; out Toks: TZDB2ScriptTokens;
  out Err: string): Boolean;
var
  src: TP_String;
  p: TTextParsing;
  sym: TListPascalString;
  i, n, cut: Integer;
  t: PTokenData;
  txt: string;
begin
  Result := False;
  Err := '';
  SetLength(Toks, 0);
  n := 0;
  cut := 0;
  sym := TListPascalString.Create;
  p := nil;
  try
    sym.Add('>=');
    sym.Add('<=');
    sym.Add('<>');
    sym.Add('!=');
    sym.Add('||');
    sym.Add('--');
    { The lexer wants a TP_String. FPC compiled TUPascalString with no conversion
      operators at all, so the only door in is the UTF-8 byte setter - the same door
      the SQL unit uses, which also keeps the statement's bytes exactly as they
      arrived from the file instead of round tripping a codepage. }
    src.UTF8 := BytesOf(S);
    p := TTextParsing.Create(src, tsC, sym);
    for i := 0 to p.TokenCount - 1 do
      begin
        t := p.Tokens[i];
        if t = nil then
            continue;
        if (cut > 0) and (t^.bPos < cut) then
            continue;
        cut := 0;
        case t^.tokenType of
          ttComment:
              continue;
          ttTextDecl:
            begin
              SetLength(Toks, n + 1);
              Toks[n].Kind := skString;
              Toks[n].Text_ := Unquote_Directive(Token_Text(t^.Text));
              Inc(n);
            end;
          ttNumber:
            begin
              SetLength(Toks, n + 1);
              Toks[n].Kind := skNumber;
              Toks[n].Text_ := Token_Text(t^.Text);
              Inc(n);
            end;
          ttAscii:
            begin
              txt := Token_Text(t^.Text);
              SetLength(Toks, n + 1);
              Toks[n].Kind := skWord;
              Toks[n].Text_ := txt;
              Inc(n);
            end;
          ttSymbol, ttSpecialSymbol:
            begin
              txt := Token_Text(t^.Text);
              if txt = '--' then
                begin
                  cut := t^.bPos;
                  while (cut <= Length(S)) and (not (S[cut] in [#10, #13])) do
                      Inc(cut);
                  continue;
                end;
              SetLength(Toks, n + 1);
              Toks[n].Kind := skSymbol;
              Toks[n].Text_ := txt;
              Inc(n);
            end;
          ttUnknow:
            begin
              txt := Token_Text(t^.Text);
              if not Is_Noise_Run(txt) then
                begin
                  Err := 'cannot read "' + txt + '" at ' + IntToStr(t^.bPos);
                  exit;
                end;
            end;
        else
          Err := 'unexpected token "' + Token_Text(t^.Text) + '" at ' + IntToStr(t^.bPos);
          exit;
        end;
      end;
    SetLength(Toks, n + 1);
    Toks[n].Kind := skEnd;
    Toks[n].Text_ := '';
    Result := True;
  finally
    if p <> nil then
        DisposeObject(p);
    DisposeObject(sym);
  end;
end;

{ --------------------------------------------------------------- runner }

constructor TZDB2Script.Create(const Dir_: U_String);
begin
  inherited Create;
  FDir := Dir_;
  FStop_On_Error := True;
  SetLength(FSteps, 0);
  FErr := '';
  FSQL := nil;
end;

destructor TZDB2Script.Destroy;
begin
  Drop_SQL;
  inherited Destroy;
end;

function TZDB2Script.Ensure_SQL: Boolean;
begin
  Result := False;
  if FSQL <> nil then
      exit(True);
  FSQL := TZDB2SQLSession.Create(FDir);
  if not FSQL.Open(FErr) then
    begin
      DisposeObject(FSQL);
      FSQL := nil;
      exit;
    end;
  Result := True;
end;

procedure TZDB2Script.Drop_SQL;
begin
  if FSQL <> nil then
    begin
      DisposeObject(FSQL);
      FSQL := nil;
    end;
end;

function TZDB2Script.Run_SQL(const Part: string; out Affected: Integer;
  out Msg: string): Boolean;
var
  Res: TZDB2SQLResult;
begin
  Affected := 0;
  Msg := '';
  if not Ensure_SQL then
      exit(False);
  Result := FSQL.Execute(Part, Res);
  Affected := Res.Affected;
  Msg := Res.Message;
  FLast_Rows := Length(Res.Rows);
  { A SELECT reports its projection even when it matched nothing, so a caller
    can tell 'no query ran' from 'a query found no rows'. }
  FLast_Query := Length(Res.Columns) > 0;
end;

function TZDB2Script.Execute_Statement(const Text_: string;
  out Kind: TZDB2ScriptKind; out Affected: Integer; out Msg: string): Boolean;
var
  p: Integer;
begin
  Result := Run(Text_);
  Kind := skSQL;
  Affected := 0;
  if Length(FSteps) > 0 then
    begin
      Kind := FSteps[0].Kind;
      Affected := FSteps[0].Affected;
      Msg := FSteps[0].Message;
    end
  else
      Msg := FErr;
  { Run prefixes its error with the line of the statement inside the text it was
    given. A caller that already knows the line (the procedural layer) does not
    want a second, unrelated one in front of it. }
  if (not Result) and (Copy(Msg, 1, 5) = 'line ') then
    begin
      p := Pos(': ', Msg);
      if p > 5 then
          Msg := Copy(Msg, p + 2, Length(Msg));
    end;
end;

function TZDB2Script.Query(const SQL_: string; out Cols: TZDB2SQLNames;
  out Rows: TZDB2SQLRows; out Msg: string): Boolean;
var
  Res: TZDB2SQLResult;
begin
  SetLength(Cols, 0);
  SetLength(Rows, 0);
  Msg := '';
  FLast_Rows := 0;
  if not Ensure_SQL then
    begin
      Msg := FErr;
      exit(False);
    end;
  Result := FSQL.Execute(SQL_, Res);
  if not Result then
    begin
      Msg := Res.Message;
      exit;
    end;
  Cols := Res.Columns;
  Rows := Res.Rows;
  FLast_Rows := Length(Rows);
end;

{ Maintenance statements. Every one of them needs the folder to itself, which is
  why the caller has already dropped the SQL session before this runs. }
function TZDB2Script.Run_Maintenance_Core(const Part: string;
  out Kind: TZDB2ScriptKind; out Affected: Integer; out Msg: string): Boolean;
var
  Toks: TZDB2ScriptTokens;
  t, n: Integer;
  w, a1, a2, a3, a4: string;
  rows, files, bytes, tables: Integer;
  buf8: Int64;
  map: TZDB2Compact_Map;
  info: TZDB2TableInfo;
  cat: TZDB2Catalog;
  k: TZDB2ScriptKind;
  lex_err: string;
  v_rows, v_unc, v_bad, v_tables, removed, keep_n: Integer;
  first_bad: string;

  function Word_At(Idx: Integer): string;
  begin
    if (Idx >= 0) and (Idx < Length(Toks)) then
        Result := Toks[Idx].Text_
    else
        Result := '';
  end;

  function Kind_At(Idx: Integer): TZDB2ScriptTokenKind;
  begin
    if (Idx >= 0) and (Idx < Length(Toks)) then
        Result := Toks[Idx].Kind
    else
        Result := skEnd;
  end;

  function Need_String(Idx: Integer; const What: string; out V: string): Boolean;
  begin
    Result := False;
    V := '';
    if Kind_At(Idx) <> skString then
      begin
        FErr := 'after "' + Word_At(Idx - 1) + '" the script needs a quoted ' + What;
        exit;
      end;
    V := Word_At(Idx);
    Result := True;
  end;

  function Need_Word(Idx: Integer; const What: string; out V: string): Boolean;
  begin
    Result := False;
    V := '';
    if Kind_At(Idx) <> skWord then
      begin
        FErr := 'the script needs a ' + What + ' here';
        exit;
      end;
    V := Word_At(Idx);
    Result := True;
  end;

  function Want_Word(Idx: Integer; const W: string): Boolean;
  begin
    Result := (Kind_At(Idx) = skWord) and SameText(Word_At(Idx), W);
  end;

begin
  Result := False;
  Kind := skSQL;
  Affected := 0;
  Msg := '';
  lex_err := '';
  if not Tokenize_Directive(Part, Toks, lex_err) then
    begin
      FErr := lex_err;
      exit;
    end;
  t := 0;
  w := UpperCase(Word_At(t));
  if w = 'BACKUP' then
      k := skBackup
  else if w = 'RESTORE' then
      k := skRestore
  else if w = 'COMPACT' then
      k := skCompact
  else if w = 'EXPORT' then
      k := skExport
  else if w = 'IMPORT' then
      k := skImport
  else if w = 'MIGRATE' then
      k := skMigrate
  else if w = 'VERIFY' then
      k := skVerify
  else if w = 'REPAIR' then
      k := skRepair
  else if w = 'CHECKPOINT' then
      k := skCheckpoint
  else if w = 'ECHO' then
      k := skEcho
  else
    begin
      FErr := 'unknown command "' + Word_At(t) + '"';
      exit;
    end;
  Kind := k;

  if k = skEcho then
    begin
      if not Need_String(1, 'text', a1) then
          exit;
      Msg := a1;
      Result := True;
      exit;
    end;

  if k = skBackup then
    begin
      { BACKUP TO '<file>' [RETAIN n] }
      if not Want_Word(1, 'TO') then
        begin
          FErr := 'BACKUP needs TO followed by a quoted archive name';
          exit;
        end;
      if not Need_String(2, 'archive name', a1) then
          exit;
      keep_n := 0;
      if Kind_At(3) <> skEnd then
        begin
          if not Want_Word(3, 'RETAIN') then
            begin
              FErr := 'BACKUP takes an optional RETAIN followed by a count';
              exit;
            end;
          if Kind_At(4) <> skNumber then
            begin
              FErr := 'after RETAIN the script needs the number of archives to keep';
              exit;
            end;
          keep_n := StrToIntDef(Word_At(4), 0);
          if (keep_n < 1) or (Kind_At(5) <> skEnd) then
            begin
              FErr := 'RETAIN takes one number and nothing after it';
              exit;
            end;
        end;
      a1 := Resolve_Path(FDir.Text, a1);
      Result := ZDB2Backup_Catalog(FDir, To_U(a1), files, buf8, FErr);
      Affected := files;
      if not Result then
          exit;
      Msg := Format('backed up %d files, %s bytes', [files, IntToStr(buf8)]);
      if keep_n > 0 then
        begin
          { Retention runs only after a backup that succeeded: pruning a set the
            new member never joined would delete the last good copy. }
          if not ZDB2Prune_Backups(To_U(a1), keep_n, removed, FErr) then
            begin
              Result := False;
              exit;
            end;
          Inc(Affected, 0);
          Msg := Format('backed up %d files, %s bytes, removed %d old archives',
            [files, IntToStr(buf8), removed]);
        end;
      exit;
    end;

  if k = skRestore then
    begin
      { RESTORE FROM '<archive>' TO '<folder>' }
      if not Want_Word(1, 'FROM') then
        begin
          FErr := 'RESTORE needs FROM followed by a quoted archive name';
          exit;
        end;
      if not Need_String(2, 'archive name', a1) then
          exit;
      if not Want_Word(3, 'TO') then
        begin
          FErr := 'RESTORE needs TO followed by a quoted folder';
          exit;
        end;
      if not Need_String(4, 'folder', a2) then
          exit;
      a1 := Resolve_Path(FDir.Text, a1);
      a2 := Resolve_Path(FDir.Text, a2);
      Result := ZDB2Restore_Catalog(To_U(a1), To_U(a2), files, FErr);
      Affected := files;
      if Result then
          Msg := Format('restored %d files into "%s"', [files, a2]);
      exit;
    end;

  if k = skCompact then
    begin
      { COMPACT | COMPACT TABLE <name> }
      if Kind_At(1) = skEnd then
        begin
          Result := ZDB2Compact_Catalog(FDir, tables, FErr);
          Affected := tables;
          if Result then
              Msg := Format('compacted %d tables', [tables]);
          exit;
        end;
      if not Want_Word(1, 'TABLE') then
        begin
          FErr := 'COMPACT takes either nothing or TABLE followed by a name';
          exit;
        end;
      if not Need_Word(2, 'table name', a1) then
          exit;
      cat := TZDB2Catalog.Create(FDir);
      try
        if not cat.Open(FErr) then
          begin
            FErr := 'cannot open the catalog: ' + FErr;
            exit;
          end;
        if not cat.Find(RawByteString(a1), info, FErr) then
          begin
            FErr := 'there is no table named "' + a1 + '"';
            exit;
          end;
        Result := ZDB2Compact_Table(FDir, info, map, FErr);
        Affected := Length(map);
        if Result then
          begin
            tables := Length(map);
            Msg := Format('compacted "%s", %d rows renumbered', [a1, tables]);
          end;
      finally
        DisposeObject(cat);
      end;
      exit;
    end;

  if (k = skExport) or (k = skImport) then
    begin
      { EXPORT CSV|JSON <name> TO '<file>'
        IMPORT CSV|JSON <name> FROM '<file>' }
      if not Need_Word(1, 'CSV or JSON', a1) then
          exit;
      a1 := UpperCase(a1);
      if (a1 <> 'CSV') and (a1 <> 'JSON') then
        begin
          FErr := 'the format must be CSV or JSON, not "' + a1 + '"';
          exit;
        end;
      if not Need_Word(2, 'table name', a2) then
          exit;
      if k = skExport then
        begin
          if not Want_Word(3, 'TO') then
            begin
              FErr := 'EXPORT needs TO followed by a quoted file name';
              exit;
            end;
          if not Need_String(4, 'file name', a3) then
              exit;
          a3 := Resolve_Path(FDir.Text, a3);
          if a1 = 'CSV' then
              Result := ZDB2Export_CSV(FDir, RawByteString(a2), To_U(a3), rows, FErr)
          else
              Result := ZDB2Export_JSON(FDir, RawByteString(a2), To_U(a3), rows, FErr);
          Affected := rows;
          if Result then
              Msg := Format('exported %d rows to "%s"', [rows, a3]);
        end
      else
        begin
          if not Want_Word(3, 'FROM') then
            begin
              FErr := 'IMPORT needs FROM followed by a quoted file name';
              exit;
            end;
          if not Need_String(4, 'file name', a3) then
              exit;
          a3 := Resolve_Path(FDir.Text, a3);
          if a1 = 'CSV' then
              Result := ZDB2Import_CSV(FDir, RawByteString(a2), To_U(a3), rows, FErr)
          else
              Result := ZDB2Import_JSON(FDir, RawByteString(a2), To_U(a3), rows, FErr);
          Affected := rows;
          if Result then
              Msg := Format('imported %d rows from "%s"', [rows, a3]);
        end;
      exit;
    end;

  if (k = skVerify) or (k = skRepair) then
    begin
      { VERIFY [TABLE <name>] | REPAIR [TABLE <name>] }
      a1 := '';
      if Kind_At(1) <> skEnd then
        begin
          if not Want_Word(1, 'TABLE') then
            begin
              FErr := 'the command takes either nothing or TABLE followed by a name';
              exit;
            end;
          if not Need_Word(2, 'table name', a1) then
              exit;
          if Kind_At(3) <> skEnd then
            begin
              FErr := 'nothing may follow the table name';
              exit;
            end;
        end;
      if a1 = '' then
        begin
          Result := ZDB2Verify_Catalog(FDir, v_tables, v_rows, v_unc, v_bad, FErr);
          if not Result then
              exit;
          Msg := Format('verified %d tables, %d rows, %d uncommitted, %d bad',
            [v_tables, v_rows, v_unc, v_bad]);
          Affected := v_rows;
        end
      else
        begin
          cat := TZDB2Catalog.Create(FDir);
          try
            if not cat.Open(FErr, True) then
              begin
                FErr := 'cannot open the catalog: ' + FErr;
                exit;
              end;
            if not cat.Find(RawByteString(a1), info, FErr) then
              begin
                FErr := 'there is no table named "' + a1 + '"';
                exit;
              end;
            Result := ZDB2Verify_Table(FDir, info, v_rows, v_unc, v_bad, removed,
              first_bad, FErr);
            if not Result then
                exit;
            if v_bad > 0 then
                Msg := Format('"%s": %d rows, %d uncommitted, %d bad, first %s',
                  [a1, v_rows, v_unc, v_bad, first_bad])
            else
                Msg := Format('"%s": %d rows, %d uncommitted, %d bad',
                  [a1, v_rows, v_unc, v_bad]);
            Affected := v_rows;
          finally
            DisposeObject(cat);
          end;
        end;
      { A verify is allowed to report damage; a repair is not allowed to ignore it.
        Uncommitted rows are inserts that never happened and a rewrite removes
        them; a bad row is data this layer could not decode, and compacting it away
        would turn "cannot read" into "was never there". }
      if not Result then
          exit;
      if v_bad > 0 then
        begin
          if k = skRepair then
            begin
              FErr := 'repair refused: ' + IntToStr(v_bad) +
                ' rows cannot be decoded, run VERIFY and restore from a backup';
              Result := False;
            end;
          exit;
        end;
      if k = skVerify then
          exit;
      if v_unc = 0 then
        begin
          Msg := Msg + ', nothing to repair';
          exit;
        end;
      if a1 = '' then
          Result := ZDB2Compact_Catalog(FDir, tables, FErr)
      else
        begin
          Result := ZDB2Compact_Table(FDir, info, map, FErr);
          tables := 1;
        end;
      if Result then
          Msg := Format('repaired %d tables, reclaimed %d uncommitted rows',
            [tables, v_unc]);
      exit;
    end;

  if k = skCheckpoint then
    begin
      { CHECKPOINT }
      if Kind_At(1) <> skEnd then
        begin
          FErr := 'CHECKPOINT takes no arguments';
          exit;
        end;
      Result := ZDB2Flush_Catalog(FDir, tables, FErr);
      Affected := tables;
      if Result then
          Msg := Format('flushed %d tables', [tables]);
      exit;
    end;

  if k = skMigrate then
    begin
      { MIGRATE <name> TO '<folder>' [AS <new name>] }
      if not Need_Word(1, 'table name', a1) then
          exit;
      if not Want_Word(2, 'TO') then
        begin
          FErr := 'MIGRATE needs TO followed by a quoted folder';
          exit;
        end;
      if not Need_String(3, 'folder', a2) then
          exit;
      a4 := a1;
      if Kind_At(4) <> skEnd then
        begin
          if not Want_Word(4, 'AS') then
            begin
              FErr := 'MIGRATE takes an optional AS followed by the new table name';
              exit;
            end;
          if not Need_Word(5, 'new table name', a4) then
              exit;
        end;
      a2 := Resolve_Path(FDir.Text, a2);
      Result := ZDB2Migrate_Table(FDir, To_U(a2), RawByteString(a1),
        RawByteString(a4), rows, FErr);
      Affected := rows;
      if Result then
          Msg := Format('migrated %d rows of "%s" into "%s" as "%s"',
          [rows, a1, a2, a4]);
      exit;
    end;
end;

{ The core writes its refusal into FErr at the point where it knows what went
  wrong, which is everywhere. A step still has to carry those same words, or a log
  line reads "FAILED" with no reason next to it. }
function TZDB2Script.Run_Maintenance(const Part: string;
  out Kind: TZDB2ScriptKind; out Affected: Integer; out Msg: string): Boolean;
begin
  Result := Run_Maintenance_Core(Part, Kind, Affected, Msg);
  if not Result then
      Msg := FErr;
end;

function TZDB2Script.Run(const Text_: string): Boolean;
var
  Parts: TZDB2ScriptParts;
  i, affected: Integer;
  step: TZDB2ScriptStep;
  split_err, msg, w: string;
  toks: TZDB2ScriptTokens;
  k: TZDB2ScriptKind;
  failed: Boolean;
begin
  Result := False;
  SetLength(FSteps, 0);
  FErr := '';
  if not Split_Statements(Text_, Parts, split_err) then
    begin
      FErr := split_err;
      exit;
    end;
  SetLength(FSteps, Length(Parts));
  failed := False;
  for i := 0 to Length(Parts) - 1 do
    begin
      step.Line := Parts[i].Line;
      step.Text_ := Parts[i].Text_;
      step.Kind := skSQL;
      step.Command := '';
      step.Ok := False;
      step.Affected := 0;
      step.Message := '';

      { A statement may hit something the engine reports as an exception rather than
        as a result - a bad target path, a full disk, a file held by another process.
        Those belong to the statement that caused them: letting one escape would
        leave the caller with no step list and no error text, which is exactly the
        case a maintenance script is written to survive. }
      try
        if not Tokenize_Directive(Parts[i].Text_, toks, msg) then
          begin
            step.Command := '?';
            step.Message := msg;
            FErr := Format('line %d: %s', [step.Line, msg]);
          end
        else
          begin
            w := UpperCase(toks[0].Text_);
            step.Command := w;
            if (w = 'CREATE') or (w = 'DROP') or (w = 'ALTER') or (w = 'INSERT') or
              (w = 'SELECT') or (w = 'UPDATE') or (w = 'DELETE') or
              (w = 'TRUNCATE') or (w = 'SHOW') then
              begin
                step.Kind := skSQL;
                step.Ok := Run_SQL(Parts[i].Text_, affected, msg);
                step.Affected := affected;
                step.Message := msg;
              end
            else
              begin
                { Anything that is not a statement keyword belongs to the maintenance
                  layer, which either runs it or says it does not know the word. The
                  SQL session goes away first: no maintenance action may run while
                  another engine still holds the folder's files. }
                Drop_SQL;
                step.Ok := Run_Maintenance(Parts[i].Text_, k, affected, msg);
                step.Kind := k;
                step.Affected := affected;
                step.Message := msg;
              end;
            if (not step.Ok) and (FErr = '') then
                FErr := Format('line %d: %s', [step.Line, step.Message]);
          end;
      except
        on E: Exception do
          begin
            { The session may be half open at this point; close it before the next
              statement, and keep the class name so the cause stays recognisable. }
            try
                Drop_SQL;
            except
            end;
            step.Ok := False;
            step.Message := E.ClassName + ': ' + E.Message;
            if FErr = '' then
                FErr := Format('line %d: %s', [step.Line, step.Message]);
          end;
      end;

      FSteps[i] := step;
      if not step.Ok then
        begin
          failed := True;
          if FStop_On_Error then
            begin
              SetLength(FSteps, i + 1);
              break;
            end;
        end;
    end;
  Drop_SQL;
  Result := (not failed) and (FErr = '');
end;

function TZDB2Script.Run_File(const File_Name: U_String): Boolean;
var
  buf: string;
begin
  Result := False;
  SetLength(FSteps, 0);
  FErr := '';
  if not Load_UTF8_Text(File_Name.Text, buf, FErr) then
      exit;
  Result := Run(buf);
end;

function ZDB2Run_Script(const Dir_: U_String; const Text_: string;
  out Steps: TZDB2ScriptSteps; out Err: string): Boolean;
var
  sc: TZDB2Script;
begin
  SetLength(Steps, 0);
  Err := '';
  sc := TZDB2Script.Create(Dir_);
  try
    Result := sc.Run(Text_);
    Steps := sc.Steps;
    Err := sc.Error_Text;
  finally
    DisposeObject(sc);
  end;
end;

function ZDB2Run_Script_File(const Dir_: U_String; const File_Name: U_String;
  out Steps: TZDB2ScriptSteps; out Err: string): Boolean;
var
  sc: TZDB2Script;
begin
  SetLength(Steps, 0);
  Err := '';
  sc := TZDB2Script.Create(Dir_);
  try
    Result := sc.Run_File(File_Name);
    Steps := sc.Steps;
    Err := sc.Error_Text;
  finally
    DisposeObject(sc);
  end;
end;

end.

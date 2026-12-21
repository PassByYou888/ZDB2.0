unit Z.ZDB2.DataSet.SQL;
{ A small SQL front end over the relational layer: CREATE/DROP TABLE, INSERT,
  SELECT, UPDATE, DELETE, all executed against TZDB2Catalog + TZDB2Table.

  Lexing is not written here. It is Z.Parsing's TTextParsing, driven in tsC style
  with the multi character operators handed in as special symbols, so string
  literals, numbers and identifiers are recognised by the same code the rest of
  this codebase already trusts. What this unit adds on top is only the statement
  grammar: a token array plus a cursor, which is why the parser fits in one file.

  What a statement may say, and where the line is drawn:

    * one table per statement. JOIN and subqueries are refused with a message
      rather than quietly skipped, because a query planner is a different project
      and half of one is worse than none;
    * WHERE is a tree: NOT binds tighter than AND, AND tighter than OR, and
      parentheses regroup. A filter that is silently flattened is how a report
      ends up filtering the wrong rows, so the tree is built by the parser and
      evaluated recursively, with a nesting ceiling that reports itself;
    * BETWEEN, IN, LIKE and IS [NOT] NULL are implemented, and every one of them
      answers UNKNOWN where SQL says so: a NULL never equals anything, UNKNOWN
      does not pass WHERE, and NOT UNKNOWN is still UNKNOWN. CHECK semantics are
      identical for UPDATE and DELETE because they share the same evaluator;
    * SELECT also understands DISTINCT, COUNT(*)/COUNT/SUM/AVG/MIN/MAX, GROUP BY
      (several columns), HAVING (aggregate comparisons joined by AND/OR - no
      parentheses there, a documented limit), several ORDER BY keys by name,
      position or aggregate, and LIMIT/OFFSET. Ordering is stable, NULL sorts
      last, and DESC mirrors the whole order, which is exactly what reversing an
      index does.

  Comparison goes through ZDB2CompareKeys, the same rule the index uses, so
  "WHERE k > 3" and "index.Seek(3)" can never disagree about the order of two
  values.

  One consequence of borrowing the lexer rather than writing one: a string literal
  follows the lexer's rule, which is the C rule - a backslash escapes the next
  character, so a quote inside a literal is written \'. SQL's doubled quote ('it''s')
  is not an escape here: the tokeniser closes the literal at the second quote and
  what follows is a separate token, and that is asserted in the test rather than
  papered over. Two quoting rules in one file is how a script that looks right
  stores the wrong text. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.ListEngine, Z.Parsing,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Row, Z.ZDB2.DataSet.Table,
  Z.ZDB2.DataSet.Index, Z.ZDB2.DataSet.Compact;

type
  TZDB2SQLRow = array of Variant;
  TZDB2SQLRows = array of TZDB2SQLRow;
  TZDB2SQLNames = array of string;
  { Rows in table shape (one value array per column) as read back from a table. A
    join result is a list of these over the widened schema. }
  TZDB2RowSet = array of TZDB2ValueArray;

  { What a statement produced. A SELECT fills Columns and Rows; every other
    statement fills Affected, and Message says what happened in words a person can
    read in a console or a log. }
  TZDB2SQLResult = record
    Ok: Boolean;
    Message: string;
    Affected: Integer;
    Columns: TZDB2SQLNames;
    Rows: TZDB2SQLRows;
  end;

  { Open tables are kept open for the life of a session.

    A statement layer wants a schema cache anyway, but the reason this exists is
    harder: opening a table builds a thread backed Lite engine and closing it tears
    that engine down, and doing that once per statement is both expensive and - on
    FPC - able to leave the engine's marshal pool in a state where the *next*
    teardown faults inside its own hash clear. One open per table per session means
  a script of five hundred statements causes one engine teardown, not five
  hundred. DROP TABLE forgets the handle so the name can be recreated. }
  TZDB2SQLTables = class(TObject)
  private
    FCat: TZDB2Catalog;
    FNames: array of string;
    FTabs: array of TZDB2Table;
    FInfos: array of TZDB2TableInfo;
    { Owns the three arrays above. Reads are allowed to run concurrently in the
      server, and every read resolves its table through Get_Table, which appends to
      these arrays the first time a name is seen - two threads doing that at once
      reallocate under each other and lose a handle (or worse). The same lock is
      what lets a commit walk the handles while reads keep running: the walk holds
      the lock, so nothing is appended, evicted or freed under it. }
    FGuard: TCritical;
    function Idx_Of(const Name_: string): Integer;
  public
    constructor Create(Cat_: TZDB2Catalog);
    destructor Destroy; override;
    property Catalog: TZDB2Catalog read FCat;
    function Get_Table(const Name_: string; out Tab: TZDB2Table;
      out Info: TZDB2TableInfo; out Err: string): Boolean;
    { Closes and forgets one table. Called after DROP TABLE so a later CREATE with
      the same name does not talk to the dropped database. }
    procedure Forget(const Name_: string);
    procedure Close_All;
    { Makes every cached table survive a hard kill, by closing and reopening each
      one. Rows counts the live rows of each table as it was committed. Only tables
      already open are touched - opening the whole book to commit it would read
      files nobody wrote.

      Kept because an administrator may want the engine to hand its file handles
      back, but it is no longer the commit path: it costs 290 ms per table at 5,000
      rows on this machine and drops each table's row-id index. Flush_All measured
      1.7 ms for the same table with nothing to publish and 60-80 ms with rows to
      publish, and a hard kill after a flush was verified to keep every row
      (insert, update and delete), so plain publication is what the interval uses. }
    function Commit_All(out Tables, Rows: Integer; out Error_Text: string): Boolean;
    { Publishes every open table with a flush instead of a close/reopen. This is the
      durable-but-cheap path: see Commit_Once in the server for the evidence. }
    function Flush_All(out Tables, Rows: Integer; out Error_Text: string): Boolean;
  end;
  TZDB2SQLSession = class(TObject)
  private
    FDir: U_String;
    FCat: TZDB2Catalog;
    FTables: TZDB2SQLTables;
    FOpened: Boolean;
  public
    constructor Create(const Dir_: U_String);
    destructor Destroy; override;
    function Open(out Error_Text: string): Boolean;
    procedure Close;
    { One statement, one call. Returns False with Res.Message set when the
      statement cannot be parsed or executed; nothing is left half applied except
      where a multi row UPDATE stopped on an IO error, which is reported. }
    function Execute(const SQL_: string; out Res: TZDB2SQLResult): Boolean;
  end;

{ Run one statement over a table cache the caller already owns.

  Needed because a Session creates its own Catalog, and a Catalog opens the
  directory with an exclusive writer handle. A process that already owns the
  directory - a server keeping one handle set for its whole lifetime, which is
  the point of TZDB2SQLTables - cannot create a second Catalog on the same path,
  so before this function it had no way to reach the SQL engine at all. Table
  handles stay shared with the caller's cache, so the engine is torn down once,
  not once per statement. }
function ZDB2SQL_Run_Text(Tables_: TZDB2SQLTables; const SQL_: string;
  out Res: TZDB2SQLResult): Boolean;

implementation

const
  { Frame bounds that no row offset can reach, used as sentinels in Win_Lo/Win_Hi. }
  FRAME_UNBOUNDED_P = -1000000;
  FRAME_UNBOUNDED_F = 1000000;

{ Declared ahead of its body because the filter evaluator, which comes first in
  this unit, has to ask the same question: is this value SQL NULL? }
function Scalar_Null(const V: Variant): Boolean; forward;

type
  TZDB2SQLTokenKind = (tkWord, tkNumber, tkString, tkSymbol, tkEnd);

  TZDB2SQLToken = record
    Kind: TZDB2SQLTokenKind;
    Text: string;
    Value: Variant;
  end;
  TZDB2SQLTokenArray = array of TZDB2SQLToken;

  TZDB2CompareOp = (coEq, coNe, coLt, coLe, coGt, coGe);

  { SQL's three valued logic, reduced to what a filter needs: a comparison with a
    NULL operand is UNKNOWN, and UNKNOWN never passes a WHERE - the same rule the
    index already follows, so WHERE and Seek cannot disagree. Declared here because
    the runner evaluates filters itself and its methods name the type. }
  TSQLTruth = (tqFalse, tqTrue, tqUnknown);

  { WHERE is a tree, not a chain of comparisons: AND binds tighter than OR and
    parentheses are honoured. A filter that is silently regrouped returns the
    wrong rows, and the caller has no way to notice, so the grammar is a tree from
    the start.

    A leaf either names a column (Col >= 0) or compares two constants (Col = -1),
    which is how `WHERE 1 = 1` says "every row" without adding a function. }
  TSQLExprKind = (exConst, exCmp, exColCmp, exIsNull, exIn, exBetween, exLike,
    exNot, exAnd, exOr, exScalarCmp, exScalarIsNull, exScalarBool);

  TSQLValueList = array of Variant;

  TSQLExpr = record
    Kind: TSQLExprKind;
    Col: Integer;
    Op: TZDB2CompareOp;
    Value: Variant;
    Value2: Variant;
    List: TSQLValueList;
    Negate: Boolean;
    Const_Value: Boolean;
    A: Integer;
    B: Integer;
  end;
  TSQLExprArray = array of TSQLExpr;

  { What a projection item is: a plain column, or one of the five aggregates. }
  TSQLAgg = (agNone, agCountStar, agCount, agSum, agAvg, agMin, agMax);

  { A window function: a per-row value computed over the whole filtered row set.
    PARTITION BY splits the rows, ORDER BY ranks them; aggregates are computed per
    partition and therefore ignore ORDER BY (no running frames - see §2.11 of the
    knowledge base for why that is a refusal and not a silent approximation). }
  TSQLWindowKind = (wkNone, wkRowNumber, wkRank, wkDenseRank, wkAgg);

  { Which quantity the frame bounds count: physical rows, value distance on the
    single ORDER BY key, or peer groups. The three read the same syntax and mean
    three different things, so the kind is part of the plan, not the parser's mood. }
  TSQLFrameKind = (frkRows, frkRange, frkGroups);
  TSQLProj = record
    Agg: TSQLAgg;
    Col: Integer;
    { The name as written, kept until FROM has been read: a projection is parsed
      before the table is known, exactly as SQL writes it. }
    Col_Name: string;
    Name: string;
    { The output name the statement asked for, AS n or the bare form. Empty
      means "use the column name", which is what the engine did before. }
    Alias: string;
    { Index into the statement's scalar array when the item is an expression
      (price * 2), -1 when it is a plain column or an aggregate. }
    Expr: Integer;
    { Window form of the item. Win_Arg is the argument's scalar index (-1 for
      COUNT(*)); Win_Part / Win_Ord are scalar indices of the PARTITION BY and
      ORDER BY terms; Win_Desc says which of those order terms descend. }
    Win: TSQLWindowKind;
    Win_Agg: TSQLAgg;
    Win_Arg: Integer;
    Win_Part: array of Integer;
    Win_Ord: array of Integer;
    Win_Desc: array of Boolean;
    { An explicit ROWS frame, or the PostgreSQL default when ORDER BY is present
      without one. Win_Lo / Win_Hi are coded: negative = n PRECEDING, zero =
      CURRENT ROW, positive = n FOLLOWING, FRAME_UNBOUNDED_* = unbounded. }
    Win_Frame: Boolean;
    Win_FrameKind: TSQLFrameKind;
    Win_Lo: Integer;
    Win_Hi: Integer;
  end;
  TSQLProjArray = array of TSQLProj;

  { A scalar expression: SELECT price * 2, UPPER(name), 1 + 1. Nodes live in one
    flat array per statement and point at each other by index, so evaluation is a
    post order walk with no recursion guard and no allocation per row. Column
    names are kept as text and resolved once, after FROM. }
  TSQLScalarKind = (slLit, slCol, slAdd, slSub, slMul, slDiv, slMod, slNeg,
    slConcat, slUpper, slLower, slTrim, slLen, slAbs, slRound, slSubstr,
    slCoalesce, slCmp, slCase);

  { One node of a scalar expression. Op is only meaningful for slCmp, A is the
    base expression for the simple CASE form (CASE x WHEN 1 ...) and B the ELSE
    branch index, both -1 when absent. Arg holds the (when, then) pairs of a CASE
    flattened two by two, so six WHEN branches are six entries and no second
    array is needed. }
  TSQLScalar = record
    Kind: TSQLScalarKind;
    Name: string;
    Col: Integer;
    Lit: Variant;
    A: Integer;
    B: Integer;
    Op: TZDB2CompareOp;
    Arg: array of Integer;
  end;
  TSQLScalarArray = array of TSQLScalar;

  { One ORDER BY key. By_Output is set when the key names a projection result
    (the only legal form once rows are grouped) instead of a table column. }
  TSQLOrderKey = record
    Col: Integer;
    Desc: Boolean;
    By_Output: Boolean;
  end;
  TSQLOrderArray = array of TSQLOrderKey;

  { HAVING compares an aggregate with a constant, and those comparisons combine
    with NOT/AND/OR exactly as WHERE terms do. }
  TSQLHavingKind = (hkAgg, hkNot, hkAnd, hkOr);

  TSQLHaving = record
    Kind: TSQLHavingKind;
    Agg: TSQLAgg;
    Col: Integer;
    Op: TZDB2CompareOp;
    Value: Variant;
    A: Integer;
    B: Integer;
  end;
  TSQLHavingArray = array of TSQLHaving;

  { One row a DML statement has decided to touch, with the values its ORDER BY
    keys read. The keys are taken in the same pass that decides the row matches,
    so a later UPDATE cannot sort by values it has already changed. }
  TZDB2SQLTarget = record
    ID: Int64;
    Key: TZDB2ValueArray;
  end;
  TZDB2SQLTargetArray = array of TZDB2SQLTarget;


  TZDB2SQLRunner = class(TObject)
  private
    FCat: TZDB2Catalog;
    FTables: TZDB2SQLTables;
    FTokens: TZDB2SQLTokenArray;
    FPos: Integer;
    FErr: string;
    FRes: TZDB2SQLResult;
    FScalars: TSQLScalarArray;
    FSub_Depth: Integer;
    function Peek: TZDB2SQLToken;
    function Next_: TZDB2SQLToken;
    function At_End: Boolean;
    function Peek_Word(const W: string): Boolean;
    function Peek_Symbol(const S: string): Boolean;
    function Take_Word(const W: string): Boolean;
    function Take_Symbol(const S: string): Boolean;
    function Expect_Symbol(const S: string): Boolean;
    function Expect_Word(const W: string): Boolean;
    function Expect_Name(out Name_: string): Boolean;
    function Take_Literal(out V: Variant; out Is_Null: Boolean): Boolean;
    function Fail(const Msg: string): Boolean;
    { Table access. Every statement opens its table here so a missing name is
      reported once, in one wording. }
    function Open_Table(const Name_: string; out Tab: TZDB2Table;
      out Info: TZDB2TableInfo): Boolean;
    function Column_Index(const Info: TZDB2TableInfo; const Name_: string): Integer;
    { "no column named" or "ambiguous", decided by counting the candidates. }
    function Unknown_Column_Msg(const Info: TZDB2TableInfo;
      const Name_: string): string;
    function Type_Of_Name(const Name_: string; out Kind: TZDB2FieldKind;
      out Size_: Integer): Boolean;
    function Add_Node(var Ex: TSQLExprArray): Integer;
    function Parse_Expr_Tree(Info: TZDB2TableInfo; out Ex: TSQLExprArray): Boolean;
    function Parse_Or(Info: TZDB2TableInfo; var Ex: TSQLExprArray; Depth: Integer;
      out Idx: Integer): Boolean;
    function Parse_And(Info: TZDB2TableInfo; var Ex: TSQLExprArray; Depth: Integer;
      out Idx: Integer): Boolean;
    function Parse_Not(Info: TZDB2TableInfo; var Ex: TSQLExprArray; Depth: Integer;
      out Idx: Integer): Boolean;
    function Parse_Primary(Info: TZDB2TableInfo; var Ex: TSQLExprArray;
      Depth: Integer; out Idx: Integer): Boolean;
    function Parse_Predicate(Info: TZDB2TableInfo; var Ex: TSQLExprArray;
      out Idx: Integer): Boolean;
    function Parse_Value_List(var L: TSQLValueList): Boolean;
    function Parse_Agg_Name(const Name_: string; out Agg: TSQLAgg): Boolean;
    function Add_Scalar(K: TSQLScalarKind): Integer;
    function Parse_Scalar_Add: Integer;
    function Parse_Scalar_Mul: Integer;
    function Parse_Scalar_Primary: Integer;
    { A comparison between two scalar expressions, used by CASE WHEN; a bare
      scalar comes back unchanged and is read by its truth value. }
    function Parse_Scalar_Cond: Integer;
    function Parse_Scalar_Case: Integer;
    { WHERE terms the column form cannot express: price * qty > 100, UPPER(n) = 'A'. }
    function Scalar_Predicate_Ahead: Boolean;
    function Paren_Starts_Scalar: Boolean;
    function Parse_Scalar_Predicate(var Ex: TSQLExprArray;
      out Idx: Integer): Boolean;
    function Eval_Node(const Ex: TSQLExprArray; Idx: Integer;
      const Vals: TZDB2ValueArray): TSQLTruth;
    function Eval_Where(const Ex: TSQLExprArray;
      const Vals: TZDB2ValueArray): Boolean;
    function Resolve_Scalars(const Info: TZDB2TableInfo;
      Allow_Columns: Boolean): Boolean;
    procedure Eval_Scalar(Idx: Integer; const Vals: TZDB2ValueArray;
      out V: Variant);
    { Same tree, node for node: the only honest way to say "this projection is one
      of the group keys" when the key is written as price * qty. }
    function Scalar_Same(A, B: Integer): Boolean;
    function Group_Col_Of(Idx: Integer): Integer;
    function Parse_Proj_Item(var Proj: TSQLProjArray;
      out Has_Agg: Boolean): Boolean;
    { ROW_NUMBER() / RANK() / DENSE_RANK() / COUNT|SUM|AVG|MIN|MAX ... OVER (...).
      Matched=False means "not a window function after all" and the cursor is
      exactly where it was, so the ordinary projection grammar runs unchanged. }
    function Parse_Window_Item(out Item: TSQLProj;
      out Matched: Boolean): Boolean;
    function Parse_Having(Info: TZDB2TableInfo; var H: TSQLHavingArray;
      Depth: Integer; out Idx: Integer): Boolean;
    function Row_Matches(const Ex: TSQLExprArray;
      const Vals: TZDB2ValueArray): Boolean;
    { Rows an UPDATE or DELETE may touch, in the order its ORDER BY asks for and
      cut down by LIMIT/OFFSET. Shared so both statements order rows the same way. }
    function Collect_Targets(Tab: TZDB2Table; const Ex: TSQLExprArray;
      const Ord: TSQLOrderArray; NOrder, Offset, Limit: Integer;
      Limit_Set: Boolean; out Targets: TZDB2SQLTargetArray): Boolean;
    { ORDER BY and LIMIT after a DML WHERE; returns True when the statement ended. }
    function Parse_Dml_Tail(const Info: TZDB2TableInfo; var Ord: TSQLOrderArray;
      out NOrder, Offset, Limit: Integer; out Limit_Set: Boolean): Boolean;
    function Do_Create: Boolean;
    function Do_Drop: Boolean;
    { One column definition: "name TYPE [(size)] [NOT NULL] [NULL] [UNIQUE]
      [READONLY] [DEFAULT value]". Shared by CREATE TABLE and ALTER TABLE ADD so
      there is exactly one type grammar. }
    function Parse_Column_Def(var FD: TZDB2FieldDef): Boolean;
    { The same definition with no name in front: ALTER TABLE ... MODIFY a TYPE ... and
      ALTER TABLE ... ALTER COLUMN a TYPE ... take a type, and a second copy of the
      type grammar is how the two copies stop agreeing. }
    function Parse_Column_Type(var FD: TZDB2FieldDef): Boolean;
    { ALTER TABLE t ADD [COLUMN] ... / DROP [COLUMN] ... / MODIFY [COLUMN] a TYPE ... /
      ALTER [COLUMN] a TYPE ... / RENAME [COLUMN] a TO b / RENAME TO t2. Every form
      either changes only the catalog blob or rebuilds the rows into the new shape
      first; the two orders and their failure windows are described at the
      implementation. }
    function Do_Alter: Boolean;
    function Do_Insert: Boolean;
    { FROM is one table or a chain of joins. A join is materialised into rows of
      the widened schema before anything else runs, so projection, WHERE, GROUP BY
      and ORDER BY keep working on one row shape and one column index space. }
    function Parse_From_Clause(out Tab: TZDB2Table; out Info: TZDB2TableInfo;
      out Rows: TZDB2RowSet; out Joined: Boolean): Boolean;
    function Do_Select: Boolean;
    { A UNION runs the branches one after another on copies of their own token
      ranges, then merges. The split is done on the token array, not on text, so a
      UNION inside a string literal or a nested select cannot split anything. }
    function Do_Select_Union: Boolean;
    function Tokens_Have_Union: Boolean;
    function Run_Select_Range(A_Branch, B_Branch: Integer;
      out Cols: TZDB2SQLNames; out Rows: TZDB2SQLRows): Boolean;
    { A subquery is materialised once and folded into the tree as a value list or a
      constant: with no correlation there is nothing per row to evaluate, and the
      evaluator keeps its "no allocation per row" property. Assumes the cursor sits
      on the SELECT keyword and leaves it on the closing bracket's neighbour. }
    function Run_Subquery(out Cols: TZDB2SQLNames; out Rows: TZDB2SQLRows): Boolean;
    function Do_Update: Boolean;
    function Do_Delete: Boolean;
    function Do_Truncate: Boolean;
    function Do_Show: Boolean;
    function Insert_From_Select(Tab: TZDB2Table; Info: TZDB2TableInfo;
      const Cols: array of Integer; NCol: Integer): Boolean;
  public
    constructor Create(Tables_: TZDB2SQLTables);
    function Run(out Res: TZDB2SQLResult): Boolean;
  end;

{ --------------------------------------------------------------- tokenising }

{ The lexer hands back a literal with its quotes, which is correct: the quotes are
  part of the source. Turning that into a value is a question the lexer already
  answers - Translate_C_Decl_To_Text is the same routine GetTextBody uses - so it is
  called instead of writing a second, subtly different escape rule here. A literal
  therefore means exactly what the tokeniser says it means: backslash escapes,
  \' for a quote. }
function Unquote(const Raw: string): string;
var
  decl, body: TP_String;
  b: TBytes;
begin
  Result := '';
  if Raw = '' then
      exit;
  { Delphi's BytesOf takes RawByteString, so handing it a Unicode string
    silently converts through the ANSI code page: a Cyrillic/Chinese literal
    would reach the lexer as codepage bytes and come back either mangled (when
    those bytes happen to be valid UTF-8) or via the ANSI fallback. Encode
    explicitly, which is what the byte-setter below expects anyway. }
  {$IFDEF FPC}
  decl.UTF8 := BytesOf(Raw);
  {$ELSE}
  decl.UTF8 := TEncoding.UTF8.GetBytes(Raw);
  {$ENDIF}
  body := TTextParsing.Translate_C_Decl_To_Text(decl);
  b := body.UTF8;
  Result := ZDB2UTF8ToString(b);
end;

{ Identifiers travel as RawByteString through the storage layer, so they need the
  same per-runtime encoding rule the Dataset unit uses for text values: FPC's
  RawByteString is the string itself, Delphi's is UTF-8. Kept local instead of
  shared because a name is not a value: it never goes through a field buffer, and
  the Dataset unit is not on this unit's use list. }
function Name_Bytes(const Text_: string): RawByteString;
begin
  {$IFDEF FPC}
  Result := RawByteString(Text_);
  {$ELSE}
  Result := UTF8Encode(Text_);
  {$ENDIF}
end;

function Name_Text(const Raw: RawByteString): string;
begin
  {$IFDEF FPC}
  Result := string(Raw);
  {$ELSE}
  Result := UTF8ToString(Raw);
  {$ENDIF}
end;

{ The lexer wants a TP_String, which is the Unicode record on FPC and the plain
  one on Delphi. FPC compiled TUPascalString with no conversion operators at all
  (they are behind an IFDEF DELPHI block) and the two records are distinct types
  even on FPC, so the only door in is the UTF-8 byte setter - which is the right
  door anyway: the statement text arrived as UTF-8 bytes from a file or a wide
  string, and this keeps it that way instead of round tripping a codepage. }
function Source_String(const S: string): TP_String;
begin
  {$IFDEF FPC}
  Result.UTF8 := BytesOf(S);
  {$ELSE}
  Result := S;
  {$ENDIF}
end;

{ The one door from a lexer token to the statement text.

  On FPC a token's TP_String is the UTF-16 record, and its .Text property writes
  the value through the system ANSI code page. A Chinese literal therefore reached
  this unit as GBK bytes, the UTF-8 decode that follows turned every unmapped byte
  into U+FFFD, and '成都泵业' was stored as sixteen bytes of replacement
  characters - long enough to be refused by a STRING(16) column that the same
  twelve bytes fit in on Delphi. Measured: four of six Chinese customer names of
  demo 1269 could not be inserted at all before this door was used.

  .UTF8 is byte exact, so that is the door taken here. On Delphi .Text already is
  the wide string and nothing has to change. }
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
  { Deliberately left untagged. Measurement on FPC 3.2.2: two strings with the
    same bytes compare equal when both are cp0 or cp936, and compare unequal as
    soon as one of them is tagged CP_UTF8, because the RTL then converts both
    through Unicode. A CP_UTF8 tag also makes 'literal' + value convert the value
    to GBK on the way out, which is how the previous version of this fix managed
    to corrupt the very text it was meant to protect. Untagged keeps every string
    operation in this codebase a byte operation, which is what UTF-8 text needs. }
end;
{$ELSE}
begin
  Result := S.Text;
end;
{$ENDIF}

{ Z.Parsing emits a token per character run and has no whitespace token type: a
  space is simply a byte it cannot classify, so it arrives as ttUnknow. That is not
  an error - SQL needs the spaces - so anything made only of space characters is
  dropped here. The tokeniser also appends one empty ttUnknow token past the last
  character as an end marker; that one must be dropped too, and it is exactly why
  this test accepts the empty string. A ttUnknow with a real non-space character in
  it is still an error, because that one means the lexer met a byte it does not
  understand. }
function Is_Noise_Run(const S: string): Boolean;
var
  i: Integer;
begin
  Result := True;
  for i := 1 to Length(S) do
    if Ord(S[i]) > 32 then
      begin
        Result := False;
        exit;
      end;
end;

function Tokenize(const S: string; out Toks: TZDB2SQLTokenArray;
  out Err: string): Boolean;
var
  src: TP_String;
  p: TTextParsing;
  sym: TListPascalString;
  i, j, n, cut, end_pos, m: Integer;
  t, nt: PTokenData;
  body, txt: string;
  v: Variant;
  skip_until: Integer;
begin
  Result := False;
  Err := '';
  SetLength(Toks, 0);
  n := 0;
  skip_until := 0;
  sym := TListPascalString.Create;
  p := nil;
  try
    { The operators SQL needs and Pascal does not have. '--' is here so a line
      comment arrives as a single token and can be skipped by position instead of
      being re-lexed by hand. }
    sym.Add('>=');
    sym.Add('<=');
    sym.Add('<>');
    sym.Add('!=');
    sym.Add('||');
    sym.Add('--');
    src := Source_String(S);
    p := TTextParsing.Create(src, tsC, sym);
    for i := 0 to p.TokenCount - 1 do
      begin
        t := p.Tokens[i];
        if t = nil then
            continue;
        if (skip_until > 0) and (t^.bPos < skip_until) then
            continue;
        skip_until := 0;
        case t^.tokenType of
          ttComment:
              continue;
          ttTextDecl:
            begin
              body := Unquote(Token_Text(t^.Text));
              end_pos := t^.ePos;
              { Two quotes inside a literal are one quote, so 'it''s' is a three
                letter word with an apostrophe and not two literals. The parser
                cuts that into two text tokens that touch exactly, and the touch
                is the escape, which is how the standard defines it and how MySQL
                and PostgreSQL read it. }
              j := i + 1;
              while j < p.TokenCount do
                begin
                  nt := p.Tokens[j];
                  if (nt = nil) or (nt^.tokenType <> ttTextDecl) then
                      break;
                  if nt^.bPos <> end_pos then
                      break;
                  body := body + '''' + Unquote(Token_Text(nt^.Text));
                  end_pos := nt^.ePos;
                  Inc(j);
                end;
              if j > i + 1 then
                  skip_until := end_pos;
              SetLength(Toks, n + 1);
              Toks[n].Kind := tkString;
              Toks[n].Text := body;
              Toks[n].Value := body;
              Inc(n);
            end;
          ttNumber:
            begin
              txt := Token_Text(t^.Text);
              SetLength(Toks, n + 1);
              Toks[n].Kind := tkNumber;
              Toks[n].Text := txt;
              if (Pos('.', txt) > 0) or (Pos('e', LowerCase(txt)) > 0) or
                (Pos('E', txt) > 0) then
                  Toks[n].Value := StrToFloat(txt)
              else
                  Toks[n].Value := StrToInt64(txt);
              Inc(n);
            end;
          ttAscii:
            begin
              txt := Token_Text(t^.Text);
              SetLength(Toks, n + 1);
              Toks[n].Kind := tkWord;
              Toks[n].Text := txt;
              Toks[n].Value := Null;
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
                  skip_until := cut;
                  continue;
                end;
              SetLength(Toks, n + 1);
              Toks[n].Kind := tkSymbol;
              Toks[n].Text := txt;
              Toks[n].Value := Null;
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
            { Reaching here means the lexer produced a token type this layer has no
              rule for. Stopping beats guessing. }
            Err := 'unexpected token "' + Token_Text(t^.Text) + '" at ' + IntToStr(t^.bPos);
            exit;
        end;
      end;
    { "a.b" is one name: a table alias and a column. Merging the three tokens here
      means every reader downstream (projection, predicates, ON) sees a plain name
      and needs no knowledge that joins exist. "t.*" is left alone on purpose: '*'
      is a symbol, not a word. In the compacting loop m never runs ahead of j. }
    if n > 0 then
      begin
        m := 0;
        j := 0;
        while j < n do
          begin
            if (j + 2 < n) and (Toks[j].Kind = tkWord) and
              (Toks[j + 1].Kind = tkSymbol) and (Toks[j + 1].Text = '.') and
              (Toks[j + 2].Kind = tkWord) then
              begin
                Toks[m] := Toks[j];
                Toks[m].Text := Toks[j].Text + '.' + Toks[j + 2].Text;
                Inc(m);
                Inc(j, 3);
              end
            else
              begin
                Toks[m] := Toks[j];
                Inc(m);
                Inc(j);
              end;
          end;
        n := m;
      end;
    SetLength(Toks, n + 1);
    Toks[n].Kind := tkEnd;
    Toks[n].Text := '';
    Toks[n].Value := Null;
    Result := True;
  finally
    if p <> nil then
        DisposeObject(p);
    DisposeObject(sym);
  end;
end;

{ ----------------------------------------------------------------- runner }

{ ------------------------------------------------------------ table handles }

constructor TZDB2SQLTables.Create(Cat_: TZDB2Catalog);
begin
  inherited Create;
  FCat := Cat_;
  FGuard := TCritical.Create;
  SetLength(FNames, 0);
  SetLength(FTabs, 0);
  SetLength(FInfos, 0);
end;

destructor TZDB2SQLTables.Destroy;
begin
  Close_All;
  if FGuard <> nil then
    begin
      DisposeObject(FGuard);
      FGuard := nil;
    end;
  inherited Destroy;
end;

function TZDB2SQLTables.Idx_Of(const Name_: string): Integer;
var
  i: Integer;
begin
  Result := -1;
  for i := 0 to Length(FNames) - 1 do
    if SameText(FNames[i], Name_) then
      begin
        Result := i;
        exit;
      end;
end;

function TZDB2SQLTables.Get_Table(const Name_: string; out Tab: TZDB2Table;
  out Info: TZDB2TableInfo; out Err: string): Boolean;
var
  i, n: Integer;
begin
  Result := False;
  Tab := nil;
  Err := '';
  { Locked for the whole call, including the open: the append at the bottom is what
    races, and a second thread that opens the same name independently would leave
    two engine instances on one file. A miss costs one linear scan of a handful of
    names, which is cheaper than the table open it guards. }
  FGuard.Enter;
  try
    i := Idx_Of(Name_);
    if i >= 0 then
      begin
        Tab := FTabs[i];
        Info := FInfos[i];
        Result := True;
        exit;
      end;

    if not FCat.Find(Name_Bytes(Name_), Info, Err) then
      begin
        Err := 'no table named "' + Name_ + '"';
        exit;
      end;
    Tab := TZDB2Table.Create(FCat.Dir, Info);
    if not Tab.Open(Err) then
      begin
        Err := 'cannot open table "' + Name_ + '": ' + Err;
        DisposeObject(Tab);
        Tab := nil;
        exit;
      end;
    n := Length(FNames);
    SetLength(FNames, n + 1);
    SetLength(FTabs, n + 1);
    SetLength(FInfos, n + 1);
    FNames[n] := Name_;
    FTabs[n] := Tab;
    FInfos[n] := Info;
    Result := True;
  finally
    FGuard.Leave;
  end;
end;

procedure TZDB2SQLTables.Forget(const Name_: string);
var
  i: Integer;
begin
  FGuard.Enter;
  try
    i := Idx_Of(Name_);
    if i < 0 then
        exit;
    FTabs[i].Close;
    DisposeObject(FTabs[i]);
    { Keep the arrays dense: an empty slot would have to be tested for on every
      lookup, and there are only ever a handful of tables. }
    if i < Length(FNames) - 1 then
      begin
        FNames[i] := FNames[Length(FNames) - 1];
        FTabs[i] := FTabs[Length(FTabs) - 1];
        FInfos[i] := FInfos[Length(FInfos) - 1];
      end;
    SetLength(FNames, Length(FNames) - 1);
    SetLength(FTabs, Length(FTabs) - 1);
    SetLength(FInfos, Length(FInfos) - 1);
  finally
    FGuard.Leave;
  end;
end;

procedure TZDB2SQLTables.Close_All;
var
  i: Integer;
begin
  FGuard.Enter;
  try
    for i := 0 to Length(FTabs) - 1 do
      begin
        FTabs[i].Close;
        DisposeObject(FTabs[i]);
      end;
    SetLength(FNames, 0);
    SetLength(FTabs, 0);
    SetLength(FInfos, 0);
  finally
    FGuard.Leave;
  end;
end;

function TZDB2SQLTables.Commit_All(out Tables, Rows: Integer;
  out Error_Text: string): Boolean;
var
  i: Integer;
  n: Integer;
  err: string;
  bad: string;
begin
  Result := False;
  Tables := 0;
  Rows := 0;
  Error_Text := '';
  bad := '';
  FGuard.Enter;
  try
    for i := 0 to Length(FTabs) - 1 do
      begin
        { Counted before the close: after a reopen the count would be the same but
          it would have cost a full scan of the file to learn nothing new. }
        n := FTabs[i].Row_Count;
        FTabs[i].Close;
        if not FTabs[i].Open(err) then
          begin
            { A table that cannot be reopened is handed to nobody: evicting it makes
              the next Get_Table open it afresh and report the real error, instead
              of every later statement reusing a dead handle. The eviction happens
              after this loop, because Forget takes the same guard. }
            Error_Text := 'commit could not reopen "' + FNames[i] + '": ' + err;
            bad := FNames[i];
            break;
          end;
        Inc(Tables);
        Rows := Rows + n;
      end;
    Result := bad = '';
  finally
    FGuard.Leave;
  end;
  if bad <> '' then
      Forget(bad);
end;

function TZDB2SQLTables.Flush_All(out Tables, Rows: Integer;
  out Error_Text: string): Boolean;
var
  i: Integer;
  err: string;
begin
  Result := False;
  Tables := 0;
  Rows := 0;
  Error_Text := '';
  FGuard.Enter;
  try
    for i := 0 to Length(FTabs) - 1 do
      begin
        { Row_Count first, and through the id index when it is valid: this number
          is what sys.stats reports, and paying a scan for it on every commit would
          put back the cost the commit is trying to remove. }
        Rows := Rows + FTabs[i].Row_Count;
        if not FTabs[i].Checkpoint(err) then
          begin
            { A flush that fails leaves the rows in memory and unpublished. Naming
              the table is the difference between an operator who can act and one
              reading "commit failed". No eviction: the handle is still healthy, it
              just did not reach the file. }
            Error_Text := 'commit could not flush "' + FNames[i] + '": ' + err;
            exit;
          end;
        Inc(Tables);
      end;
    Result := True;
  finally
    FGuard.Leave;
  end;
end;

{ ------------------------------------------------------------------- runner }

constructor TZDB2SQLRunner.Create(Tables_: TZDB2SQLTables);
begin
  inherited Create;
  FTables := Tables_;
  FCat := Tables_.Catalog;
  FPos := 0;
  FErr := '';
  FRes.Ok := False;
  FRes.Message := '';
  FRes.Affected := 0;
  SetLength(FRes.Columns, 0);
  SetLength(FRes.Rows, 0);
  SetLength(FScalars, 0);
end;

function TZDB2SQLRunner.Peek: TZDB2SQLToken;
begin
  if (FPos >= 0) and (FPos < Length(FTokens)) then
      Result := FTokens[FPos]
  else
    begin
      Result.Kind := tkEnd;
      Result.Text := '';
      Result.Value := Null;
    end;
end;

function TZDB2SQLRunner.Next_: TZDB2SQLToken;
begin
  Result := Peek;
  if Result.Kind <> tkEnd then
      Inc(FPos);
end;

function TZDB2SQLRunner.At_End: Boolean;
begin
  Result := Peek.Kind = tkEnd;
end;

function TZDB2SQLRunner.Peek_Word(const W: string): Boolean;
var
  t: TZDB2SQLToken;
begin
  t := Peek;
  Result := (t.Kind = tkWord) and SameText(t.Text, W);
end;

function TZDB2SQLRunner.Peek_Symbol(const S: string): Boolean;
var
  t: TZDB2SQLToken;
begin
  t := Peek;
  Result := (t.Kind = tkSymbol) and (t.Text = S);
end;

function TZDB2SQLRunner.Take_Word(const W: string): Boolean;
begin
  Result := Peek_Word(W);
  if Result then
      Inc(FPos);
end;

function TZDB2SQLRunner.Take_Symbol(const S: string): Boolean;
begin
  Result := Peek_Symbol(S);
  if Result then
      Inc(FPos);
end;

function TZDB2SQLRunner.Expect_Symbol(const S: string): Boolean;
begin
  Result := Take_Symbol(S);
  if not Result then
      FErr := 'expected "' + S + '" but found "' + Peek.Text + '"';
end;

function TZDB2SQLRunner.Expect_Word(const W: string): Boolean;
begin
  Result := Take_Word(W);
  if not Result then
      FErr := 'expected "' + W + '" but found "' + Peek.Text + '"';
end;

function TZDB2SQLRunner.Expect_Name(out Name_: string): Boolean;
var
  t: TZDB2SQLToken;
begin
  Name_ := '';
  Result := False;
  t := Next_;
  if t.Kind <> tkWord then
    begin
      FErr := 'expected a name but found "' + t.Text + '"';
      exit;
    end;
  Name_ := t.Text;
  Result := True;
end;

{ A literal is a number, a string, TRUE, FALSE or NULL. Numbers keep their
  integer or float nature so a column of either kind round trips without going
  through text. }
function TZDB2SQLRunner.Take_Literal(out V: Variant; out Is_Null: Boolean): Boolean;
var
  t: TZDB2SQLToken;
begin
  V := Null;
  Is_Null := False;
  Result := False;
  t := Next_;
  case t.Kind of
    tkNumber, tkString:
      begin
        V := t.Value;
        Result := True;
      end;
    tkWord:
      begin
        if SameText(t.Text, 'NULL') then
          begin
            Is_Null := True;
            Result := True;
          end
        else if SameText(t.Text, 'TRUE') then
          begin
            V := True;
            Result := True;
          end
        else if SameText(t.Text, 'FALSE') then
          begin
            V := False;
            Result := True;
          end
        else
            FErr := 'expected a value but found "' + t.Text + '"';
      end;
  else
      FErr := 'expected a value but found "' + t.Text + '"';
  end;
end;

function TZDB2SQLRunner.Fail(const Msg: string): Boolean;
begin
  FErr := Msg;
  Result := False;
end;

{ A canonical text for one value. Numbers are normalised so 1 and 1.0 land in the
  same bucket, which is what '=' says: UNION de-duplicates on this key. }
function SQL_Value_Key(const V: Variant): string;
begin
  if ZDB2IsNullValue(V) then
      Result := 'N'
  else if VarType(V) = varBoolean then
    begin
      if V then
          Result := 'B1'
      else
          Result := 'B0';
    end
  else if VarIsNumeric(V) then
      Result := 'F' + Format('%.17g', [Double(V)])
  else
      Result := 'S' + VarToStr(V);
end;

function SQL_Row_Key(const R: TZDB2SQLRow): string;
var
  i: Integer;
begin
  Result := '';
  for i := 0 to Length(R) - 1 do
      Result := Result + SQL_Value_Key(R[i]) + #1;
end;

function TZDB2SQLRunner.Open_Table(const Name_: string; out Tab: TZDB2Table;
  out Info: TZDB2TableInfo): Boolean;
var
  err: string;
begin
  Result := FTables.Get_Table(Name_, Tab, Info, err);
  if not Result then
      FErr := err;
end;

{ The inner select writes into FRes and appends its own scalars, so both are put
  aside and put back: the outer statement's nodes hold indices into FScalars and
  would otherwise point at the inner statement's nodes. Only the result of the
  inner statement is taken out. }
function TZDB2SQLRunner.Run_Subquery(out Cols: TZDB2SQLNames;
  out Rows: TZDB2SQLRows): Boolean;
var
  saved_res: TZDB2SQLResult;
  saved_scalars: TSQLScalarArray;
begin
  Result := False;
  SetLength(Cols, 0);
  SetLength(Rows, 0);
  if FSub_Depth >= 8 then
    begin
      FErr := 'subqueries are nested deeper than 8 levels';
      exit;
    end;
  Inc(FSub_Depth);
  saved_res := FRes;
  saved_scalars := FScalars;
  try
    SetLength(FScalars, 0);
    if not Expect_Word('SELECT') then
        exit;
    if not Do_Select then
        exit;
    if Peek_Word('UNION') then
      begin
        FErr := 'a UNION inside a subquery is not supported yet: run it as its own ' +
          'statement and store the result';
        exit;
      end;
    Cols := FRes.Columns;
    Rows := FRes.Rows;
    Result := True;
  finally
    FRes := saved_res;
    FScalars := saved_scalars;
    Dec(FSub_Depth);
  end;
end;

function TZDB2SQLRunner.Column_Index(const Info: TZDB2TableInfo;
  const Name_: string): Integer;
var
  i, hits: Integer;
  nm, suffix: string;
  qualified: Boolean;
begin
  Result := -1;
  nm := Name_;
  { A single-table schema carries bare names, but "c.id" is a perfectly ordinary
    way to write a column even then. The qualifier is dropped only when no field
    name carries one at all, so a wrong alias in a join cannot silently resolve. }
  if Pos('.', nm) > 0 then
    begin
      qualified := False;
      for i := 0 to Length(Info.Fields) - 1 do
        if Pos('.', Name_Text(Info.Fields[i].Name)) > 0 then
            qualified := True;
      if not qualified then
          nm := Copy(nm, Pos('.', nm) + 1, Length(nm));
    end;
  for i := 0 to Length(Info.Fields) - 1 do
    if SameText(Name_Text(Info.Fields[i].Name), nm) then
      begin
        Result := i;
        exit;
      end;
  { A joined source names its columns "alias.column", so a bare "column" is the
    one whose name ends in ".column" - as long as exactly one does. Two hits is
    an ambiguous name, and answering -1 makes the caller say so. }
  if Pos('.', nm) > 0 then
      exit;
  suffix := '.' + nm;
  hits := 0;
  for i := 0 to Length(Info.Fields) - 1 do
    begin
      if Length(Name_Text(Info.Fields[i].Name)) > Length(suffix) then
        if SameText(Copy(Name_Text(Info.Fields[i].Name),
          Length(Name_Text(Info.Fields[i].Name)) - Length(suffix) + 1,
          Length(suffix)), suffix) then
          begin
            Inc(hits);
            Result := i;
          end;
    end;
  if hits <> 1 then
      Result := -1;
end;

{ The message for a name that did not resolve. In a join a bare name that exists
  in two sources is the common mistake, and "ambiguous" is the useful answer: the
  fix is to write alias.column, not to look for a typo. }
function TZDB2SQLRunner.Unknown_Column_Msg(const Info: TZDB2TableInfo;
  const Name_: string): string;
var
  i, hits: Integer;
  nm: string;
begin
  nm := Name_;
  if Pos('.', nm) > 0 then
      nm := Copy(nm, Pos('.', nm) + 1, Length(nm));
  hits := 0;
  for i := 0 to Length(Info.Fields) - 1 do
    if SameText(Name_Text(Info.Fields[i].Name), nm) then
        Inc(hits)
    else if (Length(Name_Text(Info.Fields[i].Name)) > Length(nm)) and
      (Copy(Name_Text(Info.Fields[i].Name),
      Length(Name_Text(Info.Fields[i].Name)) - Length(nm), 1) = '.') and
      SameText(Copy(Name_Text(Info.Fields[i].Name),
      Length(Name_Text(Info.Fields[i].Name)) - Length(nm) + 1, Length(nm)), nm) then
        Inc(hits);
  if hits > 1 then
      Result := 'the column "' + Name_ + '" is ambiguous: more than one source ' +
        'has it, write it as alias.column'
  else
      Result := 'no column named "' + Name_ + '"';
end;

function TZDB2SQLRunner.Type_Of_Name(const Name_: string; out Kind: TZDB2FieldKind;
  out Size_: Integer): Boolean;
var
  u: string;
begin
  Result := True;
  Size_ := 0;
  u := UpperCase(Name_);
  if (u = 'INT64') or (u = 'BIGINT') or (u = 'LONGLONG') then
      Kind := fkInt64
  else if (u = 'INT') or (u = 'INTEGER') or (u = 'INT32') then
      Kind := fkInt32
  else if (u = 'SMALLINT') or (u = 'INT16') then
      Kind := fkInt16
  else if (u = 'TINYINT') or (u = 'INT8') then
      Kind := fkInt8
  else if (u = 'DOUBLE') or (u = 'FLOAT') or (u = 'REAL') then
      Kind := fkDouble
  else if u = 'SINGLE' then
      Kind := fkSingle
  else if (u = 'CURRENCY') or (u = 'MONEY') then
      Kind := fkCurrency
  else if (u = 'BOOL') or (u = 'BOOLEAN') then
      Kind := fkBool
  else if (u = 'DATETIME') or (u = 'TIMESTAMP') then
      Kind := fkDateTime
  else if u = 'DATE' then
      Kind := fkDate
  else if u = 'TIME' then
      Kind := fkTime
  else if (u = 'GUID') or (u = 'UUID') then
      Kind := fkGuid
  else if u = 'TEXT' then
      { Unbounded text: the memo path, not a fixed char field. }
      Kind := fkString
  else if (u = 'STRING') or (u = 'VARCHAR') or (u = 'CHAR') then
    begin
      Kind := fkString;
      Size_ := 64;
    end
  else if (u = 'BLOB') or (u = 'BYTES') then
      Kind := fkBytes
  else
      Result := False;
end;

{ -------------------------------------------------------------- predicate tree }

{ The comparison operators, in one place: the column form and the constant form
  must accept exactly the same set, or `1 = 1` and `id = 1` would disagree about
  what a legal operator is. }
function Op_Of(const Text_: string; out Op: TZDB2CompareOp): Boolean;
begin
  Result := True;
  Op := coEq;
  if Text_ = '=' then
      Op := coEq
  else if (Text_ = '<>') or (Text_ = '!=') then
      Op := coNe
  else if Text_ = '<' then
      Op := coLt
  else if Text_ = '<=' then
      Op := coLe
  else if Text_ = '>' then
      Op := coGt
  else if Text_ = '>=' then
      Op := coGe
  else
      Result := False;
end;

function Holds(C: Integer; Op: TZDB2CompareOp): Boolean;
begin
  case Op of
    coEq: Result := C = 0;
    coNe: Result := C <> 0;
    coLt: Result := C < 0;
    coLe: Result := C <= 0;
    coGt: Result := C > 0;
  else
      Result := C >= 0;
  end;
end;

{ SQL's three valued logic, reduced to what a filter needs: a comparison with a
  NULL operand is UNKNOWN, and UNKNOWN never passes a WHERE - the same rule the
  index already follows, so WHERE and Seek cannot disagree. The type itself is
  declared up with the compare operators, because the runner's methods name it. }

function Truth_And(const A, B: TSQLTruth): TSQLTruth;
begin
  if (A = tqFalse) or (B = tqFalse) then
      Result := tqFalse
  else if (A = tqUnknown) or (B = tqUnknown) then
      Result := tqUnknown
  else
      Result := tqTrue;
end;

function Truth_Or(const A, B: TSQLTruth): TSQLTruth;
begin
  if (A = tqTrue) or (B = tqTrue) then
      Result := tqTrue
  else if (A = tqUnknown) or (B = tqUnknown) then
      Result := tqUnknown
  else
      Result := tqFalse;
end;

function Truth_Not(const A: TSQLTruth): TSQLTruth;
begin
  case A of
    tqTrue: Result := tqFalse;
    tqFalse: Result := tqTrue;
  else
      Result := tqUnknown;
  end;
end;

{ LIKE with % and _ only, matched against the stored text exactly as it is
  stored. No ESCAPE clause: the pattern is a value, so a backslash stays a
  backslash. Case is not folded, which is the same rule ZDB2CompareKeys uses for
  '=', because LIKE and '=' must not disagree about two strings. }
function Like_Match(const Text_, Pattern_: string): Boolean;
var
  ti, pi, star, mark: Integer;
begin
  ti := 1;
  pi := 1;
  star := 0;
  mark := 0;
  while ti <= Length(Text_) do
    begin
      if (pi <= Length(Pattern_)) and
        ((Pattern_[pi] = '_') or (Pattern_[pi] = Text_[ti])) then
        begin
          Inc(ti);
          Inc(pi);
        end
      else if (pi <= Length(Pattern_)) and (Pattern_[pi] = '%') then
        begin
          star := pi;
          mark := ti;
          Inc(pi);
        end
      else if star > 0 then
        begin
          pi := star + 1;
          Inc(mark);
          ti := mark;
        end
      else
        begin
          Result := False;
          exit;
        end;
    end;
  while (pi <= Length(Pattern_)) and (Pattern_[pi] = '%') do
      Inc(pi);
  Result := pi > Length(Pattern_);
end;

{ A value read in boolean position: TRUE/FALSE pass through, a number is true when
  it is not zero, text is true when it is not empty, and NULL stays UNKNOWN. That
  is the rule Mysql follows, and it is what makes a bare expression in WHEN - or
  in WHERE - mean something instead of being a parse error. }
function Value_Truth(const V: Variant): TSQLTruth;
begin
  Result := tqUnknown;
  if ZDB2IsNullValue(V) then
      exit;
  case VarType(V) of
    varBoolean:
        if V then
            Result := tqTrue
        else
            Result := tqFalse;
    varSmallint, varInteger, varSingle, varDouble, varCurrency, varShortInt,
    varByte, varWord, varLongWord, varInt64, varUInt64:
        if V <> 0 then
            Result := tqTrue
        else
            Result := tqFalse;
  else
    if Length(VarToStr(V)) > 0 then
        Result := tqTrue
    else
        Result := tqFalse;
  end;
end;

function TZDB2SQLRunner.Eval_Node(const Ex: TSQLExprArray; Idx: Integer;
  const Vals: TZDB2ValueArray): TSQLTruth;
var
  e: TSQLExpr;
  v, w: Variant;
  c: Integer;
  i: Integer;
  hit, has_null: Boolean;
  tv: TSQLTruth;
begin
  Result := tqUnknown;
  if (Idx < 0) or (Idx >= Length(Ex)) then
      exit;
  e := Ex[Idx];
  case e.Kind of
    exConst:
        if e.Const_Value then
            Result := tqTrue
        else
            Result := tqFalse;
    exNot:
        Result := Truth_Not(Eval_Node(Ex, e.A, Vals));
    exAnd:
        Result := Truth_And(Eval_Node(Ex, e.A, Vals), Eval_Node(Ex, e.B, Vals));
    exOr:
        Result := Truth_Or(Eval_Node(Ex, e.A, Vals), Eval_Node(Ex, e.B, Vals));
    exIsNull:
      begin
        v := Null;
        if (e.Col >= 0) and (e.Col < Length(Vals)) then
            v := Vals[e.Col];
        if ZDB2IsNullValue(v) <> e.Negate then
            Result := tqTrue
        else
            Result := tqFalse;
      end;
    exIn:
      begin
        v := Null;
        if (e.Col >= 0) and (e.Col < Length(Vals)) then
            v := Vals[e.Col];
        if ZDB2IsNullValue(v) then
            exit;
        hit := False;
        has_null := False;
        for i := 0 to Length(e.List) - 1 do
          begin
            if ZDB2IsNullValue(e.List[i]) then
                has_null := True
            else if ZDB2CompareKeys(v, e.List[i]) = 0 then
                hit := True;
          end;
        if hit then
            tv := tqTrue
        else if has_null then
            tv := tqUnknown
        else
            tv := tqFalse;
        if e.Negate then
            tv := Truth_Not(tv);
        Result := tv;
      end;
    exBetween:
      begin
        v := Null;
        if (e.Col >= 0) and (e.Col < Length(Vals)) then
            v := Vals[e.Col];
        if ZDB2IsNullValue(v) then
            exit;
        if ZDB2IsNullValue(e.Value) or ZDB2IsNullValue(e.Value2) then
            exit;
        tv := tqFalse;
        if (ZDB2CompareKeys(v, e.Value) >= 0) and
          (ZDB2CompareKeys(v, e.Value2) <= 0) then
            tv := tqTrue;
        if e.Negate then
            tv := Truth_Not(tv);
        Result := tv;
      end;
    exLike:
      begin
        v := Null;
        if (e.Col >= 0) and (e.Col < Length(Vals)) then
            v := Vals[e.Col];
        if ZDB2IsNullValue(v) then
            exit;
        if Like_Match(VarToStr(v), VarToStr(e.Value)) <> e.Negate then
            Result := tqTrue
        else
            Result := tqFalse;
      end;
    exCmp:
      begin
        v := Null;
        if (e.Col >= 0) and (e.Col < Length(Vals)) then
            v := Vals[e.Col];
        if ZDB2IsNullValue(v) or ZDB2IsNullValue(e.Value) then
            exit;
        c := ZDB2CompareKeys(v, e.Value);
        case e.Op of
          coEq: tv := tqFalse;
          coNe: tv := tqFalse;
          coLt: tv := tqFalse;
          coLe: tv := tqFalse;
          coGt: tv := tqFalse;
        else
            tv := tqFalse;
        end;
        if Holds(c, e.Op) then
            tv := tqTrue;
        Result := tv;
      end;
    exColCmp:
      begin
        { Column against column inside the same row. Only JOIN ... USING builds
          this node: the parser never has to parse "a = b" where both sides are
          columns, so the shape stays out of the grammar and lives here. }
        v := Null;
        w := Null;
        if (e.Col >= 0) and (e.Col < Length(Vals)) then
            v := Vals[e.Col];
        if (e.B >= 0) and (e.B < Length(Vals)) then
            w := Vals[e.B];
        if ZDB2IsNullValue(v) or ZDB2IsNullValue(w) then
            exit;
        if Holds(ZDB2CompareKeys(v, w), e.Op) then
            Result := tqTrue
        else
            Result := tqFalse;
      end;
    exScalarCmp:
      begin
        Eval_Scalar(e.A, Vals, v);
        Eval_Scalar(e.B, Vals, w);
        if Scalar_Null(v) or Scalar_Null(w) then
            exit;
        if Holds(ZDB2CompareKeys(v, w), e.Op) then
            Result := tqTrue
        else
            Result := tqFalse;
      end;
    exScalarIsNull:
      begin
        Eval_Scalar(e.A, Vals, v);
        if Scalar_Null(v) <> e.Negate then
            Result := tqTrue
        else
            Result := tqFalse;
      end;
    exScalarBool:
      begin
        Eval_Scalar(e.A, Vals, v);
        Result := Value_Truth(v);
      end;
  end;
end;

function TZDB2SQLRunner.Eval_Where(const Ex: TSQLExprArray;
  const Vals: TZDB2ValueArray): Boolean;
begin
  if Length(Ex) = 0 then
      Result := True
  else
      Result := Eval_Node(Ex, Length(Ex) - 1, Vals) = tqTrue;
end;

function TZDB2SQLRunner.Add_Node(var Ex: TSQLExprArray): Integer;
begin
  Result := Length(Ex);
  SetLength(Ex, Result + 1);
  Ex[Result].Kind := exConst;
  Ex[Result].Col := -1;
  Ex[Result].Op := coEq;
  Ex[Result].Value := Null;
  Ex[Result].Value2 := Null;
  SetLength(Ex[Result].List, 0);
  Ex[Result].Negate := False;
  Ex[Result].Const_Value := False;
  Ex[Result].A := -1;
  Ex[Result].B := -1;
end;

{ A hard ceiling on nesting: a filter written by a generator can be deep, and a
  recursive descent parser that never says "too deep" is a stack overflow waiting
  for the first hostile script. }
function TZDB2SQLRunner.Parse_Or(Info: TZDB2TableInfo; var Ex: TSQLExprArray;
  Depth: Integer; out Idx: Integer): Boolean;
var
  right, n: Integer;
begin
  Result := False;
  Idx := -1;
  if Depth > 32 then
      exit(Fail('WHERE is nested too deeply'));
  if not Parse_And(Info, Ex, Depth, Idx) then
      exit;
  while Take_Word('OR') do
    begin
      if not Parse_And(Info, Ex, Depth, right) then
          exit;
      n := Add_Node(Ex);
      Ex[n].Kind := exOr;
      Ex[n].A := Idx;
      Ex[n].B := right;
      Idx := n;
    end;
  Result := True;
end;

function TZDB2SQLRunner.Parse_And(Info: TZDB2TableInfo; var Ex: TSQLExprArray;
  Depth: Integer; out Idx: Integer): Boolean;
var
  right, n: Integer;
begin
  Result := False;
  Idx := -1;
  if not Parse_Not(Info, Ex, Depth, Idx) then
      exit;
  while Take_Word('AND') do
    begin
      if not Parse_Not(Info, Ex, Depth, right) then
          exit;
      n := Add_Node(Ex);
      Ex[n].Kind := exAnd;
      Ex[n].A := Idx;
      Ex[n].B := right;
      Idx := n;
    end;
  Result := True;
end;

function TZDB2SQLRunner.Parse_Not(Info: TZDB2TableInfo; var Ex: TSQLExprArray;
  Depth: Integer; out Idx: Integer): Boolean;
var
  inner, n: Integer;
begin
  Result := False;
  Idx := -1;
  if Take_Word('NOT') then
    begin
      if not Parse_Not(Info, Ex, Depth + 1, inner) then
          exit;
      n := Add_Node(Ex);
      Ex[n].Kind := exNot;
      Ex[n].A := inner;
      Idx := n;
      Result := True;
      exit;
    end;
  Result := Parse_Primary(Info, Ex, Depth, Idx);
end;

function TZDB2SQLRunner.Parse_Primary(Info: TZDB2TableInfo;
  var Ex: TSQLExprArray; Depth: Integer; out Idx: Integer): Boolean;
var
  n: Integer;
  subcols: TZDB2SQLNames;
  subrows: TZDB2SQLRows;
begin
  Result := False;
  Idx := -1;
  { EXISTS is decided before the bracket test: "EXISTS (SELECT ...)" has the shape
    of a function call, and the scalar path would look for a function named EXISTS.
    Nothing inside depends on the current row, so the answer is a constant. }
  if Peek_Word('EXISTS') then
    begin
      Take_Word('EXISTS');
      if not Expect_Symbol('(') then
          exit;
      if not Run_Subquery(subcols, subrows) then
          exit;
      if not Expect_Symbol(')') then
          exit;
      n := Add_Node(Ex);
      Ex[n].Kind := exConst;
      Ex[n].Const_Value := Length(subrows) > 0;
      Idx := n;
      Result := True;
      exit;
    end;
  { "(qty + 1) * 2 > 8" and "(id = 1) AND ..." both start with a bracket; only the
    first is an expression, and the token after the matching bracket says which. }
  if Paren_Starts_Scalar then
      exit(Parse_Scalar_Predicate(Ex, Idx));
  if Take_Symbol('(') then
    begin
      if not Parse_Or(Info, Ex, Depth + 1, Idx) then
          exit;
      if not Expect_Symbol(')') then
          exit;
      Result := True;
      exit;
    end;
  Result := Parse_Predicate(Info, Ex, Idx);
end;

function TZDB2SQLRunner.Parse_Value_List(var L: TSQLValueList): Boolean;
var
  v: Variant;
  is_null: Boolean;
  n: Integer;
begin
  Result := False;
  SetLength(L, 0);
  n := 0;
  repeat
    if not Take_Literal(v, is_null) then
        exit;
    SetLength(L, n + 1);
    if is_null then
        L[n] := Null
    else
        L[n] := v;
    Inc(n);
  until not Take_Symbol(',');
  Result := True;
end;

{ True when the term at the cursor cannot be read as "column <op> value": an
  arithmetic tail (price * qty > 100), a function call (UPPER(n) = 'A'), a bare
  expression (WHERE flag), or anything that does not start with a word. Those go
  through the scalar path; the plain forms keep the cheaper column comparison and
  the IS/IN/LIKE/BETWEEN grammar that has no scalar spelling. }
function TZDB2SQLRunner.Scalar_Predicate_Ahead: Boolean;
var
  t0, t1, t2: TZDB2SQLToken;
  w: string;
  op: TZDB2CompareOp;
begin
  Result := True;
  if (FPos < 0) or (FPos >= Length(FTokens)) then
      exit;
  t0 := FTokens[FPos];
  { "WHERE 1 = 1" is a comparison of two constants and is decided once, but
    "WHERE 0" is a bare value in boolean position and has no right side. }
  if t0.Kind = tkNumber then
    begin
      if FPos + 1 < Length(FTokens) then
        begin
          t1 := FTokens[FPos + 1];
          if t1.Kind = tkSymbol then
            begin
              Result := not Op_Of(t1.Text, op);
              exit;
            end;
        end;
      exit;
    end;
  if t0.Kind <> tkWord then
      exit;
  { EXISTS carries its own bracket and is never a value, so it never takes the
    scalar path even though the next token is "(". }
  if UpperCase(t0.Text) = 'EXISTS' then
      exit(False);
  if FPos + 1 >= Length(FTokens) then
      exit(False);
  t1 := FTokens[FPos + 1];
  if t1.Kind = tkSymbol then
    begin
      if Op_Of(t1.Text, op) then
        begin
          { col = value keeps the column path, but col = id or col = qty * 2 has
            no literal on the right and can only be read as a scalar comparison.
            Leaving it to the column path would make "WHERE n = 2 * id + 1" an
            "unexpected *" instead of a filter. }
          if FPos + 2 >= Length(FTokens) then
              exit(False);
          t2 := FTokens[FPos + 2];
          if t2.Kind = tkWord then
            begin
              w := UpperCase(t2.Text);
              exit(not ((w = 'NULL') or (w = 'TRUE') or (w = 'FALSE')));
            end;
          if t2.Kind = tkSymbol then
              exit(t2.Text = '(');
          { A number or a string is a plain value only if nothing is done to it:
            "n = 1" stays on the column path, "n = 2 * id + 1" does not. }
          if FPos + 3 >= Length(FTokens) then
              exit(False);
          t2 := FTokens[FPos + 3];
          if t2.Kind <> tkSymbol then
              exit(False);
          exit((t2.Text = '*') or (t2.Text = '/') or (t2.Text = '+') or
            (t2.Text = '-') or (t2.Text = '%') or (t2.Text = '||'));
        end;
      Result := (t1.Text = '(') or (t1.Text = '*') or (t1.Text = '/') or
        (t1.Text = '+') or (t1.Text = '-') or (t1.Text = '%') or
        (t1.Text = '||') or (t1.Text = ')');
      exit;
    end;
  if t1.Kind = tkWord then
    begin
      w := UpperCase(t1.Text);
      Result := not ((w = 'IS') or (w = 'IN') or (w = 'LIKE') or
        (w = 'BETWEEN') or (w = 'NOT'));
      exit;
    end;
  { Nothing follows but the end of the statement: "WHERE qty" is a bare value in
    boolean position, and the column path has nothing to compare it with. }
  Result := t1.Kind = tkEnd;
end;

{ Is the parenthesised group at the cursor the left side of an arithmetic or
  comparison expression - (qty + 1) * 2 > 8 - rather than a nested condition -
  (id = 1) AND ... ? The two spellings start the same way and end differently, so
  the matching close bracket is found first and the token after it decides. Only
  an operator or a comparison routes to the scalar parser: AND/OR after ")" is the
  nested-condition form and stays where it was. }
function TZDB2SQLRunner.Paren_Starts_Scalar: Boolean;
var
  i, depth: Integer;
  op: TZDB2CompareOp;
begin
  Result := False;
  if (FPos < 0) or (FPos >= Length(FTokens)) then
      exit;
  if (FTokens[FPos].Kind <> tkSymbol) or (FTokens[FPos].Text <> '(') then
      exit;
  depth := 0;
  i := FPos;
  while i < Length(FTokens) do
    begin
      if FTokens[i].Kind = tkSymbol then
        begin
          if FTokens[i].Text = '(' then
              Inc(depth)
          else if FTokens[i].Text = ')' then
            begin
              Dec(depth);
              if depth = 0 then
                begin
                  Inc(i);
                  if (i < Length(FTokens)) and (FTokens[i].Kind = tkSymbol) then
                      Result := (FTokens[i].Text = '*') or (FTokens[i].Text = '/') or
                        (FTokens[i].Text = '+') or (FTokens[i].Text = '-') or
                        (FTokens[i].Text = '%') or (FTokens[i].Text = '||') or
                        Op_Of(FTokens[i].Text, op);
                  exit;
                end;
            end;
        end;
      Inc(i);
    end;
end;

function TZDB2SQLRunner.Parse_Scalar_Predicate(var Ex: TSQLExprArray;
  out Idx: Integer): Boolean;
var
  a, b, n: Integer;
  t: TZDB2SQLToken;
  op: TZDB2CompareOp;
  neg: Boolean;
begin
  Result := False;
  Idx := -1;
  a := Parse_Scalar_Add;
  if a < 0 then
      exit;
  neg := False;
  if Peek_Word('IS') then
    begin
      Take_Word('IS');
      if Take_Word('NOT') then
          neg := True;
      if not Expect_Word('NULL') then
          exit;
      n := Add_Node(Ex);
      Ex[n].Kind := exScalarIsNull;
      Ex[n].A := a;
      Ex[n].Negate := neg;
      Idx := n;
      exit(True);
    end;
  t := Peek;
  if (t.Kind = tkSymbol) and Op_Of(t.Text, op) then
    begin
      Next_;
      b := Parse_Scalar_Add;
      if b < 0 then
          exit;
      n := Add_Node(Ex);
      Ex[n].Kind := exScalarCmp;
      Ex[n].A := a;
      Ex[n].B := b;
      Ex[n].Op := op;
      Idx := n;
      exit(True);
    end;
  { IN, LIKE and BETWEEN have no expression form here: they read a column and a
    value list or a pattern, and quietly accepting them would compare the wrong
    thing. Saying so is cheaper than a "unexpected word" two frames up. }
  if Peek_Word('LIKE') or Peek_Word('IN') or Peek_Word('BETWEEN') then
    begin
      FErr := 'LIKE, IN and BETWEEN take a column, not an expression; ' +
        'compare the expression with = or > instead';
      exit;
    end;
  n := Add_Node(Ex);
  Ex[n].Kind := exScalarBool;
  Ex[n].A := a;
  Idx := n;
  Result := True;
end;

function TZDB2SQLRunner.Parse_Predicate(Info: TZDB2TableInfo;
  var Ex: TSQLExprArray; out Idx: Integer): Boolean;
var
  t: TZDB2SQLToken;
  name_: string;
  n, c, i: Integer;
  v, v2: Variant;
  is_null: Boolean;
  list: TSQLValueList;
  neg: Boolean;
  subcols: TZDB2SQLNames;
  subrows: TZDB2SQLRows;
begin
  Result := False;
  Idx := -1;
  if Scalar_Predicate_Ahead then
      exit(Parse_Scalar_Predicate(Ex, Idx));
  if Paren_Starts_Scalar then
      exit(Parse_Scalar_Predicate(Ex, Idx));
  t := Peek;
  if t.Kind = tkNumber then
    begin
      { WHERE 1 = 1: both sides constant, decided once instead of per row. }
      v := Next_.Value;
      n := Add_Node(Ex);
      Ex[n].Kind := exConst;
      t := Next_;
      if (t.Kind <> tkSymbol) or (not Op_Of(t.Text, Ex[n].Op)) then
        begin
          FErr := 'expected a comparison but found "' + t.Text + '"';
          exit;
        end;
      if not Take_Literal(v2, is_null) then
          exit;
      if is_null then
        begin
          FErr := 'compare with NULL: use IS NULL or IS NOT NULL';
          exit;
        end;
      Ex[n].Const_Value := Holds(ZDB2CompareKeys(v, v2), Ex[n].Op);
      Idx := n;
      Result := True;
      exit;
    end;
  if t.Kind <> tkWord then
    begin
      FErr := 'expected a column name but found "' + t.Text + '"';
      exit;
    end;
  name_ := t.Text;
  c := Column_Index(Info, name_);
  if c < 0 then
    begin
      FErr := 'no column named "' + name_ + '"';
      exit;
    end;
  Take_Word(name_);
  n := Add_Node(Ex);
  Ex[n].Col := c;

  if Peek_Word('IS') then
    begin
      Take_Word('IS');
      Ex[n].Kind := exIsNull;
      if Take_Word('NOT') then
          Ex[n].Negate := True;
      if not Expect_Word('NULL') then
          exit;
      Idx := n;
      Result := True;
      exit;
    end;

  neg := False;
  if Peek_Word('NOT') then
    begin
      Take_Word('NOT');
      neg := True;
    end;

  if Peek_Word('IN') then
    begin
      Take_Word('IN');
      Ex[n].Kind := exIn;
      Ex[n].Negate := neg;
      if not Expect_Symbol('(') then
          exit;
      { "IN (1, 2, 3)" and "IN (SELECT id FROM t)" differ by one token. The
        subquery is run here, once, and its first column becomes the list, so the
        three-valued logic in the evaluator (NULL in the list makes a miss unknown)
        stays exactly the same for both spellings. }
      if Peek_Word('SELECT') then
        begin
          if not Run_Subquery(subcols, subrows) then
              exit;
          if Length(subcols) <> 1 then
            begin
              FErr := Format('IN (SELECT ...) needs one column but the subquery ' +
                'returns %d', [Length(subcols)]);
              exit;
            end;
          SetLength(list, Length(subrows));
          for i := 0 to Length(subrows) - 1 do
              list[i] := subrows[i][0];
        end
      else if not Parse_Value_List(list) then
          exit;
      if not Expect_Symbol(')') then
          exit;
      Ex[n].List := list;
      Idx := n;
      Result := True;
      exit;
    end;

  if Peek_Word('LIKE') then
    begin
      Take_Word('LIKE');
      Ex[n].Kind := exLike;
      Ex[n].Negate := neg;
      if not Take_Literal(v, is_null) then
          exit;
      if is_null then
        begin
          FErr := 'LIKE needs a pattern, not NULL';
          exit;
        end;
      Ex[n].Value := VarToStr(v);
      Idx := n;
      Result := True;
      exit;
    end;

  if Peek_Word('BETWEEN') then
    begin
      Take_Word('BETWEEN');
      Ex[n].Kind := exBetween;
      Ex[n].Negate := neg;
      if not Take_Literal(v, is_null) then
          exit;
      if is_null then
        begin
          FErr := 'BETWEEN needs a bound, not NULL';
          exit;
        end;
      Ex[n].Value := v;
      if not Expect_Word('AND') then
          exit;
      if not Take_Literal(v2, is_null) then
          exit;
      if is_null then
        begin
          FErr := 'BETWEEN needs a bound, not NULL';
          exit;
        end;
      Ex[n].Value2 := v2;
      Idx := n;
      Result := True;
      exit;
    end;

  if neg then
    begin
      FErr := 'expected IN, LIKE or BETWEEN after NOT';
      exit;
    end;

  Ex[n].Kind := exCmp;
  t := Next_;
  if (t.Kind <> tkSymbol) or (not Op_Of(t.Text, Ex[n].Op)) then
    begin
      FErr := 'expected a comparison but found "' + t.Text + '"';
      exit;
    end;
  if not Take_Literal(v, is_null) then
      exit;
  if is_null then
    begin
      { "= NULL" is unknown in SQL and therefore matches nothing; turning it into
        IS NULL silently is the classic way to get a report wrong. }
      FErr := 'compare with NULL: use IS NULL or IS NOT NULL';
      exit;
    end;
  Ex[n].Value := v;
  Idx := n;
  Result := True;
end;

function TZDB2SQLRunner.Parse_Expr_Tree(Info: TZDB2TableInfo;
  out Ex: TSQLExprArray): Boolean;
var
  idx: Integer;
begin
  SetLength(Ex, 0);
  Result := Parse_Or(Info, Ex, 0, idx);
  { WHERE may have added scalar nodes (price * qty > 100); they name columns too,
    and the table is open by the time a filter is parsed, so resolve them here. }
  if Result then
      Result := Resolve_Scalars(Info, True);
end;

function TZDB2SQLRunner.Row_Matches(const Ex: TSQLExprArray;
  const Vals: TZDB2ValueArray): Boolean;
begin
  Result := Eval_Where(Ex, Vals);
end;

function TZDB2SQLRunner.Collect_Targets(Tab: TZDB2Table;
  const Ex: TSQLExprArray; const Ord: TSQLOrderArray; NOrder, Offset, Limit: Integer;
  Limit_Set: Boolean; out Targets: TZDB2SQLTargetArray): Boolean;
var
  all_ids: TZDB2RowIDArray;
  buf, tmp: TZDB2SQLTargetArray;
  vals: TZDB2ValueArray;
  err: string;
  i, j, kk, width, lo, mid, hi, ii2, jj, nt: Integer;
  cc: Integer;
  ln, rn: Boolean;

  { NULL sorts after every value, DESC mirrors the whole order: the same rule the
    SELECT path uses, so one statement family cannot disagree with the other. }
  function Cmp_Target(const A, B: TZDB2SQLTarget): Integer;
  var
    k2: Integer;
    lv, rv: Variant;
  begin
    Result := 0;
    for k2 := 0 to NOrder - 1 do
      begin
        lv := A.Key[k2];
        rv := B.Key[k2];
        ln := ZDB2IsNullValue(lv);
        rn := ZDB2IsNullValue(rv);
        if ln and rn then
            continue;
        if ln then
            cc := 1
        else if rn then
            cc := -1
        else
            cc := ZDB2CompareKeys(lv, rv);
        if cc <> 0 then
          begin
            if Ord[k2].Desc then
                cc := -cc;
            Result := cc;
            exit;
          end;
      end;
  end;

begin
  Result := False;
  SetLength(Targets, 0);
  Tab.Get_IDs(all_ids, False);
  SetLength(buf, 0);
  nt := 0;
  for i := 0 to Length(all_ids) - 1 do
    begin
      if not Tab.Read(all_ids[i], vals, err) then
        begin
          Result := Fail('cannot read row: ' + err);
          exit;
        end;
      if not Row_Matches(Ex, vals) then
          continue;
      SetLength(buf, nt + 1);
      buf[nt].ID := all_ids[i];
      if NOrder > 0 then
        begin
          SetLength(buf[nt].Key, NOrder);
          for j := 0 to NOrder - 1 do
            if (Ord[j].Col >= 0) and (Ord[j].Col < Length(vals)) then
                buf[nt].Key[j] := vals[Ord[j].Col]
            else
                buf[nt].Key[j] := Null;
        end
      else
          SetLength(buf[nt].Key, 0);
      Inc(nt);
    end;

  if (NOrder > 0) and (nt > 1) then
    begin
      { Bottom up merge sort, for the same reason the SELECT path uses one: it is
        stable, and a stable sort is what makes "ORDER BY band LIMIT 10" repeatable
        when several rows share a band. }
      SetLength(tmp, nt);
      width := 1;
      while width < nt do
        begin
          lo := 0;
          while lo < nt do
            begin
              mid := lo + width;
              if mid > nt then
                  mid := nt;
              hi := lo + 2 * width;
              if hi > nt then
                  hi := nt;
              ii2 := lo;
              jj := mid;
              kk := lo;
              while (ii2 < mid) and (jj < hi) do
                begin
                  if Cmp_Target(buf[ii2], buf[jj]) <= 0 then
                    begin
                      tmp[kk] := buf[ii2];
                      Inc(ii2);
                    end
                  else
                    begin
                      tmp[kk] := buf[jj];
                      Inc(jj);
                    end;
                  Inc(kk);
                end;
              while ii2 < mid do
                begin
                  tmp[kk] := buf[ii2];
                  Inc(ii2);
                  Inc(kk);
                end;
              while jj < hi do
                begin
                  tmp[kk] := buf[jj];
                  Inc(jj);
                  Inc(kk);
                end;
              lo := hi;
            end;
          for kk := 0 to nt - 1 do
              buf[kk] := tmp[kk];
          width := width * 2;
        end;
    end;

  { OFFSET and LIMIT cut the ordered list, exactly as they cut a SELECT. }
  kk := 0;
  for i := 0 to nt - 1 do
    begin
      if i < Offset then
          continue;
      if Limit_Set and (kk >= Limit) then
          break;
      SetLength(Targets, kk + 1);
      Targets[kk] := buf[i];
      Inc(kk);
    end;
  Result := True;
end;

function TZDB2SQLRunner.Parse_Dml_Tail(const Info: TZDB2TableInfo;
  var Ord: TSQLOrderArray; out NOrder, Offset, Limit: Integer;
  out Limit_Set: Boolean): Boolean;
var
  name_: string;
  c: Integer;
begin
  Result := False;
  SetLength(Ord, 0);
  NOrder := 0;
  Offset := 0;
  Limit := 0;
  Limit_Set := False;

  { UPDATE and DELETE sort by columns of the table they change. A result alias
    means nothing here - there is no result - so this is the table column form
    only, and saying so beats accepting a name and ordering by nothing. }
  if Take_Word('ORDER') then
    begin
      if not Expect_Word('BY') then
          exit;
      repeat
        if not Expect_Name(name_) then
            exit;
        c := Column_Index(Info, name_);
        if c < 0 then
          begin
            Result := Fail('ORDER BY names the column "' + name_ +
              '", which the table does not have');
            exit;
          end;
        SetLength(Ord, NOrder + 1);
        Ord[NOrder].Col := c;
        Ord[NOrder].By_Output := False;
        Ord[NOrder].Desc := False;
        if Take_Word('DESC') then
            Ord[NOrder].Desc := True
        else
            Take_Word('ASC');
        Inc(NOrder);
      until not Take_Symbol(',');
    end;

  if Take_Word('LIMIT') then
    begin
      if Peek.Kind <> tkNumber then
        begin
          Result := Fail('expected a row count after LIMIT');
          exit;
        end;
      Limit := Next_.Value;
      Limit_Set := True;
      if Take_Symbol(',') then
        begin
          { LIMIT offset, count, the MySQL spelling. }
          Offset := Limit;
          if Peek.Kind <> tkNumber then
            begin
              Result := Fail('expected a row count after the comma in LIMIT');
              exit;
            end;
          Limit := Next_.Value;
        end
      else if Take_Word('OFFSET') then
        begin
          if Peek.Kind <> tkNumber then
            begin
              Result := Fail('expected a row count after OFFSET');
              exit;
            end;
          Offset := Next_.Value;
        end;
    end;

  { Whatever follows is left to Run, which already refuses a statement with a
    tail - including the semicolon it allows. }
  Result := True;
end;


{ ------------------------------------------------------------- statements }

{ Adds B to A and hands back the low 64 bits, computed in 32 bit halves so no
  intermediate can leave its type. Two's complement addition is exact modulo
  2^64, so the answer is the mathematically exact sum whenever that sum fits in
  Int64 - which is what SUM promises. The half-wise form is used instead of A + B
  because SUM has to keep working in a build that turns overflow checks on. }
procedure ZDB2_Int64_Add(const A, B: Int64; out R: Int64);
var
  alo, blo, slo: UInt64;
  shi: Int64;
begin
  alo := UInt64(A) and $FFFFFFFF;
  blo := UInt64(B) and $FFFFFFFF;
  slo := alo + blo;
  shi := (A shr 32) + (B shr 32) + Int64(slo shr 32);
  R := (shi shl 32) or Int64(slo and $FFFFFFFF);
end;

{ True for the variant types that carry a whole number. VarIsOrdinal is not used:
  it is not the same predicate in every RTL the engine is built with, and a
  varInt64 that slipped into the float path is exactly the bug this guards. }
function ZDB2_Variant_Is_Integer(const V: Variant): Boolean;
begin
  case VarType(V) of
    varSmallint, varInteger, varShortInt, varByte, varWord, varLongWord,
      varInt64, varUInt64: Result := True;
  else
      Result := False;
  end;
end;

{ TYPE [(size)] [NOT NULL] [NULL] [UNIQUE] [READONLY] [DEFAULT v]: everything in a
  column definition except the name. CREATE TABLE, ALTER TABLE ADD and ALTER TABLE
  MODIFY all end up here, so a new type or a new flag is written once. }
function TZDB2SQLRunner.Parse_Column_Type(var FD: TZDB2FieldDef): Boolean;
var
  tname: string;
  kind: TZDB2FieldKind;
  sz: Integer;
  default_v: Variant;
  is_null: Boolean;
begin
  Result := False;
  if not Expect_Name(tname) then
      exit;
  if not Type_Of_Name(tname, kind, sz) then
    begin
      Result := Fail('unknown column type "' + tname + '"');
      exit;
    end;
  FD.Kind := kind;
  FD.Size := sz;
  FD.Precision := 0;
  FD.Scale := 0;
  FD.Flags := [];
  FD.Default := Null;
  if kind = fkString then
    begin
      { STRING(32): the size is what makes it a fixed field instead of a memo. }
      if Take_Symbol('(') then
        begin
          if Peek.Kind <> tkNumber then
            begin
              Result := Fail('expected a size');
              exit;
            end;
          FD.Size := Next_.Value;
          if not Expect_Symbol(')') then
              exit;
        end;
    end;
  while True do
    begin
      if Take_Word('NOT') then
        begin
          if not Expect_Word('NULL') then
              exit;
          FD.Flags := FD.Flags + [ffRequired];
        end
      else if Take_Word('NULL') then
          { Explicitly optional: nothing to record, but it must be accepted. }
      else if Take_Word('UNIQUE') then
          FD.Flags := FD.Flags + [ffUnique]
      else if Take_Word('READONLY') then
          FD.Flags := FD.Flags + [ffReadOnly]
      else if Take_Word('DEFAULT') then
        begin
          if not Take_Literal(default_v, is_null) then
              exit;
          if not is_null then
              FD.Default := default_v;
        end
      else
          break;
    end;
  Result := True;
end;

{ name TYPE [(size)] [NOT NULL] [NULL] [UNIQUE] [READONLY] [DEFAULT v].
  One grammar for CREATE TABLE and ALTER TABLE ADD: two copies would drift the
  moment a type is added to one of them. }
function TZDB2SQLRunner.Parse_Column_Def(var FD: TZDB2FieldDef): Boolean;
var
  cname: string;
begin
  Result := False;
  if not Expect_Name(cname) then
      exit;
  FD.Name := Name_Bytes(cname);
  Result := Parse_Column_Type(FD);
end;

function TZDB2SQLRunner.Do_Create: Boolean;
var
  info: TZDB2TableInfo;
  tname: string;
  n: Integer;
  fd: TZDB2FieldDef;
  existing: TZDB2TableInfo;
  err: string;
begin
  Result := False;
  if not Expect_Word('TABLE') then
      exit;
  if not Expect_Name(tname) then
      exit;
  if FCat.Find(Name_Bytes(tname), existing, err) then
    begin
      Result := Fail('table "' + tname + '" already exists');
      exit;
    end;
  if not Expect_Symbol('(') then
      exit;

  info.TableID := 0;
  info.Name := Name_Bytes(tname);
  SetLength(info.Fields, 0);
  n := 0;
  repeat
    if not Parse_Column_Def(fd) then
        exit;
    SetLength(info.Fields, n + 1);
    info.Fields[n] := fd;
    Inc(n);
  until not Take_Symbol(',');
  if not Expect_Symbol(')') then
      exit;

  if not FCat.Allocate(info, info.TableID, err) then
    begin
      Result := Fail('cannot create table: ' + err);
      exit;
    end;
  FRes.Ok := True;
  FRes.Message := Format('table "%s" created with %d columns', [tname, n]);
  Result := True;
end;

function TZDB2SQLRunner.Do_Drop: Boolean;
var
  tname: string;
  info: TZDB2TableInfo;
  err: string;
begin
  Result := False;
  if not Expect_Word('TABLE') then
      exit;
  if not Expect_Name(tname) then
      exit;
  if not FCat.Find(Name_Bytes(tname), info, err) then
    begin
      { Dropping what is not there is the one case where saying nothing is worse
        than saying so: a script that drops a typo'd table must fail. }
      Result := Fail('no table named "' + tname + '"');
      exit;
    end;
  if not FCat.Drop(info.TableID, err) then
    begin
      Result := Fail('cannot drop table: ' + err);
      exit;
    end;
  { The handle pointed at the dropped database; forget it so a later CREATE with
    the same name gets a fresh one. }
  FTables.Forget(tname);
  FRes.Ok := True;
  FRes.Message := 'table "' + tname + '" dropped';
  Result := True;
end;

{ TRUNCATE [TABLE] t: every live row deleted, the table kept. Row by row through
  the same Delete the engine uses, so a truncate takes part in recovery and in the
  row counter exactly as a hand written DELETE does. }
function TZDB2SQLRunner.Do_Truncate: Boolean;
var
  tname: string;
  tab: TZDB2Table;
  info: TZDB2TableInfo;
  ids: TZDB2RowIDArray;
  n, i: Integer;
  err: string;
begin
  Result := False;
  Take_Word('TABLE');
  if not Expect_Name(tname) then
      exit;
  if not Open_Table(tname, tab, info) then
      exit;
  n := tab.Get_IDs(ids, False);
  for i := 0 to n - 1 do
    if not tab.Delete(ids[i], err) then
      begin
        Result := Fail('cannot truncate "' + tname + '": ' + err);
        exit;
      end;
  FRes.Ok := True;
  FRes.Affected := n;
  FRes.Message := Format('table "%s" truncated, %d row(s)', [tname, n]);
  Result := True;
end;

{ True when two definitions would build the same column. Used by MODIFY to skip a
  rebuild that would copy every row to reach the table it already has. }
function Field_Def_Same(const A, B: TZDB2FieldDef): Boolean;
var
  na, nb: Boolean;
begin
  na := ZDB2IsNullValue(A.Default);
  nb := ZDB2IsNullValue(B.Default);
  Result := (A.Name = B.Name) and (A.Kind = B.Kind) and (A.Size = B.Size) and
    (A.Precision = B.Precision) and (A.Scale = B.Scale) and
    ((A.Flags - [ffRequired, ffUnique, ffReadOnly]) =
    (B.Flags - [ffRequired, ffUnique, ffReadOnly])) and
    ((ffRequired in A.Flags) = (ffRequired in B.Flags)) and
    ((ffUnique in A.Flags) = (ffUnique in B.Flags)) and
    ((ffReadOnly in A.Flags) = (ffReadOnly in B.Flags)) and
    (na = nb) and (na or (VarToStr(A.Default) = VarToStr(B.Default)));
end;

{ ALTER TABLE t ADD [COLUMN] c TYPE ... | DROP [COLUMN] c |
  MODIFY [COLUMN] c TYPE ... | ALTER [COLUMN] c TYPE ... |
  RENAME [COLUMN] a TO b | RENAME TO t2.

  Two kinds of change live here and they are ordered differently on purpose:

  * a shape change (ADD/DROP/MODIFY) rewrites every row into a new schema, in a scratch
    folder next to the table, and only then parks the old files, moves the new ones
    in and writes the catalog blob. Between the move and the blob write the old
    rows sit in "<dir>.alter_old" - that copy is what makes the window recoverable,
    so it is removed only after the blob is committed.
  * a name change (RENAME COLUMN / RENAME TO) touches the blob only. No row
    contains a column name, and the table id - which names the files - never
    changes, so there is nothing else to rewrite. }
function TZDB2SQLRunner.Do_Alter: Boolean;
var
  tname, verb, cname, cname2: string;
  info, new_info: TZDB2TableInfo;
  fd: TZDB2FieldDef;
  map: TZDB2Alter_Column_Map;
  park, err: string;
  copied, i, n, ci: Integer;
  rebuild: Boolean;
begin
  Result := False;
  if not Expect_Word('TABLE') then
      exit;
  if not Expect_Name(tname) then
      exit;
  if not FCat.Find(Name_Bytes(tname), info, err) then
    begin
      Result := Fail('no table named "' + tname + '"');
      exit;
    end;
  if not Expect_Name(verb) then
      exit;

  { A copy of the fields, not a share: the definition being built must not touch
    the one already loaded from the catalog, or a refused ALTER would leave the
    session cache describing a table that does not exist. }
  new_info := info;
  SetLength(new_info.Fields, Length(info.Fields));
  for i := 0 to Length(info.Fields) - 1 do
      new_info.Fields[i] := info.Fields[i];
  SetLength(map, 0);
  rebuild := False;
  copied := 0;

  if SameText(verb, 'ADD') then
    begin
      Take_Word('COLUMN');
      if not Parse_Column_Def(fd) then
          exit;
      n := Length(info.Fields);
      if ZDB2FieldIndexByName(info.Fields, fd.Name) >= 0 then
        begin
          Result := Fail('column "' + ZDB2FieldNameText(fd) + '" already exists');
          exit;
        end;
      if n >= ZDB2MaxFieldCount then
        begin
          Result := Fail(Format('a table cannot have more than %d columns',
            [ZDB2MaxFieldCount]));
          exit;
        end;
      { Every existing row would have to hold a value for a NOT NULL column that has
        no default, and there is nothing honest to put there. Saying so beats
        filling zeroes that nobody asked for. }
      if (ffRequired in fd.Flags) and ZDB2IsNullValue(fd.Default) then
        begin
          Result := Fail('cannot add NOT NULL column "' + ZDB2FieldNameText(fd) +
            '" without a DEFAULT: the existing rows have no value for it');
          exit;
        end;
      SetLength(new_info.Fields, n + 1);
      new_info.Fields[n] := fd;
      SetLength(map, n + 1);
      for i := 0 to n - 1 do
          map[i] := i;
      map[n] := -1;
      rebuild := True;
    end
  else if SameText(verb, 'DROP') then
    begin
      Take_Word('COLUMN');
      if not Expect_Name(cname) then
          exit;
      ci := Column_Index(info, cname);
      if ci < 0 then
        begin
          Result := Fail('no column named "' + cname + '"');
          exit;
        end;
      n := Length(info.Fields);
      if n <= 1 then
        begin
          Result := Fail('cannot drop the last column of "' + tname + '"');
          exit;
        end;
      SetLength(new_info.Fields, n - 1);
      SetLength(map, n - 1);
      for i := 0 to n - 1 do
        if i < ci then
          begin
            new_info.Fields[i] := info.Fields[i];
            map[i] := i;
          end
        else if i > ci then
          begin
            new_info.Fields[i - 1] := info.Fields[i];
            map[i - 1] := i;
          end;
      rebuild := True;
    end
  else if SameText(verb, 'RENAME') then
    begin
      if Take_Word('COLUMN') then
        begin
          if not Expect_Name(cname) then
              exit;
          if not Expect_Word('TO') then
              exit;
          if not Expect_Name(cname2) then
              exit;
          ci := Column_Index(info, cname);
          if ci < 0 then
            begin
              Result := Fail('no column named "' + cname + '"');
              exit;
            end;
          i := Column_Index(info, cname2);
          if (i >= 0) and (i <> ci) then
            begin
              Result := Fail('column "' + cname2 + '" already exists');
              exit;
            end;
          new_info.Fields[ci].Name := Name_Bytes(cname2);
        end
      else
        begin
          if not Expect_Word('TO') then
              exit;
          if not Expect_Name(cname2) then
              exit;
          if SameText(cname2, tname) then
            begin
              Result := Fail('the table is already called "' + cname2 + '"');
              exit;
            end;
          new_info.Name := Name_Bytes(cname2);
        end;
    end
  else if SameText(verb, 'MODIFY') or SameText(verb, 'ALTER') then
    begin
      { Two spellings of one operation: MySQL writes MODIFY [COLUMN] c TYPE ... and PG
        writes ALTER [COLUMN] c TYPE .... Neither changes the name - RENAME COLUMN is
        the statement for that - and both end at the same table rebuild. }
      Take_Word('COLUMN');
      if not Expect_Name(cname) then
          exit;
      ci := Column_Index(info, cname);
      if ci < 0 then
        begin
          Result := Fail('no column named "' + cname + '"');
          exit;
        end;
      if SameText(verb, 'ALTER') then
        begin
          if not Expect_Word('TYPE') then
              exit;
        end
      else if (FPos + 1 < Length(FTokens)) and SameText(Peek.Text, cname) and
        (FTokens[FPos + 1].Kind = tkWord) then
          { MODIFY c c TYPE ...: the name repeated in front of the type is accepted, so
            a definition pasted out of a CREATE TABLE parses as written. The token after
            it has to be a word as well, or a column that happens to be called "int"
            would swallow its own type. }
          Next_;
      if not Parse_Column_Type(fd) then
          exit;
      fd.Name := info.Fields[ci].Name;
      if Field_Def_Same(info.Fields[ci], fd) then
          { Nothing to convert: reporting a rebuild of n rows that wrote the same table
            back would be a lie about what happened. }
          FRes.Message := Format('column "%s" already has that definition, nothing rebuilt',
            [cname])
      else
        begin
          new_info.Fields[ci] := fd;
          { Identity map: the row shape does not change, the values are re-encoded into
            the new type by the same encoder every INSERT uses, so a value that does not
            fit is refused there and the old table survives. }
          SetLength(map, Length(info.Fields));
          for i := 0 to Length(map) - 1 do
              map[i] := i;
          rebuild := True;
        end;
    end
  else
    begin
      Result := Fail('ALTER TABLE takes ADD, DROP, MODIFY, ALTER or RENAME, not "' +
        verb + '"');
      exit;
    end;

  if rebuild then
    begin
      { The cached handle holds the file the rebuild is about to move, so it is
        closed first. Forget is also what a later statement needs: a stale handle
        would keep answering with the old schema. }
      FTables.Forget(tname);
      if not ZDB2Alter_Table(FCat.Dir, info, new_info, map, park, copied, err) then
        begin
          Result := Fail('cannot alter table "' + tname + '": ' + err);
          exit;
        end;
    end;

  if not FCat.Rewrite_Schema(info.TableID, new_info, err) then
    begin
      Result := Fail('the rows were rebuilt but the definition could not be ' +
        'written: ' + err + '; the previous rows are still in "' + park + '"');
      exit;
    end;

  if rebuild then
    begin
      if not ZDB2Alter_Discard_Park(park, err) then
          { Committed, so this is housekeeping: report it as the message, not as a
            failure that would make a caller retry a completed ALTER. }
          FRes.Message := 'altered, but ' + err;
    end;
  FTables.Forget(tname);
  FTables.Forget(cname2);

  FRes.Ok := True;
  FRes.Affected := copied;
  if rebuild then
      FRes.Message := Format('table "%s" altered, %d row(s) rebuilt', [tname, copied])
  else if Length(FRes.Message) = 0 then
      FRes.Message := Format('table "%s" altered', [tname]);
  Result := True;
end;

function TZDB2SQLRunner.Do_Insert: Boolean;
var
  tname: string;
  tab: TZDB2Table;
  info: TZDB2TableInfo;
  cols: array of Integer;
  ncol, i, ci, rid_count: Integer;
  vals: TZDB2ValueArray;
  { One tuple per VALUES row, kept until the whole list has parsed. }
  tuples: array of TZDB2ValueArray;
  nrows, bad, inserted: Integer;
  bad_err: string;
  v: Variant;
  is_null: Boolean;
  rowid: Int64;
  err: string;
  name_: string;
begin
  Result := False;
  if not Expect_Word('INTO') then
      exit;
  if not Expect_Name(tname) then
      exit;
  if not Open_Table(tname, tab, info) then
      exit;
  try
    SetLength(cols, 0);
    ncol := 0;
    if Take_Symbol('(') then
      begin
        repeat
          if not Expect_Name(name_) then
              exit;
          ci := Column_Index(info, name_);
          if ci < 0 then
            begin
              Result := Fail(Unknown_Column_Msg(info, name_));
              exit;
            end;
          SetLength(cols, ncol + 1);
          cols[ncol] := ci;
          Inc(ncol);
        until not Take_Symbol(',');
        if not Expect_Symbol(')') then
            exit;
      end
    else
      begin
        SetLength(cols, Length(info.Fields));
        for i := 0 to Length(info.Fields) - 1 do
            cols[i] := i;
        ncol := Length(info.Fields);
      end;

    { INSERT ... SELECT: the select runs first and its rows are materialised, so
      reading and writing the same table is well defined and a failing insert
      cannot leave a half read cursor behind. }
    if Take_Word('SELECT') then
      begin
        Result := Insert_From_Select(tab, info, cols, ncol);
        exit;
      end;
    if not Expect_Word('VALUES') then
        exit;
    { INSERT ... VALUES (...), (...), (...): a bulk load is one statement in MySQL
      and in PostgreSQL, and a migration that has to spell one INSERT per row pays
      the parse and the commit once per row instead of once per batch. Every tuple
      is parsed before anything is written, so a syntax error in the tenth tuple
      cannot leave nine rows behind. }
    SetLength(tuples, 0);
    nrows := 0;
    repeat
      if not Expect_Symbol('(') then
          exit;
      SetLength(vals, Length(info.Fields));
      for i := 0 to Length(vals) - 1 do
          vals[i] := Null;
      i := 0;
      repeat
        if not Take_Literal(v, is_null) then
            exit;
        if i >= ncol then
          begin
            Result := Fail('more values than columns');
            exit;
          end;
        { A NULL literal stays NULL: the row layer then applies the column default,
          which is exactly what omitting a column means. }
        vals[cols[i]] := v;
        Inc(i);
      until not Take_Symbol(',');
      if not Expect_Symbol(')') then
          exit;
      if i <> ncol then
        begin
          Result := Fail(Format('%d values for %d columns', [i, ncol]));
          exit;
        end;
      SetLength(tuples, nrows + 1);
      tuples[nrows] := vals;
      Inc(nrows);
    until not Take_Symbol(',');

    if nrows = 1 then
      begin
        if not tab.Insert(tuples[0], rowid, err) then
          begin
            Result := Fail('insert failed: ' + err);
            exit;
          end;
        tab.Flush;
        FRes.Ok := True;
        FRes.Affected := 1;
        FRes.Message := 'one row inserted';
        Result := True;
        exit;
      end;

    { More than one tuple: the batch path is what the table layer built for a bulk
      load. End_Batch is always called, even after a failed tuple, because leaving
      the handle inside a batch would make every later statement on it fail. }
    bad := -1;
    bad_err := '';
    tab.Begin_Batch;
    for i := 0 to nrows - 1 do
      if not tab.Insert_Pending(tuples[i], err) then
        begin
          bad := i;
          bad_err := err;
          break;
        end;
    if not tab.End_Batch(inserted, err) then
      begin
        Result := Fail('insert failed: ' + err);
        exit;
      end;
    if bad >= 0 then
      begin
        Result := Fail(Format('insert stopped at row %d of %d: %s; %d row(s) were written',
          [bad + 1, nrows, bad_err, inserted]));
        exit;
      end;
    tab.Flush;
    FRes.Ok := True;
    FRes.Affected := inserted;
    FRes.Message := Format('%d row(s) inserted', [inserted]);
    Result := True;
  finally
    { The handle lives in the session cache; closing it here would defeat it. }
    Tab := nil;
  end;
end;

{ Copies the rows of a SELECT into the target table. FRes belongs to the
  statement, not to the select, so it is saved and put back around the inner
  call; the inner rows are copied out before that happens. }
function TZDB2SQLRunner.Insert_From_Select(Tab: TZDB2Table;
  Info: TZDB2TableInfo; const Cols: array of Integer;
  NCol: Integer): Boolean;
var
  saved_res: TZDB2SQLResult;
  saved_scalars: TSQLScalarArray;
  src: TZDB2SQLRows;
  vals: TZDB2ValueArray;
  i, j: Integer;
  err: string;
  rowid: Int64;
begin
  Result := False;
  saved_res := FRes;
  saved_scalars := FScalars;
  SetLength(src, 0);
  SetLength(FScalars, 0);
  try
    { Do_Select reports through FErr, not through FRes, so there is nothing to
      copy here: the failure text is already the statement's. }
    if Tokens_Have_Union then
      begin
        if not Do_Select_Union then
            exit;
      end
    else if not Do_Select then
        exit;
    src := FRes.Rows;
  finally
    FRes := saved_res;
    FScalars := saved_scalars;
  end;
  if Length(src) > 0 then
    if Length(src[0]) <> NCol then
      begin
        Result := Fail(Format('the select returns %d column(s) but %d target ' +
          'column(s) were named', [Length(src[0]), NCol]));
        exit;
      end;
  SetLength(vals, Length(Info.Fields));
  for i := 0 to Length(src) - 1 do
    begin
      for j := 0 to Length(vals) - 1 do
          vals[j] := Null;
      for j := 0 to NCol - 1 do
          vals[Cols[j]] := src[i][j];
      if not Tab.Insert(vals, rowid, err) then
        begin
          Result := Fail(Format('insert failed at row %d of the select: %s',
            [i + 1, err]));
          exit;
        end;
    end;
  Tab.Flush;
  FRes.Ok := True;
  FRes.Affected := Length(src);
  FRes.Message := Format('%d row(s) inserted from the select', [Length(src)]);
  Result := True;
end;

{ SHOW TABLES and SHOW COLUMNS FROM t: the two listings a person reaches for
  first when they open a database they did not create. }
function TZDB2SQLRunner.Do_Show: Boolean;
var
  what, tname, err: string;
  infos: TZDB2TableInfoArray;
  info: TZDB2TableInfo;
  tab: TZDB2Table;
  swap: TZDB2TableInfo;
  r: TZDB2SQLRow;
  i, j: Integer;

  function Kind_Text(const FD: TZDB2FieldDef): string;
  begin
    Result := ZDB2KindName(FD.Kind);
    if (FD.Kind = fkString) or (FD.Kind = fkBytes) then
        Result := Result + '(' + IntToStr(FD.Size) + ')';
  end;

begin
  Result := False;
  if not Expect_Name(what) then
      exit;
  if SameText(what, 'TABLES') then
    begin
      if not FCat.List(infos, err) then
        begin
          Result := Fail('cannot read the catalog: ' + err);
          exit;
        end;
      { Sorted by name: the catalog hands tables out in creation order, and a
        listing whose order depends on history is hard to diff between dumps. }
      for i := 0 to Length(infos) - 2 do
        for j := 0 to Length(infos) - 2 - i do
          if LowerCase(Name_Text(infos[j].Name)) >
            LowerCase(Name_Text(infos[j + 1].Name)) then
            begin
              swap := infos[j];
              infos[j] := infos[j + 1];
              infos[j + 1] := swap;
            end;
      FRes.Ok := True;
      FRes.Affected := 0;
      FRes.Message := Format('%d table(s)', [Length(infos)]);
      SetLength(FRes.Columns, 1);
      FRes.Columns[0] := 'table';
      SetLength(FRes.Rows, Length(infos));
      for i := 0 to Length(infos) - 1 do
        begin
          SetLength(r, 1);
          r[0] := Name_Text(infos[i].Name);
          FRes.Rows[i] := r;
        end;
      Result := True;
      exit;
    end;
  if SameText(what, 'COLUMNS') then
    begin
      if not Expect_Word('FROM') then
          exit;
      if not Expect_Name(tname) then
          exit;
      if not Open_Table(tname, tab, info) then
          exit;
      FRes.Ok := True;
      FRes.Affected := 0;
      FRes.Message := Format('%d column(s)', [Length(info.Fields)]);
      SetLength(FRes.Columns, 4);
      FRes.Columns[0] := 'name';
      FRes.Columns[1] := 'type';
      FRes.Columns[2] := 'null';
      FRes.Columns[3] := 'default';
      SetLength(FRes.Rows, Length(info.Fields));
      for i := 0 to Length(info.Fields) - 1 do
        begin
          SetLength(r, 4);
          r[0] := Name_Text(info.Fields[i].Name);
          r[1] := Kind_Text(info.Fields[i]);
          if ffRequired in info.Fields[i].Flags then
              r[2] := 'NO'
          else
              r[2] := 'YES';
          if ZDB2IsNullValue(info.Fields[i].Default) then
              r[3] := Null
          else
              r[3] := VarToStr(info.Fields[i].Default);
          FRes.Rows[i] := r;
        end;
      Result := True;
      exit;
    end;
  Result := Fail('SHOW knows TABLES and COLUMNS FROM <table>');
end;

function TZDB2SQLRunner.Parse_Agg_Name(const Name_: string;
  out Agg: TSQLAgg): Boolean;
begin
  Result := True;
  Agg := agNone;
  if SameText(Name_, 'COUNT') then
      Agg := agCountStar
  else if SameText(Name_, 'SUM') then
      Agg := agSum
  else if SameText(Name_, 'AVG') then
      Agg := agAvg
  else if SameText(Name_, 'MIN') then
      Agg := agMin
  else if SameText(Name_, 'MAX') then
      Agg := agMax
  else
      Result := False;
end;

{ ------------------------------------------------------------ scalar values }

function Scalar_Null(const V: Variant): Boolean;
var
  k: TVarType;
begin
  k := VarType(V);
  Result := (k = varNull) or (k = varEmpty);
end;

{ Integer-ness decides whether + - * stay exact. A Variant set of TVarType is a
  trap (the constants exceed 255), so the test is a case statement. }
function Scalar_Is_Int(const V: Variant): Boolean;
begin
  case VarType(V) of
    varSmallint, varInteger, varShortInt, varByte, varWord, varLongWord,
      varInt64: Result := True;
  else
    Result := False;
  end;
end;

function TZDB2SQLRunner.Add_Scalar(K: TSQLScalarKind): Integer;
begin
  Result := Length(FScalars);
  SetLength(FScalars, Result + 1);
  FScalars[Result].Kind := K;
  FScalars[Result].Name := '';
  FScalars[Result].Col := -1;
  FScalars[Result].Lit := Null;
  FScalars[Result].A := -1;
  FScalars[Result].B := -1;
  SetLength(FScalars[Result].Arg, 0);
end;

function TZDB2SQLRunner.Parse_Scalar_Primary: Integer;
var
  t: TZDB2SQLToken;
  name_, k: string;
  n, a, cnt: Integer;
  K2: TSQLScalarKind;
  subcols: TZDB2SQLNames;
  subrows: TZDB2SQLRows;
begin
  Result := -1;
  t := Peek;
  if (t.Kind = tkNumber) or (t.Kind = tkString) then
    begin
      t := Next_;
      Result := Add_Scalar(slLit);
      FScalars[Result].Lit := t.Value;
      exit;
    end;
  if t.Kind = tkWord then
    begin
      k := UpperCase(t.Text);
      if k = 'CASE' then
        begin
          Result := Parse_Scalar_Case;
          exit;
        end;
      if (k = 'NULL') or (k = 'TRUE') or (k = 'FALSE') then
        begin
          Next_;
          Result := Add_Scalar(slLit);
          if k = 'NULL' then
              FScalars[Result].Lit := Null
          else
              FScalars[Result].Lit := (k = 'TRUE');
          exit;
        end;
      Next_;
      name_ := t.Text;
      if Take_Symbol('(') then
        begin
          if k = 'UPPER' then
              K2 := slUpper
          else if k = 'LOWER' then
              K2 := slLower
          else if k = 'TRIM' then
              K2 := slTrim
          else if (k = 'LEN') or (k = 'LENGTH') then
              K2 := slLen
          else if k = 'ABS' then
              K2 := slAbs
          else if k = 'ROUND' then
              K2 := slRound
          else if (k = 'SUBSTR') or (k = 'SUBSTRING') then
              K2 := slSubstr
          else if (k = 'COALESCE') or (k = 'IFNULL') then
              K2 := slCoalesce
          else
            begin
              FErr := 'unknown function "' + name_ + '": the scalar functions are ' +
                'UPPER, LOWER, TRIM, LEN, ABS, ROUND, SUBSTR and COALESCE';
              exit;
            end;
          n := Add_Scalar(K2);
          cnt := 0;
          if not Peek_Symbol(')') then
            repeat
              a := Parse_Scalar_Add;
              if a < 0 then
                  exit;
              SetLength(FScalars[n].Arg, cnt + 1);
              FScalars[n].Arg[cnt] := a;
              Inc(cnt);
            until not Take_Symbol(',');
          if not Expect_Symbol(')') then
              exit;
          if (K2 = slCoalesce) and (cnt < 1) then
            begin
              FErr := 'COALESCE needs at least one argument';
              exit;
            end;
          if (K2 = slSubstr) and (cnt < 2) then
            begin
              FErr := 'SUBSTR needs a text and a start position';
              exit;
            end;
          if (K2 <> slCoalesce) and (K2 <> slSubstr) and (cnt <> 1) then
            begin
              FErr := 'that function takes exactly one argument';
              exit;
            end;
          Result := n;
          exit;
        end;
      { A bare name is a column; it is resolved once the table is open, because a
        projection is parsed before FROM. }
      Result := Add_Scalar(slCol);
      FScalars[Result].Name := name_;
      exit;
    end;
  if Take_Symbol('-') then
    begin
      a := Parse_Scalar_Primary;
      if a < 0 then
          exit;
      Result := Add_Scalar(slNeg);
      FScalars[Result].A := a;
      exit;
    end;
  if Take_Symbol('(') then
    begin
      { "(SELECT ...)" in value position: one column, at most one row; no row is
        NULL, which is what a scalar subquery means in every other engine. }
      if Peek_Word('SELECT') then
        begin
          if not Run_Subquery(subcols, subrows) then
              exit;
          if not Expect_Symbol(')') then
              exit;
          if Length(subcols) <> 1 then
            begin
              FErr := Format('a scalar subquery needs one column but this one ' +
                'returns %d', [Length(subcols)]);
              exit;
            end;
          if Length(subrows) > 1 then
            begin
              FErr := Format('a scalar subquery returned %d rows; it must return ' +
                'at most one', [Length(subrows)]);
              exit;
            end;
          Result := Add_Scalar(slLit);
          if Length(subrows) = 1 then
              FScalars[Result].Lit := subrows[0][0]
          else
              FScalars[Result].Lit := Null;
          exit;
        end;
      Result := Parse_Scalar_Add;
      if Result < 0 then
          exit;
      if not Expect_Symbol(')') then
          exit;
      exit;
    end;
  FErr := 'expected a value but found "' + t.Text + '"';
end;

{ A comparison between two scalar expressions. A bare scalar is returned as it
  is: in boolean position a number means "not zero" and text means "not empty",
  which is what CASE WHEN 1 and WHERE flag both rely on. }
function TZDB2SQLRunner.Parse_Scalar_Cond: Integer;
var
  a, b, n: Integer;
  t: TZDB2SQLToken;
  op: TZDB2CompareOp;
begin
  Result := -1;
  a := Parse_Scalar_Add;
  if a < 0 then
      exit;
  t := Peek;
  if (t.Kind = tkSymbol) and Op_Of(t.Text, op) then
    begin
      Next_;
      b := Parse_Scalar_Add;
      if b < 0 then
          exit;
      n := Add_Scalar(slCmp);
      FScalars[n].A := a;
      FScalars[n].B := b;
      FScalars[n].Op := op;
      Result := n;
      exit;
    end;
  Result := a;
end;

{ CASE [base] WHEN ... THEN ... [ELSE ...] END. The base form is rewritten here
  into the searched form (base = when-value), so evaluation has one shape and the
  base expression is evaluated once instead of once per branch. }
function TZDB2SQLRunner.Parse_Scalar_Case: Integer;
var
  n, base, w, v, cnt: Integer;
begin
  Result := -1;
  Next_;                              { CASE }
  n := Add_Scalar(slCase);
  base := -1;
  if not Peek_Word('WHEN') then
    begin
      base := Parse_Scalar_Add;
      if base < 0 then
          exit;
    end;
  cnt := 0;
  while Take_Word('WHEN') do
    begin
      if base >= 0 then
        begin
          w := Parse_Scalar_Add;
          if w < 0 then
              exit;
          v := Add_Scalar(slCmp);
          FScalars[v].A := base;
          FScalars[v].B := w;
          FScalars[v].Op := coEq;
          w := v;
        end
      else
        begin
          w := Parse_Scalar_Cond;
          if w < 0 then
              exit;
        end;
      if not Expect_Word('THEN') then
          exit;
      v := Parse_Scalar_Add;
      if v < 0 then
          exit;
      SetLength(FScalars[n].Arg, cnt + 2);
      FScalars[n].Arg[cnt] := w;
      FScalars[n].Arg[cnt + 1] := v;
      Inc(cnt, 2);
    end;
  if cnt = 0 then
    begin
      FErr := 'CASE needs at least one WHEN branch';
      exit;
    end;
  if Take_Word('ELSE') then
    begin
      v := Parse_Scalar_Add;
      if v < 0 then
          exit;
      FScalars[n].B := v;
    end;
  if not Expect_Word('END') then
      exit;
  Result := n;
end;

function TZDB2SQLRunner.Parse_Scalar_Mul: Integer;
var
  a, b: Integer;
  K2: TSQLScalarKind;
begin
  Result := Parse_Scalar_Primary;
  if Result < 0 then
      exit;
  while True do
    begin
      if Take_Symbol('*') then
          K2 := slMul
      else if Take_Symbol('/') then
          K2 := slDiv
      else if Take_Symbol('%') then
          K2 := slMod
      else
          break;
      b := Parse_Scalar_Primary;
      if b < 0 then
        begin
          Result := -1;
          exit;
        end;
      a := Add_Scalar(K2);
      FScalars[a].A := Result;
      FScalars[a].B := b;
      Result := a;
    end;
end;

function TZDB2SQLRunner.Parse_Scalar_Add: Integer;
var
  a, b: Integer;
  K2: TSQLScalarKind;
begin
  Result := Parse_Scalar_Mul;
  if Result < 0 then
      exit;
  while True do
    begin
      if Take_Symbol('+') then
          K2 := slAdd
      else if Take_Symbol('-') then
          K2 := slSub
      else if Take_Symbol('||') then
          K2 := slConcat
      else
          break;
      b := Parse_Scalar_Mul;
      if b < 0 then
        begin
          Result := -1;
          exit;
        end;
      a := Add_Scalar(K2);
      FScalars[a].A := Result;
      FScalars[a].B := b;
      Result := a;
    end;
end;

function TZDB2SQLRunner.Resolve_Scalars(const Info: TZDB2TableInfo;
  Allow_Columns: Boolean): Boolean;
var
  i, c: Integer;
begin
  Result := False;
  for i := 0 to Length(FScalars) - 1 do
    if FScalars[i].Kind = slCol then
      begin
        if not Allow_Columns then
          begin
            FErr := 'SELECT without FROM cannot name the column "' +
              FScalars[i].Name + '"';
            exit;
          end;
        c := Column_Index(Info, FScalars[i].Name);
        if c < 0 then
          begin
            FErr := 'no column named "' + FScalars[i].Name + '"';
            exit;
          end;
        FScalars[i].Col := c;
      end;
  Result := True;
end;

function TZDB2SQLRunner.Scalar_Same(A, B: Integer): Boolean;
var
  i: Integer;
  sa, sb: TSQLScalar;
begin
  Result := False;
  { A missing child is a fact about the node, not an absence of one: -1 = -1 means
    both trees have no child there, which a searched CASE depends on. }
  if (A < 0) and (B < 0) then
    begin
      Result := True;
      exit;
    end;
  if (A < 0) or (B < 0) then
      exit;
  if (A >= Length(FScalars)) or (B >= Length(FScalars)) then
      exit;
  if A = B then
    begin
      Result := True;
      exit;
    end;
  sa := FScalars[A];
  sb := FScalars[B];
  if sa.Kind <> sb.Kind then
      exit;
  case sa.Kind of
    slLit:
      begin
        { Null = Null is the identity being asked about here, not the SQL '='. }
        if Scalar_Null(sa.Lit) or Scalar_Null(sb.Lit) then
            Result := Scalar_Null(sa.Lit) and Scalar_Null(sb.Lit)
        else
            Result := VarToStr(sa.Lit) = VarToStr(sb.Lit);
      end;
    slCol:
      Result := (sa.Col >= 0) and (sa.Col = sb.Col);
    slCmp:
      Result := (sa.Op = sb.Op) and Scalar_Same(sa.A, sb.A) and Scalar_Same(sa.B, sb.B);
    slCase:
      begin
        Result := Scalar_Same(sa.A, sb.A) and Scalar_Same(sa.B, sb.B) and
          (Length(sa.Arg) = Length(sb.Arg)) and (Length(sa.Arg) mod 2 = 0);
        if Result then
          for i := 0 to Length(sa.Arg) - 1 do
            if not Scalar_Same(sa.Arg[i], sb.Arg[i]) then
              begin
                Result := False;
                break;
              end;
      end;
    slNeg:
      Result := Scalar_Same(sa.A, sb.A);
    slUpper, slLower, slTrim, slLen, slAbs, slRound:
      Result := Scalar_Same(sa.A, sb.A);
    slAdd, slSub, slMul, slDiv, slMod, slConcat:
      Result := Scalar_Same(sa.A, sb.A) and Scalar_Same(sa.B, sb.B);
    slSubstr:
      begin
        Result := (Length(sa.Arg) = Length(sb.Arg));
        if Result then
          for i := 0 to Length(sa.Arg) - 1 do
            if not Scalar_Same(sa.Arg[i], sb.Arg[i]) then
              begin
                Result := False;
                break;
              end;
      end;
    slCoalesce:
      begin
        Result := (Length(sa.Arg) = Length(sb.Arg));
        if Result then
          for i := 0 to Length(sa.Arg) - 1 do
            if not Scalar_Same(sa.Arg[i], sb.Arg[i]) then
              begin
                Result := False;
                break;
              end;
      end;
  else
    Result := False;
  end;
end;

function TZDB2SQLRunner.Group_Col_Of(Idx: Integer): Integer;
begin
  { A group key that is a plain column can be matched by a projection column; one
    that is an expression can only be matched by the same expression. }
  Result := -1;
  if (Idx >= 0) and (Idx < Length(FScalars)) then
    if FScalars[Idx].Kind = slCol then
        Result := FScalars[Idx].Col;
end;

procedure TZDB2SQLRunner.Eval_Scalar(Idx: Integer; const Vals: TZDB2ValueArray;
  out V: Variant);
var
  s: TSQLScalar;
  v1, v2: Variant;
  i1, i2: Int64;
  d1, d2: Double;
  t: string;
  n1, n2: Integer;
begin
  V := Null;
  if (Idx < 0) or (Idx >= Length(FScalars)) then
      exit;
  s := FScalars[Idx];
  case s.Kind of
    slLit: V := s.Lit;
    slCol:
      if (s.Col >= 0) and (s.Col < Length(Vals)) then
          V := Vals[s.Col];
    slNeg:
      begin
        Eval_Scalar(s.A, Vals, v1);
        if Scalar_Null(v1) then
            exit;
        if Scalar_Is_Int(v1) then
          begin
            i1 := v1;
            V := -i1;
          end
        else
          begin
            d1 := v1;
            V := -d1;
          end;
      end;
    slAdd, slSub, slMul, slDiv, slMod:
      begin
        Eval_Scalar(s.A, Vals, v1);
        Eval_Scalar(s.B, Vals, v2);
        if Scalar_Null(v1) or Scalar_Null(v2) then
            exit;
        if Scalar_Is_Int(v1) and Scalar_Is_Int(v2) and (s.Kind <> slDiv) then
          begin
            i1 := v1;
            i2 := v2;
            case s.Kind of
              slAdd: V := i1 + i2;
              slSub: V := i1 - i2;
              slMul: V := i1 * i2;
            else
              if i2 = 0 then
                  exit
              else
                  V := i1 mod i2;
            end;
            exit;
          end;
        d1 := v1;
        d2 := v2;
        case s.Kind of
          slAdd: V := d1 + d2;
          slSub: V := d1 - d2;
          slMul: V := d1 * d2;
          slDiv:
            if d2 = 0 then
                V := Null
            else
                V := d1 / d2;
        else
          if d2 = 0 then
              V := Null
          else
              V := d1 - Int(d1 / d2) * d2;
        end;
      end;
    slConcat:
      begin
        Eval_Scalar(s.A, Vals, v1);
        Eval_Scalar(s.B, Vals, v2);
        if Scalar_Null(v1) or Scalar_Null(v2) then
            exit;
        V := VarToStr(v1) + VarToStr(v2);
      end;
    slUpper, slLower, slTrim, slLen:
      begin
        Eval_Scalar(s.Arg[0], Vals, v1);
        if Scalar_Null(v1) then
            exit;
        t := VarToStr(v1);
        case s.Kind of
          slUpper: V := UpperCase(t);
          slLower: V := LowerCase(t);
          slTrim: V := Trim(t);
        else
          V := Length(t);
        end;
      end;
    slAbs, slRound:
      begin
        Eval_Scalar(s.Arg[0], Vals, v1);
        if Scalar_Null(v1) then
            exit;
        if s.Kind = slAbs then
          begin
            if Scalar_Is_Int(v1) then
              begin
                i1 := v1;
                if i1 < 0 then
                    V := -i1
                else
                    V := i1;
              end
            else
              begin
                d1 := v1;
                V := Abs(d1);
              end;
          end
        else
          begin
            d1 := v1;
            V := Int(d1 + 0.5);
            if d1 < 0 then
                V := Int(d1 - 0.5);
          end;
      end;
    slSubstr:
      begin
        Eval_Scalar(s.Arg[0], Vals, v1);
        Eval_Scalar(s.Arg[1], Vals, v2);
        if Scalar_Null(v1) or Scalar_Null(v2) then
            exit;
        t := VarToStr(v1);
        n1 := v2;
        if n1 < 1 then
            n1 := 1;
        if n1 > Length(t) then
            V := ''
        else if Length(s.Arg) >= 3 then
          begin
            Eval_Scalar(s.Arg[2], Vals, v1);
            if Scalar_Null(v1) then
                exit;
            n2 := v1;
            if n2 < 0 then
                n2 := 0;
            V := Copy(t, n1, n2);
          end
        else
            V := Copy(t, n1, Length(t));
      end;
    slCoalesce:
      for n1 := 0 to Length(s.Arg) - 1 do
        begin
          Eval_Scalar(s.Arg[n1], Vals, v1);
          if not Scalar_Null(v1) then
            begin
              V := v1;
              exit;
            end;
        end;
    slCmp:
      begin
        Eval_Scalar(s.A, Vals, v1);
        Eval_Scalar(s.B, Vals, v2);
        if Scalar_Null(v1) or Scalar_Null(v2) then
            exit;
        if Holds(ZDB2CompareKeys(v1, v2), s.Op) then
            V := True
        else
            V := False;
      end;
    slCase:
      begin
        { Pairs in Arg: (when, then). The first WHEN that is TRUE decides; a WHEN
          that is FALSE or UNKNOWN is skipped, exactly as SQL says. }
        n1 := 0;
        while n1 + 1 < Length(s.Arg) do
          begin
            Eval_Scalar(s.Arg[n1], Vals, v1);
            if Value_Truth(v1) = tqTrue then
              begin
                Eval_Scalar(s.Arg[n1 + 1], Vals, V);
                exit;
              end;
            Inc(n1, 2);
          end;
        if s.B >= 0 then
            Eval_Scalar(s.B, Vals, V)
        else
            V := Null;
      end;
  end;
end;
{ One projection item: a column, or COUNT/SUM/AVG/MIN/MAX over a column. Names
  are not resolved here: the projection is parsed before FROM, so the schema is
  not known yet. Resolution happens once the table is open, in one place. }
function TZDB2SQLRunner.Parse_Window_Item(out Item: TSQLProj;
  out Matched: Boolean): Boolean;
var
  fname: string;
  q0, qs, n, e: Integer;
  wk: TSQLWindowKind;
  ag: TSQLAgg;
  desc: Boolean;

  procedure Reset_Item;
  begin
    Item.Agg := agNone;
    Item.Col := -1;
    Item.Col_Name := '';
    Item.Name := '';
    Item.Alias := '';
    Item.Expr := -1;
    Item.Win := wkNone;
    Item.Win_Agg := agNone;
    Item.Win_Arg := -1;
    SetLength(Item.Win_Part, 0);
    SetLength(Item.Win_Ord, 0);
    SetLength(Item.Win_Desc, 0);
    Item.Win_Frame := False;
    Item.Win_FrameKind := frkRows;
    Item.Win_Lo := 0;
    Item.Win_Hi := 0;
  end;

  { One frame bound: UNBOUNDED PRECEDING / n PRECEDING / CURRENT ROW /
    n FOLLOWING / UNBOUNDED FOLLOWING, coded into a single Integer. }
  function Take_Frame_Bound(out B: Integer): Boolean;
  begin
    Result := False;
    B := 0;
    if Take_Word('UNBOUNDED') then
      begin
        if Take_Word('PRECEDING') then
            B := FRAME_UNBOUNDED_P
        else if Take_Word('FOLLOWING') then
            B := FRAME_UNBOUNDED_F
        else
          begin
            Result := Fail('expected PRECEDING or FOLLOWING after UNBOUNDED');
            exit;
          end;
        Result := True;
      end
    else if Take_Word('CURRENT') then
      begin
        if not Expect_Word('ROW') then
            exit;
        B := 0;
        Result := True;
      end
    else if Peek.Kind = tkNumber then
      begin
        B := Trunc(Double(Next_.Value));
        if B < 0 then
          begin
            Result := Fail('a frame offset cannot be negative');
            exit;
          end;
        { FRAME_UNBOUNDED_P/F are sentinels a million away from zero, so an offset
          that large would be mistaken for "unbounded" when the bounds are compared.
          An offset that big is a mistake anyway, and saying so beats a frame that
          quietly means something else. }
        if B > 999000 then
          begin
            Result := Fail('a frame offset cannot exceed 999000');
            exit;
          end;
        if Take_Word('PRECEDING') then
            B := -B
        else if not Take_Word('FOLLOWING') then
          begin
            Result := Fail('expected PRECEDING or FOLLOWING after a frame offset');
            exit;
          end;
        Result := True;
      end
    else
        Result := Fail('expected a frame bound after AND');
  end;

  { "not a window after all": the cursor and the scalar array go back exactly to
    where they were, so the ordinary projection grammar sees the same tokens. }
  procedure Undo;
  begin
    FPos := q0;
    SetLength(FScalars, qs);
    Reset_Item;
    Matched := False;
  end;

begin
  Result := True;
  Matched := False;
  Reset_Item;
  q0 := FPos;
  qs := Length(FScalars);
  if Peek.Kind <> tkWord then
      exit;
  fname := UpperCase(Peek.Text);
  if fname = 'ROW_NUMBER' then
      wk := wkRowNumber
  else if fname = 'RANK' then
      wk := wkRank
  else if fname = 'DENSE_RANK' then
      wk := wkDenseRank
  else if (fname = 'COUNT') or (fname = 'SUM') or (fname = 'AVG') or
    (fname = 'MIN') or (fname = 'MAX') then
      wk := wkAgg
  else
      exit;
  if fname = 'COUNT' then
      ag := agCount
  else if fname = 'SUM' then
      ag := agSum
  else if fname = 'AVG' then
      ag := agAvg
  else if fname = 'MIN' then
      ag := agMin
  else
      ag := agMax;
  { Only "name (" can start either form; anything else is an ordinary column. }
  if (q0 + 1 >= Length(FTokens)) or (FTokens[q0 + 1].Kind <> tkSymbol) or
    (FTokens[q0 + 1].Text <> '(') then
      exit;
  Next_;
  Take_Symbol('(');
  if wk = wkAgg then
    begin
      if Take_Symbol('*') then
        begin
          if ag <> agCount then
            begin
              Result := Fail('only COUNT takes * in a window');
              exit;
            end;
          Item.Win_Arg := -1;
        end
      else
        begin
          e := Parse_Scalar_Add;
          if e < 0 then
            begin
              Undo;
              exit;
            end;
          Item.Win_Arg := e;
        end;
    end;
  if not Take_Symbol(')') then
    begin
      Undo;
      exit;
    end;
  { The keyword that decides it: without OVER this was an ordinary call. }
  if not Peek_Word('OVER') then
    begin
      Undo;
      exit;
    end;
  Next_;
  if not Take_Symbol('(') then
    begin
      Result := Fail('expected "(" after OVER');
      exit;
    end;
  Matched := True;
  Item.Win := wk;
  if wk = wkAgg then
      Item.Win_Agg := ag;
  if Take_Word('PARTITION') then
    begin
      if not Expect_Word('BY') then
        begin
          Result := False;
          exit;
        end;
      repeat
        e := Parse_Scalar_Add;
        if e < 0 then
          begin
            Result := False;
            exit;
          end;
        n := Length(Item.Win_Part);
        SetLength(Item.Win_Part, n + 1);
        Item.Win_Part[n] := e;
      until not Take_Symbol(',');
    end;
  if Take_Word('ORDER') then
    begin
      if not Expect_Word('BY') then
        begin
          Result := False;
          exit;
        end;
      repeat
        e := Parse_Scalar_Add;
        if e < 0 then
          begin
            Result := False;
            exit;
          end;
        desc := False;
        if Take_Word('ASC') then
            desc := False
        else if Take_Word('DESC') then
            desc := True;
        n := Length(Item.Win_Ord);
        SetLength(Item.Win_Ord, n + 1);
        Item.Win_Ord[n] := e;
        SetLength(Item.Win_Desc, n + 1);
        Item.Win_Desc[n] := desc;
      until not Take_Symbol(',');
    end;
  { The frame. All three spellings share the bound syntax and differ only in what
    the numbers count: rows, distance on the ordering key, or peer groups. }
  if Peek_Word('ROWS') or Peek_Word('RANGE') or Peek_Word('GROUPS') then
    begin
      if Take_Word('ROWS') then
          Item.Win_FrameKind := frkRows
      else if Take_Word('RANGE') then
          Item.Win_FrameKind := frkRange
      else
        begin
          Take_Word('GROUPS');
          Item.Win_FrameKind := frkGroups;
        end;
      Item.Win_Frame := True;
      if Take_Word('BETWEEN') then
        begin
          { A failed bound already wrote the reason into FErr, but this function
            reported Result = True when it was entered: returning through a bare exit
            would hand the caller a half built window item and the real message would
            be replaced by whatever the leftover tokens caused next. }
          if not Take_Frame_Bound(Item.Win_Lo) then
            begin
              Result := False;
              exit;
            end;
          if not Expect_Word('AND') then
            begin
              Result := False;
              exit;
            end;
          if not Take_Frame_Bound(Item.Win_Hi) then
            begin
              Result := False;
              exit;
            end;
        end
      else
        begin
          { A single bound is the start of the frame and the end is the current
            row, the reading the standard and MySQL share: "ROWS 1 PRECEDING" is
            "between 1 preceding and current row". }
          if not Take_Frame_Bound(Item.Win_Lo) then
            begin
              Result := False;
              exit;
            end;
          Item.Win_Hi := 0;
        end;
      { A frame that starts after it ends would answer NULL for every row, and a
        silently empty window column is the kind of wrong answer nobody notices, so
        the impossible spellings are refused where they are written. }
      if Item.Win_Lo = FRAME_UNBOUNDED_F then
        begin
          Result := Fail('a frame cannot start at unbounded following');
          exit;
        end;
      if Item.Win_Hi = FRAME_UNBOUNDED_P then
        begin
          Result := Fail('a frame cannot end at unbounded preceding');
          exit;
        end;
      if Item.Win_Lo > Item.Win_Hi then
        begin
          Result := Fail('a frame cannot end before it starts');
          exit;
        end;
      if Length(Item.Win_Ord) = 0 then
        begin
          Result := Fail('a frame needs ORDER BY: without an order there is no ' +
            '"previous row"');
          exit;
        end;
      if (Item.Win_FrameKind = frkRange) and (Length(Item.Win_Ord) <> 1) then
        begin
          Result := Fail('a RANGE frame needs exactly one ORDER BY key: with several ' +
            'keys there is no distance to add up');
          exit;
        end;
    end;
  if (wk <> wkAgg) and Item.Win_Frame then
    begin
      Result := Fail('a frame applies to an aggregate window, not to ' + fname + '()');
      exit;
    end;
  if not Expect_Symbol(')') then
    begin
      Result := False;
      exit;
    end;
  if wk = wkAgg then
    begin
      if Item.Win_Arg < 0 then
          Item.Name := fname + '(*)'
      else if FScalars[Item.Win_Arg].Kind = slCol then
          Item.Name := fname + '(' + FScalars[Item.Win_Arg].Name + ')'
      else
          Item.Name := fname + '(...)';
    end
  else
      Item.Name := fname + '()';
end;

function TZDB2SQLRunner.Parse_Proj_Item(var Proj: TSQLProjArray;
  out Has_Agg: Boolean): Boolean;
var
  name_: string;
  agg: TSQLAgg;
  n, e, start_tok: Integer;
  item: TSQLProj;
  alias_: string;
  win_matched: Boolean;
  t: TZDB2SQLToken;

  { The text the item was written as, used as its output name when it is an
    expression and nobody gave it an alias. Rebuilt from the tokens because the
    lexer keeps no character offsets. }
  function Source_Text: string;
  var
    k: Integer;
    prev_word: Boolean;
  begin
    Result := '';
    prev_word := False;
    for k := start_tok to FPos - 1 do
      begin
        if FTokens[k].Kind = tkWord then
          begin
            if prev_word then
                Result := Result + ' ';
            Result := Result + FTokens[k].Text;
            prev_word := True;
          end
        else
          begin
            Result := Result + FTokens[k].Text;
            prev_word := False;
          end;
      end;
  end;

begin
  Result := False;
  { A window item is recognised before anything else: its argument may be a plain
    column or *, which the aggregate branch would otherwise claim. }
  if not Parse_Window_Item(item, win_matched) then
      exit;
  if win_matched then
    begin
      if Take_Word('AS') then
        begin
          if not Expect_Name(alias_) then
              exit;
          item.Alias := alias_;
        end
      else if (Peek.Kind = tkWord) and not (Peek_Word('FROM') or Peek_Word('WHERE') or
        Peek_Word('GROUP') or Peek_Word('ORDER') or Peek_Word('HAVING') or
        Peek_Word('LIMIT') or Peek_Word('OFFSET')) then
          item.Alias := Next_.Text;
      if item.Alias <> '' then
          item.Name := item.Alias;
      n := Length(Proj);
      SetLength(Proj, n + 1);
      Proj[n] := item;
      Result := True;
      exit;
    end;
  item.Agg := agNone;
  item.Col := -1;
  item.Col_Name := '';
  item.Name := '';
  item.Alias := '';
  item.Expr := -1;
  start_tok := FPos;
  { An aggregate is one of the five known names followed by '('; anything else is
    a scalar expression, which also covers a bare column. }
  if (Peek.Kind = tkWord) and (FPos + 1 < Length(FTokens)) and
    (FTokens[FPos + 1].Kind = tkSymbol) and (FTokens[FPos + 1].Text = '(') and
    Parse_Agg_Name(Peek.Text, agg) then
    begin
      name_ := Next_.Text;
      Take_Symbol('(');
      if agg = agCountStar then
        begin
          if Take_Symbol('*') then
              item.Agg := agCountStar
          else
            begin
              if not Expect_Name(name_) then
                  exit;
              item.Agg := agCount;
              item.Col_Name := name_;
            end;
        end
      else
        begin
          if not Expect_Name(name_) then
              exit;
          item.Agg := agg;
          item.Col_Name := name_;
        end;
      if not Expect_Symbol(')') then
          exit;
      Has_Agg := True;
    end
  else
    begin
      e := Parse_Scalar_Add;
      if e < 0 then
          exit;
      if FScalars[e].Kind = slCol then
        begin
          { A bare column keeps the old representation: the output name comes
            from the schema, and ORDER BY can still match it as a column. The
            node just built is the only one and nothing points at it. }
          item.Col_Name := FScalars[e].Name;
          SetLength(FScalars, e);
        end
      else
        begin
          item.Expr := e;
          { A CASE has no usable source text: the token walk glues a number to the
            word after it ("qty>3THEN"), which would show up as a column heading.
            MySQL calls the column after the expression; "case" is the honest short
            form here, and an alias overrides it anyway. }
          if FScalars[e].Kind = slCase then
              item.Name := 'case'
          else
              item.Name := Source_Text;
        end;
    end;  { An output name: AS x, or a bare x when the next word cannot start a clause.
    Both spellings are what a person types into a shell, and both are legal in
    MySQL and PostgreSQL. }
  if Take_Word('AS') then
    begin
      if not Expect_Name(alias_) then
          exit;
      item.Alias := alias_;
    end
  else if (Peek.Kind = tkWord) and not (Peek_Word('FROM') or Peek_Word('WHERE') or
    Peek_Word('GROUP') or Peek_Word('ORDER') or Peek_Word('HAVING') or
    Peek_Word('LIMIT') or Peek_Word('OFFSET')) then
    begin
      t := Next_;
      item.Alias := t.Text;
    end;
  n := Length(Proj);
  SetLength(Proj, n + 1);
  Proj[n] := item;
  Result := True;
end;

{ HAVING compares aggregates. The clause is a chain of comparisons joined by
  AND/OR, with AND binding tighter - the same precedence WHERE uses. It is
  deliberately not a full tree: no parentheses here, because a report filter that
  needs them can be written as a WHERE over a grouped view, and a half tree is
  worse than a clear limit. }
function TZDB2SQLRunner.Parse_Having(Info: TZDB2TableInfo;
  var H: TSQLHavingArray; Depth: Integer; out Idx: Integer): Boolean;
var
  fail_msg: string;
  depth_now, n, k: Integer;

  function Add_Node: Integer;
  begin
    Result := Length(H);
    SetLength(H, Result + 1);
    H[Result].Kind := hkAgg;
    H[Result].Agg := agNone;
    H[Result].Col := -1;
    H[Result].Op := coEq;
    H[Result].Value := Null;
    H[Result].A := -1;
    H[Result].B := -1;
  end;

  function Atom(out Root: Integer): Boolean;
  var
    name_: string;
    agg: TSQLAgg;
    c, n: Integer;
    tk: TZDB2SQLToken;
    v: Variant;
    is_null: Boolean;
  begin
    Result := False;
    Root := -1;
    if not Expect_Name(name_) then
        exit;
    if not Parse_Agg_Name(name_, agg) then
      begin
        fail_msg := 'HAVING can only compare COUNT, SUM, AVG, MIN or MAX';
        exit;
      end;
    if not Expect_Symbol('(') then
        exit;
    n := Add_Node;
    if Take_Symbol('*') then
      begin
        if agg <> agCountStar then
          begin
            fail_msg := 'only COUNT can take *';
            exit;
          end;
        H[n].Agg := agCountStar;
      end
    else
      begin
        if not Expect_Name(name_) then
            exit;
        c := Column_Index(Info, name_);
        if c < 0 then
          begin
            fail_msg := 'no column named "' + name_ + '"';
            exit;
          end;
        if agg = agCountStar then
            H[n].Agg := agCount
        else
            H[n].Agg := agg;
        H[n].Col := c;
      end;
    if not Expect_Symbol(')') then
        exit;
    tk := Next_;
    if (tk.Kind <> tkSymbol) or (not Op_Of(tk.Text, H[n].Op)) then
      begin
        fail_msg := 'expected a comparison but found "' + tk.Text + '"';
        exit;
      end;
    if not Take_Literal(v, is_null) then
        exit;
    if is_null then
      begin
        fail_msg := 'compare with NULL: use IS NULL or IS NOT NULL';
        exit;
      end;
    H[n].Value := v;
    Root := n;
    Result := True;
  end;

begin
  Result := False;
  Idx := -1;
  fail_msg := '';
  depth_now := Depth;
  if not Atom(Idx) then
    begin
      if FErr = '' then
          FErr := fail_msg;
      exit;
    end;
  while True do
    begin
      if Take_Word('AND') then
        begin
          if not Atom(n) then
            begin
              if FErr = '' then
                  FErr := fail_msg;
              exit;
            end;
          k := Add_Node;
          H[k].Kind := hkAnd;
          H[k].A := Idx;
          H[k].B := n;
          Idx := k;
        end
      else if Take_Word('OR') then
        begin
          if not Atom(n) then
            begin
              if FErr = '' then
                  FErr := fail_msg;
              exit;
            end;
          k := Add_Node;
          H[k].Kind := hkOr;
          H[k].A := Idx;
          H[k].B := n;
          Idx := k;
        end
      else
          break;
    end;
  Result := True;
end;

{ FROM is one table, a derived table, or a chain of joins over either. Every
  source is materialised into rows of a widened schema ("alias.column" per source
  column) before anything else runs, so projection, WHERE, GROUP BY, HAVING and
  ORDER BY keep working on one row shape and one column index space - the
  executor never learns that joins or derived tables exist.

  Two passes over the same token range: the first collects sources (and runs a
  derived table's SELECT once) and builds the widened schema, the second re-reads
  the identical text to parse each ON against that schema. ON cannot be parsed in
  the first pass because an index is only meaningful once the whole widened schema
  is laid out. }
function TZDB2SQLRunner.Parse_From_Clause(out Tab: TZDB2Table;
  out Info: TZDB2TableInfo; out Rows: TZDB2RowSet; out Joined: Boolean): Boolean;
const
  { A join is a nested loop over materialised sources, so its size is the product
    of the inputs. The cap keeps one missing ON from eating the machine: half a
    million rows of a wide schema is already tens of megabytes. }
  JOIN_MAX_ROWS = 500000;
type
  TJoinKind = (jkInner, jkLeft, jkRight, jkFull, jkCross);
var
  names_, aliases: TZDB2SQLNames;
  kinds: array of TJoinKind;
  ons: array of TSQLExprArray;
  tabs: array of TZDB2Table;
  infos: array of TZDB2TableInfo;
  src_cols: array of TZDB2SQLNames;
  src_using: array of TZDB2SQLNames;
  { NATURAL JOIN takes no condition text: the equal columns are the intersection of
    the two sides, decided while the schema is assembled. }
  src_natural: array of Boolean;
  cond_names: TZDB2SQLNames;
  has_eq, natural_: Boolean;
  src_rows: array of TZDB2RowSet;
  is_der: array of Boolean;
  offs, widths: array of Integer;
  schema_offs: array of Integer;
  { Where each source field really lands in a widened row. A USING column of a
    right source is not in the schema, so it moves to the tail of the row: the
    condition can still read it, and every schema index stays a row index. }
  map_off: array of array of Integer;
  { For the tail slots that stand for a merged USING column: the schema slot it
    fills when the left side is NULL (RIGHT and FULL joins). }
  pair_schema, pair_hidden: array of array of Integer;
  tail, c2, k2: Integer;
  q0, nsrc, s, i, j, c, tw, nn: Integer;
  rc, lc, hits, n2, root, cond, i2: Integer;
  nm, al: string;
  der: Boolean;
  info_tmp_cols: TZDB2SQLNames;
  info_tmp_rows: TZDB2RowSet;
  ids: TZDB2RowIDArray;
  sr, cur, nxt: TZDB2RowSet;
  t: TZDB2ValueArray;
  matched: Boolean;
  hit: array of Boolean;
  k: TJoinKind;
  err: string;

  function Is_Join_Word(const W: string): Boolean;
  begin
    Result := SameText(W, 'JOIN') or SameText(W, 'INNER') or SameText(W, 'LEFT') or
      SameText(W, 'RIGHT') or SameText(W, 'FULL') or SameText(W, 'CROSS') or
      SameText(W, 'OUTER') or SameText(W, 'NATURAL');
  end;

  { A word that ends a source list rather than naming an alias. Without this,
    "FROM a JOIN b" would read JOIN as the alias of a. }
  function Is_From_Tail(const W: string): Boolean;
  begin
    Result := Is_Join_Word(W) or SameText(W, 'ON') or SameText(W, 'USING') or
      SameText(W, 'WHERE') or SameText(W, 'GROUP') or SameText(W, 'ORDER') or
      SameText(W, 'HAVING') or SameText(W, 'LIMIT') or SameText(W, 'OFFSET') or
      SameText(W, 'UNION');
  end;

  function Take_Alias(const Def: string): string;
  begin
    Result := Def;
    if Peek_Word('AS') then
      begin
        Next_;
        if not Expect_Name(Result) then
            Result := Def;
      end
    else if (Peek.Kind = tkWord) and (not Is_From_Tail(Peek.Text)) then
        Result := Next_.Text;
  end;

  { Walks a balanced bracket group, cursor starting on its "(", without running
    anything: the second pass needs to step over a derived table it has already
    executed. }
  procedure Skip_Parens;
  var
    depth: Integer;
  begin
    depth := 0;
    while Peek.Kind <> tkEnd do
      begin
        if Peek.Kind = tkSymbol then
          begin
            if Peek.Text = '(' then
                Inc(depth)
            else if Peek.Text = ')' then
              begin
                Dec(depth);
                Next_;
                if depth <= 0 then
                    exit;
                continue;
              end;
          end;
        Next_;
      end;
  end;

  { One source: table name or a bracketed SELECT, then its alias. Execute=True
    runs the derived SELECT (once) and hands back its columns and rows;
    Execute=False only moves the cursor over the same tokens. }
  { A derived table whose body is a UNION has to be cut out of the statement's
    token array first: Do_Select_Union splits on depth-zero UNION up to the end of
    the array, and here the end is the closing bracket, not the end of the
    statement. The body is copied into a private array with its own tkEnd, run, and
    the cursor is put just past the bracket. }
  function Run_Union_Subquery(Open_Tok, Close_Tok: Integer;
    out Cols: TZDB2SQLNames; out Rows_: TZDB2SQLRows): Boolean;
  var
    temp, saved_tokens: TZDB2SQLTokenArray;
    saved_pos, z: Integer;
    saved_res: TZDB2SQLResult;
    saved_scalars: TSQLScalarArray;
  begin
    Result := False;
    SetLength(Cols, 0);
    SetLength(Rows_, 0);
    SetLength(temp, Close_Tok - Open_Tok + 1);
    for z := Open_Tok + 1 to Close_Tok - 1 do
        temp[z - Open_Tok - 1] := FTokens[z];
    temp[Close_Tok - Open_Tok - 1].Kind := tkEnd;
    saved_tokens := FTokens;
    saved_pos := FPos;
    saved_res := FRes;
    saved_scalars := FScalars;
    try
      FTokens := temp;
      FPos := 0;
      SetLength(FScalars, 0);
      if not Do_Select_Union then
          exit;
      Cols := FRes.Columns;
      Rows_ := FRes.Rows;
      Result := True;
    finally
      FTokens := saved_tokens;
      FPos := Close_Tok + 1;
      FRes := saved_res;
      FScalars := saved_scalars;
    end;
  end;

  function Take_Source(Execute: Boolean; out Is_Der: Boolean; out Name_: string;
    out Alias_: string; out Cols: TZDB2SQLNames; out Rows_: TZDB2RowSet): Boolean;
  var
    srows: TZDB2SQLRows;
    i2, j2, open_tok, close_tok, zz, dd2: Integer;
    has_union: Boolean;
  begin
    Result := False;
    Name_ := '';
    SetLength(Cols, 0);
    SetLength(Rows_, 0);
    Is_Der := Peek_Symbol('(');
    if Is_Der then
      begin
        if not Execute then
          begin
            Skip_Parens;
            Alias_ := Take_Alias('');
            { A derived table without an alias has no way to name its columns. }
            if Alias_ = '' then
              begin
                Result := Fail('a derived table needs an alias: FROM (SELECT ...) t');
                exit;
              end;
            Result := True;
            exit;
          end;
        open_tok := FPos;
        Take_Symbol('(');
        { Where does this derived table end? Needed only to tell a UNION body from a
          plain one, but the scan also proves the brackets balance. }
        close_tok := -1;
        dd2 := 0;
        for zz := FPos to Length(FTokens) - 1 do
          if FTokens[zz].Kind = tkSymbol then
            begin
              if FTokens[zz].Text = '(' then
                  Inc(dd2)
              else if FTokens[zz].Text = ')' then
                begin
                  if dd2 = 0 then
                    begin
                      close_tok := zz;
                      break;
                    end;
                  Dec(dd2);
                end;
            end;
        if close_tok < 0 then
          begin
            Result := Fail('unbalanced brackets in the FROM clause');
            exit;
          end;
        has_union := False;
        dd2 := 0;
        for zz := FPos to close_tok - 1 do
          if FTokens[zz].Kind = tkSymbol then
            begin
              if FTokens[zz].Text = '(' then
                  Inc(dd2)
              else if FTokens[zz].Text = ')' then
                  Dec(dd2);
            end
          else if (dd2 = 0) and (FTokens[zz].Kind = tkWord) and
            SameText(FTokens[zz].Text, 'UNION') then
              has_union := True;
        if has_union then
          begin
            if not Run_Union_Subquery(open_tok, close_tok, Cols, srows) then
                exit;
          end
        else
          begin
            if not Run_Subquery(Cols, srows) then
                exit;
            if not Expect_Symbol(')') then
                exit;
          end;
        SetLength(Rows_, Length(srows));
        for i2 := 0 to Length(srows) - 1 do
          begin
            SetLength(Rows_[i2], Length(srows[i2]));
            for j2 := 0 to Length(srows[i2]) - 1 do
                Rows_[i2][j2] := srows[i2][j2];
          end;
      end
    else if not Expect_Name(Name_) then
        exit;
    Alias_ := Take_Alias(Name_);
    if Is_Der and (Alias_ = '') then
      begin
        Result := Fail('a derived table needs an alias: FROM (SELECT ...) t');
        exit;
      end;
    Result := True;
  end;

  { One join marker: "JOIN", "INNER JOIN", "LEFT [OUTER] JOIN", "CROSS JOIN".
    Returns False when the next token is not a join at all. }
  function Take_Join_Marker(out Kind_: TJoinKind; out Natural_: Boolean): Boolean;
  begin
    Result := True;
    Natural_ := False;
    if Take_Word('NATURAL') then
      begin
        { NATURAL is not a join kind, it is a way of deciding the condition: the
          columns the two sides have in common. LEFT/RIGHT/FULL still apply, so the
          keyword stack is parsed exactly as without it. }
        Natural_ := True;
        if Take_Word('LEFT') then
          begin
            Kind_ := jkLeft;
            Take_Word('OUTER');
            if not Expect_Word('JOIN') then
                Result := False;
          end
        else if Take_Word('RIGHT') then
          begin
            Kind_ := jkRight;
            Take_Word('OUTER');
            if not Expect_Word('JOIN') then
                Result := False;
          end
        else if Take_Word('FULL') then
          begin
            Kind_ := jkFull;
            Take_Word('OUTER');
            if not Expect_Word('JOIN') then
                Result := False;
          end
        else if Take_Word('INNER') then
          begin
            Kind_ := jkInner;
            if not Expect_Word('JOIN') then
                Result := False;
          end
        else if Take_Word('CROSS') then
          begin
            Kind_ := jkCross;
            if not Expect_Word('JOIN') then
                Result := False;
          end
        else if Take_Word('JOIN') then
            Kind_ := jkInner
        else
            Result := False;
        exit;
      end;
    if Take_Word('JOIN') then
        Kind_ := jkInner
    else if Take_Word('INNER') then
      begin
        Kind_ := jkInner;
        if not Expect_Word('JOIN') then
            Result := False;
      end
    else if Take_Word('LEFT') then
      begin
        Kind_ := jkLeft;
        Take_Word('OUTER');
        if not Expect_Word('JOIN') then
            Result := False;
      end
    else if Take_Word('CROSS') then
      begin
        Kind_ := jkCross;
        if not Expect_Word('JOIN') then
            Result := False;
      end
    else if Take_Word('RIGHT') then
      begin
        { RIGHT and FULL are the mirror of LEFT: instead of extending the left row
          when nothing matches, the right row drives the loop and the left side is
          NULL-extended. Both sides of the widened row already exist at this point,
          so it is a loop order change, not a new execution shape. }
        Kind_ := jkRight;
        Take_Word('OUTER');
        if not Expect_Word('JOIN') then
            Result := False;
      end
    else if Take_Word('FULL') then
      begin
        Kind_ := jkFull;
        Take_Word('OUTER');
        if not Expect_Word('JOIN') then
            Result := False;
      end
    else
        Result := False;
  end;

  { "JOIN ... USING (col, ...)": the bracket group of names. Both passes call it -
    the first only to step over it, the second to build the equality condition. }
  function Take_Using_Names(out Cols: TZDB2SQLNames): Boolean;
  var
    n2: Integer;
  begin
    Result := False;
    SetLength(Cols, 0);
    if not Expect_Word('USING') then
        exit;
    if not Expect_Symbol('(') then
        exit;
    repeat
      n2 := Length(Cols);
      SetLength(Cols, n2 + 1);
      if not Expect_Name(Cols[n2]) then
          exit;
    until not Take_Symbol(',');
    Result := Expect_Symbol(')');
  end;

  function In_Using(const Cols: TZDB2SQLNames; const N_: string): Boolean;
  var
    n2: Integer;
  begin
    Result := False;
    for n2 := 0 to Length(Cols) - 1 do
      if SameText(Cols[n2], N_) then
          Result := True;
  end;

  procedure Push_Row(var A: TZDB2RowSet; var N: Integer;
    const R: TZDB2ValueArray);
  begin
    SetLength(A, N + 1);
    A[N] := R;
    Inc(N);
  end;

  { The last segment of a column name: "x.id" becomes "id". A derived table's
    columns are named by the SELECT's output, and that output may already be
    qualified when the inner query had a FROM alias - the outer alias replaces the
    old qualifier rather than nesting inside it ("y.id", not "y.x.id"). }
  function Bare_Column_Name(const N_: string): string;
  var
    p: Integer;
  begin
    Result := N_;
    p := Length(Result);
    while p > 0 do
      begin
        if Result[p] = '.' then
          begin
            Result := Copy(Result, p + 1, Length(Result));
            exit;
          end;
        Dec(p);
      end;
  end;

  { Pass 1 does not need the ON conditions, only the source list beyond them, so
    it walks them token by token: bracket depth keeps a subquery inside a
    condition from ending the skip early. }
  procedure Skip_Condition;
  var
    depth: Integer;
  begin
    depth := 0;
    while Peek.Kind <> tkEnd do
      begin
        if Peek.Kind = tkSymbol then
          begin
            if Peek.Text = '(' then
                Inc(depth)
            else if Peek.Text = ')' then
              begin
                if depth = 0 then
                    exit;
                Dec(depth);
              end;
          end
        else if (depth = 0) and (Peek.Kind = tkWord) then
          begin
            if Is_Join_Word(Peek.Text) or SameText(Peek.Text, 'WHERE') or
              SameText(Peek.Text, 'GROUP') or SameText(Peek.Text, 'ORDER') or
              SameText(Peek.Text, 'HAVING') or SameText(Peek.Text, 'LIMIT') or
              SameText(Peek.Text, 'OFFSET') or SameText(Peek.Text, 'UNION') then
                exit;
          end;
        Next_;
      end;
  end;
begin
  Result := False;
  SetLength(Rows, 0);
  Joined := False;
  Tab := nil;
  SetLength(Info.Fields, 0);
  q0 := FPos;

  { ------------------------------------------------------- pass 1: the sources }
  if not Take_Source(True, der, nm, al, info_tmp_cols, info_tmp_rows) then
      exit;
  SetLength(names_, 1);
  SetLength(aliases, 1);
  SetLength(kinds, 1);
  SetLength(is_der, 1);
  SetLength(src_natural, 1);
  src_natural[0] := False;
  SetLength(src_cols, 1);
  SetLength(src_rows, 1);
  names_[0] := nm;
  aliases[0] := al;
  is_der[0] := der;
  src_cols[0] := info_tmp_cols;
  src_rows[0] := info_tmp_rows;
  kinds[0] := jkInner;
  nsrc := 1;
  while True do
    begin
      if not Take_Join_Marker(k, natural_) then
          break;
      if not Take_Source(True, der, nm, al, info_tmp_cols, info_tmp_rows) then
          exit;
      SetLength(names_, nsrc + 1);
      SetLength(aliases, nsrc + 1);
      SetLength(kinds, nsrc + 1);
      SetLength(is_der, nsrc + 1);
      SetLength(src_natural, nsrc + 1);
      SetLength(src_cols, nsrc + 1);
      SetLength(src_rows, nsrc + 1);
      names_[nsrc] := nm;
      aliases[nsrc] := al;
      is_der[nsrc] := der;
      src_cols[nsrc] := info_tmp_cols;
      src_rows[nsrc] := info_tmp_rows;
      kinds[nsrc] := k;
      src_natural[nsrc] := natural_;
      Inc(nsrc);
      if natural_ and (k = jkCross) then
        begin
          Result := Fail('NATURAL CROSS JOIN is not a thing: write CROSS JOIN or ' +
            'NATURAL JOIN');
          exit;
        end;
      { The condition belongs to pass 2; here only the rest of the chain matters.
        USING is collected now because its columns decide the schema: a merged
        column appears once, so the assembly below has to know the list. A NATURAL
        join has no condition text at all - its columns are the intersection of the
        two sides, worked out while the schema is assembled. }
      if natural_ then
        begin
          if Peek_Word('ON') or Peek_Word('USING') then
            begin
              Result := Fail('a NATURAL JOIN carries no condition: drop ON or USING');
              exit;
            end;
        end
      else if k <> jkCross then
        begin
          if Peek_Word('USING') then
            begin
              if not Take_Using_Names(info_tmp_cols) then
                  exit;
              SetLength(src_using, nsrc);
              src_using[nsrc - 1] := Copy(info_tmp_cols, 0, Length(info_tmp_cols));
            end
          else if Take_Word('ON') then
              Skip_Condition;
        end;
    end;

  for i := 0 to nsrc - 1 do
    for j := i + 1 to nsrc - 1 do
      if SameText(aliases[i], aliases[j]) then
        begin
          Result := Fail('the name "' + aliases[j] + '" is used twice in the FROM clause');
          exit;
        end;

  if (nsrc = 1) and (not is_der[0]) then
    begin
      { One real table: the ordinary path. The alias is accepted and ignored, so a
        single-table query written with a join's shape still runs. }
      if not Open_Table(names_[0], Tab, Info) then
          exit;
      Result := True;
      exit;
    end;

  Joined := True;
  SetLength(tabs, nsrc);
  SetLength(infos, nsrc);
  SetLength(offs, nsrc);
  SetLength(widths, nsrc);
  SetLength(ons, nsrc);
  SetLength(src_using, nsrc);
  { src_natural is already nsrc long: pass 1 grew it while it collected the chain. }
  SetLength(src_natural, nsrc);
  SetLength(schema_offs, nsrc);
  tw := 0;
  for s := 0 to nsrc - 1 do
    begin
      if is_der[s] then
        begin
          { A derived table comes with its own schema: names from the SELECT, and a
            KIND of fkString because the values are already materialised as
            Variants and will never be encoded. }
          SetLength(infos[s].Fields, Length(src_cols[s]));
          for c := 0 to Length(src_cols[s]) - 1 do
            begin
              infos[s].Fields[c].Name := src_cols[s][c];
              infos[s].Fields[c].Kind := fkString;
              infos[s].Fields[c].Size := 0;
              infos[s].Fields[c].Precision := 0;
              infos[s].Fields[c].Scale := 0;
              infos[s].Fields[c].Default := Null;
              infos[s].Fields[c].Flags := [];
            end;
        end
      else if not Open_Table(names_[s], tabs[s], infos[s]) then
          exit;
      offs[s] := tw;
      widths[s] := Length(infos[s].Fields);
      { A NATURAL join equals on the columns the two sides share, so the list is the
        right source's names that the left schema already carries. Deciding it here
        is what makes the merge below possible: the loop that adds fields has to know
        which of them are merged before it starts. }
      if src_natural[s] and (s > 0) then
        begin
          SetLength(src_using[s], 0);
          for c := 0 to widths[s] - 1 do
            begin
              if In_Using(src_using[s], ZDB2FieldNameText(infos[s].Fields[c])) then
                  continue;
              hits := 0;
              for i2 := 0 to Length(Info.Fields) - 1 do
                if SameText(Bare_Column_Name(Name_Text(Info.Fields[i2].Name)),
                  ZDB2FieldNameText(infos[s].Fields[c])) then
                    Inc(hits);
              if hits > 0 then
                begin
                  n2 := Length(src_using[s]);
                  SetLength(src_using[s], n2 + 1);
                  src_using[s][n2] := ZDB2FieldNameText(infos[s].Fields[c]);
                end;
            end;
        end;
      schema_offs[s] := Length(Info.Fields);
      Inc(tw, widths[s]);
      for c := 0 to widths[s] - 1 do
        begin
          { A USING column is named once, by the left side: the right side's copy
            stays in the row (the condition needs it) but not in the schema, so
            "SELECT *" shows one column and a bare name cannot become ambiguous. }
          if s > 0 then
            if In_Using(src_using[s], ZDB2FieldNameText(infos[s].Fields[c])) then
                continue;
          SetLength(Info.Fields, Length(Info.Fields) + 1);
          Info.Fields[High(Info.Fields)] := infos[s].Fields[c];
          if is_der[s] then
              Info.Fields[High(Info.Fields)].Name :=
                aliases[s] + '.' + Bare_Column_Name(
                  ZDB2FieldNameText(infos[s].Fields[c]))
          else
              Info.Fields[High(Info.Fields)].Name :=
                aliases[s] + '.' + ZDB2FieldNameText(infos[s].Fields[c]);
        end;
    end;

  { Place the fields. Kept fields stay contiguous per source, which is what the
    schema assumes; USING copies go to the tail in the same order. }
  tail := Length(Info.Fields);
  SetLength(map_off, nsrc);
  SetLength(pair_schema, nsrc);
  SetLength(pair_hidden, nsrc);
  for s := 0 to nsrc - 1 do
    begin
      SetLength(map_off[s], widths[s]);
      SetLength(pair_schema[s], 0);
      SetLength(pair_hidden[s], 0);
      k2 := schema_offs[s];
      for c := 0 to widths[s] - 1 do
        if (s > 0) and In_Using(src_using[s], ZDB2FieldNameText(infos[s].Fields[c])) then
          begin
            map_off[s][c] := tail;
            Inc(tail);
            lc := -1;
            for c2 := 0 to schema_offs[s] - 1 do
              if SameText(Bare_Column_Name(Name_Text(Info.Fields[c2].Name)),
                ZDB2FieldNameText(infos[s].Fields[c])) then
                begin
                  lc := c2;
                  break;
                end;
            SetLength(pair_schema[s], Length(pair_schema[s]) + 1);
            pair_schema[s][High(pair_schema[s])] := lc;
            SetLength(pair_hidden[s], Length(pair_hidden[s]) + 1);
            pair_hidden[s][High(pair_hidden[s])] := map_off[s][c];
          end
        else
          begin
            map_off[s][c] := k2;
            Inc(k2);
          end;
    end;

  { -------------------------------------------------- pass 2: the ON conditions }
  FPos := q0;
  if not Take_Source(False, der, nm, al, info_tmp_cols, info_tmp_rows) then
      exit;
  for s := 1 to nsrc - 1 do
    begin
      if not Take_Join_Marker(k, natural_) then
        begin
          Result := Fail('the FROM clause changed while it was being read');
          exit;
        end;
      if not Take_Source(False, der, nm, al, info_tmp_cols, info_tmp_rows) then
          exit;
      if kinds[s] = jkCross then
          continue;
      { USING and NATURAL build the same thing - a chain of "left.a = right.a" -
        and differ only in where the column list came from: the text, or the
        intersection computed while the schema was assembled (which is why it must
        not be recomputed here). }
      has_eq := src_natural[s] or Peek_Word('USING');
      if has_eq then
        begin
          if src_natural[s] then
              cond_names := Copy(src_using[s], 0, Length(src_using[s]))
          else if not Take_Using_Names(cond_names) then
              exit;
          SetLength(ons[s], 0);
          root := -1;
          for i2 := 0 to Length(cond_names) - 1 do
            begin
              rc := -1;
              for c := 0 to widths[s] - 1 do
                if SameText(ZDB2FieldNameText(infos[s].Fields[c]), cond_names[i2]) then
                  begin
                    rc := c;
                    break;
                  end;
              if rc < 0 then
                begin
                  Result := Fail('no column named "' + cond_names[i2] +
                    '" in the joined source');
                  exit;
                end;
              lc := -1;
              hits := 0;
              for c := 0 to schema_offs[s] - 1 do
                if SameText(Bare_Column_Name(Name_Text(Info.Fields[c].Name)),
                  cond_names[i2]) then
                  begin
                    lc := c;
                    Inc(hits);
                  end;
              if hits = 0 then
                begin
                  Result := Fail('the join names a column the left side does not have: "' +
                    cond_names[i2] + '"');
                  exit;
                end;
              if hits > 1 then
                begin
                  Result := Fail('the join names a column that the left side has twice (' +
                    cond_names[i2] + '); write the condition with ON');
                  exit;
                end;
              cond := Add_Node(ons[s]);
              ons[s][cond].Kind := exColCmp;
              ons[s][cond].Col := lc;
              ons[s][cond].B := map_off[s][rc];
              ons[s][cond].Op := coEq;
              if root < 0 then
                  root := cond
              else
                begin
                  n2 := Add_Node(ons[s]);
                  ons[s][n2].Kind := exAnd;
                  ons[s][n2].A := root;
                  ons[s][n2].B := cond;
                  root := n2;
                end;
            end;
          continue;
        end;
      if not Expect_Word('ON') then
          exit;
      SetLength(ons[s], 0);
      if not Parse_Expr_Tree(Info, ons[s]) then
          exit;
    end;

  { ------------------------------------------------------- the nested loop join
    Sources are read fully into memory first: a nested loop over file reads would
    re-decode the inner table once per outer row, which is the one shape this
    engine must not have. Rows keep the full widened width throughout, so ON and
    WHERE evaluate on them with no per-row allocation or shifting.

    INNER and LEFT drive the loop from the accumulated left rows; RIGHT does the
    opposite and iterates the new source outside, NULL-extending the whole left
    block when nothing matches; FULL is the left-driven pass plus whatever right
    rows never matched, appended at the end. The widening is identical in every
    case - only which side gets NULLs and in what order the rows come out differs. }
  SetLength(cur, 1);
  SetLength(cur[0], tw);
  for c := 0 to tw - 1 do
      cur[0][c] := Null;
  for s := 0 to nsrc - 1 do
    begin
      SetLength(sr, 0);
      if is_der[s] then
          sr := src_rows[s]
      else
        begin
          tabs[s].Get_IDs(ids, False);
          SetLength(sr, Length(ids));
          for i := 0 to Length(ids) - 1 do
            begin
              if not tabs[s].Read(ids[i], sr[i], err) then
                begin
                  Result := Fail('cannot read row: ' + err);
                  exit;
                end;
            end;
        end;
      SetLength(nxt, 0);
      nn := 0;
      if (s = 0) or (kinds[s] in [jkInner, jkLeft, jkCross, jkFull]) then
        begin
          { Left-driven: every accumulated row is kept (LEFT/FULL) or kept only when
            it matches (INNER/CROSS). }
          SetLength(hit, Length(sr));
          for j := 0 to Length(sr) - 1 do
              hit[j] := False;
          for i := 0 to Length(cur) - 1 do
            begin
              matched := False;
              for j := 0 to Length(sr) - 1 do
                begin
                  t := Copy(cur[i], 0, tw);
                  for c := 0 to widths[s] - 1 do
                      t[map_off[s][c]] := sr[j][c];
                  if (s = 0) or (kinds[s] = jkCross) or Row_Matches(ons[s], t) then
                    begin
                      if nn >= JOIN_MAX_ROWS then
                        begin
                          Result := Fail(Format('the join produced more than %d rows',
                            [JOIN_MAX_ROWS]));
                          exit;
                        end;
                      Push_Row(nxt, nn, t);
                      matched := True;
                      hit[j] := True;
                    end;
                end;
              if (s > 0) and (kinds[s] in [jkLeft, jkFull]) and (not matched) then
                begin
                  { No match: the right side is NULL and the left row still exists.
                    That is the whole difference between INNER and LEFT. }
                  t := Copy(cur[i], 0, tw);
                  for c := 0 to widths[s] - 1 do
                      t[map_off[s][c]] := Null;
                  if nn >= JOIN_MAX_ROWS then
                    begin
                      Result := Fail(Format('the join produced more than %d rows',
                        [JOIN_MAX_ROWS]));
                      exit;
                    end;
                  Push_Row(nxt, nn, t);
                end;
            end;
          if (s > 0) and (kinds[s] = jkFull) then
            for j := 0 to Length(sr) - 1 do
              if not hit[j] then
                begin
                  { FULL keeps right rows that matched nothing, with the entire left
                    block NULL. They come after the left-driven rows. }
                  SetLength(t, tw);
                  for c := 0 to tw - 1 do
                      t[c] := Null;
                  for c := 0 to widths[s] - 1 do
                      t[map_off[s][c]] := sr[j][c];
                  { The merged column of a USING join is the left value, so a row whose
                    left side is NULL takes the right value instead. The condition has
                    already been evaluated on the unhealed row, so this only affects output. }
                  for c2 := 0 to Length(pair_schema[s]) - 1 do
                    if ZDB2IsNullValue(t[pair_schema[s][c2]]) then
                        t[pair_schema[s][c2]] := t[pair_hidden[s][c2]];
                  if nn >= JOIN_MAX_ROWS then
                    begin
                      Result := Fail(Format('the join produced more than %d rows',
                        [JOIN_MAX_ROWS]));
                      exit;
                    end;
                  Push_Row(nxt, nn, t);
                end;
        end
      else
        begin
          { RIGHT: the new source is the preserved side, so it drives the loop. }
          for j := 0 to Length(sr) - 1 do
            begin
              matched := False;
              for i := 0 to Length(cur) - 1 do
                begin
                  t := Copy(cur[i], 0, tw);
                  for c := 0 to widths[s] - 1 do
                      t[map_off[s][c]] := sr[j][c];
                  if Row_Matches(ons[s], t) then
                    begin
                      if nn >= JOIN_MAX_ROWS then
                        begin
                          Result := Fail(Format('the join produced more than %d rows',
                            [JOIN_MAX_ROWS]));
                          exit;
                        end;
                      Push_Row(nxt, nn, t);
                      matched := True;
                    end;
                end;
              if not matched then
                begin
                  SetLength(t, tw);
                  for c := 0 to tw - 1 do
                      t[c] := Null;
                  for c := 0 to widths[s] - 1 do
                      t[map_off[s][c]] := sr[j][c];
                  { The merged column of a USING join is the left value, so a row whose
                    left side is NULL takes the right value instead. The condition has
                    already been evaluated on the unhealed row, so this only affects output. }
                  for c2 := 0 to Length(pair_schema[s]) - 1 do
                    if ZDB2IsNullValue(t[pair_schema[s][c2]]) then
                        t[pair_schema[s][c2]] := t[pair_hidden[s][c2]];
                  if nn >= JOIN_MAX_ROWS then
                    begin
                      Result := Fail(Format('the join produced more than %d rows',
                        [JOIN_MAX_ROWS]));
                      exit;
                    end;
                  Push_Row(nxt, nn, t);
                end;
            end;
        end;
      cur := nxt;
    end;  Rows := cur;
  Result := True;
end;
function TZDB2SQLRunner.Do_Select: Boolean;
const
  GBUCKETS = 8192;
var
  tname, name_, err: string;
  tab: TZDB2Table;
  info, empty_info: TZDB2TableInfo;
  empty_vals: TZDB2ValueArray;
  proj: TSQLProjArray;
  nproj, i, c, p, q, k, n: Integer;
  star, distinct, has_agg, grouped: Boolean;
  ex: TSQLExprArray;
  having: TSQLHavingArray;
  n_having: Integer;
  group_cols: array of Integer;
  { The group key as expressions: GROUP BY price * qty is a key like any other, so
    the key is a scalar index and the column list above stays as the "which plain
    columns are grouped" view used by the projection check. }
  group_expr: array of Integer;
  ord_: TSQLOrderArray;
  norder: Integer;
  limit_, offset_: Integer;
  limit_set: Boolean;
  { How many filtered rows the statement can still use, or -1 when every row has
    to be read (ORDER BY, DISTINCT, GROUP BY, aggregate, window, join). }
  push_cap: Integer;
  ids: TZDB2RowIDArray;
  vals: TZDB2ValueArray;
  filt: array of TZDB2ValueArray;
  nfilt: Integer;
  gkey: array of string;
  gid: array of Integer;
  gfirst: array of Integer;
  gbucket: array of Integer;
  ngroup: Integer;
  cnt_: array of Integer;
  { SUM and AVG keep two accumulators per projection. Integer values stay in an
    Int64 while every value seen so far was an integer, so SUM over an INT64 column
    is exact past 2^53; a float value (or an Int64 overflow) switches that cell to
    the Double accumulator. AVG always divides at the end, as a Double. }
  sum_i: array of Int64;
  sum_f: array of Double;
  sum_int: array of Boolean;
  min_: array of Variant;
  max_: array of Variant;
  out_rows: array of TZDB2SQLRow;
  perm: array of TZDB2SQLRow;
  order_idx: array of Integer;
  agg_tmp: TSQLAgg;
  emitted, skipped, take_: Integer;
  seen: TStringList;
  is_new: Boolean;
  bad_agg: Boolean;
  joined: Boolean;
  join_rows: TZDB2RowSet;
  { Window results: one value per row per window projection, computed once over
    the filtered rows before anything is projected. }
  has_win: Boolean;
  win_vals: array of TZDB2ValueArray;
  win_key: array of TZDB2SQLNames;
  { Position of each row inside its partition, sorted by the window ORDER BY: the
    frame arithmetic counts rows, so it needs the row number, not the row index. }
  win_pos: array of array of Integer;
  pos2, cc2, j2: Integer;
  kk2: Double;
  wkey: string;
  wv: Variant;
  wk2: Integer;
  use_output_order: Boolean;
  hroot: Integer;
  g: Integer;
  t: TZDB2SQLToken;

  { A canonical text for one value, used only to hash group keys. Numbers are
    normalised so that 1 and 1.0 land in the same group, which is what '=' says. }
  function Value_Key(const V: Variant): string;
  begin
    if ZDB2IsNullValue(V) then
        Result := 'N'
    else if VarType(V) = varBoolean then
      begin
        if V then
            Result := 'B1'
        else
            Result := 'B0';
      end
    else if VarIsNumeric(V) then
        Result := 'F' + Format('%.17g', [Double(V)])
    else
        Result := 'S' + VarToStr(V);
  end;

  { Window ordering: NULL sorts last, DESC mirrors the whole term, exactly as
    ORDER BY does outside a window. }
  function Win_Cmp(P_, A, B: Integer): Integer;
  var
    k2, cc2: Integer;
    lv, rv: Variant;
    ln, rn: Boolean;
  begin
    Result := 0;
    for k2 := 0 to Length(proj[P_].Win_Ord) - 1 do
      begin
        Eval_Scalar(proj[P_].Win_Ord[k2], filt[A], lv);
        Eval_Scalar(proj[P_].Win_Ord[k2], filt[B], rv);
        ln := Scalar_Null(lv);
        rn := Scalar_Null(rv);
        if ln and rn then
            continue;
        if ln then
            cc2 := 1
        else if rn then
            cc2 := -1
        else
            cc2 := ZDB2CompareKeys(lv, rv);
        if cc2 <> 0 then
          begin
            if proj[P_].Win_Desc[k2] then
                cc2 := -cc2;
            Result := cc2;
            exit;
          end;
      end;
  end;

  { The numeric reading of a scalar, used by RANGE frames. Only a number carries a
    distance, so a non-numeric key is refused by the caller rather than ordered by
    a rule of our own invention. }
  function Win_Num(const V: Variant; out D: Double): Boolean;
  begin
    Result := False;
    D := 0;
    if ZDB2IsNullValue(V) then
        exit;
    if VarIsOrdinal(V) or VarIsFloat(V) then
      begin
        D := V;
        Result := True;
      end;
  end;

  function Win_Key_At(P_, I_: Integer; out D: Double): Boolean;
  var
    vv: Variant;
  begin
    Result := False;
    if Length(proj[P_].Win_Ord) = 0 then
        exit;
    Eval_Scalar(proj[P_].Win_Ord[0], filt[I_], vv);
    Result := Win_Num(vv, D);
  end;

  { One window value for one row. Deliberately O(n) per row: a window column is a
    reporting feature over a filtered set, and carrying a sort or a hash table per
    partition would triple the code for no gain at the sizes this engine targets. }
  function Win_Value(P_, I: Integer): Variant;
  var
    j2, k2, before_: Integer;
    cnt2: Integer;
    sum_i2: Int64;
    sum_f2: Double;
    is_int: Boolean;
    mn, mx, v: Variant;
    any: Boolean;
    dense: TStringList;
    ok: string;
    framed: Boolean;
    lo_p, hi_p, base2, part_n: Integer;
    by_pos, grp_at: array of Integer;
    p2, dir2, gi2, gl, gh: Integer;
    ki, si, lo_s, hi_s, kk: Double;
  begin
    Result := Null;
    if proj[P_].Win = wkRowNumber then
      begin
        before_ := 0;
        for j2 := 0 to nfilt - 1 do
          if (j2 <> I) and (win_key[P_][j2] = win_key[P_][I]) then
            begin
              k2 := Win_Cmp(P_, j2, I);
              { Ties are broken by row order, which is what makes ROW_NUMBER
                unique while RANK is allowed to repeat. }
              if (k2 < 0) or ((k2 = 0) and (j2 < I)) then
                  Inc(before_);
            end;
        Result := before_ + 1;
        exit;
      end;
    if proj[P_].Win = wkRank then
      begin
        before_ := 0;
        for j2 := 0 to nfilt - 1 do
          if (j2 <> I) and (win_key[P_][j2] = win_key[P_][I]) and
            (Win_Cmp(P_, j2, I) < 0) then
              Inc(before_);
        Result := before_ + 1;
        exit;
      end;
    if proj[P_].Win = wkDenseRank then
      begin
        dense := TStringList.Create;
        try
          dense.Sorted := True;
          dense.Duplicates := dupIgnore;
          for j2 := 0 to nfilt - 1 do
            if (j2 <> I) and (win_key[P_][j2] = win_key[P_][I]) and
              (Win_Cmp(P_, j2, I) < 0) then
              begin
                ok := '';
                for k2 := 0 to Length(proj[P_].Win_Ord) - 1 do
                  begin
                    Eval_Scalar(proj[P_].Win_Ord[k2], filt[j2], v);
                    ok := ok + Value_Key(v) + #1;
                  end;
                dense.Add(ok);
              end;
          Result := dense.Count + 1;
        finally
          dense.Free;
        end;
        exit;
      end;

    { Aggregate over a frame of the partition: the whole partition when there is
      neither ORDER BY nor a frame, the default RANGE ... CURRENT ROW (peers
      included) when ORDER BY is present, and the explicit ROWS frame otherwise. }
    framed := proj[P_].Win_Frame or (Length(proj[P_].Win_Ord) > 0);
    lo_p := 0;
    hi_p := 0;
    if framed then
      begin
        part_n := 0;
        for j2 := 0 to nfilt - 1 do
          if win_key[P_][j2] = win_key[P_][I] then
              Inc(part_n);
        base2 := win_pos[P_][I];
        if proj[P_].Win_Frame then
          begin
            { All three frame kinds are turned into a span of positions here, so the
              aggregate loop below keeps one comparison regardless of which kind of
              frame the statement asked for. }
            SetLength(by_pos, part_n);
            for j2 := 0 to nfilt - 1 do
              if win_key[P_][j2] = win_key[P_][I] then
                  by_pos[win_pos[P_][j2]] := j2;
            case proj[P_].Win_FrameKind of
              frkRows:
                begin
                  if proj[P_].Win_Lo = FRAME_UNBOUNDED_P then
                      lo_p := 0
                  else if proj[P_].Win_Lo = FRAME_UNBOUNDED_F then
                      lo_p := part_n
                  else
                      lo_p := base2 + proj[P_].Win_Lo;
                  if proj[P_].Win_Hi = FRAME_UNBOUNDED_F then
                      hi_p := part_n - 1
                  else if proj[P_].Win_Hi = FRAME_UNBOUNDED_P then
                      hi_p := 0
                  else
                      hi_p := base2 + proj[P_].Win_Hi;
                end;
              frkRange:
                begin
                  { RANGE counts distance on the ordering key, so the two ends are
                    values, not positions. Ascending and descending are handled by
                    putting the key on a "sort scale" (negated when descending), the
                    same trick Win_Cmp uses - a preceding bound is then always
                    "sort value minus n". }
                  if proj[P_].Win_Desc[0] then
                      dir2 := -1
                  else
                      dir2 := 1;
                  if Win_Key_At(P_, I, ki) then
                      si := dir2 * ki
                  else
                      si := 0;
                  if proj[P_].Win_Lo = FRAME_UNBOUNDED_P then
                      lo_s := -1.0E300
                  else if proj[P_].Win_Lo = FRAME_UNBOUNDED_F then
                      lo_s := 1.0E300
                  else
                      lo_s := si + proj[P_].Win_Lo;
                  if proj[P_].Win_Hi = FRAME_UNBOUNDED_F then
                      hi_s := 1.0E300
                  else if proj[P_].Win_Hi = FRAME_UNBOUNDED_P then
                      hi_s := -1.0E300
                  else
                      hi_s := si + proj[P_].Win_Hi;
                  lo_p := 0;
                  while lo_p < part_n do
                    begin
                      if (not Win_Key_At(P_, by_pos[lo_p], kk)) or
                        (dir2 * kk >= lo_s) then
                          break;
                      Inc(lo_p);
                    end;
                  hi_p := part_n - 1;
                  while hi_p >= 0 do
                    begin
                      if (not Win_Key_At(P_, by_pos[hi_p], kk)) or
                        (dir2 * kk <= hi_s) then
                          break;
                      Dec(hi_p);
                    end;
                end;
              else
                begin
                  { GROUPS counts peer groups: give every position its group ordinal
                    in one pass, then the bounds are group numbers - which is what
                    makes ties share a frame without any value arithmetic. }
                  SetLength(grp_at, part_n);
                  gi2 := 0;
                  grp_at[0] := 0;
                  for p2 := 1 to part_n - 1 do
                    begin
                      if Win_Cmp(P_, by_pos[p2 - 1], by_pos[p2]) <> 0 then
                          Inc(gi2);
                      grp_at[p2] := gi2;
                    end;
                  gl := grp_at[base2];
                  gh := gl;
                  if proj[P_].Win_Lo = FRAME_UNBOUNDED_P then
                      gl := 0
                  else if proj[P_].Win_Lo = FRAME_UNBOUNDED_F then
                      gl := gi2 + 1
                  else
                      gl := gl + proj[P_].Win_Lo;
                  if proj[P_].Win_Hi = FRAME_UNBOUNDED_F then
                      gh := gi2
                  else if proj[P_].Win_Hi = FRAME_UNBOUNDED_P then
                      gh := 0
                  else
                      gh := gh + proj[P_].Win_Hi;
                  if gl < 0 then
                      gl := 0;
                  if gh > gi2 then
                      gh := gi2;
                  lo_p := 0;
                  while (lo_p < part_n) and (grp_at[lo_p] < gl) do
                      Inc(lo_p);
                  hi_p := part_n - 1;
                  while (hi_p >= 0) and (grp_at[hi_p] > gh) do
                      Dec(hi_p);
                end;
            end;
            if lo_p < 0 then
                lo_p := 0;
            if lo_p > part_n then
                lo_p := part_n;
            if hi_p > part_n - 1 then
                hi_p := part_n - 1;
            if hi_p < 0 then
                hi_p := -1;
          end
        else
          begin
            { PostgreSQL's default frame with ORDER BY is RANGE UNBOUNDED
              PRECEDING AND CURRENT ROW, which includes every peer of the current
              row. Ties are ordered by row number, so the peer block can sit
              anywhere around base2: the end of the frame is the last position
              that still compares equal, not base2 plus a count. }
            lo_p := 0;
            hi_p := base2;
            for j2 := 0 to nfilt - 1 do
              if (win_key[P_][j2] = win_key[P_][I]) and (Win_Cmp(P_, j2, I) = 0) then
                if win_pos[P_][j2] > hi_p then
                    hi_p := win_pos[P_][j2];
          end;
      end;
    cnt2 := 0;
    sum_i2 := 0;
    sum_f2 := 0;
    is_int := True;
    mn := Null;
    mx := Null;
    any := False;
    for j2 := 0 to nfilt - 1 do
      if win_key[P_][j2] = win_key[P_][I] then
        begin
          if framed then
            if (win_pos[P_][j2] < lo_p) or (win_pos[P_][j2] > hi_p) then
                continue;
          if proj[P_].Win_Arg < 0 then
            begin
              Inc(cnt2);
              any := True;
            end
          else
            begin
              Eval_Scalar(proj[P_].Win_Arg, filt[j2], v);
              if not Scalar_Null(v) then
                begin
                  Inc(cnt2);
                  if not any then
                    begin
                      mn := v;
                      mx := v;
                      any := True;
                    end
                  else
                    begin
                      if ZDB2CompareKeys(v, mn) < 0 then
                          mn := v;
                      if ZDB2CompareKeys(v, mx) > 0 then
                          mx := v;
                    end;
                  if Scalar_Is_Int(v) and is_int then
                      sum_i2 := sum_i2 + Int64(v)
                  else
                    begin
                      if is_int then
                        begin
                          sum_f2 := sum_i2;
                          is_int := False;
                        end;
                      sum_f2 := sum_f2 + Double(v);
                    end;
                end;
            end;
        end;
    case proj[P_].Win_Agg of
      agCountStar, agCount: Result := cnt2;
      agSum:
          if cnt2 = 0 then
              Result := Null
          else if is_int then
              Result := sum_i2
          else
              Result := sum_f2;
      agAvg:
          if cnt2 = 0 then
              Result := Null
          else if is_int then
              Result := sum_i2 / cnt2
          else
              Result := sum_f2 / cnt2;
      agMin: Result := mn;
      agMax: Result := mx;
    end;
  end;

  function Group_Key(const V: TZDB2ValueArray): string;
  var
    t2: Integer;
    gv: Variant;
  begin
    Result := '';
    for t2 := 0 to Length(group_expr) - 1 do
      begin
        { A key may be an expression (price * qty), so it is evaluated the same way
          a projection is; a plain column is a node too, and costs one call. }
        Eval_Scalar(group_expr[t2], V, gv);
        Result := Result + Value_Key(gv) + #1;
      end;
  end;

  function Hash_Of(const S: string): Integer;
  var
    t2: Integer;
    hv: Int64;
  begin
    { FNV-1a in 64 bit, masked to 31 bits. The plain Integer form cannot hold the
      offset basis, and a debug build compiles this unit with range checks on. }
    hv := 2166136261;
    for t2 := 1 to Length(S) do
        hv := ((hv xor Ord(S[t2])) * 16777619) and $FFFFFFFF;
    Result := Integer(hv and $7FFFFFFF);
  end;

  function Group_Find(const Key_: string; out Created: Boolean): Integer;
  var
    h, probe, gg, base, qq: Integer;
  begin
    Created := False;
    Result := -1;
    h := Hash_Of(Key_) mod GBUCKETS;
    probe := 0;
    while probe < GBUCKETS do
      begin
        gg := gbucket[h];
        if gg < 0 then
          begin
            gg := ngroup;
            Inc(ngroup);
            SetLength(gkey, ngroup);
            SetLength(gfirst, ngroup);
            gkey[gg] := Key_;
            gfirst[gg] := nfilt;
            gbucket[h] := gg;
            SetLength(cnt_, ngroup * nproj);
            SetLength(sum_i, ngroup * nproj);
            SetLength(sum_f, ngroup * nproj);
            SetLength(sum_int, ngroup * nproj);
            SetLength(min_, ngroup * nproj);
            SetLength(max_, ngroup * nproj);
            base := gg * nproj;
            for qq := 0 to nproj - 1 do
              begin
                cnt_[base + qq] := 0;
                sum_i[base + qq] := 0;
                sum_f[base + qq] := 0;
                sum_int[base + qq] := True;
                min_[base + qq] := Null;
                max_[base + qq] := Null;
              end;
            Created := True;
            Result := gg;
            exit;
          end;
        if gkey[gg] = Key_ then
          begin
            Result := gg;
            exit;
          end;
        h := (h + 1) mod GBUCKETS;
        Inc(probe);
      end;
  end;

  procedure Acc_Group(const V: TZDB2ValueArray; G: Integer);
  var
    pp, base: Integer;
    vv: Variant;
    tmp_i, tmp_r: Int64;
  begin
    base := G * nproj;
    for pp := 0 to nproj - 1 do
      if proj[pp].Agg <> agNone then
        begin
          if proj[pp].Agg = agCountStar then
              Inc(cnt_[base + pp])
          else
            begin
              vv := Null;
              if (proj[pp].Col >= 0) and (proj[pp].Col < Length(V)) then
                  vv := V[proj[pp].Col];
              if not ZDB2IsNullValue(vv) then
                begin
                  case proj[pp].Agg of
                    agCount: Inc(cnt_[base + pp]);
                    agSum, agAvg:
                      begin
                        if not VarIsNumeric(vv) then
                          begin
                            if not bad_agg then
                                FErr := 'SUM and AVG need a numeric column';
                            bad_agg := True;
                          end
                        else
                          begin
                            Inc(cnt_[base + pp]);
                            if ZDB2_Variant_Is_Integer(vv) and sum_int[base + pp] then
                              begin
                                tmp_i := sum_i[base + pp];
                                ZDB2_Int64_Add(tmp_i, Int64(vv), tmp_r);
                                sum_i[base + pp] := tmp_r;
                              end
                            else
                              begin
                                if sum_int[base + pp] then
                                  begin
                                    sum_f[base + pp] := Double(sum_i[base + pp]);
                                    sum_int[base + pp] := False;
                                  end;
                                sum_f[base + pp] := sum_f[base + pp] + Double(vv);
                              end;
                          end;
                      end;
                    agMin:
                        if ZDB2IsNullValue(min_[base + pp]) or
                          (ZDB2CompareKeys(vv, min_[base + pp]) < 0) then
                            min_[base + pp] := vv;
                    agMax:
                        if ZDB2IsNullValue(max_[base + pp]) or
                          (ZDB2CompareKeys(vv, max_[base + pp]) > 0) then
                            max_[base + pp] := vv;
                  end;
                end;
            end;
        end;
  end;

  { HAVING may name an aggregate that the projection does not show, so its value
    is recomputed from the group's rows instead of read from the accumulators. }
  function Agg_Of_Group(AG: TSQLAgg; C: Integer; G: Integer): Variant;
  var
    ii, n_ct: Integer;
    vv, mn, mx: Variant;
    sm_f: Double;
    sm_i, tmp_r: Int64;
    sm_int: Boolean;
  begin
    n_ct := 0;
    sm_f := 0;
    sm_i := 0;
    sm_int := True;
    mn := Null;
    mx := Null;
    for ii := 0 to nfilt - 1 do
      if gid[ii] = G then
        begin
          if AG = agCountStar then
              Inc(n_ct)
          else if (C >= 0) and (C < Length(filt[ii])) then
            begin
              vv := filt[ii][C];
              if not ZDB2IsNullValue(vv) then
                begin
                  case AG of
                    agCount: Inc(n_ct);
                    agSum, agAvg:
                      begin
                        Inc(n_ct);
                        if ZDB2_Variant_Is_Integer(vv) and sm_int then
                          begin
                            ZDB2_Int64_Add(sm_i, Int64(vv), tmp_r);
                            sm_i := tmp_r;
                          end
                        else
                          begin
                            if sm_int then
                              begin
                                sm_f := Double(sm_i);
                                sm_int := False;
                              end;
                            sm_f := sm_f + Double(vv);
                          end;
                      end;
                    agMin:
                        if ZDB2IsNullValue(mn) or (ZDB2CompareKeys(vv, mn) < 0) then
                            mn := vv;
                    agMax:
                        if ZDB2IsNullValue(mx) or (ZDB2CompareKeys(vv, mx) > 0) then
                            mx := vv;
                  end;
                end;
            end;
        end;
    case AG of
      agCountStar, agCount: Result := n_ct;
      agSum, agAvg:
          if n_ct = 0 then
              Result := Null
          else if AG = agSum then
            begin
              if sm_int then
                  Result := sm_i
              else
                  Result := sm_f;
            end
          else if sm_int then
              Result := sm_i / n_ct
          else
              Result := sm_f / n_ct;
      agMin: Result := mn;
      agMax: Result := mx;
    else
        Result := Null;
    end;
  end;

  function Eval_H(Idx2: Integer; G: Integer): TSQLTruth;
  var
    hh: TSQLHaving;
    av: Variant;
    cc: Integer;
  begin
    Result := tqUnknown;
    if (Idx2 < 0) or (Idx2 >= n_having) then
        exit;
    hh := having[Idx2];
    case hh.Kind of
      hkAnd: Result := Truth_And(Eval_H(hh.A, G), Eval_H(hh.B, G));
      hkOr: Result := Truth_Or(Eval_H(hh.A, G), Eval_H(hh.B, G));
      hkNot: Result := Truth_Not(Eval_H(hh.A, G));
      hkAgg:
        begin
          av := Agg_Of_Group(hh.Agg, hh.Col, G);
          if ZDB2IsNullValue(av) then
              exit;
          cc := ZDB2CompareKeys(av, hh.Value);
          if Holds(cc, hh.Op) then
              Result := tqTrue
          else
              Result := tqFalse;
        end;
    end;
  end;

  { NULL sorts after every value, and DESC mirrors the whole order, which is
    exactly what reversing an index does - so ORDER BY and Seek still agree. }
  function Cmp_Idx(Use_Out: Boolean; A, B: Integer): Integer;
  var
    kk, cc: Integer;
    lv, rv: Variant;
    ln, rn: Boolean;
  begin
    Result := 0;
    for kk := 0 to norder - 1 do
      begin
        if Use_Out then
          begin
            lv := out_rows[A][ord_[kk].Col];
            rv := out_rows[B][ord_[kk].Col];
          end
        else
          begin
            lv := filt[A][ord_[kk].Col];
            rv := filt[B][ord_[kk].Col];
          end;
        ln := ZDB2IsNullValue(lv);
        rn := ZDB2IsNullValue(rv);
        if ln and rn then
            continue;
        if ln then
            cc := 1
        else if rn then
            cc := -1
        else
            cc := ZDB2CompareKeys(lv, rv);
        if cc <> 0 then
          begin
            if ord_[kk].Desc then
                cc := -cc;
            Result := cc;
            exit;
          end;
      end;
  end;

  procedure Sort_Idx(var Idx: array of Integer; N: Integer; Use_Out: Boolean);
  var
    width, lo, mid, hi, ii2, jj, kk: Integer;
    tmp: array of Integer;
  begin
    if N < 2 then
        exit;
    SetLength(tmp, N);
    width := 1;
    while width < N do
      begin
        lo := 0;
        while lo < N do
          begin
            mid := lo + width;
            if mid > N then
                mid := N;
            hi := lo + 2 * width;
            if hi > N then
                hi := N;
            ii2 := lo;
            jj := mid;
            kk := lo;
            while (ii2 < mid) and (jj < hi) do
              begin
                if Cmp_Idx(Use_Out, Idx[ii2], Idx[jj]) <= 0 then
                  begin
                    tmp[kk] := Idx[ii2];
                    Inc(ii2);
                  end
                else
                  begin
                    tmp[kk] := Idx[jj];
                    Inc(jj);
                  end;
                Inc(kk);
              end;
            while ii2 < mid do
              begin
                tmp[kk] := Idx[ii2];
                Inc(ii2);
                Inc(kk);
              end;
            while jj < hi do
              begin
                tmp[kk] := Idx[jj];
                Inc(jj);
                Inc(kk);
              end;
            lo := hi;
          end;
        for ii2 := 0 to N - 1 do
            Idx[ii2] := tmp[ii2];
        width := width * 2;
      end;
  end;

  procedure Add_Out(const V: TZDB2ValueArray);
  var
    nn, z: Integer;
    r: TZDB2SQLRow;
  begin
    SetLength(r, Length(V));
    for z := 0 to Length(V) - 1 do
        r[z] := V[z];
    nn := Length(out_rows);
    SetLength(out_rows, nn + 1);
    out_rows[nn] := r;
  end;
begin
  Result := False;
  { ------------------------------------------------------------ 1. projection }
  SetLength(FScalars, 0);
  star := False;
  distinct := False;
  has_agg := False;
  SetLength(proj, 0);
  nproj := 0;
  if Take_Word('DISTINCT') then
      distinct := True;
  if Take_Symbol('*') then
      star := True
  else
    begin
      repeat
        if not Parse_Proj_Item(proj, has_agg) then
            exit;
      until not Take_Symbol(',');
    end;

  if not Take_Word('FROM') then
    begin
      { SELECT 1: with no table there is exactly one synthetic row. Only
        expressions can be projected - a column would have nothing to read. }
      SetLength(empty_info.Fields, 0);
      SetLength(empty_vals, 0);
      if not Resolve_Scalars(empty_info, False) then
          exit;
      nproj := Length(proj);
      if nproj = 0 then
        begin
          Result := Fail('SELECT needs at least one column');
          exit;
        end;
      SetLength(vals, nproj);
      for p := 0 to nproj - 1 do
        begin
          if proj[p].Alias <> '' then
              proj[p].Name := proj[p].Alias;
          if proj[p].Expr < 0 then
            begin
              Result := Fail('SELECT without FROM needs expressions, not the column "' +
                proj[p].Name + '"');
              exit;
            end;
          Eval_Scalar(proj[p].Expr, empty_vals, vals[p]);
        end;
      FRes.Ok := True;
      FRes.Affected := 0;
      FRes.Message := '1 row selected';
      SetLength(FRes.Columns, nproj);
      for p := 0 to nproj - 1 do
          FRes.Columns[p] := proj[p].Name;
      SetLength(FRes.Rows, 1);
      SetLength(FRes.Rows[0], nproj);
      for p := 0 to nproj - 1 do
          FRes.Rows[0][p] := vals[p];
      Result := True;
      exit;
    end;
  if not Parse_From_Clause(tab, info, join_rows, joined) then
      exit;
  try
    if not Resolve_Scalars(info, True) then
        exit;
    if star then
      begin
        if has_agg then
          begin
            Result := Fail('SELECT * cannot be combined with an aggregate');
            exit;
          end;
        SetLength(proj, Length(info.Fields));
        for i := 0 to Length(info.Fields) - 1 do
          begin
            proj[i].Agg := agNone;
            proj[i].Col := i;
            proj[i].Expr := -1;
            proj[i].Col_Name := '';
            proj[i].Alias := '';
            proj[i].Name := Name_Text(info.Fields[i].Name);
          end;
      end;
    nproj := Length(proj);
    if nproj = 0 then
      begin
        Result := Fail('SELECT needs at least one column');
        exit;
      end;
    { Resolve every name against the schema and build the output name once. }
    for p := 0 to nproj - 1 do
      begin
        if proj[p].Col_Name <> '' then
          begin
            c := Column_Index(info, proj[p].Col_Name);
            if c < 0 then
              begin
                Result := Fail(Unknown_Column_Msg(info, proj[p].Col_Name));
                exit;
              end;
            proj[p].Col := c;
          end;
        case proj[p].Agg of
          agNone:
              if proj[p].Col >= 0 then
                  proj[p].Name := Name_Text(info.Fields[proj[p].Col].Name);
          agCountStar: proj[p].Name := 'COUNT(*)';
          agCount: proj[p].Name := 'COUNT(' +
              Name_Text(info.Fields[proj[p].Col].Name) + ')';
          agSum: proj[p].Name := 'SUM(' +
              Name_Text(info.Fields[proj[p].Col].Name) + ')';
          agAvg: proj[p].Name := 'AVG(' +
              Name_Text(info.Fields[proj[p].Col].Name) + ')';
          agMin: proj[p].Name := 'MIN(' +
              Name_Text(info.Fields[proj[p].Col].Name) + ')';
          agMax: proj[p].Name := 'MAX(' +
              Name_Text(info.Fields[proj[p].Col].Name) + ')';
        end;
        if proj[p].Alias <> '' then
            proj[p].Name := proj[p].Alias;
      end;

    has_win := False;
    for p := 0 to nproj - 1 do
      if proj[p].Win <> wkNone then
          has_win := True;

    SetLength(ex, 0);
    if Take_Word('WHERE') then
      if not Parse_Expr_Tree(info, ex) then
          exit;

    { -------------------------------------------------------------- 2. GROUP BY }
    SetLength(group_cols, 0);
    SetLength(group_expr, 0);
    if Take_Word('GROUP') then
      begin
        if not Expect_Word('BY') then
            exit;
        repeat
          g := -1;
          t := Peek;
          { A word that names a result column is that column, or the expression it
            stands for: GROUP BY band, where the projection says price * qty AS band.
            Anything else is parsed as an expression, which covers both a plain
            column and price * qty written out in full. }
          if t.Kind = tkWord then
            begin
              k := -1;
              for q := 0 to nproj - 1 do
                if (proj[q].Agg = agNone) and
                   (SameText(proj[q].Name, t.Text) or SameText(proj[q].Alias, t.Text)) then
                    k := q;
              if k >= 0 then
                begin
                  Next_;
                  if proj[k].Expr >= 0 then
                      g := proj[k].Expr
                  else
                    begin
                      g := Add_Scalar(slCol);
                      FScalars[g].Name := proj[k].Col_Name;
                      FScalars[g].Col := proj[k].Col;
                    end;
                end;
            end;
          if g < 0 then
              g := Parse_Scalar_Add;
          if g < 0 then
              exit;
          SetLength(group_expr, Length(group_expr) + 1);
          group_expr[Length(group_expr) - 1] := g;
        until not Take_Symbol(',');
      end;
    { Group keys may introduce columns and expressions the projection did not, so
      resolve once more; Resolve_Scalars is idempotent. }
    if Length(group_expr) > 0 then
      if not Resolve_Scalars(info, True) then
          exit;
    for g := 0 to Length(group_expr) - 1 do
      begin
        c := Group_Col_Of(group_expr[g]);
        if c >= 0 then
          begin
            SetLength(group_cols, Length(group_cols) + 1);
            group_cols[Length(group_cols) - 1] := c;
          end;
      end;

    grouped := has_agg or (Length(group_expr) > 0);
    if grouped and star then
      begin
        Result := Fail('SELECT * cannot be combined with GROUP BY');
        exit;
      end;

    if grouped then
      begin
        { Every plain column has to be one the group is keyed by, or the answer
          would be "the value of an arbitrary row", which is not an answer. An
          expression has to be one of the group keys itself, compared node by node. }
        for p := 0 to nproj - 1 do
          if proj[p].Agg = agNone then
            if proj[p].Expr >= 0 then
              begin
                q := -1;
                for g := 0 to Length(group_expr) - 1 do
                  if Scalar_Same(proj[p].Expr, group_expr[g]) then
                      q := g;
                if q < 0 then
                  begin
                    Result := Fail('the expression "' + proj[p].Name +
                      '" must appear in GROUP BY or inside an aggregate');
                    exit;
                  end;
              end
            else
              begin
                c := -1;
                for q := 0 to Length(group_cols) - 1 do
                  if group_cols[q] = proj[p].Col then
                      c := q;
                if c < 0 then
                  begin
                    Result := Fail('column "' + proj[p].Name +
                      '" must appear in GROUP BY or inside an aggregate');
                    exit;
                  end;
              end;
      end;

    { ----------------------------------------------------------------- 3. HAVING }
    SetLength(having, 0);
    n_having := 0;
    hroot := -1;
    if Take_Word('HAVING') then
      begin
        if not Parse_Having(info, having, 0, hroot) then
            exit;
        n_having := Length(having);
        if not grouped then
          begin
            Result := Fail('HAVING needs GROUP BY or an aggregate');
            exit;
          end;
      end;

    { -------------------------------------------------------------- 4. ORDER BY }
    SetLength(ord_, 0);
    norder := 0;
    use_output_order := False;
    if Take_Word('ORDER') then
      begin
        if not Expect_Word('BY') then
            exit;
        repeat
          k := -1;
          if Peek.Kind = tkNumber then
            begin
              k := Next_.Value;
              if (k < 1) or (k > nproj) then
                begin
                  Result := Fail('ORDER BY ' + IntToStr(k) + ' is out of range');
                  exit;
                end;
              SetLength(ord_, norder + 1);
              ord_[norder].Col := k - 1;
              ord_[norder].By_Output := True;
              use_output_order := True;
            end
          else if (Peek.Kind = tkWord) and (FPos + 1 < Length(FTokens)) and
            (FTokens[FPos + 1].Kind = tkSymbol) and (FTokens[FPos + 1].Text = '(') and
            Parse_Agg_Name(Peek.Text, agg_tmp) then
            begin
              { ORDER BY SUM(qty) is the natural way to sort a report; the only
                legal target is a projection item, so the aggregate is matched by
                name and column rather than evaluated a second time. }
              Next_;
              if not Expect_Symbol('(') then
                  exit;
              k := -1;
              if Take_Symbol('*') then
                begin
                  if agg_tmp <> agCountStar then
                    begin
                      Result := Fail('only COUNT can take *');
                      exit;
                    end;
                  for q := 0 to nproj - 1 do
                    if proj[q].Agg = agCountStar then
                        k := q;
                end
              else
                begin
                  if not Expect_Name(name_) then
                      exit;
                  c := Column_Index(info, name_);
                  if c < 0 then
                    begin
                      Result := Fail(Unknown_Column_Msg(info, name_));
                      exit;
                    end;
                  for q := 0 to nproj - 1 do
                    if (proj[q].Agg = agg_tmp) and (proj[q].Col = c) then
                        k := q;
                end;
              if not Expect_Symbol(')') then
                  exit;
              if k < 0 then
                begin
                  Result := Fail('ORDER BY names an aggregate that is not in the result');
                  exit;
                end;
              SetLength(ord_, norder + 1);
              ord_[norder].Col := k;
              ord_[norder].By_Output := True;
              use_output_order := True;
            end
          else
            begin
              if not Expect_Name(name_) then
                  exit;
              c := Column_Index(info, name_);
              if grouped then
                begin
                  k := -1;
                  for q := 0 to nproj - 1 do
                    if SameText(proj[q].Name, name_) then
                        k := q;
                  if k < 0 then
                    begin
                      Result := Fail('ORDER BY "' + name_ +
                        '" must name a result column once rows are grouped');
                      exit;
                    end;
                  c := k;
                  SetLength(ord_, norder + 1);
                  ord_[norder].Col := c;
                  ord_[norder].By_Output := True;
                  use_output_order := True;
                end
              else if c >= 0 then
                begin
                  if use_output_order then
                    begin
                      k := -1;
                      for q := 0 to nproj - 1 do
                        if (proj[q].Agg = agNone) and (proj[q].Col = c) then
                            k := q;
                      if k < 0 then
                        begin
                          Result := Fail('ORDER BY cannot mix a position with a column that is not in the result');
                          exit;
                        end;
                      SetLength(ord_, norder + 1);
                      ord_[norder].Col := k;
                      ord_[norder].By_Output := True;
                    end
                  else
                    begin
                      SetLength(ord_, norder + 1);
                      ord_[norder].Col := c;
                      ord_[norder].By_Output := False;
                    end;
                end
              else
                begin
                  k := -1;
                  for q := 0 to nproj - 1 do
                    if SameText(proj[q].Name, name_) then
                        k := q;
                  if k < 0 then
                    begin
                      Result := Fail(Unknown_Column_Msg(info, name_));
                      exit;
                    end;
                  SetLength(ord_, norder + 1);
                  ord_[norder].Col := k;
                  ord_[norder].By_Output := True;
                  use_output_order := True;
                end;
            end;
          ord_[norder].Desc := False;
          if Take_Word('DESC') then
              ord_[norder].Desc := True
          else
              Take_Word('ASC');
          Inc(norder);
        until not Take_Symbol(',');
      end;

    { ---------------------------------------------------------- 5. LIMIT/OFFSET }
    limit_ := 0;
    offset_ := 0;
    limit_set := False;
    if Take_Word('LIMIT') then
      begin
        if Peek.Kind <> tkNumber then
          begin
            Result := Fail('expected a row count after LIMIT');
            exit;
          end;
        limit_ := Next_.Value;
        { LIMIT 0 means no rows, not "no limit": a caller that computed zero has
          to get zero, or an off by one upstream turns into a full table dump. }
        limit_set := True;
      end;
    if Take_Word('OFFSET') then
      begin
        if Peek.Kind <> tkNumber then
          begin
            Result := Fail('expected a row count after OFFSET');
            exit;
          end;
        offset_ := Next_.Value;
      end;

    { A window is computed over the filtered rows; a grouped statement has already
      collapsed those rows, so the two cannot be mixed without a second pass over
      groups. Refusing is better than computing one of them wrong. }
    if has_win and (grouped or has_agg) then
      begin
        Result := Fail('window functions cannot be combined with GROUP BY or an aggregate');
        exit;
      end;

    { ------------------------------------------------------------- 6. read rows }
    SetLength(filt, 0);
    nfilt := 0;
    ngroup := 0;
    SetLength(gkey, 0);
    SetLength(gid, 0);
    SetLength(gfirst, 0);
    SetLength(gbucket, GBUCKETS);
    for i := 0 to GBUCKETS - 1 do
        gbucket[i] := -1;
    bad_agg := False;
    if joined then
        n := Length(join_rows)
    else
      begin
        tab.Get_IDs(ids, False);
        n := Length(ids);
      end;

    { LIMIT pushdown. Nothing downstream can reorder or collapse the rows when the
      statement has no ORDER BY, no DISTINCT, no GROUP BY or aggregate, no window
      function and no join, so a statement that asks for a page does not have to
      read the table to answer it. Measured on 6,348 rows: a 20-row page cost
      156 ms before this, because every row was read through the engine
      (~24 us each) and then thrown away at the projection stage; the page now
      costs the page. The excluded shapes are exactly the ones that genuinely need
      every row, and OFFSET is added to the cap so the window lands where it did.

      UNION needs no guard here: a branch that carried its own LIMIT is refused
      before it runs, and the union-level LIMIT sits outside every branch range,
      so limit_set is false inside a branch. }
    push_cap := -1;
    if limit_set and (not joined) and (not grouped) and (not distinct) and
      (norder = 0) and (not has_win) and (offset_ >= 0) then
        push_cap := offset_ + limit_;

    for i := 0 to n - 1 do
      begin
        { Checked before the row is read, not after it is filtered: this is the
          whole point of the cap. }
        if (push_cap >= 0) and (nfilt >= push_cap) then
            break;
        if joined then
            vals := join_rows[i]
        else if not tab.Read(ids[i], vals, err) then
          begin
            Result := Fail('cannot read row: ' + err);
            exit;
          end;
        if not Row_Matches(ex, vals) then
            continue;
        SetLength(filt, nfilt + 1);
        filt[nfilt] := Copy(vals, 0, Length(vals));
        if grouped then
          begin
            k := Group_Find(Group_Key(vals), is_new);
            if k < 0 then
              begin
                Result := Fail(FErr);
                exit;
              end;
            SetLength(gid, nfilt + 1);
            gid[nfilt] := k;
            Acc_Group(vals, k);
          end;
        Inc(nfilt);
      end;
    if bad_agg then
      begin
        Result := Fail(FErr);
        exit;
      end;

    { A grouped query with no GROUP BY still has one group: COUNT(*) of an empty
      table is 0, not "no rows". }
    if grouped and (Length(group_expr) = 0) and (ngroup = 0) then
      begin
        ngroup := 1;
        SetLength(gfirst, 1);
        gfirst[0] := -1;
        SetLength(cnt_, nproj);
        SetLength(sum_i, nproj);
        SetLength(sum_f, nproj);
        SetLength(sum_int, nproj);
        SetLength(min_, nproj);
        SetLength(max_, nproj);
        for q := 0 to nproj - 1 do
          begin
            cnt_[q] := 0;
            sum_i[q] := 0;
            sum_f[q] := 0;
            sum_int[q] := True;
            min_[q] := Null;
            max_[q] := Null;
          end;
      end;
    if (not grouped) and (nfilt = 0) and (norder = 0) and (not distinct) and
      (offset_ = 0) then
      begin
        FRes.Ok := True;
        FRes.Affected := 0;
        FRes.Message := '0 row(s) selected';
        SetLength(FRes.Columns, nproj);
        for p := 0 to nproj - 1 do
            FRes.Columns[p] := proj[p].Name;
        Result := True;
        exit;
      end;

    { --------------------------------------------------------------- 7. project }
    SetLength(out_rows, 0);

    if grouped then
      begin
        for k := 0 to ngroup - 1 do
          begin
            if n_having > 0 then
              if Eval_H(hroot, k) <> tqTrue then
                  continue;
            SetLength(vals, nproj);
            for p := 0 to nproj - 1 do
              if proj[p].Expr >= 0 then
                begin
                  if gfirst[k] >= 0 then
                      Eval_Scalar(proj[p].Expr, filt[gfirst[k]], vals[p])
                  else
                      vals[p] := Null;
                end
              else
                case proj[p].Agg of
                  agNone:
                      if gfirst[k] >= 0 then
                          vals[p] := filt[gfirst[k]][proj[p].Col]
                      else
                          vals[p] := Null;
                agCountStar: vals[p] := cnt_[k * nproj + p];
                agCount: vals[p] := cnt_[k * nproj + p];
                agSum:
                    if cnt_[k * nproj + p] = 0 then
                        vals[p] := Null
                    else if sum_int[k * nproj + p] then
                        vals[p] := sum_i[k * nproj + p]
                    else
                        vals[p] := sum_f[k * nproj + p];
                agAvg:
                    if cnt_[k * nproj + p] = 0 then
                        vals[p] := Null
                    else if sum_int[k * nproj + p] then
                        vals[p] := sum_i[k * nproj + p] / cnt_[k * nproj + p]
                    else
                        vals[p] := sum_f[k * nproj + p] / cnt_[k * nproj + p];
                agMin: vals[p] := min_[k * nproj + p];
                agMax: vals[p] := max_[k * nproj + p];
              end;
            Add_Out(vals);
          end;
      end
    else
      begin
        if has_win then
          begin
            SetLength(win_vals, nproj);
            SetLength(win_key, nproj);
            SetLength(win_pos, nproj);
            for p := 0 to nproj - 1 do
              if proj[p].Win <> wkNone then
                begin
                  SetLength(win_key[p], nfilt);
                  for i := 0 to nfilt - 1 do
                    begin
                      wkey := '';
                      for wk2 := 0 to Length(proj[p].Win_Part) - 1 do
                        begin
                          Eval_Scalar(proj[p].Win_Part[wk2], filt[i], wv);
                          wkey := wkey + Value_Key(wv) + #1;
                        end;
                      win_key[p][i] := wkey;
                    end;
                  { Row positions inside the partition, needed by the frame
                    arithmetic. Ties fall back to row order, exactly as
                    ROW_NUMBER does, so a frame boundary is never ambiguous. }
                  SetLength(win_pos[p], nfilt);
                  for i := 0 to nfilt - 1 do
                    begin
                      pos2 := 0;
                      for j2 := 0 to nfilt - 1 do
                        if (j2 <> i) and (win_key[p][j2] = win_key[p][i]) then
                          begin
                            cc2 := Win_Cmp(p, j2, i);
                            if (cc2 < 0) or ((cc2 = 0) and (j2 < i)) then
                                Inc(pos2);
                          end;
                      win_pos[p][i] := pos2;
                    end;
                  { RANGE arithmetic needs numbers on the ordering key. Checking once
                    here beats letting a text key quietly compare as zero for the rest
                    of the query. }
                  if proj[p].Win_Frame and (proj[p].Win_FrameKind = frkRange) then
                    for i := 0 to nfilt - 1 do
                      if not Win_Key_At(p, i, kk2) then
                        begin
                          Result := Fail('a RANGE frame needs a numeric ORDER BY key: ' +
                            'row ' + IntToStr(i + 1) + ' of the result is not a number');
                          exit;
                        end;
                  SetLength(win_vals[p], nfilt);
                  for i := 0 to nfilt - 1 do
                      win_vals[p][i] := Win_Value(p, i);
                end;
          end;
        SetLength(order_idx, nfilt);
        for i := 0 to nfilt - 1 do
            order_idx[i] := i;
        if (norder > 0) and (not use_output_order) then
            Sort_Idx(order_idx, nfilt, False);
        for i := 0 to nfilt - 1 do
          begin
            SetLength(vals, nproj);
            for p := 0 to nproj - 1 do
              if proj[p].Win <> wkNone then
                  vals[p] := win_vals[p][order_idx[i]]
              else if proj[p].Expr >= 0 then
                  Eval_Scalar(proj[p].Expr, filt[order_idx[i]], vals[p])
              else
                  vals[p] := filt[order_idx[i]][proj[p].Col];
            Add_Out(vals);
          end;
      end;

    if (norder > 0) and use_output_order then
      begin
        SetLength(order_idx, Length(out_rows));
        for i := 0 to Length(out_rows) - 1 do
            order_idx[i] := i;
        Sort_Idx(order_idx, Length(out_rows), True);
        if not grouped then
          begin
            { A plain SELECT sorts its projected rows in place, because the emit
              loop below walks them by index. Grouped rows keep order_idx alive:
              the group accumulator arrays are indexed by group, not by row. }
            SetLength(perm, Length(out_rows));
            for i := 0 to Length(out_rows) - 1 do
                perm[i] := out_rows[order_idx[i]];
            for i := 0 to Length(out_rows) - 1 do
                out_rows[i] := perm[i];
            SetLength(order_idx, 0);
          end;
      end;

    { ---------------------------------------------------------- 8. DISTINCT/emit }
    SetLength(FRes.Columns, nproj);
    for p := 0 to nproj - 1 do
        FRes.Columns[p] := proj[p].Name;

    seen := TStringList.Create;
    try
      seen.Sorted := True;
      seen.Duplicates := dupIgnore;
      emitted := 0;
      skipped := 0;
      take_ := 0;
      if grouped and (norder > 0) then
          take_ := Length(order_idx)
      else
          take_ := Length(out_rows);
      for i := 0 to take_ - 1 do
        begin
          if grouped and (norder > 0) then
              k := order_idx[i]
          else
              k := i;
          if distinct then
            begin
              name_ := '';
              for p := 0 to Length(out_rows[k]) - 1 do
                  name_ := name_ + Value_Key(out_rows[k][p]) + #1;
              n := seen.Count;
              seen.Add(name_);
              if seen.Count = n then
                  continue;
            end;
          if skipped < offset_ then
            begin
              Inc(skipped);
              continue;
            end;
          if limit_set and (emitted >= limit_) then
              break;
          SetLength(FRes.Rows, emitted + 1);
          FRes.Rows[emitted] := out_rows[k];
          Inc(emitted);
        end;
    finally
      seen.Free;
    end;

    FRes.Ok := True;
    FRes.Affected := emitted;
    FRes.Message := Format('%d row(s) selected', [emitted]);
    Result := True;
  finally
    { The handle lives in the session cache; closing it here would defeat it. }
    Tab := nil;
  end;
end;
{ Is there a UNION at bracket depth zero? Asked before Do_Select runs, because a
  UNION is not part of one select: the branches are separate statements that share
  one result shape. A UNION inside brackets belongs to a subquery, which has its
  own Run and its own split. }
function TZDB2SQLRunner.Tokens_Have_Union: Boolean;
var
  i, d: Integer;
begin
  Result := False;
  d := 0;
  i := FPos;
  while i < Length(FTokens) do
    begin
      if FTokens[i].Kind = tkSymbol then
        begin
          if FTokens[i].Text = '(' then
              Inc(d)
          else if FTokens[i].Text = ')' then
              Dec(d);
        end
      else if (FTokens[i].Kind = tkWord) and (d = 0) and
        SameText(FTokens[i].Text, 'UNION') then
          exit(True);
      Inc(i);
    end;
end;

{ One branch of a UNION, run on a private copy of its own tokens with an end token
  appended, so the branch cannot read past its own text. Everything the outer
  statement owns is put back afterwards; only the columns and rows come out. }
function TZDB2SQLRunner.Run_Select_Range(A_Branch, B_Branch: Integer;
  out Cols: TZDB2SQLNames; out Rows: TZDB2SQLRows): Boolean;
var
  temp, saved_tokens: TZDB2SQLTokenArray;
  saved_pos, i: Integer;
  saved_res: TZDB2SQLResult;
  saved_scalars: TSQLScalarArray;
begin
  Result := False;
  SetLength(Cols, 0);
  SetLength(Rows, 0);
  if B_Branch <= A_Branch then
    begin
      FErr := 'empty branch in a UNION';
      exit;
    end;
  SetLength(temp, B_Branch - A_Branch + 1);
  for i := A_Branch to B_Branch - 1 do
      temp[i - A_Branch] := FTokens[i];
  temp[B_Branch - A_Branch].Kind := tkEnd;
  saved_tokens := FTokens;
  saved_pos := FPos;
  saved_res := FRes;
  saved_scalars := FScalars;
  try
    FTokens := temp;
    FPos := 0;
    SetLength(FScalars, 0);
    if not Do_Select then
        exit;
    Cols := FRes.Columns;
    Rows := FRes.Rows;
    Result := True;
  finally
    FTokens := saved_tokens;
    FPos := saved_pos;
    FRes := saved_res;
    FScalars := saved_scalars;
  end;
end;

{ UNION and UNION ALL. Branches are split on the token array at bracket depth zero,
  each branch is run as its own select, and the rows are concatenated in branch
  order; UNION removes duplicates over the whole result and keeps the first
  occurrence, so the order is the branches' order rather than a hash's. ORDER BY and
  LIMIT written after the last branch address the merged result, which is what they
  mean everywhere else. A branch that carries its own ORDER BY or LIMIT is refused
  instead of being quietly reordered: the only reading of it that would be right is
  the union-level one, and silently sorting one branch is exactly the kind of wrong
  answer that survives testing. }
function TZDB2SQLRunner.Do_Select_Union: Boolean;
var
  bstart, bend: array of Integer;
  ball: array of Boolean;
  nbr, i, j, k, d, tstart, p, q: Integer;
  cols, cols2: TZDB2SQLNames;
  rows2, merged: TZDB2SQLRows;
  seen: TStringList;
  key: string;
  norder, cidx, ordv: Integer;
  oidx: array of Integer;
  odesc: array of Boolean;
  limit_set: Boolean;
  limit_, offset_, emitted, skipped: Integer;
  cname: string;
  op_all, dedupe: Boolean;
  at_: Integer;

  { A word at depth zero inside one branch's range. Depth matters: an ORDER BY
    inside a subquery belongs to that subquery. }
  function Find_Word(A_From, A_To: Integer; const W1, W2: string;
    out At__: Integer): Boolean;
  var
    z, dd: Integer;
  begin
    Result := False;
    At__ := -1;
    dd := 0;
    z := A_From;
    while z < A_To do
      begin
        if FTokens[z].Kind = tkSymbol then
          begin
            if FTokens[z].Text = '(' then
                Inc(dd)
            else if FTokens[z].Text = ')' then
                Dec(dd);
          end
        else if (FTokens[z].Kind = tkWord) and (dd = 0) then
          begin
            if SameText(FTokens[z].Text, W1) or
              ((W2 <> '') and SameText(FTokens[z].Text, W2)) then
              begin
                At__ := z;
                exit(True);
              end;
          end;
        Inc(z);
      end;
  end;

  { Merge sort, so the result is stable and the cost stays n log n on a union of
    large selects. A bubble sort here would be n squared on exactly the queries a
    migration script writes. }
  function Row_Cmp(const X, Y: TZDB2SQLRow): Integer;
  var
    z, cc: Integer;
  begin
    Result := 0;
    for z := 0 to norder - 1 do
      begin
        cc := ZDB2CompareKeys(X[oidx[z]], Y[oidx[z]]);
        if odesc[z] then
            cc := -cc;
        if cc <> 0 then
          begin
            Result := cc;
            exit;
          end;
      end;
  end;

  procedure Sort_Merged(var A: TZDB2SQLRows);
  var
    width, lo, mid, hi, a_, b_, o_: Integer;
    tmp: TZDB2SQLRows;
  begin
    if Length(A) < 2 then
        exit;
    SetLength(tmp, Length(A));
    width := 1;
    while width < Length(A) do
      begin
        lo := 0;
        while lo < Length(A) do
          begin
            mid := lo + width;
            hi := lo + 2 * width;
            if mid > Length(A) then
                mid := Length(A);
            if hi > Length(A) then
                hi := Length(A);
            a_ := lo;
            b_ := mid;
            o_ := lo;
            while (a_ < mid) and (b_ < hi) do
              begin
                if Row_Cmp(A[b_], A[a_]) < 0 then
                  begin
                    tmp[o_] := A[b_];
                    Inc(b_);
                  end
                else
                  begin
                    tmp[o_] := A[a_];
                    Inc(a_);
                  end;
                Inc(o_);
              end;
            while a_ < mid do
              begin
                tmp[o_] := A[a_];
                Inc(a_);
                Inc(o_);
              end;
            while b_ < hi do
              begin
                tmp[o_] := A[b_];
                Inc(b_);
                Inc(o_);
              end;
            lo := hi;
          end;
        for o_ := 0 to Length(A) - 1 do
            A[o_] := tmp[o_];
        width := width * 2;
      end;
  end;

begin
  Result := False;
  SetLength(bstart, 1);
  SetLength(bend, 1);
  SetLength(ball, 1);
  bstart[0] := FPos;
  ball[0] := True;
  nbr := 1;
  d := 0;
  i := FPos;
  while i < Length(FTokens) do
    begin
      if FTokens[i].Kind = tkSymbol then
        begin
          if FTokens[i].Text = '(' then
              Inc(d)
          else if FTokens[i].Text = ')' then
              Dec(d);
          Inc(i);
          continue;
        end;
      if (FTokens[i].Kind = tkWord) and (d = 0) and
        SameText(FTokens[i].Text, 'UNION') then
        begin
          bend[nbr - 1] := i;
          op_all := (i + 1 < Length(FTokens)) and
            (FTokens[i + 1].Kind = tkWord) and SameText(FTokens[i + 1].Text, 'ALL');
          if op_all then
              i := i + 2
          else
              i := i + 1;
          SetLength(bstart, nbr + 1);
          SetLength(bend, nbr + 1);
          SetLength(ball, nbr + 1);
          bstart[nbr] := i;
          ball[nbr] := op_all;
          Inc(nbr);
          continue;
        end;
      Inc(i);
    end;
  bend[nbr - 1] := Length(FTokens);

  { Every branch but the last must be a plain select body. }
  for k := 0 to nbr - 2 do
    if Find_Word(bstart[k], bend[k], 'ORDER', 'LIMIT', at_) then
      begin
        FErr := Format('branch %d of this UNION carries its own ORDER BY or ' +
          'LIMIT; write it after the last branch to sort or cut the merged result',
          [k + 1]);
        exit;
      end;

  { The tail belongs to the union, not to the last branch. }
  tstart := Length(FTokens);
  if Find_Word(bstart[nbr - 1], bend[nbr - 1], 'ORDER', 'LIMIT', at_) then
    begin
      tstart := at_;
      bend[nbr - 1] := at_;
    end;

  for k := 0 to nbr - 1 do
    if (bstart[k] < bend[k]) and (FTokens[bstart[k]].Kind = tkWord) and
      SameText(FTokens[bstart[k]].Text, 'SELECT') then
        Inc(bstart[k]);

  SetLength(cols, 0);
  SetLength(merged, 0);
  { One bare UNION anywhere makes the whole merged result a set: in "A UNION ALL B
    UNION C" the duplicate removal applies after the concatenation, so a repeat
    inside A has to go too. Deduping branch by branch would leave A's own repeats
    in, which is what the first version of this did. }
  dedupe := False;
  for k := 1 to nbr - 1 do
    if not ball[k] then
        dedupe := True;
  seen := TStringList.Create;
  try
    seen.Sorted := True;
    seen.Duplicates := dupIgnore;
    for k := 0 to nbr - 1 do
      begin
        if not Run_Select_Range(bstart[k], bend[k], cols2, rows2) then
            exit;
        if k = 0 then
            cols := cols2
        else if Length(cols2) <> Length(cols) then
          begin
            FErr := Format('branch %d of this UNION returns %d column(s) but the ' +
              'first branch returns %d', [k + 1, Length(cols2), Length(cols)]);
            exit;
          end;
        for j := 0 to Length(rows2) - 1 do
          begin
            { Every row is recorded, including the ones a UNION ALL branch keeps:
              the set is over the whole result, so a later duplicate has to see
              them. dupIgnore leaves the count alone, which is how a repeated row is
              recognised. }
            key := SQL_Row_Key(rows2[j]);
            p := seen.Count;
            seen.Add(key);
            if dedupe and (seen.Count = p) then
                continue;
            SetLength(merged, Length(merged) + 1);
            merged[Length(merged) - 1] := rows2[j];
          end;
      end;

    { Tail: ORDER BY on the merged result, then LIMIT and OFFSET. }
    norder := 0;
    limit_set := False;
    limit_ := 0;
    offset_ := 0;
    q := tstart;
    if (q < Length(FTokens)) and (FTokens[q].Kind = tkWord) and
      SameText(FTokens[q].Text, 'ORDER') then
      begin
        Inc(q);
        if (q >= Length(FTokens)) or (FTokens[q].Kind <> tkWord) or
          (not SameText(FTokens[q].Text, 'BY')) then
          begin
            FErr := 'expected BY after ORDER';
            exit;
          end;
        Inc(q);
        while True do
          begin
            if q >= Length(FTokens) then
              begin
                FErr := 'ORDER BY needs a column';
                exit;
              end;
            cidx := -1;
            if FTokens[q].Kind = tkNumber then
              begin
                ordv := Trunc(Double(FTokens[q].Value));
                if (ordv < 1) or (ordv > Length(cols)) then
                  begin
                    FErr := Format('ORDER BY %d is outside the %d column(s) of this ' +
                      'UNION', [ordv, Length(cols)]);
                    exit;
                  end;
                cidx := ordv - 1;
              end
            else if FTokens[q].Kind = tkWord then
              begin
                cname := FTokens[q].Text;
                for p := 0 to Length(cols) - 1 do
                  if SameText(cols[p], cname) then
                    begin
                      cidx := p;
                      break;
                    end;
                if cidx < 0 then
                  begin
                    FErr := 'no column named "' + cname + '" in this UNION result';
                    exit;
                  end;
              end
            else
              begin
                FErr := 'ORDER BY needs a column name or a number';
                exit;
              end;
            Inc(q);
            SetLength(oidx, norder + 1);
            SetLength(odesc, norder + 1);
            oidx[norder] := cidx;
            odesc[norder] := False;
            if (q < Length(FTokens)) and (FTokens[q].Kind = tkWord) then
              begin
                if SameText(FTokens[q].Text, 'DESC') then
                  begin
                    odesc[norder] := True;
                    Inc(q);
                  end
                else if SameText(FTokens[q].Text, 'ASC') then
                    Inc(q);
              end;
            Inc(norder);
            if (q < Length(FTokens)) and (FTokens[q].Kind = tkSymbol) and
              (FTokens[q].Text = ',') then
                Inc(q)
            else
                break;
          end;
      end;
    if (q < Length(FTokens)) and (FTokens[q].Kind = tkWord) and
      SameText(FTokens[q].Text, 'LIMIT') then
      begin
        Inc(q);
        if (q >= Length(FTokens)) or (FTokens[q].Kind <> tkNumber) then
          begin
            FErr := 'LIMIT needs a number';
            exit;
          end;
        limit_ := Trunc(Double(FTokens[q].Value));
        limit_set := True;
        Inc(q);
        if (q < Length(FTokens)) and (FTokens[q].Kind = tkSymbol) and
          (FTokens[q].Text = ',') then
          begin
            { LIMIT off, n }
            Inc(q);
            if (q >= Length(FTokens)) or (FTokens[q].Kind <> tkNumber) then
              begin
                FErr := 'LIMIT offset, count needs a count';
                exit;
              end;
            offset_ := limit_;
            limit_ := Trunc(Double(FTokens[q].Value));
            Inc(q);
          end
        else if (q < Length(FTokens)) and (FTokens[q].Kind = tkWord) and
          SameText(FTokens[q].Text, 'OFFSET') then
          begin
            Inc(q);
            if (q >= Length(FTokens)) or (FTokens[q].Kind <> tkNumber) then
              begin
                FErr := 'OFFSET needs a number';
                exit;
              end;
            offset_ := Trunc(Double(FTokens[q].Value));
            Inc(q);
          end;
      end;
    if (q < Length(FTokens)) and (FTokens[q].Kind <> tkEnd) then
      begin
        FErr := 'unexpected "' + FTokens[q].Text + '" after the UNION';
        exit;
      end;

    if norder > 0 then
        Sort_Merged(merged);

    FPos := Length(FTokens);
    SetLength(FRes.Columns, Length(cols));
    for k := 0 to Length(cols) - 1 do
        FRes.Columns[k] := cols[k];
    SetLength(FRes.Rows, 0);
    emitted := 0;
    skipped := 0;
    for k := 0 to Length(merged) - 1 do
      begin
        if skipped < offset_ then
          begin
            Inc(skipped);
            continue;
          end;
        if limit_set and (emitted >= limit_) then
            break;
        SetLength(FRes.Rows, emitted + 1);
        FRes.Rows[emitted] := merged[k];
        Inc(emitted);
      end;
    FRes.Ok := True;
    FRes.Affected := emitted;
    FRes.Message := Format('%d row(s) selected', [emitted]);
    Result := True;
  finally
    seen.Free;
  end;
end;

function TZDB2SQLRunner.Do_Update: Boolean;
var
  tname: string;
  tab: TZDB2Table;
  info: TZDB2TableInfo;
  ex: TSQLExprArray;
  setcols: array of Integer;
  { The right hand side of each assignment is a scalar expression, so SET qty =
    qty + 1 works and every right side reads the row as it was before the
    statement, which is what SET a = b, b = a has to mean. }
  setexpr: array of Integer;
  nset, i, c, g2: Integer;
  v: Variant;
  name_: string;
  vals, old: TZDB2ValueArray;
  ver: Integer;
  err: string;
  changed: Integer;
  ord_: TSQLOrderArray;
  n_order, offset_, limit_: Integer;
  limit_set: Boolean;
  targets: TZDB2SQLTargetArray;
begin
  Result := False;
  if not Expect_Name(tname) then
      exit;
  if not Open_Table(tname, tab, info) then
      exit;
  try
    if not Expect_Word('SET') then
        exit;
    SetLength(setcols, 0);
    SetLength(setexpr, 0);
    nset := 0;
    repeat
      if not Expect_Name(name_) then
          exit;
      c := Column_Index(info, name_);
      if c < 0 then
        begin
          Result := Fail(Unknown_Column_Msg(info, name_));
          exit;
        end;
      if not Expect_Symbol('=') then
          exit;
      g2 := Parse_Scalar_Add;
      if g2 < 0 then
          exit;
      SetLength(setcols, nset + 1);
      SetLength(setexpr, nset + 1);
      setcols[nset] := c;
      setexpr[nset] := g2;
      Inc(nset);
    until not Take_Symbol(',');

    SetLength(ex, 0);
    if Take_Word('WHERE') then
      if not Parse_Expr_Tree(info, ex) then
          exit;
    if not Parse_Dml_Tail(info, ord_, n_order, offset_, limit_, limit_set) then
        exit;
    if not Resolve_Scalars(info, True) then
        exit;
    if not Collect_Targets(tab, ex, ord_, n_order, offset_, limit_, limit_set,
      targets) then
        exit;

    changed := 0;
    for i := 0 to Length(targets) - 1 do
      begin
        if not tab.Read(targets[i].ID, vals, err) then
          begin
            Result := Fail('cannot read row: ' + err);
            exit;
          end;
        old := Copy(vals, 0, Length(vals));
        for c := 0 to nset - 1 do
          begin
            Eval_Scalar(setexpr[c], old, v);
            if setcols[c] < Length(vals) then
                vals[setcols[c]] := v;
          end;
        if not tab.Update(targets[i].ID, vals, ver, err) then
          begin
            { Stopping and saying how many rows were already changed is the only
              honest outcome: continuing would leave a half applied statement that
              looks like a complete one. }
            Result := Fail(Format('update stopped after %d row(s): %s',
              [changed, err]));
            exit;
          end;
        Inc(changed);
      end;
    tab.Flush;
    FRes.Ok := True;
    FRes.Affected := changed;
    FRes.Message := Format('%d row(s) updated', [changed]);
    Result := True;
  finally
    { The handle lives in the session cache; closing it here would defeat it. }
    Tab := nil;
  end;
end;

function TZDB2SQLRunner.Do_Delete: Boolean;
var
  tname: string;
  tab: TZDB2Table;
  info: TZDB2TableInfo;
  ex: TSQLExprArray;
  i: Integer;
  err: string;
  gone: Integer;
  ord_: TSQLOrderArray;
  n_order, offset_, limit_: Integer;
  limit_set: Boolean;
  targets: TZDB2SQLTargetArray;
begin
  Result := False;
  if not Expect_Word('FROM') then
      exit;
  if not Expect_Name(tname) then
      exit;
  if not Open_Table(tname, tab, info) then
      exit;
  try
    SetLength(ex, 0);
    if Take_Word('WHERE') then
      if not Parse_Expr_Tree(info, ex) then
          exit;
    if Length(ex) = 0 then
      begin
        { A DELETE with no WHERE deletes everything, and that is worth making the
          caller say twice in a script layer that also runs maintenance jobs. }
        Result := Fail('a DELETE without WHERE would remove every row; ' +
          'write WHERE 1 = 1 to mean it');
        exit;
      end;
    if not Parse_Dml_Tail(info, ord_, n_order, offset_, limit_, limit_set) then
        exit;
    if not Collect_Targets(tab, ex, ord_, n_order, offset_, limit_, limit_set,
      targets) then
        exit;

    gone := 0;
    for i := 0 to Length(targets) - 1 do
      begin
        if not tab.Delete(targets[i].ID, err) then
          begin
            Result := Fail(Format('delete stopped after %d row(s): %s',
              [gone, err]));
            exit;
          end;
        Inc(gone);
      end;
    tab.Flush;
    FRes.Ok := True;
    FRes.Affected := gone;
    FRes.Message := Format('%d row(s) deleted', [gone]);
    Result := True;
  finally
    { The handle lives in the session cache; closing it here would defeat it. }
    Tab := nil;
  end;
end;

function TZDB2SQLRunner.Run(out Res: TZDB2SQLResult): Boolean;
var
  t: TZDB2SQLToken;
begin
  Result := False;
  FPos := 0;
  SetLength(FScalars, 0);
  FRes.Ok := False;
  FRes.Message := '';
  FRes.Affected := 0;
  SetLength(FRes.Columns, 0);
  SetLength(FRes.Rows, 0);

  t := Peek;
  if t.Kind = tkEnd then
    begin
      FErr := 'empty statement';
      Res := FRes;
      Res.Message := FErr;
      exit;
    end;
  if t.Kind <> tkWord then
    begin
      FErr := 'a statement starts with a keyword, not with "' + t.Text + '"';
      Res := FRes;
      Res.Message := FErr;
      exit;
    end;

  if SameText(t.Text, 'CREATE') then
    begin
      Next_;
      Result := Do_Create;
    end
  else if SameText(t.Text, 'DROP') then
    begin
      Next_;
      Result := Do_Drop;
    end
  else if SameText(t.Text, 'INSERT') then
    begin
      Next_;
      Result := Do_Insert;
    end
  else if SameText(t.Text, 'SELECT') then
    begin
      Next_;
      { A UNION is several selects sharing one shape, so it is decided before any
        of them parses: Do_Select on its own would stop at the first UNION word. }
      if Tokens_Have_Union then
          Result := Do_Select_Union
      else
          Result := Do_Select;
    end
  else if SameText(t.Text, 'UPDATE') then
    begin
      Next_;
      Result := Do_Update;
    end
  else if SameText(t.Text, 'DELETE') then
    begin
      Next_;
      Result := Do_Delete;
    end
  else if SameText(t.Text, 'SHOW') then
    begin
      Next_;
      Result := Do_Show;
    end
  else if SameText(t.Text, 'TRUNCATE') then
    begin
      Next_;
      Result := Do_Truncate;
    end
  else if SameText(t.Text, 'ALTER') then
    begin
      Next_;
      Result := Do_Alter;
    end
  else
      Result := Fail('unsupported statement "' + t.Text + '"');

  { One statement per call. A trailing semicolon is welcome; anything after it is
    refused, because ignoring the tail of a script silently is how half a migration
    looks like a successful one. }
  if Result and (not At_End) then
    begin
      if not Take_Symbol(';') then
          Result := Fail('unexpected "' + Peek.Text + '" after the statement')
      else if not At_End then
          Result := Fail('unexpected "' + Peek.Text + '" after the statement: ' +
          'one statement per call');
    end;

  if not Result then
    begin
      FRes.Ok := False;
      FRes.Message := FErr;
    end;
  Res := FRes;
end;

{ ---------------------------------------------------------------- session }

constructor TZDB2SQLSession.Create(const Dir_: U_String);
begin
  inherited Create;
  FDir := Dir_;
  FCat := nil;
  FTables := nil;
  FOpened := False;
end;

destructor TZDB2SQLSession.Destroy;
begin
  Close;
  inherited Destroy;
end;

function TZDB2SQLSession.Open(out Error_Text: string): Boolean;
begin
  Result := False;
  Error_Text := '';
  if FOpened then
    begin
      Result := True;
      exit;
    end;
  FCat := TZDB2Catalog.Create(FDir);
  if not FCat.Open(Error_Text) then
    begin
      DisposeObject(FCat);
      FCat := nil;
      exit;
    end;
  FTables := TZDB2SQLTables.Create(FCat);
  FOpened := True;
  Result := True;
end;

procedure TZDB2SQLSession.Close;
begin
  if FTables <> nil then
    begin
      FTables.Close_All;
      DisposeObject(FTables);
      FTables := nil;
    end;
  if FCat <> nil then
    begin
      FCat.Close;
      DisposeObject(FCat);
      FCat := nil;
    end;
  FOpened := False;
end;

function ZDB2SQL_Run_Text(Tables_: TZDB2SQLTables; const SQL_: string;
  out Res: TZDB2SQLResult): Boolean;
var
  toks: TZDB2SQLTokenArray;
  err: string;
  runner: TZDB2SQLRunner;
begin
  Result := False;
  Res.Ok := False;
  Res.Message := '';
  Res.Affected := 0;
  SetLength(Res.Columns, 0);
  SetLength(Res.Rows, 0);
  if Tables_ = nil then
    begin
      Res.Message := 'no table cache';
      exit;
    end;
  { The same tokeniser a Session uses, so a statement behaves identically
    whichever entry point it arrives through. }
  if not Tokenize(SQL_, toks, err) then
    begin
      Res.Message := err;
      exit;
    end;
  runner := TZDB2SQLRunner.Create(Tables_);
  try
    runner.FTokens := toks;
    Result := runner.Run(Res);
  finally
    DisposeObject(runner);
  end;
end;

function TZDB2SQLSession.Execute(const SQL_: string;
  out Res: TZDB2SQLResult): Boolean;
var
  toks: TZDB2SQLTokenArray;
  err: string;
  runner: TZDB2SQLRunner;
begin
  Result := False;
  Res.Ok := False;
  Res.Message := '';
  Res.Affected := 0;
  SetLength(Res.Columns, 0);
  SetLength(Res.Rows, 0);
  if not FOpened then
    begin
      Res.Message := 'the session is not open';
      exit;
    end;
  if not Tokenize(SQL_, toks, err) then
    begin
      Res.Message := err;
      exit;
    end;
  runner := TZDB2SQLRunner.Create(FTables);
  try
    runner.FTokens := toks;
    Result := runner.Run(Res);
  finally
    DisposeObject(runner);
  end;
end;

end.

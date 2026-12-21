unit Z.ZDB2.DataSet.Script.Lang;
{ The procedural layer over the ZDB2 statement runner.

  Z.ZDB2.DataSet.Script knows one statement at a time: a SQL statement goes to
  the SQL session, a maintenance verb goes to the tool layer, and that is the
  whole language. That is enough for a nightly job written as a list, and it is
  not enough for anything that has to decide, repeat or report - which is most
  of what psql scripts and MySQL stored programs are actually used for.

  This unit adds the missing half in the same spirit as PL/pgSQL and the MySQL
  stored program language, cut down to what a single-file maintenance script
  needs:

    SET @n = 1;                     variables, Variant typed, no DECLARE needed
    SET @a = 1, @b = 2;             a list of assignments, MySQL's shape
    PRINT 'rows=', @n;              output lines, comma separated operands
    IF <expr> THEN ... ELSEIF ... ELSE ... END IF;
    WHILE <expr> DO ... END WHILE;
    LOOP ... END LOOP;              unconditional; only BREAK leaves it
    REPEAT ... UNTIL <expr>;        body first, then the test, as Pascal does
                                    (MySQL writes REPEAT ... END REPEAT)
    FOR @v IN (SELECT ...) DO ... END FOR;
    name: LOOP ... END LOOP;       a labelled loop; LEAVE name / ITERATE name
                                    act on the loop the name points at, not on
                                    the innermost one
    BREAK; / CONTINUE;              leave the innermost loop, or take its next
                                    iteration; LEAVE and ITERATE are accepted too
    SELECT a, b INTO @x, @y FROM ..;  values out of the first row, no row set
    EXECUTE <expr>;                 runs the SQL text the expression builds
    BEGIN ... END;                  grouping, no new scope
    BEGIN ... EXCEPTION WHEN OTHERS THEN ... END;
                                    catches a failing statement inside the block
                                    and runs the handler; the program then
                                    continues after END
    RAISE 'message';                stops the program with that message, or is
                                    caught by the innermost EXCEPTION block
    <anything else>;                handed to TZDB2Script unchanged

  A catchable failure is what RAISE raises and what every statement error
  becomes inside a block. A raw runtime exception (a range check, an access
  violation) is still a bug and stops the program: a handler that runs on a
  corrupted engine state would hide the bug instead of reporting it.

  Comments are SQL comments: -- to the end of the line, /* ... */ across lines.
  They are removed before a statement is compiled, so a commented out statement
  costs nothing and cannot reach the SQL parser.

  Expressions are the usual scalar language: + - * / %, || for text, the
  comparisons = <> < <= > >=, LIKE/NOT LIKE with % and _, [NOT] BETWEEN,
  [NOT] IN (value list), IS [NOT] NULL, AND/OR/NOT, CASE ... END in both the
  searched and the simple form, and parentheses.

  Functions: LEN/LENGTH/CHAR_LENGTH/OCTET_LENGTH, UPPER, LOWER, TRIM, LTRIM,
  RTRIM, STR, CONCAT, CONCAT_WS, COALESCE, IFNULL/NVL, NULLIF, SUBSTR/SUBSTRING,
  LEFT, RIGHT, LPAD, RPAD, INSTR, REPLACE (two arguments remove, three replace),
  ABS, INT, ROUND (with or without digits), CEIL/CEILING, FLOOR, POWER/POW,
  SQRT, MOD, SIGN, GREATEST, LEAST, and ROW_COUNT/FOUND_ROWS with no arguments,
  which report what the previous statement touched.

  Deliberate choices, stated so nobody has to guess:

  * Comparison of two text values is byte exact (CompareStr), not collation
    based. VarCompare would be locale dependent and would make a script's
    result depend on the host's locale.
  * Numbers are Variants: integers stay integers, and / always produces a
    float, exactly like the SQL layer's AVG.
  * Blocks do not open a scope: BEGIN/END is grouping only, a variable set
    inside a loop stays visible after it. A script is a procedure body, not a
    nest of closures.
  * A WHILE, FOR, LOOP or REPEAT that runs more than Max_Loop iterations
    (100000 by default) is stopped with an error naming the line. An accidental
    infinite loop in a nightly job must not hold a database folder open until
    morning.
  * FOR takes a snapshot of its rows: the body may insert, update or delete the
    table it is walking without changing the loop. That is the behaviour of a
    materialised cursor, and it is the one that cannot surprise.
  * Transactions are still absent here, for the reason the statement runner
    documents: the transaction layer opens its own table handles. Atomicity is
    an API level concern. What this unit adds is the ability to decide whether
    to keep going after a failure, which is what a script needs first.

  Compilation is a single pass into a flat instruction list with jump targets,
  not a tree: a flat list is what makes WHILE/FOR/IF patches trivial to verify
  and impossible to get wrong when they nest. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, Variants, Math,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.SQL, Z.ZDB2.DataSet.Script;

type
  { One compiled instruction. Expr holds the source text of a condition, a
    value expression or a statement, and is evaluated at run time so a loop
    condition sees the variables as they are on that iteration. }
  TZDB2LangOp = (loSet, loPrint, loJump, loJump_If_False, loFor_Open,
    loFor_Next, loRaise, loStmt, loSelect_Into, loExec,
    { Exception scope markers: push the address of the handler that a failure
      inside the block must jump to, pop it when the block ends in the normal
      way. }
    loPush_Handler, loPop_Handler);

  TZDB2LangInstr = record
    Op: TZDB2LangOp;
    Line: Integer;
    Name_: string;
    Expr: string;
    Target: Integer;
    Slot: Integer;
  end;
  TZDB2LangInstrs = array of TZDB2LangInstr;

  TZDB2LangVar = record
    Name_: string;
    Value: Variant;
  end;
  TZDB2LangVars = array of TZDB2LangVar;

  TZDB2LangCursor = record
    Cols: TZDB2SQLNames;
    Rows: TZDB2SQLRows;
    Pos: Integer;
    Loop_Var: string;
  end;
  TZDB2LangCursors = array of TZDB2LangCursor;

  TZDB2ScriptLang = class(TCore_Object_Intermediate)
  private
    FDir: U_String;
    FProg: TZDB2LangInstrs;
    FVars: TZDB2LangVars;
    FCursors: TZDB2LangCursors;
    FStmt: TZDB2Script;
    FOut: string;
    FErr: string;
    FCount: Integer;
    FMax_Loop: Integer;
    { Row count of the last statement, which is what ROW_COUNT() reports. A
      query counts its rows, an INSERT the rows it touched. }
    FLast_Row_Count: Integer;
    { Handler addresses of the blocks that are currently open, innermost last.
      A failure anywhere below jumps to the top one instead of stopping the
      program. }
    FHandlers: array of Integer;
    function Compile(const Text_: string; out Err: string): Boolean;
    function Exec: Boolean;
    function Var_Idx(const Name_: string; Create_: Boolean): Integer;
    function Eval(const Expr: string; out V: Variant; out Msg: string): Boolean;
    function Eval_Value(const Expr: string; out V: Variant; out Msg: string): Boolean;
    { A statement that mentions a variable is not a SQL statement until the
      variable is written into it as a literal. }
    function Expand_Stmt(const S: string): string;
  public
    constructor Create(const Dir_: U_String);
    destructor Destroy; override;
    { Runs a whole program. Output_Text holds every PRINT line, one per line,
      in order; Error_Text names the line that stopped it. }
    function Run(const Text_: string): Boolean;
    function Run_File(const File_Name: U_String): Boolean;
    { Runs one SELECT through the same session the program uses and hands the
      rows back, so a tool can print a result table instead of a row count. }
    function Query(const SQL_: string; out Cols: TZDB2SQLNames; out Rows: TZDB2SQLRows;
      out Msg: string): Boolean;
    { Host supplied variables, visible to the program as @Name_. }
    procedure Set_Var(const Name_: string; const V: Variant);
    function Get_Var(const Name_: string; out V: Variant): Boolean;
    property Dir: U_String read FDir;
    property Output_Text: string read FOut;
    property Error_Text: string read FErr;
    { How many statements (including control statements) the program holds,
      which is the number a caller reports in a log. }
    property Statements: Integer read FCount;
    property Max_Loop: Integer read FMax_Loop write FMax_Loop;
    { Rows touched by the last statement that ran, exposed to programs as
      ROW_COUNT(). }
    property Last_Row_Count: Integer read FLast_Row_Count;
  end;

function ZDB2Run_Program(const Dir_: U_String; const Text_: string;
  out Output_Text, Err: string): Boolean;
function ZDB2Run_Program_File(const Dir_: U_String; const File_Name: U_String;
  out Output_Text, Err: string): Boolean;

implementation

const
  C_Max_Depth = 32;

type
  { A failure that happens while the program runs and that an EXCEPTION block
    may catch. Everything the engine reports as a statement error arrives as
    one of these, so the handler is the single place that decides whether to
    stop or to carry on. }
  EZDB2Lang_Fail = class(Exception);

  TZDB2LangTok = (ltEnd, ltNumber, ltString, ltIdent, ltVar, ltOp);

  TZDB2LangToken = record
    Kind: TZDB2LangTok;
    Text: string;
    Value: Variant;
  end;
  TZDB2LangTokens = array of TZDB2LangToken;

  TZDB2LangLexer = class
  private
    FSrc: string;
    FPos: Integer;
    FTok: TZDB2LangToken;
  public
    constructor Create(const S: string);
    procedure Next;
    property Tok: TZDB2LangToken read FTok;
  end;

  TZDB2LangParser = class
  private
    FLex: TZDB2LangLexer;
    FOwner: TZDB2ScriptLang;
    FErr: string;
    function Peek_Word(const W: string): Boolean;
    function Take_Word(const W: string): Boolean;
    function Parse_Or: Variant;
    function Parse_And: Variant;
    function Parse_Not: Variant;
    function Parse_Cmp: Variant;
    function Parse_Add: Variant;
    function Parse_Mul: Variant;
    function Parse_Unary: Variant;
    function Parse_Primary: Variant;
  public
    constructor Create(Owner_: TZDB2ScriptLang; const S: string);
    destructor Destroy; override;
    function Parse(out V: Variant): Boolean;
    property Err: string read FErr;
  end;

function Is_Number_Variant(const V: Variant): Boolean;
var
  t: TVarType;
begin
  t := VarType(V);
  Result := (t = varSmallint) or (t = varInteger) or (t = varShortInt) or
    (t = varByte) or (t = varWord) or (t = varLongWord) or (t = varInt64) or
    (t = varUInt64) or (t = varSingle) or (t = varDouble) or (t = varCurrency);
end;

function Is_Text_Variant(const V: Variant): Boolean;
var
  t: TVarType;
begin
  { Written as a case, not as `in [varString, varOleStr, varUString]`: those
    constants sit above 255, and a set of TVarType cannot hold them, so the set
    test raises a range check error the moment a value above 255 is tested. }
  t := VarType(V);
  Result := (t = varString) or (t = varOleStr) or (t = varUString);
end;

function As_Number(const V: Variant; out D: Double; out Ok: Boolean): Boolean;
begin
  Result := False;
  Ok := False;
  if Is_Number_Variant(V) then
    begin
      D := V;
      Ok := True;
      Result := True;
      exit;
    end;
  if VarType(V) = varBoolean then
    begin
      if V then
          D := 1
      else
          D := 0;
      Ok := True;
      Result := True;
      exit;
    end;
  if Is_Text_Variant(V) then
    begin
      { Text that looks like a number compares as one, which is what a person
        writing @n = '3' against SET @n = 3 expects. Text that does not is not
        an error here; the caller decides that. }
      try
        D := StrToFloat(Trim(VarToStr(V)));
        Ok := True;
        Result := True;
      except
        Ok := False;
      end;
    end;
end;

function Str_Of(const V: Variant): string;
var
  t: TVarType;
  d: Double;
begin
  t := VarType(V);
  if t = varEmpty then
    begin
      Result := '';
      exit;
    end;
  if t = varNull then
    begin
      Result := 'NULL';
      exit;
    end;
  if t = varBoolean then
    begin
      if V then
          Result := 'TRUE'
      else
          Result := 'FALSE';
      exit;
    end;
  if (t = varSingle) or (t = varDouble) then
    begin
      d := V;
      { A whole float is printed as an integer: a counter that reached 3.0
        should read 3 in a log, not 3.00000000000000E+000. }
      if (d = Int(d)) and (Abs(d) < 1.0E15) then
          Result := IntToStr(Trunc(d))
      else
          Result := FloatToStr(d);
      exit;
    end;
  Result := VarToStr(V);
end;

function Like_Match(const S, Pattern: string): Boolean;

  function Match(PS, PP: Integer): Boolean;
  var
    c: Char;
  begin
    while PP <= Length(Pattern) do
      begin
        c := Pattern[PP];
        if c = '%' then
          begin
            { Collapse a run of % and try every suffix. Short patterns only, so
              the quadratic worst case is not a concern. }
            while (PP <= Length(Pattern)) and (Pattern[PP] = '%') do
                inc(PP);
            if PP > Length(Pattern) then
              begin
                Result := True;
                exit;
              end;
            while PS <= Length(S) do
              begin
                if Match(PS, PP) then
                  begin
                    Result := True;
                    exit;
                  end;
                inc(PS);
              end;
            Result := False;
            exit;
          end;
        if PS > Length(S) then
          begin
            Result := False;
            exit;
          end;
        if c = '_' then
          begin
            inc(PS);
            inc(PP);
            continue;
          end;
        if S[PS] <> c then
          begin
            Result := False;
            exit;
          end;
        inc(PS);
        inc(PP);
      end;
    Result := PS > Length(S);
  end;

begin
  Result := Match(1, 1);
end;

{ ------------------------------------------------------------------ lexer }

constructor TZDB2LangLexer.Create(const S: string);
begin
  inherited Create;
  FSrc := S;
  FPos := 1;
  Next;
end;

procedure TZDB2LangLexer.Next;
var
  c: Char;
  st: Integer;
  txt: string;
begin
  FTok.Kind := ltEnd;
  FTok.Text := '';
  FTok.Value := Null;
  while (FPos <= Length(FSrc)) and (FSrc[FPos] <= ' ') do
      inc(FPos);
  if FPos > Length(FSrc) then
      exit;
  c := FSrc[FPos];

  if (c >= '0') and (c <= '9') then
    begin
      st := FPos;
      while (FPos <= Length(FSrc)) and (((FSrc[FPos] >= '0') and (FSrc[FPos] <= '9')) or (FSrc[FPos] = '.')) do
          inc(FPos);
      txt := Copy(FSrc, st, FPos - st);
      FTok.Kind := ltNumber;
      FTok.Text := txt;
      if Pos('.', txt) > 0 then
          FTok.Value := StrToFloat(txt)
      else
          FTok.Value := StrToInt64(txt);
      exit;
    end;

  if c = '''' then
    begin
      inc(FPos);
      txt := '';
      while FPos <= Length(FSrc) do
        begin
          if FSrc[FPos] = '''' then
            begin
              if (FPos < Length(FSrc)) and (FSrc[FPos + 1] = '''') then
                begin
                  txt := txt + '''';
                  inc(FPos, 2);
                  continue;
                end;
              inc(FPos);
              break;
            end;
          { The script layer keeps the codebase's C string rule: a backslash
            escapes the next character, including \n and \t. }
          if FSrc[FPos] = '\' then
            begin
              if FPos = Length(FSrc) then
                begin
                  txt := txt + '\';
                  inc(FPos);
                  break;
                end;
              case FSrc[FPos + 1] of
                'n': txt := txt + #10;
                'r': txt := txt + #13;
                't': txt := txt + #9;
                '\': txt := txt + '\';
                '''': txt := txt + '''';
              else
                txt := txt + FSrc[FPos + 1];
              end;
              inc(FPos, 2);
              continue;
            end;
          txt := txt + FSrc[FPos];
          inc(FPos);
        end;
      FTok.Kind := ltString;
      FTok.Text := txt;
      FTok.Value := txt;
      exit;
    end;

  if (c = '@') or ((c >= 'A') and (c <= 'Z')) or ((c >= 'a') and (c <= 'z')) or (c = '_') then
    begin
      st := FPos;
      inc(FPos);
      while (FPos <= Length(FSrc)) and
        (((FSrc[FPos] >= 'A') and (FSrc[FPos] <= 'Z')) or ((FSrc[FPos] >= 'a') and (FSrc[FPos] <= 'z')) or
        ((FSrc[FPos] >= '0') and (FSrc[FPos] <= '9')) or (FSrc[FPos] = '_') or (FSrc[FPos] = '.')) do
          inc(FPos);
      txt := Copy(FSrc, st, FPos - st);
      if txt[1] = '@' then
          FTok.Kind := ltVar
      else
          FTok.Kind := ltIdent;
      FTok.Text := txt;
      exit;
    end;

  { Two character operators first, then one. }
  if FPos < Length(FSrc) then
    begin
      txt := Copy(FSrc, FPos, 2);
      if (txt = '<>') or (txt = '<=') or (txt = '>=') or (txt = '||') or (txt = '!=') then
        begin
          inc(FPos, 2);
          FTok.Kind := ltOp;
          FTok.Text := txt;
          exit;
        end;
    end;

  inc(FPos);
  FTok.Kind := ltOp;
  FTok.Text := c;
end;

{ ----------------------------------------------------------------- parser }

constructor TZDB2LangParser.Create(Owner_: TZDB2ScriptLang; const S: string);
begin
  inherited Create;
  FOwner := Owner_;
  FLex := TZDB2LangLexer.Create(S);
end;

destructor TZDB2LangParser.Destroy;
begin
  FLex.Free;
  inherited Destroy;
end;

function TZDB2LangParser.Peek_Word(const W: string): Boolean;
begin
  Result := (FLex.Tok.Kind = ltIdent) and (UpperCase(FLex.Tok.Text) = W);
end;

function TZDB2LangParser.Take_Word(const W: string): Boolean;
begin
  Result := Peek_Word(W);
  if Result then
      FLex.Next;
end;

{ One comparison, shared by the operator loop, BETWEEN and IN, so all three
  answer the same way for numbers, for text and for NULL. Known is False when
  either side is NULL: NULL compares as unknown, and a condition treats unknown
  as false, which is the rule the operator loop already used. }
function Compare_Values(const A, B: Variant; out Known: Boolean): Integer;
var
  da, db: Double;
  ok, na, nb: Boolean;
  sa, sb: string;
begin
  Known := False;
  Result := 0;
  if (VarType(A) = varNull) or (VarType(B) = varNull) or
    (VarType(A) = varEmpty) or (VarType(B) = varEmpty) then
      exit;
  na := As_Number(A, da, ok);
  nb := As_Number(B, db, ok);
  if na and nb then
    begin
      Known := True;
      if da < db then
          Result := -1
      else if da > db then
          Result := 1;
      exit;
    end;
  sa := Str_Of(A);
  sb := Str_Of(B);
  Known := True;
  Result := CompareStr(sa, sb);
end;

{ A substring with the position rules SQL has: a position below 1 is treated as
  1 and a length past the end is simply the rest, so a script that builds an
  offset from a counter cannot index off the string. }
function Str_Sub(const S: string; Pos_, Len_: Integer): string;
begin
  if Pos_ < 1 then
      Pos_ := 1;
  if Pos_ > Length(S) then
    begin
      Result := '';
      exit;
    end;
  if Len_ < 0 then
      Len_ := 0;
  Result := Copy(S, Pos_, Len_);
end;

function TZDB2LangParser.Parse_Primary: Variant;
var
  v, a: Variant;
  nm, fn: string;
  args: array[0..7] of Variant;
  n_args, i: Integer;
  hit, searched, known: Boolean;
  cc: Integer;

  function Arg_Text(I_: Integer): string;
  begin
    Result := Str_Of(args[I_]);
  end;

  function Arg_Num(I_: Integer): Double;
  begin
    Result := Double(args[I_]);
  end;

  { Reads the argument list of a call whose '(' has just been consumed. The
    count is capped instead of failing: a function with more arguments than any
    of these take is a mistake the dispatch below reports by name. }
  procedure Read_Args;
  begin
    n_args := 0;
    while True do
      begin
        a := Parse_Or;
        if FErr <> '' then
            exit;
        if n_args <= High(args) then
            args[n_args] := a;
        inc(n_args);
        if (FLex.Tok.Kind = ltOp) and (FLex.Tok.Text = ',') then
            FLex.Next
        else
            break;
      end;
  end;

begin
  Result := Null;
  if FErr <> '' then
      exit;

  case FLex.Tok.Kind of
    ltNumber, ltString:
      begin
        Result := FLex.Tok.Value;
        FLex.Next;
      end;
    ltVar:
      begin
        nm := Copy(FLex.Tok.Text, 2, Length(FLex.Tok.Text) - 1);
        FLex.Next;
        if not FOwner.Get_Var(nm, v) then
          begin
            FErr := 'unknown variable @' + nm;
            exit;
          end;
        Result := v;
      end;
    ltIdent:
      begin
        fn := UpperCase(FLex.Tok.Text);
        if fn = 'NULL' then
          begin
            FLex.Next;
            Result := Null;
            exit;
          end;
        if fn = 'TRUE' then
          begin
            FLex.Next;
            Result := True;
            exit;
          end;
        if fn = 'FALSE' then
          begin
            FLex.Next;
            Result := False;
            exit;
          end;
        { CASE is an expression without parentheses, in both the searched form
          (CASE WHEN cond THEN v ... END) and the simple form (CASE x WHEN v
          THEN ... END). SQL's rule is kept: the first match wins and a missing
          ELSE is NULL. }
        if fn = 'CASE' then
          begin
            FLex.Next;
            searched := Peek_Word('WHEN');
            if not searched then
              begin
                a := Parse_Or;
                if FErr <> '' then
                    exit;
              end;
            Result := Unassigned;
            while Take_Word('WHEN') do
              begin
                v := Parse_Or;
                if FErr <> '' then
                    exit;
                if searched then
                    hit := Boolean(v)
                else
                  begin
                    cc := Compare_Values(a, v, known);
                    hit := known and (cc = 0);
                  end;
                if not Take_Word('THEN') then
                  begin
                    FErr := 'CASE expects THEN';
                    exit;
                  end;
                v := Parse_Or;
                if FErr <> '' then
                    exit;
                if hit and (VarType(Result) = varEmpty) then
                    Result := v;
              end;
            if Take_Word('ELSE') then
              begin
                v := Parse_Or;
                if FErr <> '' then
                    exit;
                if VarType(Result) = varEmpty then
                    Result := v;
              end;
            if not Take_Word('END') then
              begin
                FErr := 'CASE expects END';
                exit;
              end;
            if VarType(Result) = varEmpty then
                Result := Null;
            exit;
          end;
        FLex.Next;
        if (FLex.Tok.Kind <> ltOp) or (FLex.Tok.Text <> '(') then
          begin
            FErr := 'unknown name ' + fn;
            exit;
          end;
        FLex.Next;
        if (FLex.Tok.Kind = ltOp) and (FLex.Tok.Text = ')') then
          begin
            { No arguments: the only ones here are the facts about the previous
              statement, which a script branches on. }
            FLex.Next;
            if (fn = 'ROW_COUNT') or (fn = 'FOUND_ROWS') then
                Result := FOwner.Last_Row_Count
            else
              begin
                FErr := fn + ' needs arguments';
                exit;
              end;
            exit;
          end;
        if fn = 'COALESCE' then
          begin
            { Read one at a time and stop at the first non NULL: COALESCE(a,
              1/0) must not divide by zero when a is there. }
            Result := Null;
            while True do
              begin
                a := Parse_Or;
                if FErr <> '' then
                    exit;
                if (VarType(Result) = varEmpty) or (VarType(Result) = varNull) then
                    Result := a;
                if (FLex.Tok.Kind = ltOp) and (FLex.Tok.Text = ',') then
                    FLex.Next
                else
                    break;
              end;
          end
        else
          begin
            Read_Args;
            if FErr <> '' then
                exit;
            if (fn = 'IFNULL') or (fn = 'NVL') then
              begin
                if (VarType(args[0]) = varNull) or (VarType(args[0]) = varEmpty) then
                    Result := args[1]
                else
                    Result := args[0];
              end
            else if (fn = 'LEN') or (fn = 'LENGTH') or (fn = 'CHAR_LENGTH') or
              (fn = 'OCTET_LENGTH') then
                Result := Length(Arg_Text(0))
            else if fn = 'UPPER' then
                Result := UpperCase(Arg_Text(0))
            else if fn = 'LOWER' then
                Result := LowerCase(Arg_Text(0))
            else if fn = 'TRIM' then
                Result := Trim(Arg_Text(0))
            else if fn = 'LTRIM' then
                Result := TrimLeft(Arg_Text(0))
            else if fn = 'RTRIM' then
                Result := TrimRight(Arg_Text(0))
            else if fn = 'STR' then
                Result := Arg_Text(0)
            else if fn = 'CONCAT' then
              begin
                Result := '';
                for i := 0 to n_args - 1 do
                    Result := Str_Of(Result) + Arg_Text(i);
              end
            else if fn = 'CONCAT_WS' then
              begin
                Result := '';
                for i := 1 to n_args - 1 do
                  begin
                    if i > 1 then
                        Result := Str_Of(Result) + Arg_Text(0);
                    Result := Str_Of(Result) + Arg_Text(i);
                  end;
              end
            else if fn = 'ABS' then
                Result := Abs(Arg_Num(0))
            else if fn = 'INT' then
                Result := Int(Arg_Num(0))
            else if (fn = 'CEIL') or (fn = 'CEILING') then
                Result := Ceil(Arg_Num(0))
            else if fn = 'FLOOR' then
                Result := Floor(Arg_Num(0))
            else if fn = 'SIGN' then
              begin
                if Arg_Num(0) > 0 then
                    Result := 1
                else if Arg_Num(0) < 0 then
                    Result := -1
                else
                    Result := 0;
              end
            else if fn = 'SQRT' then
              begin
                if Arg_Num(0) < 0 then
                  begin
                    FErr := 'SQRT of a negative number';
                    exit;
                  end;
                Result := Sqrt(Arg_Num(0));
              end
            else if (fn = 'POWER') or (fn = 'POW') then
                Result := Power(Arg_Num(0), Arg_Num(1))
            else if fn = 'MOD' then
              begin
                if Arg_Num(1) = 0 then
                  begin
                    FErr := 'division by zero';
                    exit;
                  end;
                Result := Trunc(Arg_Num(0)) mod Trunc(Arg_Num(1));
              end
            else if fn = 'ROUND' then
              begin
                if n_args > 1 then
                    Result := Round(Arg_Num(0) * Power(10, Arg_Num(1))) / Power(10, Arg_Num(1))
                else
                    Result := Round(Arg_Num(0));
              end
            else if fn = 'NULLIF' then
              begin
                cc := Compare_Values(args[0], args[1], known);
                if known and (cc = 0) then
                    Result := Null
                else
                    Result := args[0];
              end
            else if fn = 'GREATEST' then
              begin
                Result := args[0];
                for i := 1 to n_args - 1 do
                  begin
                    cc := Compare_Values(Result, args[i], known);
                    if known and (cc < 0) then
                        Result := args[i];
                  end;
              end
            else if fn = 'LEAST' then
              begin
                Result := args[0];
                for i := 1 to n_args - 1 do
                  begin
                    cc := Compare_Values(Result, args[i], known);
                    if known and (cc > 0) then
                        Result := args[i];
                  end;
              end
            else if (fn = 'SUBSTR') or (fn = 'SUBSTRING') then
              begin
                if n_args > 2 then
                    Result := Str_Sub(Arg_Text(0), Round(Arg_Num(1)), Round(Arg_Num(2)))
                else
                    Result := Str_Sub(Arg_Text(0), Round(Arg_Num(1)), MaxInt div 4);
              end
            else if fn = 'LEFT' then
                Result := Str_Sub(Arg_Text(0), 1, Round(Arg_Num(1)))
            else if fn = 'RIGHT' then
                Result := Str_Sub(Arg_Text(0), Length(Arg_Text(0)) - Round(Arg_Num(1)) + 1,
                  Round(Arg_Num(1)))
            else if (fn = 'LPAD') or (fn = 'RPAD') then
              begin
                { Pad to a length with a pattern, MySQL's rule: a result longer
                  than the asked length is cut, so LPAD(x, 2, '-') is a truncation
                  and not a contradiction. }
                v := Arg_Text(0);
                nm := Arg_Text(2);
                if nm = '' then
                    nm := ' ';
                while Length(Str_Of(v)) < Round(Arg_Num(1)) do
                  begin
                    if fn = 'LPAD' then
                        v := nm + Str_Of(v)
                    else
                        v := Str_Of(v) + nm;
                  end;
                Result := Str_Sub(Str_Of(v), 1, Round(Arg_Num(1)));
                if fn = 'RPAD' then
                    Result := Str_Sub(Str_Of(v), Length(Str_Of(v)) - Round(Arg_Num(1)) + 1,
                      Round(Arg_Num(1)));
              end
            else if fn = 'INSTR' then
                Result := Pos(Arg_Text(1), Arg_Text(0))
            else if fn = 'REPLACE' then
              begin
                { Two arguments remove every hit, which is the shape the earlier
                  version had and scripts already use; three arguments are
                  MySQL's REPLACE(s, from, to). }
                if n_args > 2 then
                    Result := StringReplace(Arg_Text(0), Arg_Text(1), Arg_Text(2), [rfReplaceAll])
                else
                    Result := StringReplace(Arg_Text(0), Arg_Text(1), '', [rfReplaceAll]);
              end
            else
              begin
                FErr := 'unknown function ' + fn;
                exit;
              end;
          end;
        if (FLex.Tok.Kind <> ltOp) or (FLex.Tok.Text <> ')') then
          begin
            FErr := 'missing ) after function call';
            exit;
          end;
        FLex.Next;
      end;
    ltOp:
      begin
        if FLex.Tok.Text = '(' then
          begin
            FLex.Next;
            Result := Parse_Or;
            if FErr <> '' then
                exit;
            if (FLex.Tok.Kind <> ltOp) or (FLex.Tok.Text <> ')') then
              begin
                FErr := 'missing )';
                exit;
              end;
            FLex.Next;
          end
        else
          begin
            FErr := 'unexpected ' + FLex.Tok.Text;
            exit;
          end;
      end;
  else
    FErr := 'expression ended early';
  end;
end;
function TZDB2LangParser.Parse_Unary: Variant;
begin
  if (FLex.Tok.Kind = ltOp) and (FLex.Tok.Text = '-') then
    begin
      FLex.Next;
      Result := -Double(Parse_Unary);
      exit;
    end;
  if (FLex.Tok.Kind = ltOp) and (FLex.Tok.Text = '+') then
    begin
      FLex.Next;
      Result := Parse_Unary;
      exit;
    end;
  Result := Parse_Primary;
end;

function TZDB2LangParser.Parse_Mul: Variant;
var
  op: string;
  a, b: Variant;
  da, db: Double;
  ok: Boolean;
begin
  Result := Parse_Unary;
  while (FErr = '') and (FLex.Tok.Kind = ltOp) and ((FLex.Tok.Text = '*') or (FLex.Tok.Text = '/') or (FLex.Tok.Text = '%')) do
    begin
      op := FLex.Tok.Text;
      FLex.Next;
      a := Result;
      b := Parse_Unary;
      if FErr <> '' then
          exit;
      As_Number(a, da, ok);
      if not ok then
        begin
          FErr := 'left side of ' + op + ' is not a number';
          exit;
        end;
      As_Number(b, db, ok);
      if not ok then
        begin
          FErr := 'right side of ' + op + ' is not a number';
          exit;
        end;
      if op = '*' then
          Result := da * db
      else if op = '/' then
        begin
          if db = 0 then
            begin
              FErr := 'division by zero';
              exit;
            end;
          Result := da / db;
        end
      else
        begin
          if db = 0 then
            begin
              FErr := 'division by zero';
              exit;
            end;
          Result := Trunc(da) mod Trunc(db);
        end;
    end;
end;

function TZDB2LangParser.Parse_Add: Variant;
var
  op: string;
  a, b: Variant;
  da, db: Double;
  ok, sa, sb: Boolean;
begin
  Result := Parse_Mul;
  while (FErr = '') and (FLex.Tok.Kind = ltOp) and
    ((FLex.Tok.Text = '+') or (FLex.Tok.Text = '-') or (FLex.Tok.Text = '||')) do
    begin
      op := FLex.Tok.Text;
      FLex.Next;
      a := Result;
      b := Parse_Mul;
      if FErr <> '' then
          exit;
      if op = '||' then
        begin
          Result := Str_Of(a) + Str_Of(b);
          continue;
        end;
      { + is numeric when both sides are numbers; when either side is text it
        concatenates, which is what a log line wants and what Perl and MySQL's
        CONCAT users expect from a scripting layer. }
      sa := As_Number(a, da, ok);
      sb := As_Number(b, db, ok);
      if (op = '+') and ((not sa) or (not sb) or Is_Text_Variant(a) or
        Is_Text_Variant(b)) then
        begin
          Result := Str_Of(a) + Str_Of(b);
          continue;
        end;
      if (not sa) or (not sb) then
        begin
          FErr := 'arithmetic on a non number';
          exit;
        end;
      if op = '+' then
          Result := da + db
      else
          Result := da - db;
    end;
end;

function TZDB2LangParser.Parse_Cmp: Variant;
var
  op, w: string;
  b, c: Variant;
  cmp: Integer;
  known, neg, hit: Boolean;

  { The comparison operators, written once so BETWEEN reuses the same rule. }
  function Apply(const A, B: Variant; const Op_: string; out Hit: Boolean): Boolean;
  var
    cc: Integer;
    kn: Boolean;
  begin
    cc := Compare_Values(A, B, kn);
    Hit := False;
    Result := kn;
    if not kn then
        exit;
    if Op_ = '=' then
        Hit := cc = 0
    else if (Op_ = '<>') or (Op_ = '!=') then
        Hit := cc <> 0
    else if Op_ = '<' then
        Hit := cc < 0
    else if Op_ = '<=' then
        Hit := cc <= 0
    else if Op_ = '>' then
        Hit := cc > 0
    else
        Hit := cc >= 0;
  end;

begin
  Result := Parse_Add;
  while (FErr = '') and (FLex.Tok.Kind = ltOp) and
    ((FLex.Tok.Text = '=') or (FLex.Tok.Text = '<>') or (FLex.Tok.Text = '!=') or
    (FLex.Tok.Text = '<') or (FLex.Tok.Text = '<=') or (FLex.Tok.Text = '>') or (FLex.Tok.Text = '>=')) do
    begin
      op := FLex.Tok.Text;
      FLex.Next;
      b := Parse_Add;
      if FErr <> '' then
          exit;
      if not Apply(Result, b, op, hit) then
          Result := False
      else
          Result := hit;
    end;
  { LIKE, IS [NOT] NULL, [NOT] IN and [NOT] BETWEEN bind at comparison level, so
    `a LIKE 'x%' AND b` composes and `n BETWEEN 1 AND 3` does not read the
    second AND as a conjunction. }
  while (FErr = '') and (FLex.Tok.Kind = ltIdent) do
    begin
      neg := False;
      w := UpperCase(FLex.Tok.Text);
      if w = 'NOT' then
        begin
          FLex.Next;
          neg := True;
          if FLex.Tok.Kind <> ltIdent then
            begin
              FErr := 'NOT expects LIKE, IN or BETWEEN';
              exit;
            end;
          w := UpperCase(FLex.Tok.Text);
        end;
      if w = 'IS' then
        begin
          if neg then
            begin
              FErr := 'IS does not take a NOT in front';
              exit;
            end;
          FLex.Next;
          if Take_Word('NULL') then
              Result := (VarType(Result) = varNull) or (VarType(Result) = varEmpty)
          else if Take_Word('NOT') then
            begin
              if not Take_Word('NULL') then
                begin
                  FErr := 'IS NOT expects NULL';
                  exit;
                end;
              Result := not ((VarType(Result) = varNull) or (VarType(Result) = varEmpty));
            end
          else
            begin
              FErr := 'IS expects NULL';
              exit;
            end;
          continue;
        end;
      if w = 'LIKE' then
        begin
          FLex.Next;
          b := Parse_Add;
          if FErr <> '' then
              exit;
          hit := Like_Match(Str_Of(Result), Str_Of(b));
          if neg then
              hit := not hit;
          Result := hit;
          continue;
        end;
      if w = 'IN' then
        begin
          { A value list, the form a maintenance script writes. A subquery in
            the list is SQL's job and is not accepted here. }
          FLex.Next;
          if (FLex.Tok.Kind <> ltOp) or (FLex.Tok.Text <> '(') then
            begin
              FErr := 'IN expects a parenthesised list';
              exit;
            end;
          FLex.Next;
          hit := False;
          while True do
            begin
              b := Parse_Or;
              if FErr <> '' then
                  exit;
              cmp := Compare_Values(Result, b, known);
              if known and (cmp = 0) then
                  hit := True;
              if (FLex.Tok.Kind = ltOp) and (FLex.Tok.Text = ',') then
                  FLex.Next
              else
                  break;
            end;
          if (FLex.Tok.Kind <> ltOp) or (FLex.Tok.Text <> ')') then
            begin
              FErr := 'missing ) after the IN list';
              exit;
            end;
          FLex.Next;
          if neg then
              hit := not hit;
          Result := hit;
          continue;
        end;
      if w = 'BETWEEN' then
        begin
          FLex.Next;
          b := Parse_Add;
          if FErr <> '' then
              exit;
          if not Take_Word('AND') then
            begin
              FErr := 'BETWEEN expects AND';
              exit;
            end;
          c := Parse_Add;
          if FErr <> '' then
              exit;
          hit := False;
          cmp := Compare_Values(Result, b, known);
          if known and (cmp >= 0) then
            begin
              cmp := Compare_Values(Result, c, known);
              hit := known and (cmp <= 0);
            end;
          if neg then
              hit := not hit;
          Result := hit;
          continue;
        end;
      if neg then
        begin
          FErr := 'NOT expects LIKE, IN or BETWEEN';
          exit;
        end;
      break;
    end;
end;
function TZDB2LangParser.Parse_Not: Variant;
begin
  if Take_Word('NOT') then
    begin
      Result := not Boolean(Parse_Cmp);
      exit;
    end;
  Result := Parse_Cmp;
end;

function TZDB2LangParser.Parse_And: Variant;
var
  a, b: Variant;
begin
  Result := Parse_Not;
  while (FErr = '') and Take_Word('AND') do
    begin
      a := Result;
      b := Parse_Not;
      if FErr <> '' then
          exit;
      Result := Boolean(a) and Boolean(b);
    end;
end;

function TZDB2LangParser.Parse_Or: Variant;
var
  a, b: Variant;
begin
  Result := Parse_And;
  while (FErr = '') and Take_Word('OR') do
    begin
      a := Result;
      b := Parse_And;
      if FErr <> '' then
          exit;
      Result := Boolean(a) or Boolean(b);
    end;
end;

function TZDB2LangParser.Parse(out V: Variant): Boolean;
begin
  V := Parse_Or;
  Result := FErr = '';
  if Result and (FLex.Tok.Kind <> ltEnd) then
    begin
      Result := False;
      FErr := 'trailing text near "' + FLex.Tok.Text + '"';
    end;
end;

{ ------------------------------------------------------------- program }

constructor TZDB2ScriptLang.Create(const Dir_: U_String);
begin
  inherited Create;
  FDir := Dir_;
  FMax_Loop := 100000;
  FStmt := TZDB2Script.Create(Dir_);
  FStmt.Stop_On_Error := True;
end;

destructor TZDB2ScriptLang.Destroy;
begin
  DisposeObject(FStmt);
  inherited Destroy;
end;

function TZDB2ScriptLang.Var_Idx(const Name_: string; Create_: Boolean): Integer;
var
  i: Integer;
begin
  for i := 0 to Length(FVars) - 1 do
    if CompareText(FVars[i].Name_, Name_) = 0 then
      begin
        Result := i;
        exit;
      end;
  if not Create_ then
    begin
      Result := -1;
      exit;
    end;
  Result := Length(FVars);
  SetLength(FVars, Result + 1);
  FVars[Result].Name_ := Name_;
  FVars[Result].Value := Null;
end;

procedure TZDB2ScriptLang.Set_Var(const Name_: string; const V: Variant);
var
  i: Integer;
begin
  { Lookup and store are two statements on purpose: Var_Idx may grow FVars, and
    indexing the array in the same expression lets a compiler read the old
    pointer before the call reallocates the array. }
  i := Var_Idx(Name_, True);
  FVars[i].Value := V;
end;

function TZDB2ScriptLang.Get_Var(const Name_: string; out V: Variant): Boolean;
var
  i: Integer;
begin
  i := Var_Idx(Name_, False);
  Result := i >= 0;
  if Result then
      V := FVars[i].Value
  else
      V := Null;
end;

function TZDB2ScriptLang.Eval_Value(const Expr: string; out V: Variant; out Msg: string): Boolean;
var
  p: TZDB2LangParser;
begin
  V := Null;
  Msg := '';
  p := TZDB2LangParser.Create(Self, Expr);
  try
    Result := p.Parse(V);
    if not Result then
        Msg := p.Err;
  finally
    p.Free;
  end;
end;

function TZDB2ScriptLang.Eval(const Expr: string; out V: Variant; out Msg: string): Boolean;
begin
  Result := Eval_Value(Expr, V, Msg);
end;

function TZDB2ScriptLang.Expand_Stmt(const S: string): string;
var
  i, st: Integer;
  nm: string;
  v: Variant;
  in_str: Boolean;

  { A value written into SQL text has to be a SQL literal: text is quoted and
    its own quotes are doubled, NULL stays the SQL keyword, everything else is
    printed the way PRINT prints it. }
  function Lit_Of(const V_: Variant): string;
  var
    t: TVarType;
  begin
    t := VarType(V_);
    if (t = varNull) or (t = varEmpty) then
        Result := 'NULL'
    else if Is_Text_Variant(V_) then
        Result := '''' + StringReplace(Str_Of(V_), '''', '''''', [rfReplaceAll]) + ''''
    else
        Result := Str_Of(V_);
  end;

begin
  Result := '';
  in_str := False;
  i := 1;
  while i <= Length(S) do
    begin
      { A '@' inside a quoted literal belongs to the literal, not to a name. }
      if S[i] = '''' then
        begin
          in_str := not in_str;
          Result := Result + S[i];
          inc(i);
          continue;
        end;
      if (not in_str) and (S[i] = '@') then
        begin
          st := i;
          inc(i);
          nm := '';
          while (i <= Length(S)) and
            (((S[i] >= 'A') and (S[i] <= 'Z')) or ((S[i] >= 'a') and (S[i] <= 'z')) or
            ((S[i] >= '0') and (S[i] <= '9')) or (S[i] = '_') or (S[i] = '.')) do
            begin
              nm := nm + S[i];
              inc(i);
            end;
          if (nm <> '') and Get_Var(nm, v) then
              Result := Result + Lit_Of(v)
          else
              { Unknown name: the text is passed on unchanged so the statement
                layer reports what it does not understand. }
              Result := Result + Copy(S, st, i - st);
          continue;
        end;
      Result := Result + S[i];
      inc(i);
    end;
end;

{ Removes SQL comments from one statement. The splitter already knows where a
  comment starts and ends, but it has to keep the text so positions stay usable;
  the compiler is the place where a comment must disappear, because a statement
  that begins with '--' is not a statement. Quoted text is left alone, and a
  comment collapses to a single space so removing it cannot glue two tokens. }
function Strip_Comments(const S: string): string;
var
  i: Integer;
  in_str, in_line_c, in_blk_c: Boolean;
  c, prev: Char;
begin
  Result := '';
  in_str := False;
  in_line_c := False;
  in_blk_c := False;
  prev := #0;
  i := 1;
  while i <= Length(S) do
    begin
      c := S[i];
      if in_line_c then
        begin
          if c = #10 then
            begin
              in_line_c := False;
              Result := Result + ' ';
            end;
          inc(i);
          prev := c;
          continue;
        end;
      if in_blk_c then
        begin
          if (c = '/') and (prev = '*') then
            begin
              in_blk_c := False;
              Result := Result + ' ';
            end;
          inc(i);
          prev := c;
          continue;
        end;
      if in_str then
        begin
          Result := Result + c;
          if c = '''' then
            begin
              if (i < Length(S)) and (S[i + 1] = '''') then
                begin
                  Result := Result + '''';
                  inc(i, 2);
                  prev := '''';
                  continue;
                end;
              in_str := False;
            end;
          inc(i);
          prev := c;
          continue;
        end;
      if c = '''' then
        begin
          in_str := True;
          Result := Result + c;
          inc(i);
          prev := c;
          continue;
        end;
      if (c = '-') and (i < Length(S)) and (S[i + 1] = '-') then
        begin
          in_line_c := True;
          inc(i, 2);
          prev := '-';
          continue;
        end;
      if (c = '/') and (i < Length(S)) and (S[i + 1] = '*') then
        begin
          in_blk_c := True;
          inc(i, 2);
          prev := '*';
          continue;
        end;
      Result := Result + c;
      inc(i);
      prev := c;
    end;
end;

{ Splits a program into statements. A ';' ends one only outside a literal and
  outside a comment, which is the rule the statement runner already documents;
  the block keywords are NOT separators, so IF ... THEN ... END IF is one
  statement per clause and the compiler walks them in order. }
function Split_Program(const S: string; out Texts: TStringList; out Lines: TStringList; out Err: string): Boolean;
var
  i, start, start_line, line: Integer;
  in_str, in_line_c, in_blk_c: Boolean;
  c, prev: Char;
  buf: string;

  procedure Flush(Stop_At: Integer);
  var
    k, ln: Integer;
  begin
    buf := Trim(Strip_Comments(Copy(S, start, Stop_At - start)));
    if buf <> '' then
      begin
        { A statement that follows a line break belongs to the later line: the
          blank run in front of it is where the newlines are. }
        ln := start_line;
        for k := start to Stop_At - 1 do
          begin
            if S[k] > ' ' then
                break;
            if S[k] = #10 then
                inc(ln);
          end;
        Texts.Add(buf);
        Lines.Add(IntToStr(ln));
      end;
  end;

begin
  Result := False;
  Err := '';
  Texts := TStringList.Create;
  Lines := TStringList.Create;
  in_str := False;
  in_line_c := False;
  in_blk_c := False;
  prev := #0;
  start := 1;
  start_line := 1;
  line := 1;
  i := 1;
  while i <= Length(S) do
    begin
      c := S[i];
      if c = #10 then
          inc(line);
      if in_line_c then
        begin
          if c = #10 then
              in_line_c := False;
          inc(i);
          prev := c;
          continue;
        end;
      if in_blk_c then
        begin
          if (c = '/') and (prev = '*') then
              in_blk_c := False;
          inc(i);
          prev := c;
          continue;
        end;
      if in_str then
        begin
          if c = '''' then
            begin
              if (i < Length(S)) and (S[i + 1] = '''') then
                begin
                  inc(i, 2);
                  prev := '''';
                  continue;
                end;
              in_str := False;
            end;
          inc(i);
          prev := c;
          continue;
        end;
      if c = '''' then
        begin
          in_str := True;
          inc(i);
          prev := c;
          continue;
        end;
      if (c = '-') and (i < Length(S)) and (S[i + 1] = '-') then
        begin
          in_line_c := True;
          inc(i, 2);
          prev := '-';
          continue;
        end;
      if (c = '/') and (i < Length(S)) and (S[i + 1] = '*') then
        begin
          in_blk_c := True;
          inc(i, 2);
          prev := '*';
          continue;
        end;
      if c = ';' then
        begin
          Flush(i);
          start := i + 1;
          start_line := line;
          inc(i);
          prev := c;
          continue;
        end;
      inc(i);
      prev := c;
    end;
  if in_str then
    begin
      Err := 'unterminated string literal';
      exit;
    end;
  if in_blk_c then
    begin
      Err := 'unterminated block comment';
      exit;
    end;
  Flush(Length(S) + 1);
  Result := True;
end;

function First_Word(const S: string): string; forward;

{ A block header and its first body statement share one ';' separated chunk:
  "IF @n = 0 THEN PRINT 'zero'" arrives as a single statement, because there is
  no semicolon after THEN. The compiler wants one statement per entry, so the
  header is cut off the front and the remainder is put back for another pass.
  The keyword search ignores case and looks for the first occurrence, which is
  the header keyword itself; a THEN or DO inside a quoted string is the one
  documented limit of this pass. }
{ True when the text is one bare identifier: a label is that and nothing else,
  so SET a = 1 is never mistaken for a labelled statement. }
function Is_Ident_Text(const S: string): Boolean;
var
  i: Integer;
begin
  Result := S <> '';
  if not Result then
      exit;
  for i := 1 to Length(S) do
    if not (((S[i] >= 'a') and (S[i] <= 'z')) or ((S[i] >= 'A') and (S[i] <= 'Z')) or
      ((S[i] >= '0') and (S[i] <= '9')) or (S[i] = '_')) then
      begin
        Result := False;
        exit;
      end;
end;

{ Splits on commas that are not inside parentheses or a text literal: what
  SET @a = 1, @b = 2 and a multi column INTO need. The caller frees the list. }
function Split_Top_Commas(const S: string): TStringList;
var
  i, lvl: Integer;
  part: string;
  in_str: Boolean;
begin
  Result := TStringList.Create;
  part := '';
  lvl := 0;
  in_str := False;
  i := 1;
  while i <= Length(S) do
    begin
      if in_str then
        begin
          if S[i] = '''' then
            begin
              if (i < Length(S)) and (S[i + 1] = '''') then
                begin
                  part := part + '''''';
                  inc(i, 2);
                  continue;
                end;
              in_str := False;
            end;
          part := part + S[i];
          inc(i);
          continue;
        end;
      if S[i] = '''' then
        begin
          in_str := True;
          part := part + S[i];
          inc(i);
          continue;
        end;
      if S[i] = '(' then
          inc(lvl)
      else if S[i] = ')' then
        begin
          if lvl > 0 then
              dec(lvl);
        end
      else if (S[i] = ',') and (lvl = 0) then
        begin
          Result.Add(Trim(part));
          part := '';
          inc(i);
          continue;
        end;
      part := part + S[i];
      inc(i);
    end;
  if Trim(part) <> '' then
      Result.Add(Trim(part));
end;

procedure Normalize_Blocks(Texts, Lines: TStringList);
var
  i, guard, at: Integer;
  s, w, rest, head, ln: string;

  function Find_Keyword(const Hay, Kw: string): Integer;
  begin
    Result := Pos(' ' + Kw, UpperCase(Hay));
    if Result = 0 then
        Result := Pos(#9 + Kw, UpperCase(Hay));
  end;

begin
  guard := 0;
  i := 0;
  while i < Texts.Count do
    begin
      inc(guard);
      if guard > 100000 then
          exit;
      s := Texts[i];
      w := First_Word(s);
      rest := '';
      head := '';
      if (w = 'IF') or (w = 'ELSEIF') then
        begin
          at := Find_Keyword(s, 'THEN');
          if at > 0 then
            begin
              { at is the blank before THEN, so the header runs to at + 4 and
                the body starts right after it. }
              head := Trim(Copy(s, 1, at + 4));
              rest := Trim(Copy(s, at + 5, Length(s)));
            end;
        end
      else if (w = 'WHILE') or (w = 'FOR') then
        begin
          at := Find_Keyword(s, 'DO');
          if at > 0 then
            begin
              head := Trim(Copy(s, 1, at + 2));
              rest := Trim(Copy(s, at + 3, Length(s)));
            end;
        end
      else if w = 'EXCEPTION' then
        begin
          { EXCEPTION WHEN OTHERS THEN <handler body>: the header ends at THEN,
            so the handler body becomes a statement of its own and the ';' that
            ends it is not hidden inside the header. }
          at := Find_Keyword(s, 'THEN');
          if at > 0 then
            begin
              head := Trim(Copy(s, 1, at + 4));
              rest := Trim(Copy(s, at + 5, Length(s)));
            end;
        end
      else if (w = 'BEGIN') or (w = 'ELSE') or (w = 'REPEAT') or (w = 'LOOP') then
        begin
          { BEGIN, ELSE, REPEAT and LOOP are the headers with no terminator word,
            so the split is simply after the keyword. The last two need it just
            as much as BEGIN does: the ';' splitter glues their first statement
            onto the header when the script puts them on one line. }
          at := Pos(w, UpperCase(s));
          head := Copy(s, 1, at + Length(w) - 1);
          rest := Trim(Copy(s, at + Length(w), Length(s)));
        end;
      if (head <> '') and (rest <> '') then
        begin
          ln := Lines[i];
          Texts[i] := head;
          Texts.Insert(i + 1, rest);
          Lines.Insert(i + 1, ln);
          continue;
        end;
      inc(i);
    end;
end;

function First_Word(const S: string): string;
var
  i: Integer;
begin
  i := 1;
  while (i <= Length(S)) and (S[i] <= ' ') do
      inc(i);
  Result := '';
  while (i <= Length(S)) and not (S[i] <= ' ') and (S[i] <> '(') do
    begin
      Result := Result + S[i];
      inc(i);
    end;
  Result := UpperCase(Result);
end;

function Strip_First_Word(const S: string; out Rest: string): Boolean;
var
  i: Integer;
begin
  i := 1;
  while (i <= Length(S)) and (S[i] <= ' ') do
      inc(i);
  while (i <= Length(S)) and not (S[i] <= ' ') and (S[i] <> '(') do
      inc(i);
  Rest := Trim(Copy(S, i, Length(S)));
  Result := True;
end;

function TZDB2ScriptLang.Compile(const Text_: string; out Err: string): Boolean;
var
  Texts, Lines: TStringList;
  parts: TStringList;
  i, k, p: Integer;
  w, rest, cond, fn, lbl: string;
  stack: array of record
    Kind: string;
    Head: Integer;
    Pending: array of Integer;
    { BREAK inside this loop jumps here once the loop's end is known. Kept per
      frame so a break in a nested loop cannot be patched by the outer one. }
    Breaks: array of Integer;
    { CONTINUE inside REPEAT cannot jump to the head: the test is emitted at
      UNTIL, at the tail. Those jumps are queued like breaks and patched when
      the loop closes. }
    Continues: array of Integer;
    Slot: Integer;
    { A loop may carry a label so LEAVE/ITERATE can name it. }
    Label_: string;
    { EXCEPTION state: the marker emitted at BEGIN, and whether this block is
      one that has an EXCEPTION clause at all. }
    Has_Handler: Boolean;
    Handler_Push: Integer;
  end;
  depth: Integer;
  stmt_count: Integer;

  function Emit(Op: TZDB2LangOp; Line_: Integer; const Name_, Expr_: string; Target_, Slot_: Integer): Integer;
  begin
    Result := Length(FProg);
    SetLength(FProg, Result + 1);
    FProg[Result].Op := Op;
    FProg[Result].Line := Line_;
    FProg[Result].Name_ := Name_;
    FProg[Result].Expr := Expr_;
    FProg[Result].Target := Target_;
    FProg[Result].Slot := Slot_;
  end;

  procedure Push(const Kind_: string; Head_: Integer);
  begin
    inc(depth);
    SetLength(stack, depth);
    stack[depth - 1].Kind := Kind_;
    stack[depth - 1].Head := Head_;
    stack[depth - 1].Slot := -1;
    stack[depth - 1].Label_ := '';
    stack[depth - 1].Has_Handler := False;
    stack[depth - 1].Handler_Push := -1;
    SetLength(stack[depth - 1].Pending, 0);
    SetLength(stack[depth - 1].Breaks, 0);
    SetLength(stack[depth - 1].Continues, 0);
  end;

  procedure Add_Pending(Jump: Integer);
  begin
    SetLength(stack[depth - 1].Pending, Length(stack[depth - 1].Pending) + 1);
    stack[depth - 1].Pending[Length(stack[depth - 1].Pending) - 1] := Jump;
  end;

  procedure Patch_Pending(To_: Integer);
  var
    k: Integer;
  begin
    for k := 0 to Length(stack[depth - 1].Pending) - 1 do
        FProg[stack[depth - 1].Pending[k]].Target := To_;
    SetLength(stack[depth - 1].Pending, 0);
  end;

  procedure Patch_One(Jump, To_: Integer);
  begin
    FProg[Jump].Target := To_;
  end;

  function Last_Pending: Integer;
  begin
    Result := stack[depth - 1].Pending[Length(stack[depth - 1].Pending) - 1];
  end;

  { The innermost frame that a BREAK or CONTINUE belongs to, or -1 when the
    statement is not inside a loop. A BEGIN block is transparent to this: it
    groups statements, it does not own iterations. }
  function Loop_Frame: Integer;
  var
    j: Integer;
  begin
    Result := -1;
    for j := depth - 1 downto 0 do
      if (stack[j].Kind = 'WHILE') or (stack[j].Kind = 'FOR') or
        (stack[j].Kind = 'LOOP') or (stack[j].Kind = 'REPEAT') then
          exit(j);
  end;

  { A label marks a loop so a statement inside it can leave or repeat that one
    instead of the innermost: LEAVE outer_loop, the MySQL spelling. }
  function Find_Labelled(const L: string): Integer;
  var
    j: Integer;
    w: string;
  begin
    Result := -1;
    w := LowerCase(Trim(L));
    for j := depth - 1 downto 0 do
      if (stack[j].Label_ = w) and ((stack[j].Kind = 'WHILE') or (stack[j].Kind = 'FOR') or
        (stack[j].Kind = 'LOOP') or (stack[j].Kind = 'REPEAT')) then
          exit(j);
  end;

  procedure Add_Break(Frame, Jump: Integer);
  begin
    SetLength(stack[Frame].Breaks, Length(stack[Frame].Breaks) + 1);
    stack[Frame].Breaks[Length(stack[Frame].Breaks) - 1] := Jump;
  end;

  procedure Patch_Breaks(Frame, To_: Integer);
  var
    j: Integer;
  begin
    for j := 0 to Length(stack[Frame].Breaks) - 1 do
        FProg[stack[Frame].Breaks[j]].Target := To_;
    SetLength(stack[Frame].Breaks, 0);
  end;

  procedure Add_Continue(Frame, Jump: Integer);
  begin
    SetLength(stack[Frame].Continues, Length(stack[Frame].Continues) + 1);
    stack[Frame].Continues[Length(stack[Frame].Continues) - 1] := Jump;
  end;

  procedure Patch_Continues(Frame, To_: Integer);
  var
    j: Integer;
  begin
    for j := 0 to Length(stack[Frame].Continues) - 1 do
        FProg[stack[Frame].Continues[j]].Target := To_;
    SetLength(stack[Frame].Continues, 0);
  end;

begin
  Result := False;
  Err := '';
  SetLength(FProg, 0);
  depth := 0;
  stmt_count := 0;
  if not Split_Program(Text_, Texts, Lines, Err) then
    begin
      Texts.Free;
      Lines.Free;
      exit;
    end;
  { A label is a bare word and a colon in front of a loop, MySQL's shape:
    outer_loop: LOOP ... END LOOP. It is pulled onto a statement of its own
    before block normalization, so the loop header is the first word there and
    a body written on the same line still gets split off. }
  i := 0;
  while i < Texts.Count do
    begin
      p := Pos(':', Texts[i]);
      if p > 1 then
        begin
          cond := Trim(Copy(Texts[i], 1, p - 1));
          if Is_Ident_Text(cond) then
            begin
              Texts[i] := Trim(Copy(Texts[i], p + 1, Length(Texts[i])));
              Texts.Insert(i, '@@label ' + LowerCase(cond));
              Lines.Insert(i, Lines[i]);
              inc(i);
            end;
        end;
      inc(i);
    end;
  Normalize_Blocks(Texts, Lines);
  try
    for i := 0 to Texts.Count - 1 do
      begin
        w := First_Word(Texts[i]);
        inc(stmt_count);
        if w = '@@LABEL' then
          begin
            lbl := Trim(Copy(Texts[i], 9, Length(Texts[i])));
            Continue;
          end;
        if (lbl <> '') and (w <> 'WHILE') and (w <> 'FOR') and (w <> 'LOOP') and (w <> 'REPEAT') then
          begin
            Err := 'label ' + lbl + ' must precede a loop';
            exit;
          end;
        if (w = 'SET') and (Pos('=', Texts[i]) > 0) then
          begin
            { SET @a = 1, @b = 2 is one statement in MySQL, and a script that
              initialises a group of counters writes it that way. The commas are
              split outside parentheses and literals, so SET @a = F(1, 2) stays
              one assignment. }
            Strip_First_Word(Texts[i], rest);
            parts := Split_Top_Commas(rest);
            try
              for p := 0 to parts.Count - 1 do
                begin
                  cond := parts[p];
                  if (Length(cond) < 2) or (cond[1] <> '@') then
                    begin
                      Err := 'SET expects @name = expression';
                      exit;
                    end;
                  Delete(cond, 1, 1);
                  fn := '';
                  while (Length(cond) > 0) and (cond[1] > ' ') and (cond[1] <> '=') do
                    begin
                      fn := fn + cond[1];
                      Delete(cond, 1, 1);
                    end;
                  { The blank between the name and '=' is not part of either. }
                  while (Length(cond) > 0) and (cond[1] <= ' ') do
                      Delete(cond, 1, 1);
                  if (Length(cond) = 0) or (cond[1] <> '=') then
                    begin
                      Err := 'SET expects @name = expression';
                      exit;
                    end;
                  Delete(cond, 1, 1);
                  Emit(loSet, StrToIntDef(Lines[i], 0), fn, Trim(cond), 0, 0);
                end;
            finally
              parts.Free;
            end;
          end
        else if (w = 'PRINT') or (w = 'ECHO') then
          begin
            Strip_First_Word(Texts[i], rest);
            Emit(loPrint, StrToIntDef(Lines[i], 0), '', rest, 0, 0);
          end
        else if w = 'RAISE' then
          begin
            Strip_First_Word(Texts[i], rest);
            Emit(loRaise, StrToIntDef(Lines[i], 0), '', rest, 0, 0);
          end
        else if (w = 'BREAK') or (w = 'LEAVE') then
          begin
            Strip_First_Word(Texts[i], rest);
            cond := Trim(rest);
            if cond = '' then
                k := Loop_Frame
            else
                k := Find_Labelled(cond);
            if k < 0 then
              begin
                if cond = '' then
                    Err := 'BREAK outside a loop'
                else
                    Err := 'no loop labelled ' + cond;
                exit;
              end;
            { The jump target is only known when the loop closes, so the
              instruction is emitted now and patched then. }
            Add_Break(k, Emit(loJump, StrToIntDef(Lines[i], 0), '', '', 0, 0));
          end
        else if (w = 'CONTINUE') or (w = 'ITERATE') then
          begin
            Strip_First_Word(Texts[i], rest);
            cond := Trim(rest);
            if cond = '' then
                k := Loop_Frame
            else
                k := Find_Labelled(cond);
            if k < 0 then
              begin
                if cond = '' then
                    Err := 'CONTINUE outside a loop'
                else
                    Err := 'no loop labelled ' + cond;
                exit;
              end;
            { The loop head already is the test of a WHILE and the advance step of
              a FOR, so continuing is a jump to it. REPEAT tests at the tail, so
              its continue is queued until UNTIL is reached. }
            if stack[k].Kind = 'REPEAT' then
                Add_Continue(k, Emit(loJump, StrToIntDef(Lines[i], 0), '', '', 0, 0))
            else
                Emit(loJump, StrToIntDef(Lines[i], 0), '', '', stack[k].Head, 0);
          end
        else if (w = 'SELECT') and (Pos(' INTO @', UpperCase(Texts[i])) > 0) then
          begin
            { SELECT ... INTO @v: the row set is not printed, the first row's
              first column lands in the variable, and a query that matched
              nothing leaves NULL. MySQL writes the variable between the column
              list and FROM, so the tail after the name is still part of the
              query and is put back. }
            k := Pos(' INTO @', UpperCase(Texts[i]));
            rest := Trim(Copy(Texts[i], 1, k - 1));
            { The names run to FROM, or to the end when a query keeps its table
              in a subquery. SELECT a, b INTO @x, @y FROM t takes the pair. }
            cond := Copy(Texts[i], k + 7, Length(Texts[i]));
            k := Pos(' FROM ', UpperCase(cond));
            if k > 0 then
              begin
                fn := Trim(Copy(cond, 1, k - 1));
                cond := Trim(Copy(cond, k, Length(cond)));
              end
            else
              begin
                fn := Trim(cond);
                cond := '';
              end;
            if cond <> '' then
                rest := rest + ' ' + cond;
            if fn = '' then
              begin
                Err := 'SELECT INTO expects @name';
                exit;
              end;

            Emit(loSelect_Into, StrToIntDef(Lines[i], 0), fn, rest, 0, 0);
          end
        else if (w = 'EXECUTE') or (w = 'EXEC') then
          begin
            { Dynamic SQL: the operand is evaluated at run time and the result is
              run as a statement. MySQL calls it PREPARE/EXECUTE, PL/pgSQL calls
              it EXECUTE, and a script that builds a DELETE from a loop variable
              needs one of the two spellings. }
            Strip_First_Word(Texts[i], rest);
            Emit(loExec, StrToIntDef(Lines[i], 0), '', rest, 0, 0);
          end
        else if w = 'IF' then
          begin
            Strip_First_Word(Texts[i], rest);
            cond := rest;
            { IF <cond> THEN : the THEN is the marker, the condition is what is
              between them. Searching from the end tolerates a THEN inside a
              string the condition built. }
            if Pos(' THEN', UpperCase(cond)) > 0 then
                cond := Trim(Copy(cond, 1, Pos(' THEN', UpperCase(cond)) - 1))
            else
              begin
                Err := 'IF expects THEN';
                exit;
              end;
            Push('IF', 0);
            Add_Pending(Emit(loJump_If_False, StrToIntDef(Lines[i], 0), '', cond, 0, 0));
          end
        else if w = 'ELSEIF' then
          begin
            if (depth = 0) or (stack[depth - 1].Kind <> 'IF') then
              begin
                Err := 'ELSEIF without IF';
                exit;
              end;
            Strip_First_Word(Texts[i], rest);
            if Pos(' THEN', UpperCase(rest)) > 0 then
                cond := Trim(Copy(rest, 1, Pos(' THEN', UpperCase(rest)) - 1))
            else
              begin
                Err := 'ELSEIF expects THEN';
                exit;
              end;
            Emit(loJump, StrToIntDef(Lines[i], 0), '', '', 0, 0);
            Patch_One(Last_Pending, Length(FProg));
            SetLength(stack[depth - 1].Pending, Length(stack[depth - 1].Pending) - 1);
            Add_Pending(Emit(loJump_If_False, StrToIntDef(Lines[i], 0), '', cond, 0, 0));
          end
        else if w = 'ELSE' then
          begin
            if (depth = 0) or (stack[depth - 1].Kind <> 'IF') then
              begin
                Err := 'ELSE without IF';
                exit;
              end;
            Emit(loJump, StrToIntDef(Lines[i], 0), '', '', 0, 0);
            Patch_One(Last_Pending, Length(FProg));
            SetLength(stack[depth - 1].Pending, Length(stack[depth - 1].Pending) - 1);
            Add_Pending(Length(FProg) - 1);
          end
        else if (w = 'END') and (UpperCase(Trim(Copy(Texts[i], 4, Length(Texts[i])))) = 'IF') then
          begin
            if (depth = 0) or (stack[depth - 1].Kind <> 'IF') then
              begin
                Err := 'END IF without IF';
                exit;
              end;
            Patch_Pending(Length(FProg));
            Patch_Breaks(depth - 1, Length(FProg));
            dec(depth);
          end
        else if w = 'WHILE' then
          begin
            Strip_First_Word(Texts[i], rest);
            if Pos(' DO', UpperCase(rest)) > 0 then
                cond := Trim(Copy(rest, 1, Pos(' DO', UpperCase(rest)) - 1))
            else
              begin
                Err := 'WHILE expects DO';
                exit;
              end;
            Push('WHILE', Length(FProg));
            stack[depth - 1].Label_ := lbl;
            lbl := '';
            Add_Pending(Emit(loJump_If_False, StrToIntDef(Lines[i], 0), '', cond, 0, 0));
          end
        else if (w = 'END') and (UpperCase(Trim(Copy(Texts[i], 4, Length(Texts[i])))) = 'WHILE') then
          begin
            if (depth = 0) or (stack[depth - 1].Kind <> 'WHILE') then
              begin
                Err := 'END WHILE without WHILE';
                exit;
              end;
            Emit(loJump, StrToIntDef(Lines[i], 0), '', '', stack[depth - 1].Head, 0);
            Patch_Pending(Length(FProg));
            Patch_Breaks(depth - 1, Length(FProg));
            dec(depth);
          end
        else if w = 'FOR' then
          begin
            Strip_First_Word(Texts[i], rest);
            if (Length(rest) < 2) or (rest[1] <> '@') then
              begin
                Err := 'FOR expects @name IN (SELECT ...) DO';
                exit;
              end;
            Delete(rest, 1, 1);
            fn := '';
            while (Length(rest) > 0) and (rest[1] > ' ') do
              begin
                fn := fn + rest[1];
                Delete(rest, 1, 1);
              end;
            rest := Trim(rest);
            if UpperCase(Copy(rest, 1, 2)) <> 'IN' then
              begin
                Err := 'FOR expects IN';
                exit;
              end;
            Delete(rest, 1, 2);
            rest := Trim(rest);
            if Pos(' DO', UpperCase(rest)) > 0 then
                cond := Trim(Copy(rest, 1, Pos(' DO', UpperCase(rest)) - 1))
            else
                cond := rest;
            if (Length(cond) > 1) and (cond[1] = '(') and (cond[Length(cond)] = ')') then
                cond := Trim(Copy(cond, 2, Length(cond) - 2));
            Push('FOR', 0);
            stack[depth - 1].Label_ := lbl;
            lbl := '';
            stack[depth - 1].Slot := Length(FCursors);
            SetLength(FCursors, Length(FCursors) + 1);
            Emit(loFor_Open, StrToIntDef(Lines[i], 0), fn, cond, 0, stack[depth - 1].Slot);
            { The NEXT instruction is the loop head: it advances the cursor and
              jumps past the body when the rows run out. }
            stack[depth - 1].Head := Length(FProg);
            Add_Pending(Emit(loFor_Next, StrToIntDef(Lines[i], 0), fn, '', 0, stack[depth - 1].Slot));
          end
        else if (w = 'END') and (UpperCase(Trim(Copy(Texts[i], 4, Length(Texts[i])))) = 'FOR') then
          begin
            if (depth = 0) or (stack[depth - 1].Kind <> 'FOR') then
              begin
                Err := 'END FOR without FOR';
                exit;
              end;
            Emit(loJump, StrToIntDef(Lines[i], 0), '', '', stack[depth - 1].Head, 0);
            Patch_Pending(Length(FProg));
            Patch_Breaks(depth - 1, Length(FProg));
            dec(depth);
          end
        else if w = 'LOOP' then
          begin
            { MySQL's unconditional loop, which ends only through BREAK. The head
              is the body itself, so END LOOP jumps straight back to it. }
            Push('LOOP', Length(FProg));
            stack[depth - 1].Label_ := lbl;
            lbl := '';
          end
        else if (w = 'END') and (UpperCase(Trim(Copy(Texts[i], 4, Length(Texts[i])))) = 'LOOP') then
          begin
            if (depth = 0) or (stack[depth - 1].Kind <> 'LOOP') then
              begin
                Err := 'END LOOP without LOOP';
                exit;
              end;
            Emit(loJump, StrToIntDef(Lines[i], 0), '', '', stack[depth - 1].Head, 0);
            Patch_Continues(depth - 1, stack[depth - 1].Head);
            Patch_Breaks(depth - 1, Length(FProg));
            dec(depth);
          end
        else if w = 'REPEAT' then
          begin
            { Pascal's repeat/until, which MySQL spells REPEAT ... END REPEAT. The
              body runs before the first test, which is the one thing WHILE
              cannot express without repeating the body outside the loop. }
            Push('REPEAT', Length(FProg));
            stack[depth - 1].Label_ := lbl;
            lbl := '';
          end
        else if w = 'UNTIL' then
          begin
            if (depth = 0) or (stack[depth - 1].Kind <> 'REPEAT') then
              begin
                Err := 'UNTIL without REPEAT';
                exit;
              end;
            Strip_First_Word(Texts[i], rest);
            if Trim(rest) = '' then
              begin
                Err := 'UNTIL expects a condition';
                exit;
              end;
            { Jump back while the test is false, so the exit point is simply the
              instruction after the conditional. }
            k := Emit(loJump_If_False, StrToIntDef(Lines[i], 0), '', Trim(rest), stack[depth - 1].Head, 0);
            Patch_Continues(depth - 1, k);
            Patch_Breaks(depth - 1, Length(FProg));
            dec(depth);
          end
        else if w = 'BEGIN' then
          begin
            Push('BEGIN', 0);
            { Emitted now and pointed at the handler when EXCEPTION appears, or
              switched off at END when the block has none. }
            stack[depth - 1].Handler_Push := Emit(loPush_Handler, StrToIntDef(Lines[i], 0), '', '', -1, 0);
          end
        else if w = 'EXCEPTION' then
          begin
            { PL/pgSQL's EXCEPTION section. WHEN OTHERS is the only condition
              accepted: a script that needs to tell failures apart can inspect
              the message it prints, and named conditions would need a server
              style error catalogue that this engine does not have. }
            if (depth = 0) or (stack[depth - 1].Kind <> 'BEGIN') then
              begin
                Err := 'EXCEPTION without BEGIN';
                exit;
              end;
            Strip_First_Word(Texts[i], rest);
            cond := Trim(rest);
            if (cond <> '') and (UpperCase(cond) <> 'WHEN OTHERS THEN') then
              begin
                Err := 'EXCEPTION accepts WHEN OTHERS THEN';
                exit;
              end;
            stack[depth - 1].Has_Handler := True;
            { The normal path skips the handler body, and the handler itself
              starts at the instruction after that jump. }
            Add_Pending(Emit(loJump, StrToIntDef(Lines[i], 0), '', '', 0, 0));
            FProg[stack[depth - 1].Handler_Push].Target := Length(FProg);
          end
        else if (w = 'END') and (Trim(Copy(Texts[i], 4, Length(Texts[i]))) = '') then
          begin
            if (depth = 0) or (stack[depth - 1].Kind <> 'BEGIN') then
              begin
                Err := 'END without BEGIN';
                exit;
              end;
            if stack[depth - 1].Has_Handler then
              begin
                { Reached without a failure: drop the handler, then the pending
                  jump carries control past the handler body to here. }
                Emit(loPop_Handler, StrToIntDef(Lines[i], 0), '', '', 0, 0);
                Patch_Pending(Length(FProg));
              end;
            dec(depth);
          end
        else
          begin
            Emit(loStmt, StrToIntDef(Lines[i], 0), '', Texts[i], 0, 0);
          end;
      end;
    if depth <> 0 then
      begin
        Err := 'unclosed ' + stack[depth - 1].Kind + ' block';
        exit;
      end;
    Result := True;
  finally
    Texts.Free;
    Lines.Free;
  end;
end;

function TZDB2ScriptLang.Run(const Text_: string): Boolean;
var
  err: string;
begin
  Result := False;
  FOut := '';
  FErr := '';
  SetLength(FCursors, 0);
  { Variables are not cleared here: Set_Var is how a host hands a value to a
    program, and a program that is rerun is expected to see what the host set.
    A caller that wants a clean sheet builds a new instance. }
  if not Compile(Text_, err) then
    begin
      FErr := err;
      exit;
    end;
  FCount := Length(FProg);
  Result := Exec;
end;

function TZDB2ScriptLang.Query(const SQL_: string; out Cols: TZDB2SQLNames;
  out Rows: TZDB2SQLRows; out Msg: string): Boolean;
begin
  Result := FStmt.Query(SQL_, Cols, Rows, Msg);
end;

function TZDB2ScriptLang.Run_File(const File_Name: U_String): Boolean;
var
  fs: TFileStream;
  buf: RawByteString;
  txt: string;
begin
  Result := False;
  FOut := '';
  FErr := '';
  try
    fs := TFileStream.Create(File_Name.Text, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(buf, fs.Size);
      if fs.Size > 0 then
          fs.ReadBuffer(buf[1], fs.Size);
    finally
      fs.Free;
    end;
  except
    on e: Exception do
      begin
        FErr := 'cannot read ' + File_Name.Text + ': ' + e.Message;
        exit;
      end;
  end;
  { The bytes are UTF-8 and are kept as bytes until the very end: converting
    them to a string through the ANSI code page would misread every byte above
    127 before the BOM could be recognised. }
  if (Length(buf) >= 3) and (buf[1] = #$EF) and (buf[2] = #$BB) and (buf[3] = #$BF) then
      Delete(buf, 1, 3);
  { A UTF-8 BOM is a byte order mark, not text; a script saved by Notepad has
    one and it must not become part of the first keyword. A decoder that kept
    it as U+FEFF is handled too, because that is what a stripped-by-nobody file
    looks like once decoded. }
  txt := ZDB2UTF8ToString(buf);
  if (Length(txt) > 0) and (txt[1] = #$FEFF) then
      Delete(txt, 1, 1);
  Result := Run(txt);
end;

function TZDB2ScriptLang.Exec: Boolean;
var
  pc, k, affected, guard, i: Integer;
  v: Variant;
  msg, s: string;
  kind: TZDB2ScriptKind;
  ok: Boolean;
  jumped: Boolean;
  cols: TZDB2SQLNames;
  rows_: TZDB2SQLRows;
  names: TStringList;

  { Every statement level failure goes through here: it becomes a catchable
    object, and Exec decides in one place whether an EXCEPTION block owns it. }
  procedure Fail(const Text_: string);
  begin
    raise EZDB2Lang_Fail.Create(Text_);
  end;

  function At_Line(const Text_: string): string;
  begin
    Result := Format('line %d: %s', [FProg[pc].Line, Text_]);
  end;

  procedure Emit_Line(const Text_: string);
  begin
    if FOut = '' then
        FOut := Text_
    else
        FOut := FOut + #10 + Text_;
  end;

begin
  Result := False;
  pc := 0;
  guard := 0;
  FErr := '';
  FLast_Row_Count := 0;
  SetLength(FHandlers, 0);
  while pc < Length(FProg) do
    begin
      jumped := False;
      inc(guard);
      try
        if guard > FMax_Loop * 10 then
            Fail(At_Line('program ran too long (loop guard)'));
        case FProg[pc].Op of
          loSet:
            begin
              if not Eval(FProg[pc].Expr, v, msg) then
                  Fail(At_Line(msg));
              Set_Var(FProg[pc].Name_, v);
            end;
          loPrint:
            begin
              if not Eval(FProg[pc].Expr, v, msg) then
                  Fail(At_Line(msg));
              Emit_Line(Str_Of(v));
            end;
          loRaise:
            begin
              if FProg[pc].Expr <> '' then
                begin
                  if not Eval(FProg[pc].Expr, v, msg) then
                      s := FProg[pc].Expr
                  else
                      s := Str_Of(v);
                end
              else
                  s := 'raised';
              Fail(At_Line(s));
            end;
          loJump:
            begin
              pc := FProg[pc].Target;
              jumped := True;
            end;
          loJump_If_False:
            begin
              if not Eval(FProg[pc].Expr, v, msg) then
                  Fail(At_Line(msg));
              if not Boolean(v) then
                begin
                  pc := FProg[pc].Target;
                  jumped := True;
                end;
            end;
          loFor_Open:
            begin
              k := FProg[pc].Slot;
              if not FStmt.Query(FProg[pc].Expr, FCursors[k].Cols, FCursors[k].Rows, msg) then
                  Fail(At_Line(msg));
              FCursors[k].Pos := 0;
              FCursors[k].Loop_Var := FProg[pc].Name_;
            end;
          loFor_Next:
            begin
              k := FProg[pc].Slot;
              ok := FCursors[k].Pos < Length(FCursors[k].Rows);
              if ok then
                begin
                  { The loop variable takes the first column and every column is
                    also available under its own name, which keeps the common
                    single column loop short without hiding the rest. }
                  if Length(FCursors[k].Cols) > 0 then
                      Set_Var(FCursors[k].Loop_Var, FCursors[k].Rows[FCursors[k].Pos][0]);
                  for i := 0 to Length(FCursors[k].Cols) - 1 do
                    begin
                      if i < Length(FCursors[k].Rows[FCursors[k].Pos]) then
                          Set_Var(FCursors[k].Cols[i], FCursors[k].Rows[FCursors[k].Pos][i]);
                    end;
                  inc(FCursors[k].Pos);
                  if FCursors[k].Pos > FMax_Loop then
                      Fail(At_Line(Format('FOR ran more than %d rows', [FMax_Loop])));
                end
              else
                begin
                  pc := FProg[pc].Target;
                  jumped := True;
                end;
            end;
          loExec:
            begin
              if not Eval(FProg[pc].Expr, v, msg) then
                  Fail(At_Line(msg));
              s := Str_Of(v);
              if s = '' then
                  Fail(At_Line('EXECUTE of an empty statement'));
              if not FStmt.Execute_Statement(Expand_Stmt(s), kind, affected, msg) then
                  Fail(At_Line(msg));
              FLast_Row_Count := affected;
              if (kind = skSQL) and FStmt.Last_Query then
                begin
                  FLast_Row_Count := FStmt.Last_Rows;
                  Emit_Line(Format('%d row(s)', [FStmt.Last_Rows]));
                end;
            end;
          loSelect_Into:
            begin
              { A value read out of a query, without printing the row set: what
                INTO means in MySQL and in PL/pgSQL. A query that matched nothing
                assigns NULL and is not an error, which keeps a "count the rows
                and branch" script simple. Several names take the first row's
                columns in order. }
              if not FStmt.Query(FProg[pc].Expr, cols, rows_, msg) then
                  Fail(At_Line(msg));
              names := Split_Top_Commas(FProg[pc].Name_);
              try
                for i := 0 to names.Count - 1 do
                  begin
                    s := Trim(names[i]);
                    if (s <> '') and (s[1] = '@') then
                        Delete(s, 1, 1);
                    if (Length(rows_) > 0) and (i < Length(rows_[0])) then
                        Set_Var(s, rows_[0][i])
                    else
                        Set_Var(s, Null);
                  end;
              finally
                names.Free;
              end;
              FLast_Row_Count := Length(rows_);
            end;
          loStmt:
            begin
              if not FStmt.Execute_Statement(Expand_Stmt(FProg[pc].Expr), kind, affected, msg) then
                  Fail(At_Line(msg));
              FLast_Row_Count := affected;
              { A statement that produced a row set is worth reporting when it
                is a SELECT: that is how a script says what it saw. A query that
                matched nothing prints 0, which is a fact the script may use. }
              if (kind = skSQL) and FStmt.Last_Query then
                begin
                  FLast_Row_Count := FStmt.Last_Rows;
                  Emit_Line(Format('%d row(s)', [FStmt.Last_Rows]));
                end;
            end;
          loPush_Handler:
            if FProg[pc].Target >= 0 then
              begin
                SetLength(FHandlers, Length(FHandlers) + 1);
                FHandlers[Length(FHandlers) - 1] := FProg[pc].Target;
              end;
          loPop_Handler:
            if Length(FHandlers) > 0 then
                SetLength(FHandlers, Length(FHandlers) - 1);
        end;
      except
        on e: EZDB2Lang_Fail do
          begin
            if Length(FHandlers) > 0 then
              begin
                { The innermost open block owns the failure: control continues
                  in its handler, and the handler is dropped so a second failure
                  inside it travels outwards. }
                pc := FHandlers[Length(FHandlers) - 1];
                SetLength(FHandlers, Length(FHandlers) - 1);
                jumped := True;
              end
            else
              begin
                FErr := e.Message;
                exit;
              end;
          end;
        on e: Exception do
          begin
            { A raw runtime exception (range check, access violation) is a bug
              in the engine or the expression, not a statement failure: it is
              reported with the line and stops, and no handler runs on it. }
            FErr := At_Line(e.Message);
            exit;
          end;
      end;
      { A target is an absolute instruction index, so a taken jump must not go
        through the increment that walks to the next instruction. }
      if not jumped then
          inc(pc);
    end;
  Result := True;
end;
function ZDB2Run_Program(const Dir_: U_String; const Text_: string;
  out Output_Text, Err: string): Boolean;
var
  lang: TZDB2ScriptLang;
begin
  lang := TZDB2ScriptLang.Create(Dir_);
  try
    Result := lang.Run(Text_);
    Output_Text := lang.Output_Text;
    Err := lang.Error_Text;
  finally
    DisposeObject(lang);
  end;
end;

function ZDB2Run_Program_File(const Dir_: U_String; const File_Name: U_String;
  out Output_Text, Err: string): Boolean;
var
  lang: TZDB2ScriptLang;
begin
  lang := TZDB2ScriptLang.Create(Dir_);
  try
    Result := lang.Run_File(File_Name);
    Output_Text := lang.Output_Text;
    Err := lang.Error_Text;
  finally
    DisposeObject(lang);
  end;
end;

end.

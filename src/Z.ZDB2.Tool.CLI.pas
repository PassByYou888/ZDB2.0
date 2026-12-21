unit Z.ZDB2.Tool.CLI;
{ The command line front end: the piece psql and the mysql client provide. One
  session opens a database folder, runs a script or a single command, prints a
  SELECT as a table, and offers the handful of meta commands a person needs
  while working at a database by hand.

  Rules taken from how the mature clients behave:

  * The exit code is the contract for a batch job, not the text: 0 all good,
    1 a statement failed, 2 the command line itself was wrong. A nightly task
    tests the code; a person reads the message.
  * Output and errors are two streams. What a run prints goes to Out, what
    stopped it goes to Err, so redirecting one never swallows the other.
  * A line starting with a backslash is a meta command handled here; every
    other line is language text and goes to Z.ZDB2.DataSet.Script.Lang. The tool
    therefore accepts plain SQL and the procedural layer with no mode switch.
  * A SELECT is printed as a table with widths computed from the data, because
    that is what makes a result readable in a terminal. A script run keeps the
    "N row(s)" summary line the script layer prints, because that is what a log
    wants.
  * \dt and \d read the catalog instead of asking SQL, so the tool does not
    depend on which SQL features the engine happens to support today. }

{$DEFINE FPC_DELPHI_MODE}
{$I ..\dep\Z.Define.inc}

interface

uses
  SysUtils, Classes, Variants,
  Z.Core, Z.PascalStrings, Z.UnicodeMixedLib, Z.Status,
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.SQL,
  Z.ZDB2.DataSet.Script, Z.ZDB2.DataSet.Script.Lang;

const
  { Exit codes, named so no caller has to remember which number means what. }
  ZDB2CLI_Exit_Ok = 0;
  ZDB2CLI_Exit_Failed = 1;
  ZDB2CLI_Exit_Usage = 2;

  { Bumped when the command surface changes; -v prints it so a script can tell an
    old tool from a new one. 0.4 added the dump scope options and the batched
    copy, both of which a migration script can observe. }
  ZDB2CLI_Version = '0.4';

type
  { How a script chunk is to be run. psql draws the same line: a chunk is either
    SQL or a backslash command. }
  TZDB2ChunkKind = (ckSQL, ckMeta);

  { Splits a script the way psql does: a backslash command owns its whole line,
    SQL runs to the next ';' outside strings and comments, and a trailing
    statement with no terminator still runs. Kept as a class, not a loop inside
    Exec_Script, so the quoting rules can be tested on their own. }
  TZDB2ScriptReader = class
  private
    FBuf: string;
    FIndex: Integer;
    FLine: Integer;
  public
    procedure Reset(const Text_: string);
    { False at the end of the text. Start_Line is 1 based and points at the line
      the chunk starts on, which is what an error report needs. }
    function Next(out Chunk: string; out Kind: TZDB2ChunkKind;
      out Start_Line: Integer): Boolean;
  end;
  { How a result set is written. Aligned is for a person; unaligned and CSV are
    for another program, which is what a query result is half the time. psql
    spells the same three -x, -A and --csv. }
  TZDB2CLI_Output = (ocAligned, ocExpanded, ocUnaligned, ocCSV);

  { One session against one database folder.

    Exec_Line is the whole surface a test needs: feed a line, read Out_ and
    Err_, and Quit_ says \q was typed. ZDB2CLI_Main is the argument parser on
    top of Exec_Line. }
  TZDB2CLI = class(TCore_Object_Intermediate)
  private
    FDir: U_String;
    FLang: TZDB2ScriptLang;
    FQuiet: Boolean;
    FTiming: Boolean;
    FPrev_Console: Boolean;
    FMode: TZDB2CLI_Output;
    FEcho: Boolean;
    FTuples_Only: Boolean;
    FSep: string;
    function Get_Tabular: Boolean;
    procedure Set_Tabular(V: Boolean);
    function Run_Chunks(const Text_: string; With_Line: Boolean;
      out Out_, Err_: string): Boolean;
    function Exec_Meta(const Line_: string; out Out_, Err_: string;
      out Quit_: Boolean): Boolean;
    function Exec_SQL(const Line_: string; out Out_, Err_: string): Boolean;
    function Describe_Table(const Name_: string; out Out_, Err_: string): Boolean;
    function List_Tables(out Out_, Err_: string): Boolean;
  public
    constructor Create(const Dir_: U_String);
    destructor Destroy; override;
    property Dir: U_String read FDir;
    property Quiet: Boolean read FQuiet write FQuiet;
    property Timing: Boolean read FTiming write FTiming;
    { The output shape of a result set; ocAligned is the default. }
    property Output_Mode: TZDB2CLI_Output read FMode write FMode;
    { Print every statement before running it, the way psql -a does. An
      unattended job that keeps its output in a log wants the input next to the
      result, otherwise the log cannot be read a week later. }
    property Echo: Boolean read FEcho write FEcho;
    { Expanded output: one field per line, the psql -x layout. Kept as a boolean
      because "expanded or not" is what a caller usually wants to say. }
    property Tabular: Boolean read Get_Tabular write Set_Tabular;
    { psql -t: no column header, no dash line, no "(N rows)" footer, so a
      result can be piped into another program without editing it. }
    property Tuples_Only: Boolean read FTuples_Only write FTuples_Only;
    { psql -F: the field separator of the unaligned and csv layouts. Empty means
      the default, | for unaligned and , for csv. }
    property Field_Sep: string read FSep write FSep;
    { A host variable for the program, the way psql -v hands one to a script. }
    procedure Set_Var(const Name_, Value_: string);
    { One REPL line: a meta command, a SELECT, or a program fragment. }
    function Exec_Line(const Line_: string; out Out_, Err_: string; out Quit_: Boolean): Boolean;
    { A whole script file, in language mode. }
    function Exec_File(const File_Name: U_String; out Out_, Err_: string): Boolean;
    { A whole text, split psql style: statements end at ';', backslash commands
      own a line. -c and script files share this, so both accept one input form. }
    function Exec_Text(const Text_: string; out Out_, Err_: string): Boolean;
    { The same without the file: a caller that already holds the text. }
    function Exec_Script(const Text_: string; out Out_, Err_: string): Boolean;
    { A result table, formatted for a console. Public because the tests assert
      on the layout rather than on a terminal. }
    function Format_Rows(const Cols: TZDB2SQLNames; const Rows: TZDB2SQLRows): string;
    { Runs one SELECT through the session and hands the rows back; a caller that
      wants the table uses Format_Rows on the result. }
    function Query(const SQL_: string; out Cols: TZDB2SQLNames; out Rows: TZDB2SQLRows;
      out Msg: string): Boolean;
    { Writes one table as CSV, the \copy table to file form. }
    function Copy_To(const Table_, File_: string; out Out_, Err_: string): Boolean;
    { Reads a CSV file into one table: the first line names the columns, every
      later line is one INSERT. This is the import half a migration needs. }
    function Copy_From(const Table_, File_: string; out Out_, Err_: string): Boolean;
    { Schema and data of the whole folder as one script, which is what pg_dump's
      plain format is. Running it into an empty folder restores the database.
      Schema only, data only and one table are the three ways a dump of a big
      database is actually asked for, so they are arguments rather than a second
      command. }
    function Dump_To(const File_: string; With_Schema, With_Data: Boolean;
      const Only_Table: string; out Out_, Err_: string): Boolean;
  end;

{ Usage text, one screen, shaped like psql --help. }
function ZDB2CLI_Help: string;

{ Parses a command line (without the program name) and runs it. Returns the exit
  code; Out_ and Err_ carry the two streams. This is the single entry a console
  program needs, which keeps the console part three lines long. }
function ZDB2CLI_Main(const Args: array of string; out Out_, Err_: string): Integer;

{ The interactive shell: same argument grammar, but with nothing to run it prints
  a prompt and executes one line at a time until \q or end of input. Kept in the
  unit, not in the program, so the console program itself is trivial and the
  loop is still compiled and linked on every platform in the matrix. }
function ZDB2CLI_Shell(const Args: array of string): Integer;

{ The migration entries: "zdb2 dump <folder> -f <file>" and
  "zdb2 restore <folder> -f <file>". Kept next to the client because a dump is
  a script and a restore is that script run, so both need exactly this unit. }
function ZDB2CLI_Tool_Main(const Args: array of string; out Out_, Err_: string): Integer;

implementation

const
  { A value wider than this is cut: one 4 KB memo would otherwise push every
    other column off the screen. }
  C_Max_Cell = 40;

function ZDB2CLI_Help: string;
begin
  Result :=
    'zdb2 - ZDB2 database tool' + #10 +
    'version ' + ZDB2CLI_Version + #10 +
    '' + #10 +
    'usage: zdb2 <db-folder> [options]' + #10 +
    '       zdb2 <db-folder> -c "<sql or script>"' + #10 +
    '       zdb2 <db-folder> -f <file>' + #10 +
    '' + #10 +
    'options:' + #10 +
    '  -c <text>     run one command line and exit' + #10 +
    '  -f <file>     run a script file and exit' + #10 +
    '  -o <file>     write the result stream to a file' + #10 +
    '  -e            echo every statement before running it' + #10 +
    '  -v n=value    give the script @n, as psql -v does' + #10 +
    '  -x            expanded output, one field per line' + #10 +
    '  -A            unaligned output, fields separated by |' + #10 +
    '  --csv         comma separated output, RFC 4180 quoting' + #10 +
    '  -t            tuples only: no header, no row count' + #10 +
    '  -F <text>     field separator for -A and --csv' + #10 +
    '  -q            quiet: no banner, no prompt' + #10 +
    '  -V            print the version' + #10 +
    '  -h            this text' + #10 +
    '' + #10 +
    'meta commands:' + #10 +
    '  \q          quit' + #10 +
    '  \?          this text' + #10 +
    '  \dt         list tables' + #10 +
    '  \d [table]  describe a table, or list the tables' + #10 +
    '  \i <file>   run a script file' + #10 +
    '  \set n v    give the script @n (also n=v)' + #10 +
    '  \x          expanded output on or off' + #10 +
    '  \a          unaligned output on or off' + #10 +
    '  \csv        csv output on or off' + #10 +
    '  \timing     toggle statement timing' + #10 +
    '  \echo <t>   print t' + #10 +
    '  \copy t to <file>    write table t as CSV' + #10 +
    '  \copy t from <file>  load a CSV file into t (first line names columns)' + #10 +
    '' + #10 +
    'migration:' + #10 +
    '  zdb2 dump <folder> -f <file>     schema and data as one script' + #10 +
    '  zdb2 restore <folder> -f <file>  run such a script into a folder' + #10 +
    '    --schema-only (-s)  tables only, no rows' + #10 +
    '    --data-only (-a)    rows only, tables assumed present' + #10 +
    '    --table <name> (-T) one table' + #10 +
    '' + #10 +
    'a script is read psql style: statements end at '';'', a backslash command' + #10 +
    'owns its line, and the first statement that fails stops the script.' + #10 +
    '' + #10 +
    'exit codes: 0 ok, 1 a statement failed, 2 bad command line';
end;

{ ---------------------------------------------------------------- helpers }

function Cell_Text(const V: Variant): string;
begin
  if ZDB2IsNullValue(V) then
      Result := ''
  else if VarType(V) = varBoolean then
    begin
      if V then
          Result := 'true'
      else
          Result := 'false';
    end
  else
      Result := VarToStr(V);
  { A newline inside a cell would break the column layout, and an unbounded
    value would break the width. }
  Result := StringReplace(Result, #13#10, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
  if Length(Result) > C_Max_Cell then
      Result := Copy(Result, 1, C_Max_Cell - 3) + '...';
end;

function Pad(const S: string; Width: Integer): string;
begin
  Result := S;
  while Length(Result) < Width do
      Result := Result + ' ';
end;

function Dashes(Width: Integer): string;
begin
  if Width <= 0 then
      Result := ''
  else
      Result := StringOfChar('-', Width);
end;

{ The first word of a line, upper case: how the tool decides whether a line is a
  query worth printing as a table. }
function First_Word_Of(const S: string): string;
var
  i: Integer;
begin
  i := 1;
  while (i <= Length(S)) and (S[i] <= ' ') do
      inc(i);
  Result := '';
  while (i <= Length(S)) and (S[i] > ' ') do
    begin
      Result := Result + S[i];
      inc(i);
    end;
  Result := UpperCase(Result);
end;

{ ---------------------------------------------------------------- session }

constructor TZDB2CLI.Create(const Dir_: U_String);
begin
  inherited Create;
  FDir := Dir_;
  FQuiet := False;
  FTiming := False;
  FMode := ocAligned;
  FEcho := False;
  { The engine reports every open and load through DoStatus, which a console
    program prints by default. That chatter belongs in a log, not between the
    header and the rows of a result table, so the tool silences it for its
    lifetime and puts the previous setting back on the way out. }
  FPrev_Console := ConsoleOutput;
  ConsoleOutput := False;
  FLang := TZDB2ScriptLang.Create(Dir_);
end;

destructor TZDB2CLI.Destroy;
begin
  DisposeObject(FLang);
  ConsoleOutput := FPrev_Console;
  inherited Destroy;
end;

function TZDB2CLI.Get_Tabular: Boolean;
begin
  Result := FMode = ocExpanded;
end;

procedure TZDB2CLI.Set_Tabular(V: Boolean);
begin
  if V then
      FMode := ocExpanded
  else
      FMode := ocAligned;
end;

procedure TZDB2CLI.Set_Var(const Name_, Value_: string);
begin
  FLang.Set_Var(Name_, Value_);
end;

{ One value per line, header first, no padding and no footer: the shape a shell
  pipeline can cut with cut -f1 and a person can still read. }
function Format_Unaligned(const Cols: TZDB2SQLNames; const Rows: TZDB2SQLRows;
  const Sep_: string; Header_: Boolean): string;
var
  i, j, cols_n: Integer;
  line_, sep: string;
begin
  Result := '';
  cols_n := Length(Cols);
  if cols_n = 0 then
      exit;
  if Sep_ = '' then
      sep := '|'
  else
      sep := Sep_;
  if Header_ then
    begin
      line_ := '';
      for j := 0 to cols_n - 1 do
        begin
          if j > 0 then
              line_ := line_ + sep;
          line_ := line_ + Cols[j];
        end;
      Result := line_;
    end;
  for i := 0 to Length(Rows) - 1 do
    begin
      line_ := '';
      for j := 0 to cols_n - 1 do
        begin
          if j > 0 then
              line_ := line_ + sep;
          if j < Length(Rows[i]) then
              line_ := line_ + Cell_Text(Rows[i][j]);
        end;
      if Result = '' then
          Result := line_
      else
          Result := Result + #10 + line_;
    end;
end;

{ RFC 4180 quoting: a field that holds a comma, a quote or a line break goes in
  quotes, and a quote inside it is doubled. Excel and every spreadsheet importer
  reads this, which is the point of having it. }
function CSV_Cell(const S: string): string;
begin
  if (Pos(',', S) > 0) or (Pos('"', S) > 0) or (Pos(#10, S) > 0) or (Pos(#13, S) > 0) then
      Result := '"' + StringReplace(S, '"', '""', [rfReplaceAll]) + '"'
  else
      Result := S;
end;

function Format_CSV(const Cols: TZDB2SQLNames; const Rows: TZDB2SQLRows;
  const Sep_: string; Header_: Boolean): string;
var
  i, j, cols_n: Integer;
  line_, sep: string;
begin
  Result := '';
  cols_n := Length(Cols);
  if cols_n = 0 then
      exit;
  if Sep_ = '' then
      sep := ','
  else
      sep := Sep_;
  if Header_ then
    begin
      line_ := '';
      for j := 0 to cols_n - 1 do
        begin
          if j > 0 then
              line_ := line_ + sep;
          line_ := line_ + CSV_Cell(Cols[j]);
        end;
      Result := line_;
    end;
  for i := 0 to Length(Rows) - 1 do
    begin
      line_ := '';
      for j := 0 to cols_n - 1 do
        begin
          if j > 0 then
              line_ := line_ + sep;
          if j < Length(Rows[i]) then
              line_ := line_ + CSV_Cell(Cell_Text(Rows[i][j]));
        end;
      if Result = '' then
          Result := line_
      else
          Result := Result + #10 + line_;
    end;
end;

function TZDB2CLI.Query(const SQL_: string; out Cols: TZDB2SQLNames;
  out Rows: TZDB2SQLRows; out Msg: string): Boolean;
begin
  Result := FLang.Query(SQL_, Cols, Rows, Msg);
end;

{ The psql -x layout: one field per line under a record header. A row wider than
  the terminal is unreadable as a table, and this is the answer every mature
  client gives for it. }
function Format_Table(const Cols: TZDB2SQLNames; const Rows: TZDB2SQLRows;
  Header_: Boolean): string;
var
  i, j, cols_n, w: Integer;
begin
  Result := '';
  cols_n := Length(Cols);
  w := 0;
  for j := 0 to cols_n - 1 do
      if Length(Cols[j]) > w then
          w := Length(Cols[j]);
  for i := 0 to Length(Rows) - 1 do
    begin
      if i > 0 then
          Result := Result + #10;
      { -t drops the record banner as well: a script that wants the values only
        should not have to grep it away. }
      if Header_ then
          Result := Result + Format('-[ RECORD %d ]-', [i + 1]) + #10;
      for j := 0 to cols_n - 1 do
        begin
          if Header_ then
              Result := Result + Pad(Cols[j], w) + ' | ';
          if j < Length(Rows[i]) then
              Result := Result + Cell_Text(Rows[i][j]);
          Result := Result + #10;
        end;
    end;
  if not Header_ then
      exit;
  if Length(Rows) = 1 then
      Result := Result + '(1 row)'
  else
      Result := Result + Format('(%d rows)', [Length(Rows)]);
end;

function TZDB2CLI.Format_Rows(const Cols: TZDB2SQLNames; const Rows: TZDB2SQLRows): string;
var
  widths: array of Integer;
  i, j, cols_n, cell_w: Integer;
  head, line: string;
begin
  Result := '';
  cols_n := Length(Cols);
  if FMode = ocExpanded then
      exit(Format_Table(Cols, Rows, not FTuples_Only));
  if FMode = ocUnaligned then
      exit(Format_Unaligned(Cols, Rows, FSep, not FTuples_Only));
  if FMode = ocCSV then
      exit(Format_CSV(Cols, Rows, FSep, not FTuples_Only));
  if cols_n = 0 then
      exit;
  SetLength(widths, cols_n);
  { Header text goes through the same cut as a value, so a projection whose source
    text is a long literal cannot print a column wider than the data. }
  for j := 0 to cols_n - 1 do
      widths[j] := Length(Cell_Text(Cols[j]));
  for i := 0 to Length(Rows) - 1 do
      for j := 0 to cols_n - 1 do
        begin
          cell_w := 0;
          if j < Length(Rows[i]) then
              cell_w := Length(Cell_Text(Rows[i][j]));
          if cell_w > widths[j] then
              widths[j] := cell_w;
        end;

  head := '';
  line := '';
  for j := 0 to cols_n - 1 do
    begin
      head := head + ' ' + Pad(Cell_Text(Cols[j]), widths[j]) + ' ';
      line := line + Dashes(widths[j] + 2);
      if j < cols_n - 1 then
        begin
          head := head + '|';
          line := line + '+';
        end;
    end;
  if FTuples_Only then
      Result := ''
  else
      Result := head + #10 + line + #10;

  for i := 0 to Length(Rows) - 1 do
    begin
      head := '';
      for j := 0 to cols_n - 1 do
        begin
          line := '';
          if j < Length(Rows[i]) then
              line := Cell_Text(Rows[i][j]);
          head := head + ' ' + Pad(line, widths[j]) + ' ';
          if j < cols_n - 1 then
              head := head + '|';
        end;
      Result := Result + head + #10;
    end;

  if FTuples_Only then
      exit;
  if Length(Rows) = 1 then
      Result := Result + '(1 row)'
  else
      Result := Result + Format('(%d rows)', [Length(Rows)]);
end;

{ ------------------------------------------------------------ script reader }

procedure TZDB2ScriptReader.Reset(const Text_: string);
begin
  FBuf := Text_;
  FIndex := 1;
  FLine := 1;
end;

function TZDB2ScriptReader.Next(out Chunk: string; out Kind: TZDB2ChunkKind;
  out Start_Line: Integer): Boolean;
var
  start_p, depth: Integer;
  ch: Char;
  swallow: Boolean;
  word: string;

  { Reads an identifier as a whole, because the block keywords have to be
    recognised as words: "endpoint" is not END, and no keyword here can ever be
    an identifier, so a plain word match is enough. }
  function Read_Word: string;
  var
    s: string;
  begin
    s := '';
    while FIndex <= Length(FBuf) do
      begin
        if not (FBuf[FIndex] in ['a'..'z', 'A'..'Z', '0'..'9', '_']) then
            break;
        s := s + FBuf[FIndex];
        Inc(FIndex);
      end;
    Result := LowerCase(s);
  end;

begin
  Result := False;
  Chunk := '';
  Kind := ckSQL;
  while (FIndex <= Length(FBuf)) and (FBuf[FIndex] <= ' ') do
    begin
      if FBuf[FIndex] = #10 then
          Inc(FLine);
      Inc(FIndex);
    end;
  if FIndex > Length(FBuf) then
      exit;
  Start_Line := FLine;
  if FBuf[FIndex] = '\' then
    begin
      { A backslash command owns its whole line, arguments included, exactly as
        psql treats it. }
      start_p := FIndex;
      while (FIndex <= Length(FBuf)) and (FBuf[FIndex] <> #10) do
          Inc(FIndex);
      Chunk := Trim(Copy(FBuf, start_p, FIndex - start_p));
      Kind := ckMeta;
      exit(Chunk <> '');
    end;
  start_p := FIndex;
  depth := 0;
  swallow := False;
  while FIndex <= Length(FBuf) do
    begin
      ch := FBuf[FIndex];
      if ch = '''' then
        begin
          { Text literal: '' inside it is one quote, not the end of the string,
            and neither a ';' nor an END inside it counts. }
          Inc(FIndex);
          while FIndex <= Length(FBuf) do
            begin
              if FBuf[FIndex] = '''' then
                begin
                  if (FIndex < Length(FBuf)) and (FBuf[FIndex + 1] = '''') then
                      Inc(FIndex, 2)
                  else
                    begin
                      Inc(FIndex);
                      break;
                    end;
                end
              else
                begin
                  if FBuf[FIndex] = #10 then
                      Inc(FLine);
                  Inc(FIndex);
                end;
            end;
          Continue;
        end;
      if ch = '"' then
        begin
          Inc(FIndex);
          while FIndex <= Length(FBuf) do
            begin
              if FBuf[FIndex] = '"' then
                begin
                  Inc(FIndex);
                  break;
                end
              else
                begin
                  if FBuf[FIndex] = #10 then
                      Inc(FLine);
                  Inc(FIndex);
                end;
            end;
          Continue;
        end;
      if (ch = '-') and (FIndex < Length(FBuf)) and (FBuf[FIndex + 1] = '-') then
        begin
          { A comment runs to the end of its line; a ';' inside one is text. }
          while (FIndex <= Length(FBuf)) and (FBuf[FIndex] <> #10) do
              Inc(FIndex);
          Continue;
        end;
      if ch = #10 then
        begin
          Inc(FLine);
          Inc(FIndex);
          Continue;
        end;
      if ch = ';' then
        begin
          { Inside a block the ';' ends a statement of the block, not the block:
            a WHILE body of three statements is one chunk and runs as one
            program. This is what psql gets from dollar quoting and what the
            language layer needs to see the block whole. }
          if depth > 0 then
            begin
              Inc(FIndex);
              Continue;
            end;
          Chunk := Trim(Copy(FBuf, start_p, FIndex - start_p));
          Inc(FIndex);
          if Chunk = '' then
            begin
              { ';' on its own is an empty statement, which psql reports as an
                empty query and which here is simply nothing to do. }
              start_p := FIndex;
              Start_Line := FLine;
              Continue;
            end;
          Kind := ckSQL;
          exit(True);
        end;
      if ch in ['a'..'z', 'A'..'Z', '_'] then
        begin
          word := Read_Word;
          if (word = 'if') or (word = 'while') or (word = 'for') or (word = 'begin') or
            (word = 'repeat') or (word = 'loop') then
            begin
              { END IF and END WHILE close with the keyword still to come, so the
                keyword right after an END belongs to the closer. }
              if swallow then
                  swallow := False
              else
                  Inc(depth);
            end
          else if word = 'end' then
            begin
              if depth > 0 then
                  Dec(depth);
              swallow := True;
            end
          else if word = 'until' then
            begin
              { UNTIL closes a REPEAT, and the condition that follows it belongs
                to the same statement, so the ';' after the condition is the one
                that ends the chunk. }
              if depth > 0 then
                  Dec(depth);
              swallow := False;
            end
          else
              swallow := False;
          Continue;
        end;
      Inc(FIndex);
    end;
  { The last statement of a file often has no ';'. Running it is friendlier than
    the error psql gives, and the language layer still rejects real syntax. }
  Chunk := Trim(Copy(FBuf, start_p, FIndex - start_p));
  if Chunk = '' then
      exit;
  Kind := ckSQL;
  Result := True;
end;
function TZDB2CLI.List_Tables(out Out_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  infos: TZDB2TableInfoArray;
  i: Integer;
  s: string;
  conf: U_String;
begin
  Result := False;
  Out_ := '';
  Err_ := '';
  { A folder with no catalog has no tables, which is an answer and not an error:
    psql on an empty database lists nothing and exits 0. Opening read only would
    otherwise fail with "cannot open". }
  conf := umlCombineFileName(FDir, ZDB2Catalog_Conf_File);
  if not umlFileExists(conf) then
    begin
      Out_ := 'no tables';
      Result := True;
      exit;
    end;
  cat := TZDB2Catalog.Create(FDir);
  try
    if not cat.Open(Err_, True) then
        exit;
    try
      Result := cat.List(infos, Err_);
    finally
      cat.Close;
    end;
  finally
    DisposeObject(cat);
  end;
  if not Result then
      exit;
  if Length(infos) = 0 then
    begin
      Out_ := 'no tables';
      exit;
    end;
  Out_ := 'name | id | columns';
  for i := 0 to Length(infos) - 1 do
    begin
      s := ZDB2UTF8ToString(infos[i].Name);
      s := s + ' | ' + IntToStr(infos[i].TableID) + ' | ' + IntToStr(Length(infos[i].Fields));
      Out_ := Out_ + #10 + s;
    end;
  Out_ := Out_ + #10 + Format('(%d table(s))', [Length(infos)]);
  Result := True;
end;

function TZDB2CLI.Describe_Table(const Name_: string; out Out_, Err_: string): Boolean;
var
  cat: TZDB2Catalog;
  info: TZDB2TableInfo;
  i: Integer;
  s, flags: string;
  ub: RawByteString;
  bytes: TBytes;
begin
  Result := False;
  Out_ := '';
  Err_ := '';
  if Name_ = '' then
    begin
      Err_ := '\d needs a table name';
      exit;
    end;
  { Catalog names are UTF-8 bytes, so the name goes through the same bridge the
    schema encoder uses instead of the platform code page. }
  ub := '';
  if ZDB2StringToUTF8(Name_, bytes) then
      for i := 0 to Length(bytes) - 1 do
          ub := ub + AnsiChar(bytes[i])
  else
      ub := AnsiString(Name_);
  cat := TZDB2Catalog.Create(FDir);
  try
    if not cat.Open(Err_, True) then
        exit;
    try
      Result := cat.Find(ub, info, Err_);
    finally
      cat.Close;
    end;
  finally
    DisposeObject(cat);
  end;
  if not Result then
      exit;
  Out_ := 'table ' + ZDB2UTF8ToString(info.Name) + ' (id ' + IntToStr(info.TableID) + ')';
  Out_ := Out_ + #10 + 'column | type | size | flags | default';
  for i := 0 to Length(info.Fields) - 1 do
    begin
      flags := '';
      if ffRequired in info.Fields[i].Flags then
          flags := flags + 'not null ';
      if ffReadOnly in info.Fields[i].Flags then
          flags := flags + 'readonly ';
      if ffAutoInc in info.Fields[i].Flags then
          flags := flags + 'autoinc ';
      if ffUnique in info.Fields[i].Flags then
          flags := flags + 'unique ';
      if ffIndexed in info.Fields[i].Flags then
          flags := flags + 'indexed ';
      if ffFixed in info.Fields[i].Flags then
          flags := flags + 'fixed ';
      flags := Trim(flags);
      if flags = '' then
          flags := '-';
      s := ZDB2UTF8ToString(info.Fields[i].Name) + ' | ' + ZDB2KindName(info.Fields[i].Kind) +
        ' | ' + IntToStr(info.Fields[i].Size) + ' | ' + flags + ' | ';
      if ZDB2IsNullValue(info.Fields[i].Default) then
          s := s + '-'
      else
          s := s + VarToStr(info.Fields[i].Default);
      Out_ := Out_ + #10 + s;
    end;
  Result := True;
end;

function TZDB2CLI.Exec_Meta(const Line_: string; out Out_, Err_: string;
  out Quit_: Boolean): Boolean;
var
  cmd, arg, tmp_out, tmp_err: string;
  i: Integer;
  t0: TDateTime;
begin
  Result := False;
  Out_ := '';
  Err_ := '';
  Quit_ := False;
  cmd := Line_;
  Delete(cmd, 1, 1);
  i := Pos(' ', cmd);
  if i > 0 then
    begin
      arg := Trim(Copy(cmd, i + 1, Length(cmd)));
      cmd := Trim(Copy(cmd, 1, i - 1));
    end
  else
      arg := '';
  cmd := LowerCase(cmd);

  if (cmd = 'q') or (cmd = 'quit') then
    begin
      Quit_ := True;
      Result := True;
      exit;
    end;
  if (cmd = '') or (cmd = '?') or (cmd = 'h') or (cmd = 'help') then
    begin
      Out_ := ZDB2CLI_Help;
      Result := True;
      exit;
    end;
  if cmd = 'echo' then
    begin
      Out_ := arg;
      Result := True;
      exit;
    end;
  if cmd = 'set' then
    begin
      { \set name value, psql style: the value is text and the script reads it
        as @name. \set name=value also works, because a shell history usually
        has it that way. }
      { A space wins over '=', so \set q a=b keeps the value whole. }
      i := Pos(' ', arg);
      if i = 0 then
          i := Pos('=', arg);
      if i = 0 then
        begin
          Err_ := '\set needs a name and a value';
          exit;
        end;
      tmp_out := Copy(arg, 1, i - 1);
      tmp_err := Trim(Copy(arg, i + 1, Length(arg)));
      if (tmp_out = '') or (tmp_err = '') then
        begin
          Err_ := '\set needs a name and a value';
          exit;
        end;
      Set_Var(tmp_out, tmp_err);
      Result := True;
      exit;
    end;
  if cmd = 'timing' then
    begin
      FTiming := not FTiming;
      if FTiming then
          Out_ := 'timing on'
      else
          Out_ := 'timing off';
      Result := True;
      exit;
    end;
  if (cmd = 'x') or (cmd = 'a') or (cmd = 'csv') then
    begin
      { The three output shapes as switches, psql style: \x expanded, \a
        unaligned, \csv comma separated. Saying the same one twice turns the
        aligned layout back on, so a shell session can bounce between them. }
      if cmd = 'x' then
        begin
          if FMode = ocExpanded then
              FMode := ocAligned
          else
              FMode := ocExpanded;
        end
      else if cmd = 'a' then
        begin
          if FMode = ocUnaligned then
              FMode := ocAligned
          else
              FMode := ocUnaligned;
        end
      else
        begin
          if FMode = ocCSV then
              FMode := ocAligned
          else
              FMode := ocCSV;
        end;
      case FMode of
        ocExpanded: Out_ := 'expanded output on';
        ocUnaligned: Out_ := 'unaligned output on';
        ocCSV: Out_ := 'csv output on';
      else
        Out_ := 'aligned output on';
      end;
      Result := True;
      exit;
    end;
  if (cmd = 'dt') or (cmd = 'tables') then
    begin
      Result := List_Tables(Out_, Err_);
      exit;
    end;
  if (cmd = 'd') or (cmd = 'describe') then
    begin
      { \d with no name lists the tables, which is what psql does and what a
        user typing \d to see what is there expects. }
      if arg = '' then
          Result := List_Tables(Out_, Err_)
      else
          Result := Describe_Table(arg, Out_, Err_);
      exit;
    end;
  if cmd = 'copy' then
    begin
      { \copy table to 'file.csv'  /  \copy table from 'file.csv', the psql
        spelling, because that is the one a person already knows. }
      tmp_out := Trim(arg);
      i := Pos(' ', tmp_out);
      if i = 0 then
        begin
          Err_ := '\copy needs a table, to or from, and a file';
          exit;
        end;
      tmp_err := Copy(tmp_out, 1, i - 1);
      tmp_out := Trim(Copy(tmp_out, i + 1, Length(tmp_out)));
      i := Pos(' ', tmp_out);
      if i = 0 then
        begin
          Err_ := '\copy needs to or from and a file';
          exit;
        end;
      cmd := LowerCase(Copy(tmp_out, 1, i - 1));
      tmp_out := Trim(Copy(tmp_out, i + 1, Length(tmp_out)));
      if (Length(tmp_out) >= 2) and ((tmp_out[1] = '''') or (tmp_out[1] = '"')) then
          tmp_out := Copy(tmp_out, 2, Length(tmp_out) - 2);
      if cmd = 'to' then
          Result := Copy_To(tmp_err, tmp_out, Out_, Err_)
      else if cmd = 'from' then
          Result := Copy_From(tmp_err, tmp_out, Out_, Err_)
      else
          Err_ := '\copy expects to or from';
      exit;
    end;
  if (cmd = 'i') or (cmd = 'include') then
    begin
      if arg = '' then
        begin
          Err_ := '\i needs a file name';
          exit;
        end;
      t0 := Now;
      Result := Exec_File(arg, tmp_out, tmp_err);
      Out_ := tmp_out;
      Err_ := tmp_err;
      if FTiming and Result then
          Out_ := Out_ + #10 + Format('time: %.3f ms', [(Now - t0) * 24 * 60 * 60 * 1000]);
      exit;
    end;
  Err_ := 'unknown meta command \' + cmd;
end;

function TZDB2CLI.Exec_SQL(const Line_: string; out Out_, Err_: string): Boolean;
var
  cols: TZDB2SQLNames;
  rows: TZDB2SQLRows;
  msg, timing, w0: string;
  t0: TDateTime;
begin
  Out_ := '';
  Err_ := '';
  t0 := Now;
  { A query is printed as a table; everything else is left to the script layer,
    which already knows how to report an insert or a backup in one line. }
  { SELECT ... INTO @v produces no row set to print, so it goes to the language
    layer like any other statement. }
  { SHOW is a listing like SELECT, so it prints as a table too; everything else
    is one line of text from the script layer. }
  w0 := First_Word_Of(Line_);
  if ((w0 = 'SELECT') or (w0 = 'SHOW')) and
    (Pos(' INTO @', UpperCase(Line_)) = 0) then
    begin
      Result := FLang.Query(Line_, cols, rows, msg);
      if Result then
          Out_ := Format_Rows(cols, rows)
      else
          Err_ := msg;
    end
  else
    begin
      Result := FLang.Run(Line_);
      if Result then
          Out_ := FLang.Output_Text
      else
          Err_ := FLang.Error_Text;
    end;
  if FTiming then
    begin
      timing := Format('time: %.3f ms', [(Now - t0) * 24 * 60 * 60 * 1000]);
      if Out_ = '' then
          Out_ := timing
      else
          Out_ := Out_ + #10 + timing;
    end;
end;

function TZDB2CLI.Exec_Line(const Line_: string; out Out_, Err_: string;
  out Quit_: Boolean): Boolean;
var
  s: string;
begin
  s := Trim(Line_);
  Quit_ := False;
  Out_ := '';
  Err_ := '';
  if s = '' then
    begin
      Result := True;
      exit;
    end;
  if s[1] = '\' then
      Result := Exec_Meta(s, Out_, Err_, Quit_)
  else
      Result := Exec_Script(s, Out_, Err_);
end;

function TZDB2CLI.Run_Chunks(const Text_: string; With_Line: Boolean;
  out Out_, Err_: string): Boolean;
var
  reader: TZDB2ScriptReader;
  chunk, part_out, part_err: string;
  kind: TZDB2ChunkKind;
  start_line: Integer;
  quit_: Boolean;
begin
  { One statement at a time, the way psql feeds a script: every chunk goes to the
    session with its own result, and the first failure stops the run. Continuing
    past an error would leave a half built table behind and report success. }
  Out_ := '';
  Err_ := '';
  Result := True;
  { Only a meta command can ask to quit, and a SQL chunk never touches the flag.
    Leaving it to whatever the stack held made the FPC build stop the script
    after its first statement. }
  quit_ := False;
  reader := TZDB2ScriptReader.Create;
  try
    reader.Reset(Text_);
    while reader.Next(chunk, kind, start_line) do
      begin
        if FEcho then
          begin
            if Out_ = '' then
                Out_ := '> ' + chunk
            else
                Out_ := Out_ + #10 + '> ' + chunk;
          end;
        if kind = ckMeta then
            Result := Exec_Meta(chunk, part_out, part_err, quit_)
        else
            Result := Exec_SQL(chunk, part_out, part_err);
        if part_out <> '' then
          begin
            if Out_ = '' then
                Out_ := part_out
            else
                Out_ := Out_ + #10 + part_out;
          end;
        if part_err <> '' then
          begin
            { A script reader knows the line; psql prints it in front of the
              message and so does this. A single -c line has nothing to add. }
            if With_Line and (kind = ckSQL) then
                part_err := Format('line %d: %s', [start_line, part_err]);
            if Err_ = '' then
                Err_ := part_err
            else
                Err_ := Err_ + #10 + part_err;
          end;
        if not Result then
            exit;
        if quit_ then
            break;
      end;
  finally
    reader.Free;
  end;
end;

function TZDB2CLI.Exec_Script(const Text_: string; out Out_, Err_: string): Boolean;
begin
  Result := Run_Chunks(Text_, False, Out_, Err_);
end;

function TZDB2CLI.Exec_Text(const Text_: string; out Out_, Err_: string): Boolean;
begin
  Result := Run_Chunks(Text_, False, Out_, Err_);
end;

{ Reads a script as UTF-8 bytes and only then decodes: converting through the
  ANSI code page first would destroy every byte above 127 before the BOM could be
  seen, which is the mistake that made the language layer report "unknown
  command" on any file with a BOM. }
function Load_UTF8_File(const File_Name: U_String; out Text_: string;
  out Err_: string): Boolean;
var
  fs: TFileStream;
  buf: RawByteString;
begin
  Result := False;
  Text_ := '';
  Err_ := '';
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
        Err_ := 'cannot read ' + File_Name.Text + ': ' + e.Message;
        exit;
      end;
  end;
  if (Length(buf) >= 3) and (buf[1] = #$EF) and (buf[2] = #$BB) and (buf[3] = #$BF) then
      Delete(buf, 1, 3);
  Text_ := ZDB2UTF8ToString(buf);
  if (Length(Text_) > 0) and (Text_[1] = #$FEFF) then
      Delete(Text_, 1, 1);
  Result := True;
end;

function TZDB2CLI.Exec_File(const File_Name: U_String; out Out_, Err_: string): Boolean;
var
  txt, err: string;
begin
  Out_ := '';
  Err_ := '';
  if not Load_UTF8_File(File_Name, txt, err) then
    begin
      Err_ := err;
      exit(False);
    end;
  Result := Run_Chunks(txt, True, Out_, Err_);
end;

{ Writes the result stream as UTF-8 bytes. The text is converted once, at the
  edge, so the file is the same on every platform the matrix covers. }
function Write_UTF8_File(const File_Name: string; const Text_: string;
  out Err_: string): Boolean;
var
  fs: TFileStream;
  bytes: TBytes;
  n: Integer;
  nl: string;
begin
  Result := False;
  Err_ := '';
  if not ZDB2StringToUTF8(Text_, bytes) then
    begin
      Err_ := 'cannot encode the output as UTF-8';
      exit;
    end;
  n := Length(bytes);
  try
    fs := TFileStream.Create(File_Name, fmCreate);
    try
      if n > 0 then
          fs.WriteBuffer(bytes[0], n);
      { A trailing newline is what a text file should end with, and a shell
        appending to it will thank us. Written through a variable because
        WriteBuffer takes the buffer by reference and sLineBreak is a constant
        on POSIX, which FPC refuses to pass by address. }
      nl := sLineBreak;
      if nl <> '' then
          fs.WriteBuffer(nl[1], Length(nl));
    finally
      fs.Free;
    end;
  except
    on e: Exception do
      begin
        Err_ := 'cannot write ' + File_Name + ': ' + e.Message;
        exit;
      end;
  end;
  Result := True;
end;

{ A literal for the dump and for the CSV import: an empty field is NULL, a number
  is written bare so it keeps its type, and anything else is quoted with its own
  quotes doubled, which is the only quoting SQL accepts everywhere. }
function Sql_Literal_Of(const S: string): string;
var
  d: Double;
begin
  if S = '' then
    begin
      Result := 'NULL';
      exit;
    end;
  if TryStrToFloat(Trim(S), d) then
      Result := Trim(S)
  else
      Result := '''' + StringReplace(S, '''', '''''', [rfReplaceAll]) + '''';
end;

{ One CSV record. Quoted fields may hold the separator, and a doubled quote is
  one quote. A field with an embedded line break is not supported: the import
  reads the file line by line, which is the shape a spreadsheet export has and
  the one a bulk load can do without buffering the whole file. }
function Split_CSV_Line(const S: string; out Fields: TStringList): Boolean;
var
  i: Integer;
  part: string;
  in_q: Boolean;
begin
  Result := True;
  Fields := TStringList.Create;
  part := '';
  in_q := False;
  i := 1;
  while i <= Length(S) do
    begin
      if in_q then
        begin
          if S[i] = '"' then
            begin
              if (i < Length(S)) and (S[i + 1] = '"') then
                begin
                  part := part + '"';
                  inc(i, 2);
                  continue;
                end;
              in_q := False;
              inc(i);
              continue;
            end;
          part := part + S[i];
          inc(i);
          continue;
        end;
      if S[i] = '"' then
        begin
          in_q := True;
          inc(i);
          continue;
        end;
      if S[i] = ',' then
        begin
          Fields.Add(part);
          part := '';
          inc(i);
          continue;
        end;
      part := part + S[i];
      inc(i);
    end;
  Fields.Add(part);
end;

function TZDB2CLI.Copy_To(const Table_, File_: string; out Out_, Err_: string): Boolean;
var
  cols: TZDB2SQLNames;
  rows: TZDB2SQLRows;
  msg: string;
begin
  Result := False;
  Out_ := '';
  Err_ := '';
  if (Table_ = '') or (File_ = '') then
    begin
      Err_ := '\copy needs a table and a file';
      exit;
    end;
  if not Query('SELECT * FROM ' + Table_, cols, rows, msg) then
    begin
      Err_ := msg;
      exit;
    end;
  { The header line is written: without it the file cannot be read back into a
    table that has more than one column, and a person opening it in a
    spreadsheet would see bare numbers. }
  if not Write_UTF8_File(File_, Format_CSV(cols, rows, FSep, True), Err_) then
      exit;
  Out_ := Format('%d row(s) copied to %s', [Length(rows), File_]);
  Result := True;
end;

function TZDB2CLI.Copy_From(const Table_, File_: string; out Out_, Err_: string): Boolean;
const
  { Rows per statement. A migration file of a million lines used to become a
    million parses and a million commits; the INSERT ... VALUES (...) form the SQL
    engine now understands turns that into two thousand. 500 keeps the statement
    text far below any parser limit while still amortising the parse away. }
  Copy_Batch = 500;
var
  txt, err, line_, stmt, names, one_tuple: string;
  lines, fields: TStringList;
  i, j, nt, first_line, done_n: Integer;
begin
  Result := False;
  Out_ := '';
  Err_ := '';
  if (Table_ = '') or (File_ = '') then
    begin
      Err_ := '\copy needs a table and a file';
      exit;
    end;
  if not Load_UTF8_File(File_, txt, err) then
    begin
      Err_ := err;
      exit;
    end;
  lines := TStringList.Create;
  try
    lines.Text := txt;
    if lines.Count = 0 then
      begin
        Err_ := 'the copy file is empty';
        exit;
      end;
    { The first line names the columns: a CSV without a header cannot be mapped
      onto a table, and guessing the order is how a migration silently swaps two
      columns. }
    names := lines[0];
    done_n := 0;
    i := 1;
    while i < lines.Count do
      begin
        stmt := 'INSERT INTO ' + Table_ + ' (' + names + ') VALUES ';
        nt := 0;
        first_line := i;
        while (i < lines.Count) and (nt < Copy_Batch) do
          begin
            line_ := lines[i];
            if Trim(line_) <> '' then
              begin
                Split_CSV_Line(line_, fields);
                try
                  one_tuple := '(';
                  for j := 0 to fields.Count - 1 do
                    begin
                      if j > 0 then
                          one_tuple := one_tuple + ', ';
                      one_tuple := one_tuple + Sql_Literal_Of(fields[j]);
                    end;
                  one_tuple := one_tuple + ')';
                finally
                  fields.Free;
                end;
                if nt > 0 then
                    stmt := stmt + ', ';
                stmt := stmt + one_tuple;
                Inc(nt);
              end;
            Inc(i);
          end;
        if nt > 0 then
          begin
            { Run through the program runner rather than the table statement path:
              an INSERT produces no output there, so a bulk load does not print a
              line per batch. }
            if not FLang.Run(stmt) then
              begin
                Err_ := Format('line %d: %s', [first_line + 1, FLang.Error_Text]);
                Out_ := Format('%d row(s) loaded before the failure', [done_n]);
                exit;
              end;
            Inc(done_n, nt);
          end;
      end;
    Out_ := Format('%d row(s) loaded into %s', [done_n, Table_]);
    Result := True;
  finally
    lines.Free;
  end;
end;

function TZDB2CLI.Dump_To(const File_: string; With_Schema, With_Data: Boolean;
  const Only_Table: string; out Out_, Err_: string): Boolean;
const
  { Rows per INSERT. The dump is a script that gets run, so a table of a million
    rows written one INSERT per row costs a million parses at restore time. }
  Dump_Batch = 200;
var
  cat: TZDB2Catalog;
  infos: TZDB2TableInfoArray;
  conf: U_String;
  i, j, k, nt, ntab: Integer;
  cols: TZDB2SQLNames;
  rows: TZDB2SQLRows;
  msg, txt, dd, tbl, fields_list, values_list: string;

  function Field_Type(const F: TZDB2FieldDef): string;
  begin
    case F.Kind of
      fkBool: Result := 'BOOL';
      fkInt8: Result := 'TINYINT';
      fkInt16: Result := 'SMALLINT';
      fkInt32: Result := 'INT';
      fkInt64: Result := 'INT64';
      fkSingle: Result := 'SINGLE';
      fkDouble: Result := 'DOUBLE';
      fkCurrency: Result := 'CURRENCY';
      fkDateTime: Result := 'DATETIME';
      fkDate: Result := 'DATE';
      fkTime: Result := 'TIME';
      fkGuid: Result := 'GUID';
      fkString:
        if F.Size > 0 then
            Result := Format('STRING(%d)', [F.Size])
        else
            Result := 'TEXT';
      fkBytes, fkBlob: Result := 'BLOB';
    else
      Result := 'TEXT';
    end;
  end;

  { A value as a SQL literal, without going through the text form the console
    uses: a dump must keep a float a float and a NULL a NULL. }
  function Lit(const V: Variant): string;
  var
    t: TVarType;
    d: Double;
  begin
    t := VarType(V);
    if (t = varNull) or (t = varEmpty) then
        Result := 'NULL'
    else if (t = varString) or (t = varOleStr) or (t = varUString) then
        Result := '''' + StringReplace(VarToStr(V), '''', '''''', [rfReplaceAll]) + ''''
    else if t = varBoolean then
      begin
        if V then
            Result := '1'
        else
            Result := '0';
      end
    else if (t = varSingle) or (t = varDouble) then
      begin
        d := V;
        if (d = Int(d)) and (Abs(d) < 1.0E15) then
            Result := IntToStr(Trunc(d))
        else
            Result := FloatToStr(d);
      end
    else
        Result := VarToStr(V);
  end;

  function Field_Flags(const F: TZDB2FieldDef): string;
  var
    dropped: string;
  begin
    Result := '';
    dropped := '';
    if ffRequired in F.Flags then
        Result := Result + ' NOT NULL';
    if ffUnique in F.Flags then
        Result := Result + ' UNIQUE';
    if ffReadOnly in F.Flags then
        Result := Result + ' READONLY';
    if not ZDB2IsNullValue(F.Default) then
        Result := Result + ' DEFAULT ' + Lit(F.Default);
    { The three flags the DDL has no word for: they are recorded next to the
      column so a person reading the dump knows what the restore did not carry. }
    if ffAutoInc in F.Flags then
        dropped := dropped + ' autoinc';
    if ffIndexed in F.Flags then
        dropped := dropped + ' indexed';
    if ffFixed in F.Flags then
        dropped := dropped + ' fixed';
    if dropped <> '' then
        Result := Result + ' /*' + dropped + ' */';
  end;

begin
  Result := False;
  Out_ := '';
  Err_ := '';
  if File_ = '' then
    begin
      Err_ := 'dump needs a file name';
      exit;
    end;
  SetLength(infos, 0);
  ntab := 0;
  txt := '-- zdb2 dump ' + ZDB2CLI_Version + #10;
  if not With_Data then
      txt := txt + '-- schema only' + #10;
  if not With_Schema then
      txt := txt + '-- data only' + #10;
  if Only_Table <> '' then
      txt := txt + '-- table ' + Only_Table + #10;
  txt := txt + '-- run this into an empty folder to restore it' + #10 + #10;
  conf := umlCombineFileName(FDir, ZDB2Catalog_Conf_File);
  if umlFileExists(conf) then
    begin
      cat := TZDB2Catalog.Create(FDir);
      try
        if not cat.Open(Err_, True) then
            exit;
        try
          Result := cat.List(infos, Err_);
        finally
          cat.Close;
        end;
      finally
        DisposeObject(cat);
      end;
      if not Result then
          exit;
      for i := 0 to Length(infos) - 1 do
        begin
          tbl := ZDB2UTF8ToString(infos[i].Name);
          if (Only_Table <> '') and (not SameText(tbl, Only_Table)) then
              continue;
          Inc(ntab);
          if With_Schema then
            begin
              dd := 'CREATE TABLE ' + tbl + ' (';
              for j := 0 to Length(infos[i].Fields) - 1 do
                begin
                  if j > 0 then
                      dd := dd + ', ';
                  dd := dd + ZDB2UTF8ToString(infos[i].Fields[j].Name) + ' ' +
                    Field_Type(infos[i].Fields[j]) + Field_Flags(infos[i].Fields[j]);
                end;
              dd := dd + ');';
              txt := txt + '-- table ' + tbl + #10 + dd + #10;
            end
          else
              txt := txt + '-- table ' + tbl + #10;
          if not With_Data then
            begin
              txt := txt + #10;
              continue;
            end;
          if not Query('SELECT * FROM ' + tbl, cols, rows, msg) then
            begin
              Err_ := msg;
              Result := False;
              exit;
            end;
          if Length(rows) > 0 then
            begin
              fields_list := '';
              for j := 0 to Length(cols) - 1 do
                begin
                  if j > 0 then
                      fields_list := fields_list + ', ';
                  fields_list := fields_list + cols[j];
                end;
              j := 0;
              while j < Length(rows) do
                begin
                  values_list := '';
                  nt := 0;
                  while (j < Length(rows)) and (nt < Dump_Batch) do
                    begin
                      if nt > 0 then
                          values_list := values_list + ', ';
                      values_list := values_list + '(';
                      for k := 0 to Length(cols) - 1 do
                        begin
                          if k > 0 then
                              values_list := values_list + ', ';
                          if k < Length(rows[j]) then
                              values_list := values_list + Lit(rows[j][k])
                          else
                              values_list := values_list + 'NULL';
                        end;
                      values_list := values_list + ')';
                      Inc(j);
                      Inc(nt);
                    end;
                  txt := txt + 'INSERT INTO ' + tbl + ' (' + fields_list +
                    ') VALUES ' + values_list + ';' + #10;
                end;
            end;
          txt := txt + #10;
        end;
    end
  else
      txt := txt + '-- the folder has no tables' + #10;
  if not Write_UTF8_File(File_, txt, Err_) then
    begin
      Result := False;
      exit;
    end;
  if Only_Table <> '' then
    begin
      if ntab = 0 then
        begin
          Err_ := 'the database has no table named "' + Only_Table + '"';
          Result := False;
          exit;
        end;
      Out_ := Format('dumped table %s to %s', [Only_Table, File_]);
    end
  else
      Out_ := Format('dumped %d table(s) to %s', [ntab, File_]);
  Result := True;
end;

{ zdb2 dump <folder> -f <file> / zdb2 restore <folder> -f <file>. A dump is a
  script and a restore is that script run, so the two share the client: a
  separate program would only duplicate the argument grammar. }
function ZDB2CLI_Tool_Main(const Args: array of string; out Out_, Err_: string): Integer;
var
  i, n: Integer;
  what, folder, file_, only: string;
  quiet, with_schema, with_data: Boolean;
  ufolder: U_String;
  cli: TZDB2CLI;
  ok: Boolean;
begin
  Out_ := '';
  Err_ := '';
  what := LowerCase(Args[0]);
  folder := '';
  file_ := '';
  only := '';
  quiet := False;
  with_schema := True;
  with_data := True;
  i := 1;
  n := Length(Args);
  while i < n do
    begin
      if (Args[i] = '-h') or (Args[i] = '--help') then
        begin
          Out_ := ZDB2CLI_Help;
          exit(ZDB2CLI_Exit_Ok);
        end
      else if (Args[i] = '-V') or (Args[i] = '--version') then
        begin
          Out_ := 'zdb2 ' + ZDB2CLI_Version;
          exit(ZDB2CLI_Exit_Ok);
        end
      else if ((Args[i] = '-f') or (Args[i] = '--file')) and (i + 1 < n) then
        begin
          inc(i);
          file_ := Args[i];
        end
      else if ((Args[i] = '--table') or (Args[i] = '-T')) and (i + 1 < n) then
        begin
          inc(i);
          only := Args[i];
        end
      else if (Args[i] = '--schema-only') or (Args[i] = '-s') then
          with_data := False
      else if (Args[i] = '--data-only') or (Args[i] = '-a') then
          with_schema := False
      else if (Args[i] = '-q') or (Args[i] = '--quiet') then
          quiet := True
      else if (Length(Args[i]) > 0) and (Args[i][1] = '-') then
        begin
          Err_ := 'unknown option ' + Args[i];
          exit(ZDB2CLI_Exit_Usage);
        end
      else if folder = '' then
          folder := Args[i]
      else
        begin
          Err_ := 'unexpected argument ' + Args[i];
          exit(ZDB2CLI_Exit_Usage);
        end;
      inc(i);
    end;
  if folder = '' then
    begin
      Err_ := what + ' needs a database folder';
      exit(ZDB2CLI_Exit_Usage);
    end;
  if file_ = '' then
    begin
      Err_ := what + ' needs -f <file>';
      exit(ZDB2CLI_Exit_Usage);
    end;
  ufolder := folder;
  if not umlDirectoryExists(ufolder) then
    begin
      Err_ := 'no such database folder: ' + folder;
      exit(ZDB2CLI_Exit_Usage);
    end;
  cli := TZDB2CLI.Create(ufolder);
  try
    cli.Quiet := quiet;
    if what = 'dump' then
        ok := cli.Dump_To(file_, with_schema, with_data, only, Out_, Err_)
    else
        ok := cli.Exec_File(file_, Out_, Err_);
    if ok then
        Result := ZDB2CLI_Exit_Ok
    else
        Result := ZDB2CLI_Exit_Failed;
  finally
    DisposeObject(cli);
  end;
end;
function ZDB2CLI_Main(const Args: array of string; out Out_, Err_: string): Integer;
var
  i, n, k: Integer;
  folder, cmd_text, cmd_file, out_file: string;
  ufolder: U_String;
  have_c, have_f, quiet, echo, quit_, tuples: Boolean;
  mode: TZDB2CLI_Output;
  sep: string;
  var_pairs: array of string;
  cli: TZDB2CLI;
  ok: Boolean;
begin
  Out_ := '';
  Err_ := '';
  { The migration entries are their own verbs: zdb2 dump ... and zdb2 restore ...
    A folder path never starts with those two words, so the grammar is safe. }
  if (Length(Args) > 0) and ((Args[0] = 'dump') or (Args[0] = 'restore')) then
      exit(ZDB2CLI_Tool_Main(Args, Out_, Err_));
  folder := '';
  cmd_text := '';
  cmd_file := '';
  have_c := False;
  have_f := False;
  quiet := False;
  echo := False;
  mode := ocAligned;
  tuples := False;
  sep := '';
  out_file := '';
  SetLength(var_pairs, 0);

  i := 0;
  n := Length(Args);
  while i < n do
    begin
      if (Args[i] = '-h') or (Args[i] = '--help') then
        begin
          Out_ := ZDB2CLI_Help;
          exit(ZDB2CLI_Exit_Ok);
        end
      else if (Args[i] = '-V') or (Args[i] = '--version') then
        begin
          Out_ := 'zdb2 ' + ZDB2CLI_Version;
          exit(ZDB2CLI_Exit_Ok);
        end
      else if (Args[i] = '-x') or (Args[i] = '--expanded') then
          mode := ocExpanded
      else if (Args[i] = '-A') or (Args[i] = '--unaligned') then
          mode := ocUnaligned
      else if Args[i] = '--csv' then
          mode := ocCSV
      else if (Args[i] = '-t') or (Args[i] = '--tuples-only') then
          tuples := True
      else if ((Args[i] = '-F') or (Args[i] = '--field-separator')) and (i + 1 < n) then
        begin
          inc(i);
          sep := Args[i];
        end
      else if (Args[i] = '-e') or (Args[i] = '--echo') then
          echo := True
      else if ((Args[i] = '-o') or (Args[i] = '--output')) and (i + 1 < n) then
        begin
          inc(i);
          out_file := Args[i];
        end
      else if ((Args[i] = '-v') or (Args[i] = '--set')) and (i + 1 < n) then
        begin
          { psql -v name=value: a value the script sees as @name. Kept as text,
            because that is what a command line can carry. }
          inc(i);
          if Pos('=', Args[i]) = 0 then
            begin
              Err_ := '-v expects name=value';
              exit(ZDB2CLI_Exit_Usage);
            end;
          SetLength(var_pairs, Length(var_pairs) + 1);
          var_pairs[Length(var_pairs) - 1] := Args[i];
        end
      else if (Args[i] = '-q') or (Args[i] = '--quiet') then
          quiet := True
      else if (Args[i] = '-c') and (i + 1 < n) then
        begin
          inc(i);
          cmd_text := Args[i];
          have_c := True;
        end
      else if (Args[i] = '-f') and (i + 1 < n) then
        begin
          inc(i);
          cmd_file := Args[i];
          have_f := True;
        end
      else if (Length(Args[i]) > 0) and (Args[i][1] = '-') then
        begin
          Err_ := 'unknown option ' + Args[i];
          exit(ZDB2CLI_Exit_Usage);
        end
      else if folder = '' then
          folder := Args[i]
      { A second bare word is refused: silently ignoring it is how a mistyped
        table name turns into a run that did nothing. }
      else
        begin
          Err_ := 'unexpected argument ' + Args[i];
          exit(ZDB2CLI_Exit_Usage);
        end;
      inc(i);
    end;

  if have_c and have_f then
    begin
      Err_ := '-c and -f are exclusive';
      exit(ZDB2CLI_Exit_Usage);
    end;
  if folder = '' then
    begin
      Err_ := 'no database folder given';
      exit(ZDB2CLI_Exit_Usage);
    end;
  ufolder := folder;
  if not umlDirectoryExists(ufolder) then
    begin
      Err_ := 'no such database folder: ' + folder;
      exit(ZDB2CLI_Exit_Usage);
    end;
  if not (have_c or have_f) then
    begin
      { Without a command there is nothing to do headless, and blocking on a
        console that may not be there is worse than saying so. }
      Err_ := 'no command given; use -c, -f, or -h';
      exit(ZDB2CLI_Exit_Usage);
    end;

  cli := TZDB2CLI.Create(ufolder);
  try
    cli.Quiet := quiet;
    cli.Echo := echo;
    cli.Output_Mode := mode;
    cli.Tuples_Only := tuples;
    cli.Field_Sep := sep;
    for i := 0 to Length(var_pairs) - 1 do
      begin
        k := Pos('=', var_pairs[i]);
        cli.Set_Var(Copy(var_pairs[i], 1, k - 1), Copy(var_pairs[i], k + 1, Length(var_pairs[i])));
      end;
    if have_c then
        ok := cli.Exec_Line(cmd_text, Out_, Err_, quit_)
    else
        ok := cli.Exec_File(cmd_file, Out_, Err_);
    { -o sends the result stream to a file and leaves the console empty, so a
      caller can pipe the console for messages and still keep the data. }
    if ok and (out_file <> '') then
      begin
        if Write_UTF8_File(out_file, Out_, Err_) then
            Out_ := ''
        else
            ok := False;
      end;
    if ok then
        Result := ZDB2CLI_Exit_Ok
    else
        Result := ZDB2CLI_Exit_Failed;
  finally
    DisposeObject(cli);
  end;
end;

function ZDB2CLI_Shell(const Args: array of string): Integer;


var
  i, n: Integer;
  folder: string;
  ufolder: U_String;
  quiet, echo, tuples: Boolean;
  sep: string;
  mode: TZDB2CLI_Output;
  cli: TZDB2CLI;
  line, out_, err: string;
  quit_, ok: Boolean;
  buffer: string;
begin
  folder := '';
  quiet := False;
  echo := False;
  tuples := False;
  sep := '';
  mode := ocAligned;
  i := 0;
  n := Length(Args);
  while i < n do
    begin
      if (Args[i] = '-q') or (Args[i] = '--quiet') then
          quiet := True
      else if (Args[i] = '-x') or (Args[i] = '--expanded') then
          mode := ocExpanded
      else if (Args[i] = '-A') or (Args[i] = '--unaligned') then
          mode := ocUnaligned
      else if Args[i] = '--csv' then
          mode := ocCSV
      else if (Args[i] = '-t') or (Args[i] = '--tuples-only') then
          tuples := True
      else if ((Args[i] = '-F') or (Args[i] = '--field-separator')) and (i + 1 < n) then
        begin
          inc(i);
          sep := Args[i];
        end
      else if (Args[i] = '-e') or (Args[i] = '--echo') then
          echo := True
      else if (Args[i] = '-V') or (Args[i] = '--version') then
        begin
          WriteLn('zdb2 ' + ZDB2CLI_Version);
          exit(ZDB2CLI_Exit_Ok);
        end
      else if (Args[i] = '-h') or (Args[i] = '--help') then
        begin
          WriteLn(ZDB2CLI_Help);
          exit(ZDB2CLI_Exit_Ok);
        end
      else if folder = '' then
          folder := Args[i]
      else
        begin
          WriteLn(ErrOutput, 'unexpected argument ' + Args[i]);
          exit(ZDB2CLI_Exit_Usage);
        end;
      inc(i);
    end;
  if folder = '' then
    begin
      WriteLn(ErrOutput, 'no database folder given');
      exit(ZDB2CLI_Exit_Usage);
    end;
  ufolder := folder;
  if not umlDirectoryExists(ufolder) then
    begin
      WriteLn(ErrOutput, 'no such database folder: ' + folder);
      exit(ZDB2CLI_Exit_Usage);
    end;

  cli := TZDB2CLI.Create(ufolder);
  try
    cli.Quiet := quiet;
    cli.Echo := echo;
    cli.Output_Mode := mode;
    cli.Tuples_Only := tuples;
    cli.Field_Sep := sep;
    if not quiet then
      begin
        WriteLn('zdb2 shell - type \? for help, \q to quit');
        WriteLn('database: ' + folder);
      end;
    buffer := '';
    Result := ZDB2CLI_Exit_Ok;
    while True do
      begin
        if not quiet then
          begin
            if buffer = '' then
                Write('zdb2> ')
            else
                Write('    -> ');
          end;
        if eof(Input) then
          begin
            if not quiet then
                WriteLn('');
            break;
          end;
        ReadLn(line);
        { A line is executed when it ends with ';' or is a meta command, which is
          the mysql client's rule and keeps a multi-line statement possible. }
        if (buffer = '') and (Length(Trim(line)) > 0) and (Trim(line)[1] = '\') then
            buffer := line
        else
          begin
            if buffer = '' then
                buffer := line
            else
                buffer := buffer + #10 + line;
            if Pos(';', buffer) = 0 then
                continue;
          end;
        ok := cli.Exec_Line(buffer, out_, err, quit_);
        buffer := '';
        if out_ <> '' then
            WriteLn(out_);
        if err <> '' then
            WriteLn(ErrOutput, err);
        if not ok then
            Result := ZDB2CLI_Exit_Failed;
        if quit_ then
            break;
      end;
  finally
    DisposeObject(cli);
  end;
end;

end.

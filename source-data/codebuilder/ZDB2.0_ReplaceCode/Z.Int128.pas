{
  ******************************************************************************
  * Z.Int128 - 128-bit integer support for Delphi and Free Pascal
  *
  * Independent clean-room implementation written for Z-H265. The record layout
  * (the dc0/dc1 and byte/word/dword aliases) is kept for source compatibility
  * with the Z-framework dependency closure. No third-party Int128 code is used.
  ******************************************************************************
}
unit Z.Int128;

{$DEFINE FPC_DELPHI_MODE}
{$I Z.Define.inc}

interface

uses Z.Core, Z.PascalStrings, Z.UPascalStrings;

type
  {$IFDEF FPC}
    TInt128_String = TUPascalString;
  {$ELSE FPC}
    TInt128_String = TPascalString;
  {$ENDIF FPC}

  TUInt128_Buffer = array [0 .. 15] of UInt8;
  PUInt128_Buffer = ^TUInt128_Buffer;
  PUInt128 = ^UInt128;

  UInt128 = packed record
  public
    function ToString: TInt128_String;
    function ToLString: TInt128_String;
    function ToUInt64: UInt64;
    function ToInt64: Int64;
    function ToUInt32: UInt32;
    function ToInt32: Int32;
    function ToUInt16: UInt16;
    function ToInt16: Int16;
    function ToUInt8: UInt8;
    function ToInt8: Int8;

    class operator Implicit(a: UInt8): UInt128;
    class operator Implicit(a: UInt16): UInt128;
    class operator Implicit(a: UInt32): UInt128;
    class operator Implicit(a: UInt64): UInt128;
    class operator Implicit(a: Single): UInt128;
    class operator Implicit(a: Double): UInt128;
    class operator Implicit(a: TInt128_String): UInt128;
    class operator Implicit(a: SystemString): UInt128;
    class operator Implicit(a: UInt128): TInt128_String;
    class operator Implicit(a: UInt128): SystemString;
    class operator Explicit(a: UInt128): UInt64;
    class operator Explicit(a: UInt128): UInt32;
    class operator Explicit(a: UInt128): Int32;
    class operator LogicalNot(a: UInt128): UInt128;
    class operator Negative(a: UInt128): UInt128;
    class operator Equal(a, b: UInt128): Boolean;
    class operator NotEqual(a, b: UInt128): Boolean;
    class operator GreaterThanOrEqual(a, b: UInt128): Boolean;
    class operator GreaterThan(a, b: UInt128): Boolean;
    class operator LessThanOrEqual(a, b: UInt128): Boolean;
    class operator LessThan(a, b: UInt128): Boolean;
    class operator RightShift(a: UInt128; b: Int64): UInt128;
    class operator RightShift(a, b: UInt128): UInt128;
    class operator LeftShift(a: UInt128; b: Int64): UInt128;
    class operator LeftShift(a, b: UInt128): UInt128;
    class operator Add(a, b: UInt128): UInt128;
    class operator Subtract(a, b: UInt128): UInt128;
    class operator Multiply(a, b: UInt128): UInt128;
    class operator IntDivide(a, b: UInt128): UInt128;
    class operator Modulus(a, b: UInt128): UInt128;
    class operator Modulus(a: UInt128; b: Int64): UInt128;
    class operator BitWiseAnd(a, b: UInt128): UInt128;
    class operator BitWiseOr(a, b: UInt128): UInt128;
    class operator BitWiseXor(a, b: UInt128): UInt128;
    class operator Inc(a: UInt128): UInt128;
    class operator Dec(a: UInt128): UInt128;
  public
    case Byte of
      0: (b: TUInt128_Buffer);
      1: (w: array [0 .. 7] of UInt16);
      2: (w0, w1, w2, w3, w4, w5, w6, w7: UInt16);
      3: (c0, c1, c2, c3: UInt32);
      4: (c: array [0 .. 3] of UInt32);
      5: (dc0, dc1: UInt64);
      6: (dc: array [0 .. 1] of UInt64);
  end;

  TUInt128_Array = array of UInt128;
  TInt128_Buffer = TUInt128_Buffer;
  PInt128_Buffer = PUInt128_Buffer;
  PInt128 = ^Int128;

  Int128 = packed record
  public
    class function StrToInt128(a: TInt128_String): Int128; static;
    function Invert: Int128;
    function ToString: TInt128_String;
    function ToLString: TInt128_String;
    function ToUInt64: UInt64;
    function ToInt64: Int64;
    function ToUInt32: UInt32;
    function ToInt32: Int32;
    function ToUInt16: UInt16;
    function ToInt16: Int16;
    function ToUInt8: UInt8;
    function ToInt8: Int8;

    class operator Add(a, b: Int128): Int128;
    class operator Equal(a, b: Int128): Boolean;
    class operator GreaterThan(a, b: Int128): Boolean;
    class operator GreaterThanOrEqual(a, b: Int128): Boolean;
    class operator Implicit(a: Int8): Int128;
    class operator Implicit(a: UInt8): Int128;
    class operator Implicit(a: Int16): Int128;
    class operator Implicit(a: UInt16): Int128;
    class operator Implicit(a: Int32): Int128;
    class operator Implicit(a: UInt32): Int128;
    class operator Implicit(a: Int64): Int128;
    class operator Implicit(a: UInt64): Int128;
    class operator Implicit(a: Single): Int128;
    class operator Implicit(a: Double): Int128;
    class operator Implicit(a: Int128): TInt128_String;
    class operator Implicit(a: Int128): SystemString;
    class operator Implicit(a: TInt128_String): Int128;
    class operator Implicit(a: SystemString): Int128;
    class operator Implicit(a: UInt128): Int128;
    class operator Implicit(a: Int128): UInt128;
    class operator Explicit(a: UInt128): Int128;
    class operator Explicit(a: Int128): UInt128;
    class operator Explicit(a: Int128): Int32;
    class operator LeftShift(a: Int128; Shift: Int64): Int128;
    class operator LeftShift(a, Shift: Int128): Int128;
    class operator LessThan(a, b: Int128): Boolean;
    class operator LessThanOrEqual(a, b: Int128): Boolean;
    class operator LogicalNot(a: Int128): Int128;
    class operator Multiply(a, b: Int128): Int128;
    class operator NotEqual(a, b: Int128): Boolean;
    class operator RightShift(a: Int128; Shift: Int64): Int128;
    class operator RightShift(a, Shift: Int128): Int128;
    class operator Subtract(a, b: Int128): Int128;
    class operator IntDivide(a, b: Int128): Int128;
    class operator Modulus(a, b: Int128): Int128;
    class operator BitWiseOr(a, b: Int128): Int128;
    class operator BitWiseXor(a, b: Int128): Int128;
    class operator BitWiseAnd(a, b: Int128): Int128;
    class operator Negative(a: Int128): Int128;
    class operator Inc(a: Int128): Int128;
    class operator Dec(a: Int128): Int128;
  public
    case Byte of
      0: (b: TInt128_Buffer);
      1: (w: array [0 .. 7] of UInt16);
      2: (w0, w1, w2, w3, w4, w5, w6, w7: UInt16);
      3: (c0, c1, c2, c3: UInt32);
      4: (c: array [0 .. 3] of UInt32);
      5: (dc0, dc1: UInt64);
      6: (dc: array [0 .. 1] of UInt64);
  end;

  TInt128_Array = array of Int128;
  TAtomInt128 = TAtomVar<Int128>;

function CompareCardinal(const c1, c2: Cardinal): integer;
function CompareInteger(const Int1, Int2: integer): integer;
function CompareInt64(const Int1, Int2: Int64): integer;
function CompareUInt64(const Int1, Int2: UInt64): integer;
function ComparePointer(const Item1, Item2: pointer): integer;
function CompareBool(const Bool1, Bool2: Boolean): integer;
function CompareInt128(const Int1, Int2: Int128): integer;
function CompareUInt128(const Int1, Int2: UInt128): integer;

function Max(const v1, v2: UInt64): UInt64; overload;
function Max(const v1, v2: Cardinal): Cardinal; overload;
function Max(const v1, v2: Word): Word; overload;
function Max(const v1, v2: Byte): Byte; overload;
function Max(const v1, v2: Int64): Int64; overload;
function Max(const v1, v2: integer): integer; overload;
function Max(const v1, v2: SmallInt): SmallInt; overload;
function Max(const v1, v2: ShortInt): ShortInt; overload;
function Max(const v1, v2: Double): Double; overload;
function Max(const v1, v2: Single): Single; overload;
function Max(const v1, v2: UInt128): UInt128; overload;
function Max(const v1, v2: Int128): Int128; overload;

function Min(const v1, v2: UInt64): UInt64; overload;
function Min(const v1, v2: Cardinal): Cardinal; overload;
function Min(const v1, v2: Word): Word; overload;
function Min(const v1, v2: Byte): Byte; overload;
function Min(const v1, v2: Int64): Int64; overload;
function Min(const v1, v2: integer): integer; overload;
function Min(const v1, v2: SmallInt): SmallInt; overload;
function Min(const v1, v2: ShortInt): ShortInt; overload;
function Min(const v1, v2: Double): Double; overload;
function Min(const v1, v2: Single): Single; overload;
function Min(const v1, v2: UInt128): UInt128; overload;
function Min(const v1, v2: Int128): Int128; overload;

function Clamp(const v, min_, max_: integer): integer; overload;
function Clamp(const v, min_, max_: UInt64): UInt64; overload;
function Clamp(const v, min_, max_: Cardinal): Cardinal; overload;
function Clamp(const v, min_, max_: Word): Word; overload;
function Clamp(const v, min_, max_: Byte): Byte; overload;
function Clamp(const v, min_, max_: Int64): Int64; overload;
function Clamp(const v, min_, max_: SmallInt): SmallInt; overload;
function Clamp(const v, min_, max_: ShortInt): ShortInt; overload;
function Clamp(const v, min_, max_: Double): Double; overload;
function Clamp(const v, min_, max_: Single): Single; overload;
function Clamp(const v, min_, max_: UInt128): UInt128; overload;
function Clamp(const v, min_, max_: Int128): Int128; overload;

function InRange(const v, min_, max_: integer): Boolean; overload;
function InRange(const v, min_, max_: UInt64): Boolean; overload;
function InRange(const v, min_, max_: Cardinal): Boolean; overload;
function InRange(const v, min_, max_: Word): Boolean; overload;
function InRange(const v, min_, max_: Byte): Boolean; overload;
function InRange(const v, min_, max_: Int64): Boolean; overload;
function InRange(const v, min_, max_: SmallInt): Boolean; overload;
function InRange(const v, min_, max_: ShortInt): Boolean; overload;
function InRange(const v, min_, max_: Double): Boolean; overload;
function InRange(const v, min_, max_: Single): Boolean; overload;
function InRange(const v, min_, max_: UInt128): Boolean; overload;
function InRange(const v, min_, max_: Int128): Boolean; overload;

const
  varType_UInt128 = $187;
  Ten: UInt128 = (dc0: $A; dc1: 0);
  Neg1: Int128 = (dc0: 0; dc1: $8000000000000000);

implementation

uses SysUtils;

const
  SignBit: UInt64 = $8000000000000000;

function I2U(const A: Int128): UInt128; inline;
begin
  Result.dc0 := A.dc0;
  Result.dc1 := A.dc1;
end;

function U2I(const A: UInt128): Int128; inline;
begin
  Result.dc0 := A.dc0;
  Result.dc1 := A.dc1;
end;

function IsNeg(const A: Int128): Boolean; inline;
begin
  Result := (A.dc1 and SignBit) <> 0;
end;

function CmpU(const A, B: UInt128): Integer; inline;
begin
  if A.c[3] <> B.c[3] then
      Exit(Ord(A.c[3] > B.c[3]) * 2 - 1);
  if A.c[2] <> B.c[2] then
      Exit(Ord(A.c[2] > B.c[2]) * 2 - 1);
  if A.c[1] <> B.c[1] then
      Exit(Ord(A.c[1] > B.c[1]) * 2 - 1);
  if A.c[0] <> B.c[0] then
      Exit(Ord(A.c[0] > B.c[0]) * 2 - 1);
  Result := 0;
end;

function CmpI(const A, B: Int128): Integer; inline;
var
  NA, NB: Boolean;
begin
  NA := IsNeg(A);
  NB := IsNeg(B);
  if NA <> NB then
    begin
      if NA then
          Result := -1
      else
          Result := 1;
    end
  else
      Result := CmpU(I2U(A), I2U(B));
end;

function AddU(const A, B: UInt128; out R: UInt128; out Overflow: Boolean): Boolean;
var
  i: Integer;
  Carry, T: UInt64;
begin
  Carry := 0;
  for i := 0 to 3 do
    begin
      T := UInt64(A.c[i]) + UInt64(B.c[i]) + Carry;
      R.c[i] := UInt32(T and $FFFFFFFF);
      Carry := T shr 32;
    end;
  Overflow := Carry <> 0;
  Result := not Overflow;
end;

function SubU(const A, B: UInt128; out R: UInt128; out Overflow: Boolean): Boolean;
var
  i: Integer;
  Borrow, Sub: UInt64;
  AI, BI: UInt64;
begin
  Borrow := 0;
  for i := 0 to 3 do
    begin
      AI := A.c[i];
      BI := B.c[i];
      Sub := BI + Borrow;
      if AI < Sub then
        begin
          R.c[i] := UInt32((AI + $100000000) - Sub);
          Borrow := 1;
        end
      else
        begin
          R.c[i] := UInt32(AI - Sub);
          Borrow := 0;
        end;
    end;
  Overflow := Borrow <> 0;
  Result := not Overflow;
end;

function NegU(const A: UInt128): UInt128;
var
  i: Integer;
  Carry: UInt64;
  T: UInt64;
begin
  Carry := 1;
  for i := 0 to 3 do
    begin
      T := UInt64(not A.c[i]) + Carry;
      Result.c[i] := UInt32(T and $FFFFFFFF);
      Carry := T shr 32;
    end;
end;

function MulU(const A, B: UInt128; out R: UInt128; out Overflow: Boolean): Boolean;
var
  T: array [0 .. 7] of UInt32;
  i, j, k: Integer;
  Carry, Cur: UInt64;
begin
  for i := 0 to 7 do
      T[i] := 0;
  for i := 0 to 3 do
    begin
      Carry := 0;
      for j := 0 to 3 do
        begin
          Cur := UInt64(A.c[i]) * UInt64(B.c[j]) + UInt64(T[i + j]) + Carry;
          T[i + j] := UInt32(Cur and $FFFFFFFF);
          Carry := Cur shr 32;
        end;
      k := i + 4;
      while (Carry <> 0) and (k <= 7) do
        begin
          Cur := UInt64(T[k]) + Carry;
          T[k] := UInt32(Cur and $FFFFFFFF);
          Carry := Cur shr 32;
          Inc(k);
        end;
    end;
  for i := 0 to 3 do
      R.c[i] := T[i];
  Overflow := (T[4] or T[5] or T[6] or T[7]) <> 0;
  Result := not Overflow;
end;

procedure DivModU(const A, B: UInt128; out Q, R: UInt128);
var
  Rem: array [0 .. 4] of UInt32;
  i, j: Integer;
  PrevCarry, Cur: UInt64;
  Bit: UInt32;
  Ge: Boolean;
  Borrow, Sub, RJ: UInt64;
begin
  if (B.dc0 = 0) and (B.dc1 = 0) then
      raise EDivByZero.Create('Division by zero');
  for j := 0 to 4 do
      Rem[j] := 0;
  Q.dc0 := 0;
  Q.dc1 := 0;
  for i := 127 downto 0 do
    begin
      PrevCarry := 0;
      for j := 0 to 4 do
        begin
          Cur := UInt64(Rem[j]);
          Rem[j] := UInt32(((Cur shl 1) and $FFFFFFFF) or PrevCarry);
          PrevCarry := Cur shr 31;
        end;
      Bit := (A.c[i shr 5] shr (i and 31)) and 1;
      Rem[0] := Rem[0] or Bit;
      if Rem[4] <> 0 then
          Ge := True
      else
        begin
          Ge := True;
          for j := 3 downto 0 do
            begin
              if Rem[j] > B.c[j] then
                  Break
              else if Rem[j] < B.c[j] then
                begin
                  Ge := False;
                  Break;
                end;
            end;
        end;
      if Ge then
        begin
          Borrow := 0;
          for j := 0 to 3 do
            begin
              RJ := Rem[j];
              Sub := UInt64(B.c[j]) + Borrow;
              if RJ < Sub then
                begin
                  Rem[j] := UInt32((RJ + $100000000) - Sub);
                  Borrow := 1;
                end
              else
                begin
                  Rem[j] := UInt32(RJ - Sub);
                  Borrow := 0;
                end;
            end;
          if Rem[4] <> 0 then
              Rem[4] := Rem[4] - 1;
          Q.c[i shr 5] := Q.c[i shr 5] or (UInt32(1) shl (i and 31));
        end;
    end;
  R.c[0] := Rem[0];
  R.c[1] := Rem[1];
  R.c[2] := Rem[2];
  R.c[3] := Rem[3];
end;

function ShrU(const A: UInt128; N: Int64): UInt128; forward;

function ShlU(const A: UInt128; N: Int64): UInt128;
var
  LimbShift, BitShift, i: Integer;
  V: UInt32;
begin
  if N < 0 then
    begin
      if N <= -128 then
          Exit(UInt128(0));
      Exit(ShrU(A, -N));
    end;
  if N >= 128 then
      Exit(UInt128(0));
  LimbShift := Integer(N div 32);
  BitShift := Integer(N mod 32);
  Result.dc0 := 0;
  Result.dc1 := 0;
  for i := 0 to 3 do
    begin
      if i >= LimbShift then
        begin
          V := A.c[i - LimbShift] shl BitShift;
          if (BitShift > 0) and (i - LimbShift - 1 >= 0) then
              V := V or (A.c[i - LimbShift - 1] shr (32 - BitShift));
          Result.c[i] := V;
        end;
    end;
end;

function ShrU(const A: UInt128; N: Int64): UInt128;
var
  LimbShift, BitShift, i: Integer;
  V: UInt32;
begin
  if N < 0 then
    begin
      if N <= -128 then
          Exit(UInt128(0));
      Exit(ShlU(A, -N));
    end;
  if N >= 128 then
      Exit(UInt128(0));
  LimbShift := Integer(N div 32);
  BitShift := Integer(N mod 32);
  Result.dc0 := 0;
  Result.dc1 := 0;
  for i := 3 downto 0 do
    begin
      if i + LimbShift <= 3 then
        begin
          V := A.c[i + LimbShift] shr BitShift;
          if (BitShift > 0) and (i + LimbShift + 1 <= 3) then
              V := V or (A.c[i + LimbShift + 1] shl (32 - BitShift));
          Result.c[i] := V;
        end;
    end;
end;

function ShiftCountU(const B: UInt128): Integer;
begin
  if B.dc1 <> 0 then
      Exit(128);
  if B.dc0 >= 128 then
      Exit(128);
  Result := Integer(B.dc0);
end;

function ShiftCountI(const B: Int128): Int64;
begin
  if IsNeg(B) then
      Exit(-1);
  if B.dc1 <> 0 then
      Exit(128);
  if B.dc0 >= 128 then
      Exit(128);
  Result := Int64(B.dc0);
end;

function UToStr(const A: UInt128): SystemString;
var
  T, Q, R: UInt128;
  D: Byte;
  S: SystemString;
begin
  T := A;
  S := '';
  if (T.dc0 = 0) and (T.dc1 = 0) then
      Exit('0');
  while (T.dc0 <> 0) or (T.dc1 <> 0) do
    begin
      DivModU(T, Ten, Q, R);
      D := Byte(R.dc0);
      S := SystemString(Chr(Ord('0') + D)) + S;
      T := Q;
    end;
  Result := S;
end;

function ParseU(const S: SystemString; out V: UInt128): Boolean;
var
  i, Start: Integer;
  Digit: UInt32;
  R: UInt128;
  Ov: Boolean;
begin
  V.dc0 := 0;
  V.dc1 := 0;
  Start := 1;
  if Length(S) = 0 then
      Exit(False);
  if (S[1] = 'L') or (S[1] = 'l') or (S[1] = '+') then
      Start := 2;
  if Start > Length(S) then
      Exit(False);
  for i := Start to Length(S) do
    begin
      if (S[i] < '0') or (S[i] > '9') then
          Exit(False);
      Digit := Ord(S[i]) - Ord('0');
      MulU(V, Ten, R, Ov);
      if Ov then
          Exit(False);
      AddU(R, UInt128(Digit), V, Ov);
      if Ov then
          Exit(False);
    end;
  Result := True;
end;

function ParseI(const S: SystemString; out V: Int128): Boolean;
var
  Neg: Boolean;
  Start, i: Integer;
  U, R: UInt128;
  Digit: UInt32;
  Ov: Boolean;
  Mag: UInt128;
  Limit: UInt128;
begin
  V.dc0 := 0;
  V.dc1 := 0;
  if Length(S) = 0 then
      Exit(False);
  Start := 1;
  if (S[1] = 'L') or (S[1] = 'l') then
      Start := 2;
  if Start > Length(S) then
      Exit(False);
  Neg := False;
  if (S[Start] = '-') or (S[Start] = '+') then
    begin
      Neg := S[Start] = '-';
      Inc(Start);
    end;
  if Start > Length(S) then
      Exit(False);
  U.dc0 := 0;
  U.dc1 := 0;
  for i := Start to Length(S) do
    begin
      if (S[i] < '0') or (S[i] > '9') then
          Exit(False);
      Digit := Ord(S[i]) - Ord('0');
      MulU(U, Ten, R, Ov);
      if Ov then
          Exit(False);
      AddU(R, UInt128(Digit), U, Ov);
      if Ov then
          Exit(False);
    end;
  Limit.dc0 := 0;
  Limit.dc1 := SignBit;
  if Neg then
    begin
      if CmpU(U, Limit) > 0 then
          Exit(False);
      if CmpU(U, Limit) = 0 then
          V := U2I(U)
      else
          V := U2I(NegU(U));
    end
  else
    begin
      Limit.dc1 := UInt64($7FFFFFFFFFFFFFFF);
      if CmpU(U, Limit) > 0 then
          Exit(False);
      V := U2I(U);
    end;
  Result := True;
end;

function IToStr(const A: Int128): SystemString;
var
  U: UInt128;
begin
  if IsNeg(A) then
    begin
      U := NegU(I2U(A));
      Result := '-' + UToStr(U);
    end
  else
      Result := UToStr(I2U(A));
end;

function UInt128.ToString: TInt128_String;
begin
  Result := TInt128_String(UToStr(Self));
end;

function UInt128.ToLString: TInt128_String;
begin
  Result := 'L' + ToString;
end;

function UInt128.ToUInt64: UInt64;
begin
  Result := Self.dc0;
end;

function UInt128.ToInt64: Int64;
begin
  Result := Int64(Self.dc0);
end;

function UInt128.ToUInt32: UInt32;
begin
  Result := Self.c0;
end;

function UInt128.ToInt32: Int32;
begin
  Result := Int32(Self.c0);
end;

function UInt128.ToUInt16: UInt16;
begin
  Result := Self.w0;
end;

function UInt128.ToInt16: Int16;
begin
  Result := Int16(Self.w0);
end;

function UInt128.ToUInt8: UInt8;
begin
  Result := Self.b[0];
end;

function UInt128.ToInt8: Int8;
begin
  Result := Int8(Self.b[0]);
end;

class operator UInt128.Implicit(a: UInt8): UInt128;
begin
  Result.dc0 := a;
  Result.dc1 := 0;
end;

class operator UInt128.Implicit(a: UInt16): UInt128;
begin
  Result.dc0 := a;
  Result.dc1 := 0;
end;

class operator UInt128.Implicit(a: UInt32): UInt128;
begin
  Result.dc0 := a;
  Result.dc1 := 0;
end;

class operator UInt128.Implicit(a: UInt64): UInt128;
begin
  Result.dc0 := a;
  Result.dc1 := 0;
end;

class operator UInt128.Implicit(a: Single): UInt128;
var
  r: Int64;
begin
  if a < 0 then
      raise EIntOverflow.Create('Negative value cannot be converted to UInt128');
  r := Round(a);
  if r < 0 then
      raise EIntOverflow.Create('Overflow');
  Result.dc0 := UInt64(r);
  Result.dc1 := 0;
end;

class operator UInt128.Implicit(a: Double): UInt128;
var
  r: Int64;
begin
  if a < 0 then
      raise EIntOverflow.Create('Negative value cannot be converted to UInt128');
  r := Round(a);
  if r < 0 then
      raise EIntOverflow.Create('Overflow');
  Result.dc0 := UInt64(r);
  Result.dc1 := 0;
end;

class operator UInt128.Implicit(a: TInt128_String): UInt128;
begin
  if not ParseU(a.Text, Result) then
      raise EConvertError.Create('Invalid UInt128 string: ' + SystemString(a.Text));
end;

class operator UInt128.Implicit(a: SystemString): UInt128;
begin
  if not ParseU(a, Result) then
      raise EConvertError.Create('Invalid UInt128 string: ' + a);
end;

class operator UInt128.Implicit(a: UInt128): TInt128_String;
begin
  Result := TInt128_String(UToStr(a));
end;

class operator UInt128.Implicit(a: UInt128): SystemString;
begin
  Result := UToStr(a);
end;

class operator UInt128.Explicit(a: UInt128): UInt64;
begin
  Result := a.dc0;
end;

class operator UInt128.Explicit(a: UInt128): UInt32;
begin
  Result := a.c0;
end;

class operator UInt128.Explicit(a: UInt128): Int32;
begin
  Result := Int32(a.c0);
end;

class operator UInt128.LogicalNot(a: UInt128): UInt128;
var
  i: Integer;
begin
  for i := 0 to 3 do
      Result.c[i] := not a.c[i];
end;

class operator UInt128.Negative(a: UInt128): UInt128;
begin
  raise EIntOverflow.Create('Negative is not defined for UInt128');
end;

class operator UInt128.Equal(a, b: UInt128): Boolean;
begin
  Result := (a.dc0 = b.dc0) and (a.dc1 = b.dc1);
end;

class operator UInt128.NotEqual(a, b: UInt128): Boolean;
begin
  Result := not (a = b);
end;

class operator UInt128.GreaterThan(a, b: UInt128): Boolean;
begin
  Result := CmpU(a, b) > 0;
end;

class operator UInt128.GreaterThanOrEqual(a, b: UInt128): Boolean;
begin
  Result := CmpU(a, b) >= 0;
end;

class operator UInt128.LessThan(a, b: UInt128): Boolean;
begin
  Result := CmpU(a, b) < 0;
end;

class operator UInt128.LessThanOrEqual(a, b: UInt128): Boolean;
begin
  Result := CmpU(a, b) <= 0;
end;

class operator UInt128.RightShift(a: UInt128; b: Int64): UInt128;
begin
  Result := ShrU(a, b);
end;

class operator UInt128.RightShift(a, b: UInt128): UInt128;
begin
  Result := ShrU(a, ShiftCountU(b));
end;

class operator UInt128.LeftShift(a: UInt128; b: Int64): UInt128;
begin
  Result := ShlU(a, b);
end;

class operator UInt128.LeftShift(a, b: UInt128): UInt128;
begin
  Result := ShlU(a, ShiftCountU(b));
end;

class operator UInt128.Add(a, b: UInt128): UInt128;
var
  Ov: Boolean;
begin
  AddU(a, b, Result, Ov);
  if Ov then
      raise EIntOverflow.Create('UInt128 addition overflow');
end;

class operator UInt128.Subtract(a, b: UInt128): UInt128;
var
  Ov: Boolean;
begin
  SubU(a, b, Result, Ov);
  if Ov then
      raise EIntOverflow.Create('UInt128 subtraction overflow');
end;

class operator UInt128.Multiply(a, b: UInt128): UInt128;
var
  Ov: Boolean;
begin
  MulU(a, b, Result, Ov);
  if Ov then
      raise EIntOverflow.Create('UInt128 multiplication overflow');
end;

class operator UInt128.IntDivide(a, b: UInt128): UInt128;
var
  R: UInt128;
begin
  DivModU(a, b, Result, R);
end;

class operator UInt128.Modulus(a, b: UInt128): UInt128;
var
  Q: UInt128;
begin
  DivModU(a, b, Q, Result);
end;

class operator UInt128.Modulus(a: UInt128; b: Int64): UInt128;
var
  Q: UInt128;
  BB: UInt128;
begin
  if b < 0 then
      raise EIntOverflow.Create('Negative divisor');
  BB := UInt128(UInt64(b));
  DivModU(a, BB, Q, Result);
end;

class operator UInt128.BitWiseAnd(a, b: UInt128): UInt128;
var
  i: Integer;
begin
  for i := 0 to 3 do
      Result.c[i] := a.c[i] and b.c[i];
end;

class operator UInt128.BitWiseOr(a, b: UInt128): UInt128;
var
  i: Integer;
begin
  for i := 0 to 3 do
      Result.c[i] := a.c[i] or b.c[i];
end;

class operator UInt128.BitWiseXor(a, b: UInt128): UInt128;
var
  i: Integer;
begin
  for i := 0 to 3 do
      Result.c[i] := a.c[i] xor b.c[i];
end;

class operator UInt128.Inc(a: UInt128): UInt128;
begin
  Result := a + UInt128(1);
end;

class operator UInt128.Dec(a: UInt128): UInt128;
begin
  Result := a - UInt128(1);
end;

class function Int128.StrToInt128(a: TInt128_String): Int128;
begin
  if not ParseI(a.Text, Result) then
      raise EConvertError.Create('Invalid Int128 string: ' + SystemString(a.Text));
end;

function Int128.Invert: Int128;
begin
  Result.dc0 := not Self.dc0;
  Result.dc1 := not Self.dc1;
end;

function Int128.ToString: TInt128_String;
begin
  Result := TInt128_String(IToStr(Self));
end;

function Int128.ToLString: TInt128_String;
begin
  Result := 'L' + ToString;
end;

function Int128.ToUInt64: UInt64;
begin
  Result := Self.dc0;
end;

function Int128.ToInt64: Int64;
begin
  Result := Int64(Self.dc0);
end;

function Int128.ToUInt32: UInt32;
begin
  Result := Self.c0;
end;

function Int128.ToInt32: Int32;
begin
  Result := Int32(Self.dc0);
end;

function Int128.ToUInt16: UInt16;
begin
  Result := Self.w0;
end;

function Int128.ToInt16: Int16;
begin
  Result := Int16(Self.w0);
end;

function Int128.ToUInt8: UInt8;
begin
  Result := Self.b[0];
end;

function Int128.ToInt8: Int8;
begin
  Result := Int8(Self.b[0]);
end;

class operator Int128.Add(a, b: Int128): Int128;
var
  R: UInt128;
  Ov: Boolean;
begin
  AddU(I2U(a), I2U(b), R, Ov);
  if Ov then
      raise EIntOverflow.Create('Int128 addition overflow');
  Result := U2I(R);
end;

class operator Int128.Subtract(a, b: Int128): Int128;
var
  R: UInt128;
  Ov: Boolean;
begin
  SubU(I2U(a), I2U(b), R, Ov);
  if Ov then
      raise EIntOverflow.Create('Int128 subtraction overflow');
  Result := U2I(R);
end;

class operator Int128.Multiply(a, b: Int128): Int128;
var
  A2, B2, R: UInt128;
  ANeg, BNeg, Ov: Boolean;
begin
  ANeg := IsNeg(a);
  BNeg := IsNeg(b);
  A2 := I2U(a);
  B2 := I2U(b);
  if ANeg then
      A2 := NegU(A2);
  if BNeg then
      B2 := NegU(B2);
  MulU(A2, B2, R, Ov);
  if Ov then
      raise EIntOverflow.Create('Int128 multiplication overflow');
  if ANeg xor BNeg then
    begin
      if (R.dc1 and SignBit) <> 0 then
        begin
          if (R.dc1 <> SignBit) or (R.dc0 <> 0) then
              raise EIntOverflow.Create('Int128 multiplication overflow');
          Result := U2I(R);
        end
      else
          Result := U2I(NegU(R));
    end
  else
    begin
      if (R.dc1 and SignBit) <> 0 then
          raise EIntOverflow.Create('Int128 multiplication overflow');
      Result := U2I(R);
    end;
end;

class operator Int128.IntDivide(a, b: Int128): Int128;
var
  A2, B2, Q, R: UInt128;
  ANeg, BNeg, QNeg: Boolean;
  Limit: UInt128;
begin
  if (b.dc0 = 0) and (b.dc1 = 0) then
      raise EDivByZero.Create('Division by zero');
  ANeg := IsNeg(a);
  BNeg := IsNeg(b);
  A2 := I2U(a);
  B2 := I2U(b);
  if ANeg then
      A2 := NegU(A2);
  if BNeg then
      B2 := NegU(B2);
  DivModU(A2, B2, Q, R);
  QNeg := ANeg xor BNeg;
  if QNeg then
    begin
      if (Q.dc1 and SignBit) <> 0 then
        begin
          if (Q.dc1 <> SignBit) or (Q.dc0 <> 0) then
              raise EIntOverflow.Create('Int128 division overflow');
          Result := U2I(Q);
        end
      else
          Result := U2I(NegU(Q));
    end
  else
    begin
      if (Q.dc1 and SignBit) <> 0 then
          raise EIntOverflow.Create('Int128 division overflow');
      Result := U2I(Q);
    end;
end;

class operator Int128.Modulus(a, b: Int128): Int128;
var
  A2, B2, Q, R: UInt128;
  ANeg, BNeg: Boolean;
begin
  if (b.dc0 = 0) and (b.dc1 = 0) then
      raise EDivByZero.Create('Division by zero');
  ANeg := IsNeg(a);
  BNeg := IsNeg(b);
  A2 := I2U(a);
  B2 := I2U(b);
  if ANeg then
      A2 := NegU(A2);
  if BNeg then
      B2 := NegU(B2);
  DivModU(A2, B2, Q, R);
  if ANeg and ((R.dc0 <> 0) or (R.dc1 <> 0)) then
      Result := U2I(NegU(R))
  else
      Result := U2I(R);
end;

class operator Int128.Equal(a, b: Int128): Boolean;
begin
  Result := (a.dc0 = b.dc0) and (a.dc1 = b.dc1);
end;

class operator Int128.NotEqual(a, b: Int128): Boolean;
begin
  Result := not (a = b);
end;

class operator Int128.GreaterThan(a, b: Int128): Boolean;
begin
  Result := CmpI(a, b) > 0;
end;

class operator Int128.GreaterThanOrEqual(a, b: Int128): Boolean;
begin
  Result := CmpI(a, b) >= 0;
end;

class operator Int128.LessThan(a, b: Int128): Boolean;
begin
  Result := CmpI(a, b) < 0;
end;

class operator Int128.LessThanOrEqual(a, b: Int128): Boolean;
begin
  Result := CmpI(a, b) <= 0;
end;

class operator Int128.LogicalNot(a: Int128): Int128;
begin
  Result := a.Invert;
end;

class operator Int128.Negative(a: Int128): Int128;
var
  U: UInt128;
begin
  if (a.dc0 = 0) and (a.dc1 = SignBit) then
      raise EIntOverflow.Create('Int128 negation overflow');
  U := NegU(I2U(a));
  Result := U2I(U);
end;

class operator Int128.BitWiseAnd(a, b: Int128): Int128;
var
  i: Integer;
begin
  for i := 0 to 3 do
      Result.c[i] := a.c[i] and b.c[i];
end;

class operator Int128.BitWiseOr(a, b: Int128): Int128;
var
  i: Integer;
begin
  for i := 0 to 3 do
      Result.c[i] := a.c[i] or b.c[i];
end;

class operator Int128.BitWiseXor(a, b: Int128): Int128;
var
  i: Integer;
begin
  for i := 0 to 3 do
      Result.c[i] := a.c[i] xor b.c[i];
end;

class operator Int128.LeftShift(a: Int128; Shift: Int64): Int128;
begin
  if Shift < 0 then
    begin
      if Shift <= -128 then
        begin
          if IsNeg(a) then
              Result := U2I(NegU(UInt128(0)))
          else
              Result := U2I(UInt128(0));
        end
      else
          Result := U2I(ShrU(I2U(a), -Shift));
    end
  else
      Result := U2I(ShlU(I2U(a), Shift));
end;

class operator Int128.LeftShift(a, Shift: Int128): Int128;
begin
  Result := U2I(ShlU(I2U(a), ShiftCountI(Shift)));
end;

class operator Int128.RightShift(a: Int128; Shift: Int64): Int128;
var
  R: UInt128;
  i: Integer;
begin
  if Shift < 0 then
    begin
      if Shift <= -128 then
          Exit(U2I(ShlU(I2U(a), 128)))
      else
          Exit(U2I(ShlU(I2U(a), -Shift)));
    end;
  if Shift >= 128 then
    begin
      if IsNeg(a) then
          Result := U2I(NegU(UInt128(0)))
      else
          Result := U2I(UInt128(0));
      Exit;
    end;
  R := ShrU(I2U(a), Shift);
  if IsNeg(a) and (Shift > 0) then
    for i := 0 to Integer(Shift) - 1 do
      begin
        if (127 - i) >= 0 then
            R.c[(127 - i) div 32] := R.c[(127 - i) div 32] or (UInt32(1) shl ((127 - i) mod 32));
      end;
  Result := U2I(R);
end;

class operator Int128.RightShift(a, Shift: Int128): Int128;
var
  n: Int64;
begin
  if IsNeg(Shift) then
    begin
      n := -1;
      Result := U2I(ShlU(I2U(a), 128));
      Exit;
    end;
  if Shift.dc1 <> 0 then
      n := 128
  else if Shift.dc0 >= 128 then
      n := 128
  else
      n := Int64(Shift.dc0);
  Result := U2I(ShrU(I2U(a), n));
end;

class operator Int128.Inc(a: Int128): Int128;
begin
  Result := a + Int128(1);
end;

class operator Int128.Dec(a: Int128): Int128;
begin
  Result := a - Int128(1);
end;

class operator Int128.Implicit(a: Int8): Int128;
begin
  Result.dc0 := UInt64(Int64(a));
  if a < 0 then
      Result.dc1 := High(UInt64)
  else
      Result.dc1 := 0;
end;

class operator Int128.Implicit(a: UInt8): Int128;
begin
  Result.dc0 := a;
  Result.dc1 := 0;
end;

class operator Int128.Implicit(a: Int16): Int128;
begin
  Result.dc0 := UInt64(Int64(a));
  if a < 0 then
      Result.dc1 := High(UInt64)
  else
      Result.dc1 := 0;
end;

class operator Int128.Implicit(a: UInt16): Int128;
begin
  Result.dc0 := a;
  Result.dc1 := 0;
end;

class operator Int128.Implicit(a: Int32): Int128;
begin
  Result.dc0 := UInt64(Int64(a));
  if a < 0 then
      Result.dc1 := High(UInt64)
  else
      Result.dc1 := 0;
end;

class operator Int128.Implicit(a: UInt32): Int128;
begin
  Result.dc0 := a;
  Result.dc1 := 0;
end;

class operator Int128.Implicit(a: Int64): Int128;
begin
  Result.dc0 := UInt64(a);
  if a < 0 then
      Result.dc1 := High(UInt64)
  else
      Result.dc1 := 0;
end;

class operator Int128.Implicit(a: UInt64): Int128;
begin
  if a > UInt64(High(Int64)) then
      raise EIntOverflow.Create('UInt64 value does not fit in Int128 positive range');
  Result.dc0 := a;
  Result.dc1 := 0;
end;

class operator Int128.Implicit(a: Single): Int128;
begin
  Result := Int128(Int64(Round(a)));
end;

class operator Int128.Implicit(a: Double): Int128;
begin
  Result := Int128(Int64(Round(a)));
end;

class operator Int128.Implicit(a: Int128): TInt128_String;
begin
  Result := TInt128_String(IToStr(a));
end;

class operator Int128.Implicit(a: Int128): SystemString;
begin
  Result := IToStr(a);
end;

class operator Int128.Implicit(a: TInt128_String): Int128;
begin
  if not ParseI(a.Text, Result) then
      raise EConvertError.Create('Invalid Int128 string: ' + SystemString(a.Text));
end;

class operator Int128.Implicit(a: SystemString): Int128;
begin
  if not ParseI(a, Result) then
      raise EConvertError.Create('Invalid Int128 string: ' + a);
end;

class operator Int128.Implicit(a: UInt128): Int128;
begin
  if (a.dc1 and SignBit) <> 0 then
      raise EIntOverflow.Create('UInt128 value does not fit in Int128');
  Result := U2I(a);
end;

class operator Int128.Implicit(a: Int128): UInt128;
begin
  if IsNeg(a) then
      raise EIntOverflow.Create('Negative Int128 cannot be converted to UInt128');
  Result := I2U(a);
end;

class operator Int128.Explicit(a: UInt128): Int128;
begin
  Result := Int128(a);
end;

class operator Int128.Explicit(a: Int128): UInt128;
begin
  Result := UInt128(a);
end;

class operator Int128.Explicit(a: Int128): Int32;
begin
  Result := Int32(a.c0);
end;

function CompareInt(const A, B: Int64): Integer; inline;
begin
  if A < B then Result := -1 else if A > B then Result := 1 else Result := 0;
end;

function CompareUInt(const A, B: UInt64): Integer; inline;
begin
  if A < B then Result := -1 else if A > B then Result := 1 else Result := 0;
end;

function CompareCardinal(const c1, c2: Cardinal): integer;
begin
  if c1 < c2 then Result := -1 else if c1 > c2 then Result := 1 else Result := 0;
end;

function CompareInteger(const Int1, Int2: integer): integer;
begin
  Result := CompareInt(Int1, Int2);
end;

function CompareInt64(const Int1, Int2: Int64): integer;
begin
  Result := CompareInt(Int1, Int2);
end;

function CompareUInt64(const Int1, Int2: UInt64): integer;
begin
  Result := CompareUInt(Int1, Int2);
end;

function ComparePointer(const Item1, Item2: pointer): integer;
begin
  if NativeUInt(Item1) < NativeUInt(Item2) then Result := -1
  else if NativeUInt(Item1) > NativeUInt(Item2) then Result := 1
  else Result := 0;
end;

function CompareBool(const Bool1, Bool2: Boolean): integer;
begin
  if Bool1 = Bool2 then Result := 0 else if Bool1 then Result := 1 else Result := -1;
end;

function CompareInt128(const Int1, Int2: Int128): integer;
begin
  Result := CmpI(Int1, Int2);
end;

function CompareUInt128(const Int1, Int2: UInt128): integer;
begin
  Result := CmpU(Int1, Int2);
end;

function Max(const v1, v2: UInt64): UInt64;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: Cardinal): Cardinal;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: Word): Word;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: Byte): Byte;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: Int64): Int64;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: integer): integer;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: SmallInt): SmallInt;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: ShortInt): ShortInt;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: Double): Double;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: Single): Single;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: UInt128): UInt128;
begin if v1 >= v2 then Result := v1 else Result := v2; end;
function Max(const v1, v2: Int128): Int128;
begin if v1 >= v2 then Result := v1 else Result := v2; end;

function Min(const v1, v2: UInt64): UInt64;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: Cardinal): Cardinal;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: Word): Word;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: Byte): Byte;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: Int64): Int64;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: integer): integer;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: SmallInt): SmallInt;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: ShortInt): ShortInt;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: Double): Double;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: Single): Single;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: UInt128): UInt128;
begin if v1 <= v2 then Result := v1 else Result := v2; end;
function Min(const v1, v2: Int128): Int128;
begin if v1 <= v2 then Result := v1 else Result := v2; end;

function Clamp(const v, min_, max_: integer): integer;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: UInt64): UInt64;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: Cardinal): Cardinal;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: Word): Word;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: Byte): Byte;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: Int64): Int64;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: SmallInt): SmallInt;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: ShortInt): ShortInt;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: Double): Double;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: Single): Single;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: UInt128): UInt128;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;
function Clamp(const v, min_, max_: Int128): Int128;
begin if min_ > max_ then Result := Clamp(v, max_, min_) else if v > max_ then Result := max_ else if v < min_ then Result := min_ else Result := v; end;

function InRange(const v, min_, max_: integer): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: UInt64): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: Cardinal): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: Word): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: Byte): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: Int64): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: SmallInt): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: ShortInt): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: Double): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: Single): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: UInt128): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;
function InRange(const v, min_, max_: Int128): Boolean;
begin Result := (v >= Min(min_, max_)) and (v <= Max(min_, max_)); end;

end.


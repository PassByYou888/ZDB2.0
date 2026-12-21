{ ******************************************************************************
  * Z.AES - Advanced Encryption Standard (Rijndael), FIPS-197
  *
  * Independent clean-room Pascal implementation written for Z-H265.
  * Supports AES-128, AES-192 and AES-256, single-block ECB primitives and
  * the original ECB/CBC stream helper API. No third-party AES code is used.
  ****************************************************************************** }
unit Z.AES;

{$DEFINE FPC_DELPHI_MODE}
{$I Z.Define.inc}

{$POINTERMATH ON}

interface

uses Z.Core;

type
  TAESBuffer = array [0 .. 15] of Byte;
  TAESKey128 = array [0 .. 15] of Byte;
  TAESKey192 = array [0 .. 23] of Byte;
  TAESKey256 = array [0 .. 31] of Byte;
  TAESExpandedKey128 = array [0 .. 43] of Cardinal;
  TAESExpandedKey192 = array [0 .. 53] of Cardinal;
  TAESExpandedKey256 = array [0 .. 63] of Cardinal;

  PAESBuffer = ^TAESBuffer;
  PAESKey128 = ^TAESKey128;
  PAESKey192 = ^TAESKey192;
  PAESKey256 = ^TAESKey256;
  PAESExpandedKey128 = ^TAESExpandedKey128;
  PAESExpandedKey192 = ^TAESExpandedKey192;
  PAESExpandedKey256 = ^TAESExpandedKey256;

procedure ExpandAESKeyForEncryption(const Key: TAESKey128; var ExpandedKey: TAESExpandedKey128); overload;
procedure ExpandAESKeyForEncryption(const Key: TAESKey192; var ExpandedKey: TAESExpandedKey192); overload;
procedure ExpandAESKeyForEncryption(const Key: TAESKey256; var ExpandedKey: TAESExpandedKey256); overload;

procedure EncryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey128; var OutBuf: TAESBuffer); overload;
procedure EncryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey192; var OutBuf: TAESBuffer); overload;
procedure EncryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey256; var OutBuf: TAESBuffer); overload;

procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey128; dest: TCore_Stream); overload;
procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey128; dest: TCore_Stream); overload;
procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey192; dest: TCore_Stream); overload;
procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey192; dest: TCore_Stream); overload;
procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey256; dest: TCore_Stream); overload;
procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey256; dest: TCore_Stream); overload;

procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey128; const InitVector: TAESBuffer; dest: TCore_Stream); overload;
procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey128; const InitVector: TAESBuffer; dest: TCore_Stream); overload;
procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey192; const InitVector: TAESBuffer; dest: TCore_Stream); overload;
procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey192; const InitVector: TAESBuffer; dest: TCore_Stream); overload;
procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey256; const InitVector: TAESBuffer; dest: TCore_Stream); overload;
procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey256; const InitVector: TAESBuffer; dest: TCore_Stream); overload;

procedure ExpandAESKeyForDecryption(var ExpandedKey: TAESExpandedKey128); overload;
procedure ExpandAESKeyForDecryption(const Key: TAESKey128; var ExpandedKey: TAESExpandedKey128); overload;
procedure ExpandAESKeyForDecryption(var ExpandedKey: TAESExpandedKey192); overload;
procedure ExpandAESKeyForDecryption(const Key: TAESKey192; var ExpandedKey: TAESExpandedKey192); overload;
procedure ExpandAESKeyForDecryption(var ExpandedKey: TAESExpandedKey256); overload;
procedure ExpandAESKeyForDecryption(const Key: TAESKey256; var ExpandedKey: TAESExpandedKey256); overload;

procedure DecryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey128; var OutBuf: TAESBuffer); overload;
procedure DecryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey192; var OutBuf: TAESBuffer); overload;
procedure DecryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey256; var OutBuf: TAESBuffer); overload;

procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey128; dest: TCore_Stream); overload;
procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey128; dest: TCore_Stream); overload;
procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey192; dest: TCore_Stream); overload;
procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey192; dest: TCore_Stream); overload;
procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey256; dest: TCore_Stream); overload;
procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey256; dest: TCore_Stream); overload;

procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey128; const InitVector: TAESBuffer; dest: TCore_Stream); overload;
procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey128; const InitVector: TAESBuffer; dest: TCore_Stream); overload;
procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey192; const InitVector: TAESBuffer; dest: TCore_Stream); overload;
procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey192; const InitVector: TAESBuffer; dest: TCore_Stream); overload;
procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey256; const InitVector: TAESBuffer; dest: TCore_Stream); overload;
procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey256; const InitVector: TAESBuffer; dest: TCore_Stream); overload;

implementation

uses SysUtils;

const
  SBox: array [0 .. 255] of Byte = (
     99, 124, 119, 123, 242, 107, 111, 197,  48,   1, 103,  43, 254, 215, 171, 118,
    202, 130, 201, 125, 250,  89,  71, 240, 173, 212, 162, 175, 156, 164, 114, 192,
    183, 253, 147,  38,  54,  63, 247, 204,  52, 165, 229, 241, 113, 216,  49,  21,
      4, 199,  35, 195,  24, 150,   5, 154,   7,  18, 128, 226, 235,  39, 178, 117,
      9, 131,  44,  26,  27, 110,  90, 160,  82,  59, 214, 179,  41, 227,  47, 132,
     83, 209,   0, 237,  32, 252, 177,  91, 106, 203, 190,  57,  74,  76,  88, 207,
    208, 239, 170, 251,  67,  77,  51, 133,  69, 249,   2, 127,  80,  60, 159, 168,
     81, 163,  64, 143, 146, 157,  56, 245, 188, 182, 218,  33,  16, 255, 243, 210,
    205,  12,  19, 236,  95, 151,  68,  23, 196, 167, 126,  61, 100,  93,  25, 115,
     96, 129,  79, 220,  34,  42, 144, 136,  70, 238, 184,  20, 222,  94,  11, 219,
    224,  50,  58,  10,  73,   6,  36,  92, 194, 211, 172,  98, 145, 149, 228, 121,
    231, 200,  55, 109, 141, 213,  78, 169, 108,  86, 244, 234, 101, 122, 174,   8,
    186, 120,  37,  46,  28, 166, 180, 198, 232, 221, 116,  31,  75, 189, 139, 138,
    112,  62, 181, 102,  72,   3, 246,  14,  97,  53,  87, 185, 134, 193,  29, 158,
    225, 248, 152,  17, 105, 217, 142, 148, 155,  30, 135, 233, 206,  85,  40, 223,
    140, 161, 137,  13, 191, 230,  66, 104,  65, 153,  45,  15, 176,  84, 187,  22);

var
  InvSBox: array [0 .. 255] of Byte;

procedure InitTables;
var
  i: Integer;
begin
  for i := 0 to 255 do
      InvSBox[SBox[i]] := Byte(i);
end;

function XTime(x: Byte): Byte; inline;
begin
  Result := Byte((x shl 1) xor (($1B) and (Byte(-(x shr 7)))));
end;

function GMul(a, b: Byte): Byte;
var
  i: Integer;
begin
  Result := 0;
  for i := 0 to 7 do
    begin
      if (b and 1) <> 0 then
          Result := Result xor a;
      a := XTime(a);
      b := b shr 1;
    end;
end;

function SubWord(w: Cardinal): Cardinal; inline;
begin
  Result := (Cardinal(SBox[(w shr 24) and $FF]) shl 24) or
            (Cardinal(SBox[(w shr 16) and $FF]) shl 16) or
            (Cardinal(SBox[(w shr 8) and $FF]) shl 8) or
            Cardinal(SBox[w and $FF]);
end;

function RotWord(w: Cardinal): Cardinal; inline;
begin
  Result := (w shl 8) or (w shr 24);
end;

function Rcon(Index: Integer): Cardinal;
var
  r: Byte;
  i: Integer;
begin
  r := 1;
  for i := 2 to Index do
      r := XTime(r);
  Result := Cardinal(r) shl 24;
end;

procedure ExpandKeyGeneric(Key: PByte; KeyBits: Integer; OutWords: Pointer; TotalWords: Integer);
var
  Nk, i: Integer;
  W: array of Cardinal;
  Temp: Cardinal;
  P: PCardinal;
begin
  Nk := KeyBits div 32;
  SetLength(W, TotalWords);
  for i := 0 to Nk - 1 do
      W[i] := (Cardinal(Key[i * 4]) shl 24) or
              (Cardinal(Key[i * 4 + 1]) shl 16) or
              (Cardinal(Key[i * 4 + 2]) shl 8) or
              Cardinal(Key[i * 4 + 3]);
  for i := Nk to TotalWords - 1 do
    begin
      Temp := W[i - 1];
      if (i mod Nk) = 0 then
          Temp := SubWord(RotWord(Temp)) xor Rcon(i div Nk)
      else if (Nk > 6) and ((i mod Nk) = 4) then
          Temp := SubWord(Temp);
      W[i] := W[i - Nk] xor Temp;
    end;
  P := PCardinal(OutWords);
  for i := 0 to TotalWords - 1 do
      P[i] := W[i];
  SetLength(W, 0);
end;

procedure ExpandAESKeyForEncryption(const Key: TAESKey128; var ExpandedKey: TAESExpandedKey128);
begin
  ExpandKeyGeneric(@Key, 128, @ExpandedKey, 44);
end;

procedure ExpandAESKeyForEncryption(const Key: TAESKey192; var ExpandedKey: TAESExpandedKey192);
begin
  ExpandKeyGeneric(@Key, 192, @ExpandedKey, 54);
end;

procedure ExpandAESKeyForEncryption(const Key: TAESKey256; var ExpandedKey: TAESExpandedKey256);
begin
  ExpandKeyGeneric(@Key, 256, @ExpandedKey, 64);
end;

procedure AddRoundKey(var S: TAESBuffer; KeyPtr: Pointer; Round: Integer);
var
  KW: PCardinal;
  c, r: Integer;
  w: Cardinal;
begin
  KW := PCardinal(KeyPtr);
  for c := 0 to 3 do
    begin
      w := KW[Round * 4 + c];
      for r := 0 to 3 do
          S[c * 4 + r] := S[c * 4 + r] xor Byte((w shr (24 - r * 8)) and $FF);
    end;
end;

procedure SubBytes(var S: TAESBuffer);
var
  i: Integer;
begin
  for i := 0 to 15 do
      S[i] := SBox[S[i]];
end;

procedure InvSubBytes(var S: TAESBuffer);
var
  i: Integer;
begin
  for i := 0 to 15 do
      S[i] := InvSBox[S[i]];
end;

procedure ShiftRows(var S: TAESBuffer);
var
  T: TAESBuffer;
  c, r: Integer;
begin
  T := S;
  for r := 1 to 3 do
    for c := 0 to 3 do
        S[c * 4 + r] := T[((c + r) mod 4) * 4 + r];
end;

procedure InvShiftRows(var S: TAESBuffer);
var
  T: TAESBuffer;
  c, r: Integer;
begin
  T := S;
  for r := 1 to 3 do
    for c := 0 to 3 do
        S[c * 4 + r] := T[((c - r + 4) mod 4) * 4 + r];
end;

procedure MixColumns(var S: TAESBuffer);
var
  c: Integer;
  a0, a1, a2, a3, t, u: Byte;
begin
  for c := 0 to 3 do
    begin
      a0 := S[c * 4];
      a1 := S[c * 4 + 1];
      a2 := S[c * 4 + 2];
      a3 := S[c * 4 + 3];
      t := a0 xor a1 xor a2 xor a3;
      u := a0;
      S[c * 4]     := a0 xor t xor XTime(a0 xor a1);
      S[c * 4 + 1] := a1 xor t xor XTime(a1 xor a2);
      S[c * 4 + 2] := a2 xor t xor XTime(a2 xor a3);
      S[c * 4 + 3] := a3 xor t xor XTime(a3 xor u);
    end;
end;

procedure InvMixColumns(var S: TAESBuffer);
var
  c: Integer;
  a0, a1, a2, a3: Byte;
begin
  for c := 0 to 3 do
    begin
      a0 := S[c * 4];
      a1 := S[c * 4 + 1];
      a2 := S[c * 4 + 2];
      a3 := S[c * 4 + 3];
      S[c * 4]     := GMul($0E, a0) xor GMul($0B, a1) xor GMul($0D, a2) xor GMul($09, a3);
      S[c * 4 + 1] := GMul($09, a0) xor GMul($0E, a1) xor GMul($0B, a2) xor GMul($0D, a3);
      S[c * 4 + 2] := GMul($0D, a0) xor GMul($09, a1) xor GMul($0E, a2) xor GMul($0B, a3);
      S[c * 4 + 3] := GMul($0B, a0) xor GMul($0D, a1) xor GMul($09, a2) xor GMul($0E, a3);
    end;
end;

procedure EncryptBlock(const InBuf: TAESBuffer; KeyPtr: Pointer; Rounds: Integer; var OutBuf: TAESBuffer);
var
  S: TAESBuffer;
  i: Integer;
begin
  for i := 0 to 15 do
      S[i] := InBuf[i];
  AddRoundKey(S, KeyPtr, 0);
  for i := 1 to Rounds - 1 do
    begin
      SubBytes(S);
      ShiftRows(S);
      MixColumns(S);
      AddRoundKey(S, KeyPtr, i);
    end;
  SubBytes(S);
  ShiftRows(S);
  AddRoundKey(S, KeyPtr, Rounds);
  for i := 0 to 15 do
      OutBuf[i] := S[i];
end;

procedure DecryptBlock(const InBuf: TAESBuffer; KeyPtr: Pointer; Rounds: Integer; var OutBuf: TAESBuffer);
var
  S: TAESBuffer;
  i: Integer;
begin
  for i := 0 to 15 do
      S[i] := InBuf[i];
  AddRoundKey(S, KeyPtr, Rounds);
  for i := Rounds - 1 downto 1 do
    begin
      InvShiftRows(S);
      InvSubBytes(S);
      AddRoundKey(S, KeyPtr, i);
      InvMixColumns(S);
    end;
  InvShiftRows(S);
  InvSubBytes(S);
  AddRoundKey(S, KeyPtr, 0);
  for i := 0 to 15 do
      OutBuf[i] := S[i];
end;

procedure EncryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey128; var OutBuf: TAESBuffer);
begin
  EncryptBlock(InBuf, @Key, 10, OutBuf);
end;

procedure EncryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey192; var OutBuf: TAESBuffer);
begin
  EncryptBlock(InBuf, @Key, 12, OutBuf);
end;

procedure EncryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey256; var OutBuf: TAESBuffer);
begin
  EncryptBlock(InBuf, @Key, 14, OutBuf);
end;

procedure DecryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey128; var OutBuf: TAESBuffer);
begin
  DecryptBlock(InBuf, @Key, 10, OutBuf);
end;

procedure DecryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey192; var OutBuf: TAESBuffer);
begin
  DecryptBlock(InBuf, @Key, 12, OutBuf);
end;

procedure DecryptAES(const InBuf: TAESBuffer; const Key: TAESExpandedKey256; var OutBuf: TAESBuffer);
begin
  DecryptBlock(InBuf, @Key, 14, OutBuf);
end;

procedure ExpandAESKeyForDecryption(var ExpandedKey: TAESExpandedKey128);
begin
  // Forward round keys are kept; DecryptBlock derives inverse rounds on the fly.
end;

procedure ExpandAESKeyForDecryption(const Key: TAESKey128; var ExpandedKey: TAESExpandedKey128);
begin
  ExpandAESKeyForEncryption(Key, ExpandedKey);
end;

procedure ExpandAESKeyForDecryption(var ExpandedKey: TAESExpandedKey192);
begin
end;

procedure ExpandAESKeyForDecryption(const Key: TAESKey192; var ExpandedKey: TAESExpandedKey192);
begin
  ExpandAESKeyForEncryption(Key, ExpandedKey);
end;

procedure ExpandAESKeyForDecryption(var ExpandedKey: TAESExpandedKey256);
begin
end;

procedure ExpandAESKeyForDecryption(const Key: TAESKey256; var ExpandedKey: TAESExpandedKey256);
begin
  ExpandAESKeyForEncryption(Key, ExpandedKey);
end;

procedure ZeroIV(out IV: TAESBuffer);
var
  i: Integer;
begin
  for i := 0 to 15 do
      IV[i] := 0;
end;

procedure ProcessStream(Source, Dest: TCore_Stream; Count: Cardinal; KeyPtr: Pointer;
  Rounds: Integer; Decrypt: Boolean; CBC: Boolean; const InitVector: TAESBuffer);
var
  Buf, Prev, Cipher: TAESBuffer;
  Remaining, ToRead, Got, i: Integer;
begin
  if Count = 0 then
      Count := Cardinal(Source.Size - Source.Position);
  Remaining := Integer(Count);
  if Decrypt and ((Remaining mod 16) <> 0) then
      raise EConvertError.Create('AES ciphertext length must be a multiple of 16 bytes');
  Prev := InitVector;
  while Remaining > 0 do
    begin
      if Decrypt then
          ToRead := 16
      else
          ToRead := Remaining;
      if ToRead > 16 then
          ToRead := 16;
      for i := 0 to 15 do
          Buf[i] := 0;
      Got := Source.Read(Buf[0], ToRead);
      if Got <= 0 then
          Break;
      if Decrypt then
        begin
          if Got <> 16 then
              raise EConvertError.Create('AES ciphertext truncated');
          Cipher := Buf;
          DecryptBlock(Cipher, KeyPtr, Rounds, Buf);
          if CBC then
            begin
              for i := 0 to 15 do
                  Buf[i] := Buf[i] xor Prev[i];
              Prev := Cipher;
            end;
          Dest.Write(Buf[0], 16);
        end
      else
        begin
          if CBC then
            begin
              for i := 0 to 15 do
                  Buf[i] := Buf[i] xor Prev[i];
            end;
          EncryptBlock(Buf, KeyPtr, Rounds, Cipher);
          if CBC then
              Prev := Cipher;
          Dest.Write(Cipher[0], 16);
        end;
      Dec(Remaining, Got);
    end;
end;

procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey128; dest: TCore_Stream);
var
  Exp: TAESExpandedKey128;
  IV: TAESBuffer;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @Exp, 10, False, False, IV);
end;

procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey128; dest: TCore_Stream);
var
  IV: TAESBuffer;
begin
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @ExpandedKey, 10, False, False, IV);
end;

procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey192; dest: TCore_Stream);
var
  Exp: TAESExpandedKey192;
  IV: TAESBuffer;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @Exp, 12, False, False, IV);
end;

procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey192; dest: TCore_Stream);
var
  IV: TAESBuffer;
begin
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @ExpandedKey, 12, False, False, IV);
end;

procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey256; dest: TCore_Stream);
var
  Exp: TAESExpandedKey256;
  IV: TAESBuffer;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @Exp, 14, False, False, IV);
end;

procedure EncryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey256; dest: TCore_Stream);
var
  IV: TAESBuffer;
begin
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @ExpandedKey, 14, False, False, IV);
end;

procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey128; const InitVector: TAESBuffer; dest: TCore_Stream);
var
  Exp: TAESExpandedKey128;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ProcessStream(Source, dest, Count, @Exp, 10, False, True, InitVector);
end;

procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey128; const InitVector: TAESBuffer; dest: TCore_Stream);
begin
  ProcessStream(Source, dest, Count, @ExpandedKey, 10, False, True, InitVector);
end;

procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey192; const InitVector: TAESBuffer; dest: TCore_Stream);
var
  Exp: TAESExpandedKey192;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ProcessStream(Source, dest, Count, @Exp, 12, False, True, InitVector);
end;

procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey192; const InitVector: TAESBuffer; dest: TCore_Stream);
begin
  ProcessStream(Source, dest, Count, @ExpandedKey, 12, False, True, InitVector);
end;

procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey256; const InitVector: TAESBuffer; dest: TCore_Stream);
var
  Exp: TAESExpandedKey256;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ProcessStream(Source, dest, Count, @Exp, 14, False, True, InitVector);
end;

procedure EncryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey256; const InitVector: TAESBuffer; dest: TCore_Stream);
begin
  ProcessStream(Source, dest, Count, @ExpandedKey, 14, False, True, InitVector);
end;

procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey128; dest: TCore_Stream);
var
  Exp: TAESExpandedKey128;
  IV: TAESBuffer;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @Exp, 10, True, False, IV);
end;

procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey128; dest: TCore_Stream);
var
  IV: TAESBuffer;
begin
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @ExpandedKey, 10, True, False, IV);
end;

procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey192; dest: TCore_Stream);
var
  Exp: TAESExpandedKey192;
  IV: TAESBuffer;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @Exp, 12, True, False, IV);
end;

procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey192; dest: TCore_Stream);
var
  IV: TAESBuffer;
begin
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @ExpandedKey, 12, True, False, IV);
end;

procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey256; dest: TCore_Stream);
var
  Exp: TAESExpandedKey256;
  IV: TAESBuffer;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @Exp, 14, True, False, IV);
end;

procedure DecryptAESStreamECB(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey256; dest: TCore_Stream);
var
  IV: TAESBuffer;
begin
  ZeroIV(IV);
  ProcessStream(Source, dest, Count, @ExpandedKey, 14, True, False, IV);
end;

procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey128; const InitVector: TAESBuffer; dest: TCore_Stream);
var
  Exp: TAESExpandedKey128;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ProcessStream(Source, dest, Count, @Exp, 10, True, True, InitVector);
end;

procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey128; const InitVector: TAESBuffer; dest: TCore_Stream);
begin
  ProcessStream(Source, dest, Count, @ExpandedKey, 10, True, True, InitVector);
end;

procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey192; const InitVector: TAESBuffer; dest: TCore_Stream);
var
  Exp: TAESExpandedKey192;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ProcessStream(Source, dest, Count, @Exp, 12, True, True, InitVector);
end;

procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey192; const InitVector: TAESBuffer; dest: TCore_Stream);
begin
  ProcessStream(Source, dest, Count, @ExpandedKey, 12, True, True, InitVector);
end;

procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const Key: TAESKey256; const InitVector: TAESBuffer; dest: TCore_Stream);
var
  Exp: TAESExpandedKey256;
begin
  ExpandAESKeyForEncryption(Key, Exp);
  ProcessStream(Source, dest, Count, @Exp, 14, True, True, InitVector);
end;

procedure DecryptAESStreamCBC(Source: TCore_Stream; Count: Cardinal; const ExpandedKey: TAESExpandedKey256; const InitVector: TAESBuffer; dest: TCore_Stream);
begin
  ProcessStream(Source, dest, Count, @ExpandedKey, 14, True, True, InitVector);
end;

initialization
  InitTables;
end.
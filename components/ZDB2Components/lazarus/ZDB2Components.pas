{ This file was automatically created by Lazarus. Do not edit!
  This source is only used to compile and install the package.
 }

unit ZDB2Components;

{$warn 5023 off : no warning about unused units}
{$I ..\..\..\dep\Z.Define.inc}
interface

uses
  Z.ZDB2.Components.Reg, LazarusPackageIntf;

implementation

procedure Register;
begin
  RegisterUnit('Z.ZDB2.Components.Reg', @Z.ZDB2.Components.Reg.Register);
end;

initialization
  RegisterPackage('ZDB2Components', @Register);
end.

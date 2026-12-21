unit Z.ZDB2.Components.Reg;
{ Design-time side of the ZDB2 component set.

  There is exactly one thing to do here: put TZDB2DataSet on a palette page. The
  component itself lives in Z.ZDB2.DataSet.Dataset and knows nothing about the
  IDE, which is why this unit is the only one that is design-time only.

  The 24x24 icon has to reach the palette in two different resource formats:
  Lazarus reads a .lrs that the compiler links in, Delphi reads a .dcr that the
  package links in. Both are generated from icons\TZDB2DATASET.bmp by
  build-icons.ps1, and both use the class name as the resource name - that is how
  each IDE finds the picture for the class. }

{$IFDEF FPC}
  {$DEFINE FPC_DELPHI_MODE}
{$ENDIF}

{$I ..\..\..\dep\Z.Define.inc}

interface

{$IFDEF FPC}
procedure Register;
{$ELSE}
procedure Register;
{$ENDIF}

implementation

uses
  { Delphi 13 resolves an unqualified Classes only through the IDE's default unit
    scope names, which a command line build does not have, so it is spelled out in
    full there. FPC's unit is called plain Classes and has no System.Classes. }
  {$IFDEF FPC}
  Classes, LResources, PropEdits, ComponentEditors,
  {$ELSE}
  System.Classes, DesignIntf, DesignEditors,
  {$ENDIF}
  Z.ZDB2.DataSet.Types, Z.ZDB2.DataSet.Table, Z.ZDB2.DataSet.Dataset;

const
  { One page for everything this set will ever contain, so a growing set does not
    scatter itself over the palette. }
  ZDB2_Palette_Page = 'ZDB2';

{$IFNDEF FPC}
{$R zdb2components.dcr}
{$ENDIF}

procedure Register;
begin
  RegisterComponents(ZDB2_Palette_Page, [TZDB2DataSet]);
end;

{$IFDEF FPC}
initialization
  { A .lrs is executable code (LazarusResources.Add), not a resource blob, so it
    can only be pulled in from the initialization section. The .dcr that Delphi
    reads is a real resource and is linked by the $R above. }
  {$I zdb2components.lrs}
{$ENDIF}

end.

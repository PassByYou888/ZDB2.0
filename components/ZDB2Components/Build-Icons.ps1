# Build-Icons.ps1
# One bitmap, two resource formats.
#
#   Lazarus reads a .lrs that the unit links in with {$I}.
#   Delphi  reads a .dcr that the package links in with {$R}.
#
# Both find the icon by class name, so the resource inside each file has to be
# called TZDB2DATASET - that is why the bitmap is named that way and why the
# resource name is passed explicitly instead of being derived from the file.
#
# Run from anywhere: the paths are anchored to this script's folder.

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$Bmp = Join-Path $Root 'icons\TZDB2DATASET.bmp'
$LazRes = 'C:\lazarus\tools\lazres.exe'
$Brcc32 = 'C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\brcc32.exe'

if (-not (Test-Path -LiteralPath $Bmp)) { throw "missing icon: $Bmp" }

# --- Lazarus .lrs ---------------------------------------------------------
# lazres names the resource after the file it is given, uppercased, so feeding it
# the bitmap from a temp dir with the right name keeps the resource name exact.
if (Test-Path -LiteralPath $LazRes) {
    $tmp = Join-Path $env:TEMP ('zdb2icons_' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    Copy-Item -LiteralPath $Bmp -Destination (Join-Path $tmp 'TZDB2DATASET.bmp') -Force
    $lrs = Join-Path $Root 'src\zdb2components.lrs'
    & $LazRes $lrs (Join-Path $tmp 'TZDB2DATASET.bmp') | Out-Null
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host ("[icons] lazarus  -> {0} ({1:N0} bytes)" -f $lrs, (Get-Item -LiteralPath $lrs).Length)
} else {
    Write-Host "[icons] lazarus  -> skipped, no lazres at $LazRes"
}

# --- Delphi .dcr ----------------------------------------------------------
# brcc32 writes a .res; a .dcr is the same container, and the IDE looks for the
# class name inside it. The name is set in the .rc, not taken from the file.
if (Test-Path -LiteralPath $Brcc32) {
    $rc = Join-Path $env:TEMP ('zdb2icons_' + [Guid]::NewGuid().ToString('N') + '.rc')
    Set-Content -LiteralPath $rc -Encoding ASCII -Value ('TZDB2DATASET BITMAP "' + $Bmp + '"')
    $res = Join-Path $Root 'src\zdb2components.res'
    Push-Location (Split-Path -Parent $rc)
    try {
        & $Brcc32 $rc ('-fo' + $res) | Out-Null
    } finally { Pop-Location }
    $dcr = Join-Path $Root 'src\zdb2components.dcr'
    Copy-Item -LiteralPath $res -Destination $dcr -Force
    Remove-Item -LiteralPath $res, $rc -Force -ErrorAction SilentlyContinue
    Write-Host ("[icons] delphi   -> {0} ({1:N0} bytes)" -f $dcr, (Get-Item -LiteralPath $dcr).Length)
} else {
    Write-Host "[icons] delphi   -> skipped, no brcc32 at $Brcc32"
}

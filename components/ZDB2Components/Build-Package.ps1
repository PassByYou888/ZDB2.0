# Build-Package.ps1
# One command that turns the sources into an installable component set for both
# IDEs: refresh the icon resources, refresh the unit link farm, build the
# Lazarus package, build the Delphi package.
#
# Why a link farm instead of a plain unit path
# --------------------------------------------
# The Z core units live in the *root* of X:, which is a mapped network share.
# FPC 3.2.2 refuses the root of such a share as a unit search path (it reports
# `Path "X:\" not found`), and it cannot be worked around on the command line -
# X:\, X:/, X:\., the UNC spelling and a response file were all tried. Delphi has
# no such limitation, and uses the real paths.
#
# So the Lazarus side gets a farm of *hard links* in zsources\: same content, so
# there is no stale mirror to keep in sync, and it sits in a normal directory that
# FPC will search. The farm is a build artifact; delete it and rerun.

[CmdletBinding()]
param(
    [switch]$SkipLazarus,
    [switch]$SkipDelphi
)

$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$LazBuild = 'C:\lazarus\lazbuild.exe'
$Bds = 'C:\Program Files (x86)\Embarcadero\Studio\37.0'

# X:\ObjectData\ZDB2Components -> X:\ObjectData -> X:\
$ObjectDataDir = Split-Path -Parent $Root
$ZRootDir = Split-Path -Parent $ObjectDataDir

$Failures = @()

function Step([string]$Name, [scriptblock]$Body) {
    Write-Host ""
    Write-Host "=== $Name ==="
    try { & $Body } catch {
        Write-Host ("[FAIL] {0}: {1}" -f $Name, $_.Exception.Message) -ForegroundColor Red
        $script:Failures += $Name
    }
}

Step 'icons' {
    & pwsh -NoProfile -File (Join-Path $Root 'Build-Icons.ps1')
}

Step 'unit farm' {
    # Hard links, not copies: the farm must never be a stale mirror of a source
    # that was edited after the last build. The step is idempotent - an existing
    # link already points at the live file, so it is left alone.
    #
    # This used to call X:\ObjectData\data_test\bin\Sync_ZRoot.ps1, which no
    # longer exists, and the whole build failed with a lazbuild "can't find unit"
    # error that never mentioned the real cause. The farm is small enough to
    # build here.
    $farm = Join-Path $Root 'zsources'
    $farmOd = Join-Path $farm 'objectdata'
    New-Item -ItemType Directory -Force -Path $farm, $farmOd | Out-Null
    $exts = @('.pas', '.inc', '.obj', '.asm', '.res', '.rc')
    $made = 0
    $failed = 0
    $sources = @(
        @{ Dir = $ZRootDir; Dest = $farm },
        @{ Dir = $ObjectDataDir; Dest = $farmOd }
    )
    foreach ($s in $sources) {
        foreach ($f in (Get-ChildItem -LiteralPath $s.Dir -File | Where-Object { $exts -contains $_.Extension })) {
            $dst = Join-Path $s.Dest $f.Name
            if (Test-Path -LiteralPath $dst) { continue }
            try {
                New-Item -ItemType HardLink -Path $dst -Target $f.FullName -ErrorAction Stop | Out-Null
                $made++
            } catch {
                $failed++
            }
        }
    }
    Write-Host ("  linked {0} file(s), {1} failed, farm now {2} + {3}" -f $made, $failed,
        (Get-ChildItem -LiteralPath $farm -File | Measure-Object).Count,
        (Get-ChildItem -LiteralPath $farmOd -File | Measure-Object).Count)
    if ($failed -gt 0) { throw "unit farm: $failed link(s) failed" }
}

if (-not $SkipLazarus) {
    Step 'lazarus package' {
        $lpk = Join-Path $Root 'lazarus\ZDB2Components.lpk'
        $out = & $LazBuild '--build-all' $lpk 2>&1
        $out | Select-String -Pattern 'Fatal|Error:|Linking|编译' | ForEach-Object { Write-Host ('  ' + $_.Line.Trim()) }
        if ($LASTEXITCODE -ne 0) { throw "lazbuild exit $LASTEXITCODE" }
        # Deliberately not calling --add-package: that edits the IDE's own package
        # list, which is the user's state to change (one click in the IDE does it).
        # Building here is what makes the first Install instant.
    }
}

if (-not $SkipDelphi) {
    Step 'delphi package' {
        # msbuild, not dcc32: only the project file carries the unit scope names
        # (Delphi 13 resolves an unqualified Classes through them) and the IDE's
        # own bpl/dcp output folders. rsvars.bat supplies $(BDS) and friends.
        $rsvars = Join-Path $Bds 'bin\rsvars.bat'
        $dproj = Join-Path $Root 'delphi\ZDB2Components.dproj'
        $log = Join-Path $env:TEMP 'zdb2components-msbuild.log'
        $line = 'call "{0}" >nul && msbuild "{1}" /t:Build /p:Config=Release /p:Platform=Win32 /v:minimal /nologo > "{2}" 2>&1' -f $rsvars, $dproj, $log
        $p = Start-Process -FilePath 'cmd.exe' -ArgumentList '/c', $line -NoNewWindow -Wait -PassThru
        if (Test-Path -LiteralPath $log) {
            Get-Content -LiteralPath $log | Where-Object { $_ -match 'error|F2613' } | Select-Object -First 6 | ForEach-Object { Write-Host ('  ' + $_.Trim()) }
        }
        if ($p.ExitCode -ne 0) { throw "msbuild exit $($p.ExitCode)" }

        # msbuild's package target compiles but does not link here (no "Linking"
        # line, no .bpl), so the bpl is linked by dcc32 with the same paths the
        # dproj declares. That bpl is what the IDE loads on Install; it is copied
        # into the IDE's own Bpl folder so the search path already resolves it.
        $dcc = Join-Path $Bds 'bin\dcc32.exe'
        $rtl = Join-Path $Bds 'lib\win32\release'
        $dir = Join-Path $Root 'delphi'
        $ns = 'System;System.Win;Data;Data.Win;Datasnap;Datasnap.Win;Web;Web.Win;Soap;Xml;Xml.Win;Bde;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;Winapi'
        Push-Location $dir
        try {
            & $dcc '-B' '-Q' '-DESIGNONLY' "-NS$ns" "-U$dir\lib;X:\.;X:\ObjectData;$rtl" "-E$dir" "-LE$dir" "-N0$dir\lib" 'ZDB2Components.dpk' 2>&1 |
                Where-Object { $_ -match 'Error|Fatal' } | Select-Object -First 6 | ForEach-Object { Write-Host ('  ' + $_) }
            if ($LASTEXITCODE -ne 0) { throw "dcc32 exit $LASTEXITCODE" }
        } finally { Pop-Location }

        $bpl = Join-Path $dir 'ZDB2Components.bpl'
        if (-not (Test-Path -LiteralPath $bpl)) { throw 'no bpl produced' }
        $public = Join-Path $env:PUBLIC 'Documents\Embarcadero\Studio\37.0\Bpl'
        if (Test-Path -LiteralPath $public) {
            Copy-Item -LiteralPath $bpl -Destination $public -Force
            Write-Host ("  bpl -> {0} ({1:N0} bytes)" -f $public, (Get-Item -LiteralPath $bpl).Length)
        }
    }
}

Write-Host ""
if ($Failures.Count -gt 0) {
    Write-Host ("PACKAGE_BUILD=FAIL ({0})" -f ($Failures -join ', ')) -ForegroundColor Red
    exit 1
}
Write-Host 'PACKAGE_BUILD=PASS'

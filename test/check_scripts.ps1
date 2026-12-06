#requires -Version 5.1
<#
    Compile-check every GDScript in the project, then smoke-run the main scene headless.

        powershell -ExecutionPolicy Bypass -File test/check_scripts.ps1

    Gate 1 (compile): drive Godot's resource pipeline (--import) and fail on
    Parse Error / SCRIPT ERROR / Failed to load script / Cyclic.

    Gate 2 (smoke): run the main scene headless for a few seconds. The title
    screen skips its animation when headless and goes straight to the next
    scene, so this proves the startup chain (autoloads -> title screen ->
    change_scene -> start menu) does not crash.

    What it does NOT do: prove the game plays. Open it to confirm visuals.

    Engine lookup is shared with test/find_godot.ps1:
        -Godot <path>  >  $env:GODOT  >  <repo>/tools/godot  >  <repo>/..  >  PATH.

    This file is ASCII-only on purpose (PowerShell 5.1 reads BOM-less scripts as ANSI).
#>
param(
    [string]$Godot = '',
    ## --quit-after takes FRAMES, not seconds (60 frames ~= 1s at 60fps).
    ## 240 frames: title screen's own intro runs ~55 frames, then change_scene starts a
    ## THREADED load of the start menu; quitting at 60 aborted that load mid-parse and
    ## produced a bogus Parse Error: Failed (scene itself is fine).
    [int]$SmokeFrames = 240
)

$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'find_godot.ps1')
if (-not $Godot) { $Godot = Resolve-GodotExe -RepoRoot $project }

if (-not $Godot -or -not (Test-Path -LiteralPath $Godot)) {
    if ($Godot) { Write-Host ('[check] Godot executable not found: {0}' -f $Godot) -ForegroundColor Red }
    Write-GodotNotFoundHint -Tag 'check'
    Write-Host '[check] result=FAIL' -ForegroundColor Red
    exit 1
}

Write-Host ('[check] engine : {0}' -f $Godot)
Write-Host ('[check] project: {0}' -f $project)

$RealPattern = 'Parse Error|SCRIPT ERROR|Failed to load script|Cyclic|cyclic'
$Known = @(
    'Failed to read the root certificate store',
    'ObjectDB instances leaked at exit',
    'were leaked at exit',
    'leaked \d+ bytes',
    'resources still in use at exit',
    'RID allocations of type'
)

function Get-Problems {
    param([string]$OutFile, [string]$ErrFile, [string]$Pattern, [string[]]$KnownPatterns)
    $raw = @()
    if (Test-Path -LiteralPath $OutFile) { $raw += @(Get-Content -LiteralPath $OutFile -Encoding UTF8) }
    if (Test-Path -LiteralPath $ErrFile) { $raw += @(Get-Content -LiteralPath $ErrFile -Encoding UTF8) }
    $bad = @()
    foreach ($l in $raw) {
        if ($l -notmatch $Pattern) { continue }
        $isKnown = $false
        foreach ($k in $KnownPatterns) { if ($l -match $k) { $isKnown = $true; break } }
        if (-not $isKnown) { $bad += $l }
    }
    return ,$bad
}

## ---- Gate 1: compile every script -------------------------------------------
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) 'pvz_refactor_check_scripts'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null
$outF = Join-Path $tmp 'out.txt'
$errF = Join-Path $tmp 'err.txt'
Remove-Item -LiteralPath $outF, $errF -Force -ErrorAction SilentlyContinue

Write-Host '[check] gate 1: compiling every script via Godot resource pipeline...'
$line = '"' + $Godot + '" --headless --path "' + $project + '" --import > "' + $outF + '" 2> "' + $errF + '"'
cmd.exe /c $line | Out-Null

$compileProblems = Get-Problems -OutFile $outF -ErrFile $errF -Pattern $RealPattern -KnownPatterns $Known
Write-Host ('[check] compile problems : {0}' -f $compileProblems.Count)
if ($compileProblems.Count -gt 0) {
    Write-Host '---- COMPILE PROBLEMS ----' -ForegroundColor Red
    $compileProblems | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    Write-Host '[check] result=FAIL' -ForegroundColor Red
    exit 1
}

## ---- Gate 2: headless smoke run --------------------------------------------
$smoke = Join-Path ([System.IO.Path]::GetTempPath()) 'pvz_refactor_smoke'
New-Item -ItemType Directory -Force -Path $smoke | Out-Null
$sOut = Join-Path $smoke 'out.txt'
$sErr = Join-Path $smoke 'err.txt'
Remove-Item -LiteralPath $sOut, $sErr -Force -ErrorAction SilentlyContinue

Write-Host ('[check] gate 2: smoke-running main scene headless for {0} frames...' -f $SmokeFrames)
$line2 = '"' + $Godot + '" --headless --path "' + $project + '" --quit-after ' + $SmokeFrames + ' > "' + $sOut + '" 2> "' + $sErr + '"'
cmd.exe /c $line2 | Out-Null

$smokeProblems = Get-Problems -OutFile $sOut -ErrFile $sErr -Pattern $RealPattern -KnownPatterns $Known
Write-Host ('[check] smoke problems   : {0}' -f $smokeProblems.Count)
if ($smokeProblems.Count -gt 0) {
    Write-Host '---- SMOKE PROBLEMS ----' -ForegroundColor Red
    $smokeProblems | Select-Object -First 20 | ForEach-Object { Write-Host $_ -ForegroundColor Red }
    Write-Host '[check] result=FAIL' -ForegroundColor Red
    exit 1
}

Write-Host '[check] result=PASS  (compile + headless startup; does NOT prove the visuals)' -ForegroundColor Green
exit 0



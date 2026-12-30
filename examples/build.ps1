# Tess.Win32 examples executable build script (tessc 0.6.7+)
#
# Usage (Windows PowerShell 5.1 / PowerShell 7+; other platforms may use pwsh):
#   powershell -File examples/build.ps1 [-OutputDir dist]
#
# Run from anywhere; the script switches to the examples directory so that
# tessc picks up the project-local tess.toml manifest.
# Validates that the plugin .tlb referenced by tess.toml exists, then compiles
# src/main.tess in static plugin mode into <OutputDir>/<package.name>[.exe].
# On Windows the produced PE32+ image has its subsystem rewritten from console
# (3) to Windows GUI (2), so double-clicking the executable opens only the
# window without a console window.
# Prints the command text of each step before executing it.
# Any failure aborts the build.

param(
    [string]$OutputDir = "dist"
)

function Show-Step([string]$Command) {
    Write-Host "> $Command"
}

$ErrorActionPreference = "Stop"
$ExamplesRoot = $PSScriptRoot
if (-not [System.IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir = Join-Path $ExamplesRoot $OutputDir
}

Show-Step "Get-Command tessc -ErrorAction SilentlyContinue"
if ($null -eq (Get-Command tessc -ErrorAction SilentlyContinue)) {
    throw "tessc not found in PATH"
}

$Manifest = Join-Path $ExamplesRoot "tess.toml"
Show-Step "Test-Path `"$Manifest`""
if (-not (Test-Path $Manifest)) {
    throw "manifest not found: $Manifest"
}
Show-Step "Get-Content -Raw -Encoding UTF8 `"$Manifest`""
$ManifestText = Get-Content -Raw -Encoding UTF8 $Manifest
if ($ManifestText -notmatch '(?m)^\s*name\s*=\s*"([^"]+)"\s*$') {
    throw "package name not found in [package] section of $Manifest"
}
$PackageName = $Matches[1]
if ($ManifestText -notmatch '(?m)^\s*tlb\s*=\s*"([^"]+)"\s*$') {
    throw "plugin tlb not found in [plugins.*] section of $Manifest"
}
$TlbName = $Matches[1]
$Tlb = Join-Path $ExamplesRoot $TlbName
Show-Step "Test-Path `"$Tlb`""
if (-not (Test-Path $Tlb)) {
    throw "plugin tlb not found: $Tlb (run 'build.ps1 -OutputDir examples/libs' from the repo root first)"
}

$Source = Join-Path $ExamplesRoot "src/main.tess"
Show-Step "Test-Path `"$Source`""
if (-not (Test-Path $Source)) {
    throw "example source not found: $Source"
}

$ExeName = if ($env:OS -eq "Windows_NT") { "$PackageName.exe" } else { $PackageName }
$Exe = Join-Path $OutputDir $ExeName
Show-Step "New-Item -ItemType Directory -Path `"$OutputDir`" -Force"
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
if (Test-Path $Exe) {
    Show-Step "Remove-Item -Force `"$Exe`""
    Remove-Item -Force $Exe
}

Show-Step "Push-Location `"$ExamplesRoot`""
Push-Location $ExamplesRoot
try {
    Show-Step "tessc build --plugin-mode=static -o `"$Exe`" `"src/main.tess`""
    & tessc build --plugin-mode=static -o $Exe "src/main.tess"
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $Exe)) {
        throw "tessc build failed"
    }
} finally {
    Show-Step "Pop-Location"
    Pop-Location
}

if ($env:OS -eq "Windows_NT") {
    Show-Step "Set PE subsystem to Windows GUI (no console window)"
    $Bytes = [System.IO.File]::ReadAllBytes($Exe)
    if ($Bytes.Length -lt 0x40 -or $Bytes[0] -ne 0x4D -or $Bytes[1] -ne 0x5A) {
        throw "not a PE executable: $Exe"
    }
    $PeOffset = [System.BitConverter]::ToInt32($Bytes, 0x3C)
    if ($PeOffset -lt 0 -or $PeOffset + 24 + 68 + 2 -gt $Bytes.Length) {
        throw "truncated PE header: $Exe"
    }
    if ($Bytes[$PeOffset] -ne 0x50 -or $Bytes[$PeOffset + 1] -ne 0x45 -or $Bytes[$PeOffset + 2] -ne 0x00 -or $Bytes[$PeOffset + 3] -ne 0x00) {
        throw "missing PE signature: $Exe"
    }
    $OptOffset = $PeOffset + 24
    $Magic = [System.BitConverter]::ToUInt16($Bytes, $OptOffset)
    if ($Magic -ne 0x20B) {
        throw ("unsupported PE optional header magic 0x{0:X} in {1}" -f $Magic, $Exe)
    }
    $SubsystemOffset = $OptOffset + 68
    $OldSubsystem = [System.BitConverter]::ToUInt16($Bytes, $SubsystemOffset)
    $Bytes[$SubsystemOffset] = 0x02
    $Bytes[$SubsystemOffset + 1] = 0x00
    [System.IO.File]::WriteAllBytes($Exe, $Bytes)
    Write-Host ("  subsystem: {0} -> 2 (Windows GUI)" -f $OldSubsystem)
}

Write-Host "Tess.Win32 examples executable built"
Write-Host "  package  : $PackageName"
Write-Host "  tlb      : $Tlb"
Write-Host "  exe      : $Exe"
Write-Host "  size     : $((Get-Item $Exe).Length) bytes"

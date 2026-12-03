<#
  Space Invaders Infinity Gene - native PC recomp (ReXGlue v0.8.0)

  Builds siig.exe from YOUR copy of the XBLA package.
  Easiest way: double-click "SPCINGENE Builder.bat" - it installs the tools and runs this for you.

  Needs (all free):
    - Visual Studio 2022 (or Build Tools) with "Desktop development with C++" + Windows SDK
    - LLVM/Clang 20 or newer   (winget install LLVM.LLVM)
    - CMake 3.25+ and Ninja    (winget install Kitware.CMake Ninja-build.Ninja)
    - Git, Python 3.8+         (winget install Git.Git Python.Python.3.12)

  Usage (from a normal PowerShell window in this folder):
    powershell -ExecutionPolicy Bypass -File .\build-windows.ps1 -Package "C:\path\to\game.7z"

  -Package can be the XBLA .7z itself, or the extensionless file inside
  58410A4D\000D0000\ if you've already extracted it.
  First run takes a while (it builds the ReXGlue SDK). Re-runs are quick.
#>
param(
  [Parameter(Mandatory = $true)][string]$Package,
  [string[]]$Dlc = @(),          # DLC .7z files, package files or folders (optional)
  [string]$SdkTag = "v0.8.0"
)
$ErrorActionPreference = "Stop"
$Root   = $PSScriptRoot
$Deps   = Join-Path $Root "deps"
$Sdk    = Join-Path $Deps "rexglue-sdk"
$Tools  = Join-Path $Deps "360tools"
$Game   = Join-Path $Root "extracted"
$Proj   = Join-Path $Root "siig"
$SdkInstall = Join-Path $Sdk "out\install\win-amd64"
$SdkPatches = Join-Path $Root "patches\sdk"
$SdkStamp   = Join-Path $SdkInstall "spcingene-patches.txt"
$DlcDir     = Join-Path $Root "dlc"

function Step($m) { Write-Host "`n=== $m ===" }
function Need($exe, $hint) {
  if (-not (Get-Command $exe -ErrorAction SilentlyContinue)) { throw "$exe not found on PATH. $hint" }
}
function Run { param([string]$exe) & $exe @args; if ($LASTEXITCODE -ne 0) { throw "'$exe $args' failed ($LASTEXITCODE)" } }

# Git symlinks check out on Windows as tiny text files holding the target path.
# Replace each one with a copy of the real file. Paths are built absolute on purpose:
# .NET's GetFullPath resolves relative paths against the process folder, not PowerShell's location.
function Repair-Symlinks([string]$repo) {
  $links = git -C $repo ls-files -s | Where-Object { $_ -match '^120000 ' }
  $fixed = 0
  foreach ($entry in $links) {
    $rel  = ($entry -split "`t", 2)[1]
    $file = Join-Path $repo ($rel -replace '/', '\')
    $stub = (Get-Content -LiteralPath $file -Raw).Trim()
    if ($stub -notmatch '^[\w./\\-]+$' -or $stub.Length -gt 260) { continue }   # already real content
    $src = [IO.Path]::GetFullPath((Join-Path (Split-Path $file -Parent) ($stub -replace '/', '\')))
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { throw "Symlink $rel points to missing $src" }
    Copy-Item -LiteralPath $src -Destination $file -Force
    $fixed++
  }
  Write-Host "Materialised $fixed symlinked file(s) in $repo"
}

# Pick up tools installed since this window/app was opened (winget updates the registry, not running processes).
$env:PATH = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")

if (-not (Test-Path $Package)) { throw "Package not found: $Package" }
New-Item -ItemType Directory -Force $Deps | Out-Null

Step "Checking tools"
Need git "Install Git."

# 'python' can be the Microsoft Store stub, which does nothing. Fall back to the py launcher.
$Py = $null
$ErrorActionPreference = "Continue"
foreach ($cand in @(@("python"), @("py", "-3"))) {
  if (Get-Command $cand[0] -ErrorAction SilentlyContinue) {
    $pyArgs = @(); if ($cand.Count -gt 1) { $pyArgs = $cand[1..($cand.Count - 1)] }
    $v = & $cand[0] @pyArgs --version 2>&1 | Out-String
    if ($LASTEXITCODE -eq 0 -and $v -match "Python 3") { $Py = $cand; break }
  }
}
$ErrorActionPreference = "Stop"
if (-not $Py) { throw "Python 3 not found. Install it (winget install Python.Python.3.12)." }
$PyExe = $Py[0]; $PyPre = @(); if ($Py.Count -gt 1) { $PyPre = $Py[1..($Py.Count - 1)] }
function RunPy { Run $PyExe @PyPre @args }

# VS developer environment (Windows SDK, linker, D3D12 headers). Also provides CMake/Ninja if installed with VS.
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw "Visual Studio 2022 / Build Tools not found." }
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw "VS 2022 C++ tools not installed (Desktop development with C++)." }
& (Join-Path $vs "Common7\Tools\Launch-VsDevShell.ps1") -Arch amd64 -HostArch amd64 -SkipAutomaticLocation | Out-Null

Need cmake "Install CMake 3.25+."
Need ninja "Install Ninja."

# LLVM must come before VS's bundled clang
$llvm = "C:\Program Files\LLVM\bin"
if (Test-Path $llvm) { $env:PATH = "$llvm;$env:PATH" }
Need clang "Install LLVM 20+ (winget install LLVM.LLVM)."
$cv = (& clang --version | Select-Object -First 1)
if ($cv -match 'version (\d+)') { if ([int]$Matches[1] -lt 20) { throw "Clang 20+ needed, found: $cv" } }
Write-Host $cv

# Parallel compile jobs: the generated C++ files are huge, so allow ~2.5 GB of RAM per job
# (stops 8-16 GB machines running out of memory). cmake --build reads this variable.
if (-not $env:CMAKE_BUILD_PARALLEL_LEVEL) {
  # Total RAM minus 4 GB for Windows and the rest (Windows' "free" figure leaves out the file cache).
  $totalGb = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB
  $jobs = [Math]::Max(1, [Math]::Min([Environment]::ProcessorCount, [int][Math]::Floor(($totalGb - 4) / 2.5)))
  $env:CMAKE_BUILD_PARALLEL_LEVEL = "$jobs"
}
Write-Host "Using $($env:CMAKE_BUILD_PARALLEL_LEVEL) parallel compile jobs (set CMAKE_BUILD_PARALLEL_LEVEL to change)."

# ---------------------------------------------------------------- SDK
if (-not (Test-Path (Join-Path $Sdk ".git"))) {
  Step "Fetching ReXGlue SDK $SdkTag"
  # LF line endings so our patches apply (Git for Windows defaults to CRLF).
  Run git -c core.autocrlf=false clone --branch $SdkTag --depth 1 --no-recurse-submodules https://github.com/rexglue/rexglue-sdk.git $Sdk
  Run git -C $Sdk config core.autocrlf false
}
Push-Location $Sdk
foreach ($m in "fmt","spdlog","snappy","utfcpp","xxHash","simde","tomlplusplus","cli11","o1heap","inja","libmspack","sdl3","tracy","imgui","FFmpeg") {
  if (-not (Test-Path "thirdparty/$m/.git")) { Run git submodule update --init --depth 1 "thirdparty/$m" }
}
Pop-Location
Repair-Symlinks (Join-Path $Sdk "thirdparty\libmspack")

# Our SDK fixes (music player, DLC install, saving, Alt+Enter, CAS/FSR filters, Linux thread race). Applied once; the stamp
# records which versions the installed SDK was built with, so changes trigger a rebuild.
$patchFiles = @(Get-ChildItem $SdkPatches -Filter *.patch | Sort-Object Name)
$wantStamp = ($patchFiles | ForEach-Object { (Get-FileHash $_.FullName -Algorithm SHA256).Hash.Substring(0, 16) + " " + $_.Name }) -join "`n"
# Patches build on each other (several touch the same files), so whenever the set changes:
# reset the SDK sources to pristine LF copies, then apply every patch in order.
$AppliedStamp = Join-Path $Sdk "spcingene-applied.txt"
$haveApplied = if (Test-Path $AppliedStamp) { (Get-Content $AppliedStamp -Raw).Trim() } else { "" }
if ($haveApplied -ne $wantStamp.Trim()) {
  Step "Patching ReXGlue SDK ($($patchFiles.Count) patches)"
  Run git -C $Sdk -c core.autocrlf=false checkout -- .
  Run git -C $Sdk clean -fdq -- src include cmake   # files earlier patches added
  foreach ($p in $patchFiles) {
    Write-Host "  $($p.Name)"
    Run git -C $Sdk apply --whitespace=nowarn $p.FullName
  }
  Set-Content -Path $AppliedStamp -Value $wantStamp -Encoding ASCII
}
$haveStamp = if (Test-Path $SdkStamp) { (Get-Content $SdkStamp -Raw).Trim() } else { "" }
if (-not (Test-Path (Join-Path $SdkInstall "bin\rexglue.exe")) -or $haveStamp -ne $wantStamp.Trim()) {
  Step "Building ReXGlue SDK (first time takes a while; updates are quicker)"
  Push-Location $Sdk
  Run cmake --preset win-amd64
  Run cmake --build out/build/win-amd64 --config Release
  Run cmake --install out/build/win-amd64 --config Release
  Pop-Location
  Set-Content -Path $SdkStamp -Value $wantStamp -Encoding ASCII
}
$Rex = Join-Path $SdkInstall "bin\rexglue.exe"

# ---------------------------------------------------------------- Game files
if (-not (Test-Path (Join-Path $Game "default.xex"))) {
  Step "Extracting game files"
  if (-not (Test-Path $Tools)) { Run git clone --depth 1 https://github.com/sp00nznet/360tools.git $Tools }
  RunPy -m pip install --quiet --disable-pip-version-check -r (Join-Path $Tools "requirements.txt") py7zr

  $stfs = $Package
  if ($Package -match '\.7z$') {
    $unpack = Join-Path $Deps "package"
    if (Test-Path $unpack) { Remove-Item $unpack -Recurse -Force }
    RunPy -c "import py7zr,sys; py7zr.SevenZipFile(sys.argv[1]).extractall(sys.argv[2])" $Package $unpack
    $hit = Get-ChildItem $unpack -Recurse -File | Where-Object { $_.Directory.Name -eq "000D0000" } | Select-Object -First 1
    if (-not $hit) { throw "No XBLA package (...\000D0000\...) found inside $Package" }
    $stfs = $hit.FullName
  }
  RunPy (Join-Path $Tools "tools\extract_stfs.py") $stfs $Game
  if (-not (Test-Path (Join-Path $Game "default.xex"))) { throw "Extraction didn't produce default.xex - is this the right game package?" }
}

# ---------------------------------------------------------------- DLC
# -Dlc may arrive as one "a|b|c" string (powershell -File can't pass arrays).
$Dlc = @($Dlc | ForEach-Object { $_ -split '\|' } | ForEach-Object { $_.Trim().Trim('"') } | Where-Object { $_ })
if ($Dlc.Count -gt 0) {
  Step "Adding DLC"
  New-Item -ItemType Directory -Force $DlcDir | Out-Null
  RunPy -m pip install --quiet --disable-pip-version-check py7zr
  foreach ($item in $Dlc) {
    if (-not (Test-Path $item)) { Write-Host "  skipping missing $item"; continue }
    $src = $item
    if ($item -match '\.7z$') {
      $src = Join-Path $Deps ("dlc-unpack\" + [IO.Path]::GetFileNameWithoutExtension($item))
      if (Test-Path $src) { Remove-Item $src -Recurse -Force }
      RunPy -c "import py7zr,sys; py7zr.SevenZipFile(sys.argv[1]).extractall(sys.argv[2])" $item $src
    }
    # Packages are the extensionless files under ...\00000002\ (or a bare package file).
    $pkgs = if (Test-Path $src -PathType Leaf) { @(Get-Item $src) } else {
      @(Get-ChildItem $src -Recurse -File | Where-Object { $_.Directory.Name -eq "00000002" })
    }
    foreach ($pkg in $pkgs) {
      Copy-Item $pkg.FullName (Join-Path $DlcDir $pkg.Name) -Force
      Write-Host "  added $($pkg.Name)  (from $([IO.Path]::GetFileName($item)))"
    }
  }
  Write-Host "DLC is installed into the game automatically the next time it starts."
}

# ---------------------------------------------------------------- Recompile + build
Step "Recompiling PowerPC to C++"
Push-Location $Proj
Run $Rex codegen

Step "Building siig.exe"
Run cmake --preset win-amd64-release "-DCMAKE_PREFIX_PATH=$SdkInstall"
Run cmake --build out/build/win-amd64-release
Pop-Location

# ---------------------------------------------------------------- Output folder
Step "Assembling ready-to-run folder"
$Out = Join-Path $Root "SpaceInvadersIG"
$BuildDir = Join-Path $Proj "out\build\win-amd64-release"
New-Item -ItemType Directory -Force $Out | Out-Null
Copy-Item (Join-Path $BuildDir "siig.exe") $Out -Force
Get-ChildItem $BuildDir -Filter *.dll | Copy-Item -Destination $Out -Force
Get-ChildItem (Join-Path $SdkInstall "bin") -Filter *.dll | Copy-Item -Destination $Out -Force
# Default display settings (the Builder's Display... button edits these).
$DisplayToml = Join-Path $Out "display.toml"
if (-not (Test-Path $DisplayToml)) {
  Set-Content -Path $DisplayToml -Encoding ASCII -Value @(
    "# Written by the SPCINGENE Builder (Display settings). Edit here or in the Builder.",
    "# preset = Desktop",
    'siig_resolution = "auto"',
    "siig_auto_scale_max = 4",
    'present_effect = "cas"',
    'swap_post_effect = "none"',
    "vsync = true",
    "fullscreen = false",
    "siig_remember_window = true")
}
Copy-Item (Join-Path $Root "Play-Controller.bat") $Out -Force
Copy-Item (Join-Path $Root "Play-Keyboard.bat") $Out -Force

Step "Done"
Write-Host "Run SpaceInvadersIG\Play-Controller.bat (or Play-Keyboard.bat)."

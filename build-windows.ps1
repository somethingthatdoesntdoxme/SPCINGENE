<#
  Space Invaders Infinity Gene - native PC recomp (ReXGlue v0.8.0)

  Builds siig.exe from YOUR copy of the XBLA package.

  Needs (all free):
    - Visual Studio 2022 (or Build Tools) with "Desktop development with C++" + Windows SDK
    - LLVM/Clang 20 or newer   (winget install LLVM.LLVM)
    - CMake 3.25+ and Ninja    (winget install Kitware.CMake Ninja-build.Ninja)
    - Git, Python 3.8+         (winget install Git.Git Python.Python.3.12)

  Usage (from a normal PowerShell window in this folder):
    powershell -ExecutionPolicy Bypass -File .\build-windows.ps1 -Package "C:\path\to\665F22ADC71F770733C9752FA0DC8E4E6CC0ABEA58"

  -Package is the extensionless file inside 58410A4D\000D0000\ from the 7z.
  First run takes a while (it builds the ReXGlue SDK). Re-runs are quick.
#>
param(
  [Parameter(Mandatory = $true)][string]$Package,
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

function Step($m) { Write-Host "`n=== $m ===" -ForegroundColor Cyan }
function Need($exe, $hint) {
  if (-not (Get-Command $exe -ErrorAction SilentlyContinue)) { throw "$exe not found on PATH. $hint" }
}
function Run { param([string]$exe) & $exe @args; if ($LASTEXITCODE -ne 0) { throw "'$exe $args' failed ($LASTEXITCODE)" } }

if (-not (Test-Path $Package)) { throw "Package not found: $Package" }
New-Item -ItemType Directory -Force $Deps | Out-Null

Step "Checking tools"
Need git    "Install Git."
Need python "Install Python 3."
Need cmake  "Install CMake 3.25+."
Need ninja  "Install Ninja."

# VS developer environment (Windows SDK, linker, D3D12 headers)
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw "Visual Studio 2022 not found." }
$vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $vs) { throw "VS 2022 C++ tools not installed." }
& (Join-Path $vs "Common7\Tools\Launch-VsDevShell.ps1") -Arch amd64 -HostArch amd64 -SkipAutomaticLocation | Out-Null

# LLVM must come before VS's bundled clang
$llvm = "C:\Program Files\LLVM\bin"
if (Test-Path $llvm) { $env:PATH = "$llvm;$env:PATH" }
Need clang "Install LLVM 20+ (winget install LLVM.LLVM)."
$cv = (& clang --version | Select-Object -First 1)
if ($cv -match 'version (\d+)') { if ([int]$Matches[1] -lt 20) { throw "Clang 20+ needed, found: $cv" } }
Write-Host $cv

# ---------------------------------------------------------------- SDK
if (-not (Test-Path (Join-Path $SdkInstall "bin\rexglue.exe"))) {
  Step "Fetching ReXGlue SDK $SdkTag"
  if (-not (Test-Path $Sdk)) {
    Run git clone --branch $SdkTag --depth 1 --no-recurse-submodules https://github.com/rexglue/rexglue-sdk.git $Sdk
  }
  Push-Location $Sdk
  foreach ($m in "fmt","spdlog","snappy","utfcpp","xxHash","simde","tomlplusplus","cli11","o1heap","inja","libmspack","sdl3","tracy","imgui","FFmpeg") {
    Run git submodule update --init --depth 1 "thirdparty/$m"
  }

  # libmspack ships git symlinks that check out as text stubs on Windows; materialise them.
  Push-Location "thirdparty\libmspack"
  git ls-files -s | ForEach-Object {
    $parts = $_ -split '\s+', 4
    if ($parts[0] -eq "120000") {
      $f = $parts[3]
      $target = (Get-Content $f -Raw).Trim()
      $src = [IO.Path]::GetFullPath((Join-Path (Split-Path $f -Parent) $target))
      if (Test-Path $src -PathType Leaf) { Copy-Item $src $f -Force }
    }
  }
  Pop-Location

  Step "Building ReXGlue SDK (one-off, takes a while)"
  Run cmake --preset win-amd64
  Run cmake --build out/build/win-amd64 --config Release
  Run cmake --install out/build/win-amd64 --config Release
  Pop-Location
}
$Rex = Join-Path $SdkInstall "bin\rexglue.exe"

# ---------------------------------------------------------------- Game files
if (-not (Test-Path (Join-Path $Game "default.xex"))) {
  Step "Extracting XBLA package"
  if (-not (Test-Path $Tools)) { Run git clone --depth 1 https://github.com/sp00nznet/360tools.git $Tools }
  Run python -m pip install --quiet -r (Join-Path $Tools "requirements.txt")
  Run python (Join-Path $Tools "tools\extract_stfs.py") $Package $Game
}

# ---------------------------------------------------------------- Recompile + build
Step "Recompiling PowerPC -> C++"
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
Copy-Item (Join-Path $Root "Play-Controller.bat") $Out -Force
Copy-Item (Join-Path $Root "Play-Keyboard.bat") $Out -Force

Write-Host "`nDone. Run SpaceInvadersIG\Play-Controller.bat (or Play-Keyboard.bat)." -ForegroundColor Green

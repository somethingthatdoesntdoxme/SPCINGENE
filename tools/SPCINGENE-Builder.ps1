<#
  SPCINGENE Builder - one-window GUI for the Space Invaders Infinity Gene native PC recomp.
  Checks/installs the build tools (via winget), picks your game package, runs
  build-windows.ps1 with a live log, and launches the game when done.

  Start it with "SPCINGENE Builder.bat" in the repo root.
  Windows PowerShell 5.1 compatible (ships with Windows 10/11), ASCII-only source.
#>
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$Root        = Split-Path $PSScriptRoot -Parent
$BuildScript = Join-Path $Root "build-windows.ps1"
$OutDir      = Join-Path $Root "SpaceInvadersIG"
$GameExe     = Join-Path $OutDir "siig.exe"
$Settings    = Join-Path $PSScriptRoot "builder-settings.json"
$LogDir      = Join-Path $Root "logs"
New-Item -ItemType Directory -Force $LogDir | Out-Null

# ------------------------------------------------------------------ look
$cBack   = [Drawing.Color]::FromArgb(10, 10, 12)
$cPanel  = [Drawing.Color]::FromArgb(22, 22, 26)
$cFore   = [Drawing.Color]::FromArgb(232, 232, 232)
$cDim    = [Drawing.Color]::FromArgb(140, 140, 150)
$cGood   = [Drawing.Color]::FromArgb(80, 220, 120)
$cBad    = [Drawing.Color]::FromArgb(255, 95, 95)
$cAccent = [Drawing.Color]::FromArgb(16, 124, 16)
$fUi     = New-Object Drawing.Font("Segoe UI", 9.5)
$fBold   = New-Object Drawing.Font("Segoe UI Semibold", 10)
$fTitle  = New-Object Drawing.Font("Segoe UI Light", 17)
$fMono   = New-Object Drawing.Font("Consolas", 9)
$TICK    = [string][char]0x2714
$CROSS   = [string][char]0x2718

function New-Button($text, $x, $y, $w, $h, [switch]$Primary) {
  $b = New-Object Windows.Forms.Button
  $b.Text = $text; $b.Location = New-Object Drawing.Point($x, $y); $b.Size = New-Object Drawing.Size($w, $h)
  $b.FlatStyle = "Flat"; $b.Font = $fUi; $b.ForeColor = $cFore; $b.Cursor = "Hand"
  $b.BackColor = $(if ($Primary) { $cAccent } else { $cPanel })
  $b.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(70, 70, 80)
  return $b
}
function New-Label($text, $x, $y, $w, $h, $font, $color) {
  $l = New-Object Windows.Forms.Label
  $l.Text = $text; $l.Location = New-Object Drawing.Point($x, $y); $l.Size = New-Object Drawing.Size($w, $h)
  $l.Font = $font; $l.ForeColor = $color; $l.BackColor = [Drawing.Color]::Transparent
  return $l
}
function New-Group($text, $x, $y, $w, $h) {
  $g = New-Object Windows.Forms.GroupBox
  $g.Text = $text; $g.Location = New-Object Drawing.Point($x, $y); $g.Size = New-Object Drawing.Size($w, $h)
  $g.ForeColor = $cDim; $g.Font = $fBold
  return $g
}

# ------------------------------------------------------------------ tool detection
function Update-PathFromRegistry {
  $env:PATH = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
}
function Get-ExeOutput($exe, [string[]]$exeArgs) {
  if (-not (Get-Command $exe -ErrorAction SilentlyContinue)) { return $null }
  $ErrorActionPreference = "Continue"   # native stderr must not become a terminating error here
  try {
    $o = & $exe @exeArgs 2>&1 | Out-String
    if ($LASTEXITCODE -eq 0) { return $o.Trim() }
  } catch {}
  return $null
}
$VsWhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
function Get-VsInfo {
  $r = @{ Any = $null; Cpp = $null; Version = $null }
  if (Test-Path $VsWhere) {
    $r.Any = & $VsWhere -latest -products * -property installationPath
    $r.Cpp = & $VsWhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    $r.Version = & $VsWhere -latest -products * -property catalog_productDisplayVersion
  }
  return $r
}

# Each check returns @(ok, detail)
$ToolDefs = @(
  @{ Name = "Git"; Id = "Git.Git"; Check = {
      $o = Get-ExeOutput "git" @("--version")
      if ($o) { @($true, $o) } else { @($false, "not found") } } },
  @{ Name = "Python 3"; Id = "Python.Python.3.12"; Check = {
      $o = Get-ExeOutput "python" @("--version")
      if (-not ($o -match "Python 3")) { $o = Get-ExeOutput "py" @("-3", "--version") }
      if ($o -match "Python 3") { @($true, $o) } else { @($false, "not found (the Microsoft Store stub doesn't count)") } } },
  @{ Name = "CMake"; Id = "Kitware.CMake"; Check = {
      $o = Get-ExeOutput "cmake" @("--version")
      if ($o) { @($true, ($o -split "`n")[0]) } else { @($false, "not found") } } },
  @{ Name = "Ninja"; Id = "Ninja-build.Ninja"; Check = {
      $o = Get-ExeOutput "ninja" @("--version")
      if ($o) { @($true, "ninja $o") } else { @($false, "not found") } } },
  @{ Name = "LLVM / Clang 20+"; Id = "LLVM.LLVM"; Check = {
      $clang = Join-Path $env:ProgramFiles "LLVM\bin\clang.exe"
      if (-not (Test-Path $clang)) { $clang = "clang" }
      $o = Get-ExeOutput $clang @("--version")
      if ($o -match "clang version (\d+)") {
        $first = ($o -split "`n")[0]
        if ([int]$Matches[1] -ge 20) { @($true, $first) } else { @($false, "$first (too old, need 20+)") }
      } else { @($false, "not found") } } },
  @{ Name = "VS 2022 C++ build tools"; Id = "Microsoft.VisualStudio.2022.BuildTools"; Check = {
      $vs = Get-VsInfo
      if ($vs.Cpp) { @($true, "Visual Studio $($vs.Version) - C++ tools present") }
      elseif ($vs.Any) { @($false, "Visual Studio found but the C++ workload is missing") }
      else { @($false, "not found") } } }
)

. (Join-Path $PSScriptRoot "SPCINGENE-Display.ps1")   # Show-DisplaySettings

# ------------------------------------------------------------------ form
$form = New-Object Windows.Forms.Form
$form.Text = "SPCINGENE Builder"
$form.Size = New-Object Drawing.Size(860, 910)
$form.MinimumSize = New-Object Drawing.Size(760, 820)
$form.StartPosition = "CenterScreen"
$form.BackColor = $cBack; $form.ForeColor = $cFore; $form.Font = $fUi

$form.Controls.Add((New-Label "SPACE INVADERS  INFINITY GENE" 20 12 600 34 $fTitle $cFore))
$form.Controls.Add((New-Label "Native PC recompilation builder  -  ReXGlue SDK" 22 46 600 20 $fUi $cDim))

# --- 1. tools
$gTools = New-Group "1.  Build tools" 16 76 812 238
$gTools.Anchor = "Top, Left, Right"
$form.Controls.Add($gTools)
$ToolRows = @()
$y = 28
foreach ($t in $ToolDefs) {
  $icon = New-Label "" 14 $y 22 22 $fBold $cDim
  $name = New-Label $t.Name 38 $y 190 22 $fUi $cFore
  $det  = New-Label "..." 230 $y 570 22 $fUi $cDim
  $det.Anchor = "Top, Left, Right"; $det.AutoEllipsis = $true
  $gTools.Controls.AddRange(@($icon, $name, $det))
  $ToolRows += @{ Def = $t; Icon = $icon; Detail = $det; Ok = $false }
  $y += 26
}
$btnCheck   = New-Button "Re-check" 14 196 110 30
$btnInstall = New-Button "Install missing tools" 132 196 190 30 -Primary
$lblTools   = New-Label "" 334 202 470 22 $fUi $cDim
$lblTools.Anchor = "Top, Left, Right"
$gTools.Controls.AddRange(@($btnCheck, $btnInstall, $lblTools))

# --- 2. package
$gPkg = New-Group "2.  Your game package" 16 322 812 92
$gPkg.Anchor = "Top, Left, Right"
$form.Controls.Add($gPkg)
$txtPkg = New-Object Windows.Forms.TextBox
$txtPkg.Location = New-Object Drawing.Point(14, 28); $txtPkg.Size = New-Object Drawing.Size(660, 26)
$txtPkg.Anchor = "Top, Left, Right"; $txtPkg.BackColor = $cPanel; $txtPkg.ForeColor = $cFore
$txtPkg.BorderStyle = "FixedSingle"; $txtPkg.Font = $fUi
$btnBrowse = New-Button "Browse..." 684 26 114 28
$btnBrowse.Anchor = "Top, Right"
$lblPkg = New-Label "The XBLA .7z, or the extensionless file from 58410A4D\000D0000\ (title 58410A4D)." 14 60 780 22 $fUi $cDim
$gPkg.Controls.AddRange(@($txtPkg, $btnBrowse, $lblPkg))

# --- 3. DLC
$gDlc = New-Group "3.  DLC (optional)" 16 422 812 104
$gDlc.Anchor = "Top, Left, Right"
$form.Controls.Add($gDlc)
$lstDlc = New-Object Windows.Forms.ListBox
$lstDlc.Location = New-Object Drawing.Point(14, 26); $lstDlc.Size = New-Object Drawing.Size(660, 68)
$lstDlc.Anchor = "Top, Left, Right"; $lstDlc.BackColor = $cPanel; $lstDlc.ForeColor = $cFore
$lstDlc.BorderStyle = "FixedSingle"; $lstDlc.Font = $fUi; $lstDlc.HorizontalScrollbar = $true
$btnDlcAdd = New-Button "Add DLC..." 684 24 114 30
$btnDlcDel = New-Button "Remove" 684 60 114 30
$btnDlcAdd.Anchor = "Top, Right"; $btnDlcDel.Anchor = "Top, Right"
$gDlc.Controls.AddRange(@($lstDlc, $btnDlcAdd, $btnDlcDel))

# --- 4. build
$gBuild = New-Group "4.  Build" 16 534 812 268
$gBuild.Anchor = "Top, Bottom, Left, Right"
$form.Controls.Add($gBuild)
$btnBuild  = New-Button "Build" 14 26 120 32 -Primary
$btnCancel = New-Button "Cancel" 142 26 90 32
$btnCancel.Enabled = $false
$lblStage  = New-Label "Idle" 244 32 554 22 $fBold $cFore
$lblStage.Anchor = "Top, Left, Right"
$bar = New-Object Windows.Forms.ProgressBar
$bar.Location = New-Object Drawing.Point(14, 66); $bar.Size = New-Object Drawing.Size(784, 8)
$bar.Anchor = "Top, Left, Right"; $bar.Maximum = 100; $bar.Style = "Continuous"
$log = New-Object Windows.Forms.TextBox
$log.Multiline = $true; $log.ScrollBars = "Vertical"; $log.ReadOnly = $true; $log.WordWrap = $false
$log.Location = New-Object Drawing.Point(14, 82); $log.Size = New-Object Drawing.Size(784, 176)
$log.Anchor = "Top, Bottom, Left, Right"; $log.Font = $fMono
$log.BackColor = [Drawing.Color]::Black; $log.ForeColor = [Drawing.Color]::FromArgb(200, 200, 200)
$log.BorderStyle = "None"; $log.MaxLength = 0
$gBuild.Controls.AddRange(@($btnBuild, $btnCancel, $lblStage, $bar, $log))

# --- 5. play
$btnPlayPad = New-Button "Play (controller)" 16 812 160 36 -Primary
$btnPlayKb  = New-Button "Play (keyboard)" 184 812 150 36
$btnDisplay = New-Button "Display..." 342 812 110 36
$btnFolder  = New-Button "Open folder" 460 812 114 36
$btnLogs    = New-Button "Open logs" 582 812 100 36
foreach ($b in @($btnPlayPad, $btnPlayKb, $btnDisplay, $btnFolder, $btnLogs)) { $b.Anchor = "Bottom, Left" }
$lblKeys = New-Label "Keys: Space fire/OK, Shift back, A/D move, Esc pause, Alt+Enter fullscreen" 690 810 150 42 $fUi $cDim
$lblKeys.Anchor = "Bottom, Left, Right"
$form.Controls.AddRange(@($btnPlayPad, $btnPlayKb, $btnDisplay, $btnFolder, $btnLogs, $lblKeys))

# ------------------------------------------------------------------ state + helpers
$script:Proc    = $null     # running child process (install or build)
$script:Kind    = $null     # "install" | "build"
$script:LogFile = $null
$script:LogPos  = 0
$script:Partial = ""

function Write-Log($text) {
  $log.AppendText(($text -replace "`r?`n", "`r`n"))
}
function Save-Settings {
  try { @{ Package = $txtPkg.Text; Dlc = @($lstDlc.Items | ForEach-Object { [string]$_ }) } | ConvertTo-Json | Set-Content -Path $Settings -Encoding UTF8 } catch {}
}
function Update-PlayButtons {
  $have = Test-Path $GameExe
  $btnPlayPad.Enabled = $have; $btnPlayKb.Enabled = $have
}
function Set-Busy($busy) {
  $btnBuild.Enabled = -not $busy; $btnInstall.Enabled = -not $busy; $btnCheck.Enabled = -not $busy
  $btnBrowse.Enabled = -not $busy; $txtPkg.Enabled = -not $busy
  $btnDlcAdd.Enabled = -not $busy; $btnDlcDel.Enabled = -not $busy
  $btnCancel.Enabled = $busy
  if ($busy) { $btnPlayPad.Enabled = $false; $btnPlayKb.Enabled = $false } else { Update-PlayButtons }
}

function Update-Tools {
  Update-PathFromRegistry
  $missing = 0
  foreach ($row in $ToolRows) {
    $res = & $row.Def.Check
    $row.Ok = [bool]$res[0]
    $row.Detail.Text = [string]$res[1]
    if ($row.Ok) { $row.Icon.Text = $TICK; $row.Icon.ForeColor = $cGood }
    else { $row.Icon.Text = $CROSS; $row.Icon.ForeColor = $cBad; $missing++ }
  }
  if ($missing -eq 0) { $lblTools.Text = "All tools ready."; $lblTools.ForeColor = $cGood }
  else { $lblTools.Text = "$missing missing - click Install (Windows will ask for admin rights)."; $lblTools.ForeColor = $cBad }
  $btnInstall.Enabled = ($missing -gt 0) -and ($null -eq $script:Proc)
  return $missing
}

# Runs a PowerShell script file hidden, with stdout+stderr merged into a log file that the timer tails.
function Start-Task($kind, $scriptPath, [string]$extraArgs) {
  $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
  $script:LogFile = Join-Path $LogDir "$kind-$stamp.log"
  $script:LogPos = 0; $script:Partial = ""; $script:Kind = $kind
  $cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" $extraArgs > `"$($script:LogFile)`" 2>&1"
  $psi = New-Object Diagnostics.ProcessStartInfo
  $psi.FileName = "cmd.exe"
  $psi.Arguments = "/s /c `"$cmd`""
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.WorkingDirectory = $Root
  $script:Proc = [Diagnostics.Process]::Start($psi)
  Set-Busy $true
  $bar.Value = 0
  $timer.Start()
}

function Read-NewLog {
  if (-not $script:LogFile -or -not (Test-Path $script:LogFile)) { return }
  $fs = $null
  try {
    $fs = [IO.File]::Open($script:LogFile, "Open", "Read", "ReadWrite")
    if ($fs.Length -le $script:LogPos) { return }
    [void]$fs.Seek($script:LogPos, "Begin")
    $buf = New-Object byte[] ($fs.Length - $script:LogPos)
    $n = $fs.Read($buf, 0, $buf.Length)
    $script:LogPos += $n
    $text = $script:Partial + [Text.Encoding]::Default.GetString($buf, 0, $n)
  } finally { if ($fs) { $fs.Close() } }

  # Keep any unfinished last line for next tick; treat lone CR (progress bars) as line breaks.
  $text = $text -replace "`r(?!`n)", "`n"
  $lines = $text -split "`r?`n"
  $script:Partial = $lines[-1]
  if ($lines.Count -lt 2) { return }
  $out = New-Object Text.StringBuilder
  foreach ($line in $lines[0..($lines.Count - 2)]) {
    $t = $line.Trim()
    if ($t.Length -le 2) { continue }                         # spinner/progress debris
    if ($t -match '^[\s\u2580-\u259F#=.-]+\s*\d*%?\s*$') { continue }  # bare progress bars
    if ($t -match '^=== (.+) ===$') { Set-Stage $Matches[1] }
    [void]$out.AppendLine($line)
  }
  if ($out.Length -gt 0) { Write-Log $out.ToString() }
}

$BuildStages = [ordered]@{
  "Checking tools" = 4; "Fetching ReXGlue SDK" = 10; "Building ReXGlue SDK" = 20
  "Extracting game files" = 65; "Recompiling PowerPC" = 72; "Building siig.exe" = 80
  "Assembling" = 96; "Done" = 100
}
function Set-Stage($name) {
  $lblStage.Text = $name
  if ($script:Kind -eq "build") {
    foreach ($k in $BuildStages.Keys) { if ($name.StartsWith($k)) { $bar.Value = $BuildStages[$k] } }
  } else {
    $bar.Value = [Math]::Min(95, $bar.Value + 15)
  }
}

$timer = New-Object Windows.Forms.Timer
$timer.Interval = 400
$timer.Add_Tick({
  Read-NewLog
  if ($script:Proc -and $script:Proc.HasExited) {
    $timer.Stop()
    Start-Sleep -Milliseconds 200
    Read-NewLog
    if ($script:Partial.Trim()) { Write-Log ($script:Partial + "`n"); $script:Partial = "" }
    $code = $script:Proc.ExitCode
    $kind = $script:Kind
    $script:Proc = $null
    Set-Busy $false
    if ($kind -eq "install") {
      $left = Update-Tools
      $bar.Value = 100
      if ($left -eq 0) { $lblStage.Text = "Tools installed."; $lblStage.ForeColor = $cGood }
      else {
        $lblStage.Text = "$left tool(s) still missing - see log (a reboot or re-check may help)."
        $lblStage.ForeColor = $cBad
      }
    } else {
      if ($code -eq 0 -and (Test-Path $GameExe)) {
        $bar.Value = 100; $lblStage.Text = "Build complete - hit Play."; $lblStage.ForeColor = $cGood
      } else {
        $lblStage.Text = "Build failed (exit $code) - the log shows where. Fix it and press Build again; finished steps are skipped."
        $lblStage.ForeColor = $cBad
      }
      Update-PlayButtons
    }
  }
})

# ------------------------------------------------------------------ actions
$btnCheck.Add_Click({ [void](Update-Tools) })

$btnInstall.Add_Click({
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    [Windows.Forms.MessageBox]::Show("winget isn't available. Install 'App Installer' from the Microsoft Store, then try again.", "SPCINGENE Builder") | Out-Null
    return
  }
  $vs = Get-VsInfo
  $sb = New-Object Text.StringBuilder
  [void]$sb.AppendLine('$ErrorActionPreference = "Continue"')
  [void]$sb.AppendLine('$wg = @("--exact", "--accept-package-agreements", "--accept-source-agreements", "--disable-interactivity")')
  foreach ($row in $ToolRows) {
    if ($row.Ok) { continue }
    $d = $row.Def
    [void]$sb.AppendLine("Write-Host '=== Installing $($d.Name) ==='")
    if ($d.Id -like "Microsoft.VisualStudio*") {
      $vsArgs = "--add Microsoft.VisualStudio.Workload.VCTools --add Microsoft.VisualStudio.Component.VC.Tools.x86.x64 --add Microsoft.VisualStudio.Component.Windows11SDK.22621 --add Microsoft.VisualStudio.Component.VC.CMake.Project --includeRecommended --passive --wait --norestart"
      if ($vs.Any) {
        # VS is there but without C++: modify the existing install
        [void]$sb.AppendLine("`$setup = `"`${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\setup.exe`"")
        [void]$sb.AppendLine("`$p = Start-Process `$setup -ArgumentList 'modify --installPath `"$($vs.Any)`" $vsArgs' -Verb RunAs -Wait -PassThru")
        [void]$sb.AppendLine("Write-Host ('Visual Studio installer exit code: ' + `$p.ExitCode)")
      } else {
        [void]$sb.AppendLine("winget install --id $($d.Id) @wg --override '$vsArgs'")
      }
    } else {
      [void]$sb.AppendLine("winget install --id $($d.Id) @wg --silent")
    }
  }
  [void]$sb.AppendLine("Write-Host '=== Finished ==='")
  $tmp = Join-Path $LogDir "install-tools.ps1"
  Set-Content -Path $tmp -Value $sb.ToString() -Encoding ASCII
  $log.Clear()
  Write-Log "Installing missing tools with winget. Accept any admin (UAC) prompts. Visual Studio Build Tools can take 10-20 minutes.`n`n"
  $lblStage.Text = "Installing tools..."; $lblStage.ForeColor = $cFore
  Start-Task "install" $tmp ""
})

$btnBrowse.Add_Click({
  $dlg = New-Object Windows.Forms.OpenFileDialog
  $dlg.Title = "Pick the Space Invaders Infinity Gene XBLA package"
  $dlg.Filter = "XBLA package or 7z (*.*)|*.*|7-Zip archive (*.7z)|*.7z"
  if ($txtPkg.Text -and (Test-Path (Split-Path $txtPkg.Text -Parent) -ErrorAction SilentlyContinue)) {
    $dlg.InitialDirectory = Split-Path $txtPkg.Text -Parent
  }
  if ($dlg.ShowDialog() -eq "OK") { $txtPkg.Text = $dlg.FileName; Save-Settings }
})

$btnDlcAdd.Add_Click({
  $dlg = New-Object Windows.Forms.OpenFileDialog
  $dlg.Title = "Pick DLC (.7z files or extracted packages) - you can select several"
  $dlg.Filter = "DLC .7z or package (*.*)|*.*|7-Zip archive (*.7z)|*.7z"
  $dlg.Multiselect = $true
  if ($dlg.ShowDialog() -eq "OK") {
    foreach ($f in $dlg.FileNames) { if (-not $lstDlc.Items.Contains($f)) { [void]$lstDlc.Items.Add($f) } }
    Save-Settings
  }
})
$btnDlcDel.Add_Click({
  if ($lstDlc.SelectedIndex -ge 0) { $lstDlc.Items.RemoveAt($lstDlc.SelectedIndex); Save-Settings }
})

$btnBuild.Add_Click({
  $pkg = $txtPkg.Text.Trim('"', ' ')
  $haveGame = Test-Path (Join-Path $Root "extracted\default.xex")
  if (-not $haveGame -and (-not $pkg -or -not (Test-Path $pkg -PathType Leaf))) {
    [Windows.Forms.MessageBox]::Show("Pick your game package first (step 2).", "SPCINGENE Builder") | Out-Null
    return
  }
  if (-not $pkg) { $pkg = Join-Path $Root "extracted\default.xex" }   # already extracted; script skips extraction
  $missing = Update-Tools
  if ($missing -gt 0) {
    $r = [Windows.Forms.MessageBox]::Show("$missing build tool(s) are missing. Install them first?", "SPCINGENE Builder", "YesNo")
    if ($r -eq "Yes") { $btnInstall.PerformClick() }
    return
  }
  Save-Settings
  $log.Clear()
  Write-Log "Building. The first build compiles the ReXGlue SDK and can take 30-60 minutes; later builds are a few minutes.`n`n"
  $lblStage.Text = "Starting..."; $lblStage.ForeColor = $cFore
  $dlcArgs = ""
  $dlcList = @($lstDlc.Items | ForEach-Object { [string]$_ } | Where-Object { Test-Path $_ })
  if ($dlcList.Count -gt 0) { $dlcArgs = " -Dlc `"" + ($dlcList -join "|") + "`"" }
  Start-Task "build" $BuildScript ("-Package `"$pkg`"" + $dlcArgs)
})

$btnCancel.Add_Click({
  if ($script:Proc -and -not $script:Proc.HasExited) {
    & taskkill.exe /T /F /PID $script:Proc.Id 2>&1 | Out-Null
    Write-Log "`n*** Cancelled ***`n"
  }
})

$btnPlayPad.Add_Click({ Start-Process (Join-Path $OutDir "Play-Controller.bat") -WorkingDirectory $OutDir })
$btnPlayKb.Add_Click({ Start-Process (Join-Path $OutDir "Play-Keyboard.bat") -WorkingDirectory $OutDir })
$btnDisplay.Add_Click({ Show-DisplaySettings $OutDir })
$btnFolder.Add_Click({ Start-Process explorer.exe $Root })
$btnLogs.Add_Click({ Start-Process explorer.exe $LogDir })

$form.Add_FormClosing({
  param($s, $e)
  if ($script:Proc -and -not $script:Proc.HasExited) {
    $r = [Windows.Forms.MessageBox]::Show("Something's still running. Stop it and quit?", "SPCINGENE Builder", "YesNo")
    if ($r -ne "Yes") { $e.Cancel = $true; return }
    & taskkill.exe /T /F /PID $script:Proc.Id 2>&1 | Out-Null
  }
  Save-Settings
})

$form.Add_Shown({
  if (Test-Path $Settings) {
    try {
      $s = Get-Content $Settings -Raw | ConvertFrom-Json
      if ($s.Package) { $txtPkg.Text = $s.Package }
      foreach ($d in @($s.Dlc)) { if ($d) { [void]$lstDlc.Items.Add([string]$d) } }
    } catch {}
  }
  $form.Cursor = "WaitCursor"
  [void](Update-Tools)
  $form.Cursor = "Default"
  Update-PlayButtons
  if (Test-Path $GameExe) { $lblStage.Text = "Already built - hit Play, or Build again to rebuild."; $lblStage.ForeColor = $cGood }
  # Report a self-update that just happened (written by SPCINGENE-Update.ps1).
  $upd = Join-Path $PSScriptRoot "update-status.json"
  if (Test-Path $upd) {
    try {
      $u = Get-Content $upd -Raw | ConvertFrom-Json
      Write-Log ("Updated to {0}: {1}`n" -f $u.To, $u.Message)
      if ($u.NeedsRebuild -and (Test-Path $GameExe)) {
        $lblStage.Text = "Updated ($($u.To)) - press Build to apply the changes."
        $lblStage.ForeColor = [Drawing.Color]::FromArgb(255, 200, 80)
      } elseif ($u.Updated) {
        $lblStage.Text = "Updated to $($u.To): $($u.Message)"
      }
    } catch {}
    Remove-Item $upd -Force -ErrorAction SilentlyContinue
  }
})

[void]$form.ShowDialog()

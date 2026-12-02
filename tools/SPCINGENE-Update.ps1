<#
  SPCINGENE self-updater - run by "SPCINGENE Builder.bat" before the Builder opens.

  Brings this folder up to date with github.com/somethingthatdoesntdoxme/SPCINGENE (main)
  using git, so a private repo works too: Git Credential Manager asks you to sign in to
  GitHub once, then remembers it.

  - Only files that are part of the repo are updated. Your game files, SDK, builds, DLC,
    saves, logs and settings are untracked/ignored, so they're never touched.
  - If you've edited repo files yourself, they're copied to local-changes-backup\<time>\
    before being replaced.
  - Never blocks: no git, no network, sign-in cancelled or a timeout just means "no update".
  - Writes tools\update-status.json for the Builder to report what happened.
  - Create tools\disable-auto-update (any content) to switch this off.

  Windows PowerShell 5.1 compatible, ASCII-only.
#>
$ErrorActionPreference = "Stop"
$Root    = Split-Path $PSScriptRoot -Parent
$Repo    = "https://github.com/somethingthatdoesntdoxme/SPCINGENE.git"
$Branch  = "main"
$Status  = Join-Path $PSScriptRoot "update-status.json"
$LogFile = Join-Path $Root "logs\update.log"
New-Item -ItemType Directory -Force (Split-Path $LogFile) | Out-Null

function Log($m) { Add-Content -Path $LogFile -Value ("{0}  {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $m) }
function Write-Status($h) { try { $h | ConvertTo-Json | Set-Content -Path $Status -Encoding UTF8 } catch {} }

if (Test-Path (Join-Path $PSScriptRoot "disable-auto-update")) { Log "auto-update disabled"; return }

# Pick up git if it was installed since Windows started this session.
$env:PATH = [Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [Environment]::GetEnvironmentVariable("Path", "User")
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Log "git not installed - skipping update"; return }
$env:GIT_TERMINAL_PROMPT = "0"   # never hang on a hidden console prompt (GCM's own window still works)

# ---------------------------------------------------------------- splash
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$splash = New-Object Windows.Forms.Form
$splash.FormBorderStyle = "None"; $splash.StartPosition = "CenterScreen"; $splash.TopMost = $true
$splash.Size = New-Object Drawing.Size(360, 70); $splash.ShowInTaskbar = $false
$splash.BackColor = [Drawing.Color]::FromArgb(10, 10, 12)
$lbl = New-Object Windows.Forms.Label
$lbl.Dock = "Fill"; $lbl.TextAlign = "MiddleCenter"
$lbl.ForeColor = [Drawing.Color]::FromArgb(232, 232, 232); $lbl.Font = New-Object Drawing.Font("Segoe UI", 10)
$lbl.Text = "SPCINGENE - checking for updates..."
$splash.Controls.Add($lbl)
$splash.Show(); [Windows.Forms.Application]::DoEvents()
function Set-Splash($t) { $lbl.Text = $t; [Windows.Forms.Application]::DoEvents() }

# Runs git with a timeout, keeping the splash alive. Returns @(exitcode, output).
function Invoke-Git([int]$timeoutSec, [string[]]$gitArgs) {
  $psi = New-Object Diagnostics.ProcessStartInfo
  $psi.FileName = "git"
  $psi.Arguments = ($gitArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join " "
  $psi.WorkingDirectory = $Root
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
  $p = [Diagnostics.Process]::Start($psi)
  $outTask = $p.StandardOutput.ReadToEndAsync(); $errTask = $p.StandardError.ReadToEndAsync()
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while (-not $p.HasExited) {
    [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50
    if ((Get-Date) -gt $deadline) { try { $p.Kill() } catch {}; Log "git $($psi.Arguments): timed out"; return @(-1, "timeout") }
  }
  $p.WaitForExit()
  $text = ($outTask.Result + $errTask.Result).Trim()
  if ($p.ExitCode -ne 0) { Log "git $($psi.Arguments): exit $($p.ExitCode): $text" }
  return @($p.ExitCode, $text)
}

try {
  $isRepo = Test-Path (Join-Path $Root ".git")
  if (-not $isRepo) {
    # Folder came from a zip download: turn it into a checkout so it can update in place.
    Log "converting folder to a git checkout"
    if ((Invoke-Git 30 @("init", "-q"))[0] -ne 0) { throw "git init failed" }
    [void](Invoke-Git 10 @("remote", "add", "origin", $Repo))
  }
  [void](Invoke-Git 10 @("config", "core.autocrlf", "false"))   # .gitattributes decides line endings

  Set-Splash "SPCINGENE - checking for updates... (sign in to GitHub if asked)"
  $fetch = Invoke-Git 180 @("fetch", "--depth", "1", "origin", $Branch)
  if ($fetch[0] -ne 0) {
    Log "fetch failed - staying on current version"
    if (-not $isRepo) { Remove-Item (Join-Path $Root ".git") -Recurse -Force -ErrorAction SilentlyContinue }
    return
  }
  $new = (Invoke-Git 10 @("rev-parse", "FETCH_HEAD"))[1]
  $old = ""
  if ($isRepo) { $r = Invoke-Git 10 @("rev-parse", "HEAD"); if ($r[0] -eq 0) { $old = $r[1] } }
  if ($old -eq $new) { Log "up to date ($new)"; return }

  # Which files change, and does any of it need a rebuild?
  $changed = @()
  if ($old) { $changed = @((Invoke-Git 10 @("diff", "--name-only", $old, $new))[1] -split "`r?`n" | Where-Object { $_ }) }
  $needsRebuild = (-not $old) -or [bool]($changed | Where-Object { $_ -match '^(siig/|patches/|build-windows\.ps1)' })

  # Back up repo files you've edited yourself (only possible to tell once we have a base commit).
  if ($old) {
    $mine = @((Invoke-Git 10 @("diff", "--name-only", "HEAD"))[1] -split "`r?`n" | Where-Object { $_ })
    if ($mine.Count -gt 0) {
      $bk = Join-Path $Root ("local-changes-backup\" + (Get-Date -Format "yyyyMMdd-HHmmss"))
      foreach ($f in $mine) {
        $src = Join-Path $Root $f
        if (Test-Path $src) {
          $dst = Join-Path $bk $f
          New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
          Copy-Item $src $dst -Force
        }
      }
      Log ("backed up {0} locally edited file(s) to {1}" -f $mine.Count, $bk)
    }
  }

  Set-Splash "SPCINGENE - installing update..."
  $reset = Invoke-Git 60 @("reset", "--hard", "-q", $new)
  if ($reset[0] -ne 0) { throw "update failed: $($reset[1])" }
  $subject = (Invoke-Git 10 @("log", "-1", "--format=%s", $new))[1]
  $short = $new.Substring(0, 7)
  Log "updated $($old) -> $new : $subject"
  Write-Status @{
    Updated = $true; From = $old; To = $short; Message = $subject
    NeedsRebuild = $needsRebuild; Changed = $changed.Count
  }
} catch {
  Log "update error: $_"
} finally {
  try { $splash.Close() } catch {}
}

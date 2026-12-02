<#
  Display settings window for the SPCINGENE Builder (dot-sourced by SPCINGENE-Builder.ps1,
  which provides New-Button, New-Label, New-Group, the colours and the fonts).

  Writes SpaceInvadersIG\display.toml, which the game loads at startup (siig/src/display.cpp).
  ASCII-only, Windows PowerShell 5.1 compatible.
#>

# Preset name -> settings. "auto" resolution = smallest multiple of 720p covering the screen.
# FastRt = lighter render-target emulation (matters on Intel GPUs under Windows).
# Keep in step with Overlay::ApplyPreset in siig/src/overlay.cpp.
$DisplayPresets = [ordered]@{
  "Desktop"   = @{ Res = "auto"; AutoMax = 4; Filter = "cas"; Aa = "none"; Vsync = $true; FastRt = $false }
  "Handheld"  = @{ Res = "auto"; AutoMax = 1; Filter = "fsr"; Aa = "none"; Vsync = $true; FastRt = $true }
  "Low power" = @{ Res = "1";    AutoMax = 1; Filter = "fsr"; Aa = "none"; Vsync = $true; FastRt = $true }
}
$ResChoices = [ordered]@{
  "auto" = "Auto (fits your screen)"; "1" = "1x  -  1280x720 (native)"; "2" = "2x  -  2560x1440"
  "3" = "3x  -  3840x2160"; "4" = "4x  -  5120x2880"
}
$FilterChoices = [ordered]@{
  "bilinear" = "Bilinear (plain)"; "cas" = "CAS sharpening (best for Auto/2x)"; "fsr" = "FSR upscaling (best for 1x on big screens)"
}
$AaChoices = [ordered]@{ "none" = "Off"; "fxaa" = "FXAA"; "fxaa_extreme" = "FXAA (strong)" }

function Read-DisplayToml($path) {
  $d = @{ Preset = "Desktop"; Res = "auto"; AutoMax = 4; Filter = "cas"; Aa = "none"; Vsync = $true; Fullscreen = $false; Remember = $true; Fps = $false; FastRt = $false; Readback = $true }
  if (-not (Test-Path $path)) { return $d }
  foreach ($line in Get-Content $path) {
    if ($line -match '^#\s*preset\s*=\s*(.+)$') { $d.Preset = $Matches[1].Trim(); continue }
    if ($line -notmatch '^\s*([a-z_0-9]+)\s*=\s*"?([^"#]*)"?') { continue }
    $k = $Matches[1]; $v = $Matches[2].Trim()
    switch ($k) {
      "siig_resolution"      { $d.Res = $v }
      "siig_auto_scale_max"  { $d.AutoMax = [int]$v }
      "present_effect"       { $d.Filter = $v }
      "swap_post_effect"     { $d.Aa = $v }
      "vsync"                { $d.Vsync = ($v -eq "true") }
      "fullscreen"           { $d.Fullscreen = ($v -eq "true") }
      "siig_remember_window" { $d.Remember = ($v -eq "true") }
      "siig_show_fps"        { $d.Fps = ($v -eq "true") }
      "siig_fast_render_targets" { $d.FastRt = ($v -eq "true") }
      "readback_memexport"   { $d.Readback = ($v -eq "true") }
    }
  }
  return $d
}

function Write-DisplayToml($path, $d) {
  $b = { param($x) if ($x) { "true" } else { "false" } }
  $lines = @(
    "# Written by the SPCINGENE Builder (Display settings). Edit here or in the Builder.",
    "# preset = $($d.Preset)",
    "siig_resolution = `"$($d.Res)`"",
    "siig_auto_scale_max = $($d.AutoMax)",
    "present_effect = `"$($d.Filter)`"",
    "swap_post_effect = `"$($d.Aa)`"",
    "vsync = $(& $b $d.Vsync)",
    "fullscreen = $(& $b $d.Fullscreen)",
    "siig_remember_window = $(& $b $d.Remember)",
    "siig_show_fps = $(& $b $d.Fps)",
    "siig_fast_render_targets = $(& $b $d.FastRt)",
    "readback_memexport = $(& $b $d.Readback)"
  )
  New-Item -ItemType Directory -Force (Split-Path $path -Parent) | Out-Null
  Set-Content -Path $path -Value $lines -Encoding ASCII
}

function New-Combo($x, $y, $w, $items) {
  $c = New-Object Windows.Forms.ComboBox
  $c.DropDownStyle = "DropDownList"; $c.FlatStyle = "Flat"
  $c.Location = New-Object Drawing.Point($x, $y); $c.Size = New-Object Drawing.Size($w, 26)
  $c.BackColor = $cPanel; $c.ForeColor = $cFore; $c.Font = $fUi
  foreach ($v in $items.Values) { [void]$c.Items.Add($v) }
  return $c
}
function Select-Key($combo, $items, $key) {
  $i = 0; foreach ($k in $items.Keys) { if ($k -eq $key) { $combo.SelectedIndex = $i; return }; $i++ }
  $combo.SelectedIndex = 0
}
function Get-Key($combo, $items) { return @($items.Keys)[$combo.SelectedIndex] }

function Show-DisplaySettings($gameDir) {
  $tomlPath = Join-Path $gameDir "display.toml"
  $d = Read-DisplayToml $tomlPath

  $dlg = New-Object Windows.Forms.Form
  $dlg.Text = "Display settings"; $dlg.Size = New-Object Drawing.Size(560, 470)
  $dlg.FormBorderStyle = "FixedDialog"; $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
  $dlg.StartPosition = "CenterParent"; $dlg.BackColor = $cBack; $dlg.ForeColor = $cFore; $dlg.Font = $fUi

  $dlg.Controls.Add((New-Label "Preset" 20 22 150 22 $fBold $cFore))
  $cPreset = New-Combo 180 18 340 ([ordered]@{ "Desktop" = "Desktop (your PC)"; "Handheld" = "Handheld (Steam Deck, Legion Go S)"; "Low power" = "Low power (N100 and similar)"; "Custom" = "Custom" })
  $presetKeys = [ordered]@{ "Desktop" = 0; "Handheld" = 1; "Low power" = 2; "Custom" = 3 }

  $dlg.Controls.Add((New-Label "Internal resolution" 20 70 150 22 $fUi $cFore))
  $cRes = New-Combo 180 66 340 $ResChoices
  $dlg.Controls.Add((New-Label "Scaling filter" 20 110 150 22 $fUi $cFore))
  $cFilter = New-Combo 180 106 340 $FilterChoices
  $dlg.Controls.Add((New-Label "Anti-aliasing" 20 150 150 22 $fUi $cFore))
  $cAa = New-Combo 180 146 340 $AaChoices

  $chkFull = New-Object Windows.Forms.CheckBox; $chkFull.Text = "Start in fullscreen  (Alt+Enter or F11 switches in game)"
  $chkFull.Location = New-Object Drawing.Point(180, 190); $chkFull.Size = New-Object Drawing.Size(350, 24)
  $chkVsync = New-Object Windows.Forms.CheckBox; $chkVsync.Text = "Vsync (no tearing)"
  $chkVsync.Location = New-Object Drawing.Point(180, 218); $chkVsync.Size = New-Object Drawing.Size(350, 24)
  $chkRemember = New-Object Windows.Forms.CheckBox; $chkRemember.Text = "Remember the window size"
  $chkRemember.Location = New-Object Drawing.Point(180, 246); $chkRemember.Size = New-Object Drawing.Size(220, 24)
  $btnResetWin = New-Button "Reset size" 410 244 110 28
  $chkFps = New-Object Windows.Forms.CheckBox; $chkFps.Text = "Frame counter  (F2 in game)"
  $chkFps.Location = New-Object Drawing.Point(180, 274); $chkFps.Size = New-Object Drawing.Size(350, 24)

  $note = New-Label "" 20 310 510 64 $fUi $cDim
  $note.Text = "CAS and FSR need a build from Dec 2026 or later (press Build once after updating).`r`n`r`nAuto renders at 2x on 1080p and 1440p screens (scaled down, so lines stay smooth) and 3x on 4K. Changes apply the next time the game starts. In game, F1 (or Back+Start on a pad) opens the same settings."

  $btnOk = New-Button "Save" 300 380 110 34 -Primary
  $btnCx = New-Button "Cancel" 420 380 100 34
  $dlg.Controls.AddRange(@($cPreset, $cRes, $cFilter, $cAa, $chkFull, $chkVsync, $chkRemember, $btnResetWin, $chkFps, $note, $btnOk, $btnCx))
  $dlg.AcceptButton = $btnOk; $dlg.CancelButton = $btnCx

  $script:DispLoading = $true
  $cPreset.SelectedIndex = if ($presetKeys.Contains($d.Preset)) { $presetKeys[$d.Preset] } else { 3 }
  Select-Key $cRes $ResChoices $d.Res
  Select-Key $cFilter $FilterChoices $d.Filter
  Select-Key $cAa $AaChoices $d.Aa
  $chkFull.Checked = $d.Fullscreen; $chkVsync.Checked = $d.Vsync; $chkRemember.Checked = $d.Remember
  $chkFps.Checked = $d.Fps
  $script:DispAutoMax = $d.AutoMax
  $script:DispFastRt = $d.FastRt
  $script:DispReadback = $d.Readback
  $script:DispLoading = $false

  $cPreset.Add_SelectedIndexChanged({
    if ($script:DispLoading) { return }
    $name = @($presetKeys.Keys)[$cPreset.SelectedIndex]
    if (-not $DisplayPresets.Contains($name)) { return }
    $p = $DisplayPresets[$name]
    $script:DispLoading = $true
    Select-Key $cRes $ResChoices $p.Res
    Select-Key $cFilter $FilterChoices $p.Filter
    Select-Key $cAa $AaChoices $p.Aa
    $chkVsync.Checked = $p.Vsync
    $script:DispAutoMax = $p.AutoMax
    $script:DispFastRt = $p.FastRt
    $script:DispLoading = $false
  })
  # Touching any setting by hand makes it a Custom preset.
  $toCustom = { if (-not $script:DispLoading) { $script:DispLoading = $true; $cPreset.SelectedIndex = 3; $script:DispLoading = $false } }
  $cRes.Add_SelectedIndexChanged($toCustom); $cFilter.Add_SelectedIndexChanged($toCustom)
  $cAa.Add_SelectedIndexChanged($toCustom); $chkVsync.Add_CheckedChanged($toCustom)

  $btnResetWin.Add_Click({
    Remove-Item (Join-Path $gameDir "window.toml") -Force -ErrorAction SilentlyContinue
    $btnResetWin.Text = "Done"; $btnResetWin.Enabled = $false
  })
  $btnOk.Add_Click({
    $out = @{
      Preset = @($presetKeys.Keys)[$cPreset.SelectedIndex]
      Res = Get-Key $cRes $ResChoices; Filter = Get-Key $cFilter $FilterChoices; Aa = Get-Key $cAa $AaChoices
      AutoMax = $script:DispAutoMax; Vsync = $chkVsync.Checked; Fullscreen = $chkFull.Checked; Remember = $chkRemember.Checked
      Fps = $chkFps.Checked; FastRt = $script:DispFastRt; Readback = $script:DispReadback
    }
    if ($out.Preset -eq "Custom") { $out.AutoMax = 4 }
    try { Write-DisplayToml $tomlPath $out; $dlg.DialogResult = "OK"; $dlg.Close() }
    catch { [Windows.Forms.MessageBox]::Show("Couldn't save display settings: $_", "SPCINGENE Builder") | Out-Null }
  })
  $btnCx.Add_Click({ $dlg.Close() })
  [void]$dlg.ShowDialog($form)
}

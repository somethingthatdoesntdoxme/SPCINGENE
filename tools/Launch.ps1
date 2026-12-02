# Started by "SPCINGENE Builder.bat": self-update first (quiet, skipped when offline),
# then open the Builder - which is loaded fresh, so it's always the updated version.
& (Join-Path $PSScriptRoot "SPCINGENE-Update.ps1")
& (Join-Path $PSScriptRoot "SPCINGENE-Builder.ps1")

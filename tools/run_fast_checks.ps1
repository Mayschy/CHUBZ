param([string]$Godot = $env:GODOT_BIN)
. "$PSScriptRoot/check_suite.ps1"
Invoke-ChubzSuite -Godot $Godot

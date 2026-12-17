# Run after run_fast_checks.ps1 and export_windows.ps1. Does not create tags.
param(
    [string]$Godot = $env:GODOT_BIN,
    [string]$Executable = "$PSScriptRoot/../builds/windows/v0.0.11/CHUBZ.exe"
)
. "$PSScriptRoot/check_suite.ps1"
Invoke-ChubzSuite -Godot $Godot -Executable $Executable -Long

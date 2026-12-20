param(
    [string]$Godot = $env:GODOT_BIN,
    [ValidatePattern('^v\d+\.\d+\.\d+(?:\.\d+)?$')]
    [string]$Version = 'v0.0.11'
)

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
if (-not $Godot) {
    $command = Get-Command godot.exe -ErrorAction SilentlyContinue
    if ($command) {
        $Godot = $command.Source
    } else {
        $Godot = Join-Path $env:USERPROFILE 'Downloads/Godot_v4.8-stable_win64.exe/Godot_v4.8-stable_win64_console.exe'
    }
}
if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) {
    throw 'Pass -Godot with the full path to the Godot console executable.'
}
$builds = Join-Path $project 'builds'
$output = Join-Path $builds "windows/$Version"
New-Item -ItemType Directory -Force -Path $output | Out-Null
$ignore = Join-Path $builds '.gdignore'
if (-not (Test-Path -LiteralPath $ignore)) {
    New-Item -ItemType File -Path $ignore | Out-Null
}
$exe = Join-Path $output 'CHUBZ.exe'
$pending = Join-Path $output "CHUBZ.$PID.exe"
& $Godot --headless --path $project --editor --import
if ($LASTEXITCODE) { throw 'Godot import failed.' }
& $Godot --headless --path $project --export-release 'Windows Desktop' $pending
if ($LASTEXITCODE -or -not (Test-Path -LiteralPath $pending)) {
    throw 'Export failed. Check the Windows x64 release template for your Godot version.'
}
& $Godot --headless --main-pack $pending --script "$PSScriptRoot/check_export_models.gd" --quit-after 3
if ($LASTEXITCODE) { throw 'Exported part models failed validation.' }
Move-Item -LiteralPath $pending -Destination $exe -Force
Write-Output "Built $exe"

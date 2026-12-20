# v0.0.13 online checks on Windows: same scenario as run_net_checks.sh.
# Usage: tools/run_net_checks.ps1 -Godot C:\path\Godot_v4.8-stable_win64_console.exe [-Lag 150]
param(
    [string]$Godot = $env:GODOT_BIN,
    [int]$Lag = 0,
    [int]$Port = 7790
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Godot) { $Godot = 'godot' }
$logs = Join-Path $root ".godot/checks/net-$Lag"
New-Item -ItemType Directory -Force -Path $logs | Out-Null
function Start-Peer([string]$Name, [string[]]$Extra) {
    $arguments = @('--headless','--path',$root,'--script','res://tools/check_net.gd','--','--port',"$Port",'--net-lag',"$Lag") + $Extra
    Start-Process -FilePath $Godot -ArgumentList $arguments -NoNewWindow -PassThru `
        -RedirectStandardOutput (Join-Path $logs "$Name.log") -RedirectStandardError (Join-Path $logs "$Name.err")
}
$all = @()
$all += Start-Peer 'host' @('--role','host')
Start-Sleep 3
$all += Start-Peer 'alfa' @('--role','client','--name','Alfa')
$all += Start-Peer 'bravo' @('--role','client','--name','Bravo')
$hostLog = Join-Path $logs 'host.log'
for ($i = 0; $i -lt 120; $i++) {
    if ((Test-Path $hostLog) -and (Select-String -Path $hostLog -Pattern 'READY_FOR_EXTRA' -Quiet)) { break }
    Start-Sleep 1
}
$all += Start-Peer 'charlie' @('--role','full','--name','Charlie')
Start-Sleep 1
$all += Start-Peer 'delta' @('--role','oldver','--name','Delta','--net-version','0.0.1')
$all | Wait-Process -Timeout 300 -ErrorAction SilentlyContinue
$lines = Get-ChildItem $logs -File | Where-Object Extension -In '.log','.err' | Get-Content | Select-String 'PASS|FAIL|NET_|Failures|SCRIPT ERROR'
$lines | ForEach-Object { $_.Line }
$fails = ($lines | Where-Object { $_.Line -cmatch '\bFAIL\b|SCRIPT ERROR|Failures: [1-9]' }).Count
$passes = ($lines | Where-Object { $_.Line -match 'PASS' }).Count
Write-Output "NET CHECKS lag $Lag ms: $passes passed, $fails failed (logs in $logs)"
if ($fails) { exit 1 }

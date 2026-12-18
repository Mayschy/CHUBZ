# v0.0.14 online co-op flight checks on Windows: same scenario as run_net_flight_checks.sh.
# Usage: tools/run_net_flight_checks.ps1 -Godot C:\path\Godot_v4.8-stable_win64_console.exe [-Lag 150] [-Port 7850] [-NoSolo]
param(
    [string]$Godot = $env:GODOT_BIN,
    [int]$Lag = 0,
    [int]$Port = 7850,
    [int[]]$Runs = @(2, 3),
    [switch]$NoSolo
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Godot) { $Godot = 'godot' }
$logs = Join-Path $root ".godot/checks/net-flight-$Lag"
if (Test-Path $logs) { Remove-Item -Recurse -Force $logs }
New-Item -ItemType Directory -Force -Path (Join-Path $logs 'data') | Out-Null
$env:APPDATA = Join-Path $logs 'data'
function Start-Peer([string]$Name, [int]$RunPort, [string[]]$Extra) {
    $arguments = @('--headless','--path',$root,'--script','res://tools/check_net_flight.gd','--','--port',"$RunPort",'--net-lag',"$Lag") + $Extra
    Start-Process -FilePath $Godot -ArgumentList $arguments -NoNewWindow -PassThru `
        -RedirectStandardOutput (Join-Path $logs "$Name.log") -RedirectStandardError (Join-Path $logs "$Name.err")
}
foreach ($players in $Runs) {
    $runPort = $Port + $players - 2
    $all = @()
    $all += Start-Peer "p$players-host" $runPort @('--role','host','--players',"$players")
    Start-Sleep 3
    $all += Start-Peer "p$players-alfa" $runPort @('--role','client','--name','Alfa')
    if ($players -ge 3) { $all += Start-Peer "p$players-bravo" $runPort @('--role','client','--name','Bravo') }
    $all | Wait-Process -Timeout 300 -ErrorAction SilentlyContinue
    $all | Where-Object { -not $_.HasExited } | Stop-Process -Force -ErrorAction SilentlyContinue
}
if (-not $NoSolo) {
    foreach ($check in @('check_prototype','check_boarding')) {
        $log = Join-Path $logs "solo-$check.log"
        $p = Start-Process -FilePath $Godot -ArgumentList @('--headless','--path',$root,'--script',"res://tools/$check.gd") `
            -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError (Join-Path $logs "solo-$check.err")
        $p | Wait-Process -Timeout 240 -ErrorAction SilentlyContinue
        $ok = $p.HasExited -and $p.ExitCode -eq 0 -and -not (Select-String -Path $log -Pattern 'SCRIPT ERROR' -Quiet)
        Add-Content $log ($(if ($ok) { "[solo] PASS $check" } else { "[solo] FAIL $check" }))
    }
}
$lines = Get-ChildItem $logs -Filter *.log | Get-Content | Select-String '\] PASS|\] FAIL|\] SKIP|^  [A-Za-z]|SCRIPT ERROR|Failures'
$lines | ForEach-Object { $_.Line }
$passes = ($lines | Where-Object { $_.Line -match '\] PASS' }).Count
$fails = ($lines | Where-Object { $_.Line -match '\] FAIL\b|SCRIPT ERROR' }).Count
$skips = ($lines | Where-Object { $_.Line -match '\] SKIP' }).Count
Write-Output "NET FLIGHT CHECKS: $passes passed, $fails failed, $skips skipped (lag $Lag ms, logs in $logs)"
if ($fails) { exit 1 }

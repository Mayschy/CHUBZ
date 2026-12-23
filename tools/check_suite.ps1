# Shared by the fast and pre-tag runners. Use an isolated user:// profile.
function Invoke-ChubzSuite {
    param([string]$Godot, [string]$Executable, [switch]$Long)
    $ErrorActionPreference = 'Stop'
    $root = Split-Path -Parent $PSScriptRoot
    if (!$Godot) {
        $Godot = 'godot'
        if (!(Get-Command godot -ErrorAction SilentlyContinue)) {
            $Godot = Join-Path $HOME 'Downloads/Godot_v4.8-stable_win64.exe/Godot_v4.8-stable_win64_console.exe'
        }
    }
    $engine = (Get-Command $Godot -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    if ($Long) { $Executable = (Resolve-Path -LiteralPath $Executable).Path }
    $suite = if ($Long) { 'tag' } else { 'fast' }
    $logs = Join-Path $root ".godot/checks/$suite"
    New-Item -ItemType Directory -Force -Path $logs | Out-Null
    $oldData = $env:APPDATA
    $oldXdg = $env:XDG_DATA_HOME
    $timer = [Diagnostics.Stopwatch]::StartNew()
    function Invoke-ChubzCheck([string]$Name, [int]$Fps, [string]$Marker) {
        $log = Join-Path $logs "$Name.log"
        $start = $timer.Elapsed.TotalSeconds
        $program = $engine
        $arguments = @('--headless','--log-file',"`"$log`"")
        if ($Name -eq 'verify-return') {
            $program = $Executable
            $arguments += '--fixed-fps','10','--','--verify-return','--verify-orbiter'
        } elseif ($Name -eq 'import') {
            $arguments += '--path',"`"$root`"",'--editor','--import'
        } else {
            $arguments += '--path',"`"$root`""
            # Fps 0: real time (v22 cockpit_jitter measures frames against ticks).
            if ($Fps -gt 0) { $arguments += '--fixed-fps',"$Fps" }
            $arguments += '--script',"res://tools/check_$Name.gd"
        }
        Write-Host "Running $Name ($log)"
        [IO.File]::WriteAllText($log, '')
        $info = [Diagnostics.ProcessStartInfo]::new($program, ($arguments -join ' '))
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $process = [Diagnostics.Process]::Start($info)
        $limit = if ($Long) { 600 } else { 180 - $start }
        if (!$process.WaitForExit([Math]::Max(1, [int]($limit*1000)))) {
            if ($PSVersionTable.PSVersion.Major -ge 7) { $process.Kill($true) }
            else { $process.Kill() }
            throw "$Name timed out"
        }
        $lines = Get-Content -LiteralPath $log
        $errors = $lines -match '^(SCRIPT ERROR|FAIL |ERROR: (?!Parameter "material" is null\.))'
        if ($process.ExitCode -ne 0 -or $errors -or !($lines -match $Marker) -or
            ($Name -eq 'verify-return' -and !($lines -match '^CHUBZ RETURN PASS'))) {
            $errors | Select-Object -First 4 | Write-Host
            throw "$Name failed (exit $($process.ExitCode)), see $log"
        }
        Write-Host ('PASS {0} {1:N1}s' -f $Name,($timer.Elapsed.TotalSeconds-$start))
    }
    try {
        $env:APPDATA = $logs
        $env:XDG_DATA_HOME = $logs
        if (!(Test-Path "$root/.godot/global_script_class_cache.cfg")) {
            Invoke-ChubzCheck import 0 'Godot Engine'
        }
        if ($Long) {
            Invoke-ChubzCheck orbit 10 '^Jolt orbit '
            Invoke-ChubzCheck mission 10 '^stable true .*success true'
            Invoke-ChubzCheck verify-return 10 '^CHUBZ ORBITER PASS'
        } else {
            Invoke-ChubzCheck prototype 60 'Failures: 0'
            Invoke-ChubzCheck stages 60 'Failures 0'
            Invoke-ChubzCheck world 60 '^PASS radial coordinates'
            Invoke-ChubzCheck controls 60 '^PASS Rebase in flight'
            foreach ($name in 'boarding','landing','chute','hall','seats','passenger','touchdown','gimbal','booster','aero','jetpack','cargo','hangar','station','terrain_lock','flora','biomes','hop_fuel','warp','orders','supply','titan') {
                Invoke-ChubzCheck $name 60 'Failures: 0'
            }
            Invoke-ChubzCheck cockpit_jitter 0 'Failures: 0'
        }
        Write-Host "PASS $suite suite"
    } finally {
        Write-Host ('Elapsed {0:N1}s' -f $timer.Elapsed.TotalSeconds)
        $env:APPDATA = $oldData
        $env:XDG_DATA_HOME = $oldXdg
    }
}

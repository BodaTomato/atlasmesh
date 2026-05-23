<#
.SYNOPSIS
    Preflight.psm1 - System readiness checks for the QCAA installer.

    Invoke-PreflightChecks renders a green/red checklist and returns a
    structured result. Only missing Administrator rights or a missing/invalid
    config are hard failures; everything else (low disk, no internet, share
    offline) is a warning so offline / degraded installs remain possible.

    No external dependencies. Built-in cmdlets only.
#>

function Test-IsAdministrator {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($id)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Test-InternetConnectivity {
    param([string]$Target = '8.8.8.8', [int]$TimeoutMs = 2500)
    try {
        $ping = New-Object System.Net.NetworkInformation.Ping
        $reply = $ping.Send($Target, $TimeoutMs)
        return ($reply -and $reply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success)
    } catch {
        return $false
    }
}

function Get-FreeSpaceGb {
    param([string]$DriveLetter = 'C')
    try {
        $drive = Get-PSDrive -Name $DriveLetter -ErrorAction Stop
        if ($null -ne $drive.Free) {
            return [Math]::Round(($drive.Free / 1GB), 1)
        }
    } catch {}
    return -1
}

function New-CheckResult {
    param([string]$Name, [bool]$Passed, [string]$Detail, [string]$Severity = 'warn')
    return [pscustomobject]@{
        Name     = $Name
        Passed   = $Passed
        Detail   = $Detail
        Severity = $Severity   # 'hard' | 'warn' | 'info'
    }
}

function Write-CheckLine {
    param($Check)
    if ($Check.Passed) {
        Write-Status -Symbol (Get-Symbol 'check') -Color 'green' -Text "$($Check.Name): $($Check.Detail)"
    } elseif ($Check.Severity -eq 'hard') {
        Write-Status -Symbol (Get-Symbol 'cross') -Color 'red' -Text "$($Check.Name): $($Check.Detail)"
    } else {
        Write-Status -Symbol (Get-Symbol 'cross') -Color 'yellow' -Text "$($Check.Name): $($Check.Detail)"
    }
}

function Invoke-PreflightChecks {
    <#
    .SYNOPSIS Run and render preflight checks.
    .PARAMETER Config       Parsed config object (may be $null if it failed to load).
    .PARAMETER ConfigPath   Path the config was loaded from (for messages).
    .PARAMETER ConfigError  Error message if config failed to load (else $null).
    #>
    param(
        $Config,
        [string]$ConfigPath,
        [string]$ConfigError
    )

    $checks = @()

    Write-Host ''
    Write-Color '  Running preflight checks...' 'white'
    Write-Host ''

    # Administrator -------------------------------------------------------
    $isAdmin = Test-IsAdministrator
    $checks += New-CheckResult 'Administrator privileges' $isAdmin `
        ($(if ($isAdmin) { 'elevated' } else { 'NOT running as Administrator' })) 'hard'

    # OS version ----------------------------------------------------------
    $os = [System.Environment]::OSVersion.Version
    $osOk = ($os.Major -gt 10) -or ($os.Major -eq 10)
    $osName = ''
    try {
        $osName = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
    } catch {}
    if ([string]::IsNullOrWhiteSpace($osName)) { $osName = 'Windows' }
    $osDetail = if ($osOk) { "$osName ($($os.ToString())) - supported" } else { "$osName ($($os.ToString())) - below Windows 10 / Server 2016" }
    $checks += New-CheckResult 'Windows version' $osOk $osDetail 'warn'

    # PowerShell version --------------------------------------------------
    $psv = $PSVersionTable.PSVersion
    $psOk = ($psv.Major -gt 5) -or ($psv.Major -eq 5 -and $psv.Minor -ge 1)
    $checks += New-CheckResult 'PowerShell version' $psOk "$($psv.ToString())" 'warn'

    # Disk space ----------------------------------------------------------
    $sysDrive = 'C'
    if ($env:SystemDrive) { $sysDrive = $env:SystemDrive.TrimEnd(':') }
    $freeGb = Get-FreeSpaceGb -DriveLetter $sysDrive
    $diskOk = ($freeGb -ge 5 -or $freeGb -lt 0)
    $diskDetail = if ($freeGb -lt 0) { "free space on ${sysDrive}: unknown" } else { "free space on ${sysDrive}: $freeGb GB" }
    $checks += New-CheckResult 'Disk space' $diskOk $diskDetail 'warn'

    # Internet ------------------------------------------------------------
    $netOk = Test-InternetConnectivity
    $netDetail = if ($netOk) { '8.8.8.8 reachable' } else { '8.8.8.8 not reachable (offline installs only)' }
    $checks += New-CheckResult 'Internet connectivity' $netOk $netDetail 'warn'

    # Share path ----------------------------------------------------------
    $shareRoot = $null
    if ($Config -and $Config.settings) { $shareRoot = $Config.settings.shareRoot }
    if ($shareRoot) {
        $shareOk = $false
        try { $shareOk = Test-Path -LiteralPath $shareRoot -ErrorAction SilentlyContinue } catch {}
        $shareDetail = if ($shareOk) { "reachable: $shareRoot" } else { "NOT reachable: $shareRoot" }
        $checks += New-CheckResult 'Share path' $shareOk $shareDetail 'warn'
    } else {
        $checks += New-CheckResult 'Share path' $false 'share path not defined in config' 'warn'
    }

    # Config --------------------------------------------------------------
    if ($ConfigError) {
        $checks += New-CheckResult 'Config' $false "failed to load - $ConfigError" 'hard'
    } elseif ($Config) {
        $total = @($Config.agents).Count
        $enabled = @($Config.agents | Where-Object { $_.enabled }).Count
        $checks += New-CheckResult 'Config' $true "loaded: $total agents defined ($enabled enabled)" 'hard'
    } else {
        $checks += New-CheckResult 'Config' $false 'config not loaded' 'hard'
    }

    # Local staging -------------------------------------------------------
    $staging = 'C:\Windows\Temp\QCAA-Installer'
    if ($Config -and $Config.settings -and $Config.settings.localStagingPath) {
        $staging = $Config.settings.localStagingPath
    }
    $stageOk = $false
    $stageDetail = "writable: $staging"
    try {
        if (-not (Test-Path -LiteralPath $staging)) {
            New-Item -ItemType Directory -Path $staging -Force -ErrorAction Stop | Out-Null
        }
        $probe = Join-Path $staging ('.qcaa_write_test_' + [System.Guid]::NewGuid().ToString('N'))
        Set-Content -LiteralPath $probe -Value 'ok' -ErrorAction Stop
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        $stageOk = $true
    } catch {
        $stageDetail = "NOT writable: $staging ($($_.Exception.Message))"
    }
    $checks += New-CheckResult 'Local staging path' $stageOk $stageDetail 'warn'

    # Render --------------------------------------------------------------
    foreach ($c in $checks) { Write-CheckLine $c }
    Write-Host ''

    $hardFailed = @($checks | Where-Object { -not $_.Passed -and $_.Severity -eq 'hard' }).Count -gt 0
    $anyFailed  = @($checks | Where-Object { -not $_.Passed }).Count -gt 0

    if ($hardFailed) {
        Write-Color '  One or more critical checks FAILED (see red items above).' 'red'
    } elseif ($anyFailed) {
        Write-Color '  Some checks reported warnings (yellow). Review before continuing.' 'yellow'
    } else {
        Write-Color '  All checks passed.' 'green'
    }

    return [pscustomobject]@{
        Checks     = $checks
        HardFailed = $hardFailed
        AnyFailed  = $anyFailed
    }
}

Export-ModuleMember -Function `
    Invoke-PreflightChecks, Test-IsAdministrator, Test-InternetConnectivity, `
    Get-FreeSpaceGb

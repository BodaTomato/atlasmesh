<#
.SYNOPSIS
    Logging.psm1 - Transcript + structured JSON logging for the QCAA installer.

    Each run creates ./logs/yyyy-MM-dd_HH-mm-ss/ containing:
      run.log   - human-readable transcript (Start-Transcript)
      run.json  - structured machine log, one entry per agent

    No external dependencies. Built-in cmdlets only.
#>

$script:RunContext   = $null
$script:RunFolder    = $null
$script:JsonPath     = $null
$script:LogTxtPath   = $null
$script:Transcribing = $false

function Get-UtcStamp {
    return (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Start-RunLog {
    <# Begin a logged run. Returns the run folder path. #>
    param(
        [Parameter(Mandatory)] [string]$LogRoot,
        [Parameter(Mandatory)] [string]$Mode,
        [string[]]$SelectedAgents = @()
    )

    if (-not (Test-Path -LiteralPath $LogRoot)) {
        New-Item -ItemType Directory -Path $LogRoot -Force | Out-Null
    }

    $runId = (Get-Date).ToString('yyyy-MM-dd_HH-mm-ss')
    $script:RunFolder = Join-Path $LogRoot $runId
    if (-not (Test-Path -LiteralPath $script:RunFolder)) {
        New-Item -ItemType Directory -Path $script:RunFolder -Force | Out-Null
    }

    $script:LogTxtPath = Join-Path $script:RunFolder 'run.log'
    $script:JsonPath   = Join-Path $script:RunFolder 'run.json'

    $operator = '(unknown)'
    try { $operator = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name } catch {}
    $hostName = $env:COMPUTERNAME
    if (-not $hostName) { try { $hostName = [System.Net.Dns]::GetHostName() } catch { $hostName = 'unknown' } }

    $script:RunContext = [ordered]@{
        runId          = $runId
        startTime      = Get-UtcStamp
        endTime        = $null
        operator       = $operator
        hostname       = $hostName
        osVersion      = [System.Environment]::OSVersion.Version.ToString()
        mode           = $Mode
        selectedAgents = @($SelectedAgents)
        results        = @()
        summary        = [ordered]@{
            total                = 0
            succeeded            = 0
            skipped              = 0
            failed               = 0
            totalDurationSeconds = 0
        }
    }

    try {
        Start-Transcript -Path $script:LogTxtPath -Force -ErrorAction Stop | Out-Null
        $script:Transcribing = $true
    } catch {
        $script:Transcribing = $false
    }

    Write-LogInfo "Run started: $runId  (mode: $Mode)"
    Write-LogInfo "Operator: $operator   Host: $hostName"
    return $script:RunFolder
}

function Get-RunFolder { return $script:RunFolder }

function Test-RunActive { return ($null -ne $script:RunContext) }

function Write-LogLine {
    param([string]$Level, [string]$Message)
    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $line = '[{0}] [{1}] {2}' -f $ts, $Level, $Message
    # Console output is captured by the transcript when active.
    Write-Host $line
    # Always keep a clean (ANSI-free) copy in the run log even if transcript failed.
    if (-not $script:Transcribing -and $script:LogTxtPath) {
        try { Add-Content -LiteralPath $script:LogTxtPath -Value $line -Encoding UTF8 } catch {}
    }
}

function Write-LogInfo  { param([string]$Message) Write-LogLine 'INFO'  $Message }
function Write-LogWarn  { param([string]$Message) Write-LogLine 'WARN'  $Message }
function Write-LogError { param([string]$Message) Write-LogLine 'ERROR' $Message }

function Write-AgentResult {
    <# Append one agent result to the structured run log. Accepts a hashtable
       or PSCustomObject with the per-agent fields described in the spec. #>
    param([Parameter(Mandatory)] $Result)

    if (-not $script:RunContext) { return }

    $entry = [ordered]@{
        id                = $Result.id
        name              = $Result.name
        startTime         = $Result.startTime
        endTime           = $Result.endTime
        durationSeconds   = [int]$Result.durationSeconds
        preCheckResult    = $Result.preCheckResult
        stagingResult     = $Result.stagingResult
        installerExitCode = $Result.installerExitCode
        postCheckResult   = $Result.postCheckResult
        status            = $Result.status
        errorMessage      = $Result.errorMessage
    }
    $script:RunContext.results += , $entry
}

function Stop-RunLog {
    <# Finalise the run: compute summary, write run.json, stop transcript. #>
    param([int]$TotalDurationSeconds = -1)

    if (-not $script:RunContext) { return $null }

    $script:RunContext.endTime = Get-UtcStamp

    $total = $script:RunContext.results.Count
    $succeeded = @($script:RunContext.results | Where-Object { $_.status -eq 'SUCCESS' }).Count
    $skipped   = @($script:RunContext.results | Where-Object { $_.status -eq 'SKIPPED' }).Count
    $failed    = @($script:RunContext.results | Where-Object { $_.status -eq 'FAILED' -or $_.status -eq 'TIMEOUT' }).Count

    $dur = $TotalDurationSeconds
    if ($dur -lt 0) {
        $dur = 0
        foreach ($res in $script:RunContext.results) { $dur += [int]$res.durationSeconds }
    }

    $script:RunContext.summary.total                = $total
    $script:RunContext.summary.succeeded            = $succeeded
    $script:RunContext.summary.skipped              = $skipped
    $script:RunContext.summary.failed               = $failed
    $script:RunContext.summary.totalDurationSeconds = $dur

    try {
        $json = $script:RunContext | ConvertTo-Json -Depth 10
        Set-Content -LiteralPath $script:JsonPath -Value $json -Encoding UTF8
    } catch {
        Write-LogError "Failed to write run.json: $($_.Exception.Message)"
    }

    if ($script:Transcribing) {
        try { Stop-Transcript | Out-Null } catch {}
        $script:Transcribing = $false
    }

    $folder = $script:RunFolder
    $ctx = $script:RunContext
    $script:RunContext = $null
    return [pscustomobject]@{ RunFolder = $folder; Context = $ctx }
}

function Set-RunMode {
    param([string]$Mode, [string[]]$SelectedAgents)
    if ($script:RunContext) {
        $script:RunContext.mode = $Mode
        if ($PSBoundParameters.ContainsKey('SelectedAgents')) {
            $script:RunContext.selectedAgents = @($SelectedAgents)
        }
    }
}

function Remove-OldLogs {
    <# Delete run folders older than RetentionDays. #>
    param(
        [Parameter(Mandatory)] [string]$LogRoot,
        [int]$RetentionDays = 30
    )
    if ($RetentionDays -le 0) { return }
    if (-not (Test-Path -LiteralPath $LogRoot)) { return }
    $cutoff = (Get-Date).AddDays(-$RetentionDays)
    try {
        Get-ChildItem -LiteralPath $LogRoot -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $cutoff } |
            ForEach-Object {
                try { Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction Stop }
                catch { }
            }
    } catch {}
}

function Get-LogRuns {
    <# Return a list of past runs (newest first) with parsed summary info. #>
    param([Parameter(Mandatory)] [string]$LogRoot)

    $runs = @()
    if (-not (Test-Path -LiteralPath $LogRoot)) { return $runs }

    $dirs = Get-ChildItem -LiteralPath $LogRoot -Directory -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending
    foreach ($d in $dirs) {
        $jsonPath = Join-Path $d.FullName 'run.json'
        $logPath  = Join-Path $d.FullName 'run.log'
        $mode = '(in progress / no summary)'
        $outcome = ''
        if (Test-Path -LiteralPath $jsonPath) {
            try {
                $obj = Get-Content -LiteralPath $jsonPath -Raw -Encoding UTF8 | ConvertFrom-Json
                $mode = $obj.mode
                if ($obj.summary) {
                    $outcome = '{0}/{1} succeeded' -f $obj.summary.succeeded, $obj.summary.total
                }
            } catch {}
        }
        $runs += [pscustomobject]@{
            Name     = $d.Name
            Folder   = $d.FullName
            LogPath  = $logPath
            JsonPath = $jsonPath
            Mode     = $mode
            Outcome  = $outcome
        }
    }
    return $runs
}

Export-ModuleMember -Function `
    Start-RunLog, Stop-RunLog, Write-LogInfo, Write-LogWarn, Write-LogError, `
    Write-AgentResult, Remove-OldLogs, Get-LogRuns, Get-RunFolder, `
    Get-UtcStamp, Set-RunMode, Test-RunActive

<#
.SYNOPSIS
    Installer.psm1 - The install engine for the QCAA Agent Installer.

    Install-Agent runs a single agent end-to-end (pre-check -> stage -> run ->
    post-check) and returns a structured result. Each installer runs in a
    child process with output captured, a timeout enforced, and the child PID
    tracked so it can be killed cleanly on Ctrl+C.

    Depends (at runtime, via globally imported modules) on UI.psm1, Verify.psm1
    and Logging.psm1.

    No external dependencies. Built-in cmdlets only.
#>

$script:ActiveProcesses = New-Object System.Collections.Generic.List[int]

# --------------------------------------------------------------------------
# Child-process tracking (for clean Ctrl+C shutdown)
# --------------------------------------------------------------------------

function Register-ActiveProcess { param([int]$ProcessId) [void]$script:ActiveProcesses.Add($ProcessId) }
function Unregister-ActiveProcess { param([int]$ProcessId) [void]$script:ActiveProcesses.Remove($ProcessId) }

function Stop-ActiveInstallers {
    <# Kill any installer child processes still tracked (called on abort/exit). #>
    foreach ($procId in @($script:ActiveProcesses)) {
        try {
            $p = Get-Process -Id $procId -ErrorAction SilentlyContinue
            if ($p) { $p.Kill() }
        } catch {}
    }
    $script:ActiveProcesses.Clear()
}

# --------------------------------------------------------------------------
# Helpers
# --------------------------------------------------------------------------

function Format-Duration {
    param([int]$Seconds)
    if ($Seconds -lt 0) { return '-' }
    if ($Seconds -lt 60) { return "${Seconds}s" }
    $m = [int]([Math]::Floor($Seconds / 60))
    $s = $Seconds % 60
    return "${m}m ${s}s"
}

function Get-InputPlain {
    param($Value)
    if ($Value -is [System.Security.SecureString]) { return (Unprotect-SecureText $Value) }
    return [string]$Value
}

function Resolve-Arguments {
    <# Replace ##NAME## tokens in an argument string with input values.
       When -Redact, values are replaced with **** so the result is safe to log. #>
    param([string]$Arguments, [hashtable]$Inputs, [switch]$Redact)
    $out = [string]$Arguments
    if ($Inputs) {
        foreach ($k in $Inputs.Keys) {
            $val = if ($Redact) { '****' } else { (Get-InputPlain $Inputs[$k]) }
            $out = $out.Replace("##$k##", $val)
        }
    }
    return $out
}

function Get-PowerShellParamString {
    <# Build "-KEY ""value""" named-parameter string from inputs (for wrapper scripts). #>
    param([hashtable]$Inputs, [switch]$Redact)
    $parts = @()
    if ($Inputs) {
        foreach ($k in $Inputs.Keys) {
            $val = if ($Redact) { '****' } else { (Get-InputPlain $Inputs[$k]) }
            $parts += ('-{0} "{1}"' -f $k, $val)
        }
    }
    return ($parts -join ' ')
}

function Get-MsiExitMessage {
    param([int]$Code)
    switch ($Code) {
        0     { 'success' }
        1602  { 'user cancelled installation (1602)' }
        1603  { 'fatal error during installation (1603)' }
        1605  { 'product is not installed (1605)' }
        1618  { 'another installation is already in progress (1618)' }
        1619  { 'installation package could not be opened (1619)' }
        1620  { 'installation package is invalid (1620)' }
        1625  { 'installation forbidden by system policy (1625)' }
        1638  { 'another version of this product is already installed (1638)' }
        1641  { 'reboot initiated (1641)' }
        3010  { 'success - reboot required (3010)' }
        default { "exit code $Code" }
    }
}

function Get-TypeLabel {
    param([string]$Type)
    switch (([string]$Type).ToLower()) {
        'powershell' { 'PowerShell script' }
        'msi'        { 'MSI package' }
        'exe'        { 'EXE installer' }
        default      { $Type }
    }
}

function Get-AgentInstallerPaths {
    <# Compute share source dir, source installer path and local staging dir. #>
    param($Agent, [string]$ShareRoot, [string]$StagingPath)
    $folder = ([string]$Agent.folderPath) -replace '/', '\'
    $srcDir = Join-Path $ShareRoot $folder
    $srcInstaller = Join-Path $srcDir ([string]$Agent.installerName)
    $leaf = ($folder -split '\\') | Where-Object { $_ } | Select-Object -Last 1
    if (-not $leaf) { $leaf = [string]$Agent.id }
    $destDir = Join-Path $StagingPath $leaf
    return [pscustomobject]@{
        SourceDir       = $srcDir
        SourceInstaller = $srcInstaller
        DestDir         = $destDir
        DestInstaller   = (Join-Path $destDir ([string]$Agent.installerName))
    }
}

# --------------------------------------------------------------------------
# Staging
# --------------------------------------------------------------------------

function Copy-AgentToStaging {
    <# Copy an agent's installer folder from the share to the local staging path.
       Returns @{ Ok; Path; SizeMb; Error; DestDir }. #>
    param(
        [Parameter(Mandatory)] $Agent,
        [Parameter(Mandatory)] [string]$ShareRoot,
        [Parameter(Mandatory)] [string]$StagingPath
    )
    $paths = Get-AgentInstallerPaths -Agent $Agent -ShareRoot $ShareRoot -StagingPath $StagingPath

    if (-not (Test-Path -LiteralPath $paths.SourceDir)) {
        return @{ Ok = $false; Path = $null; SizeMb = 0; Error = "source folder not found: $($paths.SourceDir)"; DestDir = $paths.DestDir }
    }
    try {
        if (Test-Path -LiteralPath $paths.DestDir) {
            Remove-Item -LiteralPath $paths.DestDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        New-Item -ItemType Directory -Path $paths.DestDir -Force -ErrorAction Stop | Out-Null
        Copy-Item -Path (Join-Path $paths.SourceDir '*') -Destination $paths.DestDir -Recurse -Force -ErrorAction Stop
        $sum = (Get-ChildItem -LiteralPath $paths.DestDir -Recurse -File -ErrorAction SilentlyContinue |
                Measure-Object -Property Length -Sum).Sum
        $sizeMb = if ($sum) { [Math]::Round(($sum / 1MB), 1) } else { 0 }
        return @{ Ok = $true; Path = $paths.DestInstaller; SizeMb = $sizeMb; Error = $null; DestDir = $paths.DestDir }
    } catch {
        return @{ Ok = $false; Path = $null; SizeMb = 0; Error = $_.Exception.Message; DestDir = $paths.DestDir }
    }
}

# --------------------------------------------------------------------------
# Child-process runner (timeout + capture + inline elapsed)
# --------------------------------------------------------------------------

function Invoke-ChildProcess {
    <# Start a process, show inline elapsed time, enforce timeout, capture output.
       Returns @{ ExitCode; TimedOut; StdOut; StdErr; Error }. #>
    param(
        [Parameter(Mandatory)] [string]$FilePath,
        [string]$Arguments = '',
        [int]$TimeoutSeconds = 600,
        [string]$WorkingDirectory,
        [Parameter(Mandatory)] [string]$LogFolder,
        [Parameter(Mandatory)] [string]$Tag
    )

    $stdoutFile = Join-Path $LogFolder ("{0}.out.log" -f $Tag)
    $stderrFile = Join-Path $LogFolder ("{0}.err.log" -f $Tag)

    $spArgs = @{
        FilePath               = $FilePath
        PassThru               = $true
        NoNewWindow            = $true
        RedirectStandardOutput = $stdoutFile
        RedirectStandardError  = $stderrFile
    }
    if (-not [string]::IsNullOrWhiteSpace($Arguments)) { $spArgs['ArgumentList'] = $Arguments }
    if ($WorkingDirectory -and (Test-Path -LiteralPath $WorkingDirectory)) { $spArgs['WorkingDirectory'] = $WorkingDirectory }

    $proc = $null
    try {
        $proc = Start-Process @spArgs
    } catch {
        return @{ ExitCode = $null; TimedOut = $false; StdOut = ''; StdErr = ''; Error = "failed to start process: $($_.Exception.Message)" }
    }

    Register-ActiveProcess -ProcessId $proc.Id
    $start = Get-Date
    $timedOut = $false
    try {
        while (-not $proc.HasExited) {
            Start-Sleep -Milliseconds 1000
            $elapsed = [int]((Get-Date) - $start).TotalSeconds
            Write-Progress-Inline -Label 'Running installer...' -Elapsed $elapsed
            if ($TimeoutSeconds -gt 0 -and $elapsed -ge $TimeoutSeconds) { $timedOut = $true; break }
        }
        if ($timedOut) {
            try { $proc.Kill() } catch {}
            try { [void]$proc.WaitForExit(5000) } catch {}
        }
    } finally {
        Unregister-ActiveProcess -ProcessId $proc.Id
    }

    # Clear the inline progress line.
    Write-Host ("`r" + (' ' * 78) + "`r") -NoNewline

    $exitCode = $null
    if (-not $timedOut) {
        try { $exitCode = $proc.ExitCode } catch { $exitCode = $null }
    }

    $stdout = ''
    $stderr = ''
    try { if (Test-Path -LiteralPath $stdoutFile) { $stdout = (Get-Content -LiteralPath $stdoutFile -Raw -ErrorAction SilentlyContinue) } } catch {}
    try { if (Test-Path -LiteralPath $stderrFile) { $stderr = (Get-Content -LiteralPath $stderrFile -Raw -ErrorAction SilentlyContinue) } } catch {}

    return @{ ExitCode = $exitCode; TimedOut = $timedOut; StdOut = $stdout; StdErr = $stderr; Error = $null }
}

# --------------------------------------------------------------------------
# Type-specific handlers
# --------------------------------------------------------------------------

function Invoke-MsiInstaller {
    param($Agent, [string]$InstallerPath, [hashtable]$Inputs, [int]$TimeoutSeconds, [string]$LogFolder, [string]$WorkingDirectory)
    $resolved = Resolve-Arguments -Arguments ([string]$Agent.arguments) -Inputs $Inputs
    $redacted = Resolve-Arguments -Arguments ([string]$Agent.arguments) -Inputs $Inputs -Redact
    $msiLog = Join-Path $LogFolder ("msi_{0}.log" -f $Agent.id)
    $arguments = '/i "{0}" {1} /norestart /L*v "{2}"' -f $InstallerPath, $resolved, $msiLog
    Write-LogInfo ("msiexec /i `"$InstallerPath`" $redacted /norestart")
    return (Invoke-ChildProcess -FilePath 'msiexec.exe' -Arguments $arguments -TimeoutSeconds $TimeoutSeconds -WorkingDirectory $WorkingDirectory -LogFolder $LogFolder -Tag $Agent.id)
}

function Invoke-ExeInstaller {
    param($Agent, [string]$InstallerPath, [hashtable]$Inputs, [int]$TimeoutSeconds, [string]$LogFolder, [string]$WorkingDirectory)
    $resolved = Resolve-Arguments -Arguments ([string]$Agent.arguments) -Inputs $Inputs
    $redacted = Resolve-Arguments -Arguments ([string]$Agent.arguments) -Inputs $Inputs -Redact
    Write-LogInfo ("`"$InstallerPath`" $redacted")
    return (Invoke-ChildProcess -FilePath $InstallerPath -Arguments $resolved -TimeoutSeconds $TimeoutSeconds -WorkingDirectory $WorkingDirectory -LogFolder $LogFolder -Tag $Agent.id)
}

function Invoke-PowerShellInstaller {
    param($Agent, [string]$InstallerPath, [hashtable]$Inputs, [int]$TimeoutSeconds, [string]$LogFolder, [string]$WorkingDirectory)
    $params   = Get-PowerShellParamString -Inputs $Inputs
    $redacted = Get-PowerShellParamString -Inputs $Inputs -Redact
    $extra    = Resolve-Arguments -Arguments ([string]$Agent.arguments) -Inputs $Inputs
    $arguments = '-ExecutionPolicy Bypass -NoProfile -File "{0}" {1} {2}' -f $InstallerPath, $params, $extra
    Write-LogInfo ("powershell.exe -ExecutionPolicy Bypass -NoProfile -File `"$InstallerPath`" $redacted")
    return (Invoke-ChildProcess -FilePath 'powershell.exe' -Arguments $arguments -TimeoutSeconds $TimeoutSeconds -WorkingDirectory $WorkingDirectory -LogFolder $LogFolder -Tag $Agent.id)
}

# --------------------------------------------------------------------------
# Orchestration
# --------------------------------------------------------------------------

function Install-Agent {
    <#
    .SYNOPSIS Install a single agent end-to-end, rendering a live status block.
    .OUTPUTS  Structured result object (also recorded via Write-AgentResult).
    #>
    param(
        [Parameter(Mandatory)] $Agent,
        [hashtable]$Inputs = @{},
        [Parameter(Mandatory)] [string]$ShareRoot,
        [Parameter(Mandatory)] [string]$StagingPath,
        [bool]$CopyToLocal = $true,
        [Parameter(Mandatory)] [string]$LogFolder,
        [int]$Index = 1,
        [int]$Total = 1
    )

    $startTime = Get-Date
    $startStamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')

    $timeout = 600
    if ($Agent.timeoutSeconds) { $timeout = [int]$Agent.timeoutSeconds }

    $paths = Get-AgentInstallerPaths -Agent $Agent -ShareRoot $ShareRoot -StagingPath $StagingPath

    $result = [ordered]@{
        id                = [string]$Agent.id
        name              = [string]$Agent.name
        startTime         = $startStamp
        endTime           = $null
        durationSeconds   = 0
        preCheckResult    = 'unknown'
        stagingResult     = 'n/a'
        installerExitCode = $null
        postCheckResult   = 'not_run'
        status            = 'FAILED'
        errorMessage      = $null
        VerifyText        = ''
        DurationText      = '-'
        RebootRequired    = [bool]$Agent.requiresReboot
    }

    # --- Status block header ---
    $rule = ([string][char]0x2500 * 80)
    Write-Host ''
    Write-Color "  $rule" 'gray'
    Write-Color ("  [$Index/$Total]  Installing $($Agent.name)") 'cyan'
    Write-Color "  $rule" 'gray'
    Write-Host ''
    Write-Color ("    Source:       " + $paths.SourceInstaller) 'gray'
    if ($CopyToLocal) { Write-Color ("    Local stage:  " + $paths.DestDir) 'gray' }
    Write-Color ("    Type:         " + (Get-TypeLabel $Agent.installerType)) 'gray'
    Write-Color ("    Timeout:      ${timeout}s") 'gray'
    Write-Host ''

    Write-LogInfo "[$Index/$Total] Installing $($Agent.name) (id: $($Agent.id))"

    try {
        # --- Pre-check ---
        $pre = Test-AgentInstalled -Agent $Agent
        if ($pre.Installed) {
            $result.preCheckResult = 'already_installed'
            $result.postCheckResult = 'skipped'
            $result.status = 'SKIPPED'
            $result.VerifyText = 'already present'
            Write-Status -Symbol (Get-Symbol 'skip') -Color 'gray' -Text "Pre-check: already installed ($($pre.Detail))" -Indent 4
            Write-Host ''
            Write-Color "    Status: SKIPPED  (already installed)" 'gray'
            Write-LogInfo "SKIPPED $($Agent.id): already installed ($($pre.Detail))"
            return (Complete-AgentResult $result $startTime)
        }
        $result.preCheckResult = if ($Agent.verify -and $Agent.verify.method) { 'not_installed' } else { 'unknown' }
        Write-Status -Symbol (Get-Symbol 'check') -Color 'green' -Text 'Pre-check: not currently installed' -Indent 4

        # --- Determine installer path (stage or run from share) ---
        $installerPath = $paths.SourceInstaller
        $workingDir = $paths.SourceDir
        if ($CopyToLocal) {
            $copy = Copy-AgentToStaging -Agent $Agent -ShareRoot $ShareRoot -StagingPath $StagingPath
            if (-not $copy.Ok) {
                $result.stagingResult = 'failed'
                $result.status = 'FAILED'
                $result.errorMessage = "Staging failed: $($copy.Error)"
                $result.VerifyText = 'staging failed'
                Write-Status -Symbol (Get-Symbol 'cross') -Color 'red' -Text "Staging files failed: $($copy.Error)" -Indent 4
                Write-Host ''
                Write-Color "    Status: FAILED  ($($result.errorMessage))" 'red'
                Write-LogError "FAILED $($Agent.id): $($result.errorMessage)"
                return (Complete-AgentResult $result $startTime)
            }
            $result.stagingResult = 'ok'
            $installerPath = $copy.Path
            $workingDir = $copy.DestDir
            Write-Status -Symbol (Get-Symbol 'check') -Color 'green' -Text ("Staging files to local disk    ($($copy.SizeMb) MB copied)") -Indent 4
        } else {
            $result.stagingResult = 'skipped'
        }

        # --- Installer must exist ---
        if (-not (Test-Path -LiteralPath $installerPath)) {
            $result.status = 'FAILED'
            $result.errorMessage = "Installer not found: $installerPath"
            $result.VerifyText = 'installer missing'
            Write-Status -Symbol (Get-Symbol 'cross') -Color 'red' -Text "Installer not found: $installerPath" -Indent 4
            Write-Host ''
            Write-Color "    Status: FAILED  ($($result.errorMessage))" 'red'
            Write-LogError "FAILED $($Agent.id): $($result.errorMessage)"
            return (Complete-AgentResult $result $startTime)
        }

        # --- Run installer ---
        $type = ([string]$Agent.installerType).ToLower()
        $run = $null
        switch ($type) {
            'msi'        { $run = Invoke-MsiInstaller        -Agent $Agent -InstallerPath $installerPath -Inputs $Inputs -TimeoutSeconds $timeout -LogFolder $LogFolder -WorkingDirectory $workingDir }
            'exe'        { $run = Invoke-ExeInstaller        -Agent $Agent -InstallerPath $installerPath -Inputs $Inputs -TimeoutSeconds $timeout -LogFolder $LogFolder -WorkingDirectory $workingDir }
            'powershell' { $run = Invoke-PowerShellInstaller -Agent $Agent -InstallerPath $installerPath -Inputs $Inputs -TimeoutSeconds $timeout -LogFolder $LogFolder -WorkingDirectory $workingDir }
            default {
                $result.status = 'FAILED'
                $result.errorMessage = "Unknown installerType '$($Agent.installerType)'"
                Write-Status -Symbol (Get-Symbol 'cross') -Color 'red' -Text $result.errorMessage -Indent 4
                Write-Host ''
                Write-Color "    Status: FAILED  ($($result.errorMessage))" 'red'
                Write-LogError "FAILED $($Agent.id): $($result.errorMessage)"
                return (Complete-AgentResult $result $startTime)
            }
        }

        if ($run.Error) {
            $result.status = 'FAILED'
            $result.errorMessage = $run.Error
            Write-Status -Symbol (Get-Symbol 'cross') -Color 'red' -Text "Installer error: $($run.Error)" -Indent 4
            Write-Host ''
            Write-Color "    Status: FAILED  ($($run.Error))" 'red'
            Write-LogError "FAILED $($Agent.id): $($run.Error)"
            return (Complete-AgentResult $result $startTime)
        }

        # --- Timeout ---
        if ($run.TimedOut) {
            $result.status = 'TIMEOUT'
            $result.installerExitCode = $null
            $result.errorMessage = "Installer exceeded timeout of ${timeout}s and was terminated."
            $result.VerifyText = 'timed out'
            Write-Status -Symbol (Get-Symbol 'cross') -Color 'yellow' -Text "Installer timed out after ${timeout}s - process killed" -Indent 4
            Write-Host ''
            Write-Color "    Status: TIMEOUT  (took ${timeout}s)" 'yellow'
            Write-LogWarn "TIMEOUT $($Agent.id): exceeded ${timeout}s"
            return (Complete-AgentResult $result $startTime)
        }

        $exit = $run.ExitCode
        $result.installerExitCode = $exit
        $exitMsg = if ($type -eq 'msi') { Get-MsiExitMessage ([int]$exit) } else { "exit code $exit" }
        $successCodes = @(0, 3010, 1641)
        $exitOk = ($null -ne $exit) -and ($successCodes -contains [int]$exit)
        if ($exitOk) {
            Write-Status -Symbol (Get-Symbol 'check') -Color 'green' -Text "Exit code: $exit ($exitMsg)" -Indent 4
        } else {
            $shown = if ($null -eq $exit) { 'unknown' } else { "$exit ($exitMsg)" }
            Write-Status -Symbol (Get-Symbol 'cross') -Color 'red' -Text "Exit code: $shown" -Indent 4
        }
        if ([int]$exit -eq 3010 -or [int]$exit -eq 1641) { $result.RebootRequired = $true }

        # --- Post-check ---
        $hasVerify = ($Agent.verify -and $Agent.verify.method)
        if ($hasVerify) {
            $post = Test-AgentInstalled -Agent $Agent
            $result.VerifyText = $post.Detail
            if ($post.Installed) {
                $result.postCheckResult = 'verified'
                Write-Status -Symbol (Get-Symbol 'check') -Color 'green' -Text "Post-check: $($post.Detail)" -Indent 4
            } else {
                $result.postCheckResult = ('{0}_not_found' -f ([string]$Agent.verify.method).ToLower())
                Write-Status -Symbol (Get-Symbol 'cross') -Color 'red' -Text "Post-check: $($post.Detail)" -Indent 4
            }
        } else {
            $result.postCheckResult = 'skipped'
            $result.VerifyText = 'no verify method'
            Write-Status -Symbol (Get-Symbol 'check') -Color 'gray' -Text 'Post-check: skipped (no verify method defined)' -Indent 4
            Write-LogWarn "Agent $($Agent.id) has no verify method; verification skipped."
        }

        # --- Final status decision ---
        if (-not $exitOk) {
            $result.status = 'FAILED'
            $result.errorMessage = "Installer returned $exitMsg."
            if ($hasVerify -and $result.postCheckResult -ne 'verified') {
                $result.errorMessage += " Verification failed: $($result.VerifyText)."
            }
        } elseif ($hasVerify -and $result.postCheckResult -ne 'verified') {
            $result.status = 'FAILED'
            $result.errorMessage = "Installer reported $exitMsg but verification failed: $($result.VerifyText)."
        } else {
            $result.status = 'SUCCESS'
        }

        Write-Host ''
        $dur = [int]((Get-Date) - $startTime).TotalSeconds
        switch ($result.status) {
            'SUCCESS' {
                Write-Color "    Status: SUCCESS  (took $(Format-Duration $dur))" 'green'
                Write-LogInfo "SUCCESS $($Agent.id) in $(Format-Duration $dur)"
                if ($result.RebootRequired) { Write-Color "    NOTE: a reboot is required to complete installation." 'yellow' }
            }
            default {
                Write-Color "    Status: FAILED  ($($result.errorMessage))" 'red'
                Write-LogError "FAILED $($Agent.id): $($result.errorMessage)"
            }
        }
        return (Complete-AgentResult $result $startTime)

    } catch {
        $result.status = 'FAILED'
        $result.errorMessage = "Unexpected error: $($_.Exception.Message)"
        Write-Host ''
        Write-Color "    Status: FAILED  ($($result.errorMessage))" 'red'
        Write-LogError "FAILED $($Agent.id): $($result.errorMessage)"
        return (Complete-AgentResult $result $startTime)
    }
}

function Complete-AgentResult {
    param([Parameter(Mandatory)] $Result, [Parameter(Mandatory)] [datetime]$StartTime)
    $end = Get-Date
    $Result.endTime = $end.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    $Result.durationSeconds = [int]($end - $StartTime).TotalSeconds
    $Result.DurationText = Format-Duration ([int]$Result.durationSeconds)
    $obj = [pscustomobject]$Result
    try { Write-AgentResult -Result $obj } catch {}
    return $obj
}

Export-ModuleMember -Function `
    Install-Agent, Copy-AgentToStaging, Invoke-MsiInstaller, Invoke-ExeInstaller, `
    Invoke-PowerShellInstaller, Invoke-ChildProcess, Stop-ActiveInstallers, `
    Get-MsiExitMessage, Get-AgentInstallerPaths, Format-Duration, Resolve-Arguments, `
    Get-TypeLabel

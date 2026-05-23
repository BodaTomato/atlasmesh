<#
.SYNOPSIS
    QCAA Agent Installer - config-driven installer for QCAA Windows VMs.

.DESCRIPTION
    Self-elevating, ANSI-styled PowerShell tool that installs security,
    monitoring and asset-inventory agents from a shared SCCM folder. All agent
    definitions live in config.json; this script never hard-codes agent names.

    Launch via Launch-QCAA-Installer.bat (double-click). Works on Windows
    PowerShell 5.1+ and PowerShell 7. No external modules required.

.NOTES
    Qatar Civil Aviation Authority - System Support
#>

# ==========================================================================
# Constants
# ==========================================================================
$script:ScriptVersion = '1.0.0'
$script:BuildDate     = '2026-05-21'
$script:ScriptRoot    = $PSScriptRoot
$script:ModulePath    = Join-Path $script:ScriptRoot 'modules'
$script:ConfigPath    = Join-Path $script:ScriptRoot 'config.json'
$script:LogRoot       = Join-Path $script:ScriptRoot 'logs'
$script:Config        = $null

# ==========================================================================
# 1. Self-elevate to Administrator
# ==========================================================================
function Test-LocalAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($id)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

if (-not (Test-LocalAdmin)) {
    Write-Host 'Administrator privileges required. Requesting elevation...' -ForegroundColor Yellow
    try {
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList @(
            '-ExecutionPolicy', 'Bypass', '-NoProfile', '-File', ('"{0}"' -f $PSCommandPath)
        ) -ErrorAction Stop
    } catch {
        Write-Host 'Elevation was cancelled or failed. This tool must run as Administrator.' -ForegroundColor Red
    }
    exit
}

# ==========================================================================
# 2-4. Import modules + console setup
# ==========================================================================
$moduleOrder = @('UI', 'Logging', 'Verify', 'Config', 'Preflight', 'Installer')
try {
    foreach ($m in $moduleOrder) {
        $mp = Join-Path $script:ModulePath ("{0}.psm1" -f $m)
        if (-not (Test-Path -LiteralPath $mp)) { throw "Missing module: $mp" }
        Import-Module $mp -Force -DisableNameChecking -Global -ErrorAction Stop
    }
} catch {
    Write-Host "FATAL: failed to import modules. $($_.Exception.Message)" -ForegroundColor Red
    Read-Host 'Press Enter to exit' | Out-Null
    exit 1
}

Initialize-Console -Title ("QCAA Agent Installer v{0}" -f $script:ScriptVersion)

# ==========================================================================
# Bundle definitions (priority -> friendly label). Counts are dynamic.
# ==========================================================================
$script:BundleDefs = @(
    [pscustomobject]@{ Key = '1'; Priority = 'P1.A'; Label = 'QCAA Core Security' }
    [pscustomobject]@{ Key = '2'; Priority = 'P1.B'; Label = 'NCSA Mandatory' }
    [pscustomobject]@{ Key = '3'; Priority = 'P2';   Label = 'QCAA Standard' }
    [pscustomobject]@{ Key = '4'; Priority = 'P3';   Label = 'QCAA Optional' }
)

# ==========================================================================
# Small input helpers (non-masked) for management flows
# ==========================================================================
function Read-Field {
    param([string]$Prompt, [string]$Default = '', [switch]$AllowEmpty)
    $label = if ($Default -ne '') { "$Prompt [$Default]" } else { $Prompt }
    while ($true) {
        Write-Host -NoNewline "  ${label}: "
        $v = Read-Host
        if ([string]::IsNullOrWhiteSpace($v)) {
            if ($Default -ne '' -or $AllowEmpty) { return $Default }
            Write-Color '  A value is required.' 'yellow'
            continue
        }
        return $v.Trim()
    }
}

function Read-Choice {
    param([string]$Prompt, [string[]]$Choices, [string]$Default = '')
    $opts = $Choices -join ' / '
    while ($true) {
        $val = Read-Field -Prompt "$Prompt [$opts]" -Default $Default -AllowEmpty
        foreach ($c in $Choices) { if ($val -ieq $c) { return $c } }
        Write-Color "  Please choose one of: $opts" 'yellow'
    }
}

# ==========================================================================
# Agent selection helpers
# ==========================================================================
function Get-EnabledAgents {
    return @($script:Config.agents | Where-Object { $_.enabled })
}

function Get-AgentsByPriority {
    param([string]$Priority, [switch]$EnabledOnly)
    $set = @($script:Config.agents | Where-Object { [string]$_.priority -eq $Priority })
    if ($EnabledOnly) { $set = @($set | Where-Object { $_.enabled }) }
    return $set
}

function Get-OrderedAgents {
    <# All agents grouped by bundle priority order, for the custom-select screen. #>
    $ordered = @()
    foreach ($b in $script:BundleDefs) {
        $ordered += @($script:Config.agents | Where-Object { [string]$_.priority -eq $b.Priority })
    }
    # Append any agents whose priority is not in the known bundle list.
    $known = $script:BundleDefs.Priority
    $ordered += @($script:Config.agents | Where-Object { $known -notcontains [string]$_.priority })
    return $ordered
}

# ==========================================================================
# Main menu
# ==========================================================================
function Show-MainMenu {
    Clear-Screen
    Write-Banner -Version $script:ScriptVersion -Build $script:BuildDate

    $enabledCount = (Get-EnabledAgents).Count
    $lines = @('')
    $lines += '  Bundle Installations:'
    foreach ($b in $script:BundleDefs) {
        $n = (Get-AgentsByPriority -Priority $b.Priority -EnabledOnly).Count
        $lines += ('    [{0}]  Install {1,-4} bundle  - {2,-20} ({3} agents)' -f $b.Key, $b.Priority, $b.Label, $n)
    }
    $lines += ('    [5]  Install ALL enabled agents{0}({1} agents)' -f (' ' * 21), $enabledCount)
    $lines += ''
    $lines += '  Custom:'
    $lines += '    [6]  Select individual agents to install'
    $lines += '    [7]  Verify installation status (no install)'
    $lines += ''
    $lines += '  Tools:'
    $lines += '    [8]  Management / Settings'
    $lines += '    [9]  View logs'
    $lines += '    [0]  About / Help'
    $lines += ''
    $lines += '    [Q]  Quit'
    $lines += ''

    Write-Box -Title 'MAIN MENU' -Lines $lines
    Write-Host ''
    Write-Color ("  Share path: " + (Get-Setting -Config $script:Config -Name 'shareRoot' -Default '(not set)')) 'gray'
    Write-Color ("  Config:     " + $script:ConfigPath) 'gray'
    Write-Host ''
    return (Read-MenuSelection -ValidKeys @('1','2','3','4','5','6','7','8','9','0','Q'))
}

# ==========================================================================
# Inputs collection (upfront, masked, fail-fast on cancel)
# ==========================================================================
function Get-RequiredInputProps {
    param($Agent)
    if ($Agent.requiresInput) {
        return @($Agent.requiresInput.PSObject.Properties)
    }
    return @()
}

function Collect-AgentInputs {
    <# Prompt (masked) for every agent that declares requiresInput.
       Returns a hashtable id -> (hashtable placeholder -> SecureString),
       or $null if the operator declines. #>
    param([object[]]$Agents)

    $needing = @($Agents | Where-Object { (Get-RequiredInputProps $_).Count -gt 0 })
    $map = @{}
    if ($needing.Count -eq 0) { return $map }

    Write-Host ''
    Write-Color '  The following agents require input:' 'white'
    Write-Host ''
    if (-not (Confirm-YesNo 'Provide the required inputs now?' $true)) { return $null }
    Write-Host ''

    foreach ($a in $needing) {
        Write-Color ("  $($a.name):") 'cyan'
        $h = @{}
        foreach ($prop in (Get-RequiredInputProps $a)) {
            $sec = Read-MaskedInput ("      $($prop.Value): ")
            $h[$prop.Name] = $sec
        }
        $map[[string]$a.id] = $h
        Write-Host ''
    }
    return $map
}

# ==========================================================================
# Installation orchestration (shared by bundles, ALL, and custom)
# ==========================================================================
function New-SkippedResult {
    param($Agent, [string]$Reason)
    $stamp = Get-UtcStamp
    $obj = [pscustomobject]@{
        id = [string]$Agent.id; name = [string]$Agent.name
        startTime = $stamp; endTime = $stamp; durationSeconds = 0
        preCheckResult = 'unknown'; stagingResult = 'n/a'; installerExitCode = $null
        postCheckResult = 'not_run'; status = 'SKIPPED'; errorMessage = $Reason
        VerifyText = $Reason; DurationText = '-'; RebootRequired = $false
    }
    try { Write-AgentResult -Result $obj } catch {}
    return $obj
}

function Invoke-AgentInstallation {
    param([object[]]$Agents, [string]$ModeLabel)

    if ($Agents.Count -eq 0) {
        Write-Host ''
        Write-Color '  No agents to install for this selection.' 'yellow'
        Wait-AnyKey
        return
    }

    # --- Preview ---
    Clear-Screen
    Write-Host ''
    Write-Color ("  You are about to install: $ModeLabel  ($($Agents.Count) agents)") 'white'
    Write-Host ''
    $i = 0
    foreach ($a in $Agents) {
        $i++
        Write-Color ("    {0}. {1,-28} ({2})" -f $i, $a.name, (Get-TypeLabel $a.installerType)) 'gray'
    }
    Write-Host ''
    $maxSecs = 0
    foreach ($a in $Agents) { if ($a.timeoutSeconds) { $maxSecs += [int]$a.timeoutSeconds } }
    $maxMin = [Math]::Max(1, [int][Math]::Ceiling($maxSecs / 60))
    $minMin = [Math]::Max(1, $Agents.Count)
    $reboot = if (@($Agents | Where-Object { $_.requiresReboot }).Count -gt 0) { 'Yes' } else { 'No' }
    Write-Color ("    Estimated time: up to $minMin-$maxMin minutes (timeout budget)") 'gray'
    Write-Color ("    Reboot required: $reboot") 'gray'
    Write-Host ''
    if (-not (Confirm-YesNo 'Continue?' $false)) { return }

    # --- Resolve dependency order ---
    $ordered = $null
    try {
        $ordered = @(Resolve-DependencyOrder -Agents $Agents)
    } catch {
        Write-Host ''
        Write-Color "  Dependency resolution failed: $($_.Exception.Message)" 'red'
        Wait-AnyKey
        return
    }

    # --- Collect inputs upfront ---
    $inputs = Collect-AgentInputs -Agents $ordered
    if ($null -eq $inputs) {
        Write-Host ''
        Write-Color '  Cancelled - no inputs provided. Returning to menu.' 'yellow'
        Wait-AnyKey
        return
    }

    # --- Begin run ---
    $ids = @($ordered | ForEach-Object { [string]$_.id })
    $runFolder = Start-RunLog -LogRoot $script:LogRoot -Mode $ModeLabel -SelectedAgents $ids

    $shareRoot = Get-Setting -Config $script:Config -Name 'shareRoot' -Default '\\SCCM-Server\Agents'
    $staging   = Get-Setting -Config $script:Config -Name 'localStagingPath' -Default 'C:\Windows\Temp\QCAA-Installer'
    $copyLocal = [bool](Get-Setting -Config $script:Config -Name 'copyToLocalBeforeInstall' -Default $true)

    $results = @()
    $shareOffline = $false
    $total = $ordered.Count
    $idx = 0

    foreach ($agent in $ordered) {
        $idx++
        if ($shareOffline) {
            Write-Host ''
            Write-Color ("  [$idx/$total]  $($agent.name) - SKIPPED (share offline)") 'yellow'
            $results += (New-SkippedResult -Agent $agent -Reason 'share offline')
            continue
        }

        $agentInputs = @{}
        if ($inputs.ContainsKey([string]$agent.id)) { $agentInputs = $inputs[[string]$agent.id] }

        $res = Install-Agent -Agent $agent -Inputs $agentInputs -ShareRoot $shareRoot `
                    -StagingPath $staging -CopyToLocal $copyLocal -LogFolder $runFolder `
                    -Index $idx -Total $total
        $results += $res

        if ($res.status -eq 'FAILED' -and $copyLocal -and $res.stagingResult -eq 'failed') {
            $reachable = $false
            try { $reachable = Test-Path -LiteralPath $shareRoot -ErrorAction SilentlyContinue } catch {}
            if (-not $reachable) {
                $shareOffline = $true
                Write-Host ''
                Write-Color '  Share appears offline - remaining agents will be skipped.' 'yellow'
                Write-LogWarn 'Share unreachable mid-run; remaining agents skipped.'
            }
        }
    }

    [void](Stop-RunLog)
    Show-Summary -Results $results -RunFolder $runFolder
}

function Show-Summary {
    param([object[]]$Results, [string]$RunFolder)

    Write-Host ''
    Write-Color ('=' * 80) 'gray'
    Write-Color (Format-Centered 'INSTALLATION SUMMARY' 80) 'white'
    Write-Color ('=' * 80) 'gray'
    Write-Host ''

    $headers = @('#', 'Agent', 'Status', 'Verification', 'Duration')
    $rows = @()
    $n = 0
    foreach ($r in $Results) {
        $n++
        $statusCell = Format-StatusCell $r.status
        $rows += , @([string]$n, [string]$r.name, $statusCell, [string]$r.VerifyText, [string]$r.DurationText)
    }
    Write-Table -Headers $headers -Rows $rows

    $total     = $Results.Count
    $succeeded = @($Results | Where-Object { $_.status -eq 'SUCCESS' }).Count
    $skipped   = @($Results | Where-Object { $_.status -eq 'SKIPPED' }).Count
    $failed    = @($Results | Where-Object { $_.status -eq 'FAILED' -or $_.status -eq 'TIMEOUT' }).Count
    $dur = 0; foreach ($r in $Results) { $dur += [int]$r.durationSeconds }

    Write-Host ''
    Write-Color ("  Total: $total   Succeeded: $succeeded   Skipped: $skipped   Failed: $failed   Duration: $(Format-Duration $dur)") 'white'
    Write-Host ''
    Write-Color ("  Log file: " + (Join-Path $RunFolder 'run.log')) 'gray'
    Write-Color ("  JSON log: " + (Join-Path $RunFolder 'run.json')) 'gray'

    if (@($Results | Where-Object { $_.RebootRequired }).Count -gt 0) {
        Write-Host ''
        Write-Color '  NOTE: one or more agents require a reboot to complete installation.' 'yellow'
    }
    Wait-AnyKey '  Press any key to return to main menu...'
}

function Format-StatusCell {
    param([string]$Status)
    $g = Get-Color 'green'; $r = Get-Color 'red'; $y = Get-Color 'yellow'; $gr = Get-Color 'gray'; $rs = Get-Color 'reset'
    switch ($Status) {
        'SUCCESS' { return "$g$([char]0x2713) OK$rs" }
        'SKIPPED' { return "$gr$([char]0x2298) SKIP$rs" }
        'TIMEOUT' { return "$y$([char]0x2717) TIMEOUT$rs" }
        default   { return "$r$([char]0x2717) FAIL$rs" }
    }
}

# ==========================================================================
# Bundle / ALL handlers
# ==========================================================================
function Invoke-BundleByKey {
    param([string]$Key)
    $b = $script:BundleDefs | Where-Object { $_.Key -eq $Key } | Select-Object -First 1
    if (-not $b) { return }
    $agents = Get-AgentsByPriority -Priority $b.Priority -EnabledOnly
    Invoke-AgentInstallation -Agents $agents -ModeLabel ("bundle {0} - {1}" -f $b.Priority, $b.Label)
}

function Invoke-AllInstall {
    $agents = Get-EnabledAgents
    Invoke-AgentInstallation -Agents $agents -ModeLabel 'ALL enabled agents'
}

# ==========================================================================
# Custom selection
# ==========================================================================
function Show-CustomSelection {
    $agents = Get-OrderedAgents
    $selected = @{}   # id -> bool

    while ($true) {
        Clear-Screen
        $lines = @('')
        $lines += '  Toggle agents with [number]. [I] install selected. [A] all. [N] none. [B] back.'
        $lines += ''

        $numbered = @()   # parallel: index -> agent
        $lastPriority = '__none__'
        $num = 0
        foreach ($a in $agents) {
            if ([string]$a.priority -ne $lastPriority) {
                $lastPriority = [string]$a.priority
                $label = ($script:BundleDefs | Where-Object { $_.Priority -eq $lastPriority } | Select-Object -First 1).Label
                if (-not $label) { $label = 'Other' }
                $lines += ("  $lastPriority - ${label}:")
            }
            $num++
            $numbered += $a
            $mark = if ($selected[[string]$a.id]) { [char]0x2713 } else { ' ' }
            $dis = if (-not $a.enabled) { '  (disabled)' } else { '' }
            $lines += ('    [{0}] {1,2}. {2}{3}' -f $mark, $num, $a.name, $dis)
        }
        $lines += ''
        $selCount = @($selected.GetEnumerator() | Where-Object { $_.Value }).Count
        $lines += ("  Selected: $selCount agents")
        $lines += ''

        Write-Box -Title 'SELECT AGENTS TO INSTALL' -Lines $lines
        Write-Host ''
        Write-Host -NoNewline '  Action [number/I/A/N/B]: '
        $action = (Read-Host).Trim()

        if ($action -ieq 'B') { return }
        if ($action -ieq 'I') {
            $chosen = @()
            foreach ($a in $numbered) { if ($selected[[string]$a.id]) { $chosen += $a } }
            if ($chosen.Count -eq 0) {
                Write-Color '  No agents selected.' 'yellow'; Start-Sleep -Seconds 1; continue
            }
            Invoke-AgentInstallation -Agents $chosen -ModeLabel ("custom ({0})" -f $chosen.Count)
            return
        }
        if ($action -ieq 'A') { foreach ($a in $numbered) { $selected[[string]$a.id] = $true }; continue }
        if ($action -ieq 'N') { $selected = @{}; continue }

        $parsed = 0
        if ([int]::TryParse($action, [ref]$parsed)) {
            if ($parsed -ge 1 -and $parsed -le $numbered.Count) {
                $id = [string]$numbered[$parsed - 1].id
                $selected[$id] = -not [bool]$selected[$id]
                continue
            }
        }
        Write-Color "  Invalid action '$action'." 'yellow'; Start-Sleep -Seconds 1
    }
}

# ==========================================================================
# Verify-only mode
# ==========================================================================
function Invoke-VerifyOnly {
    Clear-Screen
    Write-Host ''
    Write-Color '  Verifying installation status of all agents...' 'white'
    Write-Host ''

    $headers = @('Agent', 'Status', 'Verification detail')
    $rows = @()
    $installedCount = 0
    $agents = Get-OrderedAgents
    foreach ($a in $agents) {
        $v = Test-AgentInstalled -Agent $a
        if ($v.Installed) {
            $installedCount++
            $statusCell = "$(Get-Color 'green')$([char]0x2713) INSTALLED$(Get-Color 'reset')"
        } else {
            $statusCell = "$(Get-Color 'red')$([char]0x2717) MISSING$(Get-Color 'reset')"
        }
        $rows += , @([string]$a.name, $statusCell, [string]$v.Detail)
    }
    Write-Table -Headers $headers -Rows $rows
    Write-Host ''
    Write-Color ("  $installedCount of $($agents.Count) agents installed.") 'white'
    Wait-AnyKey
}

# ==========================================================================
# Management / Settings
# ==========================================================================
function Save-ConfigSafe {
    try {
        Save-Config -Config $script:Config -Path $script:ConfigPath
        Write-Color ("  Config saved to " + $script:ConfigPath) 'green'
        return $true
    } catch {
        Write-Color "  Failed to save config: $($_.Exception.Message)" 'red'
        return $false
    }
}

function Show-ManagementMenu {
    while ($true) {
        Clear-Screen
        $lines = @('')
        $lines += '    [1]  Change shared folder path'
        $lines += '    [2]  Change local staging path'
        $lines += '    [3]  Change log retention (days)'
        $lines += '    [4]  List all agents (table view)'
        $lines += '    [5]  Add new agent'
        $lines += '    [6]  Edit existing agent'
        $lines += '    [7]  Enable / disable agent'
        $lines += '    [8]  Delete agent'
        $lines += '    [9]  Test share connectivity'
        $lines += '    [10] Validate all agent installer paths exist on share'
        $lines += '    [11] Export config to file'
        $lines += '    [12] Import config from file'
        $lines += '    [13] Reset config to default'
        $lines += ''
        $lines += '    [B]  Back to main menu'
        $lines += ''
        Write-Box -Title 'MANAGEMENT / SETTINGS' -Lines $lines
        Write-Host ''
        $defined = @($script:Config.agents).Count
        $enabled = (Get-EnabledAgents).Count
        Write-Color ("  Current share: " + (Get-Setting -Config $script:Config -Name 'shareRoot' -Default '(not set)')) 'gray'
        Write-Color ("  Current agents: $defined defined, $enabled enabled") 'gray'
        Write-Host ''

        $choice = Read-MenuSelection -ValidKeys @('1','2','3','4','5','6','7','8','9','10','11','12','13','B')
        switch ($choice) {
            '1'  { Set-ShareRoot }
            '2'  { Set-StagingPath }
            '3'  { Set-Retention }
            '4'  { Show-AgentTable; Wait-AnyKey }
            '5'  { Add-NewAgentFlow }
            '6'  { Edit-AgentFlow }
            '7'  { Toggle-AgentFlow }
            '8'  { Delete-AgentFlow }
            '9'  { Test-ShareConnectivity }
            '10' { Test-AllInstallerPaths }
            '11' { Export-ConfigFlow }
            '12' { Import-ConfigFlow }
            '13' { Reset-ConfigFlow }
            'B'  { return }
        }
    }
}

function Set-ShareRoot {
    Write-Host ''
    $cur = Get-Setting -Config $script:Config -Name 'shareRoot' -Default '\\SCCM-Server\Agents'
    $new = Read-Field -Prompt 'New shared folder path (UNC)' -Default $cur
    [void](Set-Setting -Config $script:Config -Name 'shareRoot' -Value $new)
    Save-ConfigSafe
    Wait-AnyKey
}

function Set-StagingPath {
    Write-Host ''
    $cur = Get-Setting -Config $script:Config -Name 'localStagingPath' -Default 'C:\Windows\Temp\QCAA-Installer'
    $new = Read-Field -Prompt 'New local staging path' -Default $cur
    [void](Set-Setting -Config $script:Config -Name 'localStagingPath' -Value $new)
    Save-ConfigSafe
    Wait-AnyKey
}

function Set-Retention {
    Write-Host ''
    $cur = [string](Get-Setting -Config $script:Config -Name 'logRetentionDays' -Default 30)
    $new = Read-Field -Prompt 'Log retention (days)' -Default $cur
    $val = 30
    if ([int]::TryParse($new, [ref]$val) -and $val -ge 0) {
        [void](Set-Setting -Config $script:Config -Name 'logRetentionDays' -Value $val)
        Save-ConfigSafe
    } else {
        Write-Color '  Invalid number; unchanged.' 'yellow'
    }
    Wait-AnyKey
}

function Show-AgentTable {
    Write-Host ''
    $headers = @('ID', 'Name', 'Priority', 'Owner', 'Type', 'Verify', 'Enabled')
    $rows = @()
    foreach ($a in (Get-OrderedAgents)) {
        $vm = if ($a.verify -and $a.verify.method) { "$($a.verify.method):$($a.verify.value)" } else { '(none)' }
        $en = if ($a.enabled) { 'yes' } else { 'no' }
        $rows += , @([string]$a.id, [string]$a.name, [string]$a.priority, [string]$a.owner, [string]$a.installerType, $vm, $en)
    }
    Write-Table -Headers $headers -Rows $rows
    Write-Host ''
    Write-Color ("  $($rows.Count) agents defined.") 'white'
}

function Select-AgentFromList {
    param([string]$Action = 'select')
    Show-AgentTable
    Write-Host ''
    $agents = Get-OrderedAgents
    $i = 0
    foreach ($a in $agents) { $i++; Write-Color ("    {0,2}. {1}  (id: {2})" -f $i, $a.name, $a.id) 'gray' }
    Write-Host ''
    Write-Host -NoNewline "  Enter number to $Action (or blank to cancel): "
    $sel = (Read-Host).Trim()
    $n = 0
    if ([int]::TryParse($sel, [ref]$n) -and $n -ge 1 -and $n -le $agents.Count) {
        return $agents[$n - 1]
    }
    return $null
}

function Add-NewAgentFlow {
    Clear-Screen
    Write-Host ''
    Write-Color '  Adding new agent...' 'white'
    Write-Host ''

    $id = Read-Field -Prompt 'Agent ID (short, no spaces, e.g. "myagent")'
    if (Get-AgentById -Config $script:Config -Id $id) {
        Write-Color "  An agent with id '$id' already exists." 'red'; Wait-AnyKey; return
    }
    $name      = Read-Field -Prompt 'Display name'
    $priority  = Read-Choice -Prompt 'Priority' -Choices @('P1.A','P1.B','P2','P3') -Default 'P2'
    $owner     = Read-Field -Prompt 'Owner (QCAA / NCSA / other)' -Default 'QCAA'
    $category  = Read-Field -Prompt 'Category (Security/Monitoring/Asset Management/Backup/Management)' -Default 'Security'
    $folder    = Read-Field -Prompt 'Folder path on share (relative, e.g. P2-QCAA/NewEDR)'
    $installer = Read-Field -Prompt 'Installer filename' -Default 'install.ps1'
    $type      = Read-Choice -Prompt 'Installer type' -Choices @('powershell','msi','exe') -Default 'powershell'
    $defArgs   = Read-Field -Prompt 'Default arguments (blank for none)' -AllowEmpty

    $ri = @{}
    if (Confirm-YesNo 'Requires runtime input?' $false) {
        while ($true) {
            $ph = Read-Field -Prompt '  Placeholder name (e.g. TOKEN)'
            $pt = Read-Field -Prompt '  Prompt text'
            $ri[$ph] = $pt
            if (-not (Confirm-YesNo 'Add another input?' $false)) { break }
        }
    }

    $vmethod = Read-Choice -Prompt 'Verification method' -Choices @('service','registry','file','process') -Default 'service'
    $vvalue  = Read-Field -Prompt 'Verification value'
    $timeout = 600
    [void][int]::TryParse((Read-Field -Prompt 'Timeout (seconds)' -Default '600'), [ref]$timeout)
    $reboot  = Confirm-YesNo 'Requires reboot?' $false
    $depsRaw = Read-Field -Prompt 'Depends on other agents? (comma-separated IDs, blank for none)' -AllowEmpty
    $deps    = @()
    if ($depsRaw) { $deps = @($depsRaw -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
    $notes   = Read-Field -Prompt 'Notes' -AllowEmpty
    $enabled = Confirm-YesNo 'Enabled?' $true

    $agent = New-AgentObject -Id $id -Name $name -Priority $priority -Owner $owner -Category $category `
        -FolderPath $folder -InstallerName $installer -InstallerType $type -Arguments $defArgs `
        -RequiresInput $ri -VerifyMethod $vmethod -VerifyValue $vvalue -TimeoutSeconds $timeout `
        -RequiresReboot $reboot -DependsOn $deps -Enabled $enabled -Notes $notes

    Write-Host ''
    Write-Color '  Preview:' 'white'
    Write-Host ($agent | ConvertTo-Json -Depth 6)
    Write-Host ''
    if (Confirm-YesNo 'Save this agent?' $true) {
        try {
            [void](Add-Agent -Config $script:Config -Agent $agent)
            $schema = Test-ConfigSchema -Config $script:Config
            if (-not $schema.Valid) {
                Write-Color '  Resulting config is invalid; not saving:' 'red'
                $schema.Errors | ForEach-Object { Write-Color "    - $_" 'red' }
                [void](Remove-Agent -Config $script:Config -Id $id)
            } else {
                Save-ConfigSafe
                Write-Color "  Agent '$id' added." 'green'
            }
        } catch {
            Write-Color "  Failed to add agent: $($_.Exception.Message)" 'red'
        }
    } else {
        Write-Color '  Discarded.' 'yellow'
    }
    Wait-AnyKey
}

function Edit-AgentFlow {
    Clear-Screen
    $agent = Select-AgentFromList -Action 'edit'
    if (-not $agent) { return }

    while ($true) {
        Clear-Screen
        Write-Host ''
        Write-Color ("  Editing: $($agent.name) (id: $($agent.id))") 'white'
        Write-Host ''
        $riText = if ((Get-RequiredInputProps $agent).Count -gt 0) { ((Get-RequiredInputProps $agent) | ForEach-Object { $_.Name }) -join ', ' } else { '(none)' }
        $argText = if ([string]::IsNullOrWhiteSpace([string]$agent.arguments)) { '(none)' } else { [string]$agent.arguments }
        $depText = if (@($agent.dependsOn).Count -gt 0) { (@($agent.dependsOn)) -join ', ' } else { '(none)' }
        $vMethod = if ($agent.verify) { [string]$agent.verify.method } else { '(none)' }
        $vValue  = if ($agent.verify) { [string]$agent.verify.value } else { '(none)' }

        Write-Color ("    [1]  Name:           $($agent.name)") 'gray'
        Write-Color ("    [2]  Priority:       $($agent.priority)") 'gray'
        Write-Color ("    [3]  Owner:          $($agent.owner)") 'gray'
        Write-Color ("    [4]  Category:       $($agent.category)") 'gray'
        Write-Color ("    [5]  Folder path:    $($agent.folderPath)") 'gray'
        Write-Color ("    [6]  Installer:      $($agent.installerName)") 'gray'
        Write-Color ("    [7]  Type:           $($agent.installerType)") 'gray'
        Write-Color ("    [8]  Arguments:      $argText") 'gray'
        Write-Color ("    [9]  Required input: $riText") 'gray'
        Write-Color ("    [10] Verify method:  $vMethod") 'gray'
        Write-Color ("    [11] Verify value:   $vValue") 'gray'
        Write-Color ("    [12] Timeout:        $($agent.timeoutSeconds)s") 'gray'
        Write-Color ("    [13] Reboot req:     $(if ($agent.requiresReboot) { 'Yes' } else { 'No' })") 'gray'
        Write-Color ("    [14] Depends on:     $depText") 'gray'
        Write-Color ("    [15] Enabled:        $(if ($agent.enabled) { 'Yes' } else { 'No' })") 'gray'
        Write-Color ("    [16] Notes:          $($agent.notes)") 'gray'
        Write-Host ''
        Write-Color '    [S]  Save changes     [B] Back (discard)' 'white'
        Write-Host ''

        $sel = Read-MenuSelection -ValidKeys @('1','2','3','4','5','6','7','8','9','10','11','12','13','14','15','16','S','B')
        switch ($sel) {
            '1'  { Set-ObjProp $agent 'name' (Read-Field -Prompt 'New name' -Default $agent.name) }
            '2'  { Set-ObjProp $agent 'priority' (Read-Choice -Prompt 'Priority' -Choices @('P1.A','P1.B','P2','P3') -Default ([string]$agent.priority)) }
            '3'  { Set-ObjProp $agent 'owner' (Read-Field -Prompt 'Owner' -Default $agent.owner) }
            '4'  { Set-ObjProp $agent 'category' (Read-Field -Prompt 'Category' -Default $agent.category) }
            '5'  { Set-ObjProp $agent 'folderPath' (Read-Field -Prompt 'Folder path' -Default $agent.folderPath) }
            '6'  { Set-ObjProp $agent 'installerName' (Read-Field -Prompt 'Installer filename' -Default $agent.installerName) }
            '7'  { Set-ObjProp $agent 'installerType' (Read-Choice -Prompt 'Installer type' -Choices @('powershell','msi','exe') -Default ([string]$agent.installerType)) }
            '8'  { Set-ObjProp $agent 'arguments' (Read-Field -Prompt 'Arguments' -Default ([string]$agent.arguments) -AllowEmpty) }
            '9'  { Edit-RequiredInput $agent }
            '10' { if (-not $agent.verify) { Set-ObjProp $agent 'verify' ([pscustomobject]@{ method=''; value='' }) }; Set-ObjProp $agent.verify 'method' (Read-Choice -Prompt 'Verify method' -Choices @('service','registry','file','process') -Default ([string]$agent.verify.method)) }
            '11' { if (-not $agent.verify) { Set-ObjProp $agent 'verify' ([pscustomobject]@{ method='service'; value='' }) }; Set-ObjProp $agent.verify 'value' (Read-Field -Prompt 'Verify value' -Default ([string]$agent.verify.value)) }
            '12' { $t=600; if ([int]::TryParse((Read-Field -Prompt 'Timeout (seconds)' -Default ([string]$agent.timeoutSeconds)), [ref]$t)) { Set-ObjProp $agent 'timeoutSeconds' $t } }
            '13' { Set-ObjProp $agent 'requiresReboot' (Confirm-YesNo 'Requires reboot?' ([bool]$agent.requiresReboot)) }
            '14' { $dr = Read-Field -Prompt 'Depends on (comma-separated IDs, blank for none)' -AllowEmpty; Set-ObjProp $agent 'dependsOn' (@($dr -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) }
            '15' { Set-ObjProp $agent 'enabled' (Confirm-YesNo 'Enabled?' ([bool]$agent.enabled)) }
            '16' { Set-ObjProp $agent 'notes' (Read-Field -Prompt 'Notes' -Default ([string]$agent.notes) -AllowEmpty) }
            'S'  {
                $schema = Test-ConfigSchema -Config $script:Config
                if (-not $schema.Valid) {
                    Write-Host ''
                    Write-Color '  Config is now invalid; fix before saving:' 'red'
                    $schema.Errors | ForEach-Object { Write-Color "    - $_" 'red' }
                    Wait-AnyKey
                } else {
                    Write-Host ''
                    Save-ConfigSafe
                    Wait-AnyKey
                    return
                }
            }
            'B'  { return }
        }
    }
}

function Edit-RequiredInput {
    param($Agent)
    Write-Host ''
    Write-Color '  Current required inputs:' 'white'
    foreach ($p in (Get-RequiredInputProps $Agent)) { Write-Color "    $($p.Name) -> $($p.Value)" 'gray' }
    Write-Host ''
    if (Confirm-YesNo 'Replace required inputs?' $false) {
        $ri = [pscustomobject]@{}
        if (Confirm-YesNo 'Add inputs (No = clear all)?' $true) {
            while ($true) {
                $ph = Read-Field -Prompt '  Placeholder name'
                $pt = Read-Field -Prompt '  Prompt text'
                Set-ObjProp $ri $ph $pt
                if (-not (Confirm-YesNo 'Add another?' $false)) { break }
            }
        }
        Set-ObjProp $Agent 'requiresInput' $ri
    }
}

function Toggle-AgentFlow {
    Clear-Screen
    $agent = Select-AgentFromList -Action 'enable/disable'
    if (-not $agent) { return }
    $new = -not [bool]$agent.enabled
    [void](Set-AgentEnabled -Config $script:Config -Id ([string]$agent.id) -Enabled $new)
    Write-Host ''
    Write-Color ("  Agent '$($agent.id)' is now " + $(if ($new) { 'ENABLED' } else { 'DISABLED' }) + '.') 'green'
    Save-ConfigSafe
    Wait-AnyKey
}

function Delete-AgentFlow {
    Clear-Screen
    $agent = Select-AgentFromList -Action 'delete'
    if (-not $agent) { return }
    Write-Host ''
    Write-Color ("  Delete agent: $($agent.name) (id: $($agent.id))") 'yellow'
    Write-Color '  This removes the agent from config.json. Files on the share are not deleted.' 'gray'
    Write-Host ''
    Write-Host -NoNewline "  To confirm, type the agent ID exactly: "
    $typed = (Read-Host).Trim()
    if ($typed -ceq [string]$agent.id) {
        try {
            [void](Remove-Agent -Config $script:Config -Id ([string]$agent.id))
            Write-Color "  Agent '$($agent.id)' deleted from config." 'green'
            Save-ConfigSafe
        } catch {
            Write-Color "  Delete failed: $($_.Exception.Message)" 'red'
        }
    } else {
        Write-Color '  ID did not match. Cancelled.' 'yellow'
    }
    Wait-AnyKey
}

function Test-ShareConnectivity {
    Clear-Screen
    $share = Get-Setting -Config $script:Config -Name 'shareRoot' -Default '\\SCCM-Server\Agents'
    Write-Host ''
    Write-Color ("  Testing share: $share") 'white'
    Write-Host ''

    $reachable = $false
    try { $reachable = Test-Path -LiteralPath $share -ErrorAction SilentlyContinue } catch {}
    if ($reachable) { Write-Status -Symbol (Get-Symbol 'check') -Color 'green' -Text 'Path reachable' }
    else { Write-Status -Symbol (Get-Symbol 'cross') -Color 'red' -Text 'Path NOT reachable'; Write-Host ''; Wait-AnyKey; return }

    $readOk = $false
    try { Get-ChildItem -LiteralPath $share -ErrorAction Stop | Out-Null; $readOk = $true } catch {}
    if ($readOk) { Write-Status -Symbol (Get-Symbol 'check') -Color 'green' -Text 'Read access OK' }
    else { Write-Status -Symbol (Get-Symbol 'cross') -Color 'red' -Text 'Read access failed' }

    $cfgOnShare = Test-Path -LiteralPath (Join-Path $share 'config.json') -ErrorAction SilentlyContinue
    if ($cfgOnShare) { Write-Status -Symbol (Get-Symbol 'check') -Color 'green' -Text 'config.json present on share' }
    else { Write-Status -Symbol (Get-Symbol 'bullet') -Color 'gray' -Text 'config.json not present on share (using local config)' }

    $agents = @($script:Config.agents)
    $foldersFound = 0; $filesFound = 0
    foreach ($a in $agents) {
        $paths = Get-AgentInstallerPaths -Agent $a -ShareRoot $share -StagingPath 'C:\Windows\Temp\QCAA-Installer'
        if (Test-Path -LiteralPath $paths.SourceDir -ErrorAction SilentlyContinue) { $foldersFound++ }
        if (Test-Path -LiteralPath $paths.SourceInstaller -ErrorAction SilentlyContinue) { $filesFound++ }
    }
    $fc = if ($foldersFound -eq $agents.Count) { 'green' } else { 'yellow' }
    $ic = if ($filesFound -eq $agents.Count) { 'green' } else { 'yellow' }
    Write-Status -Symbol (Get-Symbol 'check') -Color $fc -Text "$foldersFound of $($agents.Count) agent folders found"
    Write-Status -Symbol (Get-Symbol 'check') -Color $ic -Text "$filesFound of $($agents.Count) installer files present"
    Write-Host ''
    Wait-AnyKey
}

function Test-AllInstallerPaths {
    Clear-Screen
    $share = Get-Setting -Config $script:Config -Name 'shareRoot' -Default '\\SCCM-Server\Agents'
    Write-Host ''
    Write-Color ("  Validating installer paths under: $share") 'white'
    Write-Host ''
    $missing = 0
    foreach ($a in (Get-OrderedAgents)) {
        $paths = Get-AgentInstallerPaths -Agent $a -ShareRoot $share -StagingPath 'C:\Windows\Temp\QCAA-Installer'
        $ok = Test-Path -LiteralPath $paths.SourceInstaller -ErrorAction SilentlyContinue
        if ($ok) {
            Write-Status -Symbol (Get-Symbol 'check') -Color 'green' -Text ("$($a.name): " + $paths.SourceInstaller)
        } else {
            $missing++
            Write-Status -Symbol (Get-Symbol 'cross') -Color 'red' -Text ("$($a.name): MISSING " + $paths.SourceInstaller)
        }
    }
    Write-Host ''
    if ($missing -eq 0) { Write-Color '  All installer paths exist.' 'green' }
    else { Write-Color "  $missing installer path(s) missing. Check folderPath / installerName values." 'yellow' }
    Wait-AnyKey
}

function Export-ConfigFlow {
    Write-Host ''
    $dest = Read-Field -Prompt 'Export path (e.g. C:\Temp\qcaa-config-backup.json)'
    try {
        $json = $script:Config | ConvertTo-Json -Depth 12
        $enc = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($dest, $json, $enc)
        Write-Color "  Config exported to $dest" 'green'
    } catch {
        Write-Color "  Export failed: $($_.Exception.Message)" 'red'
    }
    Wait-AnyKey
}

function Import-ConfigFlow {
    Write-Host ''
    $src = Read-Field -Prompt 'Import path'
    if (-not (Test-Path -LiteralPath $src)) { Write-Color '  File not found.' 'red'; Wait-AnyKey; return }
    try {
        $imported = Get-Config -Path $src
        if (Confirm-YesNo 'Imported config is valid. Replace current config?' $false) {
            $script:Config = $imported
            Save-ConfigSafe
            Write-Color '  Config imported and saved.' 'green'
        }
    } catch {
        Write-Color "  Import failed: $($_.Exception.Message)" 'red'
    }
    Wait-AnyKey
}

function Reset-ConfigFlow {
    Write-Host ''
    Write-Color '  This resets config.json to the built-in default (13 agents).' 'yellow'
    if (Confirm-YesNo 'Reset config to default?' $false) {
        try {
            $script:Config = Get-DefaultConfig
            Save-ConfigSafe
            Write-Color '  Config reset to default.' 'green'
        } catch {
            Write-Color "  Reset failed: $($_.Exception.Message)" 'red'
        }
    }
    Wait-AnyKey
}

# ==========================================================================
# View logs
# ==========================================================================
function Show-LogsMenu {
    Clear-Screen
    Write-Host ''
    Write-Color '  Recent runs:' 'white'
    Write-Host ''
    $runs = @(Get-LogRuns -LogRoot $script:LogRoot)
    if ($runs.Count -eq 0) {
        Write-Color '  No logs found yet.' 'gray'
        Wait-AnyKey
        return
    }
    $i = 0
    foreach ($r in $runs) {
        $i++
        $disp = $r.Name -replace '_', '  '
        Write-Color ("    [{0}]  {1}  -  {2}  -  {3}" -f $i, $disp, $r.Mode, $r.Outcome) 'gray'
    }
    Write-Host ''
    Write-Host -NoNewline '  Select run to view, or [B] to go back: '
    $sel = (Read-Host).Trim()
    if ($sel -ieq 'B' -or $sel -eq '') { return }
    $n = 0
    if ([int]::TryParse($sel, [ref]$n) -and $n -ge 1 -and $n -le $runs.Count) {
        $logPath = $runs[$n - 1].LogPath
        if (Test-Path -LiteralPath $logPath) {
            Clear-Screen
            try { Get-Content -LiteralPath $logPath | Out-Host -Paging }
            catch { Get-Content -LiteralPath $logPath | ForEach-Object { Write-Host $_ } }
        } else {
            Write-Color '  run.log not found for this run.' 'yellow'
        }
        Wait-AnyKey
    }
}

# ==========================================================================
# About / Help
# ==========================================================================
function Show-About {
    Clear-Screen
    Write-Banner -Version $script:ScriptVersion -Build $script:BuildDate
    $org = 'Qatar Civil Aviation Authority'
    if ($script:Config.meta -and $script:Config.meta.organization) { $org = $script:Config.meta.organization }
    $lines = @(
        '',
        "  Organization:  $org",
        "  Version:       $($script:ScriptVersion)   Build: $($script:BuildDate)",
        "  Config:        $($script:ConfigPath)",
        "  Logs:          $($script:LogRoot)",
        '',
        '  What this tool does:',
        '    Installs security, monitoring and asset-inventory agents on Windows',
        '    VMs from a shared SCCM folder. All agents are defined in config.json.',
        '',
        '  Menu options:',
        '    1-4  Install a priority bundle (P1.A, P1.B, P2, P3).',
        '    5    Install every enabled agent.',
        '    6    Pick individual agents to install.',
        '    7    Verify which agents are already installed (no changes made).',
        '    8    Management: edit settings and add/edit/remove agents.',
        '    9    Browse past run logs.',
        '    0    This screen.',
        '',
        '  Priority groups:',
        '    P1.A  QCAA core security (TrendMicro, NetWitness, Sysmon, Illumio)',
        '    P1.B  NCSA mandatory (Elastic EDR, Tenable)',
        '    P2    QCAA standard (Veritas, Tripwire, SCCM, ITAM)',
        '    P3    QCAA optional (Dynatrace, Nexthink, NOC)',
        '',
        '  To update config manually: edit config.json (see README.md for schema),',
        '  or use the Management menu (option 8) which validates every change.',
        ''
    )
    Write-Box -Title 'ABOUT / HELP' -Lines $lines
    Wait-AnyKey
}

# ==========================================================================
# Startup + main loop
# ==========================================================================
function Invoke-Startup {
    Clear-Screen
    Write-Banner -Version $script:ScriptVersion -Build $script:BuildDate

    $configError = $null
    try { $script:Config = Get-Config -Path $script:ConfigPath }
    catch { $configError = $_.Exception.Message }

    $pf = Invoke-PreflightChecks -Config $script:Config -ConfigPath $script:ConfigPath -ConfigError $configError

    if ($configError) {
        Write-Host ''
        Write-Color '  Cannot continue: configuration could not be loaded.' 'red'
        Write-Color "  $configError" 'red'
        Write-Color "  Fix $($script:ConfigPath) and relaunch." 'yellow'
        Write-Host ''
        Read-Host '  Press Enter to exit' | Out-Null
        return $false
    }

    if ($pf.HardFailed) {
        Write-Host ''
        if (-not (Confirm-YesNo 'Critical checks failed. Continue anyway?' $false)) { return $false }
    } elseif ($pf.AnyFailed) {
        Write-Host ''
        if (-not (Confirm-YesNo 'Some checks reported warnings. Continue anyway?' $true)) { return $false }
    }

    # Log retention cleanup.
    if (-not (Test-Path -LiteralPath $script:LogRoot)) {
        New-Item -ItemType Directory -Path $script:LogRoot -Force | Out-Null
    }
    $retention = [int](Get-Setting -Config $script:Config -Name 'logRetentionDays' -Default 30)
    Remove-OldLogs -LogRoot $script:LogRoot -RetentionDays $retention

    Wait-AnyKey '  All checks complete. Press any key to continue...'
    return $true
}

function Start-MainLoop {
    while ($true) {
        $choice = Show-MainMenu
        switch ($choice) {
            '1' { Invoke-BundleByKey '1' }
            '2' { Invoke-BundleByKey '2' }
            '3' { Invoke-BundleByKey '3' }
            '4' { Invoke-BundleByKey '4' }
            '5' { Invoke-AllInstall }
            '6' { Show-CustomSelection }
            '7' { Invoke-VerifyOnly }
            '8' { Show-ManagementMenu }
            '9' { Show-LogsMenu }
            '0' { Show-About }
            'Q' {
                Write-Host ''
                Write-Color '  Goodbye.' 'cyan'
                return
            }
        }
    }
}

# ==========================================================================
# Entry point (top-level try/finally guarantees clean shutdown on Ctrl+C)
# ==========================================================================
try {
    if (Invoke-Startup) {
        Start-MainLoop
    }
} catch {
    Write-Host ''
    Write-Color "  Unexpected error: $($_.Exception.Message)" 'red'
} finally {
    try { Stop-ActiveInstallers } catch {}
    try {
        if (Test-RunActive) {
            Write-LogWarn 'ABORTED BY OPERATOR - saving partial results.'
            [void](Stop-RunLog)
        }
    } catch {}
    try { [Console]::Write((Get-Color 'reset')) } catch {}
}

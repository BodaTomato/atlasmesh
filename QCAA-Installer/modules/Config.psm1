<#
.SYNOPSIS
    Config.psm1 - Load / save / validate / edit the QCAA installer config.

    config.json is the single source of truth. The engine never hard-codes
    agent names; everything is driven from this file.

    No external dependencies. Built-in cmdlets only.
#>

$script:ValidInstallerTypes = @('powershell', 'msi', 'exe')
$script:ValidVerifyMethods   = @('service', 'registry', 'file', 'process')
$script:RequiredAgentFields  = @('id', 'name', 'priority', 'folderPath', 'installerName', 'installerType')

# --------------------------------------------------------------------------
# Small object helpers
# --------------------------------------------------------------------------

function Set-ObjProp {
    <# Set a property on a PSCustomObject, adding it if absent. #>
    param($Obj, [string]$Name, $Value)
    if ($Obj.PSObject.Properties.Match($Name).Count -gt 0) {
        $Obj.$Name = $Value
    } else {
        Add-Member -InputObject $Obj -NotePropertyName $Name -NotePropertyValue $Value -Force
    }
}

function Get-UtcNow { return (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') }

# --------------------------------------------------------------------------
# Load / save
# --------------------------------------------------------------------------

function Get-Config {
    <# Load, parse and validate config.json. Throws a clear message on failure. #>
    param([Parameter(Mandatory)] [string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Configuration file not found at: $Path"
    }

    $raw = $null
    try {
        $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    } catch {
        throw "Unable to read config file '$Path': $($_.Exception.Message)"
    }

    $config = $null
    try {
        $config = $raw | ConvertFrom-Json
    } catch {
        throw "Config file is malformed JSON ($Path): $($_.Exception.Message)"
    }

    $schema = Test-ConfigSchema -Config $config
    if (-not $schema.Valid) {
        $lm = '(unknown)'
        try { if ($config.meta -and $config.meta.lastModified) { $lm = $config.meta.lastModified } } catch {}
        $msg = "Config schema invalid (last modified: $lm):`n  - " + ($schema.Errors -join "`n  - ")
        throw $msg
    }

    return $config
}

function Save-Config {
    <# Persist config to disk (UTF-8, no BOM) and stamp meta.lastModified. #>
    param(
        [Parameter(Mandatory)] $Config,
        [Parameter(Mandatory)] [string]$Path
    )
    if (-not $Config.meta) {
        Set-ObjProp $Config 'meta' ([pscustomobject]@{ version = '1.0.0'; lastModified = (Get-UtcNow); organization = 'Qatar Civil Aviation Authority' })
    }
    Set-ObjProp $Config.meta 'lastModified' (Get-UtcNow)

    $json = $Config | ConvertTo-Json -Depth 12
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $json, $enc)
}

# --------------------------------------------------------------------------
# Validation
# --------------------------------------------------------------------------

function Test-ConfigSchema {
    <# Validate config structure. Returns @{ Valid; Errors; Warnings }. #>
    param([Parameter(Mandatory)] $Config)

    $errors = @()
    $warnings = @()

    if (-not $Config) {
        return [pscustomobject]@{ Valid = $false; Errors = @('Config is null or empty.'); Warnings = @() }
    }
    if (-not $Config.settings) { $warnings += 'Missing "settings" block; defaults will be used.' }
    if (-not $Config.meta)     { $warnings += 'Missing "meta" block.' }

    $agents = @()
    if ($Config.agents) { $agents = @($Config.agents) }
    if ($agents.Count -eq 0) {
        $errors += 'No agents defined in config.'
        return [pscustomobject]@{ Valid = $false; Errors = $errors; Warnings = $warnings }
    }

    $seenIds = @{}
    foreach ($a in $agents) {
        $label = if ($a.id) { $a.id } elseif ($a.name) { $a.name } else { '(unnamed agent)' }

        foreach ($f in $script:RequiredAgentFields) {
            $present = $a.PSObject.Properties.Match($f).Count -gt 0
            $val = if ($present) { $a.$f } else { $null }
            if (-not $present -or [string]::IsNullOrWhiteSpace([string]$val)) {
                $errors += "Agent '$label': missing required field '$f'."
            }
        }

        if ($a.id) {
            $idKey = [string]$a.id
            if ($seenIds.ContainsKey($idKey)) {
                $errors += "Duplicate agent id '$idKey'."
            } else {
                $seenIds[$idKey] = $true
            }
        }

        if ($a.installerType -and ($script:ValidInstallerTypes -notcontains ([string]$a.installerType).ToLower())) {
            $errors += "Agent '$label': invalid installerType '$($a.installerType)' (allowed: $($script:ValidInstallerTypes -join ', '))."
        }

        if ($a.verify -and $a.verify.method) {
            if ($script:ValidVerifyMethods -notcontains ([string]$a.verify.method).ToLower()) {
                $errors += "Agent '$label': invalid verify.method '$($a.verify.method)' (allowed: $($script:ValidVerifyMethods -join ', '))."
            } elseif ([string]::IsNullOrWhiteSpace([string]$a.verify.value)) {
                $warnings += "Agent '$label': verify.value is empty."
            }
        } else {
            $warnings += "Agent '$label': no verify block; verification will be skipped."
        }
    }

    # dependsOn references must exist.
    foreach ($a in $agents) {
        if ($a.dependsOn) {
            foreach ($dep in @($a.dependsOn)) {
                if (-not $seenIds.ContainsKey([string]$dep)) {
                    $errors += "Agent '$($a.id)': dependsOn references unknown agent id '$dep'."
                }
            }
        }
    }

    # Circular dependency detection.
    try {
        [void](Resolve-DependencyOrder -Agents $agents)
    } catch {
        $errors += $_.Exception.Message
    }

    return [pscustomobject]@{
        Valid    = ($errors.Count -eq 0)
        Errors   = $errors
        Warnings = $warnings
    }
}

# --------------------------------------------------------------------------
# Dependency ordering (topological sort with cycle detection)
# --------------------------------------------------------------------------

function Resolve-DependencyOrder {
    <# Return agents ordered so dependencies precede dependents.
       Throws on circular dependency. Dependencies outside the input set are ignored. #>
    param([object[]]$Agents)

    $byId = @{}
    foreach ($a in $Agents) { $byId[[string]$a.id] = $a }

    $state = @{}   # absent/0 = unvisited, 1 = visiting, 2 = done
    $ordered = New-Object System.Collections.Generic.List[object]

    foreach ($a in $Agents) {
        Invoke-TopoVisit -Id ([string]$a.id) -ById $byId -State $state -Ordered $ordered -Path @()
    }
    return $ordered.ToArray()
}

function Invoke-TopoVisit {
    param($Id, $ById, $State, $Ordered, [string[]]$Path)

    if ($State[$Id] -eq 2) { return }
    if ($State[$Id] -eq 1) {
        throw "Circular dependency detected: $((@($Path) + $Id) -join ' -> ')"
    }
    $State[$Id] = 1
    $agent = $ById[$Id]
    if ($agent -and $agent.dependsOn) {
        foreach ($dep in @($agent.dependsOn)) {
            $depId = [string]$dep
            if ($ById.ContainsKey($depId)) {
                Invoke-TopoVisit -Id $depId -ById $ById -State $State -Ordered $Ordered -Path (@($Path) + $Id)
            }
        }
    }
    $State[$Id] = 2
    if ($agent) { [void]$Ordered.Add($agent) }
}

# --------------------------------------------------------------------------
# Agent CRUD
# --------------------------------------------------------------------------

function Get-AgentById {
    param([Parameter(Mandatory)] $Config, [Parameter(Mandatory)] [string]$Id)
    foreach ($a in @($Config.agents)) {
        if ([string]$a.id -ieq $Id) { return $a }
    }
    return $null
}

function New-AgentObject {
    <# Build a normalised agent object from field values. #>
    param(
        [string]$Id,
        [string]$Name,
        [string]$Priority = 'P2',
        [string]$Owner = 'QCAA',
        [string]$Category = 'Security',
        [string]$FolderPath,
        [string]$InstallerName,
        [string]$InstallerType = 'powershell',
        [string]$Arguments = '',
        [hashtable]$RequiresInput = @{},
        [string]$VerifyMethod = 'service',
        [string]$VerifyValue = '',
        [int]$TimeoutSeconds = 600,
        [bool]$RequiresReboot = $false,
        [string[]]$DependsOn = @(),
        [bool]$Enabled = $true,
        [string]$Notes = ''
    )

    $riObj = [pscustomobject]@{}
    foreach ($k in $RequiresInput.Keys) { Set-ObjProp $riObj $k ([string]$RequiresInput[$k]) }

    return [pscustomobject]([ordered]@{
        id            = $Id
        name          = $Name
        priority      = $Priority
        owner         = $Owner
        category      = $Category
        folderPath    = $FolderPath
        installerName = $InstallerName
        installerType = $InstallerType
        arguments     = $Arguments
        requiresInput = $riObj
        verify        = [pscustomobject]@{ method = $VerifyMethod; value = $VerifyValue }
        timeoutSeconds = $TimeoutSeconds
        requiresReboot = $RequiresReboot
        dependsOn     = @($DependsOn)
        enabled       = $Enabled
        notes         = $Notes
    })
}

function Add-Agent {
    <# Append a new agent object to the config. Throws on duplicate id. #>
    param([Parameter(Mandatory)] $Config, [Parameter(Mandatory)] $Agent)
    if (Get-AgentById -Config $Config -Id ([string]$Agent.id)) {
        throw "An agent with id '$($Agent.id)' already exists."
    }
    $Config.agents = @(@($Config.agents) + $Agent)
    return $Config
}

function Update-Agent {
    <# Apply a hashtable of field=value changes to an existing agent. #>
    param(
        [Parameter(Mandatory)] $Config,
        [Parameter(Mandatory)] [string]$Id,
        [Parameter(Mandatory)] [hashtable]$Fields
    )
    $agent = Get-AgentById -Config $Config -Id $Id
    if (-not $agent) { throw "No agent with id '$Id'." }
    foreach ($key in $Fields.Keys) {
        Set-ObjProp $agent $key $Fields[$key]
    }
    return $Config
}

function Remove-Agent {
    param([Parameter(Mandatory)] $Config, [Parameter(Mandatory)] [string]$Id)
    if (-not (Get-AgentById -Config $Config -Id $Id)) { throw "No agent with id '$Id'." }
    $Config.agents = @(@($Config.agents) | Where-Object { [string]$_.id -ine $Id })
    return $Config
}

function Set-AgentEnabled {
    param(
        [Parameter(Mandatory)] $Config,
        [Parameter(Mandatory)] [string]$Id,
        [Parameter(Mandatory)] [bool]$Enabled
    )
    $agent = Get-AgentById -Config $Config -Id $Id
    if (-not $agent) { throw "No agent with id '$Id'." }
    Set-ObjProp $agent 'enabled' $Enabled
    return $Config
}

# --------------------------------------------------------------------------
# Settings helpers (with safe defaults for missing fields)
# --------------------------------------------------------------------------

function Get-Setting {
    param([Parameter(Mandatory)] $Config, [Parameter(Mandatory)] [string]$Name, $Default = $null)
    if ($Config.settings -and ($Config.settings.PSObject.Properties.Match($Name).Count -gt 0)) {
        return $Config.settings.$Name
    }
    return $Default
}

function Set-Setting {
    param([Parameter(Mandatory)] $Config, [Parameter(Mandatory)] [string]$Name, $Value)
    if (-not $Config.settings) { Set-ObjProp $Config 'settings' ([pscustomobject]@{}) }
    Set-ObjProp $Config.settings $Name $Value
    return $Config
}

# --------------------------------------------------------------------------
# Default config (for "reset to default" and import fallback)
# --------------------------------------------------------------------------

function Get-DefaultConfigJson {
    return @'
{
  "meta": {
    "version": "1.0.0",
    "lastModified": "2026-05-21T00:00:00Z",
    "organization": "Qatar Civil Aviation Authority"
  },
  "settings": {
    "shareRoot": "\\\\SCCM-Server\\Agents",
    "localStagingPath": "C:\\Windows\\Temp\\QCAA-Installer",
    "logRetentionDays": 30,
    "defaultTimeoutSeconds": 600,
    "copyToLocalBeforeInstall": true
  },
  "agents": [
    {
      "id": "trendmicro",
      "name": "TrendMicro Agent",
      "priority": "P1.A",
      "owner": "QCAA",
      "category": "Security",
      "folderPath": "P1A-QCAA/TrendMicro",
      "installerName": "install.ps1",
      "installerType": "powershell",
      "arguments": "",
      "requiresInput": {},
      "verify": {
        "method": "service",
        "value": "TMBMServer"
      },
      "timeoutSeconds": 600,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "Endpoint security agent for QCAA"
    },
    {
      "id": "netwitness",
      "name": "RSA NetWitness SIEM",
      "priority": "P1.A",
      "owner": "QCAA",
      "category": "Security",
      "folderPath": "P1A-QCAA/RSA-NetWitness",
      "installerName": "NetWitness.msi",
      "installerType": "msi",
      "arguments": "/qn /norestart",
      "requiresInput": {},
      "verify": {
        "method": "service",
        "value": "nwagent"
      },
      "timeoutSeconds": 600,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "SIEM log forwarding agent"
    },
    {
      "id": "sysmon",
      "name": "Sysmon",
      "priority": "P1.A",
      "owner": "QCAA",
      "category": "Security",
      "folderPath": "P1A-QCAA/Sysmon",
      "installerName": "install.ps1",
      "installerType": "powershell",
      "arguments": "",
      "requiresInput": {},
      "verify": {
        "method": "service",
        "value": "Sysmon64"
      },
      "timeoutSeconds": 300,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "Microsoft Sysinternals system monitor"
    },
    {
      "id": "illumio",
      "name": "Illumio VEN",
      "priority": "P1.A",
      "owner": "QCAA",
      "category": "Security",
      "folderPath": "P1A-QCAA/Illumio",
      "installerName": "install.ps1",
      "installerType": "powershell",
      "arguments": "",
      "requiresInput": {},
      "verify": {
        "method": "service",
        "value": "venAgentMgrSvc"
      },
      "timeoutSeconds": 600,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "Illumio microsegmentation VEN"
    },
    {
      "id": "elastic-edr",
      "name": "Elastic EDR",
      "priority": "P1.B",
      "owner": "NCSA",
      "category": "Security",
      "folderPath": "P1B-NCSA/Elastic-EDR",
      "installerName": "install.ps1",
      "installerType": "powershell",
      "arguments": "",
      "requiresInput": {
        "TOKEN": "Elastic EDR enrollment token"
      },
      "verify": {
        "method": "service",
        "value": "Elastic Agent"
      },
      "timeoutSeconds": 600,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "NCSA-mandated EDR - requires enrollment token"
    },
    {
      "id": "tenable",
      "name": "Tenable Nessus Agent",
      "priority": "P1.B",
      "owner": "NCSA",
      "category": "Security",
      "folderPath": "P1B-NCSA/Tenable",
      "installerName": "install.ps1",
      "installerType": "powershell",
      "arguments": "",
      "requiresInput": {
        "KEY": "Tenable Nessus license key"
      },
      "verify": {
        "method": "service",
        "value": "Tenable Nessus Agent"
      },
      "timeoutSeconds": 600,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "NCSA-mandated vulnerability scanner - requires license key"
    },
    {
      "id": "veritas",
      "name": "Veritas NetBackup",
      "priority": "P2",
      "owner": "QCAA",
      "category": "Backup",
      "folderPath": "P2-QCAA/Veritas",
      "installerName": "NetBackup.exe",
      "installerType": "exe",
      "arguments": "/silent",
      "requiresInput": {},
      "verify": {
        "method": "service",
        "value": "NetBackup Client Service"
      },
      "timeoutSeconds": 900,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "Backup client"
    },
    {
      "id": "tripwire",
      "name": "Tripwire",
      "priority": "P2",
      "owner": "QCAA",
      "category": "Security",
      "folderPath": "P2-QCAA/Tripwire",
      "installerName": "install.ps1",
      "installerType": "powershell",
      "arguments": "",
      "requiresInput": {
        "KEY": "Tripwire license key"
      },
      "verify": {
        "method": "service",
        "value": "TripwireAgent"
      },
      "timeoutSeconds": 600,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "File integrity monitoring - requires license key"
    },
    {
      "id": "sccm",
      "name": "SCCM Client",
      "priority": "P2",
      "owner": "QCAA",
      "category": "Management",
      "folderPath": "P2-QCAA/SCCM",
      "installerName": "ccmsetup.msi",
      "installerType": "msi",
      "arguments": "/qn SMSSITECODE=AUTO",
      "requiresInput": {},
      "verify": {
        "method": "service",
        "value": "CcmExec"
      },
      "timeoutSeconds": 900,
      "requiresReboot": true,
      "dependsOn": [],
      "enabled": true,
      "notes": "SCCM management client - may require reboot"
    },
    {
      "id": "itam-ucmdb",
      "name": "ITAM UCMDB Agent",
      "priority": "P2",
      "owner": "QCAA",
      "category": "Asset Management",
      "folderPath": "P2-QCAA/ITAM",
      "installerName": "install.ps1",
      "installerType": "powershell",
      "arguments": "",
      "requiresInput": {
        "PORT": "UCMDB probe port",
        "IP": "UCMDB probe IP address"
      },
      "verify": {
        "method": "service",
        "value": "UCMDBAgent"
      },
      "timeoutSeconds": 600,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "Asset inventory agent - requires port and IP"
    },
    {
      "id": "dynatrace",
      "name": "Dynatrace OneAgent",
      "priority": "P3",
      "owner": "QCAA",
      "category": "Monitoring",
      "folderPath": "P3-QCAA/Dynatrace",
      "installerName": "install.ps1",
      "installerType": "powershell",
      "arguments": "",
      "requiresInput": {},
      "verify": {
        "method": "service",
        "value": "Dynatrace OneAgent"
      },
      "timeoutSeconds": 600,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "APM monitoring - optional"
    },
    {
      "id": "nexthink",
      "name": "Nexthink Collector",
      "priority": "P3",
      "owner": "QCAA",
      "category": "Monitoring",
      "folderPath": "P3-QCAA/NexThink",
      "installerName": "NexThinkCollector.exe",
      "installerType": "exe",
      "arguments": "/S",
      "requiresInput": {},
      "verify": {
        "method": "service",
        "value": "Nexthink Collector"
      },
      "timeoutSeconds": 300,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "Endpoint analytics collector"
    },
    {
      "id": "noc-smax",
      "name": "NOC Agent (SMAX)",
      "priority": "P3",
      "owner": "QCAA",
      "category": "Monitoring",
      "folderPath": "P3-QCAA/NOC",
      "installerName": "install.ps1",
      "installerType": "powershell",
      "arguments": "",
      "requiresInput": {},
      "verify": {
        "method": "service",
        "value": "SMAXAgent"
      },
      "timeoutSeconds": 600,
      "requiresReboot": false,
      "dependsOn": [],
      "enabled": true,
      "notes": "NOC team monitoring agent - confirm exact name/type with vendor"
    }
  ]
}
'@
}

function Get-DefaultConfig {
    return (Get-DefaultConfigJson | ConvertFrom-Json)
}

Export-ModuleMember -Function `
    Get-Config, Save-Config, Test-ConfigSchema, Resolve-DependencyOrder, `
    Get-AgentById, New-AgentObject, Add-Agent, Update-Agent, Remove-Agent, `
    Set-AgentEnabled, Get-Setting, Set-Setting, Get-DefaultConfig, `
    Get-DefaultConfigJson, Set-ObjProp

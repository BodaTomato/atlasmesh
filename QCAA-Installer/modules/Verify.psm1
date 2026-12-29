<#
.SYNOPSIS
    Verify.psm1 - Post-install / pre-install verification for QCAA agents.

    Test-AgentInstalled returns a result object:
      .Installed [bool]   - whether the agent appears present
      .Running   [bool]   - service/process running (where applicable)
      .Detail    [string] - human-readable detail for tables/logs

    Supported verify.method values: service | registry | file | process.

    No external dependencies. Built-in cmdlets only.
#>

function New-VerifyResult {
    param([bool]$Installed, [bool]$Running, [string]$Detail)
    return [pscustomobject]@{
        Installed = $Installed
        Running   = $Running
        Detail    = $Detail
    }
}

function Test-AgentInstalled {
    <# Run an agent's verify method. Returns a verify result object.
       If the agent has no verify block, returns Installed=$false with a note. #>
    param([Parameter(Mandatory)] $Agent)

    $verify = $Agent.verify
    if (-not $verify -or -not $verify.method) {
        return (New-VerifyResult $false $false 'no verify method defined')
    }

    $method = ([string]$verify.method).ToLower()
    $value  = [string]$verify.value

    if ([string]::IsNullOrWhiteSpace($value)) {
        return (New-VerifyResult $false $false "verify value missing for method '$method'")
    }

    try {
        switch ($method) {
            'service' {
                $svc = Get-Service -Name $value -ErrorAction SilentlyContinue
                if (-not $svc) {
                    # Fall back to display-name match (config sometimes stores display names).
                    $svc = Get-Service -DisplayName $value -ErrorAction SilentlyContinue | Select-Object -First 1
                }
                if ($svc) {
                    $running = ($svc.Status -eq 'Running')
                    $state = if ($running) { 'running' } else { ([string]$svc.Status).ToLower() }
                    return (New-VerifyResult $true $running ("service `"$value`" $state"))
                }
                return (New-VerifyResult $false $false ("service `"$value`" not found"))
            }
            'registry' {
                if (Test-Path -LiteralPath $value -ErrorAction SilentlyContinue) {
                    return (New-VerifyResult $true $true ("registry `"$value`" present"))
                }
                return (New-VerifyResult $false $false ("registry `"$value`" not found"))
            }
            'file' {
                if (Test-Path -LiteralPath $value -ErrorAction SilentlyContinue) {
                    return (New-VerifyResult $true $true ("file `"$value`" present"))
                }
                return (New-VerifyResult $false $false ("file `"$value`" not found"))
            }
            'process' {
                $procName = $value -replace '\.exe$', ''
                $proc = Get-Process -Name $procName -ErrorAction SilentlyContinue
                if ($proc) {
                    return (New-VerifyResult $true $true ("process `"$value`" running"))
                }
                return (New-VerifyResult $false $false ("process `"$value`" not running"))
            }
            default {
                return (New-VerifyResult $false $false ("unknown verify method '$method'"))
            }
        }
    } catch {
        return (New-VerifyResult $false $false ("verify error: $($_.Exception.Message)"))
    }
}

Export-ModuleMember -Function Test-AgentInstalled, New-VerifyResult

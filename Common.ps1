#requires -Version 7.2
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-AmlAz {
    param([Parameter(Mandatory)][string[]]$Arguments)
    $output = & az @Arguments --only-show-errors --output json
    if ($LASTEXITCODE -ne 0) {
        throw "Azure CLI failed ($LASTEXITCODE): az $($Arguments -join ' ')"
    }
    if (-not $output) { throw 'Azure CLI returned no JSON.' }
    ($output -join "`n") | ConvertFrom-Json -AsHashtable
}

function Get-AmlScope {
    param(
        [string]$SubscriptionId,
        [string]$ResourceGroup,
        [string]$WorkspaceName
    )
    @('--subscription', $SubscriptionId, '--resource-group', $ResourceGroup,
        '--workspace-name', $WorkspaceName)
}

function New-AmlRunDirectory {
    param([Parameter(Mandatory)][string]$OutputDirectory)
    $path = Join-Path $OutputDirectory ("run-{0}-{1}" -f
        (Get-Date -Format 'yyyyMMdd-HHmmss'), ([guid]::NewGuid().ToString('N').Substring(0, 8)))
    (New-Item -ItemType Directory -Path $path -Force).FullName
}

#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)][guid]$SubscriptionId,
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'results'),
    [switch]$PassThru
)
. "$PSScriptRoot\Common.ps1"

$workspaces = @(Invoke-AmlAz @(
    'resource', 'list', '--subscription', $SubscriptionId.ToString(),
    '--resource-type', 'Microsoft.MachineLearningServices/workspaces'
))
$run = New-AmlRunDirectory $OutputDirectory
ConvertTo-Json -InputObject $workspaces -Depth 100 |
    Set-Content (Join-Path $run 'workspaces.json') -Encoding utf8
$instances = [Collections.Generic.List[object]]::new()
$rows = [Collections.Generic.List[object]]::new()
foreach ($workspace in $workspaces) {
    Write-Host "Reading $($workspace.resourceGroup)/$($workspace.name)..."
    $scope = Get-AmlScope $SubscriptionId $workspace.resourceGroup $workspace.name
    try {
        $computes = @(Invoke-AmlAz (@('ml', 'compute', 'list') + $scope))
    }
    catch {
        throw "Inventory incomplete: failed to read $($workspace.resourceGroup)/$($workspace.name). No combined inventory written. Workspace discovery: $run. $($_.Exception.Message)"
    }
    foreach ($compute in $computes) {
        if ($compute.type -ine 'computeinstance') { continue }
        $instances.Add([pscustomobject]@{
            SubscriptionId = $SubscriptionId.ToString()
            ResourceGroup = $workspace.resourceGroup
            WorkspaceName = $workspace.name
            WorkspaceId = $workspace.id
            Compute = $compute
        })
        $metadata = $compute['os_image_metadata']
        if ($null -eq $metadata) {
            Write-Warning "No image metadata returned for $($workspace.name)/$($compute.name); image currency is unknown."
            $metadata = @{}
        }
        $rows.Add([pscustomobject]@{
            SubscriptionId = $SubscriptionId.ToString()
            ResourceGroup = $workspace.resourceGroup
            WorkspaceName = $workspace.name
            Name = $compute.name
            Size = $compute['size']
            State = $compute['state']
            CurrentImage = $metadata['current_image_version']
            LatestImage = $metadata['latest_image_version']
            IsLatestImage = $metadata['is_latest_os_image_version']
        })
    }
}
ConvertTo-Json -InputObject @($instances.ToArray()) -Depth 100 |
    Set-Content (Join-Path $run 'inventory.json') -Encoding utf8
$csv = Join-Path $run 'inventory.csv'
if ($rows.Count -gt 0) {
    $rows | Export-Csv $csv -NoTypeInformation
}
else {
    '"SubscriptionId","ResourceGroup","WorkspaceName","Name","Size","State","CurrentImage","LatestImage","IsLatestImage"' |
        Set-Content $csv -Encoding utf8
}
Write-Host "Found $($instances.Count) compute instances across $($workspaces.Count) workspaces. Reports: $run"
if ($PassThru) {
    [pscustomobject]@{
        ReportDirectory = $run
        WorkspaceCount = $workspaces.Count
        InstanceCount = $instances.Count
    }
}

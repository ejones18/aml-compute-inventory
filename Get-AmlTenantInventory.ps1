#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)][guid]$TenantId,
    [guid[]]$ExpectedSubscriptionIds = @(),
    [string]$OutputDirectory = (Join-Path $PSScriptRoot 'results')
)
. "$PSScriptRoot\Common.ps1"

$accounts = @(Invoke-AmlAz @('account', 'list', '--all'))
$subscriptions = @($accounts | Where-Object { $_.tenantId -eq $TenantId.ToString() })
$run = New-AmlRunDirectory $OutputDirectory
ConvertTo-Json -InputObject $subscriptions -Depth 100 |
    Set-Content (Join-Path $run 'subscriptions.json') -Encoding utf8
Write-Warning 'Discovery uses the Azure CLI account cache and your granted access. Invisible subscriptions/workspaces cannot be detected without an independent baseline; tenant-wide completeness is not verified.'

$coverage = [Collections.Generic.List[object]]::new()
$rows = [Collections.Generic.List[object]]::new()
$instances = [Collections.Generic.List[object]]::new()
foreach ($subscription in $subscriptions) {
    $entry = [pscustomobject]@{
        TenantId = $TenantId.ToString()
        SubscriptionId = $subscription.id
        SubscriptionName = $subscription.name
        Status = 'NotScanned'
        WorkspaceCount = $null
        InstanceCount = $null
        ReportDirectory = ''
        Error = ''
    }
    if ($subscription.state -ne 'Enabled') {
        $entry.Status = 'Unavailable'
        $entry.Error = "Subscription state is $($subscription.state); not scanned."
        Write-Warning "$($subscription.id): $($entry.Error)"
    }
    else {
        Write-Host "Scanning subscription $($subscription.name) ($($subscription.id))..."
        try {
            $result = & "$PSScriptRoot\Get-AmlSubscriptionInventory.ps1" `
                -SubscriptionId $subscription.id `
                -OutputDirectory (Join-Path $run $subscription.id) -PassThru
            $subscriptionRows = @(Import-Csv (Join-Path $result.ReportDirectory 'inventory.csv'))
            $subscriptionInstances = @(Get-Content (Join-Path $result.ReportDirectory 'inventory.json') -Raw |
                ConvertFrom-Json)
            foreach ($row in $subscriptionRows) {
                $rows.Add(($row | Select-Object @{ Name = 'TenantId'; Expression = { $TenantId.ToString() } }, *))
            }
            foreach ($instance in $subscriptionInstances) {
                $instances.Add(($instance | Select-Object @{ Name = 'TenantId'; Expression = { $TenantId.ToString() } }, *))
            }
            $entry.Status = 'Succeeded'
            $entry.WorkspaceCount = $result.WorkspaceCount
            $entry.InstanceCount = $result.InstanceCount
            $entry.ReportDirectory = $result.ReportDirectory
        }
        catch {
            $entry.Status = 'Failed'
            $entry.Error = $_.Exception.Message
            Write-Warning "Subscription $($subscription.id) failed: $($entry.Error)"
        }
    }
    $coverage.Add($entry)
}
foreach ($expectedId in @($ExpectedSubscriptionIds | Sort-Object -Unique)) {
    if (@($subscriptions | Where-Object { $_.id -eq $expectedId.ToString() }).Count -eq 0) {
        $coverage.Add([pscustomobject]@{
            TenantId = $TenantId.ToString()
            SubscriptionId = $expectedId.ToString()
            SubscriptionName = ''
            Status = 'NotDiscovered'
            WorkspaceCount = $null
            InstanceCount = $null
            ReportDirectory = ''
            Error = 'Expected subscription not discovered in this tenant; check access, tenant membership and account cache.'
        })
        Write-Warning "Expected subscription $expectedId was not discovered in tenant $TenantId."
    }
}
ConvertTo-Json -InputObject @($instances.ToArray()) -Depth 100 |
    Set-Content (Join-Path $run 'inventory.json') -Encoding utf8
if ($rows.Count -gt 0) {
    $rows | Export-Csv (Join-Path $run 'inventory.csv') -NoTypeInformation
}
else {
    '"TenantId","SubscriptionId","ResourceGroup","WorkspaceName","Name","Size","State","CurrentImage","LatestImage","IsLatestImage"' |
        Set-Content (Join-Path $run 'inventory.csv') -Encoding utf8
}
if ($coverage.Count -gt 0) {
    $coverage | Export-Csv (Join-Path $run 'coverage.csv') -NoTypeInformation
}
else {
    '"TenantId","SubscriptionId","SubscriptionName","Status","WorkspaceCount","InstanceCount","ReportDirectory","Error"' |
        Set-Content (Join-Path $run 'coverage.csv') -Encoding utf8
}
$incomplete = $subscriptions.Count -eq 0 -or
    @($coverage | Where-Object { $_.Status -ne 'Succeeded' }).Count -gt 0
$summary = [pscustomobject]@{
    TenantId = $TenantId.ToString()
    Status = $(if ($incomplete) { 'Incomplete' } else { 'SucceededWithinVisibleScope' })
    TenantCompletenessVerified = $false
    ExpectedBaselineProvided = $ExpectedSubscriptionIds.Count -gt 0
    DiscoveredSubscriptionCount = $subscriptions.Count
    SuccessfulSubscriptionCount = @($coverage | Where-Object { $_.Status -eq 'Succeeded' }).Count
    InstanceCount = $instances.Count
    Discovery = 'Azure CLI account cache, filtered by tenant; workspace discovery is access-limited.'
}
$summary | ConvertTo-Json | Set-Content (Join-Path $run 'summary.json') -Encoding utf8
if ($incomplete) {
    throw "Tenant inventory incomplete. Partial inventory and coverage reports: $run"
}
Write-Host "Inventoried $($instances.Count) instances across $($subscriptions.Count) visible subscriptions. Tenant completeness is unverified. Reports: $run"

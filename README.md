# Azure ML subscription and tenant inventory

Read-only inventory of Azure Machine Learning **compute instances**, including
stopped instances. Compute clusters and other compute types are excluded.

| Script | Scope |
| --- | --- |
| [Get-AmlSubscriptionInventory.ps1](Get-AmlSubscriptionInventory.ps1) | All visible workspaces across resource groups in one subscription. |
| [Get-AmlTenantInventory.ps1](Get-AmlTenantInventory.ps1) | Visible subscriptions in a tenant, using the subscription script. |

Neither script starts compute, connects over SSH, patches packages, changes
Azure resources, assigns roles or switches the active subscription. Both write
local reports. Keep reports private: they contain resource IDs, user and
network metadata.

## Prerequisites

- PowerShell 7.2 or newer.
- Azure CLI with the `ml` v2 extension installed and working.
- An authenticated Azure CLI session for the intended tenant.
- Permissions to discover workspaces and read their compute.

```powershell
az login --tenant '<tenant-id>'
az extension show --name ml
# If the extension is missing:
az extension add --name ml
```

This directory is self-contained. Keep [Common.ps1](Common.ps1) and both
inventory scripts together; no files from a parent directory are required.

## Permissions and coverage

Azure **Reader** on each subscription is sufficient for these management-plane
reads. Reader inherited from a management group covers its descendant
subscriptions. Reader at the tenant root management group is broad resource
read access; do not request it unless that scope is appropriate.

Contributor, SSH access and Entra Global Administrator are not required.
Entra directory roles alone do not grant Azure resource read access.
The scripts do not request or grant additional permissions.

**A successful scan is not proof of complete tenant or subscription coverage.**
Resources outside the identity's access may be invisible rather than returning
a permission error. Tenant subscription discovery additionally uses the Azure
CLI's cached account list (`az account list --all`), filtered by tenant ID.
Refresh your login for the intended tenant if that list is stale.

Use an administrator-provided subscription baseline to detect missing
subscriptions, and separately verify workspace/resource access. The expected
subscription list cannot detect invisible workspaces within a visible subscription.

## Inventory one subscription

Run these examples from this directory:

```powershell
.\Get-AmlSubscriptionInventory.ps1 `
    -SubscriptionId '11111111-1111-1111-1111-111111111111'
```

| Parameter | Meaning |
| --- | --- |
| `-SubscriptionId` | Required subscription GUID. |
| `-OutputDirectory` | Report parent directory; defaults to `results` beside the script. |
| `-PassThru` | Returns an object containing `ReportDirectory`, `WorkspaceCount` and `InstanceCount` after success. Used by the tenant wrapper. |

For automation:

```powershell
$result = .\Get-AmlSubscriptionInventory.ps1 `
    -SubscriptionId '11111111-1111-1111-1111-111111111111' `
    -OutputDirectory .\reports -PassThru

Import-Csv (Join-Path $result.ReportDirectory 'inventory.csv')
```

Each run gets a unique `run-<timestamp>-<suffix>` directory containing:

- `workspaces.json`: discovered workspaces, including ones with no instances.
- `inventory.csv`: combined compute-instance summary.
- `inventory.json`: array of records with `SubscriptionId`, `ResourceGroup`,
  `WorkspaceName`, `WorkspaceId` and the full CLI compute configuration in `Compute`.

The CSV columns are:

```text
SubscriptionId,ResourceGroup,WorkspaceName,Name,Size,State,CurrentImage,LatestImage,IsLatestImage
```

Workspace reads are sequential. A failed workspace read terminates the script
without writing combined inventory files. Workspace discovery may remain on
disk; it is not a completed inventory. A discovery failure terminates before
a run directory is created.

## Inventory visible subscriptions in a tenant

```powershell
.\Get-AmlTenantInventory.ps1 `
    -TenantId 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
```

With an independent expected-subscription baseline:

```powershell
.\Get-AmlTenantInventory.ps1 `
    -TenantId 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' `
    -ExpectedSubscriptionIds @(
        '11111111-1111-1111-1111-111111111111',
        '22222222-2222-2222-2222-222222222222'
    ) `
    -OutputDirectory .\reports
```

| Parameter | Meaning |
| --- | --- |
| `-TenantId` | Required tenant GUID; subscriptions from other tenants are excluded. |
| `-ExpectedSubscriptionIds` | Optional GUID array used to flag missing subscriptions. This is a coverage check, **not an allowlist**: other visible subscriptions in the tenant are still scanned. |
| `-OutputDirectory` | Report parent directory; defaults to `results` beside the script. |

The tenant run directory contains:

| Report | Contents |
| --- | --- |
| `subscriptions.json` | Cached subscriptions discovered for the specified tenant. |
| `inventory.csv` | Combined instance summary, with `TenantId` prepended to the subscription CSV columns. |
| `inventory.json` | Combined subscription inventory records, with `TenantId` added. |
| `coverage.csv` | Per-subscription status, workspace/instance counts, successful report path and error details. |
| `summary.json` | Overall status, counts and explicit coverage limitations. |
| `<subscription-id>\run-*` | Individual subscription reports, where produced. |

### Coverage status and failures

The wrapper scans enabled subscriptions sequentially and continues after an
individual subscription fails.

| `coverage.csv` status | Meaning |
| --- | --- |
| `Succeeded` | Subscription inventory completed within the identity's visible scope. |
| `Failed` | Subscription inventory or report loading failed; inspect `Error`. |
| `Unavailable` | Subscription state was not `Enabled`; no scan attempted. |
| `NotDiscovered` | An expected subscription ID was absent from discovery for this tenant. Check access, tenant membership and account cache. |

If any subscription is failed, unavailable or not discovered, or no
subscriptions are discovered, the wrapper:

1. Saves the partial inventory, coverage and summary reports.
2. Sets summary `Status` to `Incomplete`.
3. Raises a terminating error so automation does not treat the scan as successful.

Failed subscriptions contribute no instances to the combined inventory; reports
from successful subscriptions remain available. A failure anywhere in one
subscription means its entire inventory is omitted from the tenant aggregate.
If account discovery itself fails, the wrapper terminates without a scan report.

When all discovered subscriptions succeed, summary `Status` is
`SucceededWithinVisibleScope`. `TenantCompletenessVerified` is **always false**,
even when all expected subscription IDs are found.

## Interpret image results

- `IsLatestImage = False` means the instance is not on the latest offered
  Azure ML base image; it is not an installed-package vulnerability assessment.
- Missing image metadata produces blank CSV image fields and a warning:
  currency is **unknown**, not current.
- Zero instances produces `[]` in inventory JSON and a header-only CSV.
  Zero visible workspaces is a valid subscription result, but does not prove
  that no inaccessible workspaces exist.

These scripts do not inspect installed Ubuntu/Python packages or perform
updates.

## License

Licensed under the [MIT License](LICENSE).
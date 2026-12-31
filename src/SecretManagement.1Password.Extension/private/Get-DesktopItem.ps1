# These functions use the 1Password desktop app. Errors are exceptions, for Write-DesktopError.

function Test-DesktopApp {
    param ([System.Collections.IDictionary]$VaultParameters)

    # The parameter is on the left, so that the text "false" is not true
    $VaultParameters.UseDesktopApp -eq $true
}

function Get-DesktopVaultId {
    param ($Client, [System.Collections.IDictionary]$VaultParameters)

    if (!$VaultParameters.OPVault) { throw 'The vault parameter UseDesktopApp also needs OPVault.' }
    $found = @($Client.ListVaults() | Where-Object { $_.Id -eq $VaultParameters.OPVault -or $_.Title -eq $VaultParameters.OPVault })
    if (!$found) { throw "The vault '$($VaultParameters.OPVault)' was not found in 1Password." }
    if ($found.Count -gt 1) { throw "More than one vault has the name '$($VaultParameters.OPVault)'. Use its ID for OPVault." }
    $found[0].Id
}

# Returns the overview of an item, or nothing if it does not exist.
function Find-DesktopItem {
    param ($Client, [string]$VaultId, [string]$Name)

    $found = @($Client.ListItems($VaultId, $false) | Where-Object { $_.Id -eq $Name -or $_.Title -eq $Name })
    if ($found.Count -gt 1) { throw "More than one item matches '$Name'." }
    $found
}

# Returns the items with the property names of op, so that Get-SecretInfo handles both in the same way.
function Get-DesktopItemList {
    param ([System.Collections.IDictionary]$VaultParameters)

    $app = Connect-DesktopVault $VaultParameters
    foreach ($item in $app.Client.ListItems($app.VaultId, $false)) {
        if ($item.Category -notin 'Login', 'Password') { continue }
        [pscustomobject]@{
            id         = $item.Id
            title      = $item.Title
            category   = $item.Category
            created_at = $item.CreatedAt.UtcDateTime
            updated_at = $item.UpdatedAt.UtcDateTime
            tags       = $item.Tags
            urls       = @($item.Urls | ForEach-Object { [pscustomobject]@{ href = $_ } })
        }
    }
}

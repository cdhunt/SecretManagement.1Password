<#
.SYNOPSIS
    Checks that the module can read the vault.
#>
function Test-SecretVault {
    [CmdletBinding()]
    param (
        [string]$VaultName,
        [hashtable]$AdditionalParameters
    )

    $parameters = Get-VaultParameter $VaultName $AdditionalParameters
    if ($null -eq $parameters) { return $false }

    if (!$parameters.AccountName) { Write-Warning 'The 1Password account (AccountName) is missing in the SecretManagement vault parameters.' }
    if (!$parameters.OPVault) { Write-Warning 'The 1Password vault name (OPVault) is missing in the SecretManagement vault parameters.' }

    if (Test-DesktopApp $parameters) {
        try {
            $null = Get-DesktopVaultId (Get-DesktopClient $parameters) $parameters
            return $true
        }
        catch {
            Write-DesktopError 'Cannot read the vault in 1Password' $_
            return $false
        }
    }

    # The list of vaults has no filter for a vault, so select only the account
    $account = @(Get-OpVaultArgument @{ AccountName = $parameters.AccountName })
    $result = Invoke-OpCommand (@('vault', 'list') + $account + '--format', 'json')
    if ($result.ExitCode -ne 0) {
        Write-Error "Cannot read the vaults in 1Password: $($result.StdErr)"
        return $false
    }

    $vaults = $result.StdOut | ConvertFrom-Json
    if (!$vaults) {
        Write-Error 'There are no vaults in 1Password.'
        return $false
    }
    if ($parameters.OPVault -and $vaults.name -notcontains $parameters.OPVault -and $vaults.id -notcontains $parameters.OPVault) {
        Write-Error "The vault '$($parameters.OPVault)' was not found in 1Password."
        return $false
    }
    $true
}

# Returns the arguments of op that select the account and the vault.
function Get-OpVaultArgument {
    param ([System.Collections.IDictionary]$VaultParameters)

    if ($VaultParameters.AccountName) { '--account', [string]$VaultParameters.AccountName }
    if ($VaultParameters.OPVault) { '--vault', [string]$VaultParameters.OPVault }
}

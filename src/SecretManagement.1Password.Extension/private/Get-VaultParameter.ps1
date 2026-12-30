# Returns the parameters that the vault was registered with. SecretManagement normally passes them to each command.
function Get-VaultParameter {
    param (
        [string]$VaultName,
        [hashtable]$AdditionalParameters
    )

    if ($null -ne $AdditionalParameters) { return $AdditionalParameters }

    $vault = if ($VaultName) { Get-SecretVault -Name $VaultName -ErrorAction SilentlyContinue }
    if (!$vault) {
        Write-Error "The SecretManagement vault '$VaultName' is not registered."
        return
    }
    # A vault without parameters is valid, and must differ from a missing vault
    if ($vault.VaultParameters) { $vault.VaultParameters } else { @{} }
}

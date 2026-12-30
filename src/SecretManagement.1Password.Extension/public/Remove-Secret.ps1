<#
.SYNOPSIS
    Moves a 1Password item to the archive.
#>
function Remove-Secret {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param (
        [string]$Name,
        [string]$VaultName,
        [hashtable]$AdditionalParameters
    )

    $parameters = Get-VaultParameter $VaultName $AdditionalParameters
    if ($null -eq $parameters) { return $false }

    $result = Invoke-OpCommand (@('item', 'delete', $Name) + @(Get-OpVaultArgument $parameters) + '--archive')
    if ($result.ExitCode -ne 0) {
        Write-Error "Cannot remove '$Name' from 1Password: $($result.StdErr)"
        return $false
    }
    $true
}

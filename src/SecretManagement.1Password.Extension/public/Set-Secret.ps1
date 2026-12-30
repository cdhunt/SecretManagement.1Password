<#
.SYNOPSIS
    Creates a 1Password item, or changes the item with this name.
.DESCRIPTION
    A PSCredential creates a login. A string, a SecureString, a number or another value type creates a password.
#>
function Set-Secret {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [CmdletBinding()]
    param (
        [string]$Name,
        [object]$Secret,
        [string]$VaultName,
        [hashtable]$AdditionalParameters
    )

    $parameters = Get-VaultParameter $VaultName $AdditionalParameters
    if ($null -eq $parameters) { return $false }

    $category = 'Password'
    if ($Secret -is [pscredential]) {
        $category = 'Login'
        $values = "username=$($Secret.UserName)", "password=$($Secret.GetNetworkCredential().Password)"
    }
    elseif ($Secret -is [securestring]) {
        $values = "password=$([System.Net.NetworkCredential]::new('', $Secret).Password)"
    }
    elseif ($Secret -is [string] -or $Secret -is [valuetype]) { $values = "password=$Secret" }
    else {
        $type = if ($null -eq $Secret) { 'null' } else { $Secret.GetType().Name }
        Write-Error "Cannot store '$Name' in 1Password. The type $type is not supported. Use a string, a SecureString or a PSCredential."
        return $false
    }

    $target = @(Get-OpVaultArgument $parameters)
    $existing = Invoke-OpCommand (@('item', 'get', $Name) + $target + '--format', 'json')
    if ($existing.ExitCode -eq 0) {
        Write-Verbose "Changing the item '$Name'"
        $arguments = 'item', 'edit', ($existing.StdOut | ConvertFrom-Json).id
    }
    elseif (Test-ItemNotFound $existing) {
        Write-Verbose "Creating the item '$Name'"
        $arguments = 'item', 'create', "--category=$category", "--title=$Name"
    }
    else {
        # For example, more than one item has this name
        Write-Error "Cannot store '$Name' in 1Password: $($existing.StdErr)"
        return $false
    }

    $result = Invoke-OpCommand ($arguments + $target + '--format', 'json' + $values)
    if ($result.ExitCode -ne 0) {
        Write-Error "Cannot store '$Name' in 1Password: $($result.StdErr)"
        return $false
    }
    $true
}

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
        [hashtable]$AdditionalParameters,

        # Without this parameter, SecretManagement removes the item again if there is metadata, also an item that existed before
        [hashtable]$Metadata
    )

    $parameters = Get-VaultParameter $VaultName $AdditionalParameters
    if ($null -eq $parameters) { return $false }

    $category = 'Password'
    if ($Secret -is [pscredential]) {
        $category = 'Login'
        # Not GetNetworkCredential().UserName, because that removes a domain
        $username = $Secret.UserName
        $password = $Secret.GetNetworkCredential().Password
    }
    elseif ($Secret -is [securestring]) {
        $password = [System.Net.NetworkCredential]::new('', $Secret).Password
    }
    elseif ($Secret -is [string] -or $Secret -is [valuetype]) { $password = "$Secret" }
    else {
        $type = if ($null -eq $Secret) { 'null' } else { $Secret.GetType().Name }
        Write-Error "Cannot store '$Name' in 1Password. The type $type is not supported. Use a string, a SecureString or a PSCredential."
        return $false
    }

    # 1Password sets these itself. A SecretInformation from Get-SecretInfo has them.
    $lost = @($Metadata.Keys | Where-Object { $_ -notin 'Id', 'Version', 'Created', 'Updated', 'AdditionalInformation' } | Sort-Object)
    if ($lost) { Write-Warning "This module cannot store metadata in 1Password. It stores '$Name' without: $($lost -join ', ')" }

    if (Test-DesktopApp $parameters) {
        try {
            if (Set-DesktopSecret $parameters $Name $category $username $password) { return $true }
        }
        catch {
            Write-DesktopError "Cannot store '$Name' in 1Password" $_
            return $false
        }
        Write-Verbose "Using the 1Password CLI, because changing '$Name' with the desktop app could remove a passkey"
    }

    $values = @(if ($category -eq 'Login') { "username=$username" }) + "password=$password"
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

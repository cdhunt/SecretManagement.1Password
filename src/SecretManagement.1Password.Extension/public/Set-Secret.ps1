<#
.SYNOPSIS
    Creates a 1Password item, or changes the item with this name.
.DESCRIPTION
    A PSCredential creates a login. A string, a SecureString, a number or another value type creates a password. The
    metadata sets the website, the tags, the notes and custom text fields.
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

    try { $detail = ConvertTo-ItemDetail $Metadata }
    catch {
        Write-Error "Cannot store '$Name' in 1Password: $($_.Exception.Message)"
        return $false
    }

    if (Test-DesktopApp $parameters) {
        try {
            if (Set-DesktopSecret $parameters $Name $category $username $password $detail) { return $true }
        }
        catch {
            Write-DesktopError "Cannot store '$Name' in 1Password" $_
            return $false
        }
        Write-Verbose "Using the 1Password CLI, because changing '$Name' with the desktop app could remove a passkey"
    }

    $options = @(Get-OpVaultArgument $parameters) + '--format', 'json'
    try {
        $existing = Find-OpItem $Name @(Get-OpVaultArgument $parameters)
        if ($existing) {
            Write-Verbose "Changing the item '$Name'"
            Assert-TextField $existing $detail
            # Not as JSON, because op would remove a passkey
            $values = @(if ($category -eq 'Login') { "username=$username" }) + "password=$password" + @(ConvertTo-DetailArgument $detail)
            $result = Invoke-OpCommand (@('item', 'edit', $existing.id) + $options + $values) -NoInput
        }
        else {
            Write-Verbose "Creating the item '$Name'"
            $template = ConvertTo-ItemTemplate $Name $category $username $password $detail
            $result = Invoke-OpCommand (@('item', 'create', '-') + $options) -InputText $template
        }
        if ($result.ExitCode -ne 0) { throw $result.StdErr }
    }
    catch {
        Write-Error "Cannot store '$Name' in 1Password: $($_.Exception.Message)"
        return $false
    }
    $true
}

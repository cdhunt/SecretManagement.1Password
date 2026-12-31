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

    $desktop = Test-DesktopApp $parameters
    $target = @(Get-OpVaultArgument $parameters)
    try {
        $fields = @(ConvertTo-MetadataArgument $Metadata)
        # The app needs op only for metadata
        if (!$desktop -or $fields) {
            $existing = Find-OpItem $Name $target
            Assert-TextField $existing $Metadata
        }
    }
    catch {
        Write-Error "Cannot store '$Name' in 1Password: $($_.Exception.Message)"
        return $false
    }

    if ($desktop) {
        try { $stored = Set-DesktopSecret $parameters $Name $category $username $password }
        catch {
            Write-DesktopError "Cannot store '$Name' in 1Password" $_
            return $false
        }
        if ($stored) {
            if (!$fields) { return $true }
            # The secret is stored, so these arguments do not have it
            $id = if ($existing) { $existing.id } else { $Name }
            $result = Invoke-OpCommand (@('item', 'edit', $id) + $target + '--format', 'json' + $fields)
            if ($result.ExitCode -eq 0) { return $true }
            Write-Error "Stored the secret '$Name' in 1Password, but not its metadata: $($result.StdErr)"
            return $false
        }

        Write-Verbose "Using the 1Password CLI, because changing '$Name' with the desktop app could remove a passkey"
        if (!$fields) {
            try { $existing = Find-OpItem $Name $target }
            catch {
                Write-Error "Cannot store '$Name' in 1Password: $($_.Exception.Message)"
                return $false
            }
        }
    }

    $values = @(if ($category -eq 'Login') { "username=$username" }) + "password=$password" + $fields
    if ($existing) {
        Write-Verbose "Changing the item '$Name'"
        $arguments = 'item', 'edit', $existing.id
    }
    else {
        Write-Verbose "Creating the item '$Name'"
        $arguments = 'item', 'create', "--category=$category", "--title=$Name"
    }

    $result = Invoke-OpCommand ($arguments + $target + '--format', 'json' + $values)
    if ($result.ExitCode -ne 0) {
        Write-Error "Cannot store '$Name' in 1Password: $($result.StdErr)"
        return $false
    }
    $true
}

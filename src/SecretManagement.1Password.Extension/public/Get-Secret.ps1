<#
.SYNOPSIS
    Gets the secret of a 1Password item.
.DESCRIPTION
    An item with a user name and a password is a PSCredential. An item with only a password is a SecureString. If the
    item has a one-time password, the result is a hashtable that also has the current code as totp.
#>
function Get-Secret {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Filter')]
    [CmdletBinding()]
    param (
        [string]$Name,
        [string]$Filter,
        [string]$VaultName,
        [switch]$AsPlainText,
        [hashtable]$AdditionalParameters
    )

    $parameters = Get-VaultParameter $VaultName $AdditionalParameters
    if ($null -eq $parameters) { return }

    $result = Invoke-OpCommand (@('item', 'get', $Name) + @(Get-OpVaultArgument $parameters) + '--format', 'json')
    if (Test-ItemNotFound $result) {
        Write-Verbose $result.StdErr
        return
    }
    if ($result.ExitCode -ne 0) {
        Write-Error "Cannot get the secret '$Name' from 1Password: $($result.StdErr)"
        return
    }

    $fields = ($result.StdOut | ConvertFrom-Json).fields
    $username = $fields | Where-Object id -EQ 'username' | Select-Object -First 1 -ExpandProperty value -ErrorAction Ignore
    $password = $fields | Where-Object id -EQ 'password' | Select-Object -First 1 -ExpandProperty value -ErrorAction Ignore
    $totp = $fields | Where-Object type -EQ 'OTP' | Select-Object -First 1 -ExpandProperty totp -ErrorAction Ignore

    if ($username -and !$password) { return @{ UserName = $username } }

    $secure = if ($password) { [System.Net.NetworkCredential]::new('', $password).SecurePassword }
    if ($AsPlainText) {
        if (!$totp) { return $password }
        if ($username) { return @{ UserName = $username; Password = $password; totp = $totp } }
        return @{ Password = $password; totp = $totp }
    }

    if ($username) {
        $credential = [pscredential]::new($username, $secure)
        if ($totp) { return @{ Credentials = $credential; totp = $totp } }
        return $credential
    }
    if ($totp) { return @{ Password = $secure; totp = $totp } }
    $secure
}

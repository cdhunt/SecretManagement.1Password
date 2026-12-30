# Stores a secret with the 1Password desktop app. Returns $false if the caller has to use op: the SDKs of 1Password do not
# support passkeys, and changing a login could remove one.
function Set-DesktopSecret {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingUsernameAndPasswordParams', '')]
    param (
        [System.Collections.IDictionary]$VaultParameters,
        [string]$Name,
        [string]$Category,
        [string]$UserName,
        [string]$Password
    )

    $client = Get-DesktopClient $VaultParameters
    $vault = Get-DesktopVaultId $client $VaultParameters
    $existing = Find-DesktopItem $client $vault $Name

    if (!$existing) {
        $fields = @(
            if ($Category -eq 'Login') { [OnePassword.Desktop.ItemField]::new('username', $UserName, 'Text') }
            [OnePassword.Desktop.ItemField]::new('password', $Password, 'Concealed')
        )
        $null = $client.CreateItem($vault, $Category, $Name, [OnePassword.Desktop.ItemField[]]$fields)
        return $true
    }

    if ($Category -ne 'Password' -or $existing.Category -ne 'Password') { return $false }
    $item = $client.GetItem($vault, $existing.Id)
    $item.SetField('password', $Password, 'Concealed')
    $null = $client.UpdateItem($item)
    $true
}

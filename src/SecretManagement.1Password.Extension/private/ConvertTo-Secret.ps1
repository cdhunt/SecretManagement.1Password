# Chooses the type of the result from the values that an item has.
function ConvertTo-Secret {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingUsernameAndPasswordParams', '')]
    param (
        [string]$UserName,
        [string]$Password,
        [string]$Totp,
        [switch]$AsPlainText
    )

    # SecretManagement changes a string in a hashtable to a SecureString, but not a string in a PSObject. These two values
    # have always been text for the user.
    $userText = [psobject]::AsPSObject($UserName)
    $code = [psobject]::AsPSObject($Totp)

    if ($UserName -and !$Password) { return @{ UserName = $userText } }

    if ($AsPlainText) {
        if (!$Totp) { return $Password }
        if ($UserName) { return @{ UserName = $userText; Password = $Password; totp = $code } }
        return @{ Password = $Password; totp = $code }
    }

    $secure = if ($Password) { [System.Net.NetworkCredential]::new('', $Password).SecurePassword }
    if ($UserName) {
        $credential = [pscredential]::new($UserName, $secure)
        if ($Totp) { return @{ Credentials = $credential; totp = $code } }
        return $credential
    }
    if ($Totp) { return @{ Password = $secure; totp = $code } }
    $secure
}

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
        [string]$Password,
        # From ConvertTo-ItemDetail
        [hashtable]$Detail
    )

    $app = Connect-DesktopVault $VaultParameters
    $client = $app.Client
    $vault = $app.VaultId
    $existing = Find-DesktopItem $client $vault $Name

    if (!$existing) {
        $item = [OnePassword.Desktop.NewItem]::new($Category, $Name)
        if ($Category -eq 'Login') { $item.Fields.Add([OnePassword.Desktop.ItemField]::new('username', $UserName, 'Text')) }
        $item.Fields.Add([OnePassword.Desktop.ItemField]::new('password', $Password, 'Concealed'))
        foreach ($field in $Detail.Fields.GetEnumerator()) { $item.Fields.Add((New-DesktopField $field.Key $field.Value)) }
        foreach ($url in $Detail.Urls) { $item.Urls.Add($url) }
        foreach ($tag in $Detail.Tags) { $item.Tags.Add($tag) }
        $item.Notes = $Detail.Notes
        $null = $client.CreateItem($vault, $item)
        return $true
    }

    if ($Category -ne 'Password' -or $existing.Category -ne 'Password') { return $false }
    $item = $client.GetItem($vault, $existing.Id)
    Assert-TextField $item $Detail
    $item.SetField('password', $Password, 'Concealed')
    foreach ($field in $Detail.Fields.GetEnumerator()) {
        $found = @($item.Fields | Where-Object { $_.Title -eq $field.Key -or $_.Id -eq $field.Key })
        if ($found.Count -gt 1) { throw "The item has more than one field with the name '$($field.Key)'." }
        if ($found) { $found[0].Value = $field.Value } else { $item.AddField((New-DesktopField $field.Key $field.Value)) }
    }
    if ($Detail.ContainsKey('Urls')) { $item.SetUrls($Detail.Urls) }
    if ($Detail.ContainsKey('Tags')) { $item.SetTags($Detail.Tags) }
    if ($Detail.ContainsKey('Notes')) { $item.Notes = $Detail.Notes }
    $null = $client.UpdateItem($item)
    $true
}

# A custom field must be in a section. Its title can have any characters, but its ID cannot.
function New-DesktopField {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param ([string]$Name, [string]$Value)

    $field = [OnePassword.Desktop.ItemField]::new([guid]::NewGuid().ToString('n'), $Value, 'Text', 'Details')
    $field.Title = $Name
    $field
}

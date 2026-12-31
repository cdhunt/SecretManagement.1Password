# Returns a new item as JSON for the input of op, so that the secret is not a command-line argument.
function ConvertTo-ItemTemplate {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingPlainTextForPassword', '')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingUsernameAndPasswordParams', '')]
    param (
        [string]$Name,
        [string]$Category,
        [string]$UserName,
        [string]$Password,
        # From ConvertTo-ItemDetail
        [hashtable]$Detail
    )

    $item = @{
        title    = $Name
        category = $Category.ToUpperInvariant()
        fields   = @(
            if ($Category -eq 'Login') { @{ id = 'username'; type = 'STRING'; purpose = 'USERNAME'; label = 'username'; value = $UserName } }
            @{ id = 'password'; type = 'CONCEALED'; purpose = 'PASSWORD'; label = 'password'; value = $Password }
            if ($Detail.Notes) { @{ id = 'notesPlain'; type = 'STRING'; purpose = 'NOTES'; label = 'notesPlain'; value = $Detail.Notes } }
            foreach ($field in $Detail.Fields.GetEnumerator()) {
                @{ id = [guid]::NewGuid().ToString('n'); type = 'STRING'; label = $field.Key; value = $field.Value; section = @{ id = 'Details' } }
            }
        )
    }
    if ($Detail.Fields.Count) { $item.sections = @(@{ id = 'Details'; label = 'Details' }) }
    if ($Detail.Tags) { $item.tags = $Detail.Tags }
    if ($Detail.Urls) { $item.urls = @(foreach ($url in $Detail.Urls) { @{ href = $url; primary = $url -eq $Detail.Urls[0] } }) }
    ConvertTo-Json $item -Depth 5 -Compress
}

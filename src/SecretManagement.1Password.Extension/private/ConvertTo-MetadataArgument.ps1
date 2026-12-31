# These functions store metadata as fields of an item. Errors are exceptions.

# The metadata that is not a custom field. 1Password sets the first five itself, and a SecretInformation from Get-SecretInfo
# has them.
$script:StandardMetadata = 'Id', 'Version', 'Created', 'Updated', 'AdditionalInformation', 'Urls', 'Tags', 'Notes'

# Returns the arguments of op that store the metadata.
function ConvertTo-MetadataArgument {
    param ([hashtable]$Metadata)

    if (!$Metadata) { return }

    foreach ($entry in $Metadata.GetEnumerator()) {
        $name = [string]$entry.Key
        $value = $entry.Value
        if ($name -eq 'Urls') {
            $urls = @($value | Where-Object { $_ })
            if ($urls.Count -ne 1) { throw "Urls has $($urls.Count) addresses, but the 1Password CLI stores exactly one." }
            "--url=$($urls[0])"
        }
        elseif ($name -eq 'Tags') {
            $tags = @($value | Where-Object { $_ })
            if ($tags -match ',') { throw 'A tag cannot contain a comma.' }
            # No tags removes the tags that the item has
            "--tags=$($tags -join ',')"
        }
        elseif ($name -eq 'Notes') { "notesPlain=$value" }
        elseif ($name -notin $script:StandardMetadata) {
            if (!$name.Trim() -or $name.StartsWith('-')) { throw "'$name' cannot be the name of a field." }
            # These would replace the secret
            if ($name -in 'username', 'password', 'notesPlain') { throw "The metadata cannot have '$name', because it is a standard field of the item." }

            $text = if ($value -is [datetime] -or $value -is [DateTimeOffset]) { $value.ToString('o') }
            elseif ($null -eq $value -or $value -is [string] -or $value -is [valuetype]) { "$value" }
            else { throw "The metadata '$name' has the type $($value.GetType().Name). Use text, a number, a date or a boolean." }
            "$($name -replace '([\\.=])', '\$1')[text]=$text"
        }
    }
}

# Checks that the metadata does not change a field of another type. That would make a hidden value visible.
function Assert-TextField {
    param ($Item, [hashtable]$Metadata)

    if (!$Metadata) { return }
    # Not the property Keys, because the metadata can have an entry with that name
    $names = @($Metadata.GetEnumerator() | ForEach-Object { [string]$_.Key } | Where-Object { $_ -notin $script:StandardMetadata })
    foreach ($field in $Item.fields) {
        if ($field.type -ne 'STRING' -and ($field.label -in $names -or $field.id -in $names)) {
            throw "The field '$($field.label)' is not a text field, so metadata cannot change it."
        }
    }
}

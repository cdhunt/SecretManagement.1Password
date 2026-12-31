# These functions store metadata in an item. Errors are exceptions.

# The metadata that is not a custom field. 1Password sets the first five itself, and a SecretInformation from Get-SecretInfo
# has them.
$script:StandardMetadata = 'Id', 'Version', 'Created', 'Updated', 'AdditionalInformation', 'Urls', 'Tags', 'Notes'

# Checks the metadata. Returns a hashtable that has Urls, Tags and Notes only if they are given, and always has Fields.
function ConvertTo-ItemDetail {
    param ([hashtable]$Metadata)

    $detail = @{ Fields = [ordered]@{} }
    if (!$Metadata) { return $detail }

    foreach ($entry in $Metadata.GetEnumerator()) {
        $name = [string]$entry.Key
        $value = $entry.Value
        if ($name -in 'Urls', 'Tags') { $detail[$name] = [string[]]@($value | Where-Object { $_ }) }
        elseif ($name -eq 'Notes') { $detail.Notes = "$value" }
        elseif ($name -notin $script:StandardMetadata) {
            if (!$name.Trim() -or $name.StartsWith('-')) { throw "'$name' cannot be the name of a field." }
            # These would replace the secret
            if ($name -in 'username', 'password', 'notesPlain') { throw "The metadata cannot have '$name', because it is a standard field of the item." }

            $detail.Fields[$name] = if ($value -is [datetime] -or $value -is [DateTimeOffset]) { $value.ToString('o') }
            elseif ($null -eq $value -or $value -is [string] -or $value -is [valuetype]) { "$value" }
            else { throw "The metadata '$name' has the type $($value.GetType().Name). Use text, a number, a date or a boolean." }
        }
    }
    $detail
}

# Returns the arguments of op that store the details.
function ConvertTo-DetailArgument {
    param ([hashtable]$Detail)

    if ($Detail.ContainsKey('Urls')) {
        if ($Detail.Urls.Count -ne 1) { throw "Urls has $($Detail.Urls.Count) addresses, but the 1Password CLI stores exactly one." }
        "--url=$($Detail.Urls[0])"
    }
    if ($Detail.ContainsKey('Tags')) {
        if ($Detail.Tags -match ',') { throw 'The 1Password CLI cannot store a tag with a comma.' }
        # No tags removes the tags that the item has
        "--tags=$($Detail.Tags -join ',')"
    }
    if ($Detail.ContainsKey('Notes')) { "notesPlain=$($Detail.Notes)" }
    foreach ($field in $Detail.Fields.GetEnumerator()) { "$($field.Key -replace '([\\.=])', '\$1')[text]=$($field.Value)" }
}

# Checks that the metadata does not change a field of another type. That would make a hidden value visible. The type is
# STRING in op, and Text in the desktop app.
function Assert-TextField {
    param ($Item, [hashtable]$Detail)

    $names = @($Detail.Fields.GetEnumerator() | ForEach-Object { $_.Key })
    foreach ($field in $Item.fields) {
        $label, $type = if ($field.fieldType) { $field.title, $field.fieldType } else { $field.label, $field.type }
        if ($type -notin 'STRING', 'Text' -and ($label -in $names -or $field.id -in $names)) {
            throw "The field '$label' is not a text field, so metadata cannot change it."
        }
    }
}

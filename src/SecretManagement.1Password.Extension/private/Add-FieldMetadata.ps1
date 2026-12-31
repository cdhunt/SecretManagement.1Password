# Adds the notes and the custom text fields of an item to its metadata. It leaves out hidden fields, which can be secrets.
function Add-FieldMetadata {
    param (
        [hashtable]$Metadata,
        [System.Collections.IDictionary]$VaultParameters,
        [string]$Id
    )

    if (Test-DesktopApp $VaultParameters) {
        $app = Connect-DesktopVault $VaultParameters
        $item = $app.Client.GetItem($app.VaultId, $Id)
        $notes = $item.Notes
        $fields = $item.Fields | Where-Object { $_.FieldType -eq 'Text' -and $_.SectionId } |
            ForEach-Object { [pscustomobject]@{ label = $_.Title; value = $_.Value } }
    }
    else {
        $all = (Find-OpItem $Id @(Get-OpVaultArgument $VaultParameters)).fields
        $notes = $all | Where-Object id -EQ 'notesPlain' | Select-Object -First 1 -ExpandProperty value -ErrorAction Ignore
        # A login can also have fields without a section, from the form of its website
        $fields = $all | Where-Object { $_.type -eq 'STRING' -and $_.section }
    }

    if ($notes) { $Metadata.Notes = $notes }
    foreach ($field in $fields) {
        if ($field.label -and $field.value -and $field.label -notin $script:StandardMetadata -and !$Metadata.ContainsKey($field.label)) {
            $Metadata[$field.label] = $field.value
        }
    }
}

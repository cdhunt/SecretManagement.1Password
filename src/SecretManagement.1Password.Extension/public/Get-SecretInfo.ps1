using namespace Microsoft.PowerShell.SecretManagement

<#
.SYNOPSIS
    Lists the logins and passwords in 1Password, with their metadata but without their secrets.
#>
function Get-SecretInfo {
    [CmdletBinding()]
    param (
        [string]$VaultName,
        [string]$Filter,
        [hashtable]$AdditionalParameters
    )

    $parameters = Get-VaultParameter $VaultName $AdditionalParameters
    if ($null -eq $parameters) { return }

    if (Test-DesktopApp $parameters) {
        try { $items = @(Get-DesktopItemList $parameters) }
        catch {
            Write-DesktopError 'Cannot list the items in 1Password' $_
            return
        }
    }
    else {
        $arguments = @('item', 'list') + @(Get-OpVaultArgument $parameters) + '--categories', 'LOGIN,PASSWORD', '--format', 'json'
        $result = Invoke-OpCommand $arguments
        if ($result.ExitCode -ne 0) {
            Write-Error "Cannot list the items in 1Password: $($result.StdErr)"
            return
        }
        # Windows PowerShell writes a JSON array as one object, so assign it before the loop
        $items = $result.StdOut | ConvertFrom-Json
    }

    if (!$Filter) { $Filter = '*' }
    # SecretManagement does not accept two secrets with the same name, but 1Password does
    $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($item in $items) {
        if ($item.title -notlike $Filter) { continue }
        if (!$names.Add($item.title)) {
            Write-Verbose "Skipped another item with the name '$($item.title)'"
            continue
        }

        $type = switch ($item.category) {
            'LOGIN' { [SecretType]::PSCredential }
            'PASSWORD' { [SecretType]::SecureString }
            default { [SecretType]::Unknown }
        }

        $metadata = @{}
        if ($item.id) { $metadata.Id = $item.id }
        if ($item.version) { $metadata.Version = [int]$item.version }
        # A date is a string in Windows PowerShell
        if ($item.created_at) { $metadata.Created = ([datetime]$item.created_at).ToUniversalTime() }
        if ($item.updated_at) { $metadata.Updated = ([datetime]$item.updated_at).ToUniversalTime() }
        if ($item.additional_information) { $metadata.AdditionalInformation = $item.additional_information }
        if ($item.urls) { $metadata.Urls = [string[]]@($item.urls | ForEach-Object { $_.href }) }
        if ($item.tags) { $metadata.Tags = [string[]]@($item.tags) }
        # This needs another call for each item, so only do it for a single one
        if (![WildcardPattern]::ContainsWildcardCharacters($Filter)) {
            try { Add-FieldMetadata $metadata $parameters $item.id }
            catch { Write-Error "Cannot read the fields of '$($item.title)' in 1Password: $($_.Exception.GetBaseException().Message)" }
        }

        # This is the name of the vault in SecretManagement, because the result can be the input of Get-Secret
        [SecretInformation]::new($item.title, $type, $VaultName, $metadata)
    }
}

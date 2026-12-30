# One client for each account. The app asks the user again for each new client.
$script:DesktopClients = @{}
# The IDs of the accounts. They stay when a client is removed, because op cannot find them while the app is closed.
$script:DesktopAccounts = @{}

function Import-DesktopLibrary {
    if (!('OnePassword.Desktop.OnePasswordClient' -as [type])) {
        Add-Type -Path (Join-Path (Split-Path $PSScriptRoot) 'lib/OnePassword.Desktop.dll')
    }
}

# Returns the client that uses the 1Password desktop app. Errors are exceptions, for Write-DesktopError.
function Get-DesktopClient {
    param ([System.Collections.IDictionary]$VaultParameters)

    Import-DesktopLibrary
    $name = [string]$VaultParameters.AccountName
    if (!$script:DesktopClients[$name]) {
        $version = [string]$MyInvocation.MyCommand.Module.Version
        if (!$script:DesktopAccounts[$name]) { $script:DesktopAccounts[$name] = Resolve-DesktopAccount $name }
        $script:DesktopClients[$name] = [OnePassword.Desktop.OnePasswordClient]::new($script:DesktopAccounts[$name], 'SecretManagement.1Password', $version)
    }
    $script:DesktopClients[$name]
}

# Ends the sessions. The next command connects again.
function Clear-DesktopClient {
    foreach ($client in @($script:DesktopClients.Values)) { $client.Dispose() }
    $script:DesktopClients.Clear()
}

# Returns the client and the ID of the vault, which every command needs first.
function Connect-DesktopVault {
    param ([System.Collections.IDictionary]$VaultParameters)

    $client = Get-DesktopClient $VaultParameters
    try { $vault = Get-DesktopVaultId $client $VaultParameters }
    catch {
        # Locking the app ends the session. The app does not report this as an expired session, so the client does not
        # connect again by itself.
        if ($_.Exception.GetBaseException().Message -notmatch 'invalid client id') { throw }
        Clear-DesktopClient
        $client = Get-DesktopClient $VaultParameters
        $vault = Get-DesktopVaultId $client $VaultParameters
    }
    [pscustomobject]@{ Client = $client; VaultId = $vault }
}

# Reports an error of the app. The next command connects again, because the app can have been closed.
function Write-DesktopError {
    [CmdletBinding()]
    param (
        [string]$Message,
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    Clear-DesktopClient
    # The outer exception only says which method failed
    Write-Error "${Message}: $($ErrorRecord.Exception.GetBaseException().Message)"
}

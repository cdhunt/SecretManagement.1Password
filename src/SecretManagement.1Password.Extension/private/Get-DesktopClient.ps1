# One client for each account. The app asks the user again for each new client.
$script:DesktopClients = @{}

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
        $account = Resolve-DesktopAccount $name
        $script:DesktopClients[$name] = [OnePassword.Desktop.OnePasswordClient]::new($account, 'SecretManagement.1Password', $version)
    }
    $script:DesktopClients[$name]
}

# Reports an error of the app. The next command connects again, because the app can have been closed.
function Write-DesktopError {
    [CmdletBinding()]
    param (
        [string]$Message,
        [System.Management.Automation.ErrorRecord]$ErrorRecord
    )

    foreach ($client in @($script:DesktopClients.Values)) { $client.Dispose() }
    $script:DesktopClients.Clear()
    # The outer exception only says which method failed
    Write-Error "${Message}: $($ErrorRecord.Exception.GetBaseException().Message)"
}

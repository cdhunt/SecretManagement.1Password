#! /usr/bin/pwsh
#Requires -Version 7.6

<#
.SYNOPSIS
    Builds, tests and publishes SecretManagement.1Password with bob.builder.
.EXAMPLE
    ./build.ps1 Build, Test
.EXAMPLE
    $env:OP_TEST_VAULT = 'DevTest'; ./build.ps1 Integration

    Runs the tests that create and delete items in a real 1Password vault.
#>
[CmdletBinding()]
param (
    # Version, Changelog, Module, Clean, Build, Test, Integration or Publish
    [Parameter(Position = 0)]
    [string[]] $Target = 'Build',

    # The default comes from nbgv, if it is installed
    [version] $Version,

    [string] $Prerelease,

    # Test or publish the module in publish/, instead of assembling it
    [switch] $Prebuilt,

    # Runs the tests in another shell: powershell for Windows PowerShell 5.1
    [string] $TestShell,

    [string] $Progress = 'Auto'
)

if (!(Get-Module bob.builder -ListAvailable | Where-Object { $_.Version -ge '1.1' -and $_.Version -lt '2.0' })) {
    Install-PSResource -Name bob.builder -Version '[1.1,2.0)' -Repository PSGallery -TrustRepository
}
Import-Module bob.builder -MinimumVersion 1.1 -MaximumVersion 1.999.999

$PSBoundParameters.Remove('Target') | Out-Null
Invoke-ModuleBuild $Target @PSBoundParameters -Changelog Changelog.md -Settings @{
    Name     = 'SecretManagement.1Password'
    # SecretManagement looks for the commands in a nested module with this name
    Files    = 'src/SecretManagement.1Password.Extension'
    DotNet   = @{
        Project     = 'src/dotnet/dependencies.csproj'
        Destination = 'SecretManagement.1Password.Extension/lib'
        Include     = 'OnePassword.Desktop.dll'
        SetVersion  = $false
    }
    Manifest = @{
        Author               = 'Chris Hunt'
        CompanyName          = 'Chris Hunt'
        Copyright            = '(c) Chris Hunt. All rights reserved.'
        CompatiblePSEditions = 'Desktop', 'Core'
        Description          = 'SecretManagement extension for 1Password'
        GUID                 = '4c9df238-a61e-4398-9d30-aaaa67273193'
        LicenseUri           = 'https://github.com/cdhunt/SecretManagement.1Password/blob/main/LICENSE.txt'
        PowerShellVersion    = '5.1'
        ProjectUri           = 'https://github.com/cdhunt/SecretManagement.1Password'
        Tags                 = 'SecretManagement', 'Secrets', '1Password', 'MacOS', 'Linux', 'Windows'
        NestedModules        = './SecretManagement.1Password.Extension'
        RequiredModules      = @(@{ ModuleName = 'Microsoft.PowerShell.SecretManagement'; ModuleVersion = '1.1.2' })
        # The commands belong to SecretManagement
        FunctionsToExport    = @()
        CmdletsToExport      = @()
        VariablesToExport    = @()
        AliasesToExport      = @()
    }
} -Tasks {
    # Needs the 1Password CLI and the variable OP_TEST_VAULT. A skipped test would go unnoticed.
    Task Integration {
        Import-Module $using:Builder
        Invoke-ModuleTest -Build $using:BuildSettings -Module $using:Module -Path test/Integration.Tests.ps1 -FailOnSkip
    }
}

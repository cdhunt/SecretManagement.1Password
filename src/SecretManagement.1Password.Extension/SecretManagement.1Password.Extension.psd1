@{
    ModuleVersion     = '2.1.0'
    RootModule        = 'SecretManagement.1Password.Extension.psm1'
    FunctionsToExport = @('Get-Secret', 'Get-SecretInfo', 'Test-SecretVault', 'Set-Secret', 'Remove-Secret')
}

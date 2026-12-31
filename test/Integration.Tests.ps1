<#
These tests use SecretManagement with a real 1Password vault. They are skipped unless this variable is set:

  OP_TEST_VAULT      Name or ID of a 1Password vault that is only for tests
  OP_TEST_ACCOUNT    Optional. The account, such as my.1password.com. The default is the first account of op.
  OP_SERVICE_ACCOUNT_TOKEN
                     Optional. op uses this service account. The desktop app is then not tested, and does not have to run.

Sign in to the 1Password CLI first. The desktop app must run, with "Integrate with other apps" turned on, and asks for
approval. ./build.ps1 Integration fails if a test is skipped. The tests delete only the items
that they create.
#>
Describe 'A 1Password vault in SecretManagement with <Label>' -Tag integration -Skip:(!$env:OP_TEST_VAULT) -ForEach @(
    @{ Label = 'the CLI'; Desktop = $false }
    # Left out and not skipped, because a skipped test is a failure
    if (!$env:OP_SERVICE_ACCOUNT_TOKEN) { @{ Label = 'the desktop app'; Desktop = $true } }
) {
    BeforeAll {
        $run = [guid]::NewGuid().ToString('n').Substring(0, 8)
        $vault = "SecretManagement.1Password test $run"
        $opVault = $env:OP_TEST_VAULT
        $common = @('--vault', $opVault)
        $parameters = @{ OPVault = $opVault; UseDesktopApp = $Desktop }
        # A service account belongs to one account
        if (!$env:OP_SERVICE_ACCOUNT_TOKEN) {
            $account = $env:OP_TEST_ACCOUNT
            if (!$account) { $account = (op account list --format json | ConvertFrom-Json | Select-Object -First 1).url }
            $common += '--account', $account
            $parameters.AccountName = $account
        }

        function ConvertTo-Plain ([securestring]$Secure) { [System.Net.NetworkCredential]::new('', $Secure).Password }
        function Get-Field ([string]$Name, [string]$Field) {
            $fields = (op item get $Name @common --format json | ConvertFrom-Json).fields
            ($fields | Where-Object id -EQ $Field).value
        }

        Import-Module Microsoft.PowerShell.SecretManagement -MinimumVersion 1.1.2
        $manifest = (Resolve-Path "$PSScriptRoot/../publish/SecretManagement.1Password/SecretManagement.1Password.psd1").ProviderPath
        Register-SecretVault -Name $vault -ModuleName $manifest -VaultParameters $parameters
    }

    AfterAll {
        Unregister-SecretVault -Name $vault -ErrorAction SilentlyContinue
        # Only items with the random name of this run, and by ID. Deleting can fail for a moment after a change, so try again,
        # and do not hide an item that stays.
        foreach ($attempt in 1..3) {
            $list = op item list @common --include-archive --format json
            if ($LASTEXITCODE -ne 0) { throw "Cannot check that the test items of run $run are deleted." }
            $left = @($list | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object title -Like "*$run*")
            if (!$left) { break }
            if ($attempt -eq 3) { throw "These test items are still in 1Password: $($left.title -join ', ')" }
            $left | ForEach-Object { op item delete $_.id @common }
        }
    }

    It 'is valid' {
        Test-SecretVault -Name $vault | Should -BeTrue
    }

    It 'stores, changes and reads a <Label>' -ForEach @(
        @{ Label = 'string'; Values = 'first "quoted" value', 'second \ value\' }
        @{ Label = 'number'; Values = 123456, 654321 }
    ) {
        $name = "$Label $run"
        foreach ($value in $Values) {
            Set-Secret -Vault $vault -Name $name -Secret $value -ErrorAction Stop
            Get-Field $name password | Should -BeExactly "$value"
            Get-Secret -Vault $vault -Name $name -AsPlainText | Should -BeExactly "$value"
        }
        Get-Secret -Vault $vault -Name $name | Should -BeOfType securestring
    }

    It 'stores and reads a SecureString with characters outside ASCII' {
        $value = "p$([char]0xE4)ss $([char]0x4E2D)"
        Set-Secret -Vault $vault -Name "secure $run" -Secret ([System.Net.NetworkCredential]::new('', $value).SecurePassword) -ErrorAction Stop
        Get-Secret -Vault $vault -Name "secure $run" -AsPlainText | Should -BeExactly $value
    }

    It 'stores, changes and reads a PSCredential' {
        foreach ($number in 1, 2) {
            $password = [System.Net.NetworkCredential]::new('', "password $number").SecurePassword
            Set-Secret -Vault $vault -Name "login $run" -Secret ([pscredential]::new("user $number", $password)) -ErrorAction Stop
            $secret = Get-Secret -Vault $vault -Name "login $run"
            $secret.UserName | Should -Be "user $number"
            ConvertTo-Plain $secret.Password | Should -Be "password $number"
        }
    }

    It 'stores and reads a secret without -Vault if it is the default vault' {
        $previous = Get-SecretVault | Where-Object IsDefault
        Set-SecretVaultDefault -Name $vault
        try {
            Set-Secret -Name "default $run" -Secret 'x' -ErrorAction Stop
            Get-Field "default $run" password | Should -BeExactly 'x'
            Get-Secret -Name "default $run" -AsPlainText -ErrorAction Stop | Should -BeExactly 'x'
        }
        finally {
            if ($previous) { Set-SecretVaultDefault -Name $previous.Name } else { Set-SecretVaultDefault -ClearDefault }
        }
    }

    It 'lists items with metadata' {
        Set-Secret -Vault $vault -Name "listed $run" -Secret 'x' -ErrorAction Stop
        $info = Get-SecretInfo -Vault $vault -Name "listed $run"
        $info | Should -HaveCount 1
        $info.Type | Should -Be 'SecureString'
        $info.VaultName | Should -Be $vault
        $info.Metadata['Id'] | Should -Not -BeNullOrEmpty
        $info.Metadata['Created'] | Should -BeOfType datetime
        ($info | Get-Secret -AsPlainText) | Should -Be 'x'
    }

    It 'stores and changes metadata, and keeps the item' {
        $name = "metadata $run"
        # op can only change an item to one address
        $urls = if ($Desktop) { 'https://one.example', 'https://two.example' } else { 'https://one.example' }
        $metadata = @{ Urls = $urls; Tags = 'work', 'db'; Notes = "one`ntwo"; Host = 'db01'; 'a.b=c\d [x] "q"' = 'v=1.2\3' }
        Set-Secret -Vault $vault -Name $name -Secret 'first' -Metadata $metadata -ErrorAction Stop
        $info = Get-SecretInfo -Vault $vault -Name $name
        foreach ($key in 'Urls', 'Tags', 'Notes', 'Host', 'a.b=c\d [x] "q"') { $info.Metadata[$key] | Should -Be $metadata[$key] -Because $key }
        Get-Field $name notesPlain | Should -Be $metadata.Notes

        # Only the given metadata changes
        Set-Secret -Vault $vault -Name $name -Secret 'second' -Metadata @{ Host = 'db02' } -ErrorAction Stop
        $changed = Get-SecretInfo -Vault $vault -Name $name
        $changed.Metadata['Host'] | Should -Be 'db02'
        $changed.Metadata['Tags'] | Should -Be 'work', 'db'
        $changed.Metadata['Id'] | Should -Be $info.Metadata['Id']
        Get-Secret -Vault $vault -Name $name -AsPlainText -ErrorAction Stop | Should -BeExactly 'second'

        $info | Set-Secret -Vault $vault -ErrorAction Stop
        (Get-SecretInfo -Vault $vault -Name $name).Metadata['Host'] | Should -Be 'db01'
    }

    It 'creates a login with several websites' {
        $password = [System.Net.NetworkCredential]::new('', "p$([char]0xE4)ss `"q`"").SecurePassword
        $metadata = @{ Urls = 'https://one.example', 'https://two.example'; Tags = @('a,b'); Notes = 'note'; 'Port [x]' = 1 }
        Set-Secret -Vault $vault -Name "websites $run" -Secret ([pscredential]::new('domain\me', $password)) -Metadata $metadata -ErrorAction Stop
        $info = Get-SecretInfo -Vault $vault -Name "websites $run"
        $info.Type | Should -Be 'PSCredential'
        foreach ($key in $metadata.Keys) { $info.Metadata[$key] | Should -Be $metadata[$key] -Because $key }
        $secret = Get-Secret -Vault $vault -Name "websites $run"
        $secret.UserName | Should -Be 'domain\me'
        ConvertTo-Plain $secret.Password | Should -BeExactly "p$([char]0xE4)ss `"q`""
    }

    It 'stores metadata of a login' {
        $password = [System.Net.NetworkCredential]::new('', 'secret').SecurePassword
        foreach ($value in 'one', 'two') {
            Set-Secret -Vault $vault -Name "login metadata $run" -Secret ([pscredential]::new('me', $password)) -Metadata @{ Host = $value } -ErrorAction Stop
            (Get-SecretInfo -Vault $vault -Name "login metadata $run").Metadata['Host'] | Should -Be $value
        }
    }
    It 'reads a one-time password' {
        # With the helper of the module, because op alone fails if PowerShell has piped input, for example in GitHub Actions
        $item = @{
            title    = "totp $run"
            category = 'LOGIN'
            fields   = @(
                @{ id = 'username'; type = 'STRING'; purpose = 'USERNAME'; label = 'username'; value = 'me' }
                @{ id = 'password'; type = 'CONCEALED'; purpose = 'PASSWORD'; label = 'password'; value = 'secret' }
                @{ id = 'code'; type = 'OTP'; label = 'code'; value = 'otpauth://totp/test:me?secret=JBSWY3DPEHPK3PXP&issuer=test' }
            )
        }
        $private = "$PSScriptRoot/../publish/SecretManagement.1Password/SecretManagement.1Password.Extension/private"
        . "$private/ConvertTo-NativeArgument.ps1"
        . "$private/Invoke-OpCommand.ps1"
        $result = Invoke-OpCommand (@('item', 'create', '-') + $common) -InputText (ConvertTo-Json $item -Depth 5 -Compress)
        $result.ExitCode | Should -Be 0 -Because $result.StdErr
        $secret = Get-Secret -Vault $vault -Name "totp $run"
        $secret.totp | Should -Match '^\d{6}$'
        $secret.Credentials.UserName | Should -Be 'me'
    }

    It 'removes an item' {
        Set-Secret -Vault $vault -Name "removed $run" -Secret 'x' -ErrorAction Stop
        Remove-Secret -Vault $vault -Name "removed $run" -ErrorAction Stop
        Get-SecretInfo -Vault $vault -Name "removed $run" | Should -BeNullOrEmpty
        { Get-Secret -Vault $vault -Name "removed $run" -ErrorAction Stop } | Should -Throw '*not found*'
    }
}

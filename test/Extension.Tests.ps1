# Tests the extension without 1Password: Invoke-OpCommand is mocked, or runs another program.
BeforeAll {
    $module = 'SecretManagement.1Password.Extension'
    Import-Module Microsoft.PowerShell.SecretManagement -MinimumVersion 1.1.2
    # The prefix keeps these commands apart from the commands of SecretManagement
    Import-Module "$PSScriptRoot/../publish/SecretManagement.1Password/$module" -Prefix Op -Force

    $vault = @{ VaultName = 'Registered'; AdditionalParameters = @{ AccountName = 'my.1password.com'; OPVault = 'My Vault' } }
    $notFound = '[ERROR] "Item" isn''t an item in the "My Vault" vault. Specify the item with its UUID, name, or domain.'

    function New-Result ([string]$StdOut, [string]$StdErr, [int]$ExitCode) {
        [pscustomobject]@{ StdOut = $StdOut; StdErr = $StdErr; ExitCode = $ExitCode }
    }
    function New-Item1P ([hashtable[]]$Field) {
        New-Result (@{ id = 'abc123'; title = 'Item'; fields = @($Field) } | ConvertTo-Json -Depth 5)
    }
    function ConvertTo-Plain ([securestring]$Secure) { [System.Net.NetworkCredential]::new('', $Secure).Password }
}

Describe 'The built module' {
    BeforeAll {
        $root = "$PSScriptRoot/../publish/SecretManagement.1Password"
    }

    It 'has a valid manifest that exports no commands of its own' {
        $manifest = Test-ModuleManifest "$root/SecretManagement.1Password.psd1"
        $manifest.Guid | Should -Be '4c9df238-a61e-4398-9d30-aaaa67273193'
        $manifest.PowerShellVersion | Should -Be '5.1'
        $manifest.ExportedFunctions.Keys | Should -BeNullOrEmpty
    }

    It 'exports only the five commands of an extension' {
        (Get-Module $module).ExportedFunctions.Keys -replace '-Op', '-' | Sort-Object |
            Should -Be 'Get-Secret', 'Get-SecretInfo', 'Remove-Secret', 'Set-Secret', 'Test-SecretVault'
    }
}

Describe 'Invoke-OpCommand' {
    BeforeAll {
        $shell = (Get-Process -Id $PID).Path
        $options = @('-NoProfile', '-NonInteractive')
        if ($env:OS -eq 'Windows_NT') { $options += '-ExecutionPolicy', 'Bypass' }
        # Base64 shows the exact text, independent of the encoding of the console
        Set-Content "$TestDrive/echo.ps1" '$args | ForEach-Object { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($_)) }'
        Set-Content "$TestDrive/output.ps1" '
            [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
            [Console]::Error.Write("e" * 100000)
            [Console]::Out.Write("$([char]0xFC)" + "o" * 100000)
            exit 3'

        function Invoke-Program ([string]$File, [string[]]$Arguments = @()) {
            InModuleScope $module -Parameters @{ File = $shell; List = $options + '-File', $File + $Arguments } {
                param ($File, $List)
                Invoke-OpCommand $List -FilePath $File
            }
        }
    }

    It 'passes an argument with <Label> unchanged' -ForEach @(
        @{ Label = 'spaces'; Value = 'two  words' }
        @{ Label = 'double quotes'; Value = 'say "hi" now' }
        @{ Label = 'an injected flag'; Value = 'x" --vault "Other' }
        @{ Label = 'a backslash at the end'; Value = 'C:\my dir\' }
        @{ Label = 'a backslash before a quote'; Value = 'a\"b\\"c' }
        @{ Label = 'shell characters'; Value = '$a;`b|c&d%PATH%^''' }
        @{ Label = 'characters outside ASCII'; Value = "p$([char]0xE4)ss $([char]0x4E2D)" }
    ) {
        $result = Invoke-Program "$TestDrive/echo.ps1" $Value, 'last'
        $lines = $result.StdOut.Trim() -split '\r?\n' | ForEach-Object { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($_)) }
        $lines | Should -Be $Value, 'last'
    }

    It 'returns both streams, also if they are large, and the exit code' {
        $result = Invoke-Program "$TestDrive/output.ps1"
        $result.StdOut | Should -BeExactly ("$([char]0xFC)" + 'o' * 100000)
        $result.StdErr.Length | Should -Be 100000
        $result.ExitCode | Should -Be 3
    }

    It 'explains that the CLI is missing' {
        { InModuleScope $module { Invoke-OpCommand 'x' -FilePath 'no-such-program' } } | Should -Throw '*Check that it is installed*'
    }
}

Describe 'Get-Secret' {
    BeforeAll {
        $user = @{ id = 'username'; type = 'STRING'; value = 'me' }
        $pass = @{ id = 'password'; type = 'CONCEALED'; value = 'pa"ss' }
        $otp = @{ id = 'TOTP_1'; type = 'OTP'; value = 'otpauth://x'; totp = '012345' }
    }

    It 'returns a login as a PSCredential' {
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P $user, $pass }
        $secret = Get-OpSecret Item @vault
        $secret | Should -BeOfType pscredential
        $secret.UserName | Should -Be 'me'
        ConvertTo-Plain $secret.Password | Should -Be 'pa"ss'
    }

    It 'returns a password as a SecureString' {
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P $pass }
        $secret = Get-OpSecret Item @vault
        $secret | Should -BeOfType securestring
        ConvertTo-Plain $secret | Should -Be 'pa"ss'
    }

    It 'returns only the user name if there is no password' {
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P $user, @{ id = 'password'; type = 'CONCEALED' } }
        (Get-OpSecret Item @vault).UserName | Should -Be 'me'
    }

    It 'returns the password of a <Label> with -AsPlainText' -ForEach @(
        @{ Label = 'login'; Login = $true }
        @{ Label = 'password'; Login = $false }
    ) {
        $fields = if ($Login) { $user, $pass } else { , $pass }
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P $fields }
        Get-OpSecret Item @vault -AsPlainText | Should -Be 'pa"ss'
    }

    It 'adds the one-time password' {
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P $user, $pass, $otp }
        $secret = Get-OpSecret Item @vault
        $secret.totp | Should -BeExactly '012345'
        $secret.Credentials.UserName | Should -Be 'me'

        $plain = Get-OpSecret Item @vault -AsPlainText
        $plain.UserName, $plain.Password, $plain.totp | Should -Be 'me', 'pa"ss', '012345'

        Mock Invoke-OpCommand -ModuleName $module { New-Item1P $pass, $otp }
        ConvertTo-Plain (Get-OpSecret Item @vault).Password | Should -Be 'pa"ss'
        (Get-OpSecret Item @vault -AsPlainText).Password | Should -Be 'pa"ss'
    }

    It 'returns nothing if the item does not exist' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' $notFound 1 }
        Get-OpSecret Item @vault -ErrorAction Stop | Should -BeNullOrEmpty
    }

    It 'reports other failures' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' 'not signed in' 1 }
        { Get-OpSecret Item @vault -ErrorAction Stop } | Should -Throw '*not signed in*'
    }

    It 'selects the account and the vault' {
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P $pass }
        Get-OpSecret 'My Item' @vault | Out-Null
        Should -Invoke Invoke-OpCommand -ModuleName $module -Times 1 -Exactly -ParameterFilter {
            ($ArgumentList -join '|') -eq 'item|get|My Item|--account|my.1password.com|--vault|My Vault|--format|json'
        }
    }
}

Describe 'Get-SecretInfo' {
    BeforeAll {
        $list = '[
            { "id": "a1", "title": "First", "version": 3, "category": "LOGIN", "created_at": "2024-01-02T03:04:05Z", "updated_at": "2024-02-03T04:05:06Z",
              "additional_information": "me", "urls": [{ "primary": true, "href": "https://a.example" }, { "href": "https://b.example" }] },
            { "id": "a2", "title": "FIRST", "category": "PASSWORD" },
            { "id": "a3", "title": "Second", "category": "PASSWORD" }
        ]'
    }

    It 'lists each name once, with its type and the registered vault' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result $list }
        $info = @(Get-OpSecretInfo @vault)
        $info.Name | Should -Be 'First', 'Second'
        $info.Type | Should -Be 'PSCredential', 'SecureString'
        $info[0].VaultName | Should -Be 'Registered'
    }

    It 'filters by name' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result $list }
        (Get-OpSecretInfo @vault -Filter 'sec*').Name | Should -Be 'Second'
    }

    It 'returns metadata' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result $list }
        $metadata = (Get-OpSecretInfo @vault -Filter First).Metadata
        $metadata.Id | Should -Be 'a1'
        $metadata.Version | Should -Be 3
        $metadata.Created | Should -Be ([datetime]::new(2024, 1, 2, 3, 4, 5, [DateTimeKind]::Utc))
        $metadata.Updated | Should -Be ([datetime]::new(2024, 2, 3, 4, 5, 6, [DateTimeKind]::Utc))
        $metadata.AdditionalInformation | Should -Be 'me'
        $metadata.Urls | Should -Be 'https://a.example', 'https://b.example'
    }

    It 'leaves out metadata that the item does not have' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result $list }
        @((Get-OpSecretInfo @vault -Filter Second).Metadata.Keys) | Should -Be 'Id'
    }

    It 'returns nothing for an empty vault' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '[]' }
        Get-OpSecretInfo @vault -ErrorAction Stop | Should -BeNullOrEmpty
    }

    It 'reports failures' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' 'not signed in' 1 }
        { Get-OpSecretInfo @vault -ErrorAction Stop } | Should -Throw '*not signed in*'
    }
}

Describe 'Set-Secret' {
    BeforeAll {
        $secure = [System.Net.NetworkCredential]::new('', 'a "b" c').SecurePassword
        $secrets = @{
            string       = 'a "b" c'
            SecureString = $secure
            PSCredential = [pscredential]::new('some user', $secure)
            int          = 123456
            char         = [char]'a'
        }
    }

    It 'creates an item from a <Label>' -ForEach @(
        @{ Label = 'string'; Expected = '--category=Password', 'password=a "b" c' }
        @{ Label = 'SecureString'; Expected = '--category=Password', 'password=a "b" c' }
        @{ Label = 'PSCredential'; Expected = '--category=Login', 'username=some user', 'password=a "b" c' }
        @{ Label = 'int'; Expected = '--category=Password', 'password=123456' }
        @{ Label = 'char'; Expected = '--category=Password', 'password=a' }
    ) {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' $notFound 1 } -ParameterFilter { $ArgumentList[1] -eq 'get' }
        Mock Invoke-OpCommand -ModuleName $module { $script:used = $ArgumentList; New-Result '{}' } -ParameterFilter { $ArgumentList[1] -eq 'create' }
        Set-OpSecret 'My Item' $secrets[$Label] @vault | Should -BeTrue
        $used | Should -Contain '--title=My Item'
        $used | Should -Contain 'My Vault'
        $used | Where-Object { $_ -match '^(--category|username|password)=' } | Should -Be $Expected
    }

    It 'changes an existing item by its ID' {
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P } -ParameterFilter { $ArgumentList[1] -eq 'get' }
        Mock Invoke-OpCommand -ModuleName $module { $script:used = $ArgumentList; New-Result '{}' } -ParameterFilter { $ArgumentList[1] -eq 'edit' }
        Set-OpSecret Item 'new' @vault | Should -BeTrue
        $used[2] | Should -Be 'abc123'
        $used | Should -Contain 'password=new'
        $used -match '^--(category|title)' | Should -BeNullOrEmpty
    }

    It 'reports a type that it cannot store, and does not call op' {
        Mock Invoke-OpCommand -ModuleName $module { }
        { Set-OpSecret Item @{ a = 1 } @vault -ErrorAction Stop } | Should -Throw '*Hashtable is not supported*'
        Should -Not -Invoke Invoke-OpCommand -ModuleName $module
    }

    It 'does not write if the name is ambiguous' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' 'More than one item matches "Item".' 1 }
        { Set-OpSecret Item 'x' @vault -ErrorAction Stop } | Should -Throw '*More than one item*'
        Should -Invoke Invoke-OpCommand -ModuleName $module -Times 1 -Exactly
    }

    It 'reports why op did not store the secret, without the secret' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' $notFound 1 } -ParameterFilter { $ArgumentList[1] -eq 'get' }
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' 'no permission' 1 } -ParameterFilter { $ArgumentList[1] -eq 'create' }
        Set-OpSecret Item 'hidden' @vault -ErrorVariable failure -ErrorAction SilentlyContinue | Should -BeFalse
        "$failure" | Should -BeLike '*no permission*'
        "$failure" | Should -Not -BeLike '*hidden*'
    }
}

Describe 'Remove-Secret' {
    It 'archives the item' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result }
        Remove-OpSecret Item @vault | Should -BeTrue
        Should -Invoke Invoke-OpCommand -ModuleName $module -ParameterFilter { ($ArgumentList -join ' ') -like 'item delete Item*--archive' }
    }

    It 'reports failures' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' $notFound 1 }
        { Remove-OpSecret Item @vault -ErrorAction Stop } | Should -Throw "*isn't an item*"
    }
}

Describe 'Test-SecretVault' {
    It 'finds the vault by <Label>' -ForEach @{ Label = 'name'; Value = 'My Vault' }, @{ Label = 'ID'; Value = 'v1' } {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '[{ "id": "v1", "name": "My Vault" }, { "id": "v2", "name": "Other" }]' }
        Test-OpSecretVault Registered @{ AccountName = 'a'; OPVault = $Value } -WarningVariable warnings | Should -BeTrue
        $warnings | Should -BeNullOrEmpty
    }

    It 'warns about each missing parameter' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '[{ "id": "v1", "name": "My Vault" }]' }
        Test-OpSecretVault Registered @{} -WarningVariable warnings -WarningAction SilentlyContinue | Should -BeTrue
        $warnings | Should -HaveCount 2
    }

    It 'returns false and reports <Label>' -ForEach @(
        @{ Label = 'an unknown vault'; Output = '[{ "id": "v1", "name": "Other" }]'; Code = 0; Message = '*was not found*' }
        @{ Label = 'an account without vaults'; Output = '[]'; Code = 0; Message = '*no vaults*' }
        @{ Label = 'a failure of op'; Output = ''; Code = 1; Message = '*Cannot read the vaults*' }
    ) {
        Mock Invoke-OpCommand -ModuleName $module { New-Result $Output '' $Code }
        Test-OpSecretVault @vault -ErrorVariable failure -ErrorAction SilentlyContinue | Should -BeFalse
        "$failure" | Should -BeLike $Message
    }

    It 'reports a vault that is not registered' {
        Mock Get-SecretVault -ModuleName $module { }
        Test-OpSecretVault Missing -ErrorVariable failure -ErrorAction SilentlyContinue | Should -BeFalse
        "$failure" | Should -BeLike "*'Missing' is not registered*"
    }
}

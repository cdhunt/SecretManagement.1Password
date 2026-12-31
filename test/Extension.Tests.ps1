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

        Set-Content "$TestDrive/input.ps1" '
            $memory = [IO.MemoryStream]::new()
            [Console]::OpenStandardInput().CopyTo($memory)
            [Convert]::ToBase64String($memory.ToArray())'

        function Invoke-Program ([string]$File, [string[]]$Arguments = @(), [hashtable]$More = @{}) {
            InModuleScope $module -Parameters @{ File = $shell; List = $options + '-File', $File + $Arguments; More = $More } {
                param ($File, $List, $More)
                Invoke-OpCommand $List -FilePath $File @More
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
        @{ Label = 'exclamation marks'; Value = 'a!PATH!b^!c ^^ !SM1P_ARGUMENTS! !' }
        @{ Label = 'redirections'; Value = 'a >out.txt <in.txt 2>&1 & exit "&exit' }
        @{ Label = 'line breaks'; Value = "one`ntwo`r`nthree" }
    ) {
        $result = Invoke-Program "$TestDrive/echo.ps1" $Value, 'last'
        # The same if PowerShell has piped input, and a shell starts the program
        Mock Test-InputRedirected -ModuleName $module { $true }
        $piped = Invoke-Program "$TestDrive/echo.ps1" $Value, 'last' @{ NoInput = $true }
        foreach ($output in $result.StdOut, $piped.StdOut) {
            $lines = $output.Trim() -split '\r?\n' | ForEach-Object { [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($_)) }
            $lines | Should -BeExactly $Value, 'last'
        }
        Should -Invoke Test-InputRedirected -ModuleName $module -Times 1 -Exactly
    }

    It 'gives the input to the program unchanged' {
        $text = "{ `"a`": `"p$([char]0xE4)ss $([char]0x4E2D)`" }" + 'x' * 100000
        # Windows PowerShell adds a byte order mark if the console uses UTF-8
        $encoding = [Console]::InputEncoding
        [Console]::InputEncoding = [Text.Encoding]::UTF8
        try { $result = Invoke-Program "$TestDrive/input.ps1" -More @{ InputText = $text } }
        finally { [Console]::InputEncoding = $encoding }
        [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($result.StdOut)) | Should -BeExactly $text
    }

    It 'gives no input to the program, and returns its exit code' {
        Mock Test-InputRedirected -ModuleName $module { $true }
        (Invoke-Program "$TestDrive/input.ps1" -More @{ NoInput = $true }).StdOut.Trim() | Should -BeNullOrEmpty
        (Invoke-Program "$TestDrive/output.ps1" -More @{ NoInput = $true }).ExitCode | Should -Be 3
    }

    It 'explains that the CLI is missing if PowerShell has piped input' {
        Mock Test-InputRedirected -ModuleName $module { $true }
        { InModuleScope $module { Invoke-OpCommand 'x' -NoInput -FilePath 'no-such-program' } } | Should -Throw '*Check that it is installed*'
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

    It 'keeps the user name and the one-time password as text in SecretManagement' {
        # The same check as in SecretManagement, which PowerShell code cannot do because it hides the PSObject
        Add-Type 'public static class TextCheck { public static bool IsEncrypted(System.Collections.Hashtable table, string key) { return table[key] is string; } }'
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P $user, $pass, $otp }
        [TextCheck]::IsEncrypted((Get-OpSecret Item @vault), 'totp') | Should -BeFalse
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P $user }
        [TextCheck]::IsEncrypted((Get-OpSecret Item @vault), 'UserName') | Should -BeFalse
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
              "additional_information": "me", "tags": ["work", "db"], "urls": [{ "primary": true, "href": "https://a.example" }, { "href": "https://b.example" }] },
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
        $metadata.Tags | Should -Be 'work', 'db'
    }

    It 'returns notes and custom text fields for an exact name, but no hidden fields' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result $list } -ParameterFilter { $ArgumentList[1] -eq 'list' }
        Mock Invoke-OpCommand -ModuleName $module {
            New-Item1P @{ id = 'notesPlain'; type = 'STRING'; label = 'notesPlain'; value = 'My note' }, @{ id = 'username'; type = 'STRING'; label = 'username'; value = 'me' },
            @{ id = 'f1'; type = 'STRING'; label = 'Host'; value = 'db01'; section = @{ id = 's1' } }, @{ id = 'f2'; type = 'CONCEALED'; label = 'Key'; value = 'hidden'; section = @{ id = 's1' } },
            @{ id = 'f3'; type = 'STRING'; label = 'id'; value = 'mine'; section = @{ id = 's1' } }
        } -ParameterFilter { $ArgumentList[1] -eq 'get' -and $ArgumentList[2] -eq 'a3' }
        $metadata = (Get-OpSecretInfo @vault -Filter Second).Metadata
        $metadata.Keys | Sort-Object | Should -Be 'Host', 'Id', 'Notes'
        $metadata.Notes, $metadata.Host, $metadata.Id | Should -Be 'My note', 'db01', 'a3'
    }

    It 'does not get each item for a list' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result $list }
        $null = Get-OpSecretInfo @vault -Filter 's*'
        Should -Invoke Invoke-OpCommand -ModuleName $module -Times 1 -Exactly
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
        @{ Label = 'string'; Expected = 'PASSWORD', 'password=a "b" c' }
        @{ Label = 'SecureString'; Expected = 'PASSWORD', 'password=a "b" c' }
        @{ Label = 'PSCredential'; Expected = 'LOGIN', 'username=some user', 'password=a "b" c' }
        @{ Label = 'int'; Expected = 'PASSWORD', 'password=123456' }
        @{ Label = 'char'; Expected = 'PASSWORD', 'password=a' }
    ) {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' $notFound 1 } -ParameterFilter { $ArgumentList[1] -eq 'get' }
        Mock Invoke-OpCommand -ModuleName $module { $script:used = $ArgumentList; $script:template = $InputText | ConvertFrom-Json; New-Result '{}' } -ParameterFilter { $ArgumentList[1] -eq 'create' }
        Set-OpSecret 'My Item' $secrets[$Label] @vault | Should -BeTrue
        # The secret is only in the input
        $used | Should -Be 'item', 'create', '-', '--account', 'my.1password.com', '--vault', 'My Vault', '--format', 'json'
        $template.title | Should -Be 'My Item'
        @($template.category) + @($template.fields | ForEach-Object { "$($_.id)=$($_.value)" }) | Should -Be $Expected
    }

    It 'creates an item with several websites and tags with a comma' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' $notFound 1 } -ParameterFilter { $ArgumentList[1] -eq 'get' }
        Mock Invoke-OpCommand -ModuleName $module { $script:template = $InputText | ConvertFrom-Json; New-Result '{}' } -ParameterFilter { $ArgumentList[1] -eq 'create' }
        $metadata = @{ Urls = 'https://a.example', 'https://b.example'; Tags = @('a,b'); Notes = "one`ntwo"; 'Port [x]' = 5432 }
        Set-OpSecret 'My Item' 'x' @vault -Metadata $metadata | Should -BeTrue
        $template.urls.href | Should -Be 'https://a.example', 'https://b.example'
        $template.urls.primary | Should -Be $true, $false
        $template.tags | Should -Be 'a,b'
        $template.fields.value | Should -Be 'x', "one`ntwo", '5432'
        $template.fields[2].label, $template.fields[2].type, $template.fields[2].section.id | Should -Be 'Port [x]', 'STRING', $template.sections[0].id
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

    It 'stores <Label> as metadata' -ForEach @(
        @{ Label = 'a website'; Metadata = @{ Urls = 'https://a.example' }; Expected = '--url=https://a.example' }
        @{ Label = 'tags'; Metadata = @{ Tags = 'a', 'b c' }; Expected = '--tags=a,b c' }
        @{ Label = 'no tags'; Metadata = @{ Tags = @() }; Expected = '--tags=' }
        @{ Label = 'notes'; Metadata = @{ Notes = "one`ntwo" }; Expected = "notesPlain=one`ntwo" }
        @{ Label = 'text'; Metadata = @{ Host = 'a=b.c\d' }; Expected = 'Host[text]=a=b.c\d' }
        @{ Label = 'a number'; Metadata = @{ Port = 5432 }; Expected = 'Port[text]=5432' }
        @{ Label = 'a date'; Metadata = @{ Due = [datetime]::new(2026, 1, 2, 3, 4, 5, [DateTimeKind]::Utc) }; Expected = 'Due[text]=2026-01-02T03:04:05.0000000Z' }
        @{ Label = 'a name with special characters'; Metadata = @{ 'a.b=c\d' = 'x' }; Expected = 'a\.b\=c\\d[text]=x' }
        @{ Label = 'the name Keys'; Metadata = @{ Keys = 'x' }; Expected = 'Keys[text]=x' }
    ) {
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P @{ id = 'f1'; type = 'STRING'; label = 'host'; value = 'old' } } -ParameterFilter { $ArgumentList[1] -eq 'get' }
        Mock Invoke-OpCommand -ModuleName $module { $script:used = $ArgumentList; New-Result '{}' } -ParameterFilter { $ArgumentList[1] -eq 'edit' }
        Set-OpSecret Item 'x' @vault -Metadata $Metadata | Should -BeTrue
        $used[-1] | Should -BeExactly $Expected
        $used | Should -Contain 'password=x'
    }

    It 'does not write metadata with <Label>' -ForEach @(
        @{ Label = 'two websites'; Metadata = @{ Urls = 'https://a.example', 'https://b.example' }; Message = '*2 addresses*' }
        @{ Label = 'a comma in a tag'; Metadata = @{ Tags = 'a,b' }; Message = '*comma*' }
        @{ Label = 'a password'; Metadata = @{ Password = 'x' }; Message = '*standard field*' }
        @{ Label = 'an option as a name'; Metadata = @{ '--vault' = 'x' }; Message = '*name of a field*' }
        @{ Label = 'a list in a field'; Metadata = @{ Host = 'a', 'b' }; Message = "*'Host' has the type*" }
        @{ Label = 'the name of a hidden field'; Metadata = @{ 'api key' = 'x' }; Message = '*not a text field*' }
    ) {
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P @{ id = 'f1'; type = 'CONCEALED'; label = 'API key'; value = 'hidden' } }
        { Set-OpSecret Item 'x' @vault -Metadata $Metadata -ErrorAction Stop } | Should -Throw $Message
        Should -Not -Invoke Invoke-OpCommand -ModuleName $module -ParameterFilter { $ArgumentList[1] -ne 'get' }
    }

    It 'ignores <Label>' -ForEach @(
        @{ Label = 'metadata that 1Password sets'; Metadata = @{ Id = 'i1'; Version = 1; Created = [datetime]::UtcNow; Updated = [datetime]::UtcNow; AdditionalInformation = 'me' } }
        @{ Label = 'empty metadata'; Metadata = @{} }
        @{ Label = 'missing metadata'; Metadata = $null }
    ) {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '{ "id": "i1" }' }
        Set-OpSecret 'My Item' 'x' @vault -Metadata $Metadata | Should -BeTrue
        Should -Invoke Invoke-OpCommand -ModuleName $module -Times 1 -Exactly -ParameterFilter { $ArgumentList[1] -eq 'edit' -and $ArgumentList[-1] -eq 'password=x' }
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

Describe 'With the desktop app' {
    BeforeAll {
        InModuleScope $module { Import-DesktopLibrary }
        $app = @{ VaultName = 'Registered'; AdditionalParameters = @{ AccountName = 'ABCDEF'; OPVault = 'My Vault'; UseDesktopApp = $true } }

        function New-Field ($Id, $Value, $Code) { [pscustomobject]@{ Id = $Id; Value = $Value; OneTimePassword = $Code } }
        # Stands in for OnePasswordClient, and records the calls that change something
        function New-FakeClient {
            $client = [pscustomobject]@{
                Calls  = [System.Collections.Generic.List[object]]::new()
                Vaults = @([pscustomobject]@{ Id = 'v1'; Title = 'My Vault' }, [pscustomobject]@{ Id = 'v2'; Title = 'Other' })
                Items  = @(
                    foreach ($entry in @('i1', 'Web', 'Login'), @('i2', 'Pass', 'Password'), @('i3', 'Note', 'SecureNote'), @('i4', 'Twice', 'Login'), @('i5', 'twice', 'Login')) {
                        [pscustomobject]@{ Id = $entry[0]; Title = $entry[1]; Category = $entry[2]; Urls = @('https://a.example')
                            CreatedAt = [DateTimeOffset]'2024-01-02T03:04:05Z'; UpdatedAt = [DateTimeOffset]'2024-02-03T04:05:06Z' }
                    }
                )
                Fields = @((New-Field username me), (New-Field password 'pa"ss'), (New-Field code s '012345'))
            }
            $client | Add-Member ScriptMethod ListVaults { $this.Vaults }
            $client | Add-Member ScriptMethod ListItems { param ($Vault, $Archived) if ($Vault -ne 'v1' -or $Archived) { throw 'wrong list' }; $this.Items }
            $client | Add-Member ScriptMethod GetItem { param ($Vault, $Id)
                $item = [pscustomobject]@{ Id = $Id; Fields = $this.Fields; Notes = 'old note'; Changes = @{} }
                $item | Add-Member ScriptMethod SetTags { param ($Tags) $this.Changes.Tags = $Tags }
                $item | Add-Member ScriptMethod SetUrls { param ($Urls) $this.Changes.Urls = $Urls }
                $item | Add-Member ScriptMethod AddField { param ($Field) $this.Changes[$Field.Title] = $Field.Value }
                $item | Add-Member ScriptMethod SetField { param ($Field, $Value, $Type) $this.Changes[$Field] = $Value } -PassThru
            }
            $client | Add-Member ScriptMethod CreateItem { param ($Vault, $Item) $this.Calls.Add(@{ Name = 'Create'; Vault = $Vault; Category = $Item.Category; Title = $Item.Title; Fields = $Item.Fields; Item = $Item }) }
            $client | Add-Member ScriptMethod UpdateItem { param ($Item) $this.Calls.Add(@{ Name = 'Update'; Id = $Item.Id; Changes = $Item.Changes; Notes = $Item.Notes }) }
            $client | Add-Member ScriptMethod ArchiveItem { param ($Vault, $Id) $this.Calls.Add(@{ Name = 'Archive'; Id = $Id }) }
            $client
        }
    }

    BeforeEach {
        $client = New-FakeClient
        Mock Get-DesktopClient -ModuleName $module { $client }
        Mock Invoke-OpCommand -ModuleName $module { throw 'op was used' }
    }

    It 'uses op if UseDesktopApp is <Label>' -ForEach @{ Label = 'missing'; Value = $null }, @{ Label = 'false'; Value = $false }, @{ Label = 'the text false'; Value = 'false' } {
        { Get-OpSecret Web Registered -AdditionalParameters @{ OPVault = 'My Vault'; UseDesktopApp = $Value } } | Should -Throw 'op was used'
        Should -Not -Invoke Get-DesktopClient -ModuleName $module
    }

    It 'gets a secret with its one-time password' {
        $secret = Get-OpSecret Web @app
        $secret.Credentials.UserName | Should -Be 'me'
        ConvertTo-Plain $secret.Credentials.Password | Should -Be 'pa"ss'
        $secret.totp | Should -BeExactly '012345'
    }

    It 'returns nothing if the item does not exist' {
        Get-OpSecret Missing @app -ErrorAction Stop | Should -BeNullOrEmpty
    }

    It 'reports an ambiguous name' {
        { Get-OpSecret Twice @app -ErrorAction Stop } | Should -Throw '*More than one item*'
    }

    It 'lists logins and passwords with metadata' {
        $info = @(Get-OpSecretInfo @app)
        $info.Name | Should -Be 'Web', 'Pass', 'Twice'
        $info.Type | Should -Be 'PSCredential', 'SecureString', 'PSCredential'
        $info[0].Metadata.Id | Should -Be 'i1'
        $info[0].Metadata.Created | Should -Be ([datetime]::new(2024, 1, 2, 3, 4, 5, [DateTimeKind]::Utc))
        $info[0].Metadata.Urls | Should -Be 'https://a.example'
    }

    It 'creates a login' {
        $secure = [System.Net.NetworkCredential]::new('', 'new').SecurePassword
        Set-OpSecret New ([pscredential]::new('domain\user', $secure)) @app | Should -BeTrue
        $call = $client.Calls[0]
        $call.Name, $call.Vault, $call.Category, $call.Title | Should -Be 'Create', 'v1', 'Login', 'New'
        $call.Fields.Id | Should -Be 'username', 'password'
        $call.Fields.Value | Should -Be 'domain\user', 'new'
    }

    It 'changes a password' {
        Set-OpSecret Pass 'new' @app | Should -BeTrue
        $client.Calls | Should -HaveCount 1
        $client.Calls[0].Name, $client.Calls[0].Id, $client.Calls[0].Changes.password | Should -Be 'Update', 'i2', 'new'
    }

    It 'changes a login with op, because it can have a passkey' {
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P } -ParameterFilter { $ArgumentList[1] -eq 'get' }
        Mock Invoke-OpCommand -ModuleName $module { New-Result '{}' } -ParameterFilter { $ArgumentList[1] -eq 'edit' }
        Set-OpSecret Web 'new' @app | Should -BeTrue
        $client.Calls | Should -BeNullOrEmpty
        Should -Invoke Invoke-OpCommand -ModuleName $module -Times 1 -Exactly -ParameterFilter { $ArgumentList[1] -eq 'edit' }
    }

    It 'creates an item with metadata, without op' {
        Set-OpSecret New 'x' @app -Metadata @{ Urls = 'https://a.example', 'https://b.example'; Tags = 'a,b', 'c'; Notes = 'note'; 'Port [x]' = 5432 } | Should -BeTrue
        $item = $client.Calls[0].Item
        $item.Urls | Should -Be 'https://a.example', 'https://b.example'
        $item.Tags | Should -Be 'a,b', 'c'
        $item.Notes | Should -Be 'note'
        $item.Fields.Title | Should -Be 'password', 'Port [x]'
        $item.Fields[1].Id | Should -Match '^[0-9a-f]{32}$'
        $item.Fields[1].Value, $item.Fields[1].FieldType, $item.Fields[1].SectionId | Should -Be '5432', 'Text', 'Details'
    }

    It 'changes only the given metadata, without op' {
        $client.Fields = @([pscustomobject]@{ Id = 'f1'; Title = 'Host'; FieldType = 'Text'; SectionId = 's1'; Value = 'db01' })
        Set-OpSecret Pass 'x' @app -Metadata @{ host = 'db02'; Port = 1; Tags = @() } | Should -BeTrue
        $client.Fields[0].Value | Should -Be 'db02'
        $call = $client.Calls[0]
        $call.Changes.Keys | Sort-Object | Should -Be 'password', 'Port', 'Tags'
        $call.Changes.Tags | Should -BeNullOrEmpty
        $call.Notes | Should -Be 'old note'
    }

    It 'does not change <Label> with metadata' -ForEach @(
        @{ Label = 'a hidden field'; Fields = @(@{ Id = 'f1'; Title = 'Key'; FieldType = 'Concealed'; Value = 's' }); Message = '*not a text field*' }
        @{ Label = 'an ambiguous field'; Fields = @(@{ Id = 'f1'; Title = 'Key'; FieldType = 'Text'; Value = 'a' }, @{ Id = 'f2'; Title = 'Key'; FieldType = 'Text'; Value = 'b' }); Message = '*more than one field*' }
    ) {
        $client.Fields = @($Fields | ForEach-Object { [pscustomobject]$_ })
        # Write-DesktopError ends the session
        $client | Add-Member ScriptMethod Dispose { }
        { Set-OpSecret Pass 'x' @app -Metadata @{ Key = 'new' } -ErrorAction Stop } | Should -Throw $Message
        $client.Calls | Should -BeNullOrEmpty
    }

    It 'stores the metadata of an existing login with op' {
        Mock Invoke-OpCommand -ModuleName $module { New-Item1P } -ParameterFilter { $ArgumentList[1] -eq 'get' }
        Mock Invoke-OpCommand -ModuleName $module { $script:used = $ArgumentList; New-Result '{}' } -ParameterFilter { $ArgumentList[1] -eq 'edit' }
        Set-OpSecret Web 'new' @app -Metadata @{ Host = 'db01' } | Should -BeTrue
        $client.Calls | Should -BeNullOrEmpty
        $used[-1] | Should -Be 'Host[text]=db01'
    }
    It 'returns tags, and for an exact name also notes and custom text fields' {
        $client.Items[0] | Add-Member Tags @('work')
        $client.Fields = @(
            [pscustomobject]@{ Id = 'f1'; Title = 'Host'; FieldType = 'Text'; SectionId = 's1'; Value = 'db01' }
            [pscustomobject]@{ Id = 'f2'; Title = 'Key'; FieldType = 'Concealed'; SectionId = 's1'; Value = 'hidden' }
        )
        $metadata = (Get-OpSecretInfo @app -Filter Web).Metadata
        $metadata.Tags, $metadata.Host, $metadata.Notes | Should -Be 'work', 'db01', 'old note'
        $metadata.ContainsKey('Key') | Should -BeFalse
    }

    It 'archives an item' {
        Remove-OpSecret Web @app | Should -BeTrue
        $client.Calls[0].Name, $client.Calls[0].Id | Should -Be 'Archive', 'i1'
    }

    It 'reports removing an item that does not exist' {
        { Remove-OpSecret Missing @app -ErrorAction Stop } | Should -Throw '*does not exist*'
    }

    It 'checks the vault' {
        Test-OpSecretVault @app | Should -BeTrue
        Test-OpSecretVault Registered @{ AccountName = 'A'; OPVault = 'None'; UseDesktopApp = $true } -ErrorVariable failure -ErrorAction SilentlyContinue | Should -BeFalse
        "$failure" | Should -BeLike "*'None' was not found*"
    }

    It 'needs OPVault' {
        { Get-OpSecret Web Registered -AdditionalParameters @{ UseDesktopApp = $true } -ErrorAction Stop } | Should -Throw '*also needs OPVault*'
    }

    It 'reports the reason if the app cannot be reached' {
        Mock Get-DesktopClient -ModuleName $module { throw [Exception]::new('outer', [Exception]::new('app is locked')) }
        Get-OpSecret Web @app -ErrorVariable failure -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        "$failure" | Should -BeLike '*app is locked*'
    }

    It 'does not connect again after another error' {
        $client | Add-Member ScriptMethod ListVaults { throw 'Denied authorization' } -Force
        Get-OpSecret Web @app -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        Should -Invoke Get-DesktopClient -ModuleName $module -Times 1 -Exactly
    }

    It 'does not blame AccountName if op cannot reach the app' {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '' 'cannot connect to 1Password app, make sure it is running' 1 }
        $failure = { InModuleScope $module { Resolve-DesktopAccount 'my.1password.com' } } | Should -Throw '*make sure it is running*' -PassThru
        "$failure" | Should -Not -BeLike '*Set AccountName*'
    }

    It 'finds the account for <Label>' -ForEach @(
        @{ Label = 'an address'; Name = 'my.1password.com'; Expected = 'ID1' }
        @{ Label = 'a full address'; Name = 'https://Team.1password.eu/'; Expected = 'ID2' }
        @{ Label = 'an ID, without op'; Name = 'ABCDEF'; Expected = 'ABCDEF' }
        @{ Label = 'a name, without op'; Name = 'My Family'; Expected = 'My Family' }
    ) {
        if ($Label -notlike '*without op') {
            Mock Invoke-OpCommand -ModuleName $module { New-Result '[{ "url": "my.1password.com", "account_uuid": "ID1" }, { "url": "team.1password.eu", "account_uuid": "ID2" }]' }
        }
        InModuleScope $module -Parameters @{ Name = $Name } { param ($Name) Resolve-DesktopAccount $Name } | Should -Be $Expected
    }

    It 'explains <Label>' -ForEach @(
        @{ Label = 'an unknown address'; Name = 'x.1password.com'; Message = 'Found 0 accounts*' }
        @{ Label = 'a missing name with two accounts'; Name = ''; Message = 'Found 2 accounts*' }
    ) {
        Mock Invoke-OpCommand -ModuleName $module { New-Result '[{ "url": "a.1password.com", "account_uuid": "ID1" }, { "url": "b.1password.com", "account_uuid": "ID2" }]' }
        { InModuleScope $module -Parameters @{ Name = $Name } { param ($Name) Resolve-DesktopAccount $Name } } | Should -Throw $Message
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

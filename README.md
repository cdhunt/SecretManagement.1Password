# SecretManagement.1Password

A [SecretManagement](https://github.com/PowerShell/SecretManagement) extension for [1Password](https://1password.com/). It uses the [1Password CLI](https://developer.1password.com/docs/cli/) to read and store logins and passwords.

[![Build](https://github.com/cdhunt/SecretManagement.1Password/actions/workflows/powershell.yml/badge.svg?branch=main)](https://github.com/cdhunt/SecretManagement.1Password/actions/workflows/powershell.yml)
[![PowerShell Gallery](https://img.shields.io/powershellgallery/v/SecretManagement.1Password)](https://www.powershellgallery.com/packages/SecretManagement.1Password)
[![Downloads](https://img.shields.io/powershellgallery/dt/SecretManagement.1Password)](https://www.powershellgallery.com/packages/SecretManagement.1Password)

## Install

```powershell
Install-PSResource SecretManagement.1Password
```

Works in Windows PowerShell 5.1 and in PowerShell 7. In Windows PowerShell, use `Install-Module SecretManagement.1Password` if `Install-PSResource` is not available.

You also need version 2 of the [1Password CLI](https://developer.1password.com/docs/cli/get-started/) in your path, with access to your account. Use one of these ways:

- Turn on the [1Password app integration](https://developer.1password.com/docs/cli/app-integration/).
- [Add an account](https://developer.1password.com/docs/cli/reference/management-commands/account#account-add) with your password and Secret Key: `op account add --address my.1password.com --email user@example.org`

### If 1Password asks for approval often

With the app integration, 1Password [asks for approval](https://www.1password.dev/cli/app-integration-security/) in each new terminal, and again after 10 minutes without a command. On Windows, a script that runs in a new PowerShell process also needs its own approval.

You can [sign in with your password](https://www.1password.dev/cli/sign-in-manually) instead. Add the account to the CLI as shown above, and then run this in each session before you use the module:

```powershell
$env:OP_BIOMETRIC_UNLOCK_ENABLED = 'false'
Invoke-Expression "$(op signin)"
```

This session ends after 30 minutes without a command. It is less secure, because other processes of your user may be able to use it. It does not change `UseDesktopApp`, which always asks the app.

## Register a vault

```powershell
Register-SecretVault -Name '1Password: MyVault' -ModuleName SecretManagement.1Password -VaultParameters @{
    AccountName = 'myaccount.1password.com'
    OPVault     = 'MyVault'
}
```

`Name` is the name of the vault in SecretManagement. It can differ from the name in 1Password. Register one SecretManagement vault for each 1Password vault that you use.

| Vault parameter | |
|---|---|
| `AccountName` | The address that you sign in to, such as `myaccount.1password.com`. Personal accounts normally use `my.1password.com`. The default is the default account of the 1Password CLI. |
| `OPVault` | The name or ID of the 1Password vault. |
| `UseDesktopApp` | Set it to `$true` to [use the desktop app](#use-the-desktop-app) instead of the CLI. |

All are optional, but `Test-SecretVault` warns if `AccountName` or `OPVault` is missing.

> [!WARNING]
> Without `OPVault`, the 1Password CLI searches all vaults of the account. Reading or changing a secret then fails if two vaults have an item with the same name. New items go to the default vault of the 1Password CLI.

### Use the desktop app

This is new, and off by default. The module can connect to the 1Password desktop app directly, without the CLI:

```powershell
Register-SecretVault -Name '1Password: MyVault' -ModuleName SecretManagement.1Password -VaultParameters @{
    AccountName   = 'myaccount.1password.com'
    OPVault       = 'MyVault'
    UseDesktopApp = $true
}
```

- The app must run, with **Settings > Developer > Integrate with other apps** turned on. It asks for your approval.
- `OPVault` is required.
- To find the account by its address, the module still needs the CLI. Without the CLI, set `AccountName` to the ID of the account.
- Changing an existing login still uses the CLI, because the interface of the app does not support passkeys and could remove one.
- `Get-SecretInfo` does not return `Version` and `AdditionalInformation`.
- You can give several websites to an existing password item. An existing login can get only one, because the CLI changes it.
- This uses [OnePassword.Desktop](https://github.com/cdhunt/onepassword-sdk-dotnet), an unofficial client that 1Password does not support. An update of the app can break it. It is tested only on Windows.

## Use it

```powershell
Set-Secret -Vault '1Password: MyVault' -Name 'My Login' -Secret (Get-Credential)
Get-Secret -Vault '1Password: MyVault' -Name 'My Login'
Get-SecretInfo -Vault '1Password: MyVault' | Select-Object Name, Type, Metadata
Remove-Secret -Vault '1Password: MyVault' -Name 'My Login'
```

- A login is a `PSCredential`, and a password is a `SecureString`.
- If an item has a one-time password, `Get-Secret` returns a hashtable. `totp` has the current code, and `Credentials` or `Password` has the secret.
- `Set-Secret` stores a string, a `SecureString`, a `PSCredential`, or a value such as a number. It does not store hashtables and byte arrays.
- `Get-SecretInfo` lists logins and passwords. If several items have the same name, it lists only the first. The metadata can have `Id`, `Version`, `Created`, `Updated`, `AdditionalInformation`, `Urls` and `Tags`. For an exact name, without wildcards, it also has `Notes` and the custom text fields. It never has hidden fields.
- `Remove-Secret` moves the item to the archive of 1Password.

> [!NOTE]
> When `Set-Secret` changes an existing item with the CLI, the secret is a command-line argument. Other processes on the computer can see it while the command runs. `UseDesktopApp` avoids this, except for an existing login. The secret of a new item is never visible in this way.

### Store more fields

```powershell
Set-Secret -Vault '1Password: MyVault' -Name 'My Login' -Secret (Get-Credential) -Metadata @{
    Urls  = 'https://example.org'
    Tags  = 'work', 'db'
    Notes = 'Main server'
    Host  = 'db01'
}
```

- `Urls` is the website. It replaces all addresses that the item has. A new item can have several. The CLI can change an existing item only to one.
- `Tags` replaces all tags. An empty list, `@()`, removes them.
- Any other name, such as `Host`, is a custom text field. The value can be text, a number, a date or a boolean.
- Metadata that you leave out does not change.
- `Id`, `Version`, `Created`, `Updated` and `AdditionalInformation` are ignored, so you can copy an item with `Get-SecretInfo -Name 'My Login' | Set-Secret -Vault 'Other'`.

> [!WARNING]
> Do not put secrets in the metadata. It is visible in 1Password and in the output of `Get-SecretInfo`, and can be a command-line argument of the CLI.

## Build

```powershell
./build.ps1 Build, Test
```

The module is in `publish/SecretManagement.1Password`. The build needs PowerShell 7.6 or later and the [.NET SDK](https://dotnet.microsoft.com/download) 8.0 or later. `./build.ps1 Test -TestShell powershell` runs the tests in Windows PowerShell 5.1. The build uses [bob.builder](https://github.com/cdhunt/bob/blob/main/builder/readme.md), and installs it if it is missing.

`Test` does not need 1Password. The integration tests create and delete items in a real vault, so use one that is only for tests:

```powershell
$env:OP_TEST_VAULT = 'DevTest'
./build.ps1 Build, Integration
```

They test both the CLI and the desktop app, so turn on both integrations in the app.

To try a build by hand, register the path of `publish/SecretManagement.1Password/SecretManagement.1Password.psd1` as `ModuleName`. PowerShell [does not reload nested modules](https://github.com/PowerShell/PowerShell/issues/2505#issuecomment-263105859), so start a new session after each change.

## Changelog and license

See the [changelog](Changelog.md) for the changes in each version. Licensed under the [MIT License](LICENSE.txt).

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

Both are optional, but `Test-SecretVault` warns if one is missing.

> [!WARNING]
> Without `OPVault`, the 1Password CLI searches all vaults of the account. Reading or changing a secret then fails if two vaults have an item with the same name. New items go to the default vault of the 1Password CLI.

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
- `Get-SecretInfo` lists logins and passwords. If several items have the same name, it lists only the first. The metadata can have `Id`, `Version`, `Created`, `Updated`, `AdditionalInformation` and `Urls`.
- `Remove-Secret` moves the item to the archive of 1Password.

> [!NOTE]
> `Set-Secret` passes the secret to the 1Password CLI as a command-line argument. Other processes on the computer can see it while the command runs.

## Build

```powershell
./build.ps1 Build, Test
```

The module is in `publish/SecretManagement.1Password`. The build needs PowerShell 7.6 or later. `./build.ps1 Test -TestShell powershell` runs the tests in Windows PowerShell 5.1. The build uses [bob.builder](https://github.com/cdhunt/bob/blob/main/builder/readme.md), and installs it if it is missing.

`Test` does not need 1Password. The integration tests create and delete items in a real vault, so use one that is only for tests:

```powershell
$env:OP_TEST_VAULT = 'DevTest'
./build.ps1 Build, Integration
```

To try a build by hand, register the path of `publish/SecretManagement.1Password/SecretManagement.1Password.psd1` as `ModuleName`. PowerShell [does not reload nested modules](https://github.com/PowerShell/PowerShell/issues/2505#issuecomment-263105859), so start a new session after each change.

## Changelog and license

See the [changelog](Changelog.md) for the changes in each version. Licensed under the [MIT License](LICENSE.txt).

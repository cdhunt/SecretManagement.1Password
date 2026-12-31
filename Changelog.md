# Changelog

<!-- The section for the current major.minor version becomes the release notes on the PowerShell Gallery. -->

## 1.4

- Feature: A new secret is no longer a command-line argument of the 1Password CLI. This is still necessary to change an existing item.
- Feature: A new item can have several websites, and tags with a comma, also with the CLI.
- Fix: `Set-Secret` works with the CLI if PowerShell has piped input, for example in GitHub Actions. Before, it failed with "invalid JSON in piped input".

## 1.3

- Feature: `Set-Secret -Metadata` stores a website, tags, notes and custom text fields. Before, it stored only the secret and gave a warning.
- Feature: `Get-SecretInfo` returns the tags of an item. For an exact name, it also returns the notes and the custom text fields.
- Feature: With `UseDesktopApp`, an item can have several websites. This uses OnePassword.Desktop 0.2.0.
- Change: `Set-Secret` reports an error, and does not store the secret, if it cannot store the metadata.

## 1.2

- Feature: The vault parameter `UseDesktopApp` uses the 1Password desktop app instead of the 1Password CLI. It is off by default. Secrets are then not visible as command-line arguments, except when you change an existing login.
- Change: The module uses OnePassword.Desktop 0.1.1, which connects again after the 1Password app was locked. The module no longer does this itself.
- Fix: `Set-Secret` with `-Metadata`, or with the output of `Get-SecretInfo`, no longer moves the item to the archive. It stores the secret, and warns that it cannot store the metadata.

## 1.1

- Feature: `Get-SecretInfo` returns metadata: the ID, version, dates, URLs and additional information of the item.
- Feature: The module runs `op` instead of `op.exe`, so it can work on Linux and macOS.
- Change: Errors from the 1Password CLI are no longer hidden. `Set-Secret`, `Get-Secret` and `Get-SecretInfo` report them.
- Change: `Set-Secret` reports an error for a type that it cannot store, such as a hashtable or a byte array.
- Change: The manifest requires Microsoft.PowerShell.SecretManagement 1.1.2.
- Fix: Names and secrets can contain quotes and backslashes.
- Fix: Names and secrets with characters outside ASCII are read correctly.
- Fix: No console window opens when the module calls the 1Password CLI.
- Fix: The `Get-Secret` function of the extension returns the password with `-AsPlainText`, not the user name.
- Fix: `Test-SecretVault` returns `$false` if there are no vaults.

## 1.0

- Works with version 2 of the 1Password CLI.

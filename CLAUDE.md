# CLAUDE.md

A SecretManagement extension that runs the 1Password CLI (`op`). User documentation is in `README.md`; this file covers what you need to change the code.

## Commands

```powershell
./build.ps1 Build                                  # assembles the module into publish/
./build.ps1 Build, Test                            # what to run before you finish
./build.ps1 Test -Prebuilt -TestShell powershell   # tests publish/ in Windows PowerShell 5.1
$env:OP_TEST_VAULT = 'DevTest'; ./build.ps1 Integration   # uses a real 1Password vault
```

- **A direct Pester run loads `publish/`, not `src/`.** Run `Build` after each change.
- `Test` works without 1Password, and skips `test/Integration.Tests.ps1`. `Integration` fails if a test is skipped.
- Do not run `Integration` twice at the same time: all runs share the vault registry of SecretManagement.
- `Test` installs Pester and SecretManagement for the current user if they are missing.

## How the module works

SecretManagement looks for the five commands in a nested module, `SecretManagement.1Password.Extension`. The outer module has only a manifest, which `build.ps1` generates.

bob.builder adds load lines only to a root module. Therefore `build.ps1` copies the extension with `Files`, and its `.psm1` loads `public/` and `private/` itself. A new command also needs an entry in `FunctionsToExport` of the extension manifest.

If the vault parameter `UseDesktopApp` is true, the commands use `lib/OnePassword.Desktop.dll` instead of `op`. The functions with `Desktop` in their name throw exceptions, and the commands report them with `Write-DesktopError`. The client is kept for the session, because the app asks for approval again for each new one.

The build gets the DLL from the NuGet package [OnePassword.Desktop](https://github.com/cdhunt/onepassword-sdk-dotnet), which `src/dotnet/dependencies.csproj` names. The package has no license file, so `lib/` has a copy. To use another version, change the project file and update the hashes in `packages.lock.json`:

```powershell
dotnet restore src/dotnet/dependencies.csproj --force-evaluate -p:RestoreLockedMode=false
```

Things that are easy to break:

- **Passkeys.** Do not change an existing login with the desktop app. Its interface does not support passkeys and could remove one.
- **Windows PowerShell 5.1.** Do not use a ternary, `??`, or .NET members that only PowerShell 7 has, such as `ProcessStartInfo.ArgumentList`. `ConvertFrom-Json` returns an array as one object, and dates as strings.
- **Arguments.** Give `Invoke-OpCommand` plain values. It quotes them.
- **Input.** `op item create` and `op item edit` read an item from their input if it is a pipe, and inherit the pipe of PowerShell. Create items with `-InputText`, and use `-NoInput` for changes. Do not change an item with JSON, because `op` then removes a passkey.
- **Names of the commands.** `Get-Secret` also exists in SecretManagement. The unit tests import the extension with the prefix `Op`.
- **Secrets in messages.** Do not write arguments to the verbose or error stream, because they can have a password.
- **Not found.** `op` has the same exit code for all errors. `Test-ItemNotFound` checks the text.

## Conventions

- Write comments, help, errors and documentation in short, plain sentences.
- Tests are named for the behavior, and use `-ForEach` with a `Label` for variants.
- Integration tests put the random ID of the run in the name of each item, and delete only those items.
- When behavior changes, update `README.md` and `Changelog.md`.

## Versions and releases

- `version.json` has the major and minor version. [nbgv](https://github.com/dotnet/Nerdbank.GitVersioning) adds the rest from the git history.
- `Changelog.md` needs a section `## <major>.<minor>` for the current version, or the build fails.
- `.github/workflows/powershell.yml` builds once, and tests that build on Linux and in Windows PowerShell. A push to `main` also runs the CLI part of the integration tests, with the service account in the secret `OP_SERVICE_ACCOUNT_TOKEN`. So does starting the workflow by hand from another branch. Run the desktop app part yourself. Starting the workflow by hand from `main` publishes the module without the integration tests, so check first that they passed for the last push. Wait about an hour after several runs, because 1Password limits the requests.

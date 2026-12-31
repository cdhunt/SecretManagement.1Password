# Runs the 1Password CLI, and returns its output, its errors and its exit code. The caller decides what a failure means.
function Invoke-OpCommand {
    param (
        [Parameter(Mandatory)]
        [string[]]$ArgumentList,

        # The input of the program
        [string]$InputText,

        # op item edit reads an item from its input if that is a pipe, and op inherits the pipe if PowerShell has one
        [switch]$NoInput,

        # Only the tests use another program
        [string]$FilePath = 'op'
    )

    $info = [System.Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $FilePath
    $info.Arguments = ($ArgumentList | ForEach-Object { ConvertTo-NativeArgument $_ }) -join ' '
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = [bool]$InputText
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $info.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $info
    try {
        try {
            if ($NoInput -and (Test-InputRedirected)) { Set-EmptyInput $info }
            # In Windows PowerShell, Start writes the byte order mark of this encoding to the input
            $encoding = if ($InputText -and $PSVersionTable.PSVersion.Major -lt 6) { [Console]::InputEncoding }
            $mark = $encoding -and $encoding.GetPreamble()
            if ($mark) { [Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false) }
            try { $null = $process.Start() }
            finally { if ($mark) { [Console]::InputEncoding = $encoding } }
        }
        catch { throw "Cannot start the 1Password CLI '$FilePath'. Check that it is installed and in the path. $($_.Exception.Message)" }

        # Use all streams at the same time. A full buffer of another one would block the process.
        $errors = $process.StandardError.ReadToEndAsync()
        $output = $process.StandardOutput.ReadToEndAsync()
        if ($InputText) {
            # Not the text writer, because its encoding depends on the console
            $bytes = [System.Text.UTF8Encoding]::new($false).GetBytes($InputText)
            try {
                $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
                $process.StandardInput.Close()
            }
            # The program ended without reading its input. Its error says why.
            catch [System.IO.IOException] { Write-Verbose 'The 1Password CLI did not read its input' }
        }
        $process.WaitForExit()

        [pscustomobject]@{
            StdOut   = $output.GetAwaiter().GetResult()
            StdErr   = $errors.GetAwaiter().GetResult().Trim()
            ExitCode = $process.ExitCode
        }
    }
    finally { $process.Dispose() }
}

function Test-InputRedirected { [Console]::IsInputRedirected }

# Lets a shell start the program with the empty input device, which is not a pipe. .NET cannot do this.
function Set-EmptyInput {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '')]
    param ([System.Diagnostics.ProcessStartInfo]$Info)

    $program = (Get-Command $Info.FileName -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    if ([Environment]::OSVersion.Platform -ne 'Win32NT') {
        # The shell passes the arguments on without reading them
        $Info.FileName = '/bin/sh'
        $Info.Arguments = '-c "exec \"$0\" \"$@\" </dev/null" ' + (ConvertTo-NativeArgument $program) + ' ' + $Info.Arguments
        return
    }

    # The limit of cmd is 8191 characters
    if ($program.Length + $Info.Arguments.Length -gt 8000) { throw 'The value is too long for a change while PowerShell has piped input.' }
    # cmd replaces !name! after it looked for special characters, so it does not read the arguments
    $Info.EnvironmentVariables['SM1P_PROGRAM'] = $program
    $Info.EnvironmentVariables['SM1P_ARGUMENTS'] = $Info.Arguments
    $Info.FileName = Join-Path ([Environment]::SystemDirectory) 'cmd.exe'
    $Info.Arguments = '/d /v:on /s /c ""!SM1P_PROGRAM!" !SM1P_ARGUMENTS! <nul"'
}

# Runs the 1Password CLI, and returns its output, its errors and its exit code. The caller decides what a failure means.
function Invoke-OpCommand {
    param (
        [Parameter(Mandatory)]
        [string[]]$ArgumentList,

        # Only the tests use another program
        [string]$FilePath = 'op'
    )

    $info = [System.Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $FilePath
    $info.Arguments = ($ArgumentList | ForEach-Object { ConvertTo-NativeArgument $_ }) -join ' '
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $info.StandardErrorEncoding = [System.Text.Encoding]::UTF8

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $info
    try {
        try { $null = $process.Start() }
        catch { throw "Cannot start the 1Password CLI '$FilePath'. Check that it is installed and in the path. $($_.Exception.Message)" }

        # Read both streams at the same time. A full buffer of the other one would block the process.
        $errors = $process.StandardError.ReadToEndAsync()
        $output = $process.StandardOutput.ReadToEnd()
        $process.WaitForExit()

        [pscustomobject]@{
            StdOut   = $output
            StdErr   = $errors.GetAwaiter().GetResult().Trim()
            ExitCode = $process.ExitCode
        }
    }
    finally { $process.Dispose() }
}

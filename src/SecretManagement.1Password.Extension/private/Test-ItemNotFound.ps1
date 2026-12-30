# op has the same exit code for all errors, so only the text shows that an item does not exist.
function Test-ItemNotFound {
    param ([pscustomobject]$Result)

    $Result.ExitCode -ne 0 -and $Result.StdErr -match "isn't an item"
}

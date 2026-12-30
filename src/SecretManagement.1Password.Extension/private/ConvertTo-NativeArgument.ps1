# Quotes one argument for a command line. ProcessStartInfo.ArgumentList does this too, but not in Windows PowerShell.
function ConvertTo-NativeArgument {
    param ([string]$Value)

    if ($Value -and $Value -notmatch '[\s"]') { return $Value }
    # Backslashes are only special before a quote, and the closing quote is one
    $escaped = $Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1'
    '"' + $escaped + '"'
}

# The app knows an account by its ID or its name in the sidebar, but AccountName is normally a sign-in address. Only op can
# translate that.
function Resolve-DesktopAccount {
    param ([string]$AccountName)

    if ($AccountName -and $AccountName -notmatch '^(https?://)?[\w-]+(\.[\w-]+)+/?$') { return $AccountName }

    $advice = 'Set AccountName to the ID of the account. "op account list" shows it as account_uuid with "--format json".'
    try { $result = Invoke-OpCommand 'account', 'list', '--format', 'json' }
    catch { throw "The 1Password CLI is needed to find the account '$AccountName'. $advice" }
    if ($result.ExitCode -ne 0) { throw "The 1Password CLI cannot find the account '$AccountName': $($result.StdErr)" }

    $accounts = $result.StdOut | ConvertFrom-Json
    $address = $AccountName -replace '^https?://' -replace '/$'
    $found = @($accounts | Where-Object { !$address -or $_.url -eq $address } | Select-Object -ExpandProperty account_uuid -Unique)
    if ($found.Count -ne 1) { throw "Found $($found.Count) accounts for AccountName '$AccountName', but need one. $advice" }
    $found[0]
}

# Returns the item with this name, or nothing if it does not exist. Other failures, such as an ambiguous name, are exceptions.
function Find-OpItem {
    param ([string]$Name, [string[]]$Target)

    $result = Invoke-OpCommand (@('item', 'get', $Name) + $Target + '--format', 'json')
    if (Test-ItemNotFound $result) { return }
    if ($result.ExitCode -ne 0) { throw $result.StdErr }
    $result.StdOut | ConvertFrom-Json
}

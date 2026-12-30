# The build adds load lines only to a root module, so this nested module loads its own functions.
foreach ($folder in 'private', 'public') {
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot $folder) -Filter *.ps1) { . $file.FullName }
}

# End the sessions in the desktop app
$ExecutionContext.SessionState.Module.OnRemove = { foreach ($client in @($script:DesktopClients.Values)) { $client.Dispose() } }

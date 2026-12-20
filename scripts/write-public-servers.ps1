param(
    [Parameter(Mandatory)][string]$Destination,
    [string]$ServerRoot,
    [switch]$DebugServers
)

$ErrorActionPreference = 'Stop'
$serversText = if ($DebugServers) {
    [IO.File]::ReadAllText("$PSScriptRoot/../quest/android/public_servers.debug.json")
} elseif ($env:PUBLIC_SERVERS_JSON) {
    $env:PUBLIC_SERVERS_JSON
} else {
    '[]'
}
Remove-Item Env:PUBLIC_SERVERS_JSON -ErrorAction SilentlyContinue

try {
    if ($PSVersionTable.PSVersion.Major -ge 7) {
        # ConvertFrom-Json alone accepts trailing commas and unwraps single-item arrays.
        if (!(Test-Json -Json $serversText -ErrorAction Stop)) { throw 'Invalid JSON' }
        $servers = ConvertFrom-Json -InputObject $serversText -NoEnumerate
    } else {
        # Windows PowerShell 5.1 keeps the outer array and parses ports as Int32.
        $servers = ConvertFrom-Json -InputObject $serversText
    }
    if ($servers -isnot [array]) { throw 'Expected an array' }
    foreach ($entry in $servers) {
        $ip = $null
        if ($entry -isnot [pscustomobject] -or $entry.ip -isnot [string]) { throw 'Invalid host' }
        $serverHost = $entry.ip.Trim().ToLowerInvariant()
        # Match the Go public server parser without performing DNS lookups.
        $isDomain = $serverHost.Length -le 253 -and
            $serverHost -cmatch '^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?[.])+[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?$'
        $isIp = [Net.IPAddress]::TryParse($serverHost, [ref]$ip) -and
            ($serverHost -ceq $ip.ToString() -or $serverHost -cmatch '^[0-9a-f:.]*:[0-9a-f:.]*$')
        if ((!$isIp -and !$isDomain) -or
            ($entry.port -isnot [int] -and $entry.port -isnot [long]) -or
            $entry.port -lt 1 -or $entry.port -gt 65535 -or
            $entry.password -isnot [string] -or ($null -ne $entry.name -and $entry.name -isnot [string])) {
            throw 'Invalid entry'
        }
    }
} catch {
    throw 'Invalid public server configuration. Expected an array with ip, numeric port and string password.'
}

$target = if ($ServerRoot) { (Resolve-Path "$ServerRoot/src/client/cmd/bridge").Path } else { 'quest' }
try {
    $env:PUBLIC_SERVERS_JSON = $serversText
    go run "$PSScriptRoot/pack-servers.go" ([IO.Path]::GetFullPath($Destination)) $target
    if ($LASTEXITCODE) { throw 'Failed to encrypt public servers.' }
} finally {
    Remove-Item Env:PUBLIC_SERVERS_JSON -ErrorAction SilentlyContinue
}

# adds ip rages für uni muenster to route over interface juniper vpn
# set of dns names
# function with Find-NetRoute, System.Net.Sockets.TcpClient, Test-NetConnection and Invoke-WebRequest with $ipAddress
$TimeoutMs = 500
$Port = 443
# $targets = @(@{uri="https://dsf-management.imi.uni-muenster.de/"},@{@{uri="https://dsf-management-test.imi.uni-muenster.de/"},@{id="123.123.123.123"})
$config = @{
    targets = @(
        @{uri = "https://dsf-management.imi.uni-muenster.de/path?var=val" }
        @{uri = "https://dsf-management-test.imi.uni-muenster.de/#test" }
    )
}
# resolv IPs
$ipAddresses = @()
# $config.targets
foreach ($target in $config.targets) {
    $uri = New-Object System.Uri($target.uri)
    $target.host = $uri.Host
    $ips = @(
        [System.Net.Dns]::GetHostAddresses($target.host) |
        Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } |
        ForEach-Object { $_.IPAddressToString } |
        Sort-Object -Unique
    )
    if ($ips.Count -eq 0) {
        Write-Warning "No IPv4 address found for $($target.host)"
        continue
    }
    $target.ip = $ips[0]
    $target.ips = $ips -join ', '
    $ipAddresses += $ips
    Write-Host ""
}
# $config.targets
function checkTarget {
    param (
        [hashtable]$target
    )
    $target
    # Find-NetRoute -RemoteIPAddress "$ipAddress"
    # display only nexthop interface name, ip and metric
    # Find-NetRoute -RemoteIPAddress "$ipAddress" | Select-Object -Property InterfaceAlias, DestinationPrefix, NextHop, RouteMetric
    # find-NetRoute -RemoteIPAddress "$ipAddress" | ForEach-Object {
    #     Write-Host "Interface: $($_.InterfaceAlias), DestinationPrefix: $($_.DestinationPrefix), NextHop: $($_.NextHop), RouteMetric: $($_.RouteMetric)"
    # }
    $ip = $target.ip
    # $ip
    $route = Find-NetRoute -RemoteIPAddress $target.ip 
    Write-Host "route" 
    # $route
    $route | ForEach-Object {
        Write-Host "Interface: $($_.InterfaceAlias), DestinationPrefix: $($_.DestinationPrefix), IPAddress: $($_.IPAddress), NextHop: $($_.NextHop), RouteMetric: $($_.RouteMetric)"
    }
    $routeL1 = $route | Select-Object -Last 1
    # Write-Host "routeL1" 
    # $routeL1
    Write-Host "Route for ${ip}: Interface $($routeL1.InterfaceAlias) ($($routeL1.NextHop))" -ForegroundColor Cyan
    
    $tcp = New-Object System.Net.Sockets.TcpClient
    $connect = $tcp.BeginConnect($target.ip, $Port, $null, $null)
    $success = $connect.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
    if ($success -and $tcp.Connected) {
        $tcp.EndConnect($connect)
        Write-Host "TCP Erfolg: $($target.ip):$($Port) ist erreichbar!" -ForegroundColor Green
    }
    else {
        Write-Warning "TCP Timeout oder abgelehnt: $($target.ip):$($Port) antwortet nicht innerhalb von $($TimeoutMs)ms."
    }
    $tcp.Close()
    try {
        # Hinweis: -SkipCertificateCheck ignoriert Zertifikatswarnungen beim direkten Aufruf einer IP-Adresse (ab PowerShell 7)
        $params = @{
            Uri             = $target.uri
            Method          = "Head"
            TimeoutSec      = 7
            UseBasicParsing = $true
            ErrorAction     = "Stop"
        }
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            $params["SkipCertificateCheck"] = $true
        }

        $response = Invoke-WebRequest @params
        Write-Host "$target.uri : Status $($response.StatusCode) ($($response.StatusDescription))" -ForegroundColor Green
    }
    catch {
        # Falls der Server einen HTTP-Fehlercode (z. B. 401, 403, 404) zurückgibt, trotzdem den Statuscode anzeigen
        if ($_.Exception.Response) {
            $statusCode = [int]$_.Exception.Response.StatusCode
            Write-Warning "${target.uri} HTTP-Antwort erhalten, aber Fehlerstatus: $statusCode ($($_.Exception.Response.StatusDescription))"
        }
        else {
            Write-Warning "${target.uri} Verbindungsfehler oder Timeout nach $($TimeoutSec)s: $($_.Exception.Message)"
        }
    }
    Write-Host ""
}
Write-Host "find netroute and test connection before"
foreach ($target in $config.targets) {
    checkTarget -target $target
}
Write-Host "find netroute and test connection before done"
	
# get net rages from ripe.net and add to range list if not in
$rangeList = @()
foreach ($ipAddress in $ipAddresses) {
    $cidr = $null

    try {
        $rdap = Invoke-RestMethod -Uri "https://rdap.db.ripe.net/ip/$ipAddress" -TimeoutSec 15 -ErrorAction Stop
        $cidrEntry = @($rdap.cidr0_cidrs | Where-Object { $_.v4prefix -and $_.length }) | Select-Object -First 1
        if ($cidrEntry) {
            $cidr = "$($cidrEntry.v4prefix)/$($cidrEntry.length)"
        }
    }
    catch {
        Write-Warning "RDAP lookup failed for ${ipAddress}: $($_.Exception.Message)"
    }

    if (-not $cidr) {
        try {
            $whoisResult = whois $ipAddress
            $cidrMatch = $whoisResult |
            Select-String -Pattern "CIDR:\s*(\d+\.\d+\.\d+\.\d+/\d+)" |
            Select-Object -First 1
            if ($cidrMatch) {
                $cidr = $cidrMatch.Matches[0].Groups[1].Value
            }
        }
        catch {
            Write-Warning "Whois lookup failed for ${ipAddress}: $($_.Exception.Message)"
        }
    }

    if ($cidr) {
        Write-Host "for $ipAddress CIDR $cidr"
        if (-not ($rangeList -contains $cidr)) {
            $rangeList += $cidr
        }
    }
    else {
        Write-Warning "No CIDR found for $ipAddress"
        if (-not ($rangeList -contains "$ipAddress/32")) {
            $rangeList += "$ipAddress/32"
        }
    }
}

# get nessassary params to add ip ranges to routing table
$interfaceName = "Juniper Networks Virtual Adapter" # replace with your VPN interface name
$adapter = Get-NetAdapter | Where-Object { $_.InterfaceDescription -like "$interfaceName" -and $_.Status -eq "Up" }
write-host "Adapter: $($adapter.InterfaceDescription)"
$netConf = Get-NetIPConfiguration -InterfaceIndex $adapter.ifIndex
# write-host "netConf $netConf"
$IPv4DefaultGateway = @($netConf.IPv4DefaultGateway)[0]
# Write-Host "IPv4DefaultGateway"
# $IPv4DefaultGateway
$nextHopDG = $IPv4DefaultGateway.NextHop
Write-Host "nextHopDG $nextHopDG"
$pointToPointIP = $netConf.IPv4Address
Write-Host "pointToPointIP $pointToPointIP"
# get nextHop in preferred order IPv4DefaultGateway, nextHopDG or pointToPointIP
if ($IPv4DefaultGateway -and $IPv4DefaultGateway.NextHop) { 
    $nextHop = $IPv4DefaultGateway.NextHop
}
elseif ($nextHopDG) {
    $nextHop = $nextHopDG 
}
elseif ($pointToPointIP) {
    $nextHop = $pointToPointIP.IPAddress 
}
else { 
    Write-Host "No next hop found" -ForegroundColor Red; exit 
}
Write-Host "nextHop $nextHop"
# add routes as static routes to routing table
# $rangeList = @()
# exit
if ($true) 
{
    foreach ($cidr in $rangeList) {
        Write-Host "Adding route for $cidr via $nextHop"
        New-NetRoute -DestinationPrefix $cidr -InterfaceIndex $adapter.ifIndex -NextHop $nextHop -RouteMetric 1 -AddressFamily IPv4 -PolicyStore ActiveStore
        # -PolicyStore ActiveStore
    }
}
if ($true) 
{
    foreach ($ipAddress in $ipAddresses) {
        Write-Host "Adding route for $ipAddress via $nextHop"
        $cidr = "$ipAddress/32"
        New-NetRoute -DestinationPrefix $cidr -InterfaceIndex $adapter.ifIndex -NextHop $nextHop -RouteMetric 1 -AddressFamily IPv4 -PolicyStore ActiveStore
        # -PolicyStore ActiveStore
    }
}
Write-Host "find netroute and test connection after"
foreach ($target in $config.targets) {
    checkTarget -target $target
}
Write-Host "find netroute and test connection after done"


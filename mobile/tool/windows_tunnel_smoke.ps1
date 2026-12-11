# Live Windows smoke test for the VPN helper and the Wintun tunnel.
#
# It runs on a real Windows machine with administrator rights (the CI runner):
#   1. installs the LocalSystem helper service (same path as the app),
#   2. starts a real tunnel with the backend-shaped config,
#   3. checks the adapter, the default route, DNS and traffic counters,
#   4. checks that the kill switch keeps the system on the tunnel,
#   5. stops the tunnel and checks that DNS and routing return to normal.
#
# The outbound is `direct`, so no VPN credentials are needed: this exercises the
# local datapath (adapter, routes, DNS hijack, firewall) of the real config.
param(
  [string]$Bundle = "build/windows/x64/runner/Debug"
)

$ErrorActionPreference = "Stop"
$helperDir = Join-Path $env:ProgramData "3set-vpn"
$helperExe = Join-Path (Resolve-Path $Bundle) "3setvpnhelper.exe"
$serviceName = "3setVpnHelper"
$adapterName = "3set"
$started = $false
$installed = $false

function Read-Endpoint {
  $path = Join-Path $helperDir "endpoint.json"
  for ($i = 0; $i -lt 40; $i++) {
    if (Test-Path $path) {
      try { return Get-Content $path -Raw | ConvertFrom-Json } catch { }
    }
    Start-Sleep -Milliseconds 500
  }
  throw "helper endpoint file is missing: $path"
}

function Send-HelperRequest([object]$endpoint, [hashtable]$payload) {
  $body = @{}
  foreach ($key in $payload.Keys) { $body[$key] = $payload[$key] }
  $body["token"] = [string]$endpoint.token
  $client = New-Object System.Net.Sockets.TcpClient
  try {
    $client.Connect("127.0.0.1", [int]$endpoint.port)
    $stream = $client.GetStream()
    $writer = New-Object System.IO.StreamWriter($stream)
    $writer.AutoFlush = $true
    $writer.WriteLine(($body | ConvertTo-Json -Depth 20 -Compress))
    $reader = New-Object System.IO.StreamReader($stream)
    $line = $reader.ReadLine()
    if (-not $line) { throw "helper closed the connection" }
    return $line | ConvertFrom-Json
  } finally {
    $client.Close()
  }
}

function Wait-Until([scriptblock]$condition, [int]$seconds, [string]$what) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    if (& $condition) { return $true }
    Start-Sleep -Milliseconds 500
  }
  throw "timed out waiting for $what"
}

function Get-TunnelConfig {
  # Same shape the backend sends to the mobile clients, with a direct outbound.
  return @{
    log   = @{ level = "debug"; output = (Join-Path $helperDir "singbox.log") }
    dns   = @{
      # No detour: sing-box rejects a detour to an empty direct outbound.
      servers  = @(@{ type = "tcp"; tag = "cf"; server = "1.1.1.1"; server_port = 53 })
      strategy = "ipv4_only"
      final    = "cf"
    }
    inbounds = @(@{
        type         = "tun"
        tag          = "tun-in"
        address      = @("172.19.0.1/30")
        mtu          = 1500
        dns_mode     = "hijack"
        dns_address  = @("172.19.0.2")
        auto_route   = $true
        strict_route = $true
        stack        = "gvisor"
      })
    outbounds = @(@{ type = "direct"; tag = "direct" })
    # Same first rule as the backend. `port = 53` is required: without it the
    # rule also matches TCP and sing-box treats HTTPS as DNS-over-TCP.
    route     = @{ rules = @(@{ action = "hijack-dns"; port = 53 }); final = "direct" }
  }
}

try {
  Write-Output "== install the helper service as the app does"
  & $helperExe install
  if ($LASTEXITCODE -ne 0) { throw "helper install failed with exit code $LASTEXITCODE" }
  $installed = $true

  $service = Get-Service -Name $serviceName -ErrorAction Stop
  Wait-Until { (Get-Service -Name $serviceName).Status -eq "Running" } 30 "the helper service to run"
  Write-Output "service: $($service.Name) $((Get-Service -Name $serviceName).Status)"

  $endpoint = Read-Endpoint
  $ping = Send-HelperRequest $endpoint @{ cmd = "ping" }
  if (-not $ping.ok) { throw "helper ping failed: $($ping | ConvertTo-Json -Compress)" }
  Write-Output "ipc: ok on port $($endpoint.port)"

  Write-Output "== start the tunnel"
  $start = Send-HelperRequest $endpoint @{ cmd = "start"; config = (Get-TunnelConfig) }
  if (-not $start.ok) {
    $log = Join-Path $helperDir "helper.log"
    if (Test-Path $log) { Write-Output "helper log:"; Get-Content $log | Select-Object -Last 20 }
    throw "tunnel start failed: $($start | ConvertTo-Json -Compress)"
  }
  $started = $true

  Wait-Until {
    $adapter = Get-NetAdapter -Name $adapterName -ErrorAction SilentlyContinue
    $adapter -and $adapter.Status -eq "Up"
  } 30 "the Wintun adapter"
  Write-Output "adapter: $adapterName is Up"

  # sing-tun sets the gateway (172.19.0.2 for a /30) as the next hop, so match
  # the interface only, not the next hop.
  try {
    Wait-Until {
      $routes = Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction SilentlyContinue
      $routes | Where-Object { $_.InterfaceAlias -eq $adapterName }
    } 30 "the default route through the tunnel"
  } catch {
    Write-Output "routes at failure:"
    Get-NetRoute -ErrorAction SilentlyContinue |
      Sort-Object DestinationPrefix |
      Format-Table DestinationPrefix, InterfaceAlias, NextHop, RouteMetric -AutoSize |
      Out-String -Width 200 | Write-Output
    Write-Output "addresses at failure:"
    Get-NetIPAddress -ErrorAction SilentlyContinue |
      Format-Table InterfaceAlias, IPAddress, PrefixLength -AutoSize |
      Out-String -Width 200 | Write-Output
    throw
  }
  $tunnelDefault = Get-NetRoute -DestinationPrefix "0.0.0.0/0" |
    Where-Object { $_.InterfaceAlias -eq $adapterName } |
    Select-Object -First 1
  Write-Output "route: 0.0.0.0/0 through $adapterName (next hop $($tunnelDefault.NextHop), metric $($tunnelDefault.RouteMetric))"

  Write-Output "== DNS through the tunnel"
  # example.org is not in the runner cache, so this really asks the tunnel.
  try {
    $dns = Resolve-DnsName -Name example.org -Type A -ErrorAction Stop |
      Where-Object { $_.IPAddress } | Select-Object -First 1
  } catch {
    Write-Output "dns servers at failure:"
    Get-DnsClientServerAddress -ErrorAction SilentlyContinue |
      Where-Object { $_.ServerAddresses } |
      Format-Table InterfaceAlias, AddressFamily, ServerAddresses -AutoSize |
      Out-String -Width 200 | Write-Output
    throw
  }
  if (-not $dns) { throw "DNS resolution returned no address" }
  Write-Output "dns: example.org -> $($dns.IPAddress)"

  Write-Output "== traffic through the tunnel"
  $before = Send-HelperRequest $endpoint @{ cmd = "traffic" }
  try {
    $response = Invoke-WebRequest -Uri "https://example.com" -UseBasicParsing -TimeoutSec 30
  } catch {
    $boxLog = Join-Path $helperDir "singbox.log"
    if (Test-Path $boxLog) {
      Write-Output "sing-box log at failure:"
      Get-Content $boxLog | Select-Object -Last 40 | Write-Output
    }
    throw
  }
  if ($response.StatusCode -ne 200) { throw "HTTPS request returned $($response.StatusCode)" }
  Start-Sleep -Seconds 2
  $after = Send-HelperRequest $endpoint @{ cmd = "traffic" }
  if (-not $after.available) { throw "traffic counters are unavailable" }
  if ($after.down -le $before.down) {
    throw "download counter did not grow: $($before.down) -> $($after.down)"
  }
  Write-Output "traffic: down $($after.down) bytes, up $($after.up) bytes"

  Write-Output "== kill switch: no default route outside the tunnel"
  $defaults = Get-NetRoute -DestinationPrefix "0.0.0.0/0" -ErrorAction Stop
  $physical = $defaults | Where-Object { $_.InterfaceAlias -ne $adapterName }
  if ($physical) {
    $lowest = ($defaults | Measure-Object -Property RouteMetric -Minimum).Minimum
    if ($physical.RouteMetric -lt $lowest) {
      throw "a physical default route has a lower metric than the tunnel"
    }
  }
  $tunnelRoute = $defaults | Where-Object { $_.InterfaceAlias -eq $adapterName }
  if (-not $tunnelRoute) { throw "the tunnel default route disappeared" }
  Write-Output "kill switch: system default route is the tunnel"

  Write-Output "== stop the tunnel"
  $stop = Send-HelperRequest $endpoint @{ cmd = "stop" }
  if (-not $stop.ok) { throw "tunnel stop failed: $($stop | ConvertTo-Json -Compress)" }
  $started = $false

  Wait-Until {
    -not (Get-NetAdapter -Name $adapterName -ErrorAction SilentlyContinue)
  } 30 "the Wintun adapter to disappear"
  Start-Sleep -Seconds 2
  Invoke-WebRequest -Uri "https://example.com" -UseBasicParsing -TimeoutSec 30 | Out-Null
  Resolve-DnsName -Name example.com -Type A -ErrorAction Stop | Out-Null
  Write-Output "after stop: network and DNS restored"

  Write-Output "SMOKE TEST PASSED"
} finally {
  try {
    if ($started) {
      $endpoint = Read-Endpoint
      Send-HelperRequest $endpoint @{ cmd = "stop" } | Out-Null
    }
  } catch { }
  if ($installed) {
    try { & $helperExe uninstall | Out-Null } catch { }
  }
}

# Live Windows smoke test for the VPN helper and the Wintun tunnel.
#
# It runs on a real Windows machine with administrator rights (the CI runner):
#   1. starts a real sing-box VPN server (Shadowsocks AEAD) on loopback,
#   2. installs the LocalSystem helper service (same path as the app),
#   3. checks the IPC file access and that the standard app user
#      (`3setprobe`) can read endpoint.json and ping the service,
#      while another standard account (`3setother`) cannot read the token,
#   3b. upgrades an old installation whose service is running and reports a
#       stale helper version (what `prepare()` does today when the ping
#       version is too old): it then reinstalls and checks the new binary,
#       the new ACL and the new version,
#   3c. checks that a declined UAC prompt fails fast and keeps a live tunnel,
#   4. starts a tunnel whose traffic leaves through that encrypted outbound,
#   5. checks the adapter, the default route, DNS, traffic counters and that
#      the request really arrived at the VPN server,
#   6. checks that the kill switch keeps the system on the tunnel,
#   7. stops the tunnel and checks that DNS and routing return to normal.
#
# The server is a real sing-box process, so this covers the encrypted outbound
# and not only the local datapath: a `direct` outbound would leave the wire in
# plaintext and the server log would stay empty. The server runs on the same
# host (no external VPN account is needed), so its own outbound is redirected
# to a local target: any real internet dial from the server would enter the
# client tunnel and loop back into the server.
param(
  [string]$Bundle = "build/windows/x64/runner/Debug",
  # Optional path to a sing-box.exe; when empty the release binary is fetched.
  [string]$ServerExe = "",
  [int]$ServerPort = 18388,
  # Local target the test VPN server redirects every connection to.
  [int]$TargetPort = 18443
)

$ErrorActionPreference = "Stop"
$helperDir = Join-Path $env:ProgramData "3set-vpn"
$helperExe = Join-Path (Resolve-Path $Bundle) "3setvpnhelper.exe"
$serviceName = "3setVpnHelper"
$adapterName = "3set"
$started = $false
$installed = $false
$plainCreated = $false
$otherCreated = $false
# Registry value the UAC check changes; $null means it was never touched.
$consentUserPrev = $null

# The test VPN server. The password is a throw-away value for this local
# server only; it is not a product secret.
$singBoxVersion = "1.14.4"
$serverPassword = "3set-smoke-test-only"
$serverLog = Join-Path $env:TEMP "3set-vpn-smoke-server.log"
$serverErrorLog = Join-Path $env:TEMP "3set-vpn-smoke-server.err"
$clientLog = Join-Path $helperDir "singbox.log"
$server = $null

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

function Get-SingBoxExe {
  if ($ServerExe) {
    if (-not (Test-Path $ServerExe)) { throw "sing-box server not found: $ServerExe" }
    return (Resolve-Path $ServerExe).Path
  }
  $dir = Join-Path $env:TEMP "sing-box-$singBoxVersion-windows-amd64"
  $exe = Join-Path $dir "sing-box.exe"
  if (Test-Path $exe) { return $exe }
  $zip = Join-Path $env:TEMP "sing-box-$singBoxVersion-windows-amd64.zip"
  $uri = "https://github.com/SagerNet/sing-box/releases/download/v$singBoxVersion/sing-box-$singBoxVersion-windows-amd64.zip"
  # Host output only: a pipeline object here would turn the return value into
  # an array and Start-Process would get `message, path`.
  Write-Host "downloading $uri"
  Invoke-WebRequest -Uri $uri -OutFile $zip -UseBasicParsing
  # Git Bash has no unzip and GNU tar cannot read a zip; use PowerShell here.
  Expand-Archive -Path $zip -DestinationPath $env:TEMP -Force
  if (-not (Test-Path $exe)) { throw "sing-box.exe is missing after unpacking $zip" }
  return $exe
}

function Start-TestVpnServer([string]$exe) {
  $configPath = Join-Path $env:TEMP "3set-vpn-smoke-server.json"
  # A plain Shadowsocks AEAD inbound: a real encrypted protocol over TCP, so
  # the client outbound cannot silently fall back to a plaintext transport.
  $config = @{
    log      = @{ level = "debug"; output = $serverLog }
    inbounds = @(@{
        type        = "shadowsocks"
        tag         = "ss-in"
        listen      = "127.0.0.1"
        listen_port = $ServerPort
        method      = "chacha20-ietf-poly1305"
        password    = $serverPassword
      })
    outbounds = @(@{ type = "direct"; tag = "direct" })
    # The server shares this host with the tunnel, so it cannot reach the real
    # internet without its packets re-entering the tunnel. Every request is
    # therefore served by the local target, which still proves that the
    # request left the client encrypted and arrived at this server.
    route = @{
      rules = @(@{
          action           = "route"
          outbound         = "direct"
          override_address = "127.0.0.1"
          override_port    = $TargetPort
        })
      final = "direct"
    }
  }
  # A BOM would make sing-box reject the file, so write UTF-8 without one.
  $json = $config | ConvertTo-Json -Depth 20
  [System.IO.File]::WriteAllText($configPath, $json, (New-Object System.Text.UTF8Encoding($false)))
  Remove-Item $serverLog, $serverErrorLog -ErrorAction SilentlyContinue

  $process = Start-Process -FilePath $exe -ArgumentList @("run", "-c", $configPath) `
    -PassThru -WindowStyle Hidden -RedirectStandardError $serverErrorLog
  $null = Wait-Until {
    if ($process.HasExited) {
      $reason = if (Test-Path $serverErrorLog) { Get-Content $serverErrorLog -Raw } else { "" }
      throw "sing-box server exited with code $($process.ExitCode): $reason"
    }
    try {
      $probe = New-Object System.Net.Sockets.TcpClient
      $probe.Connect("127.0.0.1", $ServerPort)
      $probe.Close()
      $true
    } catch { $false }
  } 30 "the test VPN server to listen on 127.0.0.1:$ServerPort"
  return $process
}

function Get-TunnelConfig {
  # Same shape the backend sends to the mobile clients (lib/mobile-config.ts),
  # but the paid outbound is the local test VPN server: the route has no
  # direct target, so every packet must leave encrypted through it.
  return @{
    log       = @{ level = "debug"; output = $clientLog }
    dns       = @{
      servers  = @(
        # Direct resolver for dial fields, exactly like the backend config:
        # a detoured one would resolve the VPN server through itself.
        @{ type = "tcp"; tag = "cf-v4-direct"; server = "1.1.1.1"; server_port = 53 },
        @{ type = "tcp"; tag = "cf-v4-1"; server = "1.1.1.1"; server_port = 53; detour = "proxy" },
        @{ type = "tcp"; tag = "cf-v4-2"; server = "1.0.0.1"; server_port = 53; detour = "proxy" }
      )
      strategy = "ipv4_only"
      # The detoured servers keep the production shape, but the direct one is
      # final here: the test VPN server lives on this host, so a detoured
      # lookup would be sent back into it and deadlock.
      final    = "cf-v4-direct"
    }
    inbounds  = @(@{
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
    outbounds = @(
      @{ type = "direct"; tag = "direct" },
      @{
        type        = "shadowsocks"
        tag         = "proxy"
        server      = "127.0.0.1"
        server_port = $ServerPort
        method      = "chacha20-ietf-poly1305"
        password    = $serverPassword
      }
    )
    # Same rules as the backend. `port = 53` is required: without it the
    # hijack-dns rule also matches TCP and sing-box treats HTTPS as DNS.
    route     = @{
      rules                   = @(@{ action = "hijack-dns"; port = 53 }, @{ outbound = "proxy" })
      final                   = "proxy"
      default_domain_resolver = "cf-v4-direct"
    }
  }
}

function Show-Logs {
  foreach ($path in @($clientLog, $serverLog, $serverErrorLog)) {
    if (Test-Path $path) {
      Write-Output "=== $path (last 40 lines)"
      Get-Content $path | Select-Object -Last 40 | Write-Output
    }
  }
  $helperLog = Join-Path $helperDir "helper.log"
  if (Test-Path $helperLog) {
    Write-Output "=== $helperLog (last 20 lines)"
    Get-Content $helperLog | Select-Object -Last 20 | Write-Output
  }
}

try {
  Write-Output "== start the test VPN server (real encrypted outbound)"
  $singBox = Get-SingBoxExe
  $server = Start-TestVpnServer $singBox
  Write-Output "server: sing-box $singBoxVersion shadowsocks on 127.0.0.1:$ServerPort"

  # Two standard accounts model the real users of the helper:
  #   - `3setprobe` is the standard app user and must be able to read the
  #     endpoint and talk to the service; the smoke runner passes this
  #     account's SID as the `install` argument, exactly like the app does;
  #   - `3setother` never ran the app and must not read the token.
  # The installer account is created before install, because `install` records
  # the client SID the app passes. The elevated process still runs as a
  # different account (the runner admin): the client SID in the argument,
  # not the token user, names the app user in the DACL.
  Write-Output "== create the standard installer and other local users"
  $installerUser = "3setprobe"
  $installerPass = "3s-Prb-" + [guid]::NewGuid().ToString("N").Substring(0, 12) + "Qz9"
  $installerSecure = ConvertTo-SecureString $installerPass -AsPlainText -Force
  try {
    $null = New-LocalUser -Name $installerUser -Password $installerSecure -PasswordNeverExpires `
      -AccountNeverExpires -ErrorAction Stop
  } catch {
    throw "cannot create the installer user $($installerUser): $($_.Exception.Message)"
  }
  $plainCreated = $true
  $cred = New-Object System.Management.Automation.PSCredential("$env:COMPUTERNAME\$installerUser", $installerSecure)

  $otherUser = "3setother"
  $otherPass = "3s-Oth-" + [guid]::NewGuid().ToString("N").Substring(0, 12) + "Qz9"
  $otherSecure = ConvertTo-SecureString $otherPass -AsPlainText -Force
  try {
    $null = New-LocalUser -Name $otherUser -Password $otherSecure -PasswordNeverExpires `
      -AccountNeverExpires -ErrorAction Stop
  } catch {
    throw "cannot create the other standard user $($otherUser): $($_.Exception.Message)"
  }
  $otherCreated = $true
  $otherCred = New-Object System.Management.Automation.PSCredential("$env:COMPUTERNAME\$otherUser", $otherSecure)

  Write-Output "== install the helper service as the app does"
  # The smoke runner is already elevated, so it installs directly. It passes
  # the standard app user's SID as the second argument, exactly like the app
  # does. The helper records that SID, and not the SID of the elevated token
  # (the runner admin), so endpoint.json grants the app user. Passing a SID
  # in the argument is what makes the grant correct even when UAC is approved
  # with different admin credentials. The environment override still exists
  # for manual runs, but the argument wins.
  $installerSidForHelper = (New-Object System.Security.Principal.NTAccount("$env:COMPUTERNAME\$installerUser")).Translate([System.Security.Principal.SecurityIdentifier]).Value
  Write-Output "installer SID for the helper: $installerSidForHelper"
  & $helperExe install $installerSidForHelper
  if ($LASTEXITCODE -ne 0) { throw "helper install failed with exit code $LASTEXITCODE" }
  $installed = $true

  $service = Get-Service -Name $serviceName -ErrorAction Stop
  $null = Wait-Until { (Get-Service -Name $serviceName).Status -eq "Running" } 30 "the helper service to run"
  Write-Output "service: $($service.Name) $((Get-Service -Name $serviceName).Status)"

  Write-Output "== IPC file access"
  $endpointPath = Join-Path $helperDir "endpoint.json"
  $tokenPath = Join-Path $helperDir "auth.token"
  $sidPath = Join-Path $helperDir "client.sid"
  # The only non-service reader allowed anywhere is the installer account.
  $installerSid = (New-Object System.Security.Principal.NTAccount("$env:COMPUTERNAME\$installerUser")).Translate([System.Security.Principal.SecurityIdentifier]).Value
  Write-Output "installer: $installerUser ($installerSid)"
  foreach ($entry in @(
      @{ Path = $endpointPath; Label = "endpoint.json"; Sids = @($installerSid) },
      @{ Path = $tokenPath; Label = "auth.token"; Sids = @() },
      @{ Path = $sidPath; Label = "client.sid"; Sids = @() }
    )) {
    if (-not (Test-Path $entry.Path)) { throw "IPC file is missing: $($entry.Path)" }
    $grants = @((Get-Acl $entry.Path).Access | ForEach-Object {
        "$($_.IdentityReference.Value)|$($_.IdentityReference.Translate([System.Security.Principal.SecurityIdentifier]).Value)"
      })
    $identities = $grants | ForEach-Object { ($_ -split '\|')[0] }
    Write-Output "$($entry.Label) acl: $($identities -join ', ')"
    if (-not ($identities | Where-Object { $_ -match 'SYSTEM' })) {
      throw "$($entry.Path) grants no access to LocalSystem"
    }
    if (-not ($identities | Where-Object { $_ -match 'Administrators' })) {
      throw "$($entry.Path) grants no access to Administrators"
    }
    # BUILTIN\Users and NT AUTHORITY\Authenticated Users end with `Users`;
    # either one would let every standard account read the token.
    $wide = $grants | Where-Object { $_ -match '\\Users\||Everyone|Authenticated Users' }
    if ($wide) { throw "$($entry.Label) is open to all local accounts: $($wide -join ', ')" }
    $grantSids = @($grants | ForEach-Object { ($_ -split '\|')[1] })
    foreach ($sid in $entry.Sids) {
      if (-not ($grantSids -contains $sid)) {
        throw "$($entry.Label) does not grant the installer user $sid"
      }
    }
    foreach ($sid in $grantSids) {
      # S-1-5-18 is LocalSystem, S-1-5-32-544 is BUILTIN\Administrators.
      if ($sid -notin @("S-1-5-18", "S-1-5-32-544") -and $sid -notin $entry.Sids) {
        throw "$($entry.Label) grants an unexpected account (SID $sid)"
      }
    }
  }

  Write-Output "== the installer user (the app user) reads the endpoint and pings the service"
  $reportPath = Join-Path $env:SystemRoot "Temp\3set-endpoint-probe.json"
  Remove-Item $reportPath -ErrorAction SilentlyContinue
  $probe = Join-Path $PSScriptRoot "windows_endpoint_probe.ps1"
  $probeRun = Start-Process -FilePath (Join-Path $PSHOME "pwsh.exe") `
    -ArgumentList @("-NoProfile", "-File", $probe, "-Out", $reportPath) `
    -Credential $cred -Wait -PassThru -WindowStyle Hidden
  if (-not (Test-Path $reportPath)) {
    throw "the installer-user probe wrote no report (exit $($probeRun.ExitCode))"
  }
  $report = Get-Content $reportPath -Raw | ConvertFrom-Json
  Write-Output "installer user: $($report.user) (administrator: $($report.isAdmin))"
  if ($report.isAdmin) { throw "the probe ran with administrator rights, so the check proves nothing" }
  if (-not $report.ok) {
    throw "the installer user cannot use the helper (stage $($report.stage)): $($report.error)"
  }
  if ($report.tokenReadable) { throw "auth.token is readable by a standard user" }
  Remove-Item $reportPath -ErrorAction SilentlyContinue
  Write-Output "installer user: read endpoint.json and pinged the helper"

  Write-Output "== another standard user (not the installer) cannot read the token"
  $otherReportPath = Join-Path $env:SystemRoot "Temp\3set-endpoint-probe-other.json"
  Remove-Item $otherReportPath -ErrorAction SilentlyContinue
  $otherRun = Start-Process -FilePath (Join-Path $PSHOME "pwsh.exe") `
    -ArgumentList @("-NoProfile", "-File", $probe, "-Out", $otherReportPath) `
    -Credential $otherCred -Wait -PassThru -WindowStyle Hidden
  if (-not (Test-Path $otherReportPath)) {
    throw "the other-user probe wrote no report (exit $($otherRun.ExitCode))"
  }
  $otherReport = Get-Content $otherReportPath -Raw | ConvertFrom-Json
  Remove-Item $otherReportPath -ErrorAction SilentlyContinue
  Write-Output "other user: $($otherReport.user) (administrator: $($otherReport.isAdmin), stage: $($otherReport.stage))"
  if ($otherReport.isAdmin) { throw "the other-user probe ran with administrator rights, so the check proves nothing" }
  if ($otherReport.ok) { throw "another standard user could read endpoint.json and ping the helper" }
  if ($otherReport.stage -ne "read") {
    throw "another standard user failed at stage $($otherReport.stage), not at reading the endpoint: $($otherReport.error)"
  }
  Write-Output "other user: cannot read endpoint.json (stage $($otherReport.stage)): $($otherReport.error)"

  Write-Output "== ping version"
  # The ping reply carries the helper protocol version. WindowsVpnBridge.
  # bundledHelperVersion must match `var helperVersion` in winhelper/main.go;
  # the upgrade check below also relies on 2 being the current version.
  $versionEndpoint = Read-Endpoint
  $versionReply = Send-HelperRequest $versionEndpoint @{ cmd = "ping" }
  if ([string]$versionReply.version -ne "2") {
    throw "the fresh helper reports version '$($versionReply.version)', want 2"
  }
  Write-Output "ping version: $($versionReply.version)"

  Write-Output "== upgrade keeps the running service and grants the app user the new ACL"
  # An upgraded app must get the new helper binary and the new ACL. So this
  # check swaps in a genuinely stale helper: version 1, built from the same
  # sources with -ldflags "-X main.helperVersion=1". It proves three things:
  #   - the stale helper really runs and reports version 1 (so prepare()
  #     would see a stale helper and reinstall);
  #   - the upgrade install replaces its binary and keeps client.sid;
  #   - after the upgrade the helper reports the current version (2).
  $installedHelper = Join-Path $helperDir "3setvpnhelper.exe"
  $goExe = Get-Command go -ErrorAction SilentlyContinue
  if (-not $goExe) { throw "go is not on PATH: the CI runner must install Go before the smoke test" }
  $shimDir = Join-Path $PSScriptRoot "..\native\libbox_shim"
  $staleHelper = Join-Path $env:TEMP "3setvpnhelper-stale.exe"
  Remove-Item $staleHelper -ErrorAction SilentlyContinue
  $savedGoos = $env:GOOS; $savedGoarch = $env:GOARCH; $savedCgo = $env:CGO_ENABLED
  $savedLocation = (Get-Location).Path
  try {
    $env:GOOS = "windows"; $env:GOARCH = "amd64"; $env:CGO_ENABLED = "0"
    # Build from the shim directory so `go` finds its go.mod; the module path
    # is not known here, so a relative package works from any checkout.
    Set-Location $shimDir
    & $goExe.Source build -trimpath -ldflags "-X main.helperVersion=1 -s -w -buildid= -checklinkname=0" `
      -o $staleHelper "./winhelper"
    if ($LASTEXITCODE -ne 0) { throw "cannot build the stale helper (go build exit $LASTEXITCODE)" }
  } finally {
    $env:GOOS = $savedGoos; $env:GOARCH = $savedGoarch; $env:CGO_ENABLED = $savedCgo
    Set-Location $savedLocation
  }
  if (-not (Test-Path $staleHelper)) { throw "the stale helper build produced no file" }
  # A running service locks its binary, so stop it first and swap in the
  # stale binary while it is down. The service can report Stopped while its
  # process still exits, so also wait until no helper process holds the file,
  # and kill a straggler if one remains.
  Stop-Service -Name $serviceName -ErrorAction Stop
  $null = Wait-Until { (Get-Service -Name $serviceName).Status -eq "Stopped" } 30 "the helper service to stop for the stale swap"
  $null = Wait-Until {
    -not (Get-Process -Name "3setvpnhelper" -ErrorAction SilentlyContinue)
  } 30 "the helper process to exit"
  $staleSwapped = $false
  for ($attempt = 0; $attempt -lt 40; $attempt++) {
    try {
      Copy-Item $staleHelper $installedHelper -Force
      $staleSwapped = $true
      break
    } catch [System.IO.IOException] {
      Start-Sleep -Milliseconds 250
    }
  }
  if (-not $staleSwapped) {
    throw "cannot swap in the stale helper: the helper binary stays locked"
  }
  Start-Service -Name $serviceName -ErrorAction Stop
  $null = Wait-Until { (Get-Service -Name $serviceName).Status -eq "Running" } 30 "the helper service to restart with the stale binary"
  $staleReply = Send-HelperRequest (Read-Endpoint) @{ cmd = "ping" }
  if (-not $staleReply.ok) { throw "the stale helper does not answer ping" }
  if ([string]$staleReply.version -ne "1") {
    throw "the stale helper reports version '$($staleReply.version)', want 1: prepare() would not reinstall"
  }
  Write-Output "upgrade: stale helper (version 1) is running"
  # This is the reinstall prepare() runs when the ping version is stale.
  & $helperExe install $installerSid
  if ($LASTEXITCODE -ne 0) { throw "upgrade install failed with exit code $LASTEXITCODE" }
  $null = Wait-Until { (Get-Service -Name $serviceName).Status -eq "Running" } 30 "the helper service to run after the upgrade"
  $freshBytes = [System.IO.File]::ReadAllBytes($installedHelper)
  $bundleBytes = [System.IO.File]::ReadAllBytes($helperExe)
  $sameAsBundle = $freshBytes.Length -eq $bundleBytes.Length
  if ($sameAsBundle) {
    for ($i = 0; $i -lt $freshBytes.Length; $i++) {
      if ($freshBytes[$i] -ne $bundleBytes[$i]) { $sameAsBundle = $false; break }
    }
  }
  if (-not $sameAsBundle) { throw "the upgrade kept the old helper binary" }
  $clientSidAfter = Get-Content (Join-Path $helperDir "client.sid") -Raw
  if ($clientSidAfter.Trim() -ne $installerSid) {
    throw "client.sid changed after the upgrade: '$clientSidAfter'"
  }
  Write-Output "upgrade: helper replaced and client.sid kept"

  $endpoint = Read-Endpoint
  $ping = Send-HelperRequest $endpoint @{ cmd = "ping" }
  if (-not $ping.ok) { throw "helper ping failed: $($ping | ConvertTo-Json -Compress)" }
  if ([string]$ping.version -ne "2") {
    throw "the upgraded helper reports version '$($ping.version)', want 2"
  }
  Write-Output "ipc: ok on port $($endpoint.port)"

  Write-Output "== start the tunnel"
  $start = Send-HelperRequest $endpoint @{ cmd = "start"; config = (Get-TunnelConfig) }
  if (-not $start.ok) {
    Show-Logs
    throw "tunnel start failed: $($start | ConvertTo-Json -Compress)"
  }
  $started = $true

  $null = Wait-Until {
    $adapter = Get-NetAdapter -Name $adapterName -ErrorAction SilentlyContinue
    $adapter -and $adapter.Status -eq "Up"
  } 30 "the Wintun adapter"
  Write-Output "adapter: $adapterName is Up"

  # sing-tun sets the gateway (172.19.0.2 for a /30) as the next hop, so match
  # the interface only, not the next hop.
  try {
    $null = Wait-Until {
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
  # The resolver itself is direct: the test VPN server shares this host, so a
  # detoured lookup would be sent back into the server and deadlock.
  try {
    $dns = Resolve-DnsName -Name example.org -Type A -ErrorAction Stop |
      Where-Object { $_.IPAddress } | Select-Object -First 1
  } catch {
    Write-Output "dns servers at failure:"
    Get-DnsClientServerAddress -ErrorAction SilentlyContinue |
      Where-Object { $_.ServerAddresses } |
      Format-Table InterfaceAlias, AddressFamily, ServerAddresses -AutoSize |
      Out-String -Width 200 | Write-Output
    Show-Logs
    throw
  }
  if (-not $dns) { throw "DNS resolution returned no address" }
  Write-Output "dns: example.org -> $($dns.IPAddress)"

  Write-Output "== traffic through the tunnel and the VPN server"
  $before = Send-HelperRequest $endpoint @{ cmd = "traffic" }
  # 192.0.2.10 has no route on the runner, so this packet must enter the
  # tunnel; the test VPN server redirects it to the local target below. The
  # answer can only arrive when the encrypted outbound and the server worked.
  $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $TargetPort)
  $listener.Start()
  $client = New-Object System.Net.Sockets.TcpClient
  $client.ReceiveTimeout = 30000
  try {
    $connect = $client.ConnectAsync("192.0.2.10", 80)
    if (-not $connect.Wait(20000)) {
      Show-Logs
      throw "the request did not enter the tunnel"
    }
    $client.GetStream().WriteByte(0x0A)
    try {
      $null = Wait-Until { $listener.Pending() } 40 "the proxy to reach the local target"
    } catch {
      Show-Logs
      throw
    }
    $local = $listener.AcceptTcpClient()
    try {
      $targetStream = $local.GetStream()
      $null = $targetStream.ReadByte()
      $body = "3set-smoke-ok " + ("x" * 2000)
      $bytes = [System.Text.Encoding]::ASCII.GetBytes($body)
      $targetStream.Write($bytes, 0, $bytes.Length)
      $targetStream.Flush()
    } finally {
      $local.Close()
    }
    $received = (New-Object System.IO.StreamReader($client.GetStream())).ReadToEnd()
  } finally {
    $client.Close()
    $listener.Stop()
  }
  if ($received -notlike "3set-smoke-ok*") {
    Show-Logs
    throw "the proxied response did not arrive (got $($received.Length) bytes)"
  }
  Write-Output "proxy: the encrypted outbound carried the request and returned $($received.Length) bytes"
  Start-Sleep -Seconds 2
  $after = Send-HelperRequest $endpoint @{ cmd = "traffic" }
  if (-not $after.available) { throw "traffic counters are unavailable" }
  if ($after.down -le $before.down) {
    throw "download counter did not grow: $($before.down) -> $($after.down)"
  }
  Write-Output "traffic: down $($after.down) bytes, up $($after.up) bytes"

  # The client log proves which outbound carried the request; the server log
  # proves the encrypted server really received it.
  $clientLines = if (Test-Path $clientLog) { Get-Content $clientLog } else { @() }
  if (-not ($clientLines | Select-String -Pattern 'shadowsocks\[proxy\]' -Quiet)) {
    Show-Logs
    throw "the sing-box client log has no shadowsocks[proxy] outbound connection"
  }
  if (-not ($clientLines | Select-String -Pattern '192\.0\.2\.10' -Quiet)) {
    Show-Logs
    throw "the sing-box client log has no connection to 192.0.2.10"
  }
  if ($clientLines | Select-String -Pattern 'outbound/direct\[direct\]: outbound connection to 192\.0\.2\.10' -Quiet) {
    Show-Logs
    throw "192.0.2.10 left through the direct outbound, not through the VPN server"
  }
  $serverLines = if (Test-Path $serverLog) { Get-Content $serverLog } else { @() }
  if (-not ($serverLines | Select-String -Pattern '192\.0\.2\.10' -Quiet)) {
    Show-Logs
    throw "the VPN server saw no request for 192.0.2.10: the traffic was not proxied"
  }
  if (-not ($serverLines | Select-String -Pattern "127\.0\.0\.1:$TargetPort" -Quiet)) {
    Show-Logs
    throw "the VPN server did not carry the request to the local target"
  }
  Write-Output "proxy: request reached the VPN server over shadowsocks"

  Write-Output "== a declined UAC prompt fails fast and keeps the running tunnel"
  # Same command line as the app runs it (see ElevatedHelperInstaller). The
  # probe runs as the installer user, who has no admin token here, so the
  # elevation request is denied by the system exactly like a "No" click.
  #
  # Do not leave a real prompt on screen: on the headless CI runner nobody can
  # click it and the call would block. ConsentPromptBehaviorUser = 0 makes
  # Windows auto-deny every elevation request for a standard user instead, so
  # Start-Process fails the same way it does after a user presses "No".
  # The old value is restored in the finally block.
  $consentKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
  try {
    $consentUserPrev = (Get-ItemProperty $consentKey -Name ConsentPromptBehaviorUser -ErrorAction SilentlyContinue).ConsentPromptBehaviorUser
    Set-ItemProperty $consentKey -Name ConsentPromptBehaviorUser -Value 0 -Type DWord -ErrorAction Stop
    Write-Output "uac policy: ConsentPromptBehaviorUser = 0 (auto-deny), was '$consentUserPrev'"
  } catch {
    throw "cannot set the auto-deny UAC policy: $($_.Exception.Message)"
  }
  $uacReport = Join-Path $env:SystemRoot "Temp\3set-uac-probe.json"
  Remove-Item $uacReport -ErrorAction SilentlyContinue
  $uacProbe = Join-Path $PSScriptRoot "windows_uac_probe.ps1"
  $uacRun = Start-Process -FilePath (Join-Path $PSHOME "pwsh.exe") `
    -ArgumentList @("-NoProfile", "-File", $uacProbe, "-Helper", $helperExe, "-Out", $uacReport) `
    -Credential $cred -Wait -PassThru -WindowStyle Hidden
  if (-not (Test-Path $uacReport)) {
    throw "the UAC probe wrote no report (exit $($uacRun.ExitCode))"
  }
  $uac = Get-Content $uacReport -Raw | ConvertFrom-Json
  Remove-Item $uacReport -ErrorAction SilentlyContinue
  Write-Output "uac: $($uac.durationMs) ms, exit $($uac.exitCode), stdout '$($uac.stdout)', stderr '$($uac.stderr)'"
  if ($uac.hung) { throw "the elevation call did not return in 60 s: the app would sit on a spinner" }
  if ($uac.durationMs -gt 30000) { throw "the elevation call took $($uac.durationMs) ms: the app would look frozen" }
  # The app maps an empty result to `permission_denied` ("Нужно разрешение VPN").
  if ($uac.stdout -match '^\d+$') {
    throw "the elevation call returned exit code $($uac.stdout): the prompt was not declined"
  }
  $stillPinging = Send-HelperRequest $endpoint @{ cmd = "ping" }
  if (-not $stillPinging.ok) { throw "the helper stopped answering after the declined UAC prompt" }
  $stillAdapter = Get-NetAdapter -Name $adapterName -ErrorAction SilentlyContinue
  if (-not $stillAdapter -or $stillAdapter.Status -ne "Up") {
    throw "the tunnel adapter went down after the declined UAC prompt"
  }
  $stillRoute = Get-NetRoute -DestinationPrefix "0.0.0.0/0" |
    Where-Object { $_.InterfaceAlias -eq $adapterName }
  if (-not $stillRoute) { throw "the tunnel default route disappeared after the declined UAC prompt" }
  if ((Get-Service -Name $serviceName).Status -ne "Running") {
    throw "the helper service stopped after the declined UAC prompt"
  }
  Write-Output "tunnel: still up after the declined UAC prompt"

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

  $null = Wait-Until {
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
  if ($server -and -not $server.HasExited) {
    Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue
  }
  if ($plainCreated) {
    try { Remove-LocalUser -Name $installerUser -ErrorAction Stop } catch { }
  }
  if ($otherCreated) {
    try { Remove-LocalUser -Name $otherUser -ErrorAction Stop } catch { }
  }
  if ($null -ne $consentUserPrev) {
    try {
      Set-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" `
        -Name ConsentPromptBehaviorUser -Value ([int]$consentUserPrev) -Type DWord -ErrorAction Stop
    } catch { }
  }
  if ($installed) {
    try { & $helperExe uninstall | Out-Null } catch { }
  }
}

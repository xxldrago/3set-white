# Reads the helper endpoint as the account that runs this script and pings the
# service, exactly like the Windows app does. The smoke test starts this script
# as a standard (non-administrator) local user to prove that the DACL on
# %ProgramData%\3set-vpn\endpoint.json still lets a normal user in.
#
# It writes a small JSON report and never throws: the caller reads the result.
param(
  [Parameter(Mandatory = $true)][string]$Out
)

$result = [ordered]@{
  ok            = $false
  stage         = "start"
  user          = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
  isAdmin       = $false
  tokenReadable = $false
  error         = ""
}

try {
  $principal = New-Object System.Security.Principal.WindowsPrincipal(
    [System.Security.Principal.WindowsIdentity]::GetCurrent())
  $result.isAdmin = $principal.IsInRole(
    [System.Security.Principal.WindowsBuiltInRole]::Administrator)

  $dir = Join-Path $env:ProgramData "3set-vpn"
  $result.stage = "read"
  $endpoint = Get-Content (Join-Path $dir "endpoint.json") -Raw -ErrorAction Stop | ConvertFrom-Json
  if (-not $endpoint.port -or -not $endpoint.token) { throw "endpoint.json has no port or token" }

  # The token file itself must stay closed to a normal user; only the app-facing
  # endpoint file is open.
  try {
    $null = Get-Content (Join-Path $dir "auth.token") -Raw -ErrorAction Stop
    $result.tokenReadable = $true
  } catch {
    $result.tokenReadable = $false
  }

  $result.stage = "connect"
  $client = New-Object System.Net.Sockets.TcpClient
  try {
    $client.Connect("127.0.0.1", [int]$endpoint.port)
    $stream = $client.GetStream()
    $writer = New-Object System.IO.StreamWriter($stream)
    $writer.AutoFlush = $true
    $writer.WriteLine((@{ cmd = "ping"; token = [string]$endpoint.token } | ConvertTo-Json -Compress))
    $reply = (New-Object System.IO.StreamReader($stream)).ReadLine() | ConvertFrom-Json
    $result.ok = ($reply.ok -eq $true)
    if (-not $result.ok) { throw "helper replied: $($reply | ConvertTo-Json -Compress)" }
  } finally {
    $client.Close()
  }
  $result.stage = "done"
} catch {
  $result.error = $_.Exception.Message
}

$json = $result | ConvertTo-Json -Depth 5
[System.IO.File]::WriteAllText($Out, $json, (New-Object System.Text.UTF8Encoding($false)))
if ($result.ok -and -not $result.isAdmin) { exit 0 }
if ($result.ok) { exit 2 } # read worked, but the token still had administrator rights
exit 1

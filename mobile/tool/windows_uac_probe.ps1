# Reproduces the elevation call the Windows app makes when it cannot reach the
# helper (ElevatedHelperInstaller.install in windows_vpn_bridge.dart) and
# reports exactly what came back. The smoke test runs it as a standard user
# while a tunnel is live: nobody approves the prompt here, so the call must
# fail quickly and must not touch the running tunnel.
#
# It never throws; the caller reads the JSON report.
param(
  [Parameter(Mandatory = $true)][string]$Helper,
  [Parameter(Mandatory = $true)][string]$Out,
  [int]$LimitSeconds = 60
)

$result = [ordered]@{
  hung       = $false
  exitCode   = -1
  stdout     = ""
  stderr     = ""
  durationMs = 0
  user       = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
}

# Same command line as the app: no exit code on stdout means the user did not
# approve the prompt.
$script = "Start-Process -FilePath '$Helper' -ArgumentList 'install' -Verb RunAs -Wait -PassThru | Select-Object -ExpandProperty ExitCode"
$info = New-Object System.Diagnostics.ProcessStartInfo
$info.FileName = "powershell.exe"
$info.Arguments = "-NoProfile -NonInteractive -Command `"$script`""
$info.RedirectStandardOutput = $true
$info.RedirectStandardError = $true
$info.UseShellExecute = $false
$info.CreateNoWindow = $true

$watch = [System.Diagnostics.Stopwatch]::StartNew()
$process = [System.Diagnostics.Process]::Start($info)
$outTask = $process.StandardOutput.ReadToEndAsync()
$errTask = $process.StandardError.ReadToEndAsync()
if (-not $process.WaitForExit($LimitSeconds * 1000)) {
  $result.hung = $true
  try { $process.Kill($true) } catch { try { $process.Kill() } catch { } }
} else {
  $result.exitCode = $process.ExitCode
  $result.stdout = $outTask.Result.Trim()
  $result.stderr = $errTask.Result.Trim()
}
$result.durationMs = [int]$watch.ElapsedMilliseconds

# Keep the report small: the smoke log shows it.
foreach ($field in @("stdout", "stderr")) {
  if ($result[$field].Length -gt 600) { $result[$field] = $result[$field].Substring(0, 600) }
}

$json = $result | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText($Out, $json, (New-Object System.Text.UTF8Encoding($false)))
exit 0

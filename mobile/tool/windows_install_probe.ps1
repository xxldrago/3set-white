# Installs the helper exactly as the Windows app does (the same elevation call
# as ElevatedHelperInstaller.install in windows_vpn_bridge.dart) and reports
# what came back. The smoke test runs it as the standard installer user; the
# UAC prompt is auto-approved by policy on the headless runner, so the
# elevated helper process runs with that user's SID -- which is the user the
# endpoint.json DACL grants.
#
# It never throws; the caller reads the JSON report.
param(
  [Parameter(Mandatory = $true)][string]$Helper,
  [Parameter(Mandatory = $true)][string]$Out
)

$result = [ordered]@{
  user     = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
  exitCode = -1
  stdout   = ""
  stderr   = ""
  error    = ""
}

# Same command line as the app: a declined or failed elevation prints no exit
# code of the helper process.
$script = "Start-Process -FilePath '$Helper' -ArgumentList 'install' -Verb RunAs -Wait -PassThru | Select-Object -ExpandProperty ExitCode"
$info = New-Object System.Diagnostics.ProcessStartInfo
$info.FileName = "powershell.exe"
$info.Arguments = "-NoProfile -NonInteractive -Command `"$script`""
$info.RedirectStandardOutput = $true
$info.RedirectStandardError = $true
$info.UseShellExecute = $false
$info.CreateNoWindow = $true

try {
  $process = [System.Diagnostics.Process]::Start($info)
  $outTask = $process.StandardOutput.ReadToEndAsync()
  $errTask = $process.StandardError.ReadToEndAsync()
  $process.WaitForExit()
  $result.exitCode = $process.ExitCode
  $result.stdout = $outTask.Result.Trim()
  $result.stderr = $errTask.Result.Trim()
} catch {
  $result.error = $_.Exception.Message
}

foreach ($field in @("stdout", "stderr")) {
  if ($result[$field].Length -gt 600) { $result[$field] = $result[$field].Substring(0, 600) }
}

$json = $result | ConvertTo-Json -Depth 4
[System.IO.File]::WriteAllText($Out, $json, (New-Object System.Text.UTF8Encoding($false)))
exit 0

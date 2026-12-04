<#
.SYNOPSIS
  Registers StoryZenic ZKTeco K40 LAN Sync Agent as a persistent Windows Scheduled Task (runs every 5 minutes on startup).
#>
param(
  [string]$ErpUrl = "https://app.storyzenic.com",
  [string]$DeviceToken = $env:DEVICE_TOKEN,
  [string]$DeviceIp = "192.168.1.201",
  [int]$DevicePort = 4370,
  [string]$PythonExe = "python"
)

if (-not $DeviceToken) {
  Write-Error "Set -DeviceToken or DEVICE_TOKEN environment variable first."
  exit 1
}

$RepoRoot = (Resolve-Path "$PSScriptRoot\..").Path
$TaskName = "StoryZenic-K40-SyncAgent"
$Action = New-ScheduledTaskAction -Execute $PythonExe `
  -Argument "-m sync_agent.agent --erp-url `"$ErpUrl`" --token `"$DeviceToken`" --ip $DeviceIp --port $DevicePort --once" `
  -WorkingDirectory $RepoRoot

$Trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration ([TimeSpan]::MaxValue)
$Settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)

Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Settings $Settings -Force | Out-Null
Write-Host "[ok] Scheduled Task '$TaskName' installed (5-min interval, working dir: $RepoRoot)."

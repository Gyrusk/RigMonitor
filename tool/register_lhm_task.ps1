# Run elevated. Starts LibreHardwareMonitor with admin rights (needed for CPU
# temperature) when the current user signs in, minimised to the tray.
param([string]$Exe = 'W:\RigMonitor\.tooling\lhm\LibreHardwareMonitor.exe', [string]$User)
$ErrorActionPreference = 'Stop'
if (-not $User) { $User = "$env:USERDOMAIN\$env:USERNAME" }

# LHM saves its settings on exit, so stop it before editing them.
Get-Process LibreHardwareMonitor -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Seconds 2
$config = Join-Path (Split-Path $Exe) 'LibreHardwareMonitor.config'
if (Test-Path $config) {
    [xml]$xml = Get-Content $config
    $settings = $xml.configuration.appSettings
    foreach ($pair in @{ startMinMenuItem = 'true'; minTrayMenuItem = 'true'; runWebServerMenuItem = 'true'; listenerIp = '127.0.0.1'; listenerPort = '8085' }.GetEnumerator()) {
        $node = $settings.add | Where-Object key -eq $pair.Key
        if (-not $node) {
            $node = $xml.CreateElement('add'); $node.SetAttribute('key', $pair.Key); [void]$settings.AppendChild($node)
        }
        $node.SetAttribute('value', $pair.Value)
    }
    $xml.Save($config)
}
$action = New-ScheduledTaskAction -Execute $Exe -WorkingDirectory (Split-Path $Exe)
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $User
$principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Highest
$taskSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
Register-ScheduledTask -TaskName 'Rig Monitor sensors (LibreHardwareMonitor)' -Action $action -Trigger $trigger `
    -Principal $principal -Settings $taskSettings -Description 'CPU temperature source for Rig Monitor.' -Force | Out-Null
Start-ScheduledTask -TaskName 'Rig Monitor sensors (LibreHardwareMonitor)'
'registered'

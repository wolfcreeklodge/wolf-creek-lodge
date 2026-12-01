# =============================================================================
# Registers (or re-registers) the Windows scheduled task that runs
# weekly-backup.ps1. Run once, as the owner, from an ordinary PowerShell:
#
#   powershell -ExecutionPolicy Bypass -File C:\wolf-creek-lodge\register-weekly-backup.ps1
#
# Sundays at 20:00. Runs as the signed-in user, only while signed in, so no
# password is stored and Docker Desktop and OneDrive are available. If the
# laptop was off or asleep at 20:00, it runs as soon as it can afterwards.
#
# Check:   Get-ScheduledTaskInfo -TaskName 'Wolf Creek Lodge weekly backup'
# Run now: Start-ScheduledTask   -TaskName 'Wolf Creek Lodge weekly backup'
# Remove:  Unregister-ScheduledTask -TaskName 'Wolf Creek Lodge weekly backup'
# =============================================================================

$ErrorActionPreference = 'Stop'
$name   = 'Wolf Creek Lodge weekly backup'
$script = Join-Path $PSScriptRoot 'weekly-backup.ps1'

$action = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`"" `
    -WorkingDirectory $PSScriptRoot
$trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At '20:00'
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 2) -MultipleInstances IgnoreNew
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited

Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger -Settings $settings `
    -Principal $principal -Description 'Photos, .env, tunnel credentials and a database dump to C:\wcl-assets and OneDrive. Log: C:\wcl-assets\backup.log' `
    -Force | Out-Null

Get-ScheduledTask -TaskName $name | Get-ScheduledTaskInfo | Format-List TaskName, NextRunTime, LastRunTime, LastTaskResult

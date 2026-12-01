# =============================================================================
# Wolf Creek Lodge - weekly backup, run by the Windows scheduled task
# "Wolf Creek Lodge weekly backup" (registered by register-weekly-backup.ps1).
#
# Does what the owner chose on 2026-09-30, end to end and unattended:
#   1. backup-wcl-assets.ps1 to C:\wcl-assets           (photos, .env, cloudflared)
#   2. backup-wcl-assets.ps1 to OneDrive\wcl-assets     (the same, offsite)
#   3. a fresh pg_dump -Fc into C:\wcl-assets\db, copied to OneDrive\wcl-assets\db
#
# Only the dump this run creates is copied to OneDrive. Older dumps in
# C:\wcl-assets\db are never touched, and nothing is ever deleted.
#
# Every run appends to C:\wcl-assets\backup.log. Exit code 0 means all three
# steps succeeded; anything else shows as a failed last run in Task Scheduler.
#
# Run by hand:
#   powershell -ExecutionPolicy Bypass -File C:\wolf-creek-lodge\weekly-backup.ps1
# =============================================================================

$ErrorActionPreference = 'Stop'
$repo     = $PSScriptRoot
$local    = 'C:\wcl-assets'
$oneDrive = if ($env:OneDriveConsumer) { $env:OneDriveConsumer } else { Join-Path $env:USERPROFILE 'OneDrive' }
$offsite  = Join-Path $oneDrive 'wcl-assets'
$log      = Join-Path $local 'backup.log'

New-Item -ItemType Directory -Force -Path $local, (Join-Path $local 'db') | Out-Null

function Log([string] $msg) {
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    Add-Content -Path $log -Value $line -Encoding ASCII
    Write-Host $line
}

# Docker Desktop installs its CLI here; a scheduled task does not always get
# the same PATH as an interactive shell.
$docker = (Get-Command docker -ErrorAction SilentlyContinue).Source
if (-not $docker) { $docker = 'C:\Program Files\Docker\Docker\resources\bin\docker.exe' }

$failed = $false
Log '---- weekly backup start'

foreach ($dest in @($local, $offsite)) {
    try {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'backup-wcl-assets.ps1') -Dest $dest *> $null
        if ($LASTEXITCODE -ne 0) { throw "exit code $LASTEXITCODE" }
        Log "assets OK -> $dest"
    } catch {
        Log "assets FAILED -> ${dest}: $($_.Exception.Message)"
        $failed = $true
    }
}

try {
    if (-not (Test-Path $oneDrive)) { throw "OneDrive folder not found at $oneDrive" }
    $name = 'wolfcreek-{0}.dump' -f (Get-Date -Format 'yyyyMMdd-HHmm')
    $dumpLocal = Join-Path $local "db\$name"

    & $docker exec wcl-database pg_dump -U wolfcreek -d wolfcreek -Fc -f "/tmp/$name"
    if ($LASTEXITCODE -ne 0) { throw "pg_dump failed (is Docker Desktop running?)" }
    & $docker cp "wcl-database:/tmp/$name" $dumpLocal
    if ($LASTEXITCODE -ne 0) { throw 'docker cp failed' }
    & $docker exec wcl-database rm -f "/tmp/$name" | Out-Null

    # A dump that lists no table data is not a backup.
    $listing = cmd /c "`"$docker`" exec -i wcl-database pg_restore -l < `"$dumpLocal`""
    $tableCount = @($listing | Select-String 'TABLE DATA').Count
    if ($tableCount -lt 10) { throw "dump looks incomplete: $tableCount tables" }

    New-Item -ItemType Directory -Force -Path (Join-Path $offsite 'db') | Out-Null
    Copy-Item $dumpLocal (Join-Path $offsite "db\$name") -Force
    $size = '{0:N0} KB' -f ((Get-Item $dumpLocal).Length / 1KB)
    Log "database OK -> $name ($tableCount tables, $size), copied to OneDrive"
} catch {
    Log "database FAILED: $($_.Exception.Message)"
    $failed = $true
}

if ($failed) { Log '---- weekly backup finished WITH ERRORS'; exit 1 }
Log '---- weekly backup finished OK'
exit 0

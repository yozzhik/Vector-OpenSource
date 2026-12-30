param(
  [Parameter(Mandatory)][ValidateRange(7,999999999)][int]$Build,
  [Parameter(Mandatory)][string]$OutputDirectory,
  [Parameter(Mandatory)][string]$BundlePath
)
$ErrorActionPreference='Stop'
# NEVER run this installer exercise on a user's machine or a self-hosted runner.
if ($env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
    $env:RUNNER_OS -cne 'Windows' -or $env:GITHUB_REPOSITORY -cne 'yozzhik/Vector-OpenSource' -or
    $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or !$env:RUNNER_TEMP) {
  throw 'Disposable GitHub-hosted Windows release runner required'
}
$base='https://github.com/yozzhik/Vector-OpenSource'
$dir=Join-Path $env:RUNNER_TEMP "upgrade-rehearsal-$Build"
New-Item -ItemType Directory -Path $dir | Out-Null
$manifestFile=Join-Path $dir 'prior-preview.json'
& curl.exe --fail --location --silent --show-error --retry 3 --output $manifestFile 'https://raw.githubusercontent.com/yozzhik/Vector-OpenSource/updates/preview.json'
if ($LASTEXITCODE -ne 0) { throw 'Previous public feed unavailable' }
$m=Get-Content $manifestFile -Raw | ConvertFrom-Json
if ($m.schema -ne 1 -or $m.repository -cne 'yozzhik/Vector-OpenSource' -or $m.channel -cne 'preview' -or
    $m.build -isnot [long] -or $m.build -le 4 -or $m.build -ge $Build -or $m.sha256 -notmatch '^[a-f0-9]{64}$') {
  throw 'Invalid previous public feed'
}
$oldName="Vector-Setup-x64-$($m.build).exe"
$old=Join-Path $dir $oldName
$oldUrl="$base/releases/download/vector-windows-build-$($m.build)/$oldName"
& curl.exe --fail --location --silent --show-error --retry 3 --output $old $oldUrl
if ($LASTEXITCODE -ne 0 -or (Get-FileHash $old).Hash.ToLowerInvariant() -cne $m.sha256) { throw 'Previous published installer SHA mismatch' }
$installDir=Join-Path $env:LOCALAPPDATA 'Programs\Vector-OpenSource'
$profile=Join-Path $env:LOCALAPPDATA 'Vector-OpenSource'
$legacy=Join-Path $env:LOCALAPPDATA 'Vector'
if ((Test-Path -LiteralPath $installDir) -or (Test-Path -LiteralPath $profile) -or (Test-Path -LiteralPath $legacy)) {
  throw 'Runner has existing data; refusing installation rehearsal'
}
$workspace=Join-Path $profile 'data\workspace.json'
$updates=Join-Path $profile 'updates'
New-Item -ItemType Directory -Path (Split-Path -Parent $workspace),$updates -Force | Out-Null
$legacySentinel=Join-Path $legacy 'synthetic-sentinel.txt'
New-Item -ItemType Directory -Path $legacy | Out-Null
Set-Content -LiteralPath $legacySentinel -Value 'legacy synthetic untouched' -Encoding ascii
$legacyHash=(Get-FileHash $legacySentinel).Hash
$fixture=@{
  schema=1; workspace='Synthetic upgrade'; demoData=$false; activeWs='upgrade-ws'
  workspaces=@(@{id='upgrade-ws';name='Synthetic upgrade';created=1700000000000;data=$null})
  projects=@()
  tasks=@(@{id='upgrade-task';title='Synthetic task';status='todo';list='personal';due='2027-01-02';priority='high';order=1;subs=@();comments=@()})
  events=@(@{id='upgrade-event';title='Synthetic event';start='2027-01-02';end='2027-01-02';time='10:00';note='synthetic event note'})
  diaryNotes=@(@{id='upgrade-note';date='2027-01-02';title='Synthetic note';body='Synthetic note body';created=1700000000000;updated=1700000000000})
  settings=@{hideDone=$true;showDesc=$false;hiddenSections=@();upgradeMarker='preserve'}
}
$fixture|ConvertTo-Json -Depth 10 -Compress|Set-Content -LiteralPath $workspace -Encoding utf8NoBOM -NoNewline
# Use preferences already understood by the previous public installer.
$tabs=Join-Path $profile 'data\local-tabs.json'
@{'upgrade-ws'=@{taskAppearance=@{detailed=$true;lines=$false};taskColumnRatio=0.61}} |
  ConvertTo-Json -Depth 6 -Compress | Set-Content -LiteralPath $tabs -Encoding utf8NoBOM -NoNewline
function Assert-Data {
  $view=(Get-Content -LiteralPath $tabs -Raw | ConvertFrom-Json).'upgrade-ws'
  if ($view.taskAppearance.detailed -ne $true -or $view.taskAppearance.lines -ne $false -or
      $view.taskColumnRatio -ne 0.61) { throw 'Existing local display preferences changed' }
  $d=Get-Content -LiteralPath $workspace -Raw | ConvertFrom-Json
  if ($d.activeWs -cne 'upgrade-ws' -or $d.tasks.Count -ne 1 -or $d.tasks[0].id -cne 'upgrade-task' -or
      $d.events.Count -ne 1 -or $d.events[0].id -cne 'upgrade-event' -or $d.events[0].note -cne 'synthetic event note' -or
      $d.diaryNotes.Count -ne 1 -or $d.diaryNotes[0].id -cne 'upgrade-note' -or $d.diaryNotes[0].body -cne 'Synthetic note body' -or
      !$d.settings.hideDone -or $d.settings.showDesc -or $d.settings.upgradeMarker -cne 'preserve' -or
      (Get-FileHash $legacySentinel).Hash -cne $legacyHash) { throw 'Synthetic workspace/settings or legacy sentinel changed' }
}
$app=Join-Path $installDir 'vector.exe'
$oldHelper=Join-Path $installDir 'VectorUpdater.exe'
$parent=$null
$native=$null
try {
  $installed=Start-Process -FilePath $old -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-',('/DIR="'+$installDir+'"')) -PassThru -Wait -WindowStyle Hidden
  if ($installed.ExitCode -ne 0 -or !(Test-Path -LiteralPath $app) -or !(Test-Path -LiteralPath $oldHelper)) { throw 'Published previous installer failed' }
  $before=(Get-FileHash $app).Hash
  $parent=Start-Process -FilePath $app -PassThru -WindowStyle Hidden
  $deadline=(Get-Date).AddSeconds(30)
  while (!(Test-Path -LiteralPath (Join-Path $profile 'data\workspace.lock'))) {
    if ($parent.HasExited -or (Get-Date) -ge $deadline) { throw 'Previous application did not open fixture workspace' }
    Start-Sleep -Milliseconds 250
  }
  Start-Sleep 2
  if ($parent.HasExited) { throw 'Previous application exited unexpectedly' }
  Assert-Data
  $candidateName="Vector-Setup-x64-$Build.exe"
  $candidate=Join-Path $dir $candidateName
  Copy-Item -LiteralPath (Join-Path $OutputDirectory $candidateName) -Destination $candidate
  $digest=(Get-FileHash $candidate).Hash.ToLowerInvariant()
  if ($digest -cne ((Get-Content (Join-Path $OutputDirectory "$candidateName.sha256") -Raw)-split '\s+')[0]) { throw 'Candidate checksum mismatch' }
  $helper=Join-Path $dir 'VectorUpdater.exe'
  Copy-Item -LiteralPath $oldHelper -Destination $helper
  $ready=Join-Path $dir 'ready'
  $log=Join-Path $updates 'native-update.log'
  $native=Start-Process -FilePath $helper -ArgumentList @($parent.Id,('"'+$candidate+'"'),('"'+$ready+'"'),('"'+$app+'"'),('"'+$log+'"'),$digest) -PassThru -WindowStyle Hidden
  $deadline=(Get-Date).AddSeconds(30)
  while (!(Test-Path -LiteralPath $ready)) {
    if ($native.HasExited -or (Get-Date) -ge $deadline) { throw 'Released native updater never acknowledged candidate' }
    Start-Sleep -Milliseconds 200
  }
  # The fixture has already been saved. Emulate the Dart handoff's exit(0).
  Stop-Process -Id $parent.Id
  if (!$native.WaitForExit(180000) -or $native.ExitCode -ne 0) { throw 'Actual native install/restart failed' }
  $after=(Get-FileHash $app).Hash
  $expected=(Get-FileHash (Join-Path (Resolve-Path $BundlePath).Path 'vector.exe')).Hash
  if ($after -cne $expected -or $after -ceq $before) { throw 'Installed binary is not candidate' }
  Start-Sleep 3
  $restarted=@(Get-Process -Name vector -ErrorAction SilentlyContinue|Where-Object Path -EQ $app)
  if ($restarted.Count -ne 1 -or $restarted[0].Id -eq $parent.Id) { throw 'Restarted actual app not found' }
  Assert-Data
  Write-Host "PASS released build $($m.build) -> candidate $Build, authentic prior installer + helper + actual new installer/restart, synthetic tasks/events/diary/settings, local display preferences and legacy sentinel preserved."
} finally {
  if ($native -and !$native.HasExited) { Stop-Process -Id $native.Id -ErrorAction SilentlyContinue }
  if ($parent -and !$parent.HasExited) { Stop-Process -Id $parent.Id -ErrorAction SilentlyContinue }
  # Only processes started from the exact disposable OSS installation path.
  Get-Process -Name vector -ErrorAction SilentlyContinue | Where-Object Path -EQ $app | Stop-Process -ErrorAction SilentlyContinue
}

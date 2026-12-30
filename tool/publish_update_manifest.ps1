param([Parameter(Mandatory)][ValidateRange(5,999999999)][int]$Build,[Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false
$repo='yozzhik/Vector-OpenSource'
if ($env:GITHUB_REPOSITORY -cne $repo -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or !$env:GH_TOKEN -or $env:GITHUB_SHA -notmatch '^[a-f0-9]{40}$') { throw 'Unauthorized release context' }
function Read-GitHubJson([string]$Endpoint,[switch]$AllowMissing) {
    $result = & gh api $Endpoint 2>&1
    if ($LASTEXITCODE -ne 0) {
        if ($AllowMissing -and (($result | Out-String) -match 'HTTP 404')) { return $null }
        throw "GitHub API failed: $Endpoint"
    }
    return ($result | Out-String | ConvertFrom-Json)
}
$tag="vector-windows-build-$Build"
$release=Read-GitHubJson "repos/$repo/releases/tags/$tag"
$tagRef=Read-GitHubJson "repos/$repo/git/ref/tags/$tag"
if ($release.draft -or !$release.prerelease -or $tagRef.object.type -ne 'commit' -or $tagRef.object.sha -ne $env:GITHUB_SHA -or $release.assets.Count -ne 4) { throw 'Release identity mismatch' }
$dir=Join-Path $env:RUNNER_TEMP "manifest-verify-$Build"
New-Item -ItemType Directory -Path $dir | Out-Null
foreach ($name in @("Vector-OpenSource-Windows-x64-$Build.zip","Vector-Setup-x64-$Build.exe")) {
    foreach ($assetName in @($name,"$name.sha256")) {
        $asset=@($release.assets | Where-Object name -CEQ $assetName)
        if ($asset.Count -ne 1 -or $asset[0].state -ne 'uploaded') { throw 'Release asset missing' }
        $url="https://github.com/$repo/releases/download/$tag/$assetName"
        if ($asset[0].browser_download_url -cne $url) { throw 'Asset URL mismatch' }
        $dest=Join-Path $dir $assetName
        & curl.exe --fail --location --silent --show-error --retry 4 --retry-all-errors --output $dest $url
        if ($LASTEXITCODE -ne 0 -or (Get-Item $dest).Length -ne $asset[0].size -or (Get-FileHash $dest).Hash -cne (Get-FileHash (Join-Path $OutputDirectory $assetName)).Hash) { throw 'Public download verification failed' }
    }
    $hash=(Get-FileHash (Join-Path $dir $name)).Hash.ToLowerInvariant()
    if ($hash -cne ((Get-Content (Join-Path $dir "$name.sha256") -Raw) -split '\s+')[0]) { throw 'Public asset checksum mismatch' }
}
$installer="Vector-Setup-x64-$Build.exe"
$sha=(Get-FileHash (Join-Path $dir $installer)).Hash.ToLowerInvariant()
$manifest=[ordered]@{schema=1;repository=$repo;channel='preview';build=$Build;sha256=$sha;commit=$env:GITHUB_SHA;body=$release.body}
$branch=Read-GitHubJson "repos/$repo/git/ref/heads/updates" -AllowMissing
if (!$branch) {
    & gh api --method POST "repos/$repo/git/refs" -f ref='refs/heads/updates' -f sha=$env:GITHUB_SHA | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Create updates branch failed' }
}
$old=Read-GitHubJson "repos/$repo/contents/preview.json?ref=updates" -AllowMissing
$json=$manifest | ConvertTo-Json -Compress
if ([Text.Encoding]::UTF8.GetByteCount($json) -gt 65536) { throw 'Manifest too large' }
$payload=@{message="Publish verified preview $Build";branch='updates';content=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json))}
if ($old) {
    $previous=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($old.content)) | ConvertFrom-Json
    if ($previous.repository -cne $repo -or $previous.channel -cne 'preview' -or $previous.schema -ne 1 -or [int]$previous.build -ge $Build) { throw 'Nonmonotonic update manifest' }
    $payload.sha=$old.sha
}
$payload | ConvertTo-Json -Compress | & gh api --method PUT "repos/$repo/contents/preview.json" --input - | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Atomic manifest write failed' }
$read=Read-GitHubJson "repos/$repo/contents/preview.json?ref=updates"
$actual=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($read.content)) | ConvertFrom-Json
if ($actual.build -ne $Build -or $actual.sha256 -cne $sha -or $actual.repository -cne $repo) { throw 'Manifest verification failed' }
Write-Host "Verified public release manifest: build $Build"

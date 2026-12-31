param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9]{1,9}$')][string]$BuildNumber,
    [Parameter(Mandatory)][string]$BundlePath,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string]$InnoCompiler,
    [Parameter(Mandatory)][ValidatePattern('^https://github\.com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/tree/[0-9a-f]{40}$')][string]$SourceUrl
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$bundle = (Resolve-Path $BundlePath).Path
foreach ($file in @('vector.exe','VectorUpdater.exe','flutter_windows.dll','data\app.so')) {
    if (!(Test-Path -LiteralPath (Join-Path $bundle $file))) { throw "Missing $file" }
}
if (!(Test-Path -LiteralPath $InnoCompiler)) { throw 'Inno compiler missing' }
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$out = (Resolve-Path $OutputDirectory).Path
$stage = Join-Path $out "Vector-OpenSource-package-$BuildNumber"
if (Test-Path -LiteralPath $stage) { throw 'Package staging directory already exists' }
New-Item -ItemType Directory -Path $stage | Out-Null
Copy-Item -Path (Join-Path $bundle '*') -Destination $stage -Recurse
foreach ($file in @('LICENSE','README.md','README.ru.md','THIRD_PARTY_NOTICES.md','CONTRIBUTING.md','CODE_OF_CONDUCT.md','SECURITY.md')) {
    Copy-Item -LiteralPath (Join-Path $root $file) -Destination $stage -ErrorAction Stop
}
New-Item -ItemType Directory -Path (Join-Path $stage 'docs') | Out-Null
foreach ($file in @('DEPENDENCIES.md','THIRD_PARTY_INVENTORY.md','images')) {
    Copy-Item -LiteralPath (Join-Path $root "docs\$file") -Destination (Join-Path $stage 'docs') -Recurse -ErrorAction Stop
}
Copy-Item -LiteralPath (Join-Path $root 'third_party') -Destination $stage -Recurse
foreach ($file in @('data\flutter_assets\NOTICES.Z','third_party\SOURCES.json','third_party\bom.cdx.json')) {
    if (!(Test-Path -LiteralPath (Join-Path $stage $file) -PathType Leaf)) { throw "Missing $file" }
}
Set-Content -LiteralPath (Join-Path $stage 'SOURCE.txt') -Value $SourceUrl -Encoding ascii
$zip = Join-Path $out "Vector-OpenSource-Windows-x64-$BuildNumber.zip"
$exe = Join-Path $out "Vector-Setup-x64-$BuildNumber.exe"
if ((Test-Path -LiteralPath $zip) -or (Test-Path -LiteralPath $exe)) { throw 'Release output already exists' }
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip
$archive = [IO.Compression.ZipFile]::OpenRead($zip)
try {
    $sources = Get-Content -LiteralPath (Join-Path $stage 'third_party\SOURCES.json') -Raw | ConvertFrom-Json
    $required = @('LICENSE','THIRD_PARTY_NOTICES.md','data/flutter_assets/NOTICES.Z','third_party/bom.cdx.json')
    $required += @($sources.hosted + $sources.sdk_notices | ForEach-Object { "third_party/$($_.notice)" })
    foreach ($entry in $required) {
        if ($archive.GetEntry($entry).Length -le 0) { throw "Missing or empty ZIP notice $entry" }
    }
} finally {
    $archive.Dispose()
}
$iss = Join-Path $root 'windows\installer\vector_oss.iss'
$icon = Join-Path $root 'windows\runner\resources\app_icon.ico'
& $InnoCompiler "/DAppBuild=$BuildNumber" "/DBundleDir=$stage" "/DTargetDir=$out" "/DIconPath=$icon" $iss
if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $exe)) { throw 'Independent installer build failed' }
foreach ($file in @($zip,$exe)) {
    $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
    Set-Content -LiteralPath "$file.sha256" -Value "$hash  $([IO.Path]::GetFileName($file))" -Encoding ascii
}
Write-Host "Verified independent OSS package names: $([IO.Path]::GetFileName($zip)), $([IO.Path]::GetFileName($exe))"

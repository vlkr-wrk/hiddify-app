$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$lock = Get-Content (Join-Path $PSScriptRoot 'smartsplit-core-lock.json') -Raw | ConvertFrom-Json
$dest = Join-Path $repo 'hiddify-core/bin'
function VerifyCore {
  foreach ($f in $lock.files.PSObject.Properties) {
    if ((Get-FileHash -LiteralPath (Join-Path $dest $f.Name)).Hash -ne $f.Value) { throw "Core file mismatch: $($f.Name)" }
  }
  $unexpected = @(Get-ChildItem -LiteralPath $dest -Force | Where-Object { $_.Name -notin $lock.files.PSObject.Properties.Name -or $_.PSIsContainer -or ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) })
  if ($unexpected.Count) { throw 'Unexpected cached core files' }
}
if (Test-Path -LiteralPath $dest) {
  VerifyCore
  Write-Output 'Verified exact pinned core from cache'
  exit 0
}
# The upstream draft is mutable. Recover the five exact previously accepted runtime
# binaries from the immutable, digest-checked prior CI package instead.
$a = $lock.verified_recovery_artifact
if (!$a -or !$env:GH_TOKEN -or $env:GITHUB_REPOSITORY -ne 'vlkr-wrk/hiddify-app') { throw 'Pinned recovery source unavailable' }
$headers = @{ Authorization = ('Bearer ' + $env:GH_TOKEN); Accept = 'application/vnd.github+json'; 'X-GitHub-Api-Version' = '2022-11-28' }
$url = "https://api.github.com/repos/vlkr-wrk/hiddify-app/actions/artifacts/$($a.id)"
$meta = Invoke-RestMethod -Uri $url -Headers $headers
if ($meta.expired -or $meta.workflow_run.id -ne $a.run -or $meta.workflow_run.head_sha -ne $a.commit -or $meta.size_in_bytes -ne $a.bytes -or $meta.digest -ne ('sha256:'+$a.sha256.ToLowerInvariant())) { throw 'Recovery artifact metadata mismatch' }
$work = Join-Path $env:RUNNER_TEMP 'smartsplit-core-recovery'
if (Test-Path -LiteralPath $work) { throw 'Expected fresh recovery directory' }
New-Item -ItemType Directory -Path $work | Out-Null
$outer = Join-Path $work 'artifact.zip'
Invoke-WebRequest -Uri ($url+'/zip') -Headers $headers -OutFile $outer
if ((Get-Item -LiteralPath $outer).Length -ne $a.bytes -or (Get-FileHash -LiteralPath $outer).Hash -ne $a.sha256) { throw 'Recovery outer digest mismatch' }
$payload = Join-Path $work 'payload'
Expand-Archive -LiteralPath $outer -DestinationPath $payload
$zip = Join-Path $payload 'SmartSplitVPN-Windows-x64-UNSIGNED.zip'
$sum = Get-Content -LiteralPath (Join-Path $payload 'SHA256SUMS.txt') -Raw
if ($sum -notmatch '(?im)^([0-9a-f]{64})\s+SmartSplitVPN-Windows-x64-UNSIGNED\.zip\s*$') { throw 'Missing recovery inner SHA' }
if ((Get-FileHash -LiteralPath $zip).Hash -ne $Matches[1]) { throw 'Recovery inner digest mismatch' }
$info = Get-Content -LiteralPath (Join-Path $payload 'BUILD-INFO.txt') -Raw
if ($info -notmatch ('(?m)^Source commit: '+$a.commit+'\s*$') -or $info -notmatch ('(?m)^Core revision: '+$lock.revision+'\s*$')) { throw 'Recovery provenance mismatch' }
New-Item -ItemType Directory -Path $dest -Force | Out-Null
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead($zip)
try {
  foreach ($f in $lock.files.PSObject.Properties) {
    $entries = @($archive.Entries | Where-Object { $_.FullName.Replace('\','/') -ceq ('SmartSplitVPN/'+$f.Name) })
    if ($entries.Count -ne 1 -or $entries[0].Length -gt 200MB) { throw "Invalid recovery entry: $($f.Name)" }
    [IO.Compression.ZipFileExtensions]::ExtractToFile($entries[0], (Join-Path $dest $f.Name))
  }
} finally { $archive.Dispose() }
VerifyCore
Write-Output 'Verified exact pinned core recovered from approved CI package'

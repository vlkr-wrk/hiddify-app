$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$lock = Get-Content (Join-Path $PSScriptRoot 'smartsplit-core-lock.json') -Raw | ConvertFrom-Json
$dest = Join-Path $repo 'hiddify-core/bin'
if (Test-Path $dest) { throw 'Expected a fresh core directory' }
$archive = Join-Path $env:RUNNER_TEMP 'smartsplit-core-pinned.tar.gz'
if (Test-Path $archive) { throw 'Expected a fresh core archive' }
Invoke-WebRequest -Uri $lock.archive_url -OutFile $archive
if ((Get-Item $archive).Length -ne $lock.archive_bytes -or (Get-FileHash $archive).Hash -ne $lock.archive_sha256) {
  throw 'Upstream draft asset differs from the pinned archive. Do not silently use newer code.'
}
New-Item -ItemType Directory -Path $dest -Force | Out-Null
& tar.exe -xzf $archive -C $dest
if ($LASTEXITCODE -ne 0) { throw 'Core extraction failed' }
foreach ($f in $lock.files.PSObject.Properties) {
  if ((Get-FileHash (Join-Path $dest $f.Name)).Hash -ne $f.Value) { throw "Core file mismatch: $($f.Name)" }
}

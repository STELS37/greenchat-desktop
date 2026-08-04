param(
  [Parameter(Mandatory = $true)][string]$BuildOutput,
  [Parameter(Mandatory = $true)][string]$RequestDirectory,
  [ValidateSet('x64')][string]$Architecture = 'x64'
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$sourceSha = (git -C $repo rev-parse HEAD).Trim()
$manifest = Get-ChildItem -LiteralPath $BuildOutput -Recurse -Filter "windows-$Architecture-release.json" | Select-Object -First 1
if (-not $manifest) { throw "unsigned Windows manifest was not produced under $BuildOutput" }
$data = Get-Content -LiteralPath $manifest.FullName -Raw | ConvertFrom-Json
if ($data.signed -ne $false) { throw 'SignPath input must come from the explicit unsigned build lane' }
if ([string]$data.source_sha -ne $sourceSha) { throw "manifest source SHA $($data.source_sha) does not match checkout $sourceSha" }
if ([string]$data.architecture -ne 'x86_64') { throw "only the audited x86_64 SignPath lane is enabled, got $($data.architecture)" }

$releaseDirectory = Split-Path -Parent $manifest.FullName
$setupName = "GreenChat-$($data.version)-windows-x64-setup.exe"
$msiName = "GreenChat-$($data.version)-windows-x64.msi"
$setup = Join-Path $releaseDirectory $setupName
$msi = Join-Path $releaseDirectory $msiName
$app = Join-Path $repo 'clients/desktop/src-tauri/target/x86_64-pc-windows-msvc/release/green-chat-desktop.exe'
foreach ($path in @($app, $setup, $msi)) {
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "required SignPath input is absent: $path" }
  $signature = Get-AuthenticodeSignature -LiteralPath $path
  if ([string]$signature.Status -ne 'NotSigned') { throw "input must be unsigned before SignPath: $path status=$($signature.Status)" }
}

if (Test-Path -LiteralPath $RequestDirectory) { Remove-Item -LiteralPath $RequestDirectory -Recurse -Force }
New-Item -ItemType Directory -Path $RequestDirectory -Force | Out-Null
Copy-Item -LiteralPath $app -Destination (Join-Path $RequestDirectory 'GreenChat.exe')
Copy-Item -LiteralPath $setup -Destination (Join-Path $RequestDirectory $setupName)
Copy-Item -LiteralPath $msi -Destination (Join-Path $RequestDirectory $msiName)

$files = Get-ChildItem -LiteralPath $RequestDirectory -File | Sort-Object Name | ForEach-Object {
  [ordered]@{
    name = $_.Name
    bytes = $_.Length
    sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
  }
}
if (@($files).Count -ne 3) { throw 'SignPath request directory must contain exactly three files' }

$metadata = [ordered]@{
  schema_version = 1
  source_sha = $sourceSha
  version = [string]$data.version
  architecture = 'x86_64'
  generated_at = [DateTime]::UtcNow.ToString('o')
  files = @($files)
}
$metadataPath = "$RequestDirectory.metadata.json"
$metadata | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $metadataPath -Encoding utf8
Write-Output "SIGNPATH-PREPARE: OK request=$RequestDirectory metadata=$metadataPath"

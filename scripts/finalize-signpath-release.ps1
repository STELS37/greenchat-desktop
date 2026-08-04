param(
  [Parameter(Mandatory = $true)][string]$SignedDirectory,
  [Parameter(Mandatory = $true)][string]$OutputDirectory,
  [string]$SigningRequestId = '',
  [string]$SigningRequestUrl = ''
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$catalog = Get-Content -LiteralPath (Join-Path $repo 'config/client-release.json') -Raw | ConvertFrom-Json
$version = [string]$catalog.current_version
if (-not $version) { throw 'canonical client version is missing' }
$sourceSha = (git -C $repo rev-parse HEAD).Trim()

function Find-One([string]$Name) {
  $matches = @(Get-ChildItem -LiteralPath $SignedDirectory -Recurse -File | Where-Object Name -eq $Name)
  if ($matches.Count -ne 1) { throw "expected exactly one signed $Name, found $($matches.Count)" }
  return $matches[0].FullName
}

function Verify-Signature([string]$Path) {
  $signature = Get-AuthenticodeSignature -LiteralPath $Path
  if ([string]$signature.Status -ne 'Valid') { throw "invalid Authenticode signature: $Path status=$($signature.Status)" }
  if (-not $signature.SignerCertificate) { throw "missing signer certificate: $Path" }
  if (-not $signature.TimeStamperCertificate) { throw "missing trusted timestamp: $Path" }
  $subject = [string]$signature.SignerCertificate.Subject
  if ($subject -notmatch 'SignPath Foundation') { throw "unexpected signer for $Path: $subject" }
  return [ordered]@{
    status = [string]$signature.Status
    subject = $subject
    thumbprint = [string]$signature.SignerCertificate.Thumbprint
    timestamp_subject = [string]$signature.TimeStamperCertificate.Subject
    timestamp_thumbprint = [string]$signature.TimeStamperCertificate.Thumbprint
  }
}

$appInput = Find-One 'GreenChat.exe'
$setupName = "GreenChat-$version-windows-x64-setup.exe"
$msiName = "GreenChat-$version-windows-x64.msi"
$setupInput = Find-One $setupName
$msiInput = Find-One $msiName
$signatures = [ordered]@{
  application = Verify-Signature $appInput
  setup = Verify-Signature $setupInput
  msi = Verify-Signature $msiInput
}

if (Test-Path -LiteralPath $OutputDirectory) { Remove-Item -LiteralPath $OutputDirectory -Recurse -Force }
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$appName = "GreenChat-$version-windows-x64.exe"
$appOutput = Join-Path $OutputDirectory $appName
$setupOutput = Join-Path $OutputDirectory $setupName
$msiOutput = Join-Path $OutputDirectory $msiName
Copy-Item -LiteralPath $appInput -Destination $appOutput
Copy-Item -LiteralPath $setupInput -Destination $setupOutput
Copy-Item -LiteralPath $msiInput -Destination $msiOutput

$tdlibRoot = Join-Path $repo 'clients/desktop/src-tauri/resources/tdlib'
$tdjson = Join-Path $tdlibRoot 'tdjson.dll'
foreach ($path in @(
  $tdjson,
  (Join-Path $tdlibRoot 'TDLIB_LICENSE_1_0.txt'),
  (Join-Path $tdlibRoot 'OPENSSL_LICENSE.txt')
)) {
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "portable dependency is absent: $path" }
}
$portableName = "GreenChat-$version-windows-x64-portable.zip"
$portableOutput = Join-Path $OutputDirectory $portableName
$portableTemp = Join-Path $env:RUNNER_TEMP "GreenChat-portable-$sourceSha"
if (Test-Path -LiteralPath $portableTemp) { Remove-Item -LiteralPath $portableTemp -Recurse -Force }
$portableRoot = Join-Path $portableTemp 'GreenChat'
New-Item -ItemType Directory -Path (Join-Path $portableRoot 'tdlib') -Force | Out-Null
Copy-Item -LiteralPath $appInput -Destination (Join-Path $portableRoot 'GreenChat.exe')
Copy-Item -LiteralPath $tdjson -Destination (Join-Path $portableRoot 'tdlib/tdjson.dll')
Copy-Item -LiteralPath (Join-Path $tdlibRoot 'TDLIB_LICENSE_1_0.txt') -Destination (Join-Path $portableRoot 'tdlib/TDLIB_LICENSE_1_0.txt')
Copy-Item -LiteralPath (Join-Path $tdlibRoot 'OPENSSL_LICENSE.txt') -Destination (Join-Path $portableRoot 'tdlib/OPENSSL_LICENSE.txt')
@"
GreenChat Desktop portable for Windows x64.
Run GreenChat.exe. The executable is Authenticode-signed by SignPath Foundation.
Session credentials are stored through Windows DPAPI / Credential Manager.
"@ | Set-Content -LiteralPath (Join-Path $portableRoot 'README.txt') -Encoding ascii
Compress-Archive -LiteralPath $portableRoot -DestinationPath $portableOutput -CompressionLevel Optimal
Remove-Item -LiteralPath $portableTemp -Recurse -Force

$files = @($appOutput, $setupOutput, $msiOutput, $portableOutput) | ForEach-Object {
  $item = Get-Item -LiteralPath $_
  [ordered]@{
    name = $item.Name
    bytes = $item.Length
    sha256 = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
  }
} | Sort-Object name

$manifest = [ordered]@{
  schema_version = 2
  release_id = "green-chat-$version-windows-x64-signpath"
  version = $version
  source_sha = $sourceSha
  built_at = [DateTime]::UtcNow.ToString('o')
  platform = 'windows'
  architecture = 'x86_64'
  server_origin = if ($env:GC_SERVER) { $env:GC_SERVER } else { 'https://greenchat.globalsystem.cc' }
  signed = $true
  signer = 'SignPath Foundation'
  signpath = [ordered]@{
    request_id = $SigningRequestId
    request_url = $SigningRequestUrl
    workflow_repository = $env:GITHUB_REPOSITORY
    workflow_run_id = $env:GITHUB_RUN_ID
    workflow_run_attempt = $env:GITHUB_RUN_ATTEMPT
  }
  authenticode = $signatures
  signing_scope = [ordered]@{
    standalone_application = 'signed'
    nsis_outer_installer = 'signed'
    msi_outer_installer = 'signed'
    msi_nested_application = 'deep-signed by SignPath artifact configuration'
    nsis_nested_application = 'not deep-signed; use MSI or signed portable build when end-to-end payload signing is required'
  }
  recommended_installer = $msiName
  update_target = $null
  files = @($files)
}
$manifestPath = Join-Path $OutputDirectory 'windows-x64-signpath-release.json'
$manifest | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $manifestPath -Encoding utf8
$checksums = $files | ForEach-Object { "$($_.sha256)  $($_.name)" }
$checksums | Set-Content -LiteralPath (Join-Path $OutputDirectory 'SHA256SUMS-windows-x64.txt') -Encoding ascii
Write-Output "SIGNPATH-FINALIZE: OK output=$OutputDirectory"

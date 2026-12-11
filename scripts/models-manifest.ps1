<#
.SYNOPSIS
  Writes MANIFEST.sha256 in each model folder before it is uploaded to S3 (PLAN_DEPLOY_AWS.md section 8.4).

.DESCRIPTION
  One line per file, "<sha256>  <relative/path>", in the format of "sha256sum --check", which
  scripts/sync-models.sh runs on the server after download. Lowercase hashes, forward slashes, UTF-8 without BOM,
  LF line endings. An existing manifest is replaced.

.EXAMPLE
  cd ivpds-backend\ai\models
  ..\..\..\IVPDS-Infrastructure\scripts\models-manifest.ps1 phobert-base-r6, distilroberta-en-all-r3, stt
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true, Position = 0)]
  [string[]]$Folders
)

$ErrorActionPreference = "Stop"
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

foreach ($folder in $Folders) {
  if (-not (Test-Path -LiteralPath $folder -PathType Container)) { throw "Not a folder: $folder" }
  $root = (Resolve-Path -LiteralPath $folder).Path.TrimEnd('\') + '\'
  $files = Get-ChildItem -LiteralPath $root -Recurse -File |
    Where-Object { $_.Name -ne "MANIFEST.sha256" } |
    Sort-Object { $_.FullName.Substring($root.Length) } -CaseSensitive

  if (-not $files) { throw "No files in $folder" }

  $lines = foreach ($file in $files) {
    $relative = $file.FullName.Substring($root.Length) -replace '\\', '/'
    if ($relative -match '[\r\n]') { throw "Unsupported file name: $relative" }
    $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    "$hash  $relative"
  }

  $manifest = Join-Path $root "MANIFEST.sha256"
  [System.IO.File]::WriteAllText($manifest, (($lines -join "`n") + "`n"), $utf8NoBom)
  Write-Host ("{0}: {1} files -> {2}" -f $folder, @($lines).Count, $manifest)
}

<#
.SYNOPSIS
  Puts the IVPDS runtime secrets into AWS Parameter Store (PLAN_DEPLOY_AWS.md step 1.3). Run on your own machine.

.DESCRIPTION
  Asks for each value; secrets are typed hidden. JWT_SECRET, AI_API_KEY and DB_PASSWORD can be generated (press
  Enter): 40 random letters and digits from a cryptographic generator, valid for RDS too. Values go straight to
  Parameter Store (SecureString, AWS managed key) and are never written to disk or to the Terraform state.
  DB_HOST is not asked: terraform/app writes it.

.EXAMPLE
  $env:AWS_PROFILE = "ivpds"
  .\scripts\set-secrets.ps1                       # all values
  .\scripts\set-secrets.ps1 -Only MAIL_PASSWORD   # change one value
#>
[CmdletBinding()]
param(
  [string]$Region = "ap-southeast-1",
  [string]$Prefix = "/ivpds/prod",
  [string[]]$Only
)

$ErrorActionPreference = "Stop"

# Name, type, question, hidden input, can be generated, optional (deploy keys: only for private repositories).
$entries = @(
  @{ Name = "JWT_SECRET";          Type = "SecureString"; Ask = "JWT signing key (>= 32 chars)";            Hidden = $true;  Gen = $true;  File = $false; Optional = $false },
  @{ Name = "AI_API_KEY";          Type = "SecureString"; Ask = "Backend <-> AI shared key (>= 16 chars)";  Hidden = $true;  Gen = $true;  File = $false; Optional = $false },
  @{ Name = "DB_PASSWORD";         Type = "SecureString"; Ask = "RDS master password (8-128, no / @ `" or space)"; Hidden = $true; Gen = $true; File = $false; Optional = $false },
  @{ Name = "ADMIN_EMAIL";         Type = "String";       Ask = "First ADMIN account email";                Hidden = $false; Gen = $false; File = $false; Optional = $false },
  @{ Name = "ADMIN_PASSWORD";      Type = "SecureString"; Ask = "First ADMIN account password (you keep it)"; Hidden = $true; Gen = $false; File = $false; Optional = $false },
  @{ Name = "STORAGE_ACCESS_KEY";  Type = "SecureString"; Ask = "Access key id of IAM user ivpds-backend-s3"; Hidden = $true; Gen = $false; File = $false; Optional = $false },
  @{ Name = "STORAGE_SECRET_KEY";  Type = "SecureString"; Ask = "Secret access key of ivpds-backend-s3";     Hidden = $true;  Gen = $false; File = $false; Optional = $false },
  @{ Name = "MAIL_USER";           Type = "String";       Ask = "Gmail address that sends mail";            Hidden = $false; Gen = $false; File = $false; Optional = $false },
  @{ Name = "MAIL_PASSWORD";       Type = "SecureString"; Ask = "Gmail app password";                       Hidden = $true;  Gen = $false; File = $false; Optional = $false },
  @{ Name = "GITHUB_DEPLOY_KEY_INFRA";   Type = "SecureString"; Ask = "Path of the PRIVATE deploy key file for IVPDS-Infrastructure (Enter = public repo, skip)"; Hidden = $false; Gen = $false; File = $true; Optional = $true },
  @{ Name = "GITHUB_DEPLOY_KEY_BACKEND"; Type = "SecureString"; Ask = "Path of the PRIVATE deploy key file for ivpds-backend (Enter = public repo, skip)";        Hidden = $false; Gen = $false; File = $true; Optional = $true }
)

function New-RandomSecret([int]$Length = 40) {
  $alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789".ToCharArray()
  $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
  $bytes = New-Object byte[] 1
  $chars = New-Object System.Collections.Generic.List[char]
  while ($chars.Count -lt $Length) {
    $rng.GetBytes($bytes)
    # 248 = 4 * 62: drop the top values so every character is equally likely.
    if ($bytes[0] -lt 248) { $chars.Add($alphabet[$bytes[0] % 62]) }
  }
  $rng.Dispose()
  return -join $chars
}

function Read-Value($entry) {
  if ($entry.Hidden) {
    $secure = Read-Host -AsSecureString "$($entry.Ask)$(if ($entry.Gen) { ' [Enter = generate]' })"
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr) }
  }
  return Read-Host $entry.Ask
}

function Test-Value($entry, [string]$value) {
  if ($value -match '["''\r\n]') { return "must not contain quotes or line breaks" }
  switch ($entry.Name) {
    "JWT_SECRET"     { if ($value.Length -lt 32) { return "at least 32 characters" } }
    "AI_API_KEY"     { if ($value.Length -lt 16) { return "at least 16 characters" } }
    "DB_PASSWORD"    { if ($value.Length -lt 8 -or $value -match '[/@ ]') { return "8+ characters, without / @ or space" } }
    "ADMIN_PASSWORD" { if ($value.Length -lt 8) { return "at least 8 characters" } }
  }
  return $null
}

if (-not (Get-Command aws -ErrorAction SilentlyContinue)) { throw "AWS CLI not found: winget install Amazon.AWSCLI" }
$who = aws sts get-caller-identity --query Arn --output text
if ($LASTEXITCODE -ne 0) { throw "AWS CLI is not signed in (set AWS_PROFILE, run aws sso login)." }
Write-Host "AWS identity: $who  |  region: $Region  |  path: $Prefix"

foreach ($entry in $entries) {
  if ($Only -and ($Only -notcontains $entry.Name)) { continue }
  $name = "$Prefix/$($entry.Name)"

  if ($entry.File) {
    $path = Read-Host $entry.Ask
    if ([string]::IsNullOrWhiteSpace($path)) { Write-Host "  skipped $name"; continue }
    if (-not (Test-Path -LiteralPath $path)) { throw "File not found: $path" }
    $full = (Resolve-Path -LiteralPath $path).Path -replace '\\', '/'
    aws ssm put-parameter --region $Region --name $name --type $entry.Type --overwrite --value "file://$full" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Failed to store $name" }
    Write-Host "  stored $name (from file). Delete the local private key file now."
    continue
  }

  while ($true) {
    $value = Read-Value $entry
    if ([string]::IsNullOrEmpty($value) -and $entry.Gen) {
      $value = New-RandomSecret
      Write-Host "  generated a random value"
    }
    if ([string]::IsNullOrEmpty($value)) { Write-Host "  a value is required"; continue }
    $problem = Test-Value $entry $value
    if ($problem) { Write-Host "  invalid: $problem"; continue }
    break
  }

  # --value=... keeps values that start with "-" from being read as options.
  aws ssm put-parameter --region $Region --name $name --type $entry.Type --overwrite "--value=$value" | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "Failed to store $name" }
  Remove-Variable value
  Write-Host "  stored $name"
  if ($entry.Name -eq "DB_PASSWORD") {
    Write-Host "  (if the database already exists: raise db_password_version in terraform/app and apply, then render-env.sh + deploy.sh)"
  }
}

Write-Host "Done. On the server: render-env.sh, then deploy.sh (or bootstrap-server.sh the first time)."

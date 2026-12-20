# Load ~/.fly/config.yml access_token into FLY_API_TOKEN for this process, then run args.
# Why: on Windows flyctl often ignores config.yml → "no access token" / logs skip.
# Usage: powershell -File bin/fly-tools/with_fly_token.ps1 -- logs -a coffeeos --no-tail
#        powershell -File bin/fly-tools/with_fly_token.ps1   # only exports into current? no — child only
# Secrets: never print the token.

$ErrorActionPreference = "Stop"

if (-not $env:FLY_API_TOKEN -or $env:FLY_API_TOKEN.Trim().Length -eq 0) {
  $cfg = Join-Path $env:USERPROFILE ".fly\config.yml"
  if (-not (Test-Path $cfg)) {
    Write-Error "No FLY_API_TOKEN and missing $cfg — run: fly auth login"
  }
  $raw = Get-Content $cfg -Raw
  if ($raw -notmatch 'access_token:\s*(\S+)') {
    Write-Error "access_token not found in $cfg — run: fly auth login"
  }
  $env:FLY_API_TOKEN = $Matches[1].Trim()
}

$fly = Get-Command fly -ErrorAction SilentlyContinue
if (-not $fly) {
  $flyExe = Join-Path $env:USERPROFILE ".fly\bin\fly.exe"
  if (-not (Test-Path $flyExe)) { Write-Error "fly.exe not found" }
  $flyCmd = $flyExe
} else {
  $flyCmd = $fly.Source
}

if ($args.Count -eq 0) {
  & $flyCmd auth whoami
  exit $LASTEXITCODE
}

# Allow leading "--" from callers
$cmdArgs = @($args)
if ($cmdArgs[0] -eq "--") { $cmdArgs = $cmdArgs[1..($cmdArgs.Length - 1)] }

& $flyCmd @cmdArgs
exit $LASTEXITCODE

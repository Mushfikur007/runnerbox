# runnerbox helper for Windows PowerShell. It only wraps "docker compose";
# every command can also be typed by hand (see README.md).
#   .\runnerbox.ps1 up | down | status | logs | scale N | run [--project DIR] [act args] | doctor | update | remove
param(
  [Parameter(Position = 0)][string]$Command = "help",
  [Parameter(Position = 1, ValueFromRemainingArguments = $true)][string[]]$Rest = @()
)
$ErrorActionPreference = "Stop"
Set-Location -Path $PSScriptRoot

function Need-Env {
  if (-not (Test-Path ".env")) {
    Write-Host "No .env file yet. Create it with:  Copy-Item .env.example .env   then edit GITHUB_URL and GITHUB_TOKEN."
    exit 1
  }
}
function Env-Value([string]$Name) {
  $line = Get-Content ".env" | Where-Object { $_ -match "^$Name=" } | Select-Object -Last 1
  if ($line) { return $line.Substring($Name.Length + 1) } else { return "" }
}
function Usage {
@"
Usage: .\runnerbox.ps1 <command>

  up             start the runners                 (docker compose up -d)
  down           stop and unregister the runners   (docker compose down)
  status         runner containers + GitHub state  (docker compose ps; docker compose run --rm cli status)
  logs           follow the runner logs            (docker compose logs -f runner)
  scale N        run N runners (saved in .env)     (docker compose up -d --scale runner=N)
  run [args]     run workflows offline with act    (docker compose run --rm local [args])
                 --project DIR   project folder (default: PROJECT_DIR in .env)
  doctor         check Docker, .env, token, disk   (docker compose run --rm cli check --online)
  update         pull the newest images, restart
  remove         stop runners, delete them on GitHub, delete job files
"@ | Write-Host
}

switch ($Command) {
  "up"     { Need-Env; docker compose up -d @Rest }
  "down"   { docker compose down @Rest }
  "logs"   { docker compose logs -f --tail 100 runner }
  "status" { Need-Env; docker compose ps runner; Write-Host ""; docker compose run --rm --quiet-pull cli status }
  "scale"  {
    Need-Env
    $n = if ($Rest.Count -gt 0) { $Rest[0] } else { "" }
    if ($n -notmatch '^\d+$') { Write-Host "Usage: .\runnerbox.ps1 scale N"; exit 1 }
    $content = Get-Content ".env"
    if ($content -match '^RUNNERS=') { $content = $content -replace '^RUNNERS=.*', "RUNNERS=$n" } else { $content += "RUNNERS=$n" }
    Set-Content -Path ".env" -Value $content
    docker compose up -d --scale "runner=$n"
  }
  "run" {
    $args2 = @($Rest)
    if ($args2.Count -ge 2 -and $args2[0] -eq "--project") {
      $env:PROJECT_DIR = (Resolve-Path $args2[1]).Path
      $args2 = if ($args2.Count -gt 2) { $args2[2..($args2.Count - 1)] } else { @() }
    }
    docker compose run --rm local @args2
  }
  "doctor" {
    $ok = $true
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { Write-Host "FAIL  Docker is not installed: https://docs.docker.com/get-docker/"; exit 1 }
    docker info *> $null
    if ($LASTEXITCODE -ne 0) { Write-Host "FAIL  Docker is not running. Start Docker Desktop."; exit 1 }
    Write-Host ("ok    Docker is running (" + (docker info --format '{{.OperatingSystem}}, {{.Architecture}}, {{.NCPU}} CPUs') + ")")
    Write-Host ("ok    " + (docker compose version))
    $drive = (Get-Location).Drive
    if ($drive) {
      $freeGb = [math]::Floor($drive.Free / 1GB)
      if ($freeGb -lt 10) { Write-Host "WARN  only $freeGb GB free disk"; $ok = $false } else { Write-Host "ok    $freeGb GB free disk" }
    }
    Need-Env
    Write-Host ("ok    .env found (GITHUB_URL=" + (Env-Value "GITHUB_URL") + ", RUNNERS=" + (Env-Value "RUNNERS") + ")")
    docker compose run --rm --quiet-pull cli check --online
    if ($LASTEXITCODE -ne 0) { $ok = $false }
    if ($ok) { Write-Host "All good." } else { Write-Host "Some checks need attention (see above)."; exit 1 }
  }
  "update" { docker compose pull runner local cli; docker compose up -d }
  "remove" {
    Need-Env
    docker compose down
    docker compose run --rm --quiet-pull cli remove
    $root = Env-Value "RUNNER_WORK_ROOT"; if (-not $root) { $root = "/tmp/runnerbox" }
    docker compose run --rm --quiet-pull --entrypoint sh cli -c "rm -rf '$root'/runnerbox-* '$root'/.runner-*"
    Write-Host "Runners stopped and removed. Your .env and images are kept."
  }
  default { Usage }
}

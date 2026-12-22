#!/usr/bin/env bash
# runnerbox container entrypoint.
#
#   run      (default) register an ephemeral GitHub Actions runner, take one job, clean up
#   check    validate the settings; add --online to also test the token against GitHub
#   status   list the runners GitHub knows for GITHUB_URL
#   remove   delete offline runners whose name starts with RUNNER_NAME_PREFIX
#   local    run a project's workflows offline with nektos/act
#   version  print versions
#   anything else is executed as a command (e.g. "bash")
set -Eeuo pipefail

MODE="${1:-run}"
RUNNER_SRC=/home/runner
API_BODY="$(mktemp)"
API_STATUS=000
RB_TOKEN=""

runner_version() {
  (cd "$RUNNER_SRC" && env -u ACTIONS_RUNNER_PRINT_LOG_TO_STDOUT ./bin/Runner.Listener --version 2>/dev/null | tail -n1 | tr -d '[:space:]')
}
arch_label() { case "$(uname -m)" in x86_64) echo X64 ;; aarch64|arm64) echo ARM64 ;; *) uname -m ;; esac; }

log() { printf '[runnerbox] %s\n' "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

# A settings problem. When running as a service, wait first so the restart policy does not spin.
config_error() {
  log "ERROR: $*"
  if [ "$MODE" = run ]; then
    local delay="${RUNNERBOX_RETRY_DELAY:-60}"
    log "Fix .env and run 'docker compose up -d'. Retrying in ${delay}s."
    sleep "$delay"
  fi
  exit 2
}

# ---------------------------------------------------------------------------
# Settings

parse_url() {
  local url="${GITHUB_URL:-}"
  [ -n "$url" ] || config_error "GITHUB_URL is empty. Set it in .env, for example GITHUB_URL=https://github.com/you/your-repo"
  url="${url%/}"
  url="${url%.git}"
  if [[ ! "$url" =~ ^https?://([^/]+)/([^/]+)(/([^/]+))?$ ]]; then
    config_error "GITHUB_URL must look like https://github.com/OWNER/REPO (one repository) or https://github.com/ORG (a whole organisation). Got: $url"
  fi
  GH_HOST="${BASH_REMATCH[1]}"
  local first="${BASH_REMATCH[2]}" second="${BASH_REMATCH[4]}"
  if [ "$GH_HOST" = github.com ]; then API="https://api.github.com"; else API="https://${GH_HOST}/api/v3"; fi
  if [ "$first" = enterprises ] && [ -n "$second" ]; then
    SCOPE="enterprises/$second"; KIND=enterprise
  elif [ -n "$second" ]; then
    SCOPE="repos/$first/$second"; KIND=repository
  else
    SCOPE="orgs/$first"; KIND=organisation
  fi
  RUNNER_URL="$url"
}

require_token() {
  local t="${GITHUB_TOKEN:-}"
  [ -n "$t" ] || config_error "GITHUB_TOKEN is empty. Create a token (see README, step 2) and put it in .env"
  case "$t" in
    *xxxx*|*XXXX*|*your*token*|*paste*) config_error "GITHUB_TOKEN still has the example value. Paste your real token into .env" ;;
  esac
  RB_TOKEN="$t"
  unset GITHUB_TOKEN   # never hand the token to jobs through the environment
}

labels() {
  # The runner always adds: self-hosted, Linux, X64/ARM64. Drop those to avoid duplicates.
  local raw="${RUNNER_LABELS:-runnerbox}" out="" l
  IFS=',' read -ra parts <<<"$raw"
  for l in "${parts[@]}"; do
    l="$(echo "$l" | tr -d '[:space:]')"
    case "${l,,}" in ""|self-hosted|linux|x64|arm64) continue ;; esac
    out="${out:+$out,}$l"
  done
  printf '%s' "${out:-runnerbox}"
}

# ---------------------------------------------------------------------------
# GitHub API

api() { # api METHOD PATH  -> sets API_STATUS, body in $API_BODY
  # -L: GitHub answers 301/307 for a renamed or transferred repository.
  API_STATUS="$(curl -sS -L --max-redirs 3 -o "$API_BODY" -w '%{http_code}' -X "$1" \
    --config <(printf 'header = "Authorization: Bearer %s"\n' "$RB_TOKEN") \
    -H 'Accept: application/vnd.github+json' -H 'X-GitHub-Api-Version: 2022-11-28' \
    --connect-timeout 10 --max-time 60 "${API}/$2")" || API_STATUS=000
}

explain_api_error() {
  local what="$1" msg
  msg="$(jq -r '.message? // empty' "$API_BODY" 2>/dev/null || true)"
  case "$API_STATUS" in
    000) log "Could not reach $API ($what). Check the internet connection, proxy or firewall." ;;
    401) log "GitHub rejected the token (401: ${msg:-bad credentials}). It is wrong, expired or revoked. Create a new one (README, step 2)." ;;
    403) log "The token works but is not allowed to manage runners for this $KIND (403: ${msg})."
         log "Fine-grained token: repository -> 'Administration: Read and write'; organisation -> 'Self-hosted runners: Read and write'."
         log "Classic token: scope 'repo' for a repository, 'admin:org' for an organisation." ;;
    404) log "Not found (404) for $RUNNER_URL. Check GITHUB_URL and that the token can see this $KIND."
         log "A personal account cannot have account-wide runners: use a repository URL. A fine-grained token must include this repository." ;;
    *)   log "GitHub API error $API_STATUS during $what: ${msg:-$(head -c 300 "$API_BODY")}" ;;
  esac
}

follow_rename() { # a renamed repository keeps working, but config.sh needs its current URL
  [ "$KIND" = repository ] || return 0
  api GET "$SCOPE"
  [ "$API_STATUS" = 200 ] || return 0
  local now
  now="$(jq -r '.full_name // empty' "$API_BODY")"
  if [ -n "$now" ] && [ "repos/${now,,}" != "${SCOPE,,}" ]; then
    log "GitHub says this repository is now $now (renamed or moved). Using it; update GITHUB_URL in .env."
    SCOPE="repos/$now"
    RUNNER_URL="https://${GH_HOST}/$now"
  fi
}

runner_token() { # runner_token registration-token|remove-token
  api POST "$SCOPE/actions/runners/$1"
  if [ "$API_STATUS" != 201 ]; then
    explain_api_error "$1"
    return 1
  fi
  jq -r .token "$API_BODY"
}

# ---------------------------------------------------------------------------
# Runner mode

container_id() {
  local id
  id="$(grep -o '/containers/[0-9a-f]\{64\}' /proc/self/mountinfo 2>/dev/null | head -n1 | sed 's#.*/##' | cut -c1-12 || true)"
  [ -n "$id" ] || id="$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')"
  printf '%s' "$id"
}

grant_docker_socket() {
  local sock=/var/run/docker.sock gid group
  if [ ! -S "$sock" ]; then
    log "No Docker socket mounted: jobs cannot use docker, services: or container:."
    return 0
  fi
  gid="$(stat -c %g "$sock")"
  if id -G runner | tr ' ' '\n' | grep -qx "$gid"; then return 0; fi
  group="$(getent group "$gid" | cut -d: -f1 || true)"
  if [ -z "$group" ]; then
    groupadd -g "$gid" docker-host
    group=docker-host
  fi
  usermod -aG "$group" runner
}

# Commands run as the unprivileged runner user, without runnerbox's own settings in the environment.
as_runner_cmd() {
  RUN_AS=(env -u GITHUB_TOKEN -u GITHUB_URL -u RUNNER_LABELS -u RUNNER_NAME_PREFIX -u RUNNER_GROUP
          -u RUNNER_WORK_ROOT -u RUNNER_EPHEMERAL -u RUNNER_AUTO_UPDATE -u RUNNERBOX_RETRY_DELAY
          -u ACTIONS_RUNNER_PRINT_LOG_TO_STDOUT
          HOME=/home/runner USER=runner LOGNAME=runner)
  if [ "$(id -u)" = 0 ]; then
    RUN_AS+=(setpriv --reuid=runner --regid=runner --init-groups --)
  fi
}

prune_stale_dirs() { # remove folders of runner containers that no longer exist
  local root="$1" ids d n
  ids="$(docker ps -aq 2>/dev/null)" || return 0
  for d in "$root"/*/; do
    [ -d "$d" ] || continue
    n="$(basename "$d")"
    [[ "${n##*-}" =~ ^[0-9a-f]{12}$ ]] || continue
    grep -qx "${n##*-}" <<<"$ids" || rm -rf "$d"
  done
}

# Container jobs and Docker actions ask the host's Docker to mount the runner's work and
# externals folders, so both must live at the same path inside this container and on the
# Docker host. RUNNER_WORK_ROOT is bind-mounted at an identical path for that reason.
prepare_dirs() {
  local root="${RUNNER_WORK_ROOT:-}" version pristine lock
  if [ -z "$root" ] || [ ! -d "$root" ] || [ ! -w "$root" ]; then
    [ -z "$root" ] || log "RUNNER_WORK_ROOT=$root is not mounted or not writable; container jobs will not work."
    RUNNER_HOME="$RUNNER_SRC"
    WORK_DIR="$RUNNER_SRC/_work"
    rm -rf "$WORK_DIR"
    return 0
  fi
  version="$(runner_version)"
  pristine="$root/.runnerbox-${version:-unknown}-$(uname -m)"
  rm -rf "$root"/.runner-*   # runnerbox 0.1.0 copies, which could hold job caches
  if [ ! -f "$pristine/.complete" ]; then
    lock="$pristine.lock"
    for _ in $(seq 1 120); do mkdir "$lock" 2>/dev/null && break; sleep 1; done
    if [ ! -f "$pristine/.complete" ]; then
      rm -rf "$pristine" "$pristine.tmp"
      mkdir "$pristine.tmp"
      # Only the files the image shipped: /home/runner is also the jobs' HOME (caches, setup-pnpm).
      local file
      while IFS= read -r file; do
        cp -a "$RUNNER_SRC/$file" "$pristine.tmp/"
      done </usr/local/share/runnerbox/runner-files
      touch "$pristine.tmp/.complete"
      mv "$pristine.tmp" "$pristine"
    fi
    rmdir "$lock" 2>/dev/null || true
  fi
  prune_stale_dirs "$root"
  RUNNER_HOME="$root/$NAME/runner"
  WORK_DIR="$root/$NAME/work"
  if [ ! -f "$RUNNER_HOME/.runnerbox-$version" ]; then
    rm -rf "$RUNNER_HOME"
    install -d -o runner -g runner "$root/$NAME" "$RUNNER_HOME"
    local entry
    for entry in "$pristine"/* "$pristine"/.[!.]*; do
      [ -e "$entry" ] || continue
      case "$(basename "$entry")" in .complete) continue ;; esac
      if [ -d "$entry" ]; then
        # big read-only folders: hard links (fast, no extra disk); fall back to a copy. Docker
        # Desktop's macOS file sharing cannot hard-link relative symlinks (node's bin/npm), so
        # drop the half-linked folder first: copying over it fails with "are the same file".
        cp -al "$entry" "$RUNNER_HOME/" 2>/dev/null \
          || { rm -rf "${RUNNER_HOME:?}/$(basename "$entry")"; cp -a "$entry" "$RUNNER_HOME/"; }
      else
        cp -a "$entry" "$RUNNER_HOME/"
      fi
    done
    touch "$RUNNER_HOME/.runnerbox-$version"
    chown runner:runner "$RUNNER_HOME" "$RUNNER_HOME/.runnerbox-$version"
  fi
  rm -rf "$WORK_DIR"
  install -d -o runner -g runner "$WORK_DIR"
}

# A fresh /tmp for every job. Mount points (RUNNER_WORK_ROOT) are kept, and rm never crosses
# into another filesystem, so a work root nested deeper under /tmp is safe too.
clean_tmp() {
  local entry
  for entry in /tmp/* /tmp/.[!.]* /tmp/..?*; do
    [ -e "$entry" ] || [ -L "$entry" ] || continue
    if mountpoint -q "$entry"; then continue; fi
    rm -rf --one-file-system "$entry" 2>/dev/null || true
  done
  [ "$(id -u)" != 0 ] || chmod 1777 /tmp
}

RUNNER_PID=""
STOPPING=0
on_stop() {
  STOPPING=1
  log "Stop requested; shutting the runner down."
  [ -z "$RUNNER_PID" ] || kill -TERM "$RUNNER_PID" 2>/dev/null || true
}

cmd_run() {
  clean_tmp
  API_BODY="$(mktemp)"
  parse_url
  require_token
  [ "$(id -u)" != 0 ] || grant_docker_socket
  NAME="${RUNNER_NAME_PREFIX:-runnerbox}-$(container_id)"
  prepare_dirs
  rm -f "$RUNNER_HOME/.runner" "$RUNNER_HOME/.credentials" "$RUNNER_HOME/.credentials_rsaparams"
  as_runner_cmd

  follow_rename
  local reg
  reg="$(runner_token registration-token)" || config_error "Could not get a registration token from GitHub."
  local args=(--unattended --url "$RUNNER_URL" --token "$reg" --name "$NAME" --labels "$(labels)"
              --work "$WORK_DIR" --replace)
  [ "${RUNNER_EPHEMERAL:-true}" != true ] || args+=(--ephemeral)
  [ -z "${RUNNER_GROUP:-}" ] || args+=(--runnergroup "$RUNNER_GROUP")
  [ "${RUNNER_AUTO_UPDATE:-true}" = true ] || args+=(--disableupdate)

  log "Registering $NAME for $RUNNER_URL (labels: self-hosted, Linux, $(arch_label), $(labels))"
  (cd "$RUNNER_HOME" && "${RUN_AS[@]}" ./config.sh "${args[@]}" >/dev/null) \
    || config_error "Runner registration failed (see messages above)."

  trap on_stop TERM INT
  cd "$RUNNER_HOME"
  "${RUN_AS[@]}" ./run.sh &
  RUNNER_PID=$!
  local rc=0
  while :; do
    wait "$RUNNER_PID" && rc=0 || rc=$?
    kill -0 "$RUNNER_PID" 2>/dev/null || break
  done
  RUNNER_PID=""

  if [ "$STOPPING" = 1 ] || [ "${RUNNER_EPHEMERAL:-true}" != true ]; then
    local rm_token
    if rm_token="$(runner_token remove-token 2>/dev/null)"; then
      (cd "$RUNNER_HOME" && "${RUN_AS[@]}" ./config.sh remove --token "$rm_token" >/dev/null 2>&1) || true
      log "Removed $NAME from GitHub."
    fi
  else
    log "Job finished; this container restarts and registers a fresh runner."
  fi
  exit "$rc"
}

# ---------------------------------------------------------------------------
# Tools

cmd_check() {
  parse_url
  log "GITHUB_URL ok: $KIND ($SCOPE)"
  log "Labels: self-hosted, Linux, $(arch_label), $(labels)"
  if [ "${1:-}" != --online ]; then
    if [ -n "${GITHUB_TOKEN:-}" ]; then
      log "GITHUB_TOKEN is set (not tested; use 'check --online')"
    else
      log "GITHUB_TOKEN is empty"
    fi
    return 0
  fi
  require_token
  local ok=0
  if runner_token registration-token >/dev/null; then
    log "Token ok: it can register runners for $RUNNER_URL"
  else
    ok=1
  fi
  if [ -S /var/run/docker.sock ] && docker info >/dev/null 2>&1; then
    log "Docker socket ok ($(docker info --format '{{.OperatingSystem}}, {{.Architecture}}' 2>/dev/null))"
  else
    log "WARNING: Docker socket not usable: services:, container: and docker commands in jobs will fail"
  fi
  if [ -n "${RUNNER_WORK_ROOT:-}" ] && [ -w "${RUNNER_WORK_ROOT}" ]; then
    log "Work folder ok: $RUNNER_WORK_ROOT"
  else
    log "WARNING: RUNNER_WORK_ROOT not mounted: container: jobs will fail"
  fi
  return "$ok"
}

cmd_status() {
  parse_url
  require_token
  api GET "$SCOPE/actions/runners?per_page=100"
  if [ "$API_STATUS" != 200 ]; then explain_api_error "listing runners"; exit 1; fi
  printf 'Runners registered for %s\n\n' "$RUNNER_URL"
  { printf 'NAME\tSTATUS\tBUSY\tLABELS\n'
    jq -r '.runners[] | [.name, .status, (if .busy then "busy" else "idle" end), ([.labels[].name] | join(","))] | @tsv' "$API_BODY"
  } | column -t -s "$(printf '\t')"
  printf '\n%s online, %s busy, %s total\n' \
    "$(jq '[.runners[] | select(.status=="online")] | length' "$API_BODY")" \
    "$(jq '[.runners[] | select(.busy)] | length' "$API_BODY")" \
    "$(jq '.total_count' "$API_BODY")"
}

cmd_remove() {
  parse_url
  require_token
  local prefix="${RUNNER_NAME_PREFIX:-runnerbox}-" n=0 id name
  api GET "$SCOPE/actions/runners?per_page=100"
  if [ "$API_STATUS" != 200 ]; then explain_api_error "listing runners"; exit 1; fi
  while IFS=$'\t' read -r id name; do
    [ -n "$id" ] || continue
    api DELETE "$SCOPE/actions/runners/$id"
    if [ "$API_STATUS" = 204 ]; then log "Removed offline runner $name"; n=$((n + 1)); else explain_api_error "removing $name"; fi
  done < <(jq -r --arg p "$prefix" '.runners[] | select(.status=="offline" and (.name | startswith($p))) | [.id, .name] | @tsv' "$API_BODY")
  log "Removed $n offline runner(s). Online runners belong to running containers: stop them with 'docker compose down'."
}

cmd_local() {
  local project=/project image="${ACT_IMAGE:-full}"
  [ -d "$project/.github/workflows" ] || die "No .github/workflows folder in PROJECT_DIR. Set PROJECT_DIR in .env (or the environment) to your project folder."
  case "$image" in
    full|slim) image="ghcr.io/mushfikur007/runnerbox:$image" ;;
  esac
  mkdir -p "$HOME/.config/act"
  {
    for p in ubuntu-latest ubuntu-24.04 ubuntu-22.04 self-hosted runnerbox; do
      printf -- '-P %s=%s\n' "$p" "$image"
    done
  } >"$HOME/.config/act/actrc"
  cd "$project"
  local args=()
  if [ $# -eq 0 ] || [[ "$1" == -* ]]; then args+=("${ACT_EVENT:-push}"); fi
  if [ -n "${ACT_WORKFLOW:-}" ]; then
    case "$ACT_WORKFLOW" in */*) args+=(-W "$ACT_WORKFLOW") ;; *) args+=(-W ".github/workflows/$ACT_WORKFLOW") ;; esac
  fi
  [ -z "${ACT_JOB:-}" ] || args+=(-j "$ACT_JOB")
  [ -z "${ACT_ARCH:-}" ] || args+=(--container-architecture "$ACT_ARCH")
  if [ -n "${GITHUB_TOKEN:-}" ]; then args+=(-s GITHUB_TOKEN); fi
  args+=(--pull=false)
  log "act ${args[*]} $* (jobs run in $image)"
  exec act "${args[@]}" "$@"
}

cmd_version() {
  echo "runnerbox image: ${RUNNERBOX_VERSION:-dev} ($(uname -m))"
  echo "GitHub runner:   $(runner_version)"
  echo "act:             $(act --version 2>/dev/null | awk '{print $3}')"
  echo "docker CLI:      $(docker --version 2>/dev/null)"
}

case "$MODE" in
  run|check|status|remove|local|version)
    shift || true
    "cmd_$MODE" "$@"
    ;;
  *)
    exec "$@"
    ;;
esac

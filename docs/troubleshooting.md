# Troubleshooting

Start with the doctor. It checks Docker, disk space, `.env` and the token:

```bash
./runnerbox doctor                          # Windows: .\runnerbox.ps1 doctor
docker compose run --rm cli check --online  # the same check, plain Docker Compose
```

Then look at the logs: `docker compose logs --tail 100 runner`.

| Problem | Cause and fix |
|---|---|
| `GitHub rejected the token (401)` | The token is wrong, expired or revoked. Make a new one (README step 2), update `.env`, `docker compose up -d`. |
| `... not allowed to manage runners (403)` | The token lacks permission. Repository: fine-grained "Administration: Read and write" (classic: `repo`). Organisation: "Self-hosted runners: Read and write" (classic: `admin:org`). Some organisations must approve fine-grained tokens first: Organisation → Settings → Personal access tokens → Pending requests. |
| `Not found (404)` | `GITHUB_URL` has a typo, or the token cannot see that repository (fine-grained token: add the repository to it). Personal accounts cannot have account-wide runners: use `https://github.com/you/repo`. |
| Runners show "Offline" on GitHub | Docker or the computer is off/asleep, or the container is restarting. `docker compose ps`, then `docker compose logs runner`. Old leftover entries: `docker compose run --rm cli remove`. |
| Jobs stay "Queued", runners "Idle" | The job's `runs-on` labels do not match. Use `runs-on: runnerbox` (or `self-hosted`). Check the `CI_RUNNER` variable value. ARM runners (Apple Silicon) do not match jobs that ask for `X64`. |
| Jobs stay "Queued" with a billing or spending-limit message, even for self-hosted | GitHub blocks the whole account until the bill is settled. Self-hosted minutes are free, but the account must be in good standing. Check Settings → Billing. |
| `permission denied while trying to connect to the docker API` inside a job | The Docker socket is not mounted or has unusual permissions. Do not remove the socket line from `compose.yaml`; restart with `docker compose up -d --force-recreate`. |
| `mounts denied` / `path is not shared` (macOS/Windows) | `RUNNER_WORK_ROOT` must be a folder Docker Desktop shares. The default `/tmp/runnerbox` is shared on macOS. Otherwise add it in Docker Desktop → Settings → Resources → File sharing. |
| `container:` job fails with "no such file" for `/__e/node...` | `RUNNER_WORK_ROOT` is not mounted at the same path. Keep the second volume line in `compose.yaml` unchanged. |
| Service (database) not reachable on `127.0.0.1` | `RUNNER_NETWORK` must be `host` (the default). |
| First start takes 1-2 minutes | Normal: each new runner container copies the runner program into `RUNNER_WORK_ROOT` once. |
| `docker compose up` builds instead of pulling | The image could not be pulled (offline, or GHCR blocked). Building works too; it takes a few minutes. |
| The computer is slow while jobs run | Lower `RUNNERS`, or set `RUNNER_CPUS=2` in `.env`, then `docker compose up -d`. On Docker Desktop you can also lower the CPU/memory limit in Settings → Resources. |
| Disk is filling up | `docker system prune` removes stopped containers and unused images (it does not touch running runners). Job files and `/tmp` are wiped before each job. After `docker compose down`, the runners' old `/tmp` volumes stay until `docker volume prune` (or use `docker compose down -v`). |
| A test says a folder cannot hold files over 4 GB, or `getconf FILESIZEBITS /tmp` prints 32 | `/tmp` is not on the runner's volume. Keep the `- /tmp` line in `compose.yaml` and run `docker compose up -d --force-recreate`. Only `/tmp` is on the volume: `/home/runner` and the work folder still print 32, so point such tests at `/tmp`. |
| Offline mode: `No .github/workflows folder` | `PROJECT_DIR` points at the wrong folder. Use an absolute path. |
| Offline mode: a step fails only locally | See [offline-mode.md](offline-mode.md#what-works-and-what-does-not). |

Still stuck? Open an issue with the output of `./runnerbox doctor` and the last 100 log lines.
Remove your token from anything you paste.

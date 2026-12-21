# How runnerbox works

```
 your computer or server
 ┌──────────────────────────────────────────────────────────────────────┐
 │ Docker                                                               │
 │                                                                      │
 │  ┌─────────────┐  ┌─────────────┐        ┌───────────────────────┐   │
 │  │ runner-1    │  │ runner-2    │  ...   │ containers that jobs  │   │
 │  │ (GitHub     │  │             │ ─────▶ │ start: services:,     │   │
 │  │  runner)    │  │             │ docker │ container:, docker    │   │
 │  └──────┬──────┘  └──────┬──────┘ socket │ build ...             │   │
 │         │                │               └───────────────────────┘   │
 └─────────┼────────────────┼───────────────────────────────────────────┘
           │  outgoing HTTPS only (no open ports needed)
           ▼                ▼
      ┌──────────────────────────────┐
      │ GitHub: "job ready for a     │
      │ runner with label runnerbox" │
      └──────────────────────────────┘
```

## Runner mode, step by step

1. `docker compose up -d` starts `RUNNERS` containers from the `runnerbox` image.
2. Each container uses your token (`GITHUB_TOKEN`) to ask GitHub for a short-lived
   **registration token**. The URL decides where: `https://github.com/OWNER/REPO` registers a
   repository runner, `https://github.com/ORG` an organisation runner.
3. It registers a runner named `runnerbox-<container id>` with the labels `self-hosted`, `Linux`,
   `X64`/`ARM64` and `runnerbox` (plus your `RUNNER_LABELS`), in **ephemeral** mode.
4. The runner waits for a job. Only outgoing HTTPS connections to GitHub are used, so it works behind
   home routers and firewalls.
5. A workflow with `runs-on: runnerbox` (or `${{ vars.CI_RUNNER || 'ubuntu-latest' }}` with
   `CI_RUNNER=runnerbox`) is queued. GitHub gives the job to a free runner.
6. After the job, GitHub removes that runner. The container exits, Docker restarts it
   (`restart: unless-stopped`) and it registers a fresh runner with an empty work folder.
7. `docker compose down` sends a stop signal: the runner stops and removes itself from GitHub.

## Why the work folder is at the same path inside and outside

When a job uses `container:` or a Docker action, the runner asks Docker to mount the job's folders
into that container. Docker looks for those folders **on the Docker host**, not inside the runner
container. So runnerbox keeps the runner and its work folder under `RUNNER_WORK_ROOT`
(default `/tmp/runnerbox`) and mounts that folder at the very same path in the runner container.
The first start of each runner copies the runner program there (about 30-120 seconds, done once per
container); later restarts are quick.

## Why host networking

On GitHub, a job reaches its `services:` database at `127.0.0.1:<mapped port>`. Docker publishes
those ports on the Docker host. With `network_mode: host` the runner shares the Docker host's
network, so `127.0.0.1:<port>` reaches the service exactly like on GitHub. No workflow changes needed.
This also works on Docker Desktop for Mac: there the "host" is Docker's Linux VM, which is where the
service ports are published (tested with a TimescaleDB `services:` container).

## Why /tmp is a Docker volume

On GitHub's runners `/tmp` is on the VM's ext4 disk. Inside a container `/tmp` would be the
container's overlay filesystem, and the C library reports 32-bit file sizes for it
(`getconf FILESIZEBITS /tmp` prints 32), so a tool or test that checks "can this folder hold a
4 GB file?" says no. `compose.yaml` therefore gives each runner container its own Docker volume
at `/tmp` (ext4, 64-bit), and the entrypoint empties it before every job.

## Offline mode

`docker compose run --rm local` starts a short-lived container with [act](https://github.com/nektos/act).
act reads `PROJECT_DIR/.github/workflows`, and for each job starts a container from the `full`
image (`ACT_IMAGE`), copies your project into it and runs the steps. Nothing talks to GitHub except
downloading actions (like `actions/checkout`) from github.com, which needs no account.

## The images

| Image | Built from |
|---|---|
| `slim` | the official `ghcr.io/actions/actions-runner` image (pinned by digest) + Docker Compose plugin, build-essential, Python 3, git, curl, jq, zip and act |
| `full` | `slim` + Node.js LTS with corepack/pnpm, Go, Java 21 + Maven, Rust (rustup), .NET 8 SDK |

Every download in the Dockerfile is pinned to a version and checked with SHA-256.
The repository's own GitHub workflow builds both images for `amd64` and `arm64` and publishes them
to `ghcr.io/mushfikur007/runnerbox`.

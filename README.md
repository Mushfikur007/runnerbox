# runnerbox

**Free CI for any project, running in your own Docker.**

runnerbox runs your GitHub Actions jobs on your own computer or server, inside Docker.
You need only Docker. It works for any repository, any organisation and any language.

| Mode | What it does | Needs |
|---|---|---|
| **Runner mode** (default) | Your normal GitHub Actions workflows run on *your* machine instead of GitHub's machines. Pull requests get the same green checks. | Docker + a GitHub token |
| **Offline mode** | Runs a project's `.github/workflows` on your machine with [act](https://github.com/nektos/act). No GitHub account, no internet minutes. | Docker only |

> **Security:** the runners mount the host's Docker socket, so any job can take full control of
> the Docker host. Use runnerbox only with private repositories (or repositories where only people
> you trust can start workflows). Never use it for pull requests from forks of a public repository.
> Details: [docs/security.md](docs/security.md).

```bash
git clone https://github.com/Mushfikur007/runnerbox && cd runnerbox
cp .env.example .env   # set GITHUB_URL and GITHUB_TOKEN (see step 2 below)
docker compose up -d   # your runners appear under Settings → Actions → Runners
```

## Why

GitHub-hosted runners are free for public repositories, but private repositories spend a monthly
allowance (on the Free plan, $12 of compute, about 2,000 Linux minutes) and then cost money.
Self-hosted runners do not count against it. From GitHub's page
[GitHub Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions):
*"The following usage remains free independently and does not reduce the included compute usage:
[...] Self-hosted runners."*

So runnerbox is most useful for **private repositories**: you keep your normal workflows, the jobs
run on a machine you already have, and pull requests still get their checks.

- runnerbox is MIT-licensed and uses only free, open-source parts (the official GitHub runner, Docker CLI, act).
- You pay only for your own electricity and computer.

Note: GitHub may still block *all* Actions on an account with an unpaid bill or a spending limit
problem. Fix the billing page first if every job (even self-hosted) stays "queued" with a billing message.

## Compared with other ways to self-host

| | runnerbox | [Official runner](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners), installed by hand | [Actions Runner Controller (ARC)](https://github.com/actions/actions-runner-controller) |
|---|---|---|---|
| You need | Docker | A machine, a shell, and a registration token for each runner | A Kubernetes cluster and Helm |
| Setup | One `.env`, `docker compose up -d` | Download, `config.sh`, install as a service, repeat per runner | Install the controller, then a runner scale set per repository or organisation |
| Fresh runner per job | Yes (`--ephemeral`, empty work folder) | No by default: files from earlier jobs stay on the machine | Yes (new pod per job) |
| Scaling | Fixed count: `RUNNERS=4` | One runner per install | Autoscales with the job queue |
| `services:` and `container:` jobs | Yes (host Docker) | Yes, if Docker is installed | Yes (Docker-in-Docker or Kubernetes mode) |
| Run workflows with no GitHub | Yes (offline mode, act) | No | No |
| Best for | One machine, a few repositories or one organisation | A single long-lived machine you manage yourself | Teams that already run Kubernetes and need autoscaling |

## Quick start (3 steps)

**Step 1. Get runnerbox**

```bash
git clone https://github.com/Mushfikur007/runnerbox
cd runnerbox
cp .env.example .env          # Windows PowerShell: Copy-Item .env.example .env
```

**Step 2. Make a GitHub token and put it in `.env`**

Open <https://github.com/settings/personal-access-tokens/new> (fine-grained token) and choose:

| Runners for | Resource owner / repositories | Permission |
|---|---|---|
| One repository | the owner, then "Only select repositories" → your repository | Repository permissions → **Administration: Read and write** |
| A whole organisation | the organisation | Organization permissions → **Self-hosted runners: Read and write** |

Classic token instead? Scope `repo` for a repository, `admin:org` for an organisation.

Edit `.env`:

```ini
GITHUB_URL=https://github.com/OWNER/REPO     # or https://github.com/ORG for all repos in an org
GITHUB_TOKEN=github_pat_...                   # the token from above
RUNNERS=2                                     # how many jobs at the same time
```

**Step 3. Start**

```bash
docker compose up -d
```

Done. Open your repository → Settings → Actions → Runners: you will see `runnerbox-…` runners, "Idle".

### Send your jobs to runnerbox

In your workflow files (`.github/workflows/*.yml`) change `runs-on`:

```yaml
jobs:
  test:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
```

Then set one repository variable, `CI_RUNNER`, to `runnerbox`:

- in the browser: repository → Settings → Secrets and variables → Actions → Variables → New repository variable, or
- with the GitHub CLI: `gh variable set CI_RUNNER --body runnerbox`

Now jobs run on runnerbox. Delete the variable and they go back to GitHub's `ubuntu-latest` machines.
One setting switches the whole repository. (For an organisation, set `CI_RUNNER` once as an
organisation variable.)

`runnerbox` is a label every runnerbox runner has. Other labels you can use: `self-hosted`,
`Linux`, `X64` / `ARM64`, and anything you add in `RUNNER_LABELS`. To require several labels, use a
JSON list: set `CI_RUNNER` to `["self-hosted","X64"]` and write
`runs-on: ${{ vars.CI_RUNNER && fromJSON(vars.CI_RUNNER) || 'ubuntu-latest' }}`.

## Everyday commands

Plain Docker Compose (works everywhere):

| What | Command |
|---|---|
| Start / apply changes in `.env` | `docker compose up -d` |
| See runner containers | `docker compose ps` |
| Follow logs | `docker compose logs -f runner` |
| Runner list as GitHub sees it | `docker compose run --rm cli status` |
| Test `.env` and the token | `docker compose run --rm cli check --online` |
| Run 4 runners | set `RUNNERS=4` in `.env`, then `docker compose up -d` |
| Update to the newest images | `docker compose pull && docker compose up -d` |
| Stop (runners unregister themselves) | `docker compose down` |
| Delete leftover offline runners on GitHub | `docker compose run --rm cli remove` |

Or the small helper script (same thing, shorter): `./runnerbox up | down | status | logs | scale 4 | run | doctor | update | remove`
(Windows: `.\runnerbox.ps1 up`, and so on). `./runnerbox doctor` checks Docker, disk space, `.env` and the token in one go.

## Offline mode (no GitHub at all)

```bash
# in .env: PROJECT_DIR=/path/to/your/project   (or pass it on the command line)
docker compose run --rm local                       # run the "push" workflows
docker compose run --rm local -l                    # list jobs
docker compose run --rm local pull_request -j test  # one event, one job
PROJECT_DIR=~/code/app docker compose run --rm local
./runnerbox run --project ~/code/app                # same, with the helper
```

The project is mounted read-only; act copies it into a fresh container for every job.
Details and limits: [docs/offline-mode.md](docs/offline-mode.md).

## Which image?

| `RUNNER_IMAGE` | Size (download) | Has | Pick it when |
|---|---|---|---|
| `slim` (default) | ~0.6 GB | GitHub runner, git, Docker CLI + Compose, build-essential, Python 3.12, curl, jq, zip | your workflows use `actions/setup-node`, `setup-python`, `setup-go`… (most do) |
| `full` | ~2.5 GB | slim + Node.js LTS (corepack, pnpm), Go, Java 21 + Maven, Rust, .NET 8 | you want tools ready without setup steps, and for offline mode |

Both are built for `amd64` (Intel/AMD) and `arm64` (Apple Silicon, Raspberry Pi 4/5, ARM servers) and published as
`ghcr.io/mushfikur007/runnerbox:slim` and `:full`. If pulling fails, `docker compose up` builds the image locally instead.

Note for Apple Silicon Macs: the runners are `ARM64`. Jobs that need an x86 (`X64`) machine should keep using GitHub's runners or a runnerbox on an Intel/AMD machine.

## FAQ

Something not working? Start with `./runnerbox doctor`, then [docs/troubleshooting.md](docs/troubleshooting.md).

**Does my computer need to stay on?** Yes. Jobs run only while Docker is running. If it is off,
jobs wait in the queue (up to 24 hours) and start when the runners come back.
- macOS: keep the Mac awake while plugged in with `caffeinate -s` in a terminal, or System Settings →
  Battery/Energy → "Prevent automatic sleeping when the display is off". Enable Docker Desktop →
  Settings → General → "Start Docker Desktop when you sign in".
- Windows: Settings → System → Power → Sleep: "Never" when plugged in; Docker Desktop → "Start when you sign in".
- Linux: `sudo systemctl enable docker` so Docker (and runnerbox, thanks to `restart: unless-stopped`) starts at boot.

**How many runners?** One runner runs one job at a time. Start with `RUNNERS=2`. Rough guide: one
runner per 2 CPU cores and 2-4 GB of memory you can spare. `RUNNER_CPUS=2` caps each runner so your
computer stays responsive.

**Is every job clean?** Each job gets a newly registered runner (`--ephemeral`) and an empty work
folder. After the job the container restarts and registers again. Files outside the work folder
(such as tool caches) stay until `docker compose up -d --force-recreate`.

**Can I use it for many repositories?** Use an organisation URL (`https://github.com/ORG`) and every
repository in the organisation can use the runners. For personal accounts, start one copy of
runnerbox per repository (clone into another folder; set a different `RUNNER_NAME_PREFIX`).

**Do `services:` (databases) and `container:` jobs work?** Yes. The runners talk to your Docker, and
use host networking, so `services:` ports work on `127.0.0.1` like on GitHub. See
[docs/how-it-works.md](docs/how-it-works.md).

**Is it safe?** For private repositories and trusted contributors, yes. **Never** attach self-hosted runners
to a public repository that runs workflows for pull requests from forks. Read [docs/security.md](docs/security.md).

## More documentation

- [docs/how-it-works.md](docs/how-it-works.md): the picture, step by step
- [docs/security.md](docs/security.md): what to know before you start
- [docs/languages.md](docs/languages.md): workflow examples for Python, Node.js, Go, Java, Rust and Docker projects
- [docs/offline-mode.md](docs/offline-mode.md): running workflows with no GitHub
- [docs/troubleshooting.md](docs/troubleshooting.md): common problems and fixes
- [CONTRIBUTING.md](CONTRIBUTING.md) · [CHANGELOG.md](CHANGELOG.md) · [SECURITY.md](SECURITY.md)

## Licence

MIT © Mushfikur Rahman (Mushfikur007). See [LICENSE](LICENSE). Built on the
[GitHub Actions runner](https://github.com/actions/runner) (MIT) and [act](https://github.com/nektos/act) (MIT).

# Offline mode: run workflows with no GitHub

Offline mode runs a project's `.github/workflows` on your machine with
[act](https://github.com/nektos/act) (MIT), inside Docker. You do not need a GitHub account, a
token, or any Actions minutes. Good for trying a workflow before you push, or for projects that are
not on GitHub at all.

## Use it

```bash
cd runnerbox
cp .env.example .env                                    # once; offline mode ignores GITHUB_URL/GITHUB_TOKEN

PROJECT_DIR=~/code/myapp docker compose run --rm local  # run the workflows that react to "push"
```

Or put `PROJECT_DIR=/path/to/myapp` in `.env` and just run `docker compose run --rm local`.
Windows PowerShell: `$env:PROJECT_DIR="C:\code\myapp"; docker compose run --rm local`.

Anything after `local` goes straight to act:

| You want | Command |
|---|---|
| List workflows and jobs | `docker compose run --rm local -l` |
| Simulate a pull request | `docker compose run --rm local pull_request` |
| Only one job | `docker compose run --rm local -j test` |
| Only one workflow file | `docker compose run --rm local -W .github/workflows/ci.yml` |
| Pass a secret | `docker compose run --rm local -s MY_SECRET=value` |
| Pass a variable (`vars.X`) | `docker compose run --rm local --var CI_RUNNER=runnerbox` |
| Show what would run, without running | `docker compose run --rm local -n` |

Settings in `.env` (all optional):

| Setting | Default | Meaning |
|---|---|---|
| `PROJECT_DIR` | `./examples/python` | The project folder. Mounted **read-only**; act copies it into each job container. |
| `ACT_IMAGE` | `full` | Image the jobs run in: `full`, `slim`, or any image name. |
| `ACT_EVENT` | `push` | Event to simulate when you do not name one. |
| `ACT_WORKFLOW` | | One workflow file, e.g. `ci.yml`. |
| `ACT_JOB` | | One job id. |
| `ACT_ARCH` | | `linux/amd64` to force x86 job containers (slow emulation on ARM). |
| `ACT_GITHUB_TOKEN` | | A token for actions that call the GitHub API (e.g. to download tool releases without rate limits). Any token works, even one with no permissions. |

With the helper script: `./runnerbox run --project ~/code/myapp -j test`.

## What works and what does not

act is very good but not identical to GitHub. In short:

| Works | Does not work / differs |
|---|---|
| `run:` steps, JavaScript and Docker actions, `actions/checkout`, `setup-*` actions, matrices, `needs:`, `env:`, `if:` | Anything that needs GitHub's servers: OIDC tokens, `actions/upload-artifact` to GitHub, GitHub Pages, deployment environments |
| `services:` containers (reach them by service name, e.g. `postgres:5432`) | `job.services.<name>.ports[...]` and `127.0.0.1:<port>` for services may differ from GitHub |
| `actions/cache` (act runs a local cache server) | Concurrency groups, required approvals, scheduled triggers |
| `vars.*` and `secrets.*` you pass with `--var` / `-s` | Repository variables and secrets from GitHub (they are not on your machine) |

If a workflow passes offline it will almost always pass on GitHub. If it fails offline only in a
GitHub-specific step, guard that step with `if: ${{ !env.ACT }}` (act sets `ACT=true`).

## Speed tips

- The first run downloads the `full` image (about 2.5 GB) and the actions. Later runs are fast.
- `ACT_IMAGE=slim` downloads less, but then the workflow must install its own tools (`setup-*` actions).
- Actions and caches are kept in the `act-cache` Docker volume between runs.

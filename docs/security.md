# Security: read this before you start

A self-hosted runner runs whatever code a workflow tells it to run, **on your machine**.
That is the whole point, and it is also the risk. Short rules:

| Rule | Why |
|---|---|
| Use runnerbox with **private repositories** (or public ones where only trusted people can start workflows). | Anyone who can run a workflow on your runner can run any program on your machine. |
| **Never** attach runners to a public repository that runs workflows for pull requests from forks. | A stranger opens a pull request that changes the workflow, and their code runs on your computer. GitHub itself warns against this. |
| If a repository is public, require approval: Settings → Actions → General → "Require approval for all outside collaborators". Better: keep public repositories on GitHub-hosted runners. | Approval makes a human look first. |
| Treat the machine running runnerbox as shared with every workflow author. Do not keep secrets, SSH keys or personal files on the Docker host that jobs could reach. | See "Docker socket" below. |

If a repository must stay public, keep its pull-request workflows on GitHub's own runners
(`runs-on: ubuntu-latest`) and use runnerbox only for jobs that run after a trusted person merges.

## The Docker socket = root on the Docker host

`compose.yaml` mounts `/var/run/docker.sock` into the runner containers. That is what makes
`services:` (databases), `container:` jobs, `docker build` and `docker compose` work inside jobs.

The cost: **a job can start any container with any options**, so it can become root on the Docker
host. On Docker Desktop (macOS, Windows) the Docker host is a small Linux virtual machine, and it
can also reach the folders Docker Desktop shares from your computer (by default your home folder,
`/tmp` and a few more on macOS). On Linux the Docker host is your real computer.

If you do not need Docker inside jobs, you can remove the socket line from `compose.yaml`. Then
`services:`, `container:` and `docker` commands in jobs stop working.

## Who runs the jobs

The container starts as root (so `docker inspect` shows `User=root`), but only to prepare folders
and give the `runner` user access to the Docker socket: it adds `runner` to the socket's group, which
is `root` (group 0) on Docker Desktop. The GitHub runner and every job then run as the unprivileged
`runner` user (uid 1001). Like on GitHub's own runners, `runner` may use `sudo` without a password,
so this protects against accidents, not against a hostile workflow.

## Host networking

The runners use `network_mode: host` so that jobs reach `services:` containers on
`127.0.0.1:<port>`, exactly like on GitHub. On Linux this means jobs can also reach anything that
listens on your computer's own network ports. On Docker Desktop it is the network of the Docker VM.
Set `RUNNER_NETWORK=bridge` in `.env` to turn it off (then jobs must reach services by container IP).

## Your token

- The token in `.env` can register and remove runners. It cannot read your code (fine-grained token
  with only "Administration" or "Self-hosted runners" permission).
- Use a **fine-grained token** limited to the one repository or organisation, with an expiry date.
- `.env` is in `.gitignore`. Keep it that way. On macOS/Linux run `chmod 600 .env`.
- runnerbox removes the token from the environment before it starts the runner, so it does not
  show up in job logs or `env`. But jobs that use the Docker socket can still find it (for example
  with `docker inspect`). Another reason to run only trusted workflows.
- `docker compose config` prints the token. Do not paste its output anywhere.
- The runner itself never stores the token; it stores its own runner credentials, which become
  useless when the runner is removed after each job.

## Ephemeral runners

Every runner is registered with `--ephemeral`: GitHub gives it exactly one job and then removes it.
The container then restarts, wipes the work folder and registers a new runner. A job cannot leave
a half-finished checkout or build output for the next job. `/tmp` is emptied before every job too.
Other files outside the work folder (tool caches in the container) persist until the container is
recreated (`docker compose up -d --force-recreate`).

## Reporting a security problem

See [SECURITY.md](../SECURITY.md).

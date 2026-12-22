# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/)
and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Fixed

- A renamed or moved repository no longer stops the runners. GitHub answers the old name with a
  redirect, which runnerbox did not follow, so registration failed with "307 Moved Permanently"
  every 60 seconds. runnerbox now follows it, registers at the new URL and logs a hint to update
  `GITHUB_URL`.
- The jobs' `HOME` (`/home/runner`) is `0755`, not the base image's world-writable `0777`. Tools
  that check their cache folder's parents, such as `pip-audit` through `platformdirs`, failed with
  "/home/runner, writable by another user", and any local user could write to the jobs' `HOME`.
- Jobs now get `/tmp` on a Docker volume (ext4 on Docker Desktop), emptied before every job, like
  the disk-backed `/tmp` of GitHub's runners. Before, `/tmp` was the container's own overlay
  filesystem, for which `pathconf(PC_FILESIZEBITS)` reports 32 bits, so tests that check a folder
  can hold files over 4 GB failed only on runnerbox.
- A new runner container no longer crash-loops on Docker Desktop for Mac while it copies the runner
  program into `RUNNER_WORK_ROOT`: macOS file sharing cannot hard-link relative symlinks, and the
  fallback copy then failed with "are the same file". The half-linked folder is now removed first.
- The runner program copied into `RUNNER_WORK_ROOT` now holds only the files the image ships. Before,
  it was a copy of `/home/runner`, which is also the jobs' `HOME`, so a copy made after a job (for
  example after the copy had been deleted) could carry gigabytes of job caches into every new runner.
  Old `.runner-*` copies are deleted on start.

### Changed

- README: security note and a three-line quick start at the top, why self-hosted runners help
  private repositories (with GitHub's current billing page), and a comparison with the official
  runner and Actions Runner Controller.
- Documentation: jobs run as the unprivileged `runner` user (the container starts as root only to
  give that user the Docker socket), host networking verified with `services:` on Docker Desktop
  for Mac, and how to clean up `/tmp` volumes after `docker compose down`.

## [0.1.0] - 2026-12-02

### Added

- Runner mode: ephemeral GitHub Actions runners for a repository or organisation, started with
  `docker compose up -d`; registration token fetched from a personal access token on every start;
  automatic removal on stop; `RUNNERS` replicas; optional CPU cap.
- `services:` and `container:` jobs through the host Docker socket, host networking and a shared
  work folder at the same path inside and outside the container.
- Offline mode: `docker compose run --rm local` runs a project's workflows with act.
- Images `slim` and `full` for amd64 and arm64, published to `ghcr.io/mushfikur007/runnerbox`.
- Helper scripts `runnerbox` (bash) and `runnerbox.ps1` (PowerShell): up, down, status, logs,
  scale, run, doctor, update, remove.
- Documentation: quick start, security, languages, offline mode, troubleshooting, how it works.

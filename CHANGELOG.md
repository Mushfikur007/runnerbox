# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/)
and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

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

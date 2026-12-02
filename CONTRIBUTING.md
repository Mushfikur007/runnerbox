# Contributing to runnerbox

Thanks for helping! Bug reports, docs fixes and small improvements are all welcome.

## Ground rules

- Keep it simple. Users should need only Docker, one `.env` and `docker compose up -d`.
- Every feature must also work with plain `docker compose` commands. The helper scripts are optional sugar.
- Only MIT / BSD / Apache-2.0 (or similar permissive) software goes into the images.
- Pin every version and check every download with SHA-256 (see `docker/Dockerfile`).
- Pin GitHub Actions in `.github/workflows` to full commit SHAs.
- Write docs in simple English.

## Develop

```bash
git clone https://github.com/Mushfikur007/runnerbox && cd runnerbox
docker build -f docker/Dockerfile --target slim -t ghcr.io/mushfikur007/runnerbox:slim .
docker build -f docker/Dockerfile --target full -t ghcr.io/mushfikur007/runnerbox:full .
cp .env.example .env    # use a throwaway private repository for testing
docker compose up -d && docker compose logs -f runner
```

Before you open a pull request, run the same checks as CI:

```bash
docker run --rm -v "$PWD":/mnt:ro koalaman/shellcheck:stable /mnt/docker/entrypoint.sh /mnt/runnerbox
docker run --rm -i hadolint/hadolint < docker/Dockerfile
docker compose config -q
PROJECT_DIR=./examples/python ACT_IMAGE=slim docker compose run --rm local
```

## Pull requests

- One topic per pull request, with a clear title in the [Conventional Commits](https://www.conventionalcommits.org/) style
  (`feat: ...`, `fix: ...`, `docs: ...`).
- Update `CHANGELOG.md` under "Unreleased" and the docs for anything users will notice.
- CI must be green.

## Releases (maintainers)

1. Move "Unreleased" in `CHANGELOG.md` to a new version.
2. Tag: `git tag v0.2.0 && git push origin v0.2.0`.
3. The `release` workflow builds `slim` and `full` for amd64 and arm64 and pushes
   `ghcr.io/mushfikur007/runnerbox:{slim,full,latest,<version>-slim,<version>-full}`.

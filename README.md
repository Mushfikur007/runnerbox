# runnerbox

**Free CI for any project, running in your own Docker.**

runnerbox runs GitHub Actions jobs on your own computer or server, inside Docker.

- **Runner mode:** your repository's normal GitHub Actions workflows run on your machine
  instead of GitHub's paid machines. You get the same green checks on pull requests.
- **Offline mode:** run a project's `.github/workflows` on your machine with no GitHub account
  and no internet minutes at all (uses [act](https://github.com/nektos/act)).

You need only Docker. Any repository, any organisation, any language.

> Work in progress: full documentation is being added. See `docs/` as it lands.

## Quick start

```bash
git clone https://github.com/mushroomfik/runnerbox
cd runnerbox
cp .env.example .env      # then put your repository URL and token in .env
docker compose up -d
```

## Licence

MIT. See [LICENSE](LICENSE).

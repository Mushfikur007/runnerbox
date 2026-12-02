# Workflow examples by language

Every example uses the one-setting switch:

```yaml
runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
```

Set the repository variable `CI_RUNNER=runnerbox` to run on runnerbox; delete it to go back to GitHub.

With `RUNNER_IMAGE=slim`, keep the `setup-*` steps (they download the exact version you ask for and
cache it in the runner). With `RUNNER_IMAGE=full`, the tools are already installed and the `setup-*`
steps are optional. Keeping them is still a good idea: the workflow then works on any runner.

Working mini projects for Python, Node.js and Go are in [`examples/`](../examples).

## Python

```yaml
name: CI
on: [push, pull_request]
jobs:
  test:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
    steps:
      - uses: actions/checkout@v7
      - uses: actions/setup-python@v7
        with:
          python-version: "3.12"
      - run: pip install -r requirements.txt
      - run: python -m pytest
```

With [uv](https://docs.astral.sh/uv/): replace the last three steps with
`- uses: astral-sh/setup-uv@v10.4.1` (it publishes exact tags only), `- run: uv sync --frozen`, `- run: uv run pytest`.

## Node.js (npm or pnpm)

```yaml
jobs:
  test:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
    steps:
      - uses: actions/checkout@v7
      - uses: pnpm/action-setup@v6        # skip this step for npm
      - uses: actions/setup-node@v7
        with:
          node-version: 24
          cache: pnpm                     # or: npm
      - run: pnpm install --frozen-lockfile   # npm: npm ci
      - run: pnpm test
```

## Go

```yaml
jobs:
  test:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
    steps:
      - uses: actions/checkout@v7
      - uses: actions/setup-go@v7
        with:
          go-version-file: go.mod
      - run: go vet ./...
      - run: go test ./...
```

## Java (Maven or Gradle)

```yaml
jobs:
  test:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
    steps:
      - uses: actions/checkout@v7
      - uses: actions/setup-java@v6
        with:
          distribution: temurin
          java-version: "21"
          cache: maven                    # or: gradle
      - run: mvn -B verify                # Gradle: ./gradlew build
```

## Rust

```yaml
jobs:
  test:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
    steps:
      - uses: actions/checkout@v7
      - run: rustup toolchain install stable --profile minimal --component clippy,rustfmt   # slim image: see note
      - run: cargo fmt --check
      - run: cargo clippy -- -D warnings
      - run: cargo test
```

The `full` image has Rust installed. On `slim`, install it first:
`curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal` and add `~/.cargo/bin` to `$GITHUB_PATH`,
or use a Rust setup action such as `dtolnay/rust-toolchain@stable`.

## .NET

```yaml
jobs:
  test:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
    steps:
      - uses: actions/checkout@v7
      - uses: actions/setup-dotnet@v6
        with:
          dotnet-version: "8.0.x"
      - run: dotnet test
```

## Projects that build Docker images

The runners can use your Docker (see [security.md](security.md)), so `docker build` and
`docker compose` work as on GitHub:

```yaml
jobs:
  image:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
    steps:
      - uses: actions/checkout@v7
      - run: docker build -t myapp:ci .
      - run: docker run --rm myapp:ci --version
```

`docker/setup-buildx-action` and `docker/build-push-action` also work.

## Databases with `services:`

Works unchanged; jobs reach the service on `127.0.0.1` and the mapped port:

```yaml
jobs:
  test:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
    services:
      postgres:
        image: postgres:17
        env:
          POSTGRES_PASSWORD: postgres
        ports:
          - 5432/tcp
        options: >-
          --health-cmd "pg_isready -U postgres" --health-interval 5s --health-retries 20
    steps:
      - uses: actions/checkout@v7
      - run: ./run-tests.sh
        env:
          DATABASE_URL: postgresql://postgres:postgres@127.0.0.1:${{ job.services.postgres.ports[5432] }}/postgres
```

## Jobs inside a container

```yaml
jobs:
  test:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-latest' }}
    container: python:3.13-slim
    steps:
      - uses: actions/checkout@v7
      - run: python --version
```

## Apple Silicon and other ARM machines

runnerbox on an ARM machine registers `ARM64` runners. Most projects do not care. If a job needs
x86 (for example it downloads an x86-only binary), send only that job to GitHub's runners with
`runs-on: ubuntu-latest`, or run a second runnerbox on an Intel/AMD machine and use the `X64` label.

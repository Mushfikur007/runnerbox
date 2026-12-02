# Security policy

## Reporting a vulnerability

Please do **not** open a public issue for security problems. Use GitHub's private reporting:
the repository's **Security** tab → **Report a vulnerability**. You will get an answer within a week.

## Supported versions

Only the latest release and the `slim` / `full` image tags get fixes.

## Using runnerbox safely

Self-hosted runners run the code in your workflows on your machine. Read
[docs/security.md](docs/security.md) before you start. The most important rule: never attach
runners to a public repository that runs workflows for pull requests from forks.

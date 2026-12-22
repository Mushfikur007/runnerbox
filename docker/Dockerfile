# syntax=docker/dockerfile:1
#
# runnerbox images
#   slim : official GitHub Actions runner + Docker CLI/Compose + common build tools + act
#   full : slim + Python 3.12, Node.js LTS (corepack/pnpm), Go, Java 21, Rust, .NET 8
#
# Build one:   docker build -f docker/Dockerfile --target slim -t runnerbox:slim .
# Versions are pinned below. Each download is checked against a SHA-256 checksum.

ARG RUNNER_IMAGE=ghcr.io/actions/actions-runner:2.338.2@sha256:6d0b2d80d80f143f77dcb676e50920100bbb547e39e883454d57f45ab8c31300

# ---------------------------------------------------------------------------
FROM ${RUNNER_IMAGE} AS slim

ARG TARGETARCH
ARG RUNNERBOX_VERSION=dev
# nektos/act (MIT) for offline mode
ARG ACT_VERSION=0.2.98
ARG ACT_SHA256_AMD64=d3344bd0810c04b000d2444030b08c90ab9fbf905bbe2c3e26298be00c620d65
ARG ACT_SHA256_ARM64=a30ba1a1582cb93810c77f743415cac33c16f60fc288116a8e0943144b6a6a4f
# Docker Compose v2 plugin (Apache-2.0); the base image already has the Docker CLI and buildx
ARG COMPOSE_VERSION=5.7.2
ARG COMPOSE_SHA256_AMD64=e14235d9c622c5bd57eb8adeed4a0f7308c7f3862e6812dd843f6fe27f1307cc
ARG COMPOSE_SHA256_ARM64=e3afd91588e494ff309fced4ad40c5fa93ababe54c1c2eeffe90865719d8d0db

USER root
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    RUNNERBOX_VERSION=${RUNNERBOX_VERSION} \
    ImageOS=ubuntu24 \
    RUNNER_TOOL_CACHE=/opt/hostedtoolcache \
    AGENT_TOOLSDIRECTORY=/opt/hostedtoolcache

# hadolint ignore=DL3008
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      bsdextrautils build-essential ca-certificates curl file git git-lfs gnupg jq less \
      lsb-release openssh-client python3 python3-dev python3-pip python3-venv \
      rsync tzdata unzip wget xz-utils zip zstd \
 && rm -rf /var/lib/apt/lists/*

RUN case "${TARGETARCH}" in \
      amd64) act_arch=x86_64; act_sum="${ACT_SHA256_AMD64}"; c_arch=x86_64;  c_sum="${COMPOSE_SHA256_AMD64}" ;; \
      arm64) act_arch=arm64;  act_sum="${ACT_SHA256_ARM64}"; c_arch=aarch64; c_sum="${COMPOSE_SHA256_ARM64}" ;; \
      *) echo "unsupported architecture: ${TARGETARCH}" >&2; exit 1 ;; \
    esac \
 && curl -fsSL -o /tmp/act.tgz "https://github.com/nektos/act/releases/download/v${ACT_VERSION}/act_Linux_${act_arch}.tar.gz" \
 && echo "${act_sum}  /tmp/act.tgz" | sha256sum -c - \
 && tar -xzf /tmp/act.tgz -C /usr/local/bin act \
 && rm /tmp/act.tgz \
 && mkdir -p /usr/local/lib/docker/cli-plugins \
 && curl -fsSL -o /usr/local/lib/docker/cli-plugins/docker-compose \
      "https://github.com/docker/compose/releases/download/v${COMPOSE_VERSION}/docker-compose-linux-${c_arch}" \
 && echo "${c_sum}  /usr/local/lib/docker/cli-plugins/docker-compose" | sha256sum -c - \
 && chmod 0755 /usr/local/lib/docker/cli-plugins/docker-compose \
 && act --version && docker compose version \
 && mkdir -p /opt/hostedtoolcache && chown runner:runner /opt/hostedtoolcache \
 && chmod 0755 /home/runner \
 && git config --system --add safe.directory '*'

# The runner program's own files; the entrypoint copies only these (HOME also collects job caches).
RUN mkdir -p /usr/local/share/runnerbox && ls -A /home/runner > /usr/local/share/runnerbox/runner-files

COPY --chmod=0755 docker/entrypoint.sh /usr/local/bin/runnerbox-entrypoint

LABEL org.opencontainers.image.title="runnerbox" \
      org.opencontainers.image.description="Free CI for any project: GitHub Actions runners and offline workflow runs in your own Docker" \
      org.opencontainers.image.source="https://github.com/Mushfikur007/runnerbox" \
      org.opencontainers.image.licenses="MIT"

# The entrypoint starts as root only to give the runner user access to the Docker
# socket, then runs the GitHub runner as the unprivileged "runner" user.
WORKDIR /home/runner
ENTRYPOINT ["/usr/local/bin/runnerbox-entrypoint"]
CMD ["run"]

# ---------------------------------------------------------------------------
FROM slim AS full
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG TARGETARCH
ARG NODE_VERSION=26.13.1
ARG NODE_SHA256_AMD64=5c063e46bab0fbc1c17cc445d7ff129cbdcd0471be6ed83b6ab864f8143bc864
ARG NODE_SHA256_ARM64=89e1853138db51e8b82d3e98ba9c0d3f2956a28e5e55ea1b7e12d25aae92d5dd
ARG COREPACK_VERSION=0.36.0
ARG GO_VERSION=1.27.4
ARG GO_SHA256_AMD64=7226736c2339719cda28fbf3a54d71aa63bcefe376e98cef00034268dab24840
ARG GO_SHA256_ARM64=3392582988a273a87ab5043ee1b2c9c17a2c3c00580bf9326c47a2e0aaaeac92
ARG RUSTUP_VERSION=1.29.3
ARG RUSTUP_SHA256_AMD64=b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55
ARG RUSTUP_SHA256_ARM64=9f608c142e0e38a78957d0661ba1dfaf0b6fb37184cfaa4b9a0aa57af6184282

ENV GOROOT=/usr/local/go \
    GOPATH=/home/runner/go \
    RUSTUP_HOME=/usr/local/rustup \
    CARGO_HOME=/usr/local/cargo \
    JAVA_HOME=/usr/lib/jvm/java-21-openjdk-${TARGETARCH} \
    DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_NOLOGO=1 \
    COREPACK_ENABLE_DOWNLOAD_PROMPT=0
ENV PATH=/usr/local/cargo/bin:/usr/local/go/bin:/home/runner/go/bin:${PATH}

# Python 3.12 is the Ubuntu 24.04 system Python; add pipx. Java 21 + Maven, .NET 8 SDK from Ubuntu.
# hadolint ignore=DL3008
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      dotnet-sdk-8.0 maven openjdk-21-jdk-headless pipx \
 && rm -rf /var/lib/apt/lists/*

RUN case "${TARGETARCH}" in \
      amd64) n_arch=x64;   n_sum="${NODE_SHA256_AMD64}"; g_sum="${GO_SHA256_AMD64}"; r_tgt=x86_64-unknown-linux-gnu;  r_sum="${RUSTUP_SHA256_AMD64}" ;; \
      arm64) n_arch=arm64; n_sum="${NODE_SHA256_ARM64}"; g_sum="${GO_SHA256_ARM64}"; r_tgt=aarch64-unknown-linux-gnu; r_sum="${RUSTUP_SHA256_ARM64}" ;; \
      *) echo "unsupported architecture: ${TARGETARCH}" >&2; exit 1 ;; \
    esac \
 # Node.js LTS + corepack (pnpm, yarn)
 && curl -fsSL -o /tmp/node.txz "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${n_arch}.tar.xz" \
 && echo "${n_sum}  /tmp/node.txz" | sha256sum -c - \
 && tar -xJf /tmp/node.txz -C /usr/local --strip-components=1 --exclude='*.md' --exclude=LICENSE \
 && rm /tmp/node.txz \
 && npm install -g "corepack@${COREPACK_VERSION}" \
 && corepack enable \
 # Go
 && curl -fsSL -o /tmp/go.tgz "https://go.dev/dl/go${GO_VERSION}.linux-${TARGETARCH}.tar.gz" \
 && echo "${g_sum}  /tmp/go.tgz" | sha256sum -c - \
 && tar -xzf /tmp/go.tgz -C /usr/local \
 && rm /tmp/go.tgz \
 # Rust (stable, minimal profile + clippy and rustfmt)
 && curl -fsSL -o /tmp/rustup-init "https://static.rust-lang.org/rustup/archive/${RUSTUP_VERSION}/${r_tgt}/rustup-init" \
 && echo "${r_sum}  /tmp/rustup-init" | sha256sum -c - \
 && chmod +x /tmp/rustup-init \
 && /tmp/rustup-init -y --no-modify-path --profile minimal --default-toolchain stable --component clippy,rustfmt \
 && rm /tmp/rustup-init \
 && chown -R runner:runner /usr/local/rustup /usr/local/cargo \
 && node --version && pnpm --version && go version && cargo --version && java -version && dotnet --version && python3 --version

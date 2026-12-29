# TRIDE

**Have you TRIDE it?**


Tailscale-based Remote IDE

An SSH-accessible Ubuntu dev container behind a Tailscale sidecar, bind-mounting
your real home directory paths so tooling inside sees the same layout as the
host. Ships Java (SDKMAN), Node, the Docker CLI, `gh`, Chromium and Claude Code.

The heavy image is built once by CI and published to Docker Hub, so setting up a
new host is one command instead of a ~20 minute local build.

## Quick start

```bash
mkdir -p ~/devcontainer && cd ~/devcontainer
docker run --rm -e SETUP=true bbartolome/tride | bash
```

That prints a bootstrap script and pipes it to your shell. The script extracts
the installer files into the current directory and starts a wizard.

> Use `docker run --rm`, not `docker exec`, and do not add `-t`. `docker exec`
> attaches to an already-running container, and a TTY would corrupt the pipe.

The wizard asks for:

| Prompt | Default | Goes to |
| --- | --- | --- |
| Username inside the container | your host username | `.env` |
| Parent directory for its home | `dirname $HOME` (`/Users` on macOS) | `.env` |
| Tailscale hostname | `tride` | `.env` |
| Local loopback SSH port | `2222` | `.env` |
| Base image | `bbartolome/tride:latest` | `.env` |
| SSH key to authorize | pick from `~/.ssh/*.pub`, or generate one | `~/.ssh/authorized_keys` |
| Account password | blank (account stays locked) | `.sudopass` (mode 0600) |
| Tailscale auth key | — | `.secret` (mode 0600) |

It then creates any missing bind-mount sources, writes `.env` and `.secret`, and
runs `docker compose build && docker compose up -d`. Re-running it is safe: your
previous answers become the defaults, and it will not duplicate a key or an
`~/.ssh/config` entry.


## Connecting

```bash
ssh tride                         # via Tailscale, if the wizard added the config entry
ssh -p 2222 <user>@127.0.0.1      # loopback fallback when the tailnet is down
```

SSH authentication is **key-only** — password login over SSH is disabled and
cannot be enabled by setting an account password.

The account password the wizard asks for is for `sudo` prompts and `su` inside
the container. `sudo` itself remains `NOPASSWD`, so it will not prompt; the
password matters for anything else that authenticates the account. Leaving the
prompt blank keeps the account locked, which is a valid setup.

The password reaches the container through `.sudopass`, bind-mounted at
`/run/devcontainer/sudopass`. On the first start `cmd.sh` applies it and then
truncates that file in place, so the plaintext does not linger on the host.

> Because the file is cleared after use, the password does **not** survive the
> container being *recreated* (an image update, `up --force-recreate`) — a plain
> restart is fine. Re-run `./wizard.sh` to set it again.

## How it fits together

The published image is deliberately user-agnostic — it cannot know your username
or where your home lives, so those cannot be baked in upstream.

```
bbartolome/tride                 published by CI, all the slow tooling
        │
        └── installer/Dockerfile local, thin, seconds to build
                                 adds your user, home path, sudoers, .bashrc
```

The same image also carries its own installer under `/opt/installer` and hands it
out when run with `SETUP=true`, which is what makes the one-liner work.

Because the installer payload is copied into the image at build time, changes to `src/installer/**` only reach users after the image is republished.

> **Migrated from `bbartolome/devcontainer`:** the published image is now
> `bbartolome/tride`. If your `.env` still pins the old
> `bbartolome/devcontainer` name, you're pulling a repository that no longer
> receives updates. Re-run `./wizard.sh` (it will offer the new default), or
> edit `BASE_IMAGE` in `.env` by hand and run `docker compose up -d`.

## opencode

tride runs `opencode serve --hostname 0.0.0.0 --port 4096`. Open it at `http://tride/` over Tailscale (use your own Tailscale hostname if you changed it). The `ts-serve` config in `docker-compose.yml` forwards tailnet port 80 to 4096, and needs Docker Compose 2.23.1 or later; `http://tride:4096/` also works. MagicDNS must be on, so `tride` resolves. Keep Tailscale Funnel off, because Funnel would expose this server to the internet.

To set a password, put `OPENCODE_SERVER_PASSWORD` in `.env`, using letters and digits only. If it is unset, opencode's default applies. After you change the password, run `docker compose up -d`, not `docker compose restart`, because editing `.env` does not change a running container.

The log is `/tmp/opencode-serve.log` inside the container, and the SSH user can read it. /tmp is a volume, so the log persists across restarts and recreates; delete the file to start a fresh log.

Any device on your tailnet can reach this server.

## Repo layout

```
Dockerfile                     the published base image
src/cmd.sh                     entrypoint: SETUP dispatch, key install, then sshd
src/setup.sh                   emits the host bootstrap script
src/installer/Dockerfile       thin per-user layer over the base
src/installer/docker-compose.yml
src/installer/wizard.sh        host-side setup wizard
.dockerignore                  keeps build artifacts out of the build context
.github/workflows/publish.yml  native arm64 + amd64 build, manifest merge, smoke test
```

## Publishing

CI builds each architecture natively (`ubuntu-24.04` and `ubuntu-24.04-arm`),
pushes each by digest, then merges one multi-arch manifest. It runs on pushes to
`main`, on `v*` tags, and on demand.

Two repository secrets are required:

| Secret | Value |
| --- | --- |
| `DOCKERHUB_USERNAME` | your Docker Hub username |
| `DOCKERHUB_TOKEN` | a Docker Hub access token with Read/Write |

Tags published: `latest` on `main`, `sha-<short>` on every build, and semver
tags (`1.2.3`, `1.2`) for `v*` tags.

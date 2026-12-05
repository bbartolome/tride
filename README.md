# TRIDE

**Have you TRIDE it?**

<p align="center"><img src="docs/tride-webui-mobile.gif" alt="TRIDE web UI on a phone: repo list, changes, diff, log, branch menu, browse" width="300"></p>

Tailscale-based Remote IDE

An SSH-accessible Ubuntu dev container behind a Tailscale sidecar, bind-mounting
your real home directory paths so tooling inside sees the same layout as the
host. Ships Java (SDKMAN), Node, the Docker CLI, `gh`, Chromium, Claude Code
and opencode.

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
| Enable the web UI? | `Y` | `.env` (`WEBUI_ENABLED`) |
| Admin logins (comma-separated Tailscale logins) | auto-filled from `tailscale status --json` when that's available on the host, otherwise blank | `.env` (`WEBUI_ADMIN_LOGINS`) |
| Require Tailscale identity/allowlist auth for the web UI? | `N` (auth disabled) | `.env` (`WEBUI_REQUIRE_AUTH`) |
| Enable opencode? | `N` | `.env` (`OPENCODE_ENABLED`) |
| Port opencode listens on (only if enabled) | `80` | `.env` (`OPENCODE_PORT`) |
| opencode password (only if enabled) | none — required, minimum 12 characters | `.opencodepass` (mode 0600) |

It then creates any missing bind-mount sources, writes `.env`, `.secret`,
`.sudopass` and `.opencodepass`, and
runs `docker compose build && docker compose up -d`. Re-running it is safe: your
previous answers become the defaults, and it will not duplicate a key or an
`~/.ssh/config` entry.

The web UI's port (`WEBUI_PORT`, default `8088`) isn't part of the prompt flow —
it defaults to `8088` and only changes if you edit `.env` by hand and re-run
`docker compose up -d`.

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

## Web UI

If the wizard enabled it, the web UI is at **`http://tride/tride/`** — plain
HTTP on port 80, not HTTPS. The `/tride/` path is part of the address: the root
of the hostname belongs to [opencode](#opencode) when that is enabled, and
serves nothing when it is not. That's deliberate: Tailscale only issues a certificate for
the full `tride.<tailnet>.ts.net` name, so `https://tride` would always throw a
name-mismatch warning. Traffic inside the tailnet is already WireGuard-encrypted,
so plain HTTP there isn't the exposure it looks like from the outside.

**Prerequisite:** MagicDNS must be enabled in your tailnet's admin console so
`tride` resolves at all. You do not need to set up HTTPS certificates for
this — the UI is served over HTTP.

**Auth model:** by default (`WEBUI_REQUIRE_AUTH` unset or `false`), the web UI
enforces **no identity check at all** — anything that can reach
`http://tride/tride/` over the tailnet gets in with the admin role, no login, no allowlist. This
matches the "no ports, no auth, just the tailnet" deployment this stack is
built for, but it means the tailnet itself is the entire boundary: every
tailnet peer is trusted as a full admin of this container's web UI, including
`/tride/admin/users`.

Set `WEBUI_REQUIRE_AUTH=true` in `.env` (then `docker compose up -d`) to
restore the stricter model: Tailscale injects an identity header on every
request, and the UI checks the login against an allowlist.
`WEBUI_ADMIN_LOGINS` seeds admins who can never be removed or demoted through
the UI itself — that's the lockout guard — and admins manage everyone else at
`/tride/admin/users`. There is deliberately **no read-only role** even in this
mode: anyone who can open a terminal can already do anything (run arbitrary
commands, read any file), so a read-only tier would be security theatre, not
a real restriction.

**What it does:** browse `~/workspace`, see changed files and diffs, stage,
unstage, discard and commit, stash and pop, switch and create branches, fetch,
pull and push, and open real terminals.

**What it deliberately does not do:** merge, rebase, cherry-pick and conflict
resolution are not exposed in the UI. Every repo page has an "Open terminal
here" button — that's the intended way to do anything the UI doesn't cover, not
a gap to route around.

### Terminals

Terminals are backed by tmux on a private socket (`webui`), so browser sessions
never collide with any tmux you run yourself over SSH. Sessions survive a
dropped connection, a phone locking, and a restart of the web UI process
itself.

Escape hatch if the browser is unavailable:

```bash
ssh tride
tmux -L webui attach -t <id>
```

`/tmp` is a Docker `VOLUME`, which means tmux's session state (and anything
else under `/tmp`) survives a plain `restart` but **not**
`docker compose up --force-recreate` — worth knowing before that wipes out a
long-running build you were watching in a terminal tab.

Launching Claude Code from a repo page runs `claude --remote-control` in its
own tmux session. A second launch from the same repo attaches to that existing
session instead of starting a second Claude against one working tree.

## opencode

Off by default. If the wizard enabled it, `opencode serve` runs next to the
web UI and is at **`http://tride/`** — the root of the same hostname. Log in
with the user name `opencode` and the password you gave the wizard.

Tailscale Serve routes by path: `/tride` and everything under it goes to the
web UI, everything else goes to opencode.

| `WEBUI_ENABLED` | `OPENCODE_ENABLED` | `http://tride/tride/` | `http://tride/` |
| --- | --- | --- | --- |
| `true` | `true` | web UI | opencode |
| `true` | `false` (default) | web UI | not served |
| `false` | `true` | not served | opencode |
| `false` | `false` | not served | not served |

opencode starts in `~/workspace`, as the container user, and listens on port
`80` inside the container (`OPENCODE_PORT` in `.env`).

**The password** lives in `.opencodepass` in the install folder (mode 0600),
never in `.env`. It is bind-mounted read-only into the container; at every
start `cmd.sh` copies it into the `webui-state` volume (mode 600, owned by the
container user) and the launcher hands it to opencode as an environment
variable. Unlike `.sudopass` the host file is **not** cleared after use —
every container start needs it — so it keeps the plaintext for as long as
opencode is enabled.

opencode **never starts without a password**. If `.opencodepass` is missing,
empty, whitespace-only or unreadable, opencode stays down, `http://tride/`
shows a Tailscale Serve error page, and the reason is in `docker logs tride`.
The web UI is not affected; it does not use this password.

To change the password, re-run `./wizard.sh` and answer `n` to "Keep the
existing opencode password?" — when it starts the stack it also recreates the
container for you. If you edit
`.opencodepass` by hand instead (first line only), apply it with:

```bash
docker compose up -d --force-recreate tride
```

A plain `docker compose up -d` is **not** enough: it leaves a container alone
when nothing in its configuration changed, and the password is only read when
the container starts.

**Session data** is kept in two named volumes, `opencode-data`
(`~/.local/share/opencode`: session database, snapshots, logs) and
`opencode-state` (`~/.local/state/opencode`). They survive
`docker compose up -d --force-recreate`; `docker compose down -v` deletes them.
opencode's config is in `~/.config/opencode`, which is your host's `~/.config`
through the bind mount — opencode can change files there that you also use on
the host. `~/.cache/opencode` is in no volume and is lost when the container
is recreated.

Read the opencode part of the [security note](#security-note) before you
enable it.

## Upgrading

The `wizard.sh`, `docker-compose.yml` and `Dockerfile` in your install folder
are copies taken from the image at the time of the last install. Pulling a new
image does not update them, and running `./wizard.sh` again runs the **old**
wizard. To upgrade:

```bash
cd ~/devcontainer
docker run --rm -e SETUP=true bbartolome/tride | bash   # 1. new installer files, then the new wizard
docker compose up -d                                   # 2. if you skipped the wizard's "start now"
```

The bootstrap asks before it overwrites the installer files and then starts the
new wizard, which also creates `.opencodepass`. Your `.env` answers are kept as
defaults. If the bootstrap had no terminal, run `./wizard.sh` yourself before
`docker compose up -d`.

> **The web UI moved from `http://tride/` to `http://tride/tride/`.** A new
> image running with the **old** `docker-compose.yml` still sends `/` to the
> web UI's port, which now serves only `/tride` — so every page returns 404
> until you re-run the bootstrap as above. Old bookmarks and an installed
> home-screen app need the new address.

> If the stack was ever started with the new compose file before the new
> wizard ran, Docker created `.opencodepass` as an empty **directory**. The
> wizard removes it and writes the file; opencode does not start while the
> directory is there.

## Security note

With `WEBUI_REQUIRE_AUTH` at its default (unset/`false`), there is no identity
boundary at all: **any tailnet peer** that can resolve `tride` is treated as a
full admin of the web UI — the same access level as someone with a shell in
the container. Only put this in front of a tailnet you fully trust. Set
`WEBUI_REQUIRE_AUTH=true` if you want the UI gated by the Tailscale identity
header instead.

Even with `WEBUI_REQUIRE_AUTH=true`, the identity check only guards against
**tailnet peers** — it does nothing against anything already running inside
the container. Anyone with a shell there can `curl 127.0.0.1:8088` with a
forged identity header and get in as anyone. Given that the Docker socket is
already bind-mounted into the container, this doesn't grant an attacker
anything they didn't already have — but it's worth knowing where the boundary
actually is.

### opencode

Enabling opencode adds a second way in, with different rules:

- **The password is its only protection.** opencode binds `0.0.0.0:80`, so it
  is reachable on **every interface** of the container's network namespace —
  through Tailscale Serve at `/`, by every process in the container, and
  possibly by tailnet peers directly, without Serve in between. Nothing but
  the password stands in front of it on any of those paths. No web port is
  published to the host.
- **The Tailscale allowlist does not apply to it.** `WEBUI_REQUIRE_AUTH` and
  `WEBUI_ADMIN_LOGINS` cover `/tride` only; opencode cannot read the Tailscale
  identity. Anyone who has the one shared password gets in, whoever they are.
  The two logins are independent: Tailscale identity for `/tride`, the password
  for `/`.
- **The password guards root-equivalent access.** opencode offers terminals
  and file access as the container user, who has `NOPASSWD` sudo and the host's
  Docker socket. Treat the password like a root password for the container and
  the Docker host.
- **One origin for both apps.** `http://tride` is a single browser origin for
  `/` and `/tride`. A script running in an opencode page can call the web UI's
  API as you (as an admin, with `WEBUI_REQUIRE_AUTH=false`), and a script in
  the web UI can call opencode with the credentials your browser cached. How
  opencode treats requests started by a foreign web page is not verified.
- **The password is visible inside the container.** Anyone with a shell as
  the container user can read the copy in the state volume
  (`/var/lib/devcontainer-webui/opencode.pass`, mode 600, owned by that user)
  and the environment of the opencode process; commands that opencode itself
  runs may inherit the variable, so an agent command such as `env` can print
  it. This adds no privilege beyond what the Docker socket and `NOPASSWD` sudo
  already give that user.
- **Whatever listens on the opencode port is served at `/`.** Serve forwards
  to the port without checking what answers there.
- A provider key you export in `~/.bashrc.ext` reaches the interactive shells
  that opencode opens.
- The image installs the **latest** opencode release at build time, unpinned,
  so its behaviour can change from one image to the next.

Related: **never enable Tailscale Funnel** for this hostname, regardless of
`WEBUI_REQUIRE_AUTH`. Funnel traffic carries no identity headers at all, so
turning it on exposes the UI to the entire internet — with `WEBUI_REQUIRE_AUTH`
disabled that means an anonymous admin shell open to the internet; even with
it enabled, Funnel strips the only signal the allowlist check relies on. With
opencode enabled, Funnel would also put its password prompt on the internet.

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

Because the installer payload is copied into the image at build time, changes to
`src/installer/**` only reach users after CI republishes the image. The same is
true of `src/webui/**`: the web UI is built and baked into the base image, not
pulled in at container start, so a code change there needs a republish too.

> **Migrated from `bbartolome/devcontainer`:** the published image is now
> `bbartolome/tride`. If your `.env` still pins the old
> `bbartolome/devcontainer` name, you're pulling a repository that no longer
> receives updates. Re-run `./wizard.sh` (it will offer the new default), or
> edit `BASE_IMAGE` in `.env` by hand and run `docker compose up -d`.

## Repo layout

```
Dockerfile                     the published base image
src/cmd.sh                     entrypoint: SETUP dispatch, key install, opencode, web UI, then sshd
src/setup.sh                   emits the host bootstrap script
src/webui/api                  NestJS backend for the web UI
src/webui/web                  Angular frontend for the web UI
src/webui-run.sh               supervisor that keeps the web UI alive alongside sshd
src/opencode-run.sh            supervisor that keeps `opencode serve` alive, when enabled
src/webui-tmux.conf            tmux config for the web UI's terminal sessions
src/installer/Dockerfile       thin per-user layer over the base
src/installer/docker-compose.yml
src/installer/wizard.sh        host-side setup wizard
.dockerignore                  keeps webui build artifacts out of the build context
.github/workflows/ci.yml       lint/build/test on src/webui/** (api + web)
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

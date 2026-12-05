# Migration study: run `opencode serve` next to the Node.js web UI (option 5)

Date: 2026-12-04. Status: plan, no code changed. Revision 15 (user decisions recorded).

Revision 15 records user decisions on Revision 14 and was not dry-run again. It also records the opencode data volumes (D-V).

Evidence labels:

- VERIFIED: a reader read the cited repository file, or ran the cited read-only command, and the claim holds.
- REPO-VERIFIABLE: a command in section 8 checks the claim (A9 to A16). The label is used only where such a command exists.
- SOURCE: observed in the opencode npm package or source (tag v2.4.4) by a discovery agent. Nobody re-read it. It applies to opencode only.
- REPORTED: stated in public Tailscale material (blog, GitHub issue 6571, a third-party guide). Nobody tested it.
- INFERRED: expected behavior that nobody ran.
- UNVERIFIABLE-HERE: needs a built image, a browser, or a tailnet node.
- DEFAULT: a choice this document proposes. The user has not decided it.
- DECIDED: a choice the user made.

Option numbers: 1 direct swap, 2 swap plus new front end, 3 second port with own Serve entry, 4 install only, 5 one hostname with two backends by path. Check ids: A (current state), T (test first), B (static, after the change), R (runtime, in a container). Step ids: S1 to S12 (section 7). Question numbers: section 9.

## 0. Decisions already made by the user

- D-A (DECIDED). The Node app itself serves everything under `/tride` (pages, API, WebSocket). Serve forwards `/tride` with the prefix kept. The URL move for every install is accepted. Old bookmarks and the installed PWA do not matter.
- D-B (DECIDED). The installer wizard asks for the opencode password. There is no generated password. Details: section 4.6.
- D-C (REVERSED by the user in Revision 11). The Tride web UI no longer shares a Basic login with opencode. It keeps the auth it has today and ignores Basic credentials (section 4.4). Revisions 4 to 10 had planned a Node-side Basic gate.
- D-D (DECIDED). Use the latest `@opencode/cli` from npm. `npm view @opencode/cli version` returned `2.4.4` on 2026-12-04 (VERIFIED; dist-tag latest). Dockerfile:75 already installs the latest at build time. This plan keeps line 75 unpinned, so each image build takes the latest version. This machine has 2.0.26, so local checks are on a different version.
- D-E (DECIDED). Keep the CI pipeline as it is. The gap that CI does not gate the change before `latest` is published is tracked in a GitHub issue. S10 stays minimal.
- D-F (DECIDED, stated by the user). The default opencode Basic user name is `opencode`. Test T2 still confirms it on the installed version, because the image runs the latest npm release and a release can change it.
- D-G (DECIDED). Shared origin: ACCEPTED. Opencode pages and the Tride API share one origin, and the user accepts that risk. Opencode stays on the same hostname.
- D-H (DECIDED). Allowlist scope: ACCEPTED. Any holder of the opencode password reaches opencode at `/`. The Tailscale allowlist covers only `/tride`.
- D-I (DECIDED). Password storage: ACCEPTED. The 0600 host file `.opencodepass` is the storage (section 4.6).
- D-J (DECIDED). Upgrade path: ACCEPTED. An existing install must re-run the bootstrap, then the new wizard (S11). The failure mode is accepted: a new image with the OLD compose file sends `/` to Node, which serves only `/tride`, so the UI returns 404 until the bootstrap is re-run. The README step stays.
- D-K (DECIDED). Existing e2e specs: yes. They call `configureApp` and use the `/tride` prefix (S2, check B27). `/healthz` stays at the raw root.
- D-L (DECIDED, amended by D-T). Serve stays in front of both backends (the user chose "Option A"). Opencode listens on `0.0.0.0:80` (D-T). Serve forwards `/` to `http://127.0.0.1:80` and `/tride` to `http://127.0.0.1:${WEBUI_PORT}/tride`. The `/tride` routing and the Tailscale identity headers still need Serve. The port-80 bind was first rejected. The user then CHOSE it (D-T). The rejection reasons became UNVERIFIED risks, listed as V3 to V6 in section 8.2 "Verify after build": (a) a clash with Serve on port 80, (b) a privileged port for the service user, (c) opencode may win port 80 on the tailnet address and starve `/tride`, (d) exposure on every interface.
- D-M (REVERSED by the user in Revision 15). The `--cors` flag is not used (D-S).
- D-N (DECIDED). The opencode working directory is D1, the workspace `${HOST_HOME_DIR}/${SSH_USER}/workspace` (section 2).
- D-O (DECIDED). The user accepts the shell-equivalent access behind one shared opencode password (opencode runs as a user with NOPASSWD sudo and the Docker socket).
- D-P (DECIDED). The user accepts two independent logins on one hostname: Tailscale identity for `/tride` (with the default `WEBUI_REQUIRE_AUTH=false`, every tailnet peer is admin with no login) and one shared password for `/`.
- D-Q (DECIDED). Password policy is the DEFAULT: minimum 12 characters; required when opencode is on; not asked when opencode is off (section 4.6).
- D-R (DECIDED). The R-ENV risk is accepted with no mitigation: children of opencode may inherit `OPENCODE_SERVER_PASSWORD`, and any process of the service user can read the opencode process environment (section 4.6; checks R14b and R14c only record the result).
- D-S (DECIDED). Drop `--cors`; the port change (D-T) replaces it. The launcher passes no CORS flag. `TS_HOSTNAME` is not passed to the `tride` service, and the opencode env file has no CORS value. Whether opencode then accepts browser requests from `http://<TS_HOSTNAME>` is unknown (section 8.2, item V1).
- D-T (DECIDED). Opencode binds `--hostname 0.0.0.0` on port 80. `OPENCODE_PORT` defaults to `80` everywhere (launcher, env file, compose, wizard, checks). The purpose: the browser origin is `http://<TS_HOSTNAME>` (port 80), and opencode then listens on the same port. If opencode compares the origin or host with its own address, the two would match without `--cors`. Whether opencode makes that comparison is UNKNOWN (V1). Serve stays in front: `/` goes to `http://127.0.0.1:80`, `/tride` goes to `http://127.0.0.1:${WEBUI_PORT}/tride`. The consequences are in section 1 and V3 to V6.
- D-U (DECIDED). The user waived every blocking item. Implementation proceeds without waiting for T1, T2, T3, T6, B14 or a review of the draft code. The T6 fallback question is waived. The tests stay in section 8.2 "Verify after build", as checks to run after the build, not as gates.
- D-V (DECIDED). Add named volumes for opencode session data (section 7, S8): `opencode-data` at `${HOST_HOME_DIR}/${SSH_USER}/.local/share/opencode`. DEFAULT, not yet decided by the user: a second named volume `opencode-state` at `.../.local/state/opencode`. `~/.cache/opencode` stays unmounted (cache). `~/.config/opencode` is already inside the `~/.config` bind mount.

## 1. Summary and status

Status: approved for implementation by the user; runtime behaviour unverified (D-U). Option 5 is the primary plan. The direct swap (option 1) stays BLOCKED. Option 5 does not use it.

The design:

1. `cmd.sh` starts `opencode serve` first, then the web UI.
2. The Node app serves the Tride web UI (pages, API, WebSocket) under `/tride`. Tailscale Serve mounts `/tride` on the Node port and `/` on the opencode port.
3. The two backends have independent logins. `/tride` uses the Tailscale identity as today. `/` uses one shared opencode password: user `opencode` and the password the operator typed in the wizard.
4. Nothing is removed from the Node API. It gains only a path prefix and a `/tride` redirect. No behaviour change in src/webui/api/src/auth (S2 edits one comment there), and the Node app ignores the `Authorization` header (section 4.4).

Why the direct-swap blockers do not apply: the Angular front end keeps its backend. The 14 git write methods (check A12), the allowlist, Tailscale identity, `/healthz`, and the tmux terminal protocol stay in the Node API.

Unverified items (the user waived them as gates, D-U; each is a check in section 8.2 "Verify after build"):

1. T1 (Serve path routing), T2 (opencode login over plain HTTP, the password variable, the user name, and the `Host` header, T2b), T3 (flags on the latest version), T6 (a foreign `Origin` is rejected by opencode).
2. B14 (the launcher path and the native or script form of the binary, N1).
3. The S7 and S9 draft code is untested and not reviewed. Check B1 and the other static checks still run after the build.
4. V1: whether opencode compares the browser `Origin` with its own listen address and port (section 8.2).
5. V2: the opencode data paths are VERIFIED on 2.0.26 only. V3 to V6: the port-80 risks (clash with Serve, privileged port, opencode winning port 80 so `/tride` is unreachable, exposure). All in section 8.2.
6. The Node API change in S2 and the e2e spec updates (D-K) have no test run yet (B12, B27).

If T6 fails after the build, the risk below applies, and the user decides what to do then.

What option 5 costs:

- The Tride UI moves from `/` to `/tride/` on every install (DECIDED).
- A small Node API change (S2: prefix and redirect). Every e2e spec file gets a `configureApp` call and prefixed URLs (D-K). One new e2e spec and four CI probes need edits (S10).
- Serve behavior is REPORTED only (T1). Opencode may not accept a login over plain HTTP (T2).

Security consequences (all ACCEPTED by the user: D-G, D-H, D-O, D-P, D-R):

- Direct exposure of opencode (D-T). Opencode binds `0.0.0.0:80`, so it is reachable on every interface of the shared network namespace, not only through Serve. That includes `http://<tailnet name>` on port 80 with no path routing, if opencode, not Serve, answers there. The password is the only protection on that path. The Tailscale allowlist does not apply. No web port is published to the host (src/installer/docker-compose.yml:52-53 publishes only SSH, on `127.0.0.1`), but every tailnet peer, and every process in the container, can reach the port.
- Port 80 risks (UNVERIFIED, V3 to V6). Main failure mode: if Serve does not intercept port 80 and opencode wins it on the tailnet address, tailnet clients reach opencode directly, `/tride` is never routed to Node, and the web UI is unreachable. Port 80 has two other users in the repo (git grep): the Serve mounts at src/installer/docker-compose.yml:44 (`--http=80`) and the README (README.md:79-80, web UI at `http://tride` on port 80).

- Two independent login systems share one hostname. The allowlist scope is ACCEPTED (D-H), and so are the two logins (D-P).
  - `/tride` (Tride UI): Tailscale identity, unchanged. With `WEBUI_REQUIRE_AUTH=false` (the default: src/installer/wizard.sh:270 and 275 set it, line 276 prints the warning, and .github/workflows/publish.yml:277 passes it; VERIFIED), no login happens and every tailnet peer is admin. With `true`, the allowlist and roles apply.
  - `/` (opencode): one shared opencode password (user `opencode`). Anyone who has it reaches opencode, whatever the allowlist says, because opencode cannot read the Tailscale identity. The user accepted this (D-H).
- opencode has terminal, file, and session endpoints (SOURCE). They give shell-equivalent access as the service user. That user has NOPASSWD sudo (src/installer/Dockerfile:44, VERIFIED), and the host Docker socket is mounted (src/installer/docker-compose.yml:92, VERIFIED). So the opencode password protects root-equivalent control of the container and the host. (The Tride UI terminals give the same privileges to any tailnet peer when `WEBUI_REQUIRE_AUTH=false`, with no password.) A leak of the opencode password opens opencode.
- Same origin, both directions (ACCEPTED by the user, D-G). `http://<host>` is one browser origin for `/` and `/tride`. A script that runs in a page from one backend can call the other backend's API with the browser's ambient credentials.
  - Opencode to Tride: a script in an opencode page has `Origin` equal to `http://<Host>` and can set `X-Webui-Request: 1`, so it passes the Node `SameOriginGuard` (src/webui/api/src/auth/same-origin.guard.ts:29-44, VERIFIED by reading). It then acts as the Tailscale identity of the browser (admin when `WEBUI_REQUIRE_AUTH=false`). This follows from one hostname. Code cannot fix it. The user accepted this risk and keeps opencode on the same hostname (D-G). A different port would be a different origin (INFERRED), which was considered and not chosen.
  - Tride to opencode: a script in the Tride UI can call opencode with the cached opencode credentials.
- Cross-origin risk from a foreign page. A browser attaches cached Basic credentials, or a session cookie, to requests that another web page starts, including WebSocket handshakes. The Node WebSocket checks `Origin` (terminal.ws.ts:221-225, VERIFIED). Nothing is known about opencode's `Origin` or CSRF handling (SOURCE lists a `--cors` flag; it is not used, D-S). Test T6 checks this after the build (waived as a gate, D-U). If T6 fails, opencode at `/` on the same hostname is exposed to this risk. Fallback: option 4. Option 3 (another port) does not remove this risk (INFERRED).
- Provider keys. A key that the host user exports in `.bashrc.ext` probably reaches the interactive shells that opencode opens (INFERRED; section 4.8, question 2).
- Host config write. opencode writes into the host's `~/.config` through the bind mount (src/installer/docker-compose.yml:88). It can change files there that the host user also uses.
- Port squatting. Serve forwards `/` to whatever listens on `OPENCODE_PORT` and does not check what it is. Any process that the user starts on that port in the shared network namespace is served at `/` with no check.
- Fail-closed rule (opencode only). Opencode must never start without a non-empty, non-whitespace password. `start_opencode` checks this itself (S7), and the launcher checks it again (S5). Any failure, such as a missing, empty, whitespace-only, or unreadable host file, or a failed copy, leaves opencode stopped with a message on stderr. The web UI starts whether or not the opencode password is valid, because its auth no longer depends on it. Checks B23, R16 and R17 test this.
- Test and draft-code rule. Run the draft code and all T and R checks only on a disposable host or container. Never run draft `cmd.sh` functions in a running tride container: they write the state volume and `/run/devcontainer`.
- CI limit. With the pipeline kept as it is (D-E), shell, compose and installer changes ship with no gate before `latest` is published. This is tracked in GitHub issue 1 on bbartolome/tride. Also, a new opencode release can change the user name or the password variable, and no CI run repeats T2.
- The password reaches the opencode process as an environment variable. Children of opencode (its terminals, agent commands) may inherit it (section 4.6, risk R-ENV).

## 2. Premise check: which working directory

Claim: "the image WORKDIR".

- Dockerfile:1 is `FROM ubuntu:noble AS base`. Dockerfile:19 is `WORKDIR /root` (VERIFIED).
- Dockerfile:136 is `FROM base AS final` and sets no WORKDIR (VERIFIED).
- src/installer/Dockerfile:7 is `FROM ${BASE_IMAGE}`. `grep -n WORKDIR src/installer/Dockerfile` prints nothing (VERIFIED). So the image WORKDIR is `/root`.
- The Node API does not run in `/root`. src/cmd.sh:187 runs `runuser -l "$SSH_USER" -c /usr/local/bin/webui-run.sh >&2 2>&1 &` (VERIFIED). The `-l` flag starts a login shell, which changes to the user's home (INFERRED). No `cd` exists in src/cmd.sh or src/webui-run.sh (check A3).
- So the API cwd is `${HOST_HOME_DIR}/${SSH_USER}`. The defaults are `/home/ubuntu` (src/installer/Dockerfile:9-10, VERIFIED).
- `/root` is the home of root. The service user cannot read it (INFERRED). A process that runs as root to use `/root` loses the privilege drop at src/cmd.sh:181-187 (VERIFIED). Do not do this.

Decision for the opencode cwd (DECIDED, D-N: D1):

- D1 DEFAULT: `${HOST_HOME_DIR}/${SSH_USER}/workspace`. This is the bind-mounted workspace (src/installer/docker-compose.yml, `${HOME}/workspace:...`, VERIFIED). The wizard creates `$HOME/workspace` on the host (wizard.sh:293-295, VERIFIED). If the host folder is missing at start, Docker creates it root-owned (INFERRED). `fix_home_ownership` (cmd.sh:111-127, VERIFIED; called at line 196, before any service starts) then chowns each bind-mount mountpoint under the home to `SSH_USER` (only its inode, cmd.sh:122). So the service user can write the workspace folder (the effect is INFERRED; check R1b).
- D2: `${HOST_HOME_DIR}/${SSH_USER}`.
- D3: change the image WORKDIR. It affects every `docker exec` and `docker run`. Not recommended.
- D4: run as root in `/root`. Not recommended.

opencode can open other directories per request (SOURCE: `x-opencode-directory` header or `location[directory]` query). The cwd sets only the default project. It does not restrict access (check R10).

## 3. Current state

| Item | Fact | Evidence |
|---|---|---|
| cmd.sh frame | Runs as root. `set -e` at line 3. `SETUP=true` dispatch at lines 8-9. `sshd -D` at line 199. | src/cmd.sh VERIFIED |
| stdout | Reserved for the installer script. All launcher output goes to stderr. | src/cmd.sh:184-186 VERIFIED |
| Web UI start | `start_webui` spans lines 161-190. It returns early if `WEBUI_ENABLED` is not `true` (162-165) or `main.js` is missing (170-173). `runuser` is line 187. Call order: `apply_password` 195, `fix_home_ownership` 196, `start_webui` 197, `sshd -D` 199. | src/cmd.sh VERIFIED |
| State dir | `mkdir` 177, `chown` 178, `chmod 700` 179. Default path at line 168. | src/cmd.sh VERIFIED |
| Env file | `write_webui_env` (lines 134-155): `mkdir -p` at 139, keys at 142-149, error branch at 150, `chmod 644` at 152. Keys: WEBUI_PORT (default 8088), WEBUI_HOST, WEBUI_DIR, WEBUI_STATE_DIR, WEBUI_WORKSPACE_ROOT, WEBUI_ADMIN_LOGINS, WEBUI_TMUX_SOCKET, WEBUI_REQUIRE_AUTH. | src/cmd.sh VERIFIED |
| Env reset | `runuser -l` resets the environment, so only `webui.env` and the login shell reach the child. | src/cmd.sh:129-131 and 181-186 comments VERIFIED; the reset itself INFERRED |
| Supervisor | Loop with backoff 1 s to 60 s, reset after a 30 s run (lines 62-83). Three explicit `exit 0` lines end the supervisor without a restart: missing node (line 38), ABI mismatch (line 50), and missing `main.js` (line 57). All three use exit code 0. After line 62 the loop never exits by itself. | src/webui-run.sh VERIFIED |
| API bind | `await app.listen(port, '127.0.0.1')`, hardcoded. No `setGlobalPrefix` in main.ts. | src/webui/api/src/main.ts:25 VERIFIED |
| Auth pipeline | `AuthModule` registers `SameOriginGuard`, then `TailscaleAuthGuard` as global guards, and `IdentityMiddleware` for `{*path}`. `@Public` routes skip the identity check. | src/webui/api/src/auth/auth.module.ts VERIFIED |
| Auth default | When `requireAuth` is false, the guard sets the identity to admin. | src/webui/api/src/auth/tailscale-auth.guard.ts VERIFIED |
| Static mount | `ServeStaticModule` root `web/browser`, exclude `['/api/{*path}', '/healthz', '/ws/{*path}']` (line 36), `index: false`, `redirect: false` (line 37). | src/webui/api/src/app.module.ts:33-37 VERIFIED |
| WebSocket | `const WS_PATH = '/ws/term'` (line 17). Other upgrade paths are destroyed (lines 216-217). Step 2 checks `Origin` (221-225). Step 4 accepts the `tailscale-user-login` header first, else a single-use ticket. Upgrades bypass Nest guards. | src/webui/api/src/terminal/terminal.ws.ts VERIFIED |
| Ticket route | `POST terminals/:id/ticket` is behind the global guards and mints a ticket for the caller's login. | src/webui/api/src/terminal/terminal.controller.ts:223-237 VERIFIED |
| Health | `GET /healthz`, `@Public` (line 6), returns `{status:'ok'}`. No HEALTHCHECK in Dockerfile or compose (check A6). | health.controller.ts:6-8 VERIFIED |
| Web build | `webui-build` stage (Dockerfile 103-131): `npm ci` and `npm run build` for api (109-117) and web (112-120). `/opt/webui` is assembled at 123-131 and `web/dist/web/browser` is copied to `/opt/webui/web/browser`. The Node backend serves that folder through `ServeStaticModule`. | Dockerfile VERIFIED |
| Front end base | `<base href="/">` | src/webui/web/src/index.html:6 VERIFIED |
| Front end API paths | `/api/...` literal paths (34 call sites; first at line 64; not recounted, A9 gives a rough count). All HTTP calls go through `get` (314-318) and `mutate` (320-336). | api.client.ts VERIFIED |
| Front end WebSocket | `${proto}//${host}/ws/term?...` built from `locationRef` | terminal-socket.ts:221-225 VERIFIED |
| Manifest | `start_url "/"`, `scope "/"` | public/manifest.webmanifest:5-6 VERIFIED |
| Dev proxy | Keys `/api`, `/healthz`, `/ws`. Default target port 8088. Adds identity and `Origin` headers. | src/webui/web/proxy.conf.js VERIFIED |
| Dev server | `serve` has no `options`. Default configuration `development`. | src/webui/web/angular.json:59-70 VERIFIED |
| Serve | The `tailscale` service command (`command:` at line 30, script through line 48) runs `tailscale serve reset` (43) and one `tailscale serve --bg --http=80 "http://127.0.0.1:${WEBUI_PORT}"` (44) after a tailnet IP appears (60 s limit). HTTP mode injects `Tailscale-User-*` headers (comment at lines 23-29; `command:` is line 30). | src/installer/docker-compose.yml VERIFIED |
| Network | `tride` uses `network_mode: "service:tailscale"` (line 72). No web port is published. SSH is published on `127.0.0.1:${SSH_PORT:-2222}` (lines 52-53). | src/installer/docker-compose.yml VERIFIED |
| Compose env | `tailscale` gets WEBUI_PORT (line 16). `tride` gets WEBUI_ENABLED, WEBUI_ADMIN_LOGINS, WEBUI_PORT, WEBUI_REQUIRE_AUTH (lines 78-81). | src/installer/docker-compose.yml VERIFIED |
| Mounts | `.config` bind (88), `workspace` bind, Docker socket (92), `./.sudopass:/run/devcontainer/sudopass` (94), `webui-state` volume at `/var/lib/devcontainer-webui` (comment 96-98, volume 99). The `.env`, `.secret`, `.sudopass` names are in the root .gitignore (lines 2, 3, 11; check A13) and in src/installer/.gitignore (lines 1, 2, 5). | src/installer/docker-compose.yml, .gitignore VERIFIED |
| Memory | Only the `tailscale` service has `mem_limit` (256m, line 6). The `tride` service (lines 61-99) has none (check A14). opencode adds a second Node-class process with no cap. | src/installer/docker-compose.yml VERIFIED |
| opencode install | `RUN npm install -g @opencode/cli`, unpinned (D-D) | Dockerfile:74-75 VERIFIED |
| CI probes | In job `webui-e2e` (line 191 onward), raw port 8088: `/healthz` at publish.yml lines 219, 232, 265, 266, 287 and `/api/me` at lines 238, 244, 251, 300. Lines 266-269 fail the job if the port answers on the container IP. The `smoke` job (lines 144-185) tests the published image (line 152) and checks `/opt/webui` files at line 170. The `merge` job (line 99) pushes `latest` (line 119) before `smoke` runs (`needs: merge`, line 147). | .github/workflows/publish.yml VERIFIED |
| PR CI | Runs only for pull requests that touch `src/webui/**` (ci.yml:9-11). | VERIFIED |
| Wizard | Prompts: web UI (231-238), port (241-242), admin logins (244-266), require-auth (269-278). Hidden password input loop at lines 190-208 (`read -rs`, confirm). `.env` written at 299-311 (mode 644). `.secret` (0600) and `.sudopass` (0600, lines 321-322) follow. Stale text at line 325 mentions `serve.json`, which nothing writes. | src/installer/wizard.sh VERIFIED |
| Docker ignore | `.dockerignore` lists `.env` (line 19), `.secret` (20), `.sudopass` (23). The patterns are root-relative, so they do not match `src/installer/.env` and similar paths. Dockerfile:153 copies the whole `src/installer` folder into the image. This is an existing gap for the other secret files (question 7). The user's own build is different: its context is the install folder (src/installer/docker-compose.yml:63 `context: .`), which has no `.dockerignore`, because setup.sh:61 extracts only `/opt/installer`. src/installer/Dockerfile has no `COPY` or `ADD` (VERIFIED by grep), so nothing from that context reaches the user's image, but the daemon receives the secret files (S9 adds an installer `.dockerignore`). | .dockerignore, Dockerfile, src/installer/docker-compose.yml, setup.sh VERIFIED |
| setup.sh | The overwrite warning loop at line 41 lists `Dockerfile docker-compose.yml wizard.sh .env .secret .sudopass`. | src/setup.sh VERIFIED |
| Wizard shell mode | `set -euo pipefail` at line 9. A failed `printf` redirect stops the wizard. | wizard.sh VERIFIED |
| README | Web UI at `http://tride`, plain HTTP on port 80 (README.md:77-82). Threat-model text at 148-154. | README.md VERIFIED |

opencode facts:

- `opencode` v2.0.26 is installed on this machine at `/usr/local/bin/opencode`. It points to an ELF binary (`bin/opencode.exe`). `opencode serve --help` lists `--hostname`, `--port`, `--cors`, `--service`, `--stdio` (VERIFIED by running read-only commands). `--cors` is not used (D-S). This is the only opencode fact confirmed by running the tool.
- The image installs the latest version (2.4.4 on npm on 2026-12-04, VERIFIED by `npm view`; not run). The 2.4.4 launcher may be a Node script (SOURCE). On 2.0.26 it is a native binary. Check B14 decides.
- Facts from a string search of the local 2.0.26 binary (the strings are present; the order and the behavior are INFERRED from them, to be confirmed in T2): the strings `OPENCODE_PASSWORD` and `OPENCODE_SERVER_PASSWORD` exist, and `OPENCODE_PASSWORD` is INFERRED to be read first. The Basic realm string is `Secure Area`. The routes `/api/info`, `/api/session`, `/api/pty`, `/api/fs/list` and the header `x-opencode-directory` are present (VERIFIED on 2.0.26 by string presence, not by running serve). Both password variable names appear at three call sites that INFERRED remove them from a child environment (whether this covers the terminals is not known; check R14b). The Basic user name `opencode` is DECIDED (D-F); the string was not found in the binary, so T2 confirms it.
- Default port, password printing when none is set, the signed session cookie after pairing, and the endpoint list beyond the routes above (`/api/vcs`) are SOURCE (2.4.4 source, not rechecked).

## 4. Target state: option 5

### 4.1 Routing

| Public path (host `http://<host>`) | Backend | Rule |
|---|---|---|
| `/tride` and everything under it | Node API, `127.0.0.1:${WEBUI_PORT}`, path `/tride/...` | Serve mount `--set-path=/tride`, target `http://127.0.0.1:${WEBUI_PORT}/tride` |
| `/` and everything else | opencode, listens on `0.0.0.0:${OPENCODE_PORT}` (D-T); Serve reaches it at `127.0.0.1:${OPENCODE_PORT}` | Serve mount `--set-path=/`, target `http://127.0.0.1:${OPENCODE_PORT}` |

- The longest matching path wins (REPORTED).
- Serve removes the mount path and re-adds the path of the target URL (REPORTED; GitHub issue 6571). So the Node target must carry `/tride`. The Node API then sees `/tride/api/me` for a public `/tride/api/me`. Test T1 decides this, with a JSON request.
- If T1 shows that Serve forwards the original path unchanged, use the Node target without a path.
- No official example uses `--set-path` with `--http=80` (REPORTED). T1 covers it.
- With `OPENCODE_ENABLED=false`, no `/` mount exists, and Serve answers `/` with its own 404 (INFERRED). DEFAULT: leave it so.
- With `OPENCODE_ENABLED=true`, the `/` mount forwards EVERY path outside `/tride` to opencode, including `/healthz`. A client then gets whatever opencode answers for an unknown route (an opencode 401 or 404; INFERRED, T1c records it). Node's `/healthz` is not reachable through Serve in either case.
- If opencode is enabled but not running (for example the launcher exited, section 4.7), Serve still routes `/` to a port with no listener. The user then sees a Serve error page, most likely 502 (INFERRED; T1f records it). The reason is in the container log.

### 4.2 Proxy layer

DEFAULT: Tailscale Serve does the path routing, with two mounts. It adds no process. It already fronts the Node app (src/installer/docker-compose.yml:44). A proxy inside the Node app would need HTTP, WebSocket, and streaming pass-through for opencode, and would make the Node app a single point of failure for the opencode entry. Alternative (not default): a proxy route inside the Node app, only if T1 shows Serve cannot route by path. Chosen by the user (D-T): opencode binds `0.0.0.0:80`, and Serve stays in front. This is the same port Serve uses on the tailnet address. The risks are UNVERIFIED (V3 to V6).

### 4.3 Node app changes for the `/tride` prefix (D-A)

- Controllers: `app.setGlobalPrefix('tride', { exclude: ['healthz'] })` in the shared bootstrap function (S2), which main.ts calls before `listen`. Nest supports `exclude` here (@nestjs/core 12.0.1, nest-application.js:323, VERIFIED in the installed package). Controllers use `@Controller('api')` (for example git.controller.ts:258), so the routes become `/tride/api/...`. `/healthz` stays at the raw root, because the CI probes and any future health check call the raw port. Through Serve, `/healthz` is not reachable as the Node route (section 4.1: with opencode on, the `/` mount sends it to opencode; with opencode off, Serve answers 404). The prefix is applied to controllers only. Check B12 tests that `/healthz` is 200 and `/tride/healthz` is 404.
- Static: `ServeStaticModule` gets `serveRoot: '/tride'`. Do NOT set `useGlobalPrefix` on it: with a global prefix it would add the prefix a second time (`/tride/tride`) (@nestjs/serve-static express.loader.js:56-58, VERIFIED in the installed package). The loader mounts `express.static` at `serveRoot` (line 61) and an SPA fallback `serveRoot + '/{*any}'` (lines 62-65). `ServeStaticModule` registers its handlers in `onModuleInit` (serve-static.module.js:78-80, VERIFIED), so an `app.use` made in `configureApp` BEFORE `app.init()` or `listen` runs ahead of the static handler. Every spec must call `configureApp` before `app.init()`. The `exclude` list guards only the SPA fallback, not `express.static`. It matches the full `req.originalUrl` path plus a trailing `/` (is-route-excluded.util.js, VERIFIED). So the exclude list takes full paths. DEFAULT exclude list: `['/tride/api/{*path}', '/tride/ws/{*path}', '/tride/healthz']`. Without the `/tride/healthz` entry, `GET /tride/healthz` would get `index.html` with 200. With it, the request falls through to Nest and gets a JSON 404. `/healthz` needs no entry, because the static mount no longer covers the root. The root path `/` returns a Nest 404.
- `/tride` without a trailing slash: the SPA fallback pattern `/tride/{*any}` does not match it, and `redirect: false` (app.module.ts:37) stops `express.static` from redirecting, so it would return 404. DEFAULT: the shared bootstrap function (S2) adds a small handler that answers `GET /tride` with `302` to `/tride/`. Order in `configureApp` (DEFAULT, one place): (1) the `/tride` redirect, (2) the global prefix. The redirect is an Express handler, so it answers before the Nest guards. It sends a fixed 302 and reveals nothing, so no auth is bypassed. VERIFIED with path-to-regexp 8.4.2 (read-only `match` call): `/tride/{*any}` matches `/tride/` and `/tride/a/b`, and does not match `/tride`.
- WebSocket: `WS_PATH` becomes `'/tride/ws/term'` (terminal.ws.ts:17). Global prefixes do not apply to upgrade handlers.
- `SameOriginGuard` is unaffected (it compares `Origin` with `Host`).
- Shared bootstrap (DECISION for tests): the existing e2e specs build the app with `createNestApplication` (app.e2e-spec.ts:14, auth.e2e-spec.ts:38, git.e2e-spec.ts:69) and never run main.ts. So registration in main.ts alone would test nothing. DEFAULT: a new exported function `configureApp(app)` (src/bootstrap.ts) holds the global prefix and the `/tride` redirect. main.ts, the new spec (test/prefix.e2e-spec.ts), and every existing e2e spec call it (D-K, S2). The existing specs therefore test the prefixed routes that production serves, and their URLs change from `/api/` to `/tride/api/` (the 250 lines that check A11 counts; check B27 verifies the result). `/healthz` stays at the raw root. The wiring in main.ts itself (the single `configureApp(app)` call) is covered by check B7 (a grep) and the runtime check R15. The WS e2e constant (test/terminal-ws.e2e-spec.ts:20) changes to the new path.
- Front end: `<base href="/tride/">` in index.html, relative API paths, a WebSocket URL from the document base, manifest paths `./` (S4).
- Dev server: `ng serve` serves at `/tride/` too (angular.json `serve.options.servePath`; the option exists in the @angular/build 22.1.8 dev-server schema, schema.json:88, VERIFIED; its effect is not run). The dev proxy keys become `/tride/api` and `/tride/ws`. No path rewrite is needed.

### 4.4 Authentication: the Tride UI keeps its own (D-C reversed)

The user dropped the Basic login for the Tride UI. The `/tride` mount keeps exactly the auth it has today:

1. Unchanged: `IdentityMiddleware` (for `{*path}`), the global guards `SameOriginGuard` and `TailscaleAuthGuard`, `AdminGuard`, the allowlist in `users.json` (auth/users.service.ts), `WEBUI_REQUIRE_AUTH` (default false, which makes every caller admin; tailscale-auth.guard.ts, webui-config.service.ts:78), and the WebSocket checks in terminal.ws.ts: the origin check (221-225) and the identity step (243-271) with the `tailscale-user-login` header shortcut and the single-use ticket. No behaviour change in src/webui/api/src/auth: the only edit there is one comment in same-origin.guard.ts:66 (S2). In terminal.ws.ts only the `WS_PATH` constant and comments change (S2). Checks B10 and B11 prove it.
2. The Node app IGNORES Basic authentication (stated by the user). It does not read, validate, challenge, or reject on the `Authorization` header. A request to `/tride` with valid, invalid, or no Basic credentials gets the same result, decided only by the Tailscale identity rules above. The Node app never sends a `WWW-Authenticate` header. Static check (VERIFIED today with `git grep -n -i "authorization" -- src/webui/api/src ':!*.spec.ts' ':!*test*'`): the only two hits are comments (auth/identity.middleware.ts:6 and :71, which use the word in the sense of "authorization decision"); no code reads the header. `git grep -n -i "www-authenticate" -- src/webui/api/src` prints nothing. Check B26 repeats the grep. Check R15b tests the runtime behavior.
3. The browser may send the opencode credentials to `/tride`. Both backends share one origin, and a browser that cached Basic credentials for `/` may attach them to `/tride` requests (INFERRED; browser behavior). The Node app and its reverse path then receive an `Authorization` header it does not use. Rule: the Node app must not log request headers. Checked today (VERIFIED by `git grep`): no code under src/webui/api/src logs `req.headers`. The only header reads are `tailscale-user-*` (identity.middleware.ts:93-109), `host`, `origin` and `x-webui-request` (same-origin.guard.ts:44, 112-118; terminal.ws.ts:211, 226, 245). The `Logger` calls log fixed messages, paths, and exception stacks (identity.middleware.ts:98, common/app-exception.filter.ts:57-62), not headers. Check B26 includes a grep for header logging. Tailscale Serve, in front of Node, is not checked here.
4. opencode keeps its own login: user `opencode` (D-F) and the shared password (section 4.6). A browser prompt appears only for `/`.
5. Middleware order after the change: `configureApp` registers the `/tride` redirect and the global prefix. Everything else is as today: `IdentityMiddleware`, `SameOriginGuard`, `TailscaleAuthGuard`.
6. CI: the four `/api/me` probes (publish.yml 238, 244, 251, 300) change to `/tride/api/me`. The `/healthz` probes (219, 232, 265, 266, 287) are unchanged. The existing e2e specs call `configureApp` and use `/tride/api/` URLs (D-K, S2).
7. The dev proxy needs no auth header (S4 only renames the keys).

### 4.5 Enable switches

`WEBUI_ENABLED` default `true`. `OPENCODE_ENABLED` DEFAULT `false`. The Serve lines use compose-side `${...}` interpolation from `.env` (no new container variable).

| WEBUI_ENABLED | OPENCODE_ENABLED | Processes started | Serve lines after `tailscale serve reset` |
|---|---|---|---|
| true | true | opencode, then web UI | `--set-path=/tride` to `WEBUI_PORT/tride`, and `--set-path=/` to `OPENCODE_PORT` |
| true | false | web UI only | `--set-path=/tride` only. `/` returns Serve's 404 (INFERRED). |
| false | true | opencode only | `--set-path=/` only |
| false | false | none | none |

Notes:

- Today the Serve line is added even when `WEBUI_ENABLED=false` (src/installer/docker-compose.yml:44). S8 gates it.
- opencode starts only with a valid password (section 4.6), even when `OPENCODE_ENABLED=true`. It never starts without one. The web UI does not depend on it.
- `start_opencode` creates the state dir if needed (it writes the password copy there). `start_webui` makes the same directory at lines 177-179 and returns early when the web UI is off (lines 162-165).

### 4.6 Password (D-B)

The wizard asks for the opencode password. It guards opencode only. The Tride UI does not use it.

- Variable (DEFAULT): `OPENCODE_SERVER_PASSWORD`. The launcher also runs `unset OPENCODE_PASSWORD`, because `OPENCODE_PASSWORD` is INFERRED to be read first and would override it. Test T2 must confirm on the installed version that a server started with only `OPENCODE_SERVER_PASSWORD` answers 401 without credentials and 200 with them.
- Storage on the host (DEFAULT, departs from "an env var in `.env`"): a new file `.opencodepass` in the install folder, mode 0600, written by the wizard like `.sudopass` (wizard.sh:321-322). It is never written to `.env` (mode 0644; written at wizard.sh:299-311, mode set at 312) or to `.secret` (`env_file` of the `tailscale` service, src/installer/docker-compose.yml:10-11, which would put the password in the wrong container). Add `.opencodepass` to .gitignore (next to lines 2, 3, 11).
- Transport into the container: compose bind-mounts `./.opencodepass:/run/devcontainer/opencodepass:ro`. Docker would create a directory if the file were missing, so the wizard always writes the file, even when empty (the same reason as `.sudopass`, wizard.sh:318-320, VERIFIED). Unlike `.sudopass`, the file is NOT truncated, because every container restart needs it.
- Definition of a VALID password. The shell (`start_opencode`) and the launcher require at least one non-whitespace character after removing CR and LF. The wizard is stricter: it also requires 12 characters (DECIDED, D-Q) and rejects whitespace-only input. Anything else is not valid: the host file is absent, a directory, zero bytes, whitespace-only, or unreadable. Without a valid password, opencode does not start. The web UI starts in every case.
- Inside the container: `start_opencode` (root, S7) removes the old copy at every start. If opencode is on and the host file is valid, it copies the content (CR and LF removed) to `${WEBUI_STATE_DIR:-/var/lib/devcontainer-webui}/opencode.pass`, mode 600, owner `SSH_USER`, in the `webui-state` volume. The path follows the lockstep rule in section 7. The validity test uses the `grep -q '[^[:space:]]'` exit code: 0 valid, 1 whitespace-only, 2 read error.
- How it reaches opencode: `write_opencode_env` adds `OPENCODE_PASS_FILE=<path>` (quoted). The launcher reads the file (it falls back to the default path if the variable is lost) and exports `OPENCODE_SERVER_PASSWORD` in its own environment only, because opencode needs a variable (SOURCE). The Node app never gets it, so Tride terminals do not inherit it.
- Risk R-ENV: children of the opencode process may inherit the variable. That includes opencode's terminals and agent commands. An agent command such as `env` can show the password, and its output can reach logs or a model provider. Check R14 confirms the Node process does not have the variable and the opencode process does. The 2.0.26 binary contains both variable names at three call sites that are INFERRED to strip them from a child environment (from strings only; to be confirmed); R14b measures whether opencode's own children still hold it. Second exposure, ACCEPTED by the user (D-R): the opencode process environment holds the password, and any process that runs as the service user can read `/proc/<pid>/environ` of that process. That user already has the shell, NOPASSWD sudo, the Docker socket, and read access to `opencode.pass` (mode 600, owner `SSH_USER`), so this adds no privilege. R14c measures it. The user accepted both risks with no mitigation (D-R).
- Wizard behavior:
  - Prompt text states: used for opencode only; minimum 12 characters (DECIDED, D-Q); user name is `opencode`.
  - The password is asked only when opencode is enabled. With opencode off, no password is needed and the web UI is unaffected: the wizard asks nothing, creates a zero-byte `.opencodepass` if none exists, and leaves an existing file alone.
  - With opencode on, a password is required: a blank answer is refused, unless an existing valid password is kept.
  - Input is hidden (`read -rs` on fd 3, like wizard.sh:192) and confirmed.
  - A password of only whitespace is rejected. The wizard trims nothing silently. A password with leading or trailing spaces is stored as typed.
  - Re-run, file already holds a valid password: ask "Keep the existing opencode password? [Y/n]" (the `confirm` helper, wizard.sh:46). Default Y keeps it. N prompts for a new one. A blank answer to the new-password prompt keeps the existing one. The wizard never prints the value. The S9 draft implements exactly this.
  - The wizard never prints the password and never puts it in an argument list: `read -rs` and the `printf '%s\n' "$pw" > .opencodepass` built-in only.
- Operator change procedure: S12.
- Lifecycle: the host file is the single source of the password. `docker compose down -v` deletes the volume copy, and the next start recreates it from the host file. Rotation is: re-run the wizard (or edit the file), then `docker compose up -d` so the container restarts.

### 4.7 Launch of opencode

- `start_opencode` runs `runuser -l "$SSH_USER" -c /usr/local/bin/opencode-run.sh >&2 2>&1 &`, like src/cmd.sh:187. `cmd.sh` stays alive on `sshd -D`, so `nohup` is not needed.
- The launcher `cd`s to `OPENCODE_DIR` (D1) and exits 0 if that fails. In that case no server runs, but the Serve `/` mount still exists (S8 gates it only on `OPENCODE_ENABLED`). The user sees a Serve error page for `/` (most likely 502; INFERRED, T1f), and the log shows `cannot cd`. DEFAULT: accept this. Check R19 tests the launcher side, T1f the Serve side. It runs `/usr/local/bin/opencode serve --hostname 0.0.0.0 --port "$OPENCODE_PORT"` in a restart loop copied from src/webui-run.sh:62-83. The path is absolute, because the login shell puts `~/.n/bin` and `~/.npm-global/bin` first in PATH (src/installer/Dockerfile:65-66, VERIFIED). The path `/usr/local/bin/opencode` matches this machine and is INFERRED for the image. Check B14 verifies it.
- Native or script (N1, DEFAULT): if the file at that path starts with `#!`, run it with the pinned Node from `/opt/webui/.node-bin` (fallback `/usr/local/bin/node`), as src/webui-run.sh:24-39 does. If it is an ELF binary (as in 2.0.26), run it directly.
- Bind (D-T): the launcher passes `--hostname 0.0.0.0`. Opencode is then reachable directly on every interface of the shared network namespace, with the password as the only protection (section 1). No `--cors` flag is passed (D-S).
- Order: `start_opencode` runs before `start_webui` (S7).
- Health: an authenticated `GET /api/info` must return 200 (SOURCE: auth-gated). An unauthenticated request must return 401 (R2, R3).

### 4.8 State

- opencode state paths are INFERRED: `~/.config/opencode`, `~/.local/share/opencode`, `~/.cache/opencode`.
- Only `~/.config` is bind-mounted (src/installer/docker-compose.yml:88). Session data goes to named volumes `opencode-data` (`~/.local/share/opencode`) and, DEFAULT, `opencode-state` (`~/.local/state/opencode`) (D-V, S8). `~/.cache` stays in no volume and is lost when the container is recreated.
- Provider keys: `runuser -l` starts a login shell. A login shell reads the profile files, and `.bashrc` is read only by interactive shells (Ubuntu's `.bashrc` returns early otherwise; INFERRED). src/installer/Dockerfile:80-81 appends a line that sources `~/.bashrc.ext` at the end of `.bashrc`, and src/installer/docker-compose.yml:84 bind-mounts the host `${HOME}/.bashrc.ext` there. So a key that the host user exports in `.bashrc.ext` reaches every interactive shell, including the terminals that opencode opens (INFERRED: they are interactive shells). The opencode server itself starts through a non-interactive `runuser -l ... -c`, so it normally does not read `.bashrc` (INFERRED). The earlier claim that no provider key reaches opencode's children was wrong. Question 2.
- The `tride` service has no `mem_limit` (A14), so a runaway opencode process can use all container memory.

## 5. Compatibility notes

| Topic | Collision | Resolution |
|---|---|---|
| `/api/...` | Both servers use `/api` (SOURCE for opencode). | Node routes live under `/tride/api`. Public `/api` goes to opencode. The front end never calls a bare `/api` (B2). |
| `/healthz` | The Node route is public. opencode has no such route (SOURCE). | `/healthz` stays on the raw Node port only. Through Serve, with opencode on, `/healthz` goes to opencode (any answer is opencode's); with opencode off, Serve answers 404. T1c records it. |
| WebSocket | Node `/ws/term`, opencode `/api/pty/:id/connect` (SOURCE). | Node: `/tride/ws/term`. |
| Static assets | Both serve a SPA. | Tride: base `/tride/`. opencode: `/`. |
| Cookies | opencode cookie `Path=/` is sent to `/tride`. | The Node API ignores it (INFERRED). |
| Origin check | Node accepts `Origin` equal to `http://<Host>`. opencode pages share that origin. | Accepted risk, both directions (D-G, section 1). T6. |
| Identity header and `Authorization` | Serve injects `Tailscale-User-*` for both. A browser may send the opencode Basic credentials to `/tride`. | opencode ignores the identity header. Node ignores `Authorization` (section 4.4 item 2). Each backend has its own login. |

What option 1 would remove (not part of option 5): the 14 git write methods (stage, unstage, discard, commit, checkout, branch create, branch delete, fetch, pull, push, stash, stash apply, stash pop, stash drop; check A12), the read-only git methods opencode may not match (log, show, remotes, stash list; SOURCE), the allowlist and roles, Tailscale identity, `/healthz`, the tmux terminal protocol, and the SPA.

## 6. Options

| Option | What changes | What is lost or at risk | Cost | Status |
|---|---|---|---|---|
| 5. One hostname, two backends by path (PRIMARY) | Section 7 | URL move (accepted). The risks in section 1. Runtime behavior unverified (D-U). | Moderate: Node prefix and redirect, front end, launcher, compose, wizard, CI probes, README | Chosen direction. Approved by the user; see section 1. |
| 1. Direct swap on `WEBUI_PORT` | Replace the Node API with `opencode serve` | Everything at the end of section 5 | Small code, large loss | BLOCKED. Rejected. |
| 2. opencode on `WEBUI_PORT` plus a new front end | Rewrite the front end. Add a service for the 14 git write methods, allowlist, identity. | Terminal protocol, tmux, `/healthz` unless rebuilt | Highest | Rejected |
| 3. Second port for opencode with its own Serve entry | New launcher, compose line | A second tailnet port. Same cross-origin risk as option 5. | Moderate | Fallback if T1 fails |
| 4. Install only | No change to Dockerfile:75. Users run `opencode` in a PTY of the Tride UI. | No new entry point. No `opencode serve`. | None | Fallback if T6 fails or the user rejects the risk |

## 7. Migration steps for option 5

Apply in this order. Each step has a rollback. Do not start until the list in section 1 is done. Variables:

- `OPENCODE_ENABLED`: DEFAULT `false`. Gates the opencode process (S7), its Serve line (S8), and its wizard prompt (S9).
- `OPENCODE_PORT`: DEFAULT `80` (D-T). `WEBUI_PORT` stays `8088` with the Node API.
- `OPENCODE_DIR`: not set in compose. `write_opencode_env` computes the DEFAULT `${HOST_HOME_DIR}/${SSH_USER}/workspace` (D1). To use D2, edit cmd.sh.
- The prefix `/tride` is a code constant, not a variable.
- State-dir lockstep rule: the path `/var/lib/devcontainer-webui` must match in the compose volume (src/installer/docker-compose.yml:96-99), the default in `start_webui` (cmd.sh:168), the API default in webui-config.service.ts, and the new users: `start_opencode`, `write_opencode_env`, the launcher, and checks R3, R4, R8.

S1. Dockerfile:75, opencode version (D-D).
- Change: none. Keep `RUN npm install -g @opencode/cli`. Each image build takes the latest version (2.4.4 on 2026-12-04). Builds are not reproducible. A new release can change flags or behavior, so T3 and T2 are re-run when the version changes. The smoke step in S10 prints the version.
- Rollback: not needed.

S2. Node API: the `/tride` prefix (src/webui/api/src).
- New src/bootstrap.ts: `export function configureApp(app)`. Order inside it: (1) register the `GET /tride` to `/tride/` redirect handler, (2) call `app.setGlobalPrefix('tride', { exclude: ['healthz'] })`. main.ts calls it before `listen` (line 25). The new spec calls it too. It adds no auth code.
- app.module.ts:33-37: `serveRoot: '/tride'` (no `useGlobalPrefix`), exclude `['/tride/api/{*path}', '/tride/ws/{*path}', '/tride/healthz']` (section 4.3).
- terminal.ws.ts:17: `const WS_PATH = '/tride/ws/term';`. Update the comments that name `/ws/term` (terminal.ws.ts:166, src/webui/api/src/auth/same-origin.guard.ts:66, terminal.module.ts:18).
- test/terminal-ws.e2e-spec.ts:20: `const WS_PATH = '/tride/ws/term';`.
- New spec test/prefix.e2e-spec.ts (calls `configureApp`): `/healthz` is 200 JSON; `/tride/healthz` is 404 JSON (not `index.html`); `/tride/api/me` is 200 JSON; `/tride/api/unknown` is 404 JSON (not HTML); `/tride/` is 200 HTML; `/tride` is 302 with `Location: /tride/`; `/` is 404; `/api/me` is 404. The spec needs a static root: in tests the default `web/browser` folder does not exist (app.module.ts:33-35 uses `configService.config.staticRoot ?? join(__dirname, '..', '..', 'web', 'browser')`). The spec writes a temp folder with a small `index.html` and sets `WEBUI_STATIC_ROOT` (webui-config.service.ts:77) to it before it creates the module.
- Existing e2e specs (D-K): add `configureApp(app);` before `await app.init()` at every place that calls `createNestApplication()`. The user named app.e2e-spec.ts:14, auth.e2e-spec.ts:38 and git.e2e-spec.ts:69. The same call is needed at the other places in the six spec files that A11's 250 lines cover: workspace.e2e-spec.ts:71, terminal.e2e-spec.ts:72, terminal-ws.e2e-spec.ts:117, and git.e2e-spec.ts:864, :1297 and :1400 (the app variables there are `branchApp`, `pullApp`, `remoteApp`). Then change every route URL in these specs from `/api/` to `/tride/api/` (the 250 lines; change URL strings only, not descriptive text). Keep any `/healthz` URL at the raw root. The terminal-ws spec constant `WS_PATH` (line 20) becomes `/tride/ws/term`. This replaces the earlier statement that these specs stay unchanged.
- Rollback: revert the files.

S3. Node API: auth stays as it is (no code change).
- Change: no behaviour change under src/webui/api/src/auth (S2's comment edit at same-origin.guard.ts:66 is the only edit). In terminal.ws.ts only S2's `WS_PATH` constant and comments change. The Node app does not read the `Authorization` header and never sends `WWW-Authenticate` (section 4.4 items 2 and 3).
- Checks: B10, B11, B26 (static) and R15b (runtime).
- Rollback: not needed.

S4. Front end (src/webui/web).
- src/index.html:6: `<base href="/tride/">`.
- angular.json (`serve`, lines 59-70): add `"options": { "servePath": "/tride/" }` (UNVERIFIABLE-HERE; check that the dev server honors it).
- proxy.conf.js: the key `'/api'` (line 50) becomes `'/tride/api'`, and the key `'/ws'` (line 61) becomes `'/tride/ws'`. The key `'/healthz'` (line 57) stays, because nothing in the front end calls it. Without this change the dev proxy would not match the `/tride/...` URLs.
- src/app/core/api.client.ts: add a private helper `apiUrl(path)` that removes one leading `/`. Use it in `get` (line 317) and in the three `mutate` cases (lines 330, 332, 334). Call sites such as line 64 keep `'/api/me'`. The browser resolves `api/me` against `<base href>` to `/tride/api/me`.
- src/app/core/api.client.spec.ts (125 lines, 9 mentions of `/api/`): expected URLs become `api/...`.
- src/app/core/terminal-socket.ts, types: the field at line 116 and the constructor option at line 144 become `{ protocol: string; host: string; baseUri?: string }`. The optional field keeps the spec at terminal-socket.spec.ts:106 compiling. Default (lines 153-157): add `baseUri: document.baseURI` when `document` exists. URL build (line 224): take `base` from `locationRef.baseUri`, else build it from protocol, host and a final `/`. Create `new URL('ws/term', base)`. Set its protocol to `wss:` if it is `https:`, else `ws:`. Then set its query. Add one spec case with `baseUri: 'http://example.test/tride/'` that expects `ws://example.test/tride/ws/term?id=...&ticket=...`.
- public/manifest.webmanifest lines 5-6 (S4 changes them): `"start_url": "./"`, `"scope": "./"` (relative manifest URLs resolve against the manifest URL; INFERRED).
- Rollback: revert the files.

S5. New file src/opencode-run.sh (the launcher).
- Check B14 decides native or script (waived as a gate, D-U; write the native form, N1 DEFAULT, and run B14 after the build). Unwritten. Draft (UNTESTED):

```bash
#!/bin/bash
set -u
[ -r /run/devcontainer/opencode.env ] && { set -a; . /run/devcontainer/opencode.env; set +a; }
log() { echo "opencode-run.sh: $*" >&2; }

BIN=/usr/local/bin/opencode
[ -x "$BIN" ] || { log "$BIN is not executable - not starting opencode"; exit 0; }
OPENCODE_PASS_FILE="${OPENCODE_PASS_FILE:-/var/lib/devcontainer-webui/opencode.pass}"
[ -s "$OPENCODE_PASS_FILE" ] || { log "no password file - not starting opencode"; exit 0; }
grep -q '[^[:space:]]' "$OPENCODE_PASS_FILE" 2>/dev/null || { log "password file is whitespace-only or unreadable - not starting opencode"; exit 0; }

OPENCODE_SERVER_PASSWORD="$(cat "$OPENCODE_PASS_FILE")" || { log "cannot read the password file - not starting opencode"; exit 0; }
[ -n "$OPENCODE_SERVER_PASSWORD" ] || { log "empty password - not starting opencode"; exit 0; }
export OPENCODE_SERVER_PASSWORD
unset OPENCODE_PASSWORD

cd "${OPENCODE_DIR:-/}" || { log "cannot cd to ${OPENCODE_DIR:-/} - not starting opencode"; exit 0; }

ARGS=(serve --hostname 0.0.0.0 --port "${OPENCODE_PORT:-80}")

REAL="$(readlink -f "$BIN")"
run_server() {
  if [ "$(head -c 2 "$REAL")" = '#!' ]; then
    "$(cat /opt/webui/.node-bin)" "$REAL" "${ARGS[@]}"
  else
    "$BIN" "${ARGS[@]}"
  fi
}

backoff=1
while :; do
  started_at="$(date +%s)"
  run_server
  code=$?
  ran_for=$(( $(date +%s) - started_at ))
  log "opencode exited with code $code after ${ran_for}s"
  [ "$ran_for" -ge 30 ] && backoff=1
  sleep "$backoff"
  backoff=$((backoff * 2)); [ "$backoff" -gt 60 ] && backoff=60
done
```

- Rules: no `set -x`. No `exec` inside the loop (R11 needs the loop to survive a kill). No password in any argument.
- Rollback: delete the file.

S6. Dockerfile lines 150-154, add the launcher.
- Change: `COPY src/opencode-run.sh /usr/local/bin/opencode-run.sh` after line 152. Add the path to the `chmod +x` at line 154.
- Rollback: remove the two additions.

S7. src/cmd.sh. The file has `set -e` (line 3). `start_opencode` returns 0 on every path. `write_opencode_env` returns 1 on failure, and its only caller tests it with `if !`, so `set -e` does not stop cmd.sh.
- Add `write_opencode_env` and `start_opencode` after line 190. Call order at the end of the file: `apply_password` (195), `fix_home_ownership` (196), `start_opencode`, `start_webui` (197), `sshd -D` (199).
- `start_webui` stays as it is today. The `/tride` prefix needs no change in cmd.sh. Add only `echo "cmd.sh: starting web ui" >&2` before line 187 (check R7 reads it). `start_webui` does not read any opencode state, so a bad opencode password cannot stop it.
- Draft code (UNTESTED; test only on a disposable container; run check B1 after the build; the review is waived, D-U). Every statement that can fail is inside `if`, `||`, or an explicit `return 0`, because `set -e` is on (line 3):

```bash
write_opencode_env() {   # $1 = path of the installed password file
  local env_file="/run/devcontainer/opencode.env"
  local dir="${OPENCODE_DIR:-${HOST_HOME_DIR}/${SSH_USER}/workspace}"

  mkdir -p "$(dirname "$env_file")" 2>/dev/null || return 1
  {
    printf 'OPENCODE_PORT=%q\n' "${OPENCODE_PORT:-80}"
    printf 'OPENCODE_DIR=%q\n' "$dir"
    printf 'OPENCODE_PASS_FILE=%q\n' "$1"
  } > "$env_file" 2>/dev/null || { echo "cmd.sh: failed to write $env_file - opencode will not start" >&2; return 1; }
  chmod 644 "$env_file" 2>/dev/null || true
  return 0
}

# Fail closed for opencode only: no valid password, no opencode. The web UI is not affected.
start_opencode() {
  local src="/run/devcontainer/opencodepass"
  local state_dir="${WEBUI_STATE_DIR:-/var/lib/devcontainer-webui}"
  local dest="$state_dir/opencode.pass"
  local rc

  rm -f "$dest" 2>/dev/null || true            # never leave an old copy behind
  if [ "${OPENCODE_ENABLED:-false}" != "true" ]; then
    echo "cmd.sh: OPENCODE_ENABLED is not true - skipping opencode" >&2
    return 0
  fi
  if [ -d "$src" ] || [ ! -s "$src" ]; then
    echo "cmd.sh: no opencode password (file missing, a directory, or empty) - opencode NOT started" >&2
    return 0
  fi
  rc=0
  grep -q '[^[:space:]]' "$src" 2>/dev/null || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "cmd.sh: opencode password file holds only whitespace or cannot be read (grep exit $rc) - opencode NOT started" >&2
    return 0
  fi
  if ! mkdir -p "$state_dir" 2>/dev/null; then
    echo "cmd.sh: could not create $state_dir - opencode NOT started" >&2
    return 0
  fi
  chown "$SSH_USER:$SSH_USER" "$state_dir" 2>/dev/null || true
  chmod 700 "$state_dir" 2>/dev/null || true
  if ! ( umask 077; tr -d '\r\n' < "$src" > "$dest" ) 2>/dev/null; then
    echo "cmd.sh: could not install the opencode password - opencode NOT started" >&2
    rm -f "$dest" 2>/dev/null || true
    return 0
  fi
  if ! chown "$SSH_USER:$SSH_USER" "$dest" 2>/dev/null \
     || ! chmod 600 "$dest" 2>/dev/null \
     || ! grep -q '[^[:space:]]' "$dest" 2>/dev/null; then
    echo "cmd.sh: could not secure the opencode password file - opencode NOT started" >&2
    rm -f "$dest" 2>/dev/null || true
    return 0
  fi
  if ! write_opencode_env "$dest"; then
    return 0
  fi
  echo "cmd.sh: starting opencode" >&2
  runuser -l "$SSH_USER" -c /usr/local/bin/opencode-run.sh >&2 2>&1 &
  return 0
}
```

- Logic: opencode starts only after a valid copy exists. The launcher exits 0 when the file is missing or empty (S5), as a second barrier. The drafts print no password and write no secret to `/run/devcontainer/opencode.env` (mode 644). The `mkdir -p` and the error branch follow cmd.sh:139 and cmd.sh:150. `start_opencode` runs first because the user asked for that order. Nothing depends on it.
- OPTIONAL hardening, unrelated to opencode and not needed by this plan: `write_webui_env` writes its values unquoted (cmd.sh:142-149, for example `WEBUI_ADMIN_LOGINS` at 147). A value such as `x(@y`, which wizard.sh:263 accepts, would break the sourcing in webui-run.sh:11-15 and drop the later keys, including `WEBUI_REQUIRE_AUTH`. Replacing each `%s` with `%q` fixes it. Do it as a separate change. Check B25 tests it if done.
- Rollback: remove the two functions, the call, and the log line.

S8. src/installer/docker-compose.yml.
- `tride` volumes (after line 94): `- ./.opencodepass:/run/devcontainer/opencodepass:ro`.
- Opencode data volumes (D-V). In the `tride` volumes, after the `npm-global` line (line 95), add `- opencode-data:${HOST_HOME_DIR}/${SSH_USER}/.local/share/opencode` and, DEFAULT, `- opencode-state:${HOST_HOME_DIR}/${SSH_USER}/.local/state/opencode`. In the top-level `volumes:` block (lines 102-105: `ts-state`, `npm-global`, `webui-state`) add `opencode-data:` and `opencode-state:`. Paths are VERIFIED on opencode 2.0.26 only: `~/.local/share/opencode` holds `opencode.db`, `log`, `repos`, `shell`, `snapshot`; `~/.local/state/opencode` also exists. `~/.cache/opencode` stays unmounted (cache). `~/.config/opencode` is inside the `~/.config` bind mount (line 88).
  - Ownership: Docker creates a new named volume root-owned, and creates missing parents (`~/.local`, `~/.local/share`, `~/.local/state`) root-owned. `fix_home_ownership` (src/cmd.sh:107-127, VERIFIED by reading) already covers this. It runs at call-order line 196, before `start_opencode`. It loops over `$home_dir/*` and `$home_dir/.[!.]*` (line 118). `.local` is not itself a mount, so the loop runs `chown -R` on `.local` (line 122). That recursion reaches the nested volume mountpoints and their contents. So S7 needs NO new chown, only the call order (`fix_home_ownership` before `start_opencode`). Check R20 confirms it. Cost: the recursive chown walks the whole volume at each start, which is slow if the session database grows large.
  - Lifecycle: `docker compose down -v` deletes both volumes and so the session database (`opencode.db`) and the snapshots. `docker compose down` and `up --force-recreate` keep them.
- `tride` environment (lines 78-81): add `OPENCODE_ENABLED=${OPENCODE_ENABLED:-false}`, `OPENCODE_PORT=${OPENCODE_PORT:-80}`. Do not pass `OPENCODE_DIR` (an empty value would not be the workspace default). Do not pass the password. Do not change the `webui-state` volume target.
- Serve lines (replace line 44), inside the `if tailscale ip -4` branch, after `tailscale serve reset` (line 43). They use compose-side interpolation from `.env` (compose reads it at `docker compose up` and writes the values into the command text), so the `tailscale` container environment needs no new variable. A change in `.env` takes effect after `docker compose up -d` recreates the `tailscale` service:
  - `if [ "${WEBUI_ENABLED:-true}" = "true" ]; then tailscale serve --bg --http=80 --set-path=/tride "http://127.0.0.1:${WEBUI_PORT}/tride"; fi`
  - `if [ "${OPENCODE_ENABLED:-false}" = "true" ]; then tailscale serve --bg --http=80 --set-path=/ "http://127.0.0.1:${OPENCODE_PORT:-80}"; fi`
  - The `--set-path` syntax and the target-path behavior are REPORTED. Test T1 confirms them.
- Rollback: restore the single line 44, and remove the added volume and variables.

S9. src/installer/wizard.sh and .gitignore.
- Insert the opencode prompts after line 278 (the closing `fi` of the require-auth block). Do not insert after line 277 (inside the `else`). First set `OPENCODE_ENABLED=false` and `OPENCODE_PORT=80`, before any prompt. The later `.env` heredoc (wizard.sh:299-311) expands both, and wizard.sh:9 has `set -u`, so a default install that skips the port prompt would abort with "unbound variable". Then ask `OPENCODE_ENABLED` (default no) and, only if yes, `OPENCODE_PORT` (default 80). Show the security text from section 1 before the question.
- Add the password prompt after it, with the behavior in section 4.6. Use the pattern of lines 190-208 and the `confirm` helper (wizard.sh:46). Draft (UNTESTED; `die` is wizard.sh:11, `note` is wizard.sh:12; the password is never printed and never put in an argument list; check how `confirm` reads its answer before use):

```bash
# --- opencode password (asked only when opencode is on) ---
if [ -d .opencodepass ]; then
  rmdir .opencodepass 2>/dev/null || die ".opencodepass is a non-empty directory - remove it and re-run"
fi

opencode_password=""
if [ "$OPENCODE_ENABLED" = "true" ]; then
  existing_pw=""
  if [ -f .opencodepass ] && grep -q '[^[:space:]]' .opencodepass 2>/dev/null; then
    IFS= read -r existing_pw < .opencodepass || true   # built-in read: no argument list
  fi
  keep_existing=false
  if [ -n "$existing_pw" ] && confirm "Keep the existing opencode password?" "Y"; then
    keep_existing=true
    opencode_password="$existing_pw"
  fi
  while [ "$keep_existing" = false ]; do
    printf '  opencode password (hidden, min 12 chars): ' >&2
    IFS= read -rs opencode_password <&3 || { printf '\n' >&2; die "input ended unexpectedly - aborting"; }
    printf '\n' >&2
    if [ -z "$opencode_password" ]; then
      if [ -n "$existing_pw" ]; then opencode_password="$existing_pw"; break; fi   # blank keeps the old one
      note "opencode needs a password - try again"; continue
    fi
    if [[ "$opencode_password" =~ ^[[:space:]]*$ ]]; then
      note "a password of only spaces is not allowed - try again"; continue
    fi
    if [ "${#opencode_password}" -lt 12 ]; then
      note "minimum 12 characters - try again"; continue
    fi
    printf '  Confirm: ' >&2
    IFS= read -rs opencode_password_confirm <&3 || { printf '\n' >&2; die "input ended unexpectedly - aborting"; }
    printf '\n' >&2
    [ "$opencode_password" = "$opencode_password_confirm" ] && break
    note "passwords did not match - try again"
  done
  existing_pw=""
fi

# at the .sudopass write (lines 321-322): ALWAYS make sure the file exists
if [ -n "$opencode_password" ]; then
  ( umask 077; printf '%s\n' "$opencode_password" > .opencodepass )
elif [ ! -f .opencodepass ]; then
  ( umask 077; : > .opencodepass )                   # opencode off: zero bytes, nothing needed
fi
chmod 600 .opencodepass
```

  The keep branch sets `opencode_password` to the old value before the write, so a re-run never blanks the password. With opencode off the wizard asks nothing and leaves an existing file alone. A whitespace-only answer is rejected, never trimmed. `OPENCODE_ENABLED` is the answer of the switch prompt above (the variable name must match the wizard's). Never add `set -x`.
  Put the write next to the `.sudopass` write (lines 321-322). The file must always exist, because compose bind-mounts it.
- `.env` block (lines 307-310 region, before `EOF`): add `OPENCODE_ENABLED` and `OPENCODE_PORT`. Never the password.
- URL print (lines 346-348): print `http://<host>/tride/` for the web UI. If opencode is enabled, also print `http://<host>/`.
- .gitignore: add `.opencodepass` after line 11. src/installer/.gitignore (tracked, lines 1-5: `.env`, `.secret`, `*.pem`, `devcontainer_ed25519*`, `.sudopass`) also gets `.opencodepass` after line 5.
- .dockerignore: add `**/.opencodepass` after line 23 (`.sudopass`). The existing patterns are root-relative, and Dockerfile:153 copies the whole `src/installer` folder into the image, so the new file needs a recursive pattern. The same gap exists for `.env`, `.secret`, and `.sudopass` under `src/installer`. Fixing it for the other three files is out of scope here and is tracked in question 7.
- New file src/installer/.dockerignore (DEFAULT, question 7), four lines: `.env`, `.secret`, `.sudopass`, `.opencodepass`. Reason: the user's build context is the install folder (src/installer/docker-compose.yml:63, `context: .`) and that folder has no `.dockerignore` (setup.sh:61 extracts only `/opt/installer`, so the file must exist in src/installer to be extracted). src/installer/Dockerfile has no `COPY` (VERIFIED), so nothing reaches the user's image, but without the file the build sends the secret files to the Docker daemon. This file also travels in the image through Dockerfile:153. It does not affect the repo-root build.
- src/setup.sh line 41: add `.opencodepass` to the overwrite-warning list (`for f in Dockerfile docker-compose.yml wizard.sh .env .secret .sudopass .opencodepass`).
- Upgrade path: an install that runs the new compose without re-running the wizard gets a DIRECTORY at the `.opencodepass` bind-mount path (INFERRED: Docker creates a directory for a missing source). The next wizard run would then fail at its `printf` redirect under `set -euo pipefail` (wizard.sh:9). The wizard handles it before the write (the first lines of the draft: `rmdir`, or `die` if the directory is not empty). `start_opencode` also detects the directory and does not start opencode (the web UI is unaffected). The README (S11) says to re-run the bootstrap, then the new wizard, before `docker compose up -d`. (D-J).
- Existing stale text: wizard.sh:325 says the wizard wrote `serve.json`, which nothing writes. The fix is optional and outside this plan.
- Rollback: remove the prompts, the file write, the directory handling, the `.env` lines, the changed print, both .gitignore files, the .dockerignore lines, the new installer `.dockerignore`, and the setup.sh line.

S10. .github/workflows/publish.yml (D-E: minimal).
- Job `smoke` (lines 144-185; it tests the published image): add two steps.
  - Version: `image="${{ env.REGISTRY_IMAGE }}:${{ needs.merge.outputs.version }}"; v="$(docker run --rm "$image" opencode --version)"; test -n "$v"; echo "$v"`. Every existing smoke step sets `image=` the same way (publish.yml:152, 162, 169, 178, 184). Pass: a non-empty version. Fail: empty output or a non-zero exit.
  - Base href: `image="${{ env.REGISTRY_IMAGE }}:${{ needs.merge.outputs.version }}"; out="$(docker run --rm "$image" grep -o '<base href="[^"]*">' /opt/webui/web/browser/index.html)"; test "$out" = '<base href="/tride/">'`. Pass: exact match. Fail: any other text.
- Job `webui-e2e`: change the four `/api/me` probes (lines 238, 244, 251, 300) to `/tride/api/me`. The `/healthz` probes stay. The loopback check (lines 260-269) stays.
- Not changed (D-E): the order of `merge` and `smoke`, and the `paths` filter in ci.yml. The gap is tracked in a GitHub issue.
- Rollback: remove the two steps and restore the four URLs.

S11. README.md.
- Change the web UI URL at lines 77-90 to `http://tride/tride/`. Add a note about `/` (opencode), the opencode password, and the risks in section 1 (two independent logins, one origin).
- Add the opencode data volumes (D-V) to the install description: `opencode-data` and `opencode-state` keep session data across `docker compose up -d --force-recreate`; `docker compose down -v` deletes them. Opencode listens on port 80 (D-T); state that the Serve mounts route `/tride` to Node and `/` to opencode.
- Add an upgrade note. The `wizard.sh` and `docker-compose.yml` in the install folder are copies from the image of the last install, so running `./wizard.sh` again runs the OLD wizard. New wizard and compose files arrive only through the bootstrap (setup.sh:23 `TARGET`, and setup.sh:61, which extracts `/opt/installer` from the image). Upgrade steps: (1) re-run the bootstrap, (2) run the new `./wizard.sh` (it creates `.opencodepass`), (3) `docker compose up -d`. Failure mode: a new image with the OLD compose file still sends `/` to the Node port (the old Serve line has no path), and Node now serves only `/tride`, so the UI returns 404 until the bootstrap is re-run (D-J).
- Update the threat-model paragraph at README.md:148-154. It says anyone with a shell in the container can `curl 127.0.0.1:8088` with a forged identity header. Add: anyone with a shell as the service user can read `opencode.pass` (mode 600, owner `SSH_USER`). State that this adds no privilege beyond what the Docker socket and NOPASSWD sudo already give.
- Rollback: revert the text.

S12. Operator step: change the password.
- Re-run the wizard in the install folder (the "Keep the existing opencode password?" prompt; after an image upgrade, re-run the bootstrap first, S11), or edit `.opencodepass` (mode 0600), then run `docker compose up -d`. No step prints the password. The container copy is rewritten at every start (S7).
- Rollback: none.

## 8. Acceptance checks

Rules:

- No check reads `.secret`, `.sudopass`, `.opencodepass`, or `src/installer/.env`. That includes tools that read them for you: `docker compose config` and `docker compose up` read `.secret` through `env_file` (src/installer/docker-compose.yml:10-11). No check runs them. Checks that need the password read it inside the container (R3) or take it from a throwaway test value (T harness).
- Run T and R checks and draft-code tests only on a disposable host or container. Never run them against a running tride container.
- Every check lists a pass outcome and a fail outcome.
- [FAILS BEFORE THE CHANGE] means the check must fail now and pass after the named step. [PASSES BEFORE AND AFTER] means it must pass both times.
- In `docker exec` checks, variables expand inside the container, because the command is a single-quoted `sh -c` string.
- `<c>` is the tride container (`tride`). `<image>` is the built image tag. `<host>` is the Serve hostname.
- No password appears in any argument list. Checks that need it use a curl config on stdin (`curl -K -`) and the shell built-in `printf`.

### 8.1 Current state (run now)

- A1. `grep -n WORKDIR Dockerfile src/installer/Dockerfile` prints only `Dockerfile:19:WORKDIR /root` and `Dockerfile:105:WORKDIR /build`. Fail: any hit in src/installer/Dockerfile.
- A2. `sed -n 187p src/cmd.sh` prints the `runuser -l ... webui-run.sh` line. Fail: anything else.
- A3. `grep -nE '(^|[;&|[:space:]])(cd|pushd)[[:space:]]' src/cmd.sh src/webui-run.sh` prints nothing. Fail: any line. Limit: it does not see `.bashrc` and does not prove the runtime cwd (R1 does).
- A4. `sed -n 25p src/webui/api/src/main.ts` prints exactly `  await app.listen(port, '127.0.0.1');`. Fail: any other text.
- A5. `git grep -nI opencode -- . ':(exclude).secret' ':(exclude)*/.secret' ':(exclude).sudopass' ':(exclude)*/.sudopass' ':(exclude).env' ':(exclude)*/.env' ':(exclude).opencodepass' ':(exclude)*/.opencodepass'` searches tracked files only. While this document is untracked, it lists only Dockerfile lines 74 and 75. After this document is committed, it also lists lines of this document. Fail: any other file needs a review.
- A6. `grep -n HEALTHCHECK Dockerfile src/installer/Dockerfile src/installer/docker-compose.yml` prints nothing. Fail: any line.
- A7. `grep -nE "healthz|/api/me" .github/workflows/publish.yml` prints exactly these line numbers: 205 (comment), 219, 229 (step name), 232, 238, 244, 251, 265, 266, 287, 300. Probe lines: 219, 232, 238, 244, 251, 265, 266, 287, 300. Fail: a different set.
- A8. `grep -c "tailscale serve --bg" src/installer/docker-compose.yml` prints `1`. Fail: another number.
- A9. `grep -cE "this\.(get|mutate)" src/webui/web/src/app/core/api.client.ts` gives a rough method count (the 34 call sites are not recounted). Fail: not a plausible number near 34 (recount by hand).
- A10. `grep -n -e 'base href' src/webui/web/src/index.html` prints `6:  <base href="/">`. [PASSES NOW; MUST FAIL AFTER S4, where B5 replaces it]. Fail now: any other text.
- A11. `git grep -n "/api/" -- 'src/webui/api/test/*.e2e-spec.ts' | wc -l` prints `250` (before S2; after S2 the lines contain `/tride/api/` and B27 checks them). Fail: another number.
- A12. `grep -cE "this\.mutate<[A-Za-z]+>\('(post|delete)', '/api/git/" src/webui/web/src/app/core/api.client.ts` prints `14`. Fail: another number.
- A13. `grep -n -e '^\.env$' -e '^\.secret$' -e '^\.sudopass$' .gitignore` prints three lines (2, 3, 11). Fail: fewer lines (then fix section 3 and S9).
- A14. `grep -c mem_limit src/installer/docker-compose.yml` prints `1`. Fail: another number (then fix the memory note).
- A15. `npm view @opencode/cli version` prints a version (it was `2.4.4` on 2026-12-04). Needs network. Fail: an error.
- A16. `grep -n procps Dockerfile src/installer/Dockerfile` prints nothing, so `pgrep` is not in the image (R5 uses `/proc`). Fail: a hit.

### 8.2 Verify after build

All need a built image, a browser, or a tailnet node. All are UNVERIFIABLE-HERE. The user waived these checks as gates (D-U): implementation proceeds without them, and they run after the build.

Throwaway harness for T2 and T6 (save it in a scratch folder and run `bash oc-test.sh <image>`). The password is a throwaway test value, not a secret. It goes through an env file and stdin, never an argument list. The script cleans up by itself:

```bash
#!/bin/bash
set -u
image="$1"; pw="t2-throwaway"; port=80
tmp="$(mktemp -d)"
trap 'docker rm -f oc-t2 >/dev/null 2>&1; rm -rf "$tmp"' EXIT
printf 'OPENCODE_SERVER_PASSWORD=%s\n' "$pw" > "$tmp/t2.env"
docker run -d --rm --name oc-t2 --env-file "$tmp/t2.env" "$image" \
  /usr/local/bin/opencode serve --hostname 0.0.0.0 --port "$port" >/dev/null
sleep 5
cred() { printf 'user = "opencode:%s"\n' "$pw"; }
req()  { cred | docker exec -i oc-t2 curl -s -K - "$@"; }
base="http://127.0.0.1:$port"

echo "== T2 unauth (expect 401 and a WWW-Authenticate header)"
docker exec oc-t2 curl -si "$base/api/info" | head -n 12
echo "== T2 auth (expect 200, and no Set-Cookie with Secure)"
req -si "$base/api/info" | head -n 12

echo "== T2b Host header (UNVERIFIED: does opencode check Host? expect 200 for tride)"
req -o /dev/null -w 'host tride: %{http_code}\n' -H 'Host: tride' "$base/api/info"
req -o /dev/null -w 'host other: %{http_code}\n' -H 'Host: evil.example' "$base/api/info"

echo "== T6a control, same origin (expect 2xx)"
req -o /dev/null -w '%{http_code}\n' -X POST -H "Origin: $base" -H 'Content-Type: text/plain' "$base/api/session"
echo "== T6b foreign origin POST (expect 4xx)"
req -o /dev/null -w '%{http_code}\n' -X POST -H 'Origin: http://evil.example' -H 'Content-Type: text/plain' "$base/api/session"


echo "== T6c WebSocket upgrade"
id="$(req -X POST -H "Origin: $base" -H 'Content-Type: application/json' -d '{}' "$base/api/pty" | sed -n 's/.*"id":"\([^"]*\)".*/\1/p')"
echo "pty id: ${id:-NONE}"
for o in "$base" "http://evil.example"; do
  echo "origin $o:"
  cred | docker exec -i oc-t2 curl -si --max-time 3 -K - \
    -H 'Connection: Upgrade' -H 'Upgrade: websocket' -H 'Sec-WebSocket-Version: 13' \
    -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' -H "Origin: $o" \
    "$base/api/pty/$id/connect" | head -n 1
done
```

The routes (`/api/info`, `/api/session`, `/api/pty`), the response shape (`"id"`), and the cookie and `Origin` behavior are SOURCE.

- T1. Path routing. The Serve image is `tailscale/tailscale:latest` (src/installer/docker-compose.yml:4), so the behavior can change with the image. Re-run T1 whenever the image changes (question 1). On a tailnet node, add the two mounts by hand with the S8 commands (fixed ports, a built Node API, opencode running with a throwaway password). A status 200 alone proves nothing. A wrong path can still return `index.html` with 200, so each check reads the body or the content type.
  - T1a. `curl -s -w '\n%{http_code} %{content_type}\n' http://<host>/tride/api/me` prints a JSON body, then `200 application/json...` (default `WEBUI_REQUIRE_AUTH=false`; a tailnet client). Pass: both. Fail: HTML, a 404, or a 401 (Serve did not forward `/tride/api/me` as expected; try the Node target without a path).
  - T1b. `curl -s -w '\n%{http_code} %{content_type}\n' http://<host>/tride/api/unknown` prints a JSON body, then `404 application/json...`. Pass: both (the Node API answered, not opencode and not `index.html`). Fail: HTML, or another status.
  - T1c. `curl -s -w '\n%{http_code}\n' http://<host>/healthz` (no credentials). With `OPENCODE_ENABLED=true` the `/` mount forwards it to opencode, so the output is opencode's answer. With `OPENCODE_ENABLED=false` Serve answers 404. Pass: the output is NOT exactly `{"status":"ok"}` followed by `200` (that is the Node body, so Serve routed `/healthz` to Node). Record the status and body: that is what a client gets. Fail: exactly that Node output.
  - T1d. `/tride/` prints `200 text/html...`. `/tride` (no slash) prints `302` and a `Location: /tride/` header (the redirect in S2). Fail: `404` (the redirect is missing; `redirect: false` and the SPA pattern do not match `/tride`).
  - T1f. Opencode enabled but not running (stop it with the R11 kill, and keep the supervisor from restarting only if the test needs it; or start with `OPENCODE_DIR=/nonexistent` on a disposable host): `curl -s -o /dev/null -w '%{http_code}\n' http://<host>/` prints the status a user gets. Expected (INFERRED): `502`. Record it. Pass: a non-2xx status. Fail: `200` (something else answers).
  - T1e. `tailscale serve --help` lists `--set-path` and accepts it with `--http=80`. Fail: the flag is unknown.
- T2. opencode login over plain HTTP, the variable name and order, and the Basic user name. Run the harness. The user name `opencode` is DECIDED (D-F); this test confirms it on the installed version, because the image runs the latest npm release and a release can change it. Fail on user name: `401` for user `opencode` with the right password. Order test: start a throwaway server with `OPENCODE_PASSWORD` set to one throwaway value and `OPENCODE_SERVER_PASSWORD` to another; the login works with only one of them, which confirms which variable is read first (INFERRED from strings today). Pass: the unauthenticated request returns `401` with a `WWW-Authenticate` header (note its realm); the authenticated request returns `200`; no `Set-Cookie` has a `Secure` attribute. T2b (UNVERIFIED whether opencode checks the `Host` header): the harness sends `Host: tride` and `Host: evil.example`. Pass: `host tride` prints `200`, so the UI host name `tride` reaches opencode. Record the `host other` code (`200` means opencode does not check `Host`; `4xx` means it does, and the origin handling may differ, see V1). Fail: `host tride` is not `200`. The server was started with only `OPENCODE_SERVER_PASSWORD`, so a pass also confirms that variable name on the installed version. Fail: `200` without credentials, `401` with the right password (wrong variable name or user name), or a `Secure` cookie (browsers drop it over HTTP, so the login loops).
- T3. Flags and version of the latest image. `docker run --rm <image> /usr/local/bin/opencode --version` prints a version; record it. `docker run --rm <image> /usr/local/bin/opencode serve --help` lists `--hostname` and `--port`, and that `--hostname 0.0.0.0` is accepted (D-T). Pass: both. Fail: a missing flag. (This machine shows v2.0.26 with both flags, VERIFIED.)
- T4. Browser: open `http://<host>/tride/`. Pass: the page loads with no 404 asset, no browser login prompt appears, API calls go to `/tride/api/...`, and a terminal opens (WebSocket to `/tride/ws/term`). Fail: any 404, a prompt, or an `/api` call that reaches opencode.
- T5. opencode through Serve: open `http://<host>/`, log in, start a session, open a terminal. Pass: streaming and the WebSocket work. Fail: the stream stalls or the socket closes.
- T6. Foreign `Origin` rejection, without any `--cors` flag (D-S; the harness starts the server as the launcher does, with `--hostname 0.0.0.0` and no CORS flag). Run the harness. Pass: T6a prints `2xx` (control), T6b prints `4xx`, and in T6c the same-origin request returns `HTTP/1.1 101` while the foreign-origin request does not. Fail: T6a is not `2xx` (the route is wrong, so T6b and T6c mean nothing), T6b is `2xx` (opencode has no `Origin` check), or T6c returns `101` for the foreign origin. On a fail, opencode at `/` on the same hostname has the risk in section 1 (waived as a gate, D-U; the user decides then).
- V1. OPEN, UNKNOWN: whether opencode compares the browser `Origin` or `Host` (`http://<TS_HOSTNAME>`, port 80 through Serve) with its own listen address and port. The port is 80 (D-T), so such a comparison would match. With `--cors` dropped (D-S), a mismatch would show as rejected browser requests, for example a `403` on API calls from the UI while `curl` with credentials works. Check: open `http://<TS_HOSTNAME>/` in a browser on the tailnet, log in, and start a session. Pass: the UI works. If browser requests are still rejected, `--cors http://<TS_HOSTNAME>` is the remaining fix.
- V2. The opencode data paths are VERIFIED on 2.0.26 only (`~/.local/share/opencode`, `~/.local/state/opencode`, `~/.cache/opencode`, `~/.config/opencode`). On the installed (latest) version: `docker run --rm <image> sh -c 'runuser -l "$SSH_USER" -c "opencode --version; ls -d ~/.local/share/opencode ~/.local/state/opencode"''` after one session was started. Pass: both directories exist, and `opencode.db` is under the first. Fail: the data is elsewhere, so the volumes in S8 point at the wrong paths. Then run B29 and R20 with the new paths.
- V3. Port clash with Serve (UNVERIFIED). tailscaled runs in the tailscale container in the same network namespace (network_mode: service:tailscale, src/installer/docker-compose.yml:72). INFERRED from general knowledge, not checked: Serve intercepts tailnet traffic to port 80 inside tailscaled before a kernel listener sees it. Then opencode on `0.0.0.0:80` and Serve do not clash, and Serve reaches opencode at `127.0.0.1:80`. If Serve needs a kernel listener on the tailnet address instead, one of the two fails to bind. Check: `docker exec <tailscale container> tailscale serve status`; `curl -s -o /dev/null -w "%{http_code}" http://<TS_HOSTNAME>/tride/healthz` prints `200` (Node answers, so Serve routes). Symptom: the UI does not load, or a bind error `EADDRINUSE` in the opencode log. Fix: change the opencode port again, or bind opencode to `127.0.0.1:80`.
- V4. Privileged port (UNVERIFIED). The launcher runs as the service user. INFERRED, version dependent: Docker sets `net.ipv4.ip_unprivileged_port_start=0` inside containers, so a non-root user can bind port 80. The tride service shares the tailscale service namespace, so a needed sysctl goes on the tailscale service. Check: `docker exec <c> cat /proc/sys/net/ipv4/ip_unprivileged_port_start` prints `0` or `80` or lower. Symptom: `EACCES` in the opencode log and R2 prints `000`. Fix: the sysctl on the tailscale service, or `setcap cap_net_bind_service` on the opencode binary.
- V5. Opencode wins port 80 (UNVERIFIED; the main failure mode). Check: `curl -s -o /dev/null -w "%{http_code}" http://<TS_HOSTNAME>/tride/api/me` from a tailnet client prints `200` with a JSON body, and not `401` with `WWW-Authenticate` (opencode answered). Symptom: the web UI is unreachable and every path asks for the opencode password. Fix: change the opencode port, or restore a loopback bind.
- V6. Exposure (D-T). Opencode answers on every interface at port 80. The password is the only protection. Check: R13.

### 8.3 Static checks after the change

- B1. [FAILS BEFORE THE CHANGE, S5, S7] `bash -n src/opencode-run.sh && bash -n src/cmd.sh && bash -n src/installer/wizard.sh` prints nothing and exits 0. Fail: an error, or a missing file.
- B2. [FAILS BEFORE THE CHANGE, S4] `grep -c "apiUrl(" src/webui/web/src/app/core/api.client.ts` prints at least `5` (one definition, four uses). `grep -nE "http\.(get|post|patch|delete)<T>\(path" src/webui/web/src/app/core/api.client.ts` prints nothing. Fail: fewer than 5, or any line in the second command.
- B3. [FAILS BEFORE THE CHANGE, S4] `grep -n "}/ws/term" src/webui/web/src/app/core/terminal-socket.ts` prints nothing. Today it prints line 224. Fail: any line.
- B4. [FAILS BEFORE THE CHANGE, S4] `grep -cE '"(start_url|scope)": "\./"' src/webui/web/public/manifest.webmanifest` prints `2`. Today it prints `0`. Fail: another number.
- B5. [FAILS BEFORE THE CHANGE, S4] `grep -n -e 'base href' src/webui/web/src/index.html` prints `6:  <base href="/tride/">`. Fail: any other text.
- B6. [FAILS BEFORE THE CHANGE, S4; needs `node_modules`; starts no app] `cd src/webui/web && npm run build && grep -o '<base href="[^"]*">' dist/web/browser/index.html` prints `<base href="/tride/">`. Fail: any other base. Run it in a copy if `dist` must stay unchanged.
- B7. [FAILS BEFORE THE CHANGE, S2] `grep -n "setGlobalPrefix" src/webui/api/src/bootstrap.ts` prints a line that contains `'tride'` and `healthz`, and `grep -n "configureApp(" src/webui/api/src/main.ts` prints a line. Fail: either command prints no line.
- B8. [FAILS BEFORE THE CHANGE, S2] `grep -n "serveRoot" src/webui/api/src/app.module.ts` prints a line with `'/tride'`. Fail: no line.
- B9. [FAILS BEFORE THE CHANGE, S2] `cd src/webui/api && grep -n "WS_PATH = " src/terminal/terminal.ws.ts test/terminal-ws.e2e-spec.ts` shows `'/tride/ws/term'` in both files. Fail: `'/ws/term'` in either.
- B10. [PASSES BEFORE AND AFTER] The auth code has no behaviour change. Let `<base>` be the commit before the first S2 change (record it with `git rev-parse HEAD` before starting S2). `git diff -U0 <base> -- src/webui/api/src/auth | grep -E '^[-+]' | grep -vE '^(\+\+\+|---)' | grep -vE '^[-+][[:space:]]*(//|\*|/\*)' | grep -c .` prints `0` (only comment lines differ). Fail: a non-zero count.
- B11. [PASSES BEFORE AND AFTER] The WebSocket identity code is untouched (same `<base>` as B10). `git diff -U0 <base> -- src/webui/api/src/terminal/terminal.ws.ts | grep -E '^[-+]' | grep -vE '^(\+\+\+|---)' | grep -cE "headerLogin|ticketService|normalizeLogin|rejectUpgrade|isSameOriginUpgrade"` prints `0`. Fail: another number.
- B12. [FAILS BEFORE THE CHANGE, S2; needs `node_modules`; binds loopback test ports] `cd src/webui/api && npm run test && npm run test:e2e` exits 0, including the new spec test/prefix.e2e-spec.ts (calls `configureApp`): `/healthz` 200, `/tride/healthz` JSON 404, `/tride/api/me` JSON, `/tride/api/unknown` JSON 404, `/tride/` HTML, `/tride` 302, `/` 404, `/api/me` 404. The spec sets `WEBUI_STATIC_ROOT` to a temp folder with an `index.html` (S2), because the default static folder does not exist in tests. Fail: any failing spec.
- B13. [FAILS BEFORE THE CHANGE, S5] The launcher: `grep -c WEBUI_PORT src/opencode-run.sh` prints `0`; `grep -n -- "--port" src/opencode-run.sh` shows `OPENCODE_PORT`; `grep -n "set -x" src/opencode-run.sh` prints nothing and exits 1; `grep -n "^BIN=/usr/local/bin/opencode$" src/opencode-run.sh` prints a line; `grep -n "exec " src/opencode-run.sh` prints nothing. `grep -c '\[^\[:space:\]\]' src/opencode-run.sh` prints `1` or more (the whitespace test). `grep -c -e "--cors" -e "OPENCODE_CORS_ORIGIN" src/opencode-run.sh` prints `0` (D-S), and `grep -n -e "--hostname 0.0.0.0" src/opencode-run.sh` prints a line (D-T). Fail: any deviation, or a missing file (grep exit 2).
- B14. [UNVERIFIABLE-HERE; needs a built image; PASSES NOW] Decides N1, using the absolute path the launcher uses. `docker run --rm <image> test -x /usr/local/bin/opencode` exits 0 (fail: the path is wrong, so change S5). `docker run --rm <image> sh -c 'head -c 2 "$(readlink -f /usr/local/bin/opencode)" | od -An -tx1'` prints `7f 45` (ELF: run it directly) or `23 21` (a `#!` script: use the pinned Node). For a script only, `docker run --rm <image> sh -c '"$(cat /opt/webui/.node-bin)" "$(readlink -f /usr/local/bin/opencode)" --version'` prints a version. Fail: any other bytes, or the pinned Node cannot run the script.
- B15. [FAILS BEFORE THE CHANGE, S8] `grep -c "tailscale serve --bg" src/installer/docker-compose.yml` prints `2` (A8 printed `1`). `grep -c -e "--set-path=/tride" -e "--set-path=/ " src/installer/docker-compose.yml` prints `2`. `grep -n 'WEBUI_PORT}/tride"' src/installer/docker-compose.yml` prints a line. Fail: other numbers, or no line.
- B16. [FAILS BEFORE THE CHANGE, S7, S8, S9] Default is false: `grep -n "OPENCODE_ENABLED:-false" src/cmd.sh src/installer/docker-compose.yml` prints a line in both files. `grep -n "OPENCODE_ENABLED" src/installer/wizard.sh` prints a line, and `confirm` for it is called with the default `N`. Fail: a file is missing from the first output, or the wizard default is `Y`.
- B17. [FAILS BEFORE THE CHANGE, S8, S9] Password handling, static part: `grep -n "opencodepass" src/installer/docker-compose.yml` shows a line that ends with `:ro`. `grep -n "chmod 600 .opencodepass" src/installer/wizard.sh` prints a line. `grep -n "opencodepass" .gitignore` prints a line. `grep -nE '\$\{?opencode_password[^_]' src/installer/wizard.sh | grep -c -e '>&2' -e 'note ' -e 'echo '` prints `0` (no line that expands the password value writes to stderr or prints it). `grep -nE "OPENCODE_(SERVER_)?PASSWORD" src/cmd.sh src/installer/docker-compose.yml src/installer/wizard.sh` prints nothing. Fail: any deviation.
- B18. [FAILS BEFORE THE CHANGE, S7] `awk '/^start_opencode\(\)/,/^}/' src/cmd.sh | grep -nE "umask 077|chmod (0)?600"` prints at least one line. `awk '/^start_opencode\(\)/,/^}/' src/cmd.sh | grep -c "write_opencode_env"` prints `1` or more. Fail: no line, or `0`.
- B19. [FAILS BEFORE THE CHANGE, S6] `grep -n "opencode-run.sh" Dockerfile` shows one `COPY` and one `chmod`. Fail: fewer.
- B20. [FAILS BEFORE THE CHANGE, S10] `grep -n "opencode --version" .github/workflows/publish.yml` prints a line inside the `smoke` job (lines 144-185 plus the new lines), and `grep -c "/tride/api/me" .github/workflows/publish.yml` prints `4`. Fail: no line, or another count.
- B23. [FAILS BEFORE THE CHANGE, S7] Fail-closed for opencode only, static part: `awk '/^start_opencode\(\)/,/^}/' src/cmd.sh | grep -c "NOT started"` prints `4` or more. `awk '/^start_opencode\(\)/,/^}/' src/cmd.sh | grep -c 'rc=\$?'` prints `1` or more. `awk '/^start_webui\(\)/,/^}/' src/cmd.sh | grep -ci "opencode"` prints `0` (the web UI start does not depend on opencode). `grep -n "&& printf" src/cmd.sh` prints nothing (no `set -e` trap). Fail: a count below the minimum, a non-zero count where `0` is required, or a hit.
- B25. [OPTIONAL; only if the quoting hardening of S7 is done] `awk '/^write_webui_env\(\)/,/^}/' src/cmd.sh | grep -c "printf 'WEBUI_[A-Z_]*=%s"` prints `0`, and the same awk with `grep -c "=%q"` prints `8` or more. Fail: another count.
- B26. [PASSES BEFORE AND AFTER] The Node app ignores Basic. `git grep -n -i "authorization" -- src/webui/api/src ':!*.spec.ts' ':!*test*'` prints only the two comment lines (`auth/identity.middleware.ts:6` and `:71`). `git grep -n -i "www-authenticate" -- src/webui/api/src` prints nothing. `git grep -n -i -E "(log|warn|error|debug|verbose)\(.*(req|request)\.headers|console\.[a-z]+\(.*headers|JSON\.stringify\((req|request)" -- src/webui/api/src ':!*.spec.ts'` prints nothing (no header logging). Fail: any other hit (read it by hand: code that reads the header or logs headers breaks section 4.4 items 2 and 3).
- B24. [FAILS BEFORE THE CHANGE, S9] `grep -n "opencodepass" .dockerignore` prints a `**/.opencodepass` line. `grep -n "opencodepass" src/setup.sh` prints a line. `grep -n "opencodepass" .gitignore src/installer/.gitignore src/installer/.dockerignore` prints a line in each of the three files. `grep -n "\-d .opencodepass" src/installer/wizard.sh` prints a line. Fail: any missing line.
- B21. [PASSES BEFORE AND AFTER] `sed -n 75p Dockerfile` prints exactly `RUN npm install -g @opencode/cli` (D-D, unpinned). Fail: any version suffix.
- B22. [PASSES BEFORE AND AFTER] YAML sanity without any extra module: `grep -nP "\t" src/installer/docker-compose.yml` prints nothing (YAML forbids tab indentation), and `grep -c -e "^services:" -e "^volumes:" src/installer/docker-compose.yml` prints `2`. Limit: this does not prove the YAML is valid. Full validation happens when the implementer starts the stack, which this plan does not run. Fail: a tab line, or another count.

### 8.4 Runtime checks (all RUNTIME-ONLY)

Each check runs through `docker exec <c> sh -c '...'`, so variables expand inside the container. Exceptions: R4 and R7 (host `docker logs`), R9 (`docker exec` into the tailscale container), R13 (host curl to the container IP). The password file path is `/var/lib/devcontainer-webui/opencode.pass`.

Helper `FIND` (paste it at the start of each `sh -c` string that says FIND). It prints `<pid> <command line>` for each opencode server. It skips its own shell, and its own text does not contain the expanded pattern, so it cannot match itself:

`find_oc() { for d in /proc/[0-9]*; do p=${d#/proc/}; [ "$p" = "$$" ] && continue; c=$(tr "\0" " " < "$d/cmdline" 2>/dev/null); case "$c" in *"serve --hostname 0.0.0.0 --port ${OPENCODE_PORT:-80}"*) echo "$p $c";; esac; done; }`

- B27. [FAILS BEFORE THE CHANGE, S2] Existing e2e specs use the prefix (D-K). `git grep -n "/api/" -- 'src/webui/api/test/*.e2e-spec.ts' | grep -vc "/tride/api/"` prints `0`, and `git grep -c "/tride/api/" -- 'src/webui/api/test/*.e2e-spec.ts'` totals `250` (the A11 count). `git grep -h "createNestApplication" -- 'src/webui/api/test/*.e2e-spec.ts' | wc -l` equals `git grep -h "configureApp(" -- 'src/webui/api/test/*.e2e-spec.ts' | wc -l`. `git grep -n "WS_PATH = " -- src/webui/api/test` shows `'/tride/ws/term'`. Fail: a non-zero first count, a different total, or unequal counts.
- B29. [FAILS BEFORE THE CHANGE, S8] Opencode volumes (D-V): `awk '/^  tride:/,/^volumes:/' src/installer/docker-compose.yml | grep -c "opencode-data:"` prints `1` or more (the service mount), and `awk '/^volumes:/,0' src/installer/docker-compose.yml | grep -c "^  opencode-data:"` prints `1` (the top-level declaration). With `opencode-state` (DEFAULT) the same two counts hold for it. Fail: `0` in any of them.

- R1. Login shell cwd: `docker exec <c> sh -c '[ "$(runuser -l "$SSH_USER" -c pwd)" = "$HOST_HOME_DIR/$SSH_USER" ]'` exits 0. Fail: exit 1 (section 2 is wrong).
- R1b. Workspace writable by the service user: `docker exec <c> sh -c 'runuser -l "$SSH_USER" -c "test -w \"$HOST_HOME_DIR/$SSH_USER/workspace\""'` exits 0. Fail: exit 1 (the chown in `fix_home_ownership` did not cover the mountpoint; D1 needs a fix).
- R2. opencode requires a password: `docker exec <c> sh -c 'curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${OPENCODE_PORT:-80}/api/info'` prints `401`. Pass: `401`. Fail: `200` (no password) or `000` (no server).
- R3. Health with credentials: `docker exec <c> sh -c 'printf "user = \"opencode:%s\"\n" "$(cat /var/lib/devcontainer-webui/opencode.pass)" | curl -s -o /dev/null -w "%{http_code}" -K - http://127.0.0.1:${OPENCODE_PORT:-80}/api/info'` prints `200`. Fail: `401` (wrong password) or `000` (no server).
- R4. Password absent from the log, in plain and Basic-encoded form. The pattern file holds two lines, built with no blank line (`grep -v '^$'` removes any, because GNU grep matches every input line when the pattern file has an empty line). Step 1: `docker exec <c> test -s /var/lib/devcontainer-webui/opencode.pass` exits 0. Step 2 (positive control with a known sentinel; the password lines inside it come from the file): `docker exec <c> sh -c 'f=/var/lib/devcontainer-webui/opencode.pass; p=$(mktemp); { printf "%s\n" "$(cat "$f")"; printf "opencode:%s" "$(cat "$f")" | base64 -w0; printf "\n"; } | grep -v "^$" > "$p"; [ "$(grep -c "^$" "$p")" = 0 ] || exit 3; [ "$(wc -l < "$p")" -ge 2 ] || exit 3; printf "noise\n%s\nnoise\n" "$(cat "$f")" | grep -qF -f "$p" || exit 4; printf "noise\nx %s y\n" "$(printf "opencode:%s" "$(cat "$f")" | base64 -w0)" | grep -qF -f "$p" || exit 5; printf "noise only\nstill noise\n" | grep -qF -f "$p" && exit 6; rm -f "$p"; exit 0'` exits 0. It proves that a plain sentinel line is found, that a Basic-encoded sentinel line is found, and that unrelated lines are NOT found (so no blank pattern). Step 3: `docker logs <c> 2>&1 | docker exec -i <c> sh -c 'f=/var/lib/devcontainer-webui/opencode.pass; p=$(mktemp); { printf "%s\n" "$(cat "$f")"; printf "opencode:%s" "$(cat "$f")" | base64 -w0; printf "\n"; } | grep -v "^$" > "$p"; grep -qF -f "$p"; r=$?; rm -f "$p"; exit $r'` exits 1. Pass: steps 1 and 2 exit 0 and step 3 exits 1. Fail: step 2 exits 3, 4, 5, or 6 (the control is broken, so step 3 means nothing), step 3 exits 0 (the password or its Basic form is in the log), or step 3 exits 2 (grep error). (`mktemp` makes a mode-600 file; `printf` is a built-in, so no password is in an argument list of an external program.)
- R5. R5a: `docker exec <c> sh -c 'find_oc() { for d in /proc/[0-9]*; do p=${d#/proc/}; [ "$p" = "$$" ] && continue; c=$(tr "\0" " " < "$d/cmdline" 2>/dev/null); case "$c" in *"serve --hostname 0.0.0.0 --port ${OPENCODE_PORT:-80}"*) echo "$p $c";; esac; done; } find_oc' | grep -c .` prints `1` or more. Fail: `0` (no server). R5b: `docker exec <c> sh -c 'find_oc() { for d in /proc/[0-9]*; do p=${d#/proc/}; [ "$p" = "$$" ] && continue; c=$(tr "\0" " " < "$d/cmdline" 2>/dev/null); case "$c" in *"serve --hostname 0.0.0.0 --port ${OPENCODE_PORT:-80}"*) echo "$p $c";; esac; done; } find_oc | grep -qF -f /var/lib/devcontainer-webui/opencode.pass'` exits 1. Fail: exit 0 (the password is in a command line). `pgrep` is not used (A16).
- R6. Node API healthy on the raw root path: `docker exec <c> sh -c 'curl -fsS http://127.0.0.1:${WEBUI_PORT}/healthz'` prints `{"status":"ok"}`, with no credentials. Fail: any error.
- R7. Start order: `docker logs <c> 2>&1 | grep -n -e "cmd.sh: starting opencode" -e "cmd.sh: starting web ui"` prints the opencode line first. Pass: the opencode line number is smaller. Fail: the order is reversed, or a line is missing.
- R8. Password file: `docker exec <c> sh -c '[ "$(stat -c "%a %U" /var/lib/devcontainer-webui/opencode.pass)" = "600 $SSH_USER" ]'` exits 0. Fail: exit 1.
- R9. Serve state, one run per combination in section 4.5 (needs a tailnet node): `docker exec <tailscale-container> tailscale serve status` (find the name with `docker ps`; no check uses `docker compose`, which would read `.secret`). Pass: it lists exactly the mounts of that row (two, one `/tride`, one `/`, or none), and the `/tride` target ends in `/tride`. Fail: any other list.
- R10. Directory exposure. Control first: `docker exec <c> sh -c 'printf "user = \"opencode:%s\"\n" "$(cat /var/lib/devcontainer-webui/opencode.pass)" | curl -s -o /dev/null -w "%{http_code}" -K - http://127.0.0.1:${OPENCODE_PORT:-80}/api/fs/list'` must print `200`. If not, the route name is wrong and R10 means nothing. Test: the same command with `-H "x-opencode-directory: /etc"` added. The route and header are SOURCE. Pass: control `200` and test `400`, `401`, or `403` (not `404`). Fail: control not `200`, or test `200`. On a fail of the test, record the risk as accepted only if the user accepted it in question 3. Otherwise reject the option.
- R11. Restart with a listener: `docker exec <c> sh -c 'find_oc() { for d in /proc/[0-9]*; do p=${d#/proc/}; [ "$p" = "$$" ] && continue; c=$(tr "\0" " " < "$d/cmdline" 2>/dev/null); case "$c" in *"serve --hostname 0.0.0.0 --port ${OPENCODE_PORT:-80}"*) echo "$p $c";; esac; done; } old=$(find_oc | cut -d" " -f1 | head -n 1); [ -n "$old" ] || exit 2; kill "$old"; i=0; code=000; while [ $i -lt 15 ]; do sleep 1; code=$(curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${OPENCODE_PORT:-80}/api/info); new=$(find_oc | cut -d" " -f1 | head -n 1); [ "$code" = 401 ] && [ -n "$new" ] && [ "$new" != "$old" ] && exit 0; i=$((i+1)); done; exit 1'` exits 0. `kill` is the shell built-in. Fail: exit 2 (no server before the kill) or exit 1 (no new process with a listener within 15 s).
- R12. Switch off: with `OPENCODE_ENABLED` unset, `docker exec <c> sh -c 'find_oc() { for d in /proc/[0-9]*; do p=${d#/proc/}; [ "$p" = "$$" ] && continue; c=$(tr "\0" " " < "$d/cmdline" 2>/dev/null); case "$c" in *"serve --hostname 0.0.0.0 --port ${OPENCODE_PORT:-80}"*) echo "$p $c";; esac; done; } find_oc' | grep -c .` prints `0` (grep exits 1 on a zero count; read the number), and R9 (row true/false) shows one mount. Pass: both hold. Fail: a number above `0`, or a second mount.
- R13. Direct exposure is as designed (D-T; the old loopback-only check is removed). Use a plain `docker run` container with `OPENCODE_ENABLED=true` and a mounted password file, because a compose container has no own IP. `ip=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' <c>)`. Record, do not gate: `curl -s --max-time 5 -o /dev/null -w "%{http_code}" "http://$ip:<port>/api/info"` prints `401` (the port is reachable, and the password is the only protection), and the same request with the opencode credentials prints `200`. Fail: `000` (not reachable on the container address, so the bind is not `0.0.0.0`) or `200` without credentials. The Node port stays loopback only (publish.yml:260-269).
- R14. Password variable exposure (risk R-ENV): `docker exec <c> sh -c 'find_oc() { for d in /proc/[0-9]*; do p=${d#/proc/}; [ "$p" = "$$" ] && continue; c=$(tr "\0" " " < "$d/cmdline" 2>/dev/null); case "$c" in *"serve --hostname 0.0.0.0 --port ${OPENCODE_PORT:-80}"*) echo "$p $c";; esac; done; } n=$(find_oc | cut -d" " -f1 | head -n 1); w=$(for d in /proc/[0-9]*; do tr "\0" " " < $d/cmdline 2>/dev/null | grep -q "dist/ma""in.js" && echo ${d#/proc/}; done | head -n 1); a=$(tr "\0" "\n" < /proc/$n/environ | grep -c "^OPENCODE_SERVER_PASSWORD="); b=$(tr "\0" "\n" < /proc/$w/environ | grep -c "^OPENCODE_SERVER_PASSWORD="); echo "opencode=$a node=$b"'` prints `opencode=1 node=0`. Pass: exactly that. Fail: `node=1` (the Node app and every Tride terminal inherit the password), or `opencode=0` (the server has no password).
  - R14b. Children of opencode (the 2.0.26 binary is INFERRED from strings to strip both variables at three call sites; terminals not known). Start one terminal in opencode (T5), then: `docker exec <c> sh -c 'find_oc() { for d in /proc/[0-9]*; do p=${d#/proc/}; [ "$p" = "$$" ] && continue; c=$(tr "\0" " " < "$d/cmdline" 2>/dev/null); case "$c" in *"serve --hostname 0.0.0.0 --port ${OPENCODE_PORT:-80}"*) echo "$p $c";; esac; done; } n=$(find_oc | cut -d" " -f1 | head -n 1); for d in /proc/[0-9]*; do pp=$(sed "s/.*) //" "$d/stat" 2>/dev/null | cut -d" " -f2); [ "$pp" = "$n" ] && echo "${d#/proc/} $(tr "\0" "\n" < $d/environ 2>/dev/null | grep -c "^OPENCODE_\(SERVER_\)\?PASSWORD=")"; done'` prints one line per child with a count. Pass: every count is `0`. Fail: any count of `1` (the child inherits the password, so the risk R-ENV is real; D-R already accepts it, so record the result).
  - R14c. Exposure to the same user: `docker exec <c> sh -c 'find_oc() { for d in /proc/[0-9]*; do p=${d#/proc/}; [ "$p" = "$$" ] && continue; c=$(tr "\0" " " < "$d/cmdline" 2>/dev/null); case "$c" in *"serve --hostname 0.0.0.0 --port ${OPENCODE_PORT:-80}"*) echo "$p $c";; esac; done; } n=$(find_oc | cut -d" " -f1 | head -n 1); stat -c %U /proc/$n; runuser -l "$SSH_USER" -c "tr \"\0\" \"\n\" < /proc/$n/environ | grep -c ^OPENCODE_SERVER_PASSWORD="'` prints the service user name, then `1`. Pass: the first line equals `$SSH_USER` and the second is `1` (the same-user exposure in section 4.6 is real, as documented). Fail: another owner or `0` (the risk text in section 4.6 is wrong; correct it).
- R15. Prefix and unchanged auth on the raw Node port (a container with `WEBUI_REQUIRE_AUTH` unset): `docker exec <c> sh -c 'for u in /tride/api/me /tride/ /healthz /api/me /tride/healthz; do printf "%s " "$u"; curl -s -o /dev/null -w "%{http_code} %{content_type}\n" "http://127.0.0.1:${WEBUI_PORT}$u"; done'` prints `/tride/api/me 200 application/json...`, `/tride/ 200 text/html...`, `/healthz 200 application/json...`, `/api/me 404 ...`, `/tride/healthz 404 ...`. Pass: all five lines. Fail: any other status or type.
  - R15b. Basic credentials are ignored. Run the same request three ways and compare status and body: `docker exec <c> sh -c 'u=http://127.0.0.1:${WEBUI_PORT}/tride/api/me; a=$(curl -s -w "|%{http_code}" "$u"); b=$(printf "user = \"opencode:wrong-password\"\n" | curl -s -K - -w "|%{http_code}" "$u"); c=$(curl -s -H "Authorization: Basic !!!notbase64" -w "|%{http_code}" "$u"); h=$(curl -si "$u" -H "Authorization: Basic Zm9vOmJhcg==" | grep -ci "^www-authenticate"); [ "$a" = "$b" ] && [ "$a" = "$c" ] && [ "$h" = 0 ] && echo SAME'` prints `SAME`. Pass: `SAME` (no credentials, a wrong Basic header, and a malformed Basic header give the same status and body, and no `WWW-Authenticate` header appears). Fail: no output (the Node app reacts to the `Authorization` header).
- R16. Web UI unaffected when the opencode password install fails (disposable host only). Script, self-cleaning (`mode` is `dir` or `space`):

```bash
#!/bin/bash
set -u
image="$1"; mode="$2"
tmp="$(mktemp -d)"
trap 'docker rm -f oc-fail >/dev/null 2>&1; rm -rf "$tmp"' EXIT
mkdir "$tmp/dirpass"
extra=()
if [ "$mode" = space ]; then
  printf '            \n' > "$tmp/pass"                 # twelve spaces
else
  printf 'throwaway-password-12345\n' > "$tmp/pass"
  extra=(-v "$tmp/dirpass:/var/lib/devcontainer-webui/opencode.pass")   # the copy must fail
fi
docker run -d --name oc-fail -e WEBUI_ENABLED=true -e OPENCODE_ENABLED=true \
  -v "$tmp/pass:/run/devcontainer/opencodepass:ro" \
  ${extra[@]+"${extra[@]}"} "$image" >/dev/null
sleep 8
echo "== opencode port (expect 000: not started)"
docker exec oc-fail sh -c 'curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:${OPENCODE_PORT:-80}/api/info'
echo "== web ui on raw port (expect 200: still running)"
docker exec oc-fail sh -c 'curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:${WEBUI_PORT:-8088}/healthz'
echo "== log (expect 1 or more lines with NOT started)"
docker logs oc-fail 2>&1 | grep -c "NOT started"
```

  Pass for `dir` and for `space`: the first command prints `000`, the second prints `200`, and the last prints `1` or more (for `space`, `docker logs oc-fail 2>&1 | grep -c "only whitespace"` also prints `1` or more). Fail: the first prints another code (opencode started without a valid password), or the second prints another code (the web UI depends on the opencode password).
- R17. Missing host password with opencode on (disposable host only): start a container with a zero-byte host file: `tmp="$(mktemp -d)"; : > "$tmp/pass"; docker run -d --name oc-none -e WEBUI_ENABLED=true -e OPENCODE_ENABLED=true -v "$tmp/pass:/run/devcontainer/opencodepass:ro" <image>`. Wait 8 s. Pass: `docker logs oc-none 2>&1 | grep -c "no opencode password"` prints `1` or more, the opencode port prints `000`, and `/healthz` on the web UI port prints `200`. Fail: any other result. Afterwards: `docker rm -f oc-none; rm -rf "$tmp"`.
- R18. A directory at the password mount path (the upgrade case; disposable host only): `tmp="$(mktemp -d)"; mkdir "$tmp/d"; docker run -d --name oc-dir -e WEBUI_ENABLED=true -e OPENCODE_ENABLED=true -v "$tmp/d:/run/devcontainer/opencodepass:ro" <image>`. Wait 8 s. Pass: `docker logs oc-dir 2>&1 | grep -c "no opencode password"` prints `1` or more, `docker exec oc-dir sh -c 'curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${OPENCODE_PORT:-80}/api/info'` prints `000`, and the same command against `http://127.0.0.1:${WEBUI_PORT:-8088}/healthz` prints `200`. Fail: any other result. Afterwards: `docker rm -f oc-dir; rm -rf "$tmp"`.

- R19. Launcher with a missing directory (disposable host only). First define the throwaway password file: `tmp="$(mktemp -d)"; printf 'throwaway-password-12345\n' > "$tmp/pass"`. Then: `docker run -d --name oc-nodir -e OPENCODE_ENABLED=true -e OPENCODE_DIR=/nonexistent -v "$tmp/pass:/run/devcontainer/opencodepass:ro" <image>` (`$tmp/pass` is a throwaway password file). Wait 8 s. Pass: `docker logs oc-nodir 2>&1 | grep -c "cannot cd"` prints `1` or more, and `docker exec oc-nodir sh -c 'curl -s -o /dev/null -w "%{http_code}" http://127.0.0.1:${OPENCODE_PORT:-80}/api/info'` prints `000` (no listener). The Serve side is T1f. Fail: `0` log lines, or a listener. Afterwards: `docker rm -f oc-nodir; rm -rf "$tmp"`.

- R20. Opencode data survives a recreate (D-V; disposable host only). In a running compose container: `docker exec <c> sh -c 'd="$HOST_HOME_DIR/$SSH_USER/.local/share/opencode"; runuser -l "$SSH_USER" -c "test -w \"$d\" && echo kept > \"$d/r20.txt\""'` exits 0 (this also proves the service user can write, so `fix_home_ownership` covered the mount). Then `docker compose up -d --force-recreate`. Then `docker exec <c> sh -c 'cat "$HOST_HOME_DIR/$SSH_USER/.local/share/opencode/r20.txt"'` prints `kept`. Remove the file afterwards. Fail: the first command fails (ownership) or the file is gone (volume not mounted). `docker compose down -v` deletes it, by design.

## 9. Open questions for the user

Closed by decisions (section 0): URL move and PWA, prefix location, wizard password, version policy, CI gating, shared origin (D-G), allowlist scope (D-H), password storage (D-I), upgrade path (D-J), existing e2e specs (D-K), Serve in front (D-L), `--cors` dropped (D-S), opencode bind (D-T), blocking items waived (D-U, including the T6 fallback), opencode cwd (D-N), shared-password access (D-O), two logins (D-P), password policy (D-Q), R-ENV risk (D-R), opencode data volumes (D-V; the open choice of `opencode-state` is its DEFAULT).

1. Should the Serve image be pinned? src/installer/docker-compose.yml:4 uses `tailscale/tailscale:latest`, and T1 depends on REPORTED Serve behavior.
2. Where do provider API keys come from? Section 4.8: a key exported in the host `.bashrc.ext` (bind-mounted at src/installer/docker-compose.yml:84 and sourced from `.bashrc` by src/installer/Dockerfile:80-81) reaches interactive shells, so it may reach opencode's terminals (INFERRED). Is that acceptable, or must opencode's terminals be kept free of those keys?
3. May opencode open any directory a request names (R10)?
4. Is N1 acceptable (an ELF binary runs directly; a script launcher runs under the pinned Node)? Check B14 decides which applies.
5. Should the `tride` service get a `mem_limit`? opencode adds a large process, and no cap exists (A14).
6. Should `/` redirect to `/tride/` when `OPENCODE_ENABLED=false`? DEFAULT: no (Serve returns 404).
7. Existing gap, out of scope: `.dockerignore` patterns for `.env`, `.secret`, and `.sudopass` are root-relative, and Dockerfile:153 copies `src/installer` into the image. Should a follow-up add `**/` patterns for them? Also: should S9 add the new src/installer/.dockerignore (DEFAULT yes), so the user's build context, which is the install folder, stops sending the secret files to the Docker daemon?

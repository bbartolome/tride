#!/bin/bash
# Supervisor that keeps `opencode serve` alive alongside sshd and the web UI.
# Started by cmd.sh's start_opencode as the unprivileged SSH_USER, and only
# after cmd.sh has installed a valid password copy.
#
# Deliberately NOT `set -e`, for the same reason as webui-run.sh: this script
# exists to outlive a crashing child. Every path that gives up does so with an
# explicit `exit 0` - sshd and the container must stay up whatever happens
# here.
#
# Shell tracing must never be switched on in this file: a trace would write
# the password to the container log.
set -u

log() {
  echo "opencode-run.sh: $*" >&2
}

# Sourced as plain shell variables, NOT exported (no `set -a`, unlike
# webui-run.sh): opencode reads OPENCODE_* variables of its own, and the only
# one it is meant to receive from here is the password below.
if [ -r /run/devcontainer/opencode.env ]; then
  . /run/devcontainer/opencode.env
fi

# Absolute on purpose: the login shell puts ~/.n/bin and ~/.npm-global/bin
# first in PATH, so a bare name could resolve to a copy the user installed.
BIN=/usr/local/bin/opencode
if [ ! -x "$BIN" ]; then
  log "$BIN is missing or cannot be run - not starting opencode"
  exit 0
fi

PORT="${OPENCODE_PORT:-80}"
case "$PORT" in
  ''|*[!0-9]*)
    log "OPENCODE_PORT is not a number - not starting opencode"
    exit 0
    ;;
esac

# Fail closed, second barrier (cmd.sh checks first): opencode without a
# password would hand a shell-equivalent API to anything that can reach the
# port, so no usable password means no server at all. The default path must
# stay in lockstep with cmd.sh's start_opencode and the webui-state volume.
PASS_FILE="${OPENCODE_PASS_FILE:-/var/lib/devcontainer-webui/opencode.pass}"
if [ ! -f "$PASS_FILE" ] || [ ! -s "$PASS_FILE" ]; then
  log "no password file - not starting opencode"
  exit 0
fi
if ! grep -q '[^[:space:]]' "$PASS_FILE" 2>/dev/null; then
  log "password file is whitespace-only or unreadable - not starting opencode"
  exit 0
fi
if ! password="$(cat "$PASS_FILE" 2>/dev/null)"; then
  log "cannot read the password file - not starting opencode"
  exit 0
fi
case "$password" in
  *[![:space:]]*) ;;
  *)
    log "empty password - not starting opencode"
    exit 0
    ;;
esac

# The environment is the only channel: an argument would show up in `ps` for
# every user. OPENCODE_PASSWORD is dropped because opencode would prefer it
# over the variable set here, and a stray value from the user's profile would
# silently replace the password the operator chose.
export OPENCODE_SERVER_PASSWORD="$password"
password=""
unset OPENCODE_PASSWORD

# The cwd is only opencode's default project; it restricts nothing.
WORKDIR="${OPENCODE_DIR:-${HOME:-}/workspace}"
if ! cd "$WORKDIR"; then
  log "cannot cd to $WORKDIR - not starting opencode"
  exit 0
fi

# 0.0.0.0 so the browser origin (http://<host>, port 80) and the listen
# address agree. It also means every interface can reach this port directly,
# with the password as the only protection.
ARGS=(serve --hostname 0.0.0.0 --port "$PORT")

# The npm package has shipped both a native binary and a `#!` node script.
# A script must run under the pinned node, never the one PATH resolves to -
# same reasoning as webui-run.sh.
run_server() {
  local real node
  real="$(readlink -f "$BIN" 2>/dev/null)"
  [ -n "$real" ] || real="$BIN"

  if [ "$(head -c 2 "$real" 2>/dev/null)" = '#!' ]; then
    node="$(cat /opt/webui/.node-bin 2>/dev/null)"
    if [ -z "$node" ] || [ ! -x "$node" ]; then
      node="/usr/local/bin/node"
    fi
    "$node" "$real" "${ARGS[@]}"
  else
    "$BIN" "${ARGS[@]}"
  fi
}

# Restart loop with exponential backoff: 1s -> doubling -> capped at 60s,
# reset to 1s once the child has proven itself by running >= 30s. The server
# stays a child of this loop (it is never replaced by it), so killing the
# server brings it back.
backoff=1
while :; do
  started_at="$(date +%s)"
  run_server
  code=$?
  ended_at="$(date +%s)"
  ran_for=$((ended_at - started_at))

  log "opencode exited with code $code after ${ran_for}s"

  if [ "$ran_for" -ge 30 ]; then
    backoff=1
  fi

  log "restarting in ${backoff}s"
  sleep "$backoff"

  backoff=$((backoff * 2))
  if [ "$backoff" -gt 60 ]; then
    backoff=60
  fi
done

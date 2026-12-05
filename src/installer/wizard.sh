#!/usr/bin/env bash
#
# Runs on the HOST. Populates .env, .secret, .sudopass and .opencodepass,
# makes sure an SSH key can log in, and brings the stack up. Safe to re-run: existing answers become the
# defaults.
#
# Kept to bash 3.2 features, because that is what macOS still ships.

set -euo pipefail

die()  { printf 'wizard: %s\n' "$*" >&2; exit 1; }
note() { printf 'wizard: %s\n' "$*" >&2; }

# The bootstrap execs us with stdin already pointed at the terminal, but a
# direct ./wizard.sh run may not be. Bind fd 3 to the tty either way.
if [ -t 0 ]; then
  exec 3<&0
elif (exec 3</dev/tty) 2>/dev/null; then
  exec 3</dev/tty
else
  die "no terminal available for prompts - run ./wizard.sh from an interactive shell"
fi

command -v docker >/dev/null 2>&1 || die "docker is not installed or not on PATH"

cd "$(dirname "$0")"

[ -f docker-compose.yml ] || die "docker-compose.yml not found in $PWD"

# ---------------------------------------------------------------- helpers ---

# Last value wins, matching how compose itself reads .env.
env_get() {
  [ -f .env ] || return 0
  sed -n "s/^$1=//p" .env | tail -1
}

ask() { # ask VARNAME "prompt" "default"
  local __var="$1" __prompt="$2" __default="$3" __reply
  printf '  %s [%s]: ' "$__prompt" "$__default" >&2
  IFS= read -r __reply <&3 || { printf '\n' >&2; die "input ended unexpectedly - aborting"; }
  [ -n "$__reply" ] || __reply="$__default"
  printf -v "$__var" '%s' "$__reply"
}

confirm() { # confirm "prompt" "Y"|"N"  -> returns 0 for yes
  local __prompt="$1" __default="$2" __reply __hint
  if [ "$__default" = "Y" ]; then __hint="[Y/n]"; else __hint="[y/N]"; fi
  printf '  %s %s: ' "$__prompt" "$__hint" >&2
  IFS= read -r __reply <&3 || { printf '\n' >&2; die "input ended unexpectedly - aborting"; }
  [ -n "$__reply" ] || __reply="$__default"
  case "$__reply" in [yY]*) return 0 ;; *) return 1 ;; esac
}

# ------------------------------------------------------------------ config ---

printf '\n== tride setup ==\n\n' >&2
note "answers are written to .env (config) and .secret (credentials)"
printf '\n' >&2

default_user="$(env_get SSH_USER)";        [ -n "$default_user" ] || default_user="$(id -un)"
default_homedir="$(env_get HOST_HOME_DIR)"; [ -n "$default_homedir" ] || default_homedir="$(dirname "$HOME")"
default_tshost="$(env_get TS_HOSTNAME)"
[ -n "$default_tshost" ] || default_tshost="tride"
default_port="$(env_get SSH_PORT)";        [ -n "$default_port" ] || default_port="2222"
default_base="${BASE_IMAGE:-}"
[ -n "$default_base" ] || default_base="$(env_get BASE_IMAGE)"
[ -n "$default_base" ] || default_base="bbartolome/tride:latest"

ask SSH_USER      "Username inside the container" "$default_user"
ask HOST_HOME_DIR "Parent directory for its home" "$default_homedir"
ask TS_HOSTNAME   "Tailscale hostname"            "$default_tshost"
ask SSH_PORT      "Local loopback SSH port"       "$default_port"
ask BASE_IMAGE    "Base image"                    "$default_base"

case "$HOST_HOME_DIR" in
  /*) ;;
  *) die "HOST_HOME_DIR must be an absolute path (got '$HOST_HOME_DIR')" ;;
esac

# ----------------------------------------------------------------- ssh key ---

printf '\n== SSH key ==\n\n' >&2
note "the container is key-only; password login is disabled"

mkdir -p "$HOME/.ssh"
chmod 700 "$HOME/.ssh"

pubkeys=()
for pub in "$HOME"/.ssh/*.pub; do
  [ -f "$pub" ] && pubkeys+=("$pub")
done

printf '\n' >&2
i=1
for pub in ${pubkeys[@]+"${pubkeys[@]}"}; do
  printf '   %d) %s  (%s)\n' "$i" "$(basename "$pub")" "$(awk '{print $1}' "$pub")" >&2
  i=$((i + 1))
done
printf '   g) generate a new dedicated key (tride_ed25519)\n\n' >&2

chosen=""
generated=false
while [ -z "$chosen" ]; do
  if [ ${#pubkeys[@]} -gt 0 ]; then
    ask keychoice "Key to authorize (1-$((i - 1)), or g)" "1"
  else
    ask keychoice "No existing keys found - press enter to generate" "g"
  fi

  case "$keychoice" in
    [gG])
      keyfile="$HOME/.ssh/tride_ed25519"
      if [ -f "$keyfile" ]; then
        note "reusing existing $keyfile"
      else
        ssh-keygen -t ed25519 -N "" -C "tride" -f "$keyfile" >/dev/null
        note "generated $keyfile"
      fi
      chosen="${keyfile}.pub"
      generated=true
      ;;
    ''|*[!0-9]*)
      note "please enter a number from the list, or g"
      ;;
    *)
      if [ "$keychoice" -ge 1 ] && [ "$keychoice" -le ${#pubkeys[@]} ]; then
        chosen="${pubkeys[$((keychoice - 1))]}"
      else
        note "please enter a number from the list, or g"
      fi
      ;;
  esac
done

note "authorizing $(basename "$chosen")"

# The container reads this file through the bind-mounted ~/.ssh.
pubdata="$(cat "$chosen")"
touch "$HOME/.ssh/authorized_keys"
chmod 600 "$HOME/.ssh/authorized_keys"
if grep -qxF "$pubdata" "$HOME/.ssh/authorized_keys" 2>/dev/null; then
  note "already present in authorized_keys"
else
  printf '%s\n' "$pubdata" >> "$HOME/.ssh/authorized_keys"
  note "appended to authorized_keys"
fi

# Only offered when absent, so an existing entry is never rewritten.
if [ -f "$HOME/.ssh/config" ] && grep -qE '^[[:space:]]*Host[[:space:]]+tride[[:space:]]*$' "$HOME/.ssh/config"; then
  note "~/.ssh/config already defines 'Host tride' - leaving it alone"
  # Drift check only - never rewrite a user's ssh config silently. Finds the
  # first HostName line inside the 'Host tride' block and compares it
  # against the hostname just entered.
  existing_hostname_line="$(awk '
    /^[[:space:]]*Host[[:space:]]+/ {
      inblock = ($0 ~ /^[[:space:]]*Host[[:space:]]+tride[[:space:]]*$/)
    }
    inblock && !found && /^[[:space:]]*HostName[[:space:]]+/ {
      print NR ":" $0
      found = 1
    }
  ' "$HOME/.ssh/config")"
  if [ -n "$existing_hostname_line" ]; then
    existing_line_no="${existing_hostname_line%%:*}"
    existing_hostname="$(printf '%s\n' "${existing_hostname_line#*:}" | awk '{print $2}')"
    if [ -n "$existing_hostname" ] && [ "$existing_hostname" != "$TS_HOSTNAME" ]; then
      note "WARNING: ~/.ssh/config line $existing_line_no sets 'HostName $existing_hostname' but TS_HOSTNAME is now '$TS_HOSTNAME'"
      note "WARNING: update that line by hand if you want 'ssh tride' to reach the new hostname"
    fi
  fi
elif confirm "Add a 'Host tride' entry to ~/.ssh/config so 'ssh tride' works?" "Y"; then
  {
    printf '\nHost tride\n'
    printf '    HostName %s\n' "$TS_HOSTNAME"
    printf '    User %s\n' "$SSH_USER"
    printf '    IdentityFile %s\n' "${chosen%.pub}"
  } >> "$HOME/.ssh/config"
  chmod 600 "$HOME/.ssh/config"
  note "added 'Host tride' to ~/.ssh/config"
fi

# -------------------------------------------------------------- tailscale ---

printf '\n== Account password ==\n\n' >&2

note "used for sudo prompts and su; SSH login stays key-only"
note "leave blank to keep the account without a password"

while :; do
  printf '  Password for %s (hidden): ' "$SSH_USER" >&2
  IFS= read -rs sudo_password <&3 || { printf '\n' >&2; die "input ended unexpectedly - aborting"; }
  printf '\n' >&2

  if [ -z "$sudo_password" ]; then
    note "no password set - the account stays locked"
    break
  fi

  printf '  Confirm: ' >&2
  IFS= read -rs sudo_password_confirm <&3 || { printf '\n' >&2; die "input ended unexpectedly - aborting"; }
  printf '\n' >&2

  if [ "$sudo_password" = "$sudo_password_confirm" ]; then
    break
  fi
  note "passwords did not match - try again"
done

printf '\n== Tailscale ==\n\n' >&2

existing_authkey=""
if [ -f .secret ]; then
  existing_authkey="$(sed -n 's/^TS_AUTHKEY=//p' .secret | tail -1)"
fi

if [ -n "$existing_authkey" ]; then
  printf '  Tailscale auth key (hidden, enter to keep existing): ' >&2
else
  printf '  Tailscale auth key (hidden, enter to skip): ' >&2
fi
IFS= read -rs TS_AUTHKEY <&3 || { printf '\n' >&2; die "input ended unexpectedly - aborting"; }
printf '\n' >&2
[ -n "$TS_AUTHKEY" ] || TS_AUTHKEY="$existing_authkey"
[ -n "$TS_AUTHKEY" ] || note "no auth key set - tailscale will need 'tailscale up' run by hand"

# -------------------------------------------------------------- web ui ---

printf '\n== Web UI ==\n\n' >&2

default_webui_enabled="$(env_get WEBUI_ENABLED)"
[ -n "$default_webui_enabled" ] || default_webui_enabled="true"
if [ "$default_webui_enabled" = "true" ]; then default_webui_hint="Y"; else default_webui_hint="N"; fi

if confirm "Enable the web UI?" "$default_webui_hint"; then
  WEBUI_ENABLED=true
else
  WEBUI_ENABLED=false
fi

default_webui_port="$(env_get WEBUI_PORT)"; [ -n "$default_webui_port" ] || default_webui_port="8088"
WEBUI_PORT="$default_webui_port"

default_admin_logins="$(env_get WEBUI_ADMIN_LOGINS)"
if [ -z "$default_admin_logins" ] && command -v tailscale >/dev/null 2>&1; then
  # Best-effort only: parsed with sed, not jq - macOS has neither jq nor a
  # guaranteed python3. Pulls every LoginName out of the JSON status dump.
  default_admin_logins="$(tailscale status --json 2>/dev/null \
    | sed -n 's/.*"LoginName": *"\([^"]*\)".*/\1/p' \
    | sort -u | tr '\n' ',' | sed 's/,$//')"
fi

ask WEBUI_ADMIN_LOGINS "Admin logins (comma-separated Tailscale logins)" "$default_admin_logins"
WEBUI_ADMIN_LOGINS="$(printf '%s' "$WEBUI_ADMIN_LOGINS" | tr -d '[:space:]')"

if [ -z "$WEBUI_ADMIN_LOGINS" ]; then
  note "WARNING: no admin logins set - NOBODY will be able to use the web ui"
  note "fix later: edit WEBUI_ADMIN_LOGINS in .env, then 'docker compose up -d'"
else
  IFS=',' read -ra __webui_login_list <<< "$WEBUI_ADMIN_LOGINS"
  for __login in "${__webui_login_list[@]}"; do
    case "$__login" in
      ?*@?*) ;;
      *) die "invalid admin login '$__login' - expected the form user@example.com" ;;
    esac
  done
fi

default_require_auth="$(env_get WEBUI_REQUIRE_AUTH)"
if [ "$default_require_auth" = "true" ]; then default_require_auth_hint="Y"; else default_require_auth_hint="N"; fi

if confirm "Require Tailscale identity/allowlist auth for the web UI? (strongly recommended)" "$default_require_auth_hint"; then
  WEBUI_REQUIRE_AUTH=true
else
  WEBUI_REQUIRE_AUTH=false
  note "WARNING: web ui auth is disabled - anything that can reach the web ui is treated as admin"
  note "fix later: edit WEBUI_REQUIRE_AUTH=true in .env, then 'docker compose up -d'"
fi

# ---------------------------------------------------------------- opencode ---

printf '\n== opencode ==\n\n' >&2

# Set before any prompt: the .env heredoc below expands both under `set -u`,
# and the port prompt is skipped when opencode stays off.
OPENCODE_ENABLED=false
default_opencode_port="$(env_get OPENCODE_PORT)"
case "$default_opencode_port" in ''|*[!0-9]*) default_opencode_port=80 ;; esac
OPENCODE_PORT="$default_opencode_port"

# compose bind-mounts .opencodepass. If the stack was ever started before this
# file existed, Docker created a DIRECTORY in its place, and the write further
# down would fail. Dealt with here, before the operator types anything.
#
# opencode_pass_remount: set whenever the running container has to be
# recreated to see the password. `docker compose up -d` leaves a container
# alone when nothing in its config changed, a container only reads the
# password when it starts, and a container created around the directory keeps
# that mount until it is recreated.
opencode_pass_remount=false
if [ -d .opencodepass ]; then
  rmdir .opencodepass 2>/dev/null \
    || die ".opencodepass is a directory that cannot be removed (not empty, or in use) - run 'docker compose down', remove it and re-run"
  note "removed the empty directory .opencodepass (left by a bind mount)"
  opencode_pass_remount=true
fi

note "opencode is a second web app on the same hostname, at http://$TS_HOSTNAME/"
note "it gives whoever logs in a shell as $SSH_USER (sudo and the Docker socket included)"
note "ONE shared password is its only protection: the Tailscale allowlist of the"
note "web UI does not apply to it, and it listens on every interface of the container"

# The previous answer is the default, like every other prompt here: a re-run
# that is answered with Enter throughout must not switch opencode off. A first
# run defaults to no.
default_opencode_hint="N"
if [ "$(env_get OPENCODE_ENABLED)" = "true" ]; then default_opencode_hint="Y"; fi

if confirm "Enable opencode?" "$default_opencode_hint"; then
  OPENCODE_ENABLED=true
fi

opencode_password=""
if [ "$OPENCODE_ENABLED" = "true" ]; then
  # 80 is the port the browser itself uses for http://$TS_HOSTNAME, which is
  # why it is the default. The value ends up inside a shell command in
  # docker-compose.yml, so nothing but a port number is accepted.
  while :; do
    ask OPENCODE_PORT "Port opencode listens on inside the container" "$default_opencode_port"
    case "$OPENCODE_PORT" in
      ''|*[!0-9]*) note "please enter a port number"; continue ;;
    esac
    if [ "$OPENCODE_PORT" -lt 1 ] || [ "$OPENCODE_PORT" -gt 65535 ]; then
      note "please enter a port between 1 and 65535"; continue
    fi
    if [ "$OPENCODE_PORT" = "$WEBUI_PORT" ]; then
      note "port $WEBUI_PORT is the web UI's own - choose another"; continue
    fi
    break
  done

  note "the password is used for opencode only; the user name is 'opencode'"
  note "minimum 12 characters; stored in .opencodepass (mode 0600), never in .env"

  # Only the first line counts, which is also all cmd.sh installs. Read with
  # the built-in so the value never lands in an argument list.
  existing_pw=""
  if [ -f .opencodepass ] && grep -q '[^[:space:]]' .opencodepass 2>/dev/null; then
    IFS= read -r existing_pw < .opencodepass || true
    case "$existing_pw" in *[![:space:]]*) ;; *) existing_pw="" ;; esac
  fi

  keep_existing=false
  if [ -n "$existing_pw" ] && confirm "Keep the existing opencode password?" "Y"; then
    keep_existing=true
    opencode_password="$existing_pw"
  fi

  # Nothing is trimmed: a password with leading or trailing spaces is stored
  # as typed. Only an answer with no visible character at all is refused.
  while [ "$keep_existing" = false ]; do
    if [ -n "$existing_pw" ]; then
      printf '  New opencode password (hidden, min 12 chars, enter to keep existing): ' >&2
    else
      printf '  opencode password (hidden, min 12 chars): ' >&2
    fi
    IFS= read -rs opencode_password <&3 || { printf '\n' >&2; die "input ended unexpectedly - aborting"; }
    printf '\n' >&2

    if [ -z "$opencode_password" ]; then
      if [ -n "$existing_pw" ]; then
        opencode_password="$existing_pw"
        break
      fi
      note "opencode needs a password - try again"
      continue
    fi
    case "$opencode_password" in
      *[![:space:]]*) ;;
      *)
        note "a password of only spaces is not allowed - try again"
        continue
        ;;
    esac
    if [ "${#opencode_password}" -lt 12 ]; then
      note "minimum 12 characters - try again"
      continue
    fi

    printf '  Confirm: ' >&2
    IFS= read -rs opencode_password_confirm <&3 || { printf '\n' >&2; die "input ended unexpectedly - aborting"; }
    printf '\n' >&2

    if [ "$opencode_password" = "$opencode_password_confirm" ]; then
      break
    fi
    note "passwords did not match - try again"
  done

  # A replaced password: see opencode_pass_remount above.
  if [ -n "$existing_pw" ] && [ "$opencode_password" != "$existing_pw" ]; then
    opencode_pass_remount=true
  fi
  existing_pw=""
fi

# ------------------------------------------------- host-side mount sources ---

printf '\n== Host paths ==\n\n' >&2

# Docker creates a DIRECTORY for any missing bind-mount source, which silently
# breaks the entries that are meant to be files.
for f in .gitconfig .bashrc.ext; do
  if [ -d "$HOME/$f" ]; then
    die "$HOME/$f is a directory but must be a file - remove it and re-run"
  fi
  [ -e "$HOME/$f" ] || { touch "$HOME/$f"; note "created $HOME/$f"; }
done

for d in .ssh .cline .claude .config Cline .vscode-server workspace; do
  [ -e "$HOME/$d" ] || { mkdir -p "$HOME/$d"; note "created $HOME/$d/"; }
done

# ------------------------------------------------------------------ output ---

cat > .env <<EOF
# Written by wizard.sh - re-run it to change these.
SSH_USER=$SSH_USER
HOST_HOME_DIR=$HOST_HOME_DIR
HOME=$HOME
TS_HOSTNAME=$TS_HOSTNAME
SSH_PORT=$SSH_PORT
BASE_IMAGE=$BASE_IMAGE
WEBUI_ENABLED=$WEBUI_ENABLED
WEBUI_ADMIN_LOGINS=$WEBUI_ADMIN_LOGINS
WEBUI_PORT=$WEBUI_PORT
WEBUI_REQUIRE_AUTH=$WEBUI_REQUIRE_AUTH
OPENCODE_ENABLED=$OPENCODE_ENABLED
OPENCODE_PORT=$OPENCODE_PORT
EOF
chmod 644 .env

# env_file makes .secret mandatory, so it is written even when empty.
( umask 077; printf 'TS_AUTHKEY=%s\n' "$TS_AUTHKEY" > .secret )
chmod 600 .secret

# Always created, even when empty: compose bind-mounts this path, and Docker
# would otherwise materialise it as a directory. cmd.sh consumes the password
# on first start and truncates the file in place.
( umask 077; printf '%s\n' "$sudo_password" > .sudopass )
chmod 600 .sudopass

# Must always exist too, for the same bind-mount reason. Unlike .sudopass it
# is never truncated, by this script or by cmd.sh: every container start
# reads it again. So with opencode off, or the existing password kept, a file
# that is already there is left exactly as it is. Written with the built-in
# printf and a redirect: the password is never an argument of a process.
if [ -n "$opencode_password" ]; then
  ( umask 077; printf '%s\n' "$opencode_password" > .opencodepass )
elif [ ! -f .opencodepass ]; then
  ( umask 077; : > .opencodepass )
fi
chmod 600 .opencodepass

printf '\n' >&2
note "wrote .env, and .secret, .sudopass and .opencodepass (0600)"

# ------------------------------------------------------------------- start ---

printf '\n' >&2
if ! confirm "Build and start the stack now?" "Y"; then
  note "skipped - run 'docker compose build && docker compose up -d' when ready"
  if [ "$opencode_pass_remount" = true ]; then
    note "the opencode password file changed - also run 'docker compose up -d --force-recreate tride' to apply it"
  fi
  exit 0
fi

printf '\n' >&2
if ! docker compose build --pull; then
  note "build with --pull failed; retrying without it (a local base image?)"
  docker compose build
fi
docker compose up -d

if [ "$opencode_pass_remount" = true ]; then
  note "the opencode password file changed - recreating the container to apply it"
  docker compose up -d --force-recreate tride
fi

printf '\n' >&2
note "up. connect with:"
printf '    ssh tride\n' >&2
printf '    ssh -p %s %s@127.0.0.1      (loopback fallback)\n' "$SSH_PORT" "$SSH_USER" >&2
if [ "$WEBUI_ENABLED" = "true" ]; then
  printf '    http://%s/tride/      (web ui)\n' "$TS_HOSTNAME" >&2
fi
if [ "$OPENCODE_ENABLED" = "true" ]; then
  printf '    http://%s/      (opencode, user name: opencode)\n' "$TS_HOSTNAME" >&2
fi
printf '\n' >&2

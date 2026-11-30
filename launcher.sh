#!/usr/bin/env bash
# agent-sandbox-managed-wrapper-v9
set -euo pipefail

die() { printf 'agent-sandbox: %s\n' "$*" >&2; exit 2; }
agent=${0##*/}
case "$agent" in claude|codex|agy|agent-sandbox) ;; *) die 'Run install.sh to install the wrappers.' ;; esac
command -v docker >/dev/null || die 'Docker is required.'
agent_uid=$(id -u)
agent_gid=$(id -g)
[[ $agent_uid != 0 ]] || die 'Run as your regular, non-root user.'
image="agent-sandbox:dev-$agent_uid"
[[ $HOME == /* && $HOME != / ]] || die 'HOME must be an absolute user home directory.'
case "$HOME" in
  *','*|*'"'*|*$'\n'*|*$'\r'*) die 'Home paths cannot contain commas, quotes, or newlines.' ;;
esac

if [[ $agent == agent-sandbox ]]; then
  case "${1:-}" in
    --help|-h)
      cat <<'EOF'
Usage: agent-sandbox [COMMAND [ARG...]]
       agent-sandbox upgrade [all|agents|system|npm]

With no command, open a shell to install shared tools.
Upgrade targets (default: all):
  agents  Install the latest Codex, Claude Code, and Antigravity CLI releases.
  system  Upgrade installed Debian packages from configured repositories.
  npm     Update global npm packages within their declared version ranges.
  all     Upgrade the base OS, Node.js and Go, system packages, npm tools, and agents.

The full upgrade first updates Agent Sandbox from its registered Git checkout.
Changes are saved to the shared image only after a successful command.
EOF
      exit 0
      ;;
    upgrade)
      (( $# <= 2 )) || die 'Usage: agent-sandbox upgrade [all|agents|system|npm]'
      upgrade_target=${2:-all}
      case "$upgrade_target" in all|agents|system|npm) ;; *) die "Unknown upgrade target: $upgrade_target" ;; esac
      if [[ $upgrade_target != all ]]; then
        antigravity_installer=
        if [[ $upgrade_target == agents ]]; then
          antigravity_installer=$(cat "$HOME/.local/share/agent-sandbox/entrypoint.sh")
        fi
        set -- bash -euo pipefail -c '
        target=$1
        if [[ $target == all || $target == system ]]; then
          export DEBIAN_FRONTEND=noninteractive
          apt-get update
          apt-get -y upgrade
        fi
        if [[ $target == all || $target == npm ]]; then
          npm update --global
        fi
        if [[ $target == all || $target == agents ]]; then
          npm install --global --allow-scripts=@anthropic-ai/claude-code @openai/codex@latest @anthropic-ai/claude-code@latest
          bash -euo pipefail -c "$2" sandbox-install install-agy
          { codex --version; claude --version; agy --version; } > /opt/agent-versions.txt
        fi
      ' sandbox-upgrade "$upgrade_target" "$antigravity_installer"
      fi
      ;;
  esac
  command -v flock >/dev/null || die 'flock (util-linux) is required.'
  lock_dir="$HOME/.local/state/agent-sandbox"
  mkdir -p -- "$lock_dir"
  chmod 700 "$lock_dir"
  exec 9>"$lock_dir/tools.lock"
  flock -n 9 || die 'Another tool-installation or setup session is running.'
  if [[ ${upgrade_target:-} == all ]]; then
    upgrade_dir="$HOME/.local/share/agent-sandbox"
    [[ -f $upgrade_dir/upgrade.sh ]] || die 'Run the updated install.sh once to install full-upgrade support.'
    [[ -f $upgrade_dir/refresh-app.sh ]] || die 'Run install.sh once to enable application updates.'
    bash "$upgrade_dir/refresh-app.sh" "$upgrade_dir"
    bash "$upgrade_dir/upgrade.sh" "$agent_uid" "$agent_gid" "$upgrade_dir"
    exit $?
  fi
  tools_container="agent-sandbox-tools-$agent_uid"
  docker image inspect "$image" >/dev/null 2>&1 || die 'Run install.sh first.'
  if docker container inspect "$tools_container" >/dev/null 2>&1; then
    owner=$(docker container inspect --format '{{index .Config.Labels "agent-sandbox.kind"}}' "$tools_container")
    [[ $owner == tools-v3 ]] || die "Container name already in use: $tools_container"
  else
    # This trusted installer container has no project, home, socket, or state mounts.
    docker create --name "$tools_container" --label agent-sandbox.kind=tools-v3 \
      --init --user 0:0 --workdir /root --network bridge \
      --cap-drop ALL --cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER \
      --cap-add FSETID --cap-add SETUID --cap-add SETGID --cap-add SETFCAP \
      --security-opt no-new-privileges:true \
      --pids-limit 512 --memory 4g --memory-swap 4g --cpus 2 \
      --log-driver none --entrypoint /bin/sleep "$image" infinity >/dev/null
  fi
  cleanup_tools() { docker stop --time 5 "$tools_container" >/dev/null 2>&1 || true; }
  trap cleanup_tools EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  docker start "$tools_container" >/dev/null
  tool_args=(exec --interactive --user 0:0 --workdir /root
    --env HOME=/root --env GOBIN=/usr/local/bin --env NPM_CONFIG_PREFIX=/usr/local
    --env "TERM=${TERM:-xterm-256color}")
  if [[ -t 0 && -t 1 ]]; then tool_args+=(--tty); fi
  if (( $# == 0 )); then set -- bash; fi
  result=0
  docker "${tool_args[@]}" "$tools_container" "$@" || result=$?
  # Stop first so the snapshot excludes active processes and partial in-memory state.
  docker stop --time 5 "$tools_container" >/dev/null
  if (( result != 0 )); then
    printf 'Tool command failed (%s). Changes remain in the tools container but were not published.\n' "$result" >&2
    exit "$result"
  fi
  docker commit \
    --change "ENV HOME=\"$HOME\"" \
    --change "ENV CODEX_HOME=\"$HOME/.codex\"" \
    --change 'USER node' \
    --change 'WORKDIR /workspace' \
    --change 'ENTRYPOINT ["/usr/local/bin/agent-entrypoint"]' \
    --change 'CMD ["shell"]' \
    "$tools_container" "$image" >/dev/null
  printf 'Tools saved. Exit and relaunch running agents to use them; your terminal can stay open.\n' >&2
  exit 0
fi

# Locate the command without consuming or rewriting the user's arguments.
command_args=("$@")
command_index=0
while (( command_index < ${#command_args[@]} )); do
  case "${command_args[command_index]}" in
    -c|--config|-C|--cd|-p|--profile|--enable|--disable|-m|--model)
      command_index=$((command_index + 2)) ;;
    --config=*|--cd=*|--profile=*|--enable=*|--disable=*|--model=*|-c?*|-C?*|-p?*|-m?*)
      command_index=$((command_index + 1)) ;;
    *) break ;;
  esac
done
command_name=${command_args[command_index]:-}
auth_command=0
if [[ $agent == codex && ( $command_name == login || $command_name == logout ) ]]; then
  auth_command=1
fi

# Original absolute paths keep per-project session histories distinct.
if (( ! auth_command )); then
  project=$(pwd -P)
  host_home=$(cd -- "$HOME" && pwd -P)
  case "$project" in
    /|/home|/Users|/root|/etc|/usr|/var|/run|/proc|/sys|/dev|/tmp|/opt|/mnt|/media)
      die 'Choose a project directory, not a broad system directory.' ;;
  esac
  [[ $project != "$host_home" ]] || die 'Refusing to mount your entire home directory. cd into a project first.'
  case "$project" in
    *','*|*'"'*|*$'\n'*|*$'\r'*) die 'Project paths cannot contain commas, quotes, or newlines.' ;;
  esac
  [[ ! -f .git ]] || die 'Linked Git worktrees need external Git metadata. Use a standalone clone.'
else
  project=/tmp
fi
state="agent-sandbox-$agent-$agent_uid"
# Full application refreshes can introduce agy to an existing installation.
# Initialize its home without mounting project files or host credentials.
if [[ $agent == agy ]] && ! docker volume inspect "$state" >/dev/null 2>&1; then
  docker volume create "$state" >/dev/null
  docker run --rm --network none --read-only --user 0:0 \
    --cap-drop ALL --cap-add CHOWN --cap-add FOWNER \
    --security-opt no-new-privileges:true \
    --mount "type=volume,src=$state,dst=/state,volume-nocopy" \
    --entrypoint /bin/sh "$image" -c \
    'chown "$1:$2" /state && chmod 700 /state' sh "$agent_uid" "$agent_gid"
fi
docker volume inspect "$state" >/dev/null 2>&1 || die 'Persistent state volume is missing. Run install.sh first.'

# Browser OAuth listens on loopback inside the container. On Linux, sharing
# the host network for an explicit login makes that callback reachable by the
# host browser. Normal agent sessions keep their isolated bridge network.
network=bridge
if (( auth_command )) && [[ $command_name == login ]]; then
  network=host
  for option in "${command_args[@]:command_index+1}"; do
    case "$option" in
      --device-auth|--with-api-key|--with-access-token|status|help|--help|-h)
        network=bridge; break ;;
    esac
  done
fi
entrypoint_file="$HOME/.local/share/agent-sandbox/entrypoint.sh"
[[ -r $entrypoint_file ]] || die 'Run install.sh to refresh the installed entrypoint.'
case "$entrypoint_file" in
  *','*|*'"'*|*$'\n'*|*$'\r'*) die 'Installation paths cannot contain commas, quotes, or newlines.' ;;
esac

args=(run --rm --init --interactive
  --read-only --user "$agent_uid:$agent_gid"
  --cap-drop ALL --security-opt no-new-privileges:true
  --pids-limit 512 --memory 4g --memory-swap 4g --cpus 2
  --ulimit nofile=4096:4096 --shm-size 128m
  --network "$network" --log-driver none
  --workdir "$project"
  --entrypoint /bin/bash
  --mount "type=bind,src=$entrypoint_file,dst=/run/agent-sandbox-entrypoint.sh,readonly"
  --mount "type=volume,src=$state,dst=$HOME,volume-nocopy"
  --tmpfs /tmp:rw,exec,nosuid,nodev,size=1g,mode=1777
  --env "HOME=$HOME"
  --env "CODEX_HOME=$HOME/.codex"
  --env "TERM=${TERM:-xterm-256color}"
)
if (( ! auth_command )); then
  args+=(--mount "type=bind,src=$project,dst=$project,bind-recursive=disabled")
fi
# Share host skills, memories, and agent state on every launch. Keep the
# volume mounted underneath for all other home files and existing saved data.
host_state_dirs=(".$agent")
if [[ $agent == agy ]]; then host_state_dirs=(.gemini); fi
if (( ! auth_command )); then host_state_dirs+=(.agents); fi
for state_dir in "${host_state_dirs[@]}"; do
  host_state="$HOME/$state_dir"
  case "$host_state" in
    *','*|*'"'*|*$'\n'*|*$'\r'*) die 'Agent state paths cannot contain commas, quotes, or newlines.' ;;
  esac
  # Create directories as the invoking user, never as Docker's root user.
  if [[ ! -e $host_state && ! -L $host_state ]]; then
    (umask 077; mkdir -p -- "$host_state")
  fi
  [[ -d $host_state && -r $host_state && -w $host_state && -x $host_state ]] ||
    die "Agent state directory must be readable and writable: $host_state"
  host_state=$(realpath -- "$host_state")
  case "$host_state" in
    *','*|*'"'*|*$'\n'*|*$'\r'*) die 'Agent state paths cannot contain commas, quotes, or newlines.' ;;
  esac
  args+=(--mount "type=bind,src=$host_state,dst=$HOME/$state_dir,bind-recursive=disabled")
done
if [[ -t 0 && -t 1 ]]; then args+=(--tty); fi
# Reuse the host's existing SSH agent. Only the socket and known_hosts file are
# exposed, never private-key files or the host's SSH config. A read-only socket
# mount still permits authentication requests and other agent protocol operations.
if (( ! auth_command )); then
  case "${AGENT_SANDBOX_SSH:-1}" in 0|1) ;; *) die 'AGENT_SANDBOX_SSH must be 0 or 1.' ;; esac
  if [[ ${AGENT_SANDBOX_SSH:-1} == 1 && -n ${SSH_AUTH_SOCK:-} ]]; then
    [[ -S $SSH_AUTH_SOCK ]] || die 'SSH_AUTH_SOCK is not a socket. Refresh your SSH agent or set AGENT_SANDBOX_SSH=0.'
    ssh_socket=$(realpath -- "$SSH_AUTH_SOCK")
    case "$ssh_socket" in
      *','*|*'"'*|*$'\n'*|*$'\r'*) die 'SSH socket paths cannot contain commas, quotes, or newlines.' ;;
    esac
    args+=(--mount "type=bind,src=$ssh_socket,dst=/run/agent-sandbox/ssh-agent,readonly"
      --env SSH_AUTH_SOCK=/run/agent-sandbox/ssh-agent)
    known_hosts_in_container=/dev/null
    if [[ -f $HOME/.ssh/known_hosts ]]; then
      [[ -r $HOME/.ssh/known_hosts ]] || die 'Your known_hosts file is not readable.'
      known_hosts=$(realpath -- "$HOME/.ssh/known_hosts")
      case "$known_hosts" in
        *','*|*'"'*|*$'\n'*|*$'\r'*) die 'known_hosts paths cannot contain commas, quotes, or newlines.' ;;
      esac
      known_hosts_in_container=/run/agent-sandbox/known_hosts
      args+=(--mount "type=bind,src=$known_hosts,dst=$known_hosts_in_container,readonly")
    fi
    # Git reads this command directly; its paths/options are fixed container values.
    # Unknown hosts fail closed. Trust hosts on the host machine before launching.
    args+=(--env "GIT_SSH_COMMAND=ssh -F /dev/null -o IdentityAgent=/run/agent-sandbox/ssh-agent -o IdentityFile=none -o UserKnownHostsFile=$known_hosts_in_container -o GlobalKnownHostsFile=/dev/null -o StrictHostKeyChecking=yes -o BatchMode=yes -o ForwardAgent=no")
  fi
fi
# Resolve identity on the host, including repository and conditional config.
# Forward only identity fields, never the host Git config (which may contain
# credentials, helpers, signing commands, or paths unavailable in the sandbox).
if command -v git >/dev/null; then
  git_name=$(git config --get user.name || true)
  git_email=$(git config --get user.email || true)
  for role in AUTHOR COMMITTER; do
    for field in NAME EMAIL; do
      identity_var="GIT_${role}_${field}"
      if [[ $field == NAME ]]; then identity_value=$git_name; else identity_value=$git_email; fi
      identity_value=${!identity_var:-$identity_value}
      if [[ -n $identity_value ]]; then args+=(--env "$identity_var=$identity_value"); fi
    done
  done
fi
# Codex authentication is explicit: a host API key must never replace a saved
# ChatGPT login. API-key login still accepts the key through stdin.
case "$agent" in
  claude)
    if [[ -n ${ANTHROPIC_API_KEY:-} ]]; then args+=(--env ANTHROPIC_API_KEY); fi ;;
  agy)
    for variable in GEMINI_API_KEY GOOGLE_GEMINI_BASE_URL; do
      if [[ -n ${!variable:-} ]]; then args+=(--env "$variable"); fi
    done
    ;;
esac
# Docker is the isolation boundary. Its hardened namespace/seccomp settings can
# prevent Codex's nested bubblewrap sandbox from starting even benign commands.
# Config overrides retain on-request approvals and can be explicitly overridden
# by later user CLI options. Do not apply them to auth/help/version operations.
cli_args=("$agent")
if [[ $agent == codex ]]; then
  case "$command_name" in
    login|logout|help|--help|-h|--version|-V|completion) ;;
    *) cli_args+=(-c 'sandbox_mode="danger-full-access"' -c 'approval_policy="on-request"') ;;
  esac
fi
exec docker "${args[@]}" "$image" /run/agent-sandbox-entrypoint.sh "${cli_args[@]}" "$@"

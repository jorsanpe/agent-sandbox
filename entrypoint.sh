#!/usr/bin/env bash
set -euo pipefail
umask 077
# Find user-installed tools under the runtime home, including older shared images.
export PATH="$HOME/go/bin:$HOME/.local/bin:$PATH"

agent=${1:-shell}
if (( $# )); then shift; fi
case "$agent" in
  install-agy)
    # Internal image/tools setup command. Stage each release so the official
    # installer does not skip upgrades when /usr/local/bin/agy already exists.
    staging=$(mktemp -d)
    trap 'rm -rf -- "$staging"' EXIT
    curl -fsSL https://antigravity.google/cli/install.sh | bash -s -- --dir "$staging/bin"
    AGY_CLI_DISABLE_AUTO_UPDATE=true "$staging/bin/agy" --version
    install -m 0755 "$staging/bin/agy" /usr/local/bin/agy
    ;;
  codex)
    # Use saved credentials. API-key login is an explicit stdin operation;
    # inherited environment variables must not change the selected account.
    unset OPENAI_API_KEY
    exec codex "$@"
    ;;
  claude) exec claude "$@" ;;
  agy)
    # The executable lives on the read-only image. Use persistent file tokens
    # and the manual browser/code flow without a host keyring or callback port.
    export AGY_CLI_DISABLE_AUTO_UPDATE=true
    export AGY_CLI_FORCE_FILE_TOKEN_STORAGE=true
    export ANTIGRAVITY_REMOTE_OOB_AUTH=true
    exec agy "$@"
    ;;
  shell) exec bash "$@" ;;
  *) printf 'Unknown agent: %s\n' "$agent" >&2; exit 2 ;;
esac

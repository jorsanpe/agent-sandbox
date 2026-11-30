# Agent Sandbox

Agent Sandbox runs coding agents in isolated Docker containers to keep your
PC's sensitive files outside their reach. It mounts your current directory so
agents can work on your project without exposing your entire home directory.
Agents can modify or delete files in the mounted directory.

The project aims to integrate seamlessly with your usual workflow: launch
`claude`, `codex`, or `agy` from your terminal as you normally would, while
Agent Sandbox handles the containers, persistent settings, and shared
development environment.

The `claude`, `codex`, and `agy` commands start a separate container for each
session, with persistent agent settings and basic development software including Git,
Node.js, Go, Python, and build tools. All agents share a development image,
so additional tools installed once are available to all three.

## Installation

Requires Linux, Bash, `flock` (util-linux), Git, and a local Docker Engine
running and accessible to your regular user without `sudo`.

```bash
git clone https://github.com/jorsanpe/agent-sandbox.git
cd agent-sandbox
./install.sh
export PATH="$HOME/.local/bin:$PATH"
hash -r
```

Add the `export PATH` line to your `~/.bashrc` or `~/.zshrc`. The installer
creates `claude`, `codex`, `agy`, and `agent-sandbox` wrappers in `~/.local/bin`.
Move any unrelated files already using those names aside before installing,
and remove shell aliases or functions that override the wrappers.

Installation uses standard Linux `install` and `mkdir` commands for a per-user
setup, without `sudo`. It does not register a package with `apt` or `dpkg`.

| Location | Contents |
| --- | --- |
| `~/.local/bin` | Managed `claude`, `codex`, `agy`, and `agent-sandbox` commands |
| `~/.local/share/agent-sandbox` | Entrypoint, upgrade scripts, image definitions, and registered source path |
| `~/.local/state/agent-sandbox` | Lock file shared by installation, upgrades, tool changes, and uninstall |
| Docker storage | Shared tools images, tools containers, backups, and separate agent state volumes |

Keep the source checkout for self-updates and access to `uninstall.sh`. The
installer does not change your shell configuration automatically.

## Uninstall

If the setup does not suit your workflow, close your agent sessions and tools
shell, then run from the source checkout as your regular user:

```bash
./uninstall.sh
hash -r
```

This removes the managed commands and installed support files. Unrelated
commands, your source checkout, shell configuration, and Docker resources are
kept. Saved sessions, credentials, and custom tools remain available if you
reinstall with `./install.sh`; Docker disk space is not reclaimed by uninstalling.
The PATH entry can remain if you use `~/.local/bin` for other tools.

Uninstall uses `rm` for known support files and wrappers bearing the managed
marker, and `rmdir` for the support directory if empty. Unrelated files and
symlinked commands are left alone. It uses the same lock as installation and
upgrades, and leaves the lock file in place. Docker does not need to be running.
Run `./uninstall.sh --help` for a summary. To reclaim Docker storage, review and
remove the retained Agent Sandbox resources separately; deleting agent state
volumes also deletes saved sessions and credentials.

## Usage

Run an agent from the project directory you want it to work on:

```bash
cd ~/projects/my-project
codex
# Or:
claude
# Or Google Antigravity CLI:
agy
```

Arguments and piped input work as usual:

```bash
claude --resume
git diff | claude -p 'Review these changes'
```

### Codex login

From any directory in your host terminal, run:

```bash
codex login
```

Open the printed URL in your host browser. For this explicit browser login,
the Linux container uses host networking so the browser callback reaches
Codex. Login and logout do not mount your project or forward SSH.
Normal agent sessions use bridge networking. Credentials are saved in
your host's `~/.codex` folder; upgrades do not require another login.

For a remote machine or an account that supports device authentication, use
`codex login --device-auth` instead. `codex login status` checks the saved login.
See the [official authentication guide](https://developers.openai.com/codex/auth).

The wrapper ignores your host's `OPENAI_API_KEY`, so you can leave it set for
other tools without changing your saved ChatGPT login. To explicitly select
API billing, pass the key through stdin:

```bash
printenv OPENAI_API_KEY | codex login --with-api-key
```

Codex shares your host's `~/.codex` folder, including saved credentials.
Run `codex logout` to sign out of this shared account.
If the old wrapper switched you to API billing, run `codex login` once after
installing the updated wrappers to restore your ChatGPT login.

### Finding previous Codex sessions

Run `codex resume --all` to include sessions recorded in other project paths.
The launcher sets `HOME` to your host user's home path and `CODEX_HOME` to
`$HOME/.codex`, with your host's `~/.codex` mounted at the same absolute path,
including after upgrades.

Previous sandbox sessions and credentials in the Docker state volume are kept,
but the host folder mount hides them. They are not automatically copied or
merged into your host state. Keep the volume intact if you need that history.
For first installation or shell command caching, run the PATH export and
`hash -r` above in your existing terminal. Neither requires a new terminal.

### Claude login

Claude prompts for login on its first launch. You can also export
`ANTHROPIC_API_KEY` on the host. Claude shares the host's `~/.claude` folder;
its separate `~/.claude.json` file persists in the sandbox Docker volume.

### Antigravity CLI login

Run `agy` inside a project. Complete the first-launch setup, then open the
printed sign-in URL in your host browser and paste the authorization code back
into the terminal. The sandbox uses the manual remote sign-in flow and file
storage for tokens; it does not connect to your host keyring. Sign out using
`/logout` inside Antigravity.

Settings and file credentials persist in the mounted host `~/.gemini` directory.
This includes Antigravity settings under `~/.gemini/antigravity-cli` and shared
configuration under `~/.gemini/config`. A host keyring login is not imported;
complete sign-in inside the sandbox once.

For Gemini API billing, set `"modelProvider": "gemini"` in
`~/.gemini/antigravity-cli/settings.json` and export `GEMINI_API_KEY` before
running `agy`. The wrapper forwards this variable and optional
`GOOGLE_GEMINI_BASE_URL`; a key alone does not select API billing. See Google's
[authentication guide](https://antigravity.google/docs/install/).

Antigravity is installed with Google's
[official installer](https://antigravity.google/cli/install.sh) in
`/usr/local/bin/agy`. Background self-updates are disabled because the container
root filesystem is read-only; use `agent-sandbox upgrade agents` to update it.
For an existing installation, rerun `./install.sh` to add the `agy` wrapper and
CLI while retaining your shared tools image.

### Share host skills and memories

Agent folders mount automatically as writable directories on every launch.
Skills added on the host are available in the sandbox, and memories saved in
these folders persist directly on the host. No configuration is needed.

| Host directory | Container directory | Mounted for |
| --- | --- | --- |
| `~/.claude` | `$HOME/.claude` | Claude |
| `~/.codex` | `$HOME/.codex` | Codex, including login/logout |
| `~/.gemini` | `$HOME/.gemini` | Antigravity CLI |
| `~/.agents` | `$HOME/.agents` | All agents, except Codex login/logout |

Here `$HOME` is your host home path (for example, `/home/jordi-sanchez`).
The sandbox uses this as its home too; it does not mount your entire host home.
Run `bash install.sh` again to refresh existing wrappers and image home settings,
then exit and relaunch agents to pick up the change.

Missing directories are created with private permissions. These mounts include
the entire directory: skills, memories, settings, history, and any credentials
stored there can be read and changed by the agent. Project-local folders such
as `.claude` already persist through the project mount. Use paths inside the
mounted directories when installing skills or choosing where to save memories.

The remaining container home still uses the existing Docker volume. In
particular, Claude's `~/.claude.json` stays in that volume; the launcher does not
import that host file or its login settings. Host configuration containing
absolute paths or symlinks outside the mounted folders may need adjustment.

Existing volume state is kept, but hidden by the host folder mounts; it is not
copied or merged. Uninstalling does not remove the shared host folders.

### Git commit identity

The launcher forwards your host Git `user.name` and `user.email` as author and
committer environment variables. Repository config and conditional includes
are resolved in the project before launching the container. Explicit host
`GIT_AUTHOR_*` and `GIT_COMMITTER_*` identity variables take precedence.
Only these identity values are forwarded; your host Git configuration stays
on the host. Each new session picks up changes automatically.

Configure your default identity on the host once if needed:

```bash
git config --global user.name "Your Name"
git config --global user.email "you@example.com"
```

### Git over SSH

Git over SSH uses your host SSH agent when `SSH_AUTH_SOCK` is set. Load your
key with `ssh-add` and ensure the Git server is trusted in your host's
`~/.ssh/known_hosts` before starting a session. Private-key files stay on the
host; SSH config and aliases are not imported. Disable forwarding with:

```bash
AGENT_SANDBOX_SSH=0 codex
```

## Install new tools

Open the shared tools container from your host terminal:

```bash
agent-sandbox
```

Install packages as root inside that container, then exit successfully to save
them to the shared local image:

```bash
apt-get update
apt-get install -y jq
npm install -g pnpm
exit
```

You can also install a tool with a single command:

```bash
agent-sandbox npm install -g pnpm
```

New Claude, Codex, and Antigravity sessions use the updated image; restart
existing sessions to pick up the tools. No Dockerfile changes or manual rebuilds are needed.
Use `/usr/local` or `/opt` for shared installations; npm's global prefix and
Go's `GOBIN` are already configured for shared executables.

If an installation fails, its changes remain in the tools container but are
not saved to the shared image. Run `agent-sandbox` again, fix the problem, and
exit successfully. Avoid entering credentials there: its filesystem becomes
part of the shared image. Project files and agent login volumes are not mounted
in this container.

## Upgrades

From any host directory, as your regular user:

```bash
agent-sandbox upgrade
```

Exit any open tools shell first. The command fast-forwards the Git checkout
registered at installation, refreshes the application and host wrappers, then
upgrades the tools image. Keep that checkout available and clean; local edits,
diverged history, or a failed pull stop the upgrade.

The full upgrade migrates Bookworm images to Trixie and updates Node, Go,
Debian packages, global npm tools, and all three agents. Custom tools are carried
forward. The previous tools image and tools container are backed up; agent
login/settings volumes are preserved. Exit and relaunch running agents after
success. Your terminal window can stay open.

For smaller updates that leave the application and base runtimes unchanged:

```bash
agent-sandbox upgrade agents  # Latest Codex, Claude Code, and Antigravity CLI
agent-sandbox upgrade system  # Packages within the current Debian release
agent-sandbox upgrade npm     # Global npm packages within their version ranges
```

### One-time setup for older installations

If your installed launcher predates application self-updates, run this once
from your existing repository clone on the host:

```bash
git pull --ff-only
./install.sh
agent-sandbox upgrade
```

If you already installed the self-update version, use only
`agent-sandbox upgrade`. The PATH export and `hash -r` in the installation
instructions are needed when setting up command resolution, not on every upgrade.
If you move the source checkout, rerun `./install.sh` there to register its path.

See the [complete upgrade guide](UPGRADING.md) for verification, failure
recovery, image rollback, and custom definitions.

## Default tools

The default image is based on Debian 13 (Trixie) and includes:

| Tools | Purpose |
| --- | --- |
| OpenAI Codex, Claude Code, and Google Antigravity CLI | Coding agents, installed at their latest versions when the image is built |
| Node.js 24 LTS and npm | Run JavaScript and install Node.js packages |
| Go 1.27.2 | Build, test, and install Go programs |
| Python 3.13 and `venv` | Run Python and create isolated package environments |
| GCC 14, G++ 14, and Make (`build-essential`) | Compile C/C++ code and native dependencies |
| Git and OpenSSH client | Version control and SSH authentication |
| Bash | Shell scripts and interactive commands |
| ripgrep (`rg`) | Search project files quickly |
| curl and CA certificates | Download files and make HTTPS requests |
| procps (`ps`, `top`, etc.) | Inspect running processes |

Additional tools can be installed with `agent-sandbox` as described above.

## Sandbox scope

Agent containers run as your non-root UID/GID with a read-only root filesystem,
dropped Linux capabilities, and limits of 2 CPUs, 4 GiB RAM, and 512 processes.
Docker provides the sandbox boundary; the Codex wrapper disables its nested
sandbox and keeps approvals on request.

Agents can modify or delete files in the mounted project. Network access is
enabled, agent state is shared across that agent's projects, and a forwarded
SSH agent exposes its loaded identities. Each session also exposes
the agent folders listed above. Your entire host home and Docker socket are
not mounted. Use standalone project clones; linked Git worktrees are unsupported.

## Development checks

To verify credential persistence with real Docker and Codex, using only dummy
credentials in temporary state (no account or network access):

```bash
AGENT_SANDBOX_TEST_IMAGE=agent-sandbox:dev-$(id -u) python3 -m unittest discover -s tests -v
```

The Docker test checks explicit login, a second container reading the saved
credentials, and logout. Browser OAuth still requires a manual check with your
account; the automated tests verify its network routing and argument handling.

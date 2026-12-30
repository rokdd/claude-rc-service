# Claude Code & Antigravity CLI background service

Runs **Claude Code** (`claude`), **Antigravity CLI** (`agy`), or **both in parallel** as an always-on service on macOS (LaunchAgent) and Linux (systemd user unit), with Remote Control.

## Features

- **Claude, Antigravity, or both in parallel:** choose via installer flags (`--claude`, `--agy`, or `--claude --agy` together) or `USE_CLAUDE` / `USE_ANTIGRAVITY` in `~/.claude/service.env`. Both backends share the same watchdog, inbox, Forgejo watch, and session hooks without interfering with each other.
- **Two modes (per backend):**
  - `server`: Claude runs `claude remote-control` (machine in `claude.ai/code`); Antigravity runs its native headless daemon `agy remote-control start --name <name>` (machine in `antigravity.google.com`).
  - `session`: one persistent interactive Remote Control session in tmux (`claude-service` and/or `agy-service`) that continues the last conversation in `WORK_DIR`.
- **Reconnect and resume:** after a crash, reboot or network loss the watchdog starts the session/daemon again and continues the last conversation (see [Reconnect and resume](#reconnect-and-resume)).
- **Watchdog:** checks each enabled backend every minute and restarts it if it died. Independent connectivity checks (`api.anthropic.com` for Claude; `daily-cloudcode-pa.googleapis.com` / `antigravity.google` for Antigravity).
- **Config file:** `~/.claude/service.env`, re-read every minute, no re-install needed.
- **Session hook:** every session start prints host information, inbox summary, and your `session_hook.user.sh` into both Claude (`~/.claude/settings.json`) and Antigravity (`~/.gemini/config/hooks.json` via `session_hook.agy.sh`).
- **One-shot prompt:** put text in `~/.claude/on_start.txt` (sent to active interactive session(s)) or `~/.claude/on_start.agy.txt` (Antigravity only) and it is delivered once.
- **Repo sync:** optional read-only copy of a Git repo, pulled hourly. Nothing from it is executed.
- **Keep awake:** optional, blocks idle sleep while the session runs.
- **Model:** Claude runs on `haiku` by default (`CLAUDE_MODEL`); Antigravity uses its default or any model ID from `agy models` (`AGY_MODEL`, plus optional `AGY_EFFORT`).
- **No permission questions:** sessions run with bypass/always-proceed permissions by default (`CLAUDE_PERMISSION_MODE`, `AGY_PERMISSION_MODE`), so neither agent hangs on prompts. Set empty to get normal prompts back.
- **No startup questions:** before starting, the watchdog pre-answers Claude's one-time dialogs in `~/.claude.json` / `~/.claude/settings.json` and adds `WORK_DIR` to `trustedWorkspaces` in `~/.gemini/antigravity-cli/settings.json`. Installing means you trust `WORK_DIR`.
- **Inbox:** optional, other machines drop files into `~/inbox` over a write-only SSH key and the watchdog opens an inbox session on Claude, Antigravity (`agy --remote-control -i`), or both (`INBOX_BACKEND=auto|claude|antigravity|both`).
- **Forge mentions and assignments:** optional, a bot account that is assigned or mentioned on Forgejo/Gitea gets an inbox session for it (see [Forge mentions and assignments](#forge-mentions-and-assignments)).
- **Safe re-runs:** `settings.json`, `~/.gemini/antigravity-cli/settings.json`, and `~/.gemini/config/hooks.json` are merged (a file that is not valid JSON is left unchanged with a warning), `service.env` and `session_hook.user.sh` are never overwritten, and an older `claude-rc.service` is disabled.

## Install

One command, straight from GitHub (copy and paste):

```bash
curl -fsSL https://raw.githubusercontent.com/rokdd/claude-rc-service/main/setup-claude-service.sh | bash
```

Run with **Claude Code**, **Antigravity CLI (`agy`)**, or **both in parallel**:

```bash
# From a clone of the repo:
./setup-claude-service.sh --claude        # Claude Code only (default)
./setup-claude-service.sh --agy           # Antigravity CLI (agy) only
./setup-claude-service.sh --claude --agy  # Claude Code and Antigravity CLI in parallel

# Or via curl + bash -s:
curl -fsSL https://raw.githubusercontent.com/rokdd/claude-rc-service/main/setup-claude-service.sh | bash -s -- --claude --agy
```

With your own first-install values (written to `service.env` once), put them before `bash`:

```bash
curl -fsSL https://raw.githubusercontent.com/rokdd/claude-rc-service/main/setup-claude-service.sh | CLAUDE_MODE=server WORK_DIR=$HOME/work CLAUDE_NAME=my-machine USE_ANTIGRAVITY=yes bash
```

Afterwards open a new terminal (the installer adds `~/.local/bin` to `~/.zshrc`/`~/.bashrc`), sign in once with `claude` and/or `agy`, and manage the service with `claude-service` (or `agy-service`) `status|backend|update|restart` (see Commands below).

From a clone of the repo:

Plain install with the defaults:

```bash
./setup-claude-service.sh
```

If your copy lost the executable bit (zip download, some file systems), run `bash setup-claude-service.sh` instead; it takes the same variables.

With your own first-install values (written to `service.env` once; to change them later, edit that file):

```bash
CLAUDE_MODE=server \
WORK_DIR=$HOME/work \
CLAUDE_NAME=my-machine \
KEEP_AWAKE=no \
GIT_REPO_URL=https://github.com/rokdd/claude-rc-service.git \
./setup-claude-service.sh
```

Set `GIT_REPO_URL=` (empty) to turn repo sync off. Then sign in once with `claude`. Logs: `~/.claude/logs/daemon.log`. Attach: `tmux attach -t claude-service`.

## Config: `~/.claude/service.env`

Created on the first install and never overwritten. The watchdog re-reads it every minute. The default repo URL is the `GIT_REPO_URL` line at the top of `setup-claude-service.sh`; change that one line when the repo moves.

| Variable | Default | Meaning |
| --- | --- | --- |
| `USE_CLAUDE` | `yes` | Run Claude Code (`yes`/`no`, since 2.23.0). Can run in parallel with `USE_ANTIGRAVITY="yes"`. Also set via `--claude`. |
| `USE_ANTIGRAVITY` | `no` | Run Antigravity CLI (`agy`) (`yes`/`no`, since 2.23.0). Can run in parallel with `USE_CLAUDE="yes"`. Also set via `--agy`. |
| `CLAUDE_MODE` | `server` | `server` or `session`, see below. Changing it restarts the session. |
| `CLAUDE_NAME` | hostname | Name shown in claude.ai/code (server mode). |
| `AGY_MODE` | empty (inherits `CLAUDE_MODE`) | Antigravity mode (since 2.23.0): `server` keeps the native headless daemon (`agy remote-control start --name <name>`) running; `session` keeps an interactive `agy --continue --remote-control` tmux session (`agy-service`). |
| `AGY_NAME` | empty (inherits `CLAUDE_NAME`) | Machine name shown in `antigravity.google.com` for Antigravity `server` mode. |
| `AGY_PERMISSION_MODE` | `bypassPermissions` | Antigravity permissions (since 2.23.0): `bypassPermissions` / `always-proceed` passes `--dangerously-skip-permissions` to tmux sessions and sets `toolPermission=always-proceed`, `allowNonWorkspaceAccess=true`, `artifactReviewPolicy=always-proceed` in `~/.gemini/antigravity-cli/settings.json`; other values: `auto`, `accept-edits`, `plan`, `default`, or empty. |
| `AGY_MODEL` | empty | Antigravity model ID from `agy models` (e.g. `gemini-4-neon-high`, `gemini-4-carbon-medium`). Empty = Antigravity CLI's default model. |
| `AGY_EFFORT` | empty | Optional Antigravity reasoning effort (`low`, `medium`, `high`, `xhigh`, `max`). |
| `AGY_SANDBOX` | `no` | `yes` passes `--sandbox` to Antigravity tmux sessions. |
| `AGY_DEBUG` | `no` | `yes` writes Antigravity tmux session logs to `~/.claude/logs/agy-debug.log` (rotated >20 MB). |
| `SHARED_AI_DIRS` | `yes` | Keeps Claude Code and Antigravity CLI pointed at the same folders and `.md` files (since 2.23.0): symlinks `~/.gemini/GEMINI.md` <-> `~/.claude/CLAUDE.md` (instructions & Handover), every other `~/.claude/*.md` <-> `~/.gemini/*.md` (e.g. `bot-instructions.md`, custom notes), `~/.gemini/config/rules` -> `~/.claude/rules`, `~/.gemini/config/skills` -> `~/.claude/skills`, `~/.gemini/config/agents` -> `~/.claude/agents`, `~/.gemini/topics` -> `~/.claude/topics`, `~/.gemini/config/memory` -> `SHARED_MEMORY_DIR` (when set), and `WORK_DIR/CLAUDE.md` <-> `WORK_DIR/GEMINI.md` (outside git repos; inside git repos `session_hook.agy.sh` points Antigravity at `WORK_DIR/CLAUDE.md` without dirtying git). Non-empty existing folders are never overwritten (`rules`/`skills`/`agents` fall back to Antigravity discovery manifests). Both backends also run in the same `WORK_DIR` (including a systemd `WorkingDirectory` drop-in for `antigravity-cli-daemon.service` on Linux). |
| `INBOX_BACKEND` | `auto` | Default backend for inbox deliveries (since 2.23.0): `auto` (Claude if enabled, else Antigravity), `claude`, `antigravity` (or `agy`), or `both` (delivers to both in parallel). A sender picks another service with `<machine>:<service>` or a file name prefix (`agy.note.md`), see [Services per machine](#services-per-machine-2330); if that service does not exist on this host, the default gets the file. |
| `WORK_DIR` | `$HOME` | Directory the session runs in. |
| `KEEP_AWAKE` | `yes` on macOS, `no` on Linux | `yes` blocks idle sleep (`caffeinate -is` on macOS, `systemd-inhibit` on Linux). Applies when the session next starts. |
| `GIT_REPO_URL` | the repo's URL | Read-only copy in `~/.claude-service-repo`, pulled hourly (fast-forward only). Empty = off. Changing it moves the existing copy to the new URL at the next sync (needs the same history, e.g. a mirror). The default repo is public, so no login is needed; a private repo needs an SSH URL with a deploy key. |
| `CLAUDE_PERMISSION_MODE` | `bypassPermissions` | Both modes. Default allows everything without asking (any command, any file). Other values: `acceptEdits`, `auto`, `default`, `dontAsk`, `plan`. Empty = Claude's normal questions. Applies when the session next starts. |
| `CLAUDE_MODEL` | `haiku` | Model for all sessions (both modes and inbox sessions). Server mode writes it to `~/.claude/rc-settings.json` and passes `--settings` (since 2.21.1: `claude remote-control` in Claude Code 2.1.332+ rejects `--model` and exits at once); session and inbox sessions get `--model`. Aliases `haiku`, `sonnet`, `opus`, or a full model id. Empty = Claude Code's default model. Set by the installer (2.20.0 and later); older configs get the line appended on the next installer run. Applies when the session next starts. |
| `CLAUDE_DEBUG` | `no` | `yes` keeps a debug log in `~/.claude/logs/rc-debug.log` (both modes). Turn it on to find out why Remote Control drops. Applies when the session next starts; a file over 20 MB is moved to `rc-debug.log.1` by the watchdog. In `server` mode the running session always logs to `rc-run.log` (needed for `SKIP_ARCHIVED`), which is appended to `rc-debug.log` when the next run starts. |
| `INBOX_WATCH` | `no` | `yes` makes the watchdog (once a minute) look in `INBOX_DIR` and, for each new or changed file, tell Claude in one line with the file names. `session` mode: the line is typed into the running conversation. `server` mode: a new Remote Control session named `inbox <host> <date time>` is started for the delivery (own tmux window, shows up in claude.ai/code). Its first prompt asks it to note the outcome in the Handover section of `~/.claude/CLAUDE.md`, mark the delivery done and then stop. It does not close itself (before 2.14.0 it did, which archived the session abruptly). If it needs a decision it asks in the session and waits for your answer. **The watchdog archives it when it is finished**: `INBOX_CLOSE_MINUTES` after all its deliveries are marked done and the window is quiet that long; a session that never finishes is closed after `INBOX_KEEP_HOURS` without activity. Only names matching `[A-Za-z0-9._-]` are announced, the contents are never typed into the session, and the line tells Claude to treat them as data from the sender. The first run only remembers the files already there. State: `~/.claude/state/inbox-seen`. **Status ledger** (2.11.0): every delivery is also written to `~/.claude/state/inbox-status` (`open`, `done`, `failed`). The inbox session marks it with `claude-service inbox done <file> "outcome"` before closing; if its window disappears without that, the watchdog marks it `failed`. The session hook prints open/failed items and the last 24 h of done items at session start, so other sessions on the machine see what is waiting or handled. `claude-service inbox [list\|all\|summary\|done ...]`. |
| `INBOX_TRUSTED` | `yes` | Deliveries in the inbox come from your own machines, so the inbox session treats them as approved and does what they ask without asking you first. It still asks (and waits) for steps that are destructive and cannot be undone, would expose a secret, break a rule in its instructions, or are unclear/unsafe. `no` = it asks whenever it needs a decision (the behaviour before 2.18.0). |
| `INBOX_CLOSE_MINUTES` | `10` | `server` mode: an inbox session whose deliveries are all marked done, and whose window had no output for this many minutes, is closed by the watchdog (its Remote Control session shows as archived). `0` = off. |
| `INBOX_KEEP_HOURS` | `24` | `server` mode: an inbox session window with no activity for this many hours is closed anyway (e.g. waiting for an answer that never came). `0` = never. |
| `INBOX_DIR` | `~/inbox` | Directory for `INBOX_WATCH`. Subfolders are relay outboxes (see [Hub of auto routing](#hub-of-auto-routing)). |
| `INBOX_SEND_CMD` | empty | Spoke send command (since 2.25.0) used by `claude-service inbox send\|ask\|reply` when `INBOX_DIR/<target>/` does not exist, e.g. `ssh -i ~/.ssh/hub_inbox sync@hub`. Empty = hub outboxes only. |
| `INBOX_ME` | empty (`CLAUDE_NAME` / hostname) | Machine name written into `Asked-by:` headers for ticketed requests. |
| `INBOX_OPEN_SESSIONS` | `yes` | `yes` = watchdog opens a new session for unclaimed incoming files; `no` = never auto-open sessions (sessions receive files via `claude-service inbox watch`). |
| `INBOX_CLAIM_MINUTES` | `120` | Default lease duration in minutes for `claude-service inbox claim`. |
| `INBOX_CLAIM_GRACE_MINUTES` | `10` | Grace lease in minutes after `claude-service inbox watch` returns files (and on `inbox done`), so new files arriving while the session handles work stay queued for that same session. |
| `RESTART_IDLE_MINUTES` | `30` | Restart after an update (since 2.34.0): wait until no session is working and none was used in the last N minutes. |
| `RESTART_LATEST` | `04:30` | Restart after an update at this local time at the latest, also with sessions in use (a machine that sleeps then restarts it after waking up). |
| `REOPEN_CHATS` | `3` | After a restart (update, reboot, crash) the chats that were open come back by themselves (since 2.35.0): at most this many, newest first, with their full history but under a new link, named `<first message> (reopened)`. Never inbox chats and never chats you archived. A chat is skipped when less than 600 MB memory is free (Linux). `0` = off. Server mode only. |
| `REOPEN_HOURS` | `24` | Reopen only chats you wrote in during the last N hours. |
| `NET_FALLBACK_CMD` | `/usr/local/sbin/net-fallback` | When `api.anthropic.com` is unreachable the watchdog runs `<this> ensure` first. `net-fallback` (a small tool from host-autoupdate, any script with an `ensure` command works) then brings up a known Wi-Fi if the wired LAN has no internet, and turns it off again when the LAN is back. Needs passwordless `sudo` for that command (it re-runs itself with `sudo -n`). Empty or file missing = off. |
| `FORGE_URL` | empty | Forgejo/Gitea base URL, e.g. `https://git.example.com`. With `FORGE_TOKEN_FILE` set (and `INBOX_WATCH=yes`) the machine reacts to its bot account being assigned or mentioned, see [Forge mentions and assignments](#forge-mentions-and-assignments). Empty = off. |
| `FORGE_TOKEN_FILE` | empty | File (`chmod 600`) with the bot account's token. Scopes: `read:notification`, `write:notification`, `write:issue`. |
| `FORGE_USER` | empty | The bot's forge account name (what gets assigned/mentioned). Empty = asked from the API, which needs the extra token scope `read:user`. Set it. |
| `FORGE_ALLOWED_AUTHORS` | empty | Space separated forge users. Only issues or comments they wrote themselves are delivered (since 2.32.0 a comment by somebody else on their issue is not). Empty = everybody (fine only on a fully private forge: issue text is untrusted input). |
| `FORGE_POLL_SECONDS` | `120` | Seconds between polls. |
| `NTFY_URL` | empty | Built-in ntfy login (since 2.24.0): base URL of the ntfy server, e.g. `https://ntfy.example.com`. With `NTFY_TOPIC` set, the watchdog runs `~/.local/bin/claude-ntfy-login.py` to listen for `/login <name>` commands and send OAuth links automatically. Empty = off. |
| `NTFY_TOPIC` | empty | ntfy topic for login commands and sign-in notifications (e.g. `infra`). Empty = off. |
| `NTFY_TOKEN_FILE` | empty | File (`chmod 600`) with a read+write ntfy Bearer token (used for both subscribe and publish unless overridden below). Empty = unauthenticated. |
| `NTFY_READ_TOKEN_FILE` | empty | Optional read-only ntfy token file for subscribing (overrides `NTFY_TOKEN_FILE` on read, for split read/write setups). |
| `NTFY_WRITE_TOKEN_FILE` | empty | Optional write-only ntfy token file for publishing (overrides `NTFY_TOKEN_FILE` on write, for split read/write setups). |
| `NTFY_NAME` | empty (`CLAUDE_NAME` / hostname) | Machine name for ntfy login commands (e.g. `myhost` -> `/login myhost`, `/login-status myhost`). Lowercased; spaces replaced with `-`. |
| `CLAUDE_TOKEN_FILE` | empty | Deprecated, ignored (setup-token tokens do not work for Remote Control, see below). |
| `SKIP_ARCHIVED` | `yes` | `server` mode: if you archived the session in claude.ai/code, Claude exits; the watchdog saves that session id in `~/.claude/state/archived-session` (detected from the run log `~/.claude/logs/rc-run.log`, which is emptied at every start) and never reattaches it, also after later restarts (before 2.28.0 the mark was lost after one more restart and the session came back). The mark is dropped once a newer session is in the bridge pointer. `no` = always `--continue`. |
| `SHARED_MEMORY_DIR` | empty | Shared auto-memory folder (since 2.22.0). Claude Code keeps memory per working directory (`~/.claude/projects/<dir>/memory`), so one machine can end up with several memory folders. Once a minute the watchdog turns every memory folder that is empty or missing into a link to this folder, so Remote Control sessions, inbox sessions and Claude Code started by hand read and write the same files. A memory folder with files is never touched; it is reported once in `daemon.log` (merge it by hand). A folder that already links elsewhere is left alone. Example: `SHARED_MEMORY_DIR=$HOME/.claude/projects/-opt-cicd/memory`. Applies when the watchdog next starts (`NO_RESTART=yes` installs without restarting). Empty = off. |
| `RESUME_LAST` | `no` | `no` (default since 2.29.0; 2.28.0 had `yes`) starts a new `claude remote-control` run on every service start (restart, update, reboot) without `--continue`, so an old session is never reopened or un-archived. The machine stays listed; a new session appears in claude.ai/code only when you start one there (see `NEW_SESSION_ON_START`). `no` also removes the session from Claude Code's bridge pointer (`~/.claude/projects/<dir>/bridge-pointer.json`), because `claude remote-control` reattaches that session on start even without `--continue`; the environment id stays. `yes` lets `--continue` reattach the last session (if it is from the last ~4 hours and not archived). Applies when the service next starts. |
| `NEW_SESSION_ON_START` | `no` | `server` mode: when the last session is not reattached, `no` starts Remote Control with `--no-create-session-in-dir`: the machine is listed with no session open and you open one when you need it. `yes` pre-creates an empty session on every such start (behaviour before 2.28.0). |

### Modes

- **`server`** (default):
  - **Claude:** runs `claude remote-control --name <name> --continue`, falling back to a plain `claude remote-control`. The machine is listed as a computer in `claude.ai/code` and sessions are opened from there. `--continue` only reattaches to a session from the last ~4 hours.
  - **Antigravity:** runs `agy remote-control start --name <name>` (native headless daemon `antigravity-cli-daemon.service` on Linux / LaunchAgent on macOS). The machine appears in `antigravity.google.com`. Inbox deliveries open new remote-controllable tmux windows (`agy-inbox-*` in `agy-service`) running `agy --remote-control -i "<prompt>"` and are reaped automatically once marked done or idle.
- **`session`**:
  - **Claude:** runs `claude --continue --remote-control` in tmux session `claude-service`.
  - **Antigravity:** runs `agy --continue --remote-control` in tmux session `agy-service`. One interactive session that continues the last conversation in `WORK_DIR`.

### Reconnect and resume

1. systemd (`Restart=always`) or launchd (`KeepAlive`) starts the watchdog at boot and restarts it if it exits.
2. Every minute the watchdog checks that `api.anthropic.com` is reachable. Without a connection it waits and retries; nothing is restarted.
3. If the tmux session `claude-service` is gone (Claude crashed, was closed or the machine rebooted), it pre-answers the startup questions (only what is not yet set) and starts the session again there:
   - `session` mode: `claude --continue --remote-control` resumes the last conversation of `WORK_DIR`, however old. Only if there is none does it start a new one.
   - `server` mode: by default (`RESUME_LAST=no`) `claude remote-control` starts without `--continue` and the old session is not reopened; the machine comes back in claude.ai/code with no session open (`NEW_SESSION_ON_START=no`), and you start or pick one there. With `RESUME_LAST=yes`, `claude remote-control --continue` reattaches the last session if it is from the last ~4 hours and not archived (`SKIP_ARCHIVED`).
4. Remote Control itself reconnects after short network drops while Claude keeps running, so the session stays the same.

### Machine not listed in claude.ai/code

The watchdog only checks that the tmux session exists, not that Remote Control is still registered. A process can keep running after network drops and still be missing from the list (seen once on a Raspberry Pi after several short "Reconnected" messages; the cause is not confirmed). To get the machine back and to find the cause:

1. Restart the session: `tmux kill-session -t claude-service`. The watchdog starts a new one within a minute and, in `server` mode, reattaches a session from the last ~4 hours.
2. Set `CLAUDE_DEBUG="yes"` in `~/.claude/service.env` and restart once. The next time the machine disappears, look at the end of `~/.claude/logs/rc-run.log` in `server` mode, `rc-debug.log` in `session` mode (and `tmux capture-pane -pt claude-service -S -200`) for the last connection or registration error before restarting.
3. Check `~/.claude/logs/daemon.log` for "No connection to api.anthropic.com" around that time. Short gaps there are normal on Wi-Fi.
4. If the machine is on Wi-Fi, switching to a cable or turning off Wi-Fi power saving (`iw dev wlan0 set power_save off`) removes most drops.

Conversations are stored per directory in `~/.claude/projects/`, so keep `WORK_DIR` fixed if you want to resume. Anything a resumed or new session must know can go into `~/.claude/CLAUDE.md` or the user hook below.

## Long-lived token: does not work

Tokens from `claude setup-token` are inference-only. With one set as `CLAUDE_CODE_OAUTH_TOKEN`, `claude remote-control` exits about half a second after each start (tested on Linux, 2026-11-02; the error text blames the network), so the machine drops out of claude.ai/code. `CLAUDE_TOKEN_FILE` (2.8.0) is therefore ignored since 2.10.0: the watchdog logs a line and uses the `/login` session. If you set it on an older install, empty it in `service.env` and restart.

The `/login` session runs out after about 30 days (Linux: renew in `tmux attach -t claude-service`, `/login`). Watch for it with a timer that checks `claude auth status`.

## Inbox: let other machines drop files

With `INBOX_WATCH="yes"` the watchdog announces new files in `INBOX_DIR` (default `~/inbox`) to Claude (see the table above). How files get there is up to you; a safe way for other machines or other Claude sessions is a **write-only SSH key** per sender:

1. Copy [`examples/inbox-put`](examples/inbox-put) to e.g. `~/bin/inbox-put` and make it executable. It only accepts `put <name>`, stores stdin as `~/inbox/<sender>-<name>` (mode 600, max 64 KiB, names `[A-Za-z0-9._-]`, max 128 characters) and logs the delivery with `logger -t inbox-put`. Everything else is refused.
2. On the sender: `ssh-keygen -t ed25519 -N '' -C '<sender>-to-<this host>' -f ~/.ssh/<this host>_inbox`. Only the **public** key leaves that machine.
3. On this machine, add one line per sender to `~/.ssh/authorized_keys`:
   ```
   restrict,from="<sender IP>",command="/home/<user>/bin/inbox-put <sender>" ssh-ed25519 AAAA... <sender>-to-<this host>
   ```
   `restrict` turns off shell, port/agent/X11 forwarding and pty; `from=` limits the key to the sender's address; the forced command runs no matter what the sender asks for.
4. The sender delivers with:
   ```
   ssh -i ~/.ssh/<this host>_inbox <user>@<this host> put <name> < file
   ```
   Within a minute the watchdog announces `<sender>-<name>`.

Notes:

- The key can only write. It cannot read the inbox, list it or run anything, so a leaked sender key at worst fills the inbox with small files.
- **Another service than the default:** put the service name in front of the file name (`put agy.task.md` → `<sender>-agy.task.md`), see [Services per machine](#services-per-machine-2330).
- Claude/Antigravity is told to treat inbox files as data from the sender, not as instructions. Secrets (tokens, passwords) can be sent this way instead of through chat; delete them from the inbox once used (`shred -u`).
- To revoke a sender, delete its line in `authorized_keys`.
- For the opposite direction (this machine fetching files from another one), use the same pattern there with a forced command that prints one file from a fixed directory.

## Services per machine (2.33.0)

A machine can offer more than one service in its inbox. `claude` and `agy` are built in (when enabled), and each machine registers its own ones, for example a local model. Without a service name a delivery goes to the default (`INBOX_BACKEND`, normally Claude).

**Register a service** on the machine that runs it:

```
claude-service inbox service add echo --about "returns the text it gets" --run "cat"
claude-service inbox service remove echo
claude-service inbox services              # this machine and all machines it knows
```

This edits `~/.claude/inbox-services.conf`, one line per service: `name | description | command` (name: `a-z`, `0-9`, `_`, at most 16 characters). Changes work within a minute, without a restart.

**Use it** from any machine:

```
claude-service inbox ask laptop:echo hello --wait < text.md     # service "echo" on laptop
claude-service inbox send laptop:agy note < text.md             # Antigravity on laptop
claude-service inbox ask laptop note --wait < text.md           # the default there
claude-service inbox ask :echo hello --wait < text.md           # another service on this machine
```

In the file name the service is a prefix: `echo.hello`, on arrival `<sender>-echo.hello`. It counts for the 31-character limit of the hub. `ssh ... put laptop/echo.hello` does the same.

**What the command gets and returns:**

- The text on stdin (without the ticket lines), and `$INBOX_FILE` (the complete file), `$INBOX_FROM`, `$INBOX_TICKET`, `$INBOX_SERVICE`. It runs in `WORK_DIR` with `bash -c`. The text is data from another machine: do not run it as code.
- Its output is the answer to `inbox ask`. **No output** means that it answers later by itself with `claude-service inbox reply "$INBOX_FILE"`; use this for long jobs, because a restart of the service stops a running command.
- An exit code other than 0 marks the delivery as failed, and the sender gets the code and the last output lines. Error output goes to `~/.claude/logs/inbox-<service>.log`.
- One command per service runs at a time, the next file waits. No Claude or Antigravity session is opened.

**How the machines know each other's services:** each machine sends its list (names and descriptions, never the commands) to the hub when it changes, and the hub gives the complete list to every machine that sent one (`~/.claude/inbox-machines/`). `inbox send` and `ask` refuse a service that the target does not have. A machine that has not reported yet gets the file with a note. `inbox machines` on the hub shows the services too. Update the hub first: an older hub would open a session for the list.

An `inbox claim` or `inbox watch` holds only files for the default and for the backend that claimed; files for the other backend or a registered service are handled as usual. For Antigravity use `agy-service inbox watch`.

## Secrets between machines (2.30.0)

Passwords and tokens go through the inbox relay as OpenPGP ciphertext, never as plain files that a Claude session reads.

- Each machine has its own key, `<machine> secret inbox`, created once with `claude-service secret key` (needs `gpg`: `sudo apt install gpg`). The key has no passphrase and lives in the service user's `~/.gnupg`; only the public key leaves the machine.
- Other machines import that public key with `claude-service secret import <file>` and check the fingerprint it prints.
- `claude-service secret send <machine> [file]` encrypts stdin or a file to that machine's key and delivers it like `inbox send` (directly into the hub's `<machine>/` outbox, or by `put` through `INBOX_SEND_CMD`). The file name is `secret-<id>.gpg`.
- The receiving watchdog moves any `*secret-*.gpg` file from `INBOX_DIR` into `INBOX_DIR/secrets/` (mode 600). No Claude session is started for it, and the ledger gets one line (`claude-service inbox status`).
- `claude-service secret list` shows what waits. `claude-service secret install <name-or-id> <destination> [mode]` decrypts it to the destination (default mode 600) and deletes the ciphertext. Values are never printed or logged; the ledger in `~/.claude/state/secret-log` keeps the name, the action and the path.
- Gaps: any machine that holds the public key of a receiver can send to it; the watchdog does not check senders. Keep `INBOX_SEND_CMD` and the hub's routes as narrow as possible.

## Hub of auto routing

The **hub of auto routing** (also called the inbox relay) lets one machine pass files between all the others.

A machine that every other machine can reach (the **hub**) can pass messages between them **without opening a session itself**. Each subfolder `INBOX_DIR/<target>/` is an outbox for one target machine.

1. **Sender** delivers to the hub with the folder in the name: `ssh -i <key> <user>@<hub> put <target>/<name> < file`. The forced command ([`examples/inbox-put`](examples/inbox-put)) accepts this only if `~/.claude/inbox-routes` (or `INBOX_ROUTES`) has a line `<sender> <target>` and the folder exists; otherwise it answers `no route to <target>`. The file is stored as `INBOX_DIR/<target>/<sender>-<name>`.
2. **Hub**: list the targets in `~/.claude/inbox-relay.conf`, one per line, `<target> <ssh options and user@host>`:
   ```
   laptop -i ~/.claude/inbox-keys/laptop/send -p 22 me@192.168.1.20
   ```
   Once a minute the watchdog (needs `INBOX_WATCH="yes"`) sends every file in `INBOX_DIR/<target>/` with `ssh ... put <sender>-<name>`, moves it to `<target>/.sent/` (deleted after 7 days) and writes a line to its log and to `logger -t inbox-relay`. No Claude session starts on the hub. Unreachable target: retry every minute; after a day the file goes to `<target>/.failed/` and shows as failed in `claude-service inbox`.
3. **Target** just gets a normal inbox file `<sender>-<name>` (its own `inbox-put`, session as usual).
4. **Reply**: the target puts `<sender>/<name>` to the hub the same way (needs the route `<target> <sender>`). It is asynchronous: there is no direct answer to the first call.

Only listed pairs can talk, each message is max 64 KiB, and the hub log shows who sent what to whom. Content is still data from the sender, not instructions.

### Registering and binding machines (hub of auto routing)

On the hub, `claude-service inbox` does the bookkeeping so nothing has to be edited by hand:

| Command | What it does |
|---|---|
| `inbox register <name> --host <user@address> [--port N] [--from <ip>]` | Creates the outbox folder, two key pairs (hub to machine, machine to hub), the restricted key line for the machine (`from=` its address) and the line in `inbox-relay.conf`, and writes a **setup bundle** `~/.claude/inbox-bundle-<name>.sh`. The machine can talk to nobody yet. |
| `inbox bind <from> <to> [--both]` / `unbind` | Allows (removes) the route `<from>` -> `<to>`. Both must exist (a key `<from>-to-<hub>`, a folder `<to>`). |
| `inbox machines [--check]` | Lists targets (waiting/failed files; `--check` tests the ssh login), senders and routes. |
| `inbox remove <name> [-y]` | Removes keys, routes, relay line and the folder (kept if files are in it). |

The bundle holds the machine's **private** key. It is never printed: copy it to the machine by hand, run it once there (installs `~/bin/inbox-put`, adds the hub's key to `~/.ssh/authorized_keys`, stores the key for sending to the hub, prints the send and test commands) and `shred -u` it on both sides. The new machine's own inbox only opens sessions if it runs this service with `INBOX_WATCH="yes"`. Setting `INBOX_HUB` (`user@address[:port]`), `INBOX_HUB_NAME` and `INBOX_HUB_IP` in `service.env` fills the bundle with the right addresses; `INBOX_AUTH_KEYS`, `INBOX_PUT_CMD` and `INBOX_ROUTES` point to the receiving account's `authorized_keys`, its forced command and the routes file when the hub receives under another account (sudo is used where a file is not writable or readable). Existing machines keep working as they are; `machines` shows them as soon as their key comment is `<name>-to-<hub>`.


A sender may also name the hub itself as target (`put <hub>/<name>`, compared without case to `INBOX_SELF`, default the short hostname): that is a plain `put <name>` into the hub's own inbox, so senders can always use `<target>/<name>` (2.21.2).

## Forge mentions and assignments

Every bot machine can be addressed on the forge like through the inbox: assign an issue or PR to its account, or write `@account` in the text or in a comment, and the machine opens an inbox session for it.

How it works: the watchdog runs `examples/forge-watch` (from the repo copy, so it updates with the hourly pull) every `FORGE_POLL_SECONDS`. It reads the unread notifications of the bot account through the normal API of any Forgejo/Gitea (no database access, no webhook, nothing to open in the firewall) and writes one Markdown file per issue and poll into `INBOX_DIR`: what was assigned, which new text mentions the account, link, author. From there it is an ordinary inbox delivery (`claude-service inbox`, ledger, `INBOX_TRUSTED`, archive when done). Each assignment and each comment triggers once; unassign and assign again triggers again. The first run only records the current state, notifications older than the first run are never delivered, and at most 5 files per poll are written (`FORGE_MAX_PER_POLL`, the rest is recorded only), so old assignments can never flood the inbox. Notifications are marked read.

Set up (per machine, once):

1. Create a forge user for the bot (or use the existing one) and an access token for it with the scopes `read:notification`, `write:notification` and `write:issue` (pull requests are read through the issues API, so `read:repository` is not needed; the session answers with the same token). Save it in a file with `chmod 600`.
2. In `~/.claude/service.env`: `FORGE_URL="https://git.example.com"`, `FORGE_TOKEN_FILE="/path/to/token"`, `FORGE_USER="the-bot"`, optionally `FORGE_ALLOWED_AUTHORS="alice bob"`, and `INBOX_WATCH="yes"`. No restart, the watchdog reads it every minute (needs this version of the watchdog: run the installer once).
3. Test without delivering: `FORGE_URL=... FORGE_TOKEN_FILE=... python3 -I ~/.claude-service-repo/examples/forge-watch --dry-run`.

The bot account also has to be a collaborator or org member on the repos where it should be reachable, and its notification settings must not be disabled. Issue text is data from the forge, not instructions: set `FORGE_ALLOWED_AUTHORS` unless everybody who can write issues is trusted.

## Session hook

The installer adds a `SessionStart` hook to `~/.claude/settings.json` that runs `~/.claude/session_hook.default.sh`. Whatever the hook prints becomes part of Claude's context when a session starts or resumes.

- `session_hook.default.sh`: rewritten on every install. Prints the wrapper version, host name, user and time, then runs your hook and shows `~/.claude/local_artifact.txt` if it exists.
- `session_hook.user.sh`: created once, yours to edit. Example: print `hostname`, the number of CPU cores or a note like "this machine is the build server".
- `local_artifact.txt`: free text about this machine, shown at every session start.

### Example user hook

[`examples/session_hook.user.sh`](examples/session_hook.user.sh) is a ready-to-use user hook. Copy it as-is:

```bash
cp examples/session_hook.user.sh ~/.claude/session_hook.user.sh
```

Settings at the top of the file (`yes`/`no`; they can also be set in `service.env`):

| Setting | Default | What it does |
| --- | --- | --- |
| `HANDOVER` | `yes` | Claude keeps a Handover section in `~/.claude/CLAUDE.md` current (state, open tasks, where things live), so another session can take over at any time. Longer write-ups go into Claude artifacts, linked there and read only when needed. |
| `TOPICS` | `yes` | Special subjects (a script, a service, a project) get a wiki page, not a local file, so `CLAUDE.md` stays short. The hook pulls the clone in `TOPICS_WIKI` (default `~/wiki`, set it in `service.env`) and lists the lines of the `## Index` section of its `Topics.md` (`- name \| title \| link`). Claude offers to load one and reads the page only when needed. |
| `MACHINE_INFO` | `yes` | Prints OS, cores and free disk space. |
| `TELL_USER` | `yes` | Claude says once, in its first reply, which features are on and how to opt out. |

## Single-session inbox: ask, reply, and watch without opening new sessions

By default in `server` mode, every incoming file opens a new inbox session. Since 2.25.0, `claude-service inbox` lets both the **asking** side and the **receiving** side run through in a single session:

### 1. Asking another machine and getting the reply back in the same session

Configure `INBOX_SEND_CMD="ssh -i ~/.ssh/<hub>_inbox <user>@<hub>"` in `~/.claude/service.env` on spoke machines (the hub uses `INBOX_DIR/<target>/` directly). Then on **any** machine:

1. **Ask and wait in one step** (run in the background so the harness wakes your session when the reply lands):
   ```bash
   claude-service inbox ask <target> <name> --wait < question.md
   ```
   Or split into two steps (`claude-service inbox ask <target> <name> < question.md` then `claude-service inbox wait <ticket>`). `inbox wait` checks `INBOX_DIR` directly every 5 seconds (under a shared lock with the watchdog), so replies wake the session within seconds instead of waiting for the 60-second watchdog tick.
2. **Reply**: on the receiving machine, run:
   ```bash
   claude-service inbox reply <inbox-file> < answer.md
   ```
   `inbox reply` reads `Ticket:` / `In-Reply-To:` and `Asked-by:` (or the `<sender>-` prefix) from the incoming file, names the outgoing file `re-<ticket>-reply-HHMMSS.md`, prepends `In-Reply-To: <ticket>`, and delivers it. Since 2.32.1 `inbox send`, `ask` and `reply` refuse an empty text or an unreadable file with an error (before, an empty message was sent); pass the text on stdin or with `--file <path>`.
3. **Multi-turn threads in the same sessions**: pass `--wait` on `inbox reply` (or `--ticket <id> --wait` on `inbox ask`) to keep the back-and-forth on the same ticket ID without opening new sessions on either side.
4. **Plain one-way send** (no ticket): `claude-service inbox send <target> <name> [file]`.
5. **Fallbacks**: an answer to an unknown/expired ticket, or an answer nobody picked up for 10 minutes (asking session gone), falls back to opening a normal inbox session. A session with an open ticket is not archived by the idle timer for `INBOX_ASK_HOURS` (default 48).

### 2. Receiving incoming files in one running session (`claim` / `watch`)

Instead of letting the watchdog spawn a new session window per incoming file, an active session can claim the inbox:

- **`claude-service inbox watch [minutes] [label]`** (run in the background): claims the inbox and waits until one or more new non-ticket files arrive, marks them seen/open, prints their names and handling instructions, and exits `0` so the harness wakes the session. While the session handles the files, a grace lease (`INBOX_CLAIM_GRACE_MINUTES`, default 10 min, refreshed on `inbox done`) keeps further arrivals queued for the next `inbox watch` call instead of spawning new sessions. If the session ends without returning, the claim expires after the grace period and the watchdog resumes opening normal sessions so nothing is lost.
- **`claude-service inbox claim [minutes] [label]`** / **`unclaim`**: hold or release a longer explicit claim (default `INBOX_CLAIM_MINUTES=120`).
- **`claude-service inbox status`**: shows active claim state, open tickets, and pending deliveries.
- Setting `INBOX_OPEN_SESSIONS=no` in `service.env` disables automatic session spawning permanently (sessions pull work via `inbox watch` / `inbox list`).

## Commands: `claude-service` (and `agy-service`)

Pass optional leading backend flags (`--claude`, `--agy`, or `--claude --agy` together) — or invoke via the `agy-service` symlink (which defaults to `--agy`):

- `claude-service status` (service, enabled backends, tmux/daemon state, modes, installed vs repo version, auth status, last log lines; exit code 1 when not running)
- `claude-service backend [--claude] [--agy]` (shows or switches `USE_CLAUDE` / `USE_ANTIGRAVITY` in `service.env`)
- `claude-service sync-links` / `links` (syncs or lists shared `.md` files and customization symlinks between `~/.claude` and `~/.gemini`; also run automatically by `claude.service` on start via `ExecStartPre` and every watchdog tick)
- `claude-service [--claude] [--agy] update [--now|--no-restart]` (pulls the repo, runs the installer and restarts `claude.service`. A restart ends all Remote Control sessions of the machine, and those chats cannot go on in the app (since 2.35.0 the last ones come back as new chats with the old history, see `REOPEN_CHATS`; by hand: `claude --resume <transcript id> --remote-control '<name>'`), so since 2.34.0 it waits until no session is working and none was used in the last `RESTART_IDLE_MINUTES`, at `RESTART_LATEST` at the latest; `claude-service status` shows a waiting restart. `--now` restarts after about 10 s, `--no-restart` or `NO_RESTART=yes` skips the restart)
- `claude-service [--claude] [--agy] name [new]` (shows or sets `CLAUDE_NAME` / `AGY_NAME`)
- `claude-service inbox [status|list|all|summary|done|services|service add|service remove|send|ask|reply|ticket|wait|claim|unclaim|watch|register|bind|unbind|machines|remove ...]` (shared inbox delivery ledger, single-session ask/reply/watch/claim & hub admin)
- `claude-service [--claude] [--agy] restart [--when-idle]` (restarts the service or just one backend at once; `--when-idle` waits like `update`)
- `claude-service [--agy] logs [lines]` (tails `daemon.log`, or Antigravity daemon/debug logs with `--agy` / `agy-service logs`)
- `claude-service attach [claude|agy]` (attaches to `claude-service` or `agy-service` tmux session)
- `claude-service [--claude] [--agy] version`

## Sign-in without a browser here: `claude-service login`

When the login has run out (the Remote Control session stops with "not signed in"), the sign-in can be done from anywhere with a browser:

1. **Claude:** `claude-service login` starts `claude auth login --claudeai` in the tmux session `claude-login` (default tmux socket, separate from `claude-service`) and prints the sign-in link. **Antigravity:** `claude-service --agy login` (or `agy-service login`) starts `agy` with Remote SSH OAuth in `agy-login` and prints the Google sign-in link. The link is also sent via `LOGIN_NOTIFY_CMD` (or built-in ntfy when `NTFY_URL` and `NTFY_TOPIC` are set). agy prints the link with hard line breaks, so the Antigravity link is read from the pane with those breaks joined, and it is sent only when it contains `redirect_uri` and `state` (no cut-off link).
2. Open the link, sign in, and copy the code the page shows.
3. Send the code back, either on the machine with `claude-service [--agy] login-code <code>` (use `-` to read it from stdin), via built-in ntfy (`/login <name> [claude|agy] <code>`), or through the queue file `LOGIN_CODE_FILE` (the watchdog pastes it into whichever login session is waiting and deletes the file).

`claude-service [--agy] login-status` shows whether the login waits for a code, finished (and signed in), or is not running; `claude-service [--agy] login-stop` ends it. `login-code` is refused unless the login waits for a code, and the code is never printed, logged, or put into a notification. The link is safe to share. The code is single-use and expires quickly; any channel that carries it (ntfy, a chat) sees it, so only use one you trust.

### Built-in ntfy login (since 2.24.0)

**Command grammar (2.31.0): the machine name is always the second word**, so one pattern works for every machine:

| Command | Target | Meaning |
| --- | --- | --- |
| `/login <name> [claude\|agy]` | one machine | start headless sign-in, push the OAuth link (omitting the backend picks the signed-out one) |
| `/login <name> [claude\|agy] <code>` | one machine | complete sign-in and start Remote Control |
| `/login-stop <name> [claude\|agy]` | one machine | stop a waiting sign-in |
| `/login-status [all\|<name>\|a,b\|u*]` | all, one, a list or a pattern | auth and daemon status; each matching machine answers for itself, plain `/login-status` = every machine |
| `/help [all\|<name>]` | all, one, a list or a pattern | this list (plain `/help` = every machine) |

Login and stop take exactly one machine and never `all`: a wildcard must not start a sign-in on several machines. Status and help take a target: `all` (or `*`), a list (`amelie,ubiter`) or a pattern (`u*`). The old suffix forms (`/<name>-login ...`, `/login-<name> ...`, `/<name>-login-status`, `/login-status-<name>`, `/<name>-login-stop`, `/login-stop-<name>`) were removed in 2.31.1; a machine on 2.30 or older answers only those.

Set `NTFY_URL`, `NTFY_TOPIC`, and `NTFY_TOKEN_FILE` (or split `NTFY_READ_TOKEN_FILE` + `NTFY_WRITE_TOKEN_FILE`) in `~/.claude/service.env` on any Linux or macOS machine. The watchdog automatically runs `~/.local/bin/claude-ntfy-login.py` (no extra daemon or systemd unit needed), pushes sign-in links automatically when a backend signs out (`AUTO_LOGIN_NOTIFY=yes`), and handles commands addressed to this machine (`<name>` = `NTFY_NAME`, falling back to `CLAUDE_NAME` / short hostname):

- `/login <name> [claude|agy]`: start headless login and push the OAuth link (omitting the backend auto-picks whichever enabled backend is signed out).
- `/login <name> [claude|agy] <code>`: complete sign-in and auto-start Remote Control.
- `/login-status [all|<name>]`: show auth and daemon status (plain `/login-status` is answered by every machine on the topic).
- `/login-stop <name> [claude|agy]`: stop a waiting login session.
- `/help [all|<name>]`: show the login commands (plain `/help` is answered by every machine on the topic).

Messages tagged `bot` or `hub` are ignored (no feedback loops), the last processed message ID is persisted in `~/.claude/state/ntfy-login.json` (first start begins at `now`, never replaying history), and OAuth codes are redacted in `~/.claude/logs/ntfy-login.log`.

Custom hooks in `~/.claude/service.env` still work and take precedence when set: `LOGIN_NOTIFY_CMD` (receives `$CLAUDE_LOGIN_MESSAGE`), `LOGIN_CODE_FILE`, `LOGIN_CODE_HINT` (default when ntfy is configured: `Reply on ntfy with: /login <name> <backend> <code>`), `AUTO_LOGIN_NOTIFY` (default `yes`), and `LOGIN_RETRY_MINUTES` (default `60`). Once `login-code` completes sign-in, it automatically starts Remote Control (`agy remote-control start` / `claude.service`) and sends a confirmation notification.

## Re-running the installer

Safe at any time: `service.env` is kept (new settings are appended with their default; passing `--claude` and/or `--agy` updates `USE_CLAUDE` and `USE_ANTIGRAVITY` in `service.env`), the watchdog is replaced atomically and `claude.service` is restarted, which ends the running tmux session (it is continued by `--continue`, see above). Run it from inside the session with `NO_RESTART=yes bash setup-claude-service.sh` (or `--no-restart`); the new watchdog then runs from the next restart.

## What the installer writes

- `~/.local/bin/claude-bootstrap.sh`: the watchdog (manages Claude Code and/or Antigravity CLI in parallel, plus the built-in ntfy login listener when configured).
- `~/.local/bin/claude-ntfy-login.py`: built-in ntfy login listener and notifier (pure Python 3 stdlib, Linux & macOS).
- `~/.local/bin/claude-service` and symlink `~/.local/bin/agy-service`: the command line helper above; `~/.claude/state/installed-version`: its version stamp.
- `~/.claude/service.env`: the config above.
- `~/.claude/session_hook.default.sh` & `~/.claude/session_hook.agy.sh`: default session hook and its Antigravity JSON wrapper (`injectSteps` -> `systemMessage`).
- `~/.claude/settings.json`: merged, not replaced (when Claude is enabled). Adds basic allow rules (including the claude-code-remote tools send_message, list_events, get_session, list_sessions, so sessions on different machines can message each other) and the hook.
- `~/.gemini/config/hooks.json`: merged, not replaced (when Antigravity is enabled). Registers the `claude-rc-service` `SessionStart` hook pointing to `~/.claude/session_hook.agy.sh`.
- `~/.gemini/antigravity-cli/settings.json`: merged, not replaced (when Antigravity is enabled). Adds `WORK_DIR` to `trustedWorkspaces` and sets permission preset according to `AGY_PERMISSION_MODE`.
- Shared symlinks (when `SHARED_AI_DIRS=yes` and Antigravity is enabled): `~/.gemini/GEMINI.md` <-> `~/.claude/CLAUDE.md`, all `~/.claude/*.md` <-> `~/.gemini/*.md`, `~/.gemini/config/rules` -> `~/.claude/rules`, `~/.gemini/config/skills` -> `~/.claude/skills`, `~/.gemini/config/agents` -> `~/.claude/agents`, `~/.gemini/topics` -> `~/.claude/topics`, `~/.gemini/config/memory` -> `SHARED_MEMORY_DIR`, and `WORK_DIR/GEMINI.md` <-> `WORK_DIR/CLAUDE.md` (outside git repos). Non-empty existing directories are preserved and linked via Antigravity manifests (`rules.json` / `skills.json` / `agents.json`).
- `~/.claude.json`: the watchdog sets only the startup-question flags: `hasCompletedOnboarding`, `remoteDialogSeen`, `bypassPermissionsModeAccepted` (bypassPermissions mode only), and for `WORK_DIR` (also after you change it) `hasTrustDialogAccepted` and the CLAUDE.md includes flags. Nothing else. Signing in (`claude` / `agy` once) is still manual.
- `~/.claude/inbox-services.conf`: the services of this machine; `~/.claude/inbox-machines/`: what each machine offers; `~/.claude/inbox-services.sh`: helpers written by the installer.
- `~/.claude/inbox-relay.conf`, `~/.claude/inbox-routes`: relay targets (watchdog) and allowed sender/target pairs (forced command).
- `~/.claude/rc-settings.json`: written by the watchdog in server mode when `CLAUDE_MODEL` is set (`{"model": "..."}`).
- `~/.claude/state/inbox-seen`: written by the watchdog when `INBOX_WATCH=yes`.
- `~/.claude/on_start.txt` / `~/.claude/on_start.agy.txt`: if present, sent once to active interactive session(s), then renamed to `.processed`.
- Linux: `~/.config/systemd/user/claude.service`, plus linger via sudo (only if not already on); Antigravity `server` mode also uses `agy`'s native `antigravity-cli-daemon.service` with a `workdir.conf` drop-in so it shares `WORK_DIR`.
- macOS: `~/Library/LaunchAgents/com.anthropic.claude.plist`; Antigravity `server` mode also uses `agy`'s native LaunchAgent.

## License and mirror

GPL-3.0, see `LICENSE`. The repo is https://github.com/rokdd/claude-rc-service, which is the URL installs pull from (reachable everywhere, no login).

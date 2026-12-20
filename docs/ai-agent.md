# AI agent

**No agent is installed by default**, and the desktop does not need one. To add one, run `fili-ai <agent>` (downloaded the first time it starts) or pick a default with `fili-ai use <agent>` (or `FILI_AI=<agent> ./bootstrap.sh` when installing); `fili-ai use none` goes back to none. Several agents can run at the same time: a Claude Code terminal beside a Codex one, each with its own options.

Filigrane ships with a helper that starts an AI coding agent on your machine. Once chosen, the agent can install packages, enable services, change settings and update the system, following the rules in `AGENTS.md` and the `filigrane` skill.

## The chat drawer (`Mod+Y`)

With Claude Code, `Mod+Y` shows or hides a chat drawer on the right edge of the screen, above any application. The conversation stays when the drawer is hidden: a small daemon (`fili-ai`) keeps the agent and the history of each session, and runs only while the drawer is open or an agent is working (idle agents stop after 30 minutes and resume where they were). The header lists the sessions (`Ctrl+L`), `+` or `Ctrl+N` starts a new one, `Return` adds a line, `Shift+Return` (or `Ctrl+Return`) sends, `Ctrl+.` interrupts, `Esc` hides. The agent starts in the repository with the rules of `AGENTS.md` and the chat prompt `agents/chat-prompt.md`; it follows `FILI_AI_MODEL` and `FILI_AI_ARGS`. Sessions and history live in `~/.local/state/filigrane/chat/`.

**Sessions and applications.** A session can be linked to an application. When you open the drawer, the session linked to the active application is resumed (otherwise the last one stays); it never switches while the drawer is open, nor during a turn. The link is created by sending a message with the context chip active, or with *Session › New Session for This Application* (`Ctrl+Shift+N`); *Unlink from Application* removes it, and the session list shows each session's application. `follow = "app"` (default), `"window"` (application and window title) or `"off"` in `fili-ai.toml`.

**Menu.** While the drawer has the keyboard focus, the bar shows its menu (Chat, Session, View): new / list / rename (`F2`) / stop / archive a session (it stays in *All sessions*, the list button at the bottom of the tabs, and can be restored), allow or deny a permission, remove the context note, and the presentation. **View** chooses how the drawer sits on screen: *Dock Beside Windows* (default: it keeps its place at the right of the screen and the windows shrink to its left) or *Float Above Windows* (over the windows without moving them), and its width (narrow 360, medium 440, wide 560). The choice is remembered (`~/.local/state/filigrane/chat-view`); defaults go in `~/.config/filigrane/fili-ai.toml` (`mode = "dock"`, `width = 440`, `follow = "app"`; delete `chat-view` to go back to the file), opened by *Settings…*. The same commands exist as `fili-shell ai ACTION` (`new`, `sessions`, `rename`, `stop`, `float`, `dock`...).

Clicking the AI icon in the bar shows or hides the drawer too (middle click goes to a terminal session, right click opens any agent or chooses the default one). The icon shows `ASK` (blinking) when the agent waits for a permission and `DONE` when an answer was finished while the drawer was hidden. When the agent needs a permission it would ask for in a terminal, a card with Allow / Deny appears in the thread (`Ctrl+Return` allows, `Ctrl+Backspace` denies); with `--dangerously-skip-permissions` in `FILI_AI_ARGS_CLAUDE` nothing is asked, except what the `guard-destructive` hook flags. `Mod+Y` also notes the active application: a context chip above the input (click × to drop it) is joined to your next message.

## Starting agents in a terminal

`FILI_AI` is only the **default** agent: the one started when no agent is named. Every agent can be started at any time, side by side, each in its own terminal and working directory (`~/work` by default, `FILI_AI_WORKDIR`). The repository path is exported as `FILIGRANE_DIR` and is writable by the agents. An agent that is not installed yet is downloaded the first time it starts; choosing the default downloads nothing.

| Key | Action |
|---|---|
| `Mod+Y` | The chat drawer (Lia, Claude Code) |
| `Mod+Shift+Y` | The default agent in a terminal (`fili-ai key`) |
| `Mod+Ctrl+Shift+Y` | Choose an agent in the launcher and open it beside the others (`fili-ai open`); the default stays |

The three keys note the active application first (`~/.local/state/filigrane/context.json`), so each agent, whichever it is, can resolve "this" and "here".

```
fili-ai [prompt]                      start the default agent, optionally with a first prompt
fili-ai <agent> [prompt]              start that agent (claude, codex, ollama, opencode), whatever the default
fili-ai -- <prompt>                   a prompt that starts with the name of an agent
fili-ai open [agent]                  that agent in a new terminal (a list in the launcher if omitted)
fili-ai prompt [--agent <agent>] TEXT unattended: TEXT to the agent (the default one), the answer on the output
fili-ai use [agent]                   choose the default agent (a list if omitted); nothing is downloaded
fili-ai pick                          the same choice in the launcher, then start it
fili-ai install <agent>               install or update one agent now
fili-ai update                        update every installed agent
fili-ai status                        default agent, model, working directory, repo, installed agents, options
```

`fili-ai prompt` runs `claude -p`, `codex exec` (sandboxed, it never asks for approval) or `opencode run`; nobody is there to approve, so each agent keeps its own options (`FILI_AI_ARGS_<AGENT>`) or its safe defaults.

## Agents

| Agent | Provider | Notes |
|---|---|---|
| `none` | | Default: no agent |
| `claude` | Anthropic, Claude Code | Updates itself |
| `codex` | OpenAI, Codex CLI | Runs in a sandbox |
| `opencode` | Mistral, Gemini, OpenRouter, DeepSeek... | Asks before every shell command |
| `ollama` | Local models through Codex CLI | Nothing leaves the machine. Heavy: the default model `gpt-oss:20b` needs about 16 GB of RAM. With less, set `FILI_AI_MODEL=qwen3:8b` (about 6 GB). Ollama only runs while `fili-ai` does |

Binaries live in `~/.local/opt/<agent>-<version>` and are linked in `~/.local/bin`. Models for Ollama live in `~/.ollama/models` (`ollama list`, `ollama rm <model>`).

## Choosing durably

`fili-ai use <agent>` only changes your local default, stored in `~/.config/filigrane/ai.env`. That file is generated by `bootstrap.sh` from `config.env`, so to keep a choice across runs set it in your personal layer:

```
# users/<login>/config.env
FILI_AI="${FILI_AI:-codex}"
FILI_AI_MODEL="${FILI_AI_MODEL:-}"
FILI_AI_WORKDIR="${FILI_AI_WORKDIR:-Projects/filigrane}"
FILI_AI_ARGS_CLAUDE="${FILI_AI_ARGS_CLAUDE:-}"
FILI_AI_ARGS_CODEX="${FILI_AI_ARGS_CODEX:-}"
```

`FILI_AI_ARGS_<AGENT>` replaces that agent's default options (permissions, sandbox); ollama runs the Codex CLI and uses `FILI_AI_ARGS_CODEX`. Leave them empty unless you know what you want: no approvals at all is `--dangerously-skip-permissions` for Claude Code and `--dangerously-bypass-approvals-and-sandbox` for Codex. Options are never shared: each agent gets its own when it starts, and changing the default (Settings > Assistant, `fili-assistant set agent`, `fili-ai use`) keeps every agent's options and puts the new default's in `FILI_AI_ARGS` of `ai.env`. Settings > Assistant lists every agent (installed or not, signed in or not) with a field for its options (`fili-assistant set args <agent> <options>`, kept in the personal layer). An older single `FILI_AI_ARGS` is used only for the agents that know all its options.

## Signing in

| Agent | Command |
|---|---|
| Claude Code | `/login` at first launch |
| Codex | `codex login` |
| opencode | `/connect` or `opencode auth login` |

Credentials stay in each agent's own files. The agent is told never to read or copy them, and the Claude Code and Codex permission rules deny it.

## What the agent knows

- **`AGENTS.md`** at the repo root: the hard rules (xbps, runit, layers, git, forbidden commands). `CLAUDE.md` only imports it, so all agents read the same text.
- **The `filigrane` skill** (`agents/skills/filigrane/`): linked into `~/.claude/skills` for Claude Code and `~/.agents/skills` for the others. It loads detail on demand: everyday tasks, system, niri, resources, visual identity.
- **`agents/work/`**: instructions linked into the working directory, so an agent started in `~/work` knows the machine runs Filigrane and where the repo is.

## Safety

- Claude Code and Codex get passwordless `sudo` for `sv` and `xbps-*` only (`/etc/sudoers.d/zz-agent`, written by `bootstrap.sh` from `FILI_AI`). The confirmation comes from the agent instead: Claude Code's permissions plus the `~/.claude/hooks/guard-destructive.sh` hook, Codex's sandbox plus `~/.codex/rules/filigrane.rules`.
- opencode asks before every shell command (`~/.config/opencode/opencode.json`) and `sudo` keeps its password: the agent hands you the command to run.
- Switching to an agent that does not need it (or `none`) removes the sudo rule at the next `./bootstrap.sh --system-only`.
- Never allowed, whatever the agent: `mkfs`, `wipefs`, `parted`, `dd` on a disk, editing `/etc/sudoers*` or `~/.ssh`, reading credentials.
- The agent asks before system updates, `sv restart/stop`, `rm` outside the repo and its working directory, editing `/etc`, the bootloader and reboots.

## Resource rule

The OS must stay out of the way. Before installing something heavy (desktop environment, Electron, a Docker daemon, a JVM, a permanent indexer, a local LLM), the agent warns you and proposes a lighter alternative. After a durable install it measures the effect with `budget save before` and `budget diff before`.

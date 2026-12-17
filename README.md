# tmux-claude-agents

A fork of [tmux-claude-hatch](https://github.com/craftzdog/tmux-claude-hatch)
by Takuya Matsuyama. It adds herdr-style agent states (idle, working,
blocked, done) and name, model and context columns to the picker.

A tmux plugin (plus an optional Claude Code plugin) that runs a Claude Code
session in a popup for each project directory. Open the popup, hand Claude the
work, close it and get back to your editor. Each session lives in its own nested
tmux session, so closing the popup never interrupts it. When you want to check
in, an `fzf` picker lists every running session, shows what each one is doing,
and jumps you straight to it. And with bell forwarding on, when a session
finishes or needs your attention, it rings a bell that highlights the window you
launched it from — so you know where to go without even opening the picker.

Simple by design: it's just a few shell scripts.

## Why / philosophy

- **Who it's for**
  - People who want to stay in their editor — (Neo)vim, Emacs — in the main tmux
    session
  - People who still read, write, and review the code themselves
  - People who'd rather have a small tool than a full-blown one just to manage
    agent sessions
- **Who it's not for**
  - People whose focus is the agent's chat interface rather than the code
  - People who want one tool for sessions across several AI providers — this one
    is Claude Code only
  - People who run a swarm of agents and don't read or write code themselves

## Features

- **A central picker** (`prefix` + `g`) listing every running Claude agent —
  several in one project, and any running loose in an ordinary pane.
- **Live status** per agent — `working` / `blocked` / `idle` — read straight
  from the session files Claude Code keeps, so you instantly see which need you.
  No setup. With the Claude Code plugin also `done`, and the state and name on
  each agent's window ([Agent states](#agent-states)).
- **A live preview** of each agent's screen right in the picker.
- **Smart jump** — selecting an agent switches your client to the window it
  was launched from, then resumes it in a popup over it.
- **A launcher** (`prefix` + `y`) that opens/attaches a Claude session for the
  current directory.
- **Quick kill** (`ctrl-x`) of a finished agent from the picker.
- **Copy location** (`ctrl-y`) — puts an agent's `session:window.pane` target
  on the clipboard, ready for `tmux send-keys -t` and friends.
- **Bell forwarding** (opt-in, `@claude_forward_bell 'on'`) — a bell in a
  dedicated session highlights the window you launched it from, so you notice
  even without opening the picker
  ([one-time Claude Code setup](#making-claude-ring-the-bell)).

## Prerequisites

- **tmux ≥ 3.2** (for `display-popup`)
- **[fzf](https://github.com/junegunn/fzf)** — the picker UI
- **[jq](https://jqlang.org/)** — parses Claude Code's session files
- **[Claude Code](https://claude.com/claude-code)** ≥ 2.1.139 — for the
  `claude agents` command, the fallback when the session files can't be read
  (`claude --version` to check)
- bash; macOS or Linux

## Installation

### tpm

Add to `~/.tmux.conf` (or `~/.config/tmux/tmux.conf`):

```tmux
set -g @plugin 'SerhatTeker/tmux-claude-agents'
```

Then hit `prefix` + <kbd>I</kbd> to install.

> **Keybinding note:** by default the plugin binds `prefix` + `y` (launch) and
> `prefix` + `g` (list, like herdr's Go To picker). If your config binds those
> elsewhere, either change the [options](#options), or make sure the plugin
> loads **after** your own bindings
> (put `run '~/.tmux/plugins/tpm/tpm'` _after_ them) so the one you want wins.

### (Optional) Claude Code plugin

Independent of the tmux plugin above. It ships the Claude Code hook
configuration this plugin wants, so you don't have to hand-edit
`~/.claude/settings.json`:

- **Rings the terminal bell** when an agent ends a turn, asks for permission, or
  asks you a question — the moments the picker calls `done`, `idle` and
  `blocked`. That is what [bell forwarding](#making-claude-ring-the-bell) needs
  in order to highlight the window you launched the agent from.
  `@claude_bell 'off'` keeps it quiet.
- **Refreshes the picker's agent cache** on those same events, plus session
  start/end and prompt submit. The picker paints its first frame from that cache
  (unless `@claude_picker_cache` is `'off'`), so without this it can be stale —
  showing `working` for an agent that has been waiting on you.
- **Shows each agent's state and name on its tmux window**: the state goes into
  the window option `@claude_state` (see [Agent states](#agent-states)), and the
  window takes the session's name while the agent runs.

```
/plugin marketplace add SerhatTeker/tmux-claude-agents
/plugin install tmux-claude-agents@tmux-claude-agents
```

See [`plugins/tmux-claude-agents`](./plugins/tmux-claude-agents) for exactly what
it registers.

## Usage

| Key            | Action                                                                          |
| -------------- | ------------------------------------------------------------------------------- |
| `prefix` + `y` | Launch (or re-attach to) a Claude session for the current directory, in a popup |
| `prefix` + `d` | Close the popup and go back to your window; the Claude session keeps running    |
| `prefix` + `g` | Open the agent picker                                                           |

Inside the picker:

| Key                       | Action                                                                       |
| ------------------------- | ---------------------------------------------------------------------------- |
| `enter`                   | Jump to the agent                                                            |
| `ctrl-x`                  | Kill the highlighted agent                                                   |
| `ctrl-y`                  | Copy the highlighted agent's location (e.g. `claude-88074b0e:0.0`) and close |
| `↑` / `↓`, type to filter | fzf navigation                                                               |

Agents needing your attention (`blocked`, `done`, `idle`) sort to the top. Set
`@claude_sort 'recent'` to sort by last activity instead, regardless of status.

Every running Claude gets its own row — the picker identifies each by its
process, not by its tmux session. So several agents in one project all show up
separately, as does a Claude you started by hand in an ordinary pane.

## Agent states

States follow [herdr](https://herdr.dev), in the picker and on the window:

| State     | Icon | Color  | Meaning                                    |
| --------- | ---- | ------ | ------------------------------------------ |
| `idle`    | `○`  | green  | your turn                                  |
| `working` | `●`  | yellow | busy, leave it                             |
| `blocked` | `●`  | red    | waiting on you: a permission or a question |
| `done`    | `●`  | cyan   | finished, not looked at yet                |
| unknown   | `·`  | grey   | no state reported                          |

Colors are the basic ANSI ones, so the shades come from your terminal theme.

`done` and the window parts need the [Claude Code plugin](#optional-claude-code-plugin):
its hooks set `@claude_state` on the agent's window. A turn that ends in the
window on screen goes straight to `idle`; otherwise `done` turns `idle` when you
switch to the window. Without the plugin the picker still shows `idle`,
`working` and `blocked`, from Claude's own status.

**Window dot.** Add the dot to your window formats:

```tmux
setw -g window-status-format         ' #I #{?@claude_state,#{E:@claude_dot} ,}#W '
setw -g window-status-current-format ' #I #{?@claude_state,#{E:@claude_dot} ,}#W '
```

If the format sets a color before the window name, set it again after the dot,
with commas escaped as `#,` inside the `#{?...}`:
`#{?@claude_state,#{E:@claude_dot}#[fg=green#,bg=black] ,}`.

**Window name.** While an agent runs, its window takes the session's name.
An automatic name (`<start folder>-<xx>`) is cut to `xx`, since the tmux session
usually says which project it is. A custom name (`--name` or `/rename`) is
kept as it is, unless `@claude_short_name` holds an extended regex that matches
all of it: then the window shows the first capture group, if any. `{folder}` in
the regex stands for the start folder's base name. For example, to show `review`
for a session started in `~/src/app` with `--name app-review`:

```tmux
set -g @claude_short_name '^{folder}-([a-z]+)$'
```

Only windows nobody named are taken over, and they get their name back when
the agent exits.

**Picker columns.** Each row shows the session name, plus model and context %
when a statusline writes them to `@claude_status_dir`: one
`<session-id>.json` per session, with `model`, `effort` and `ctx` keys. Without
the files those two columns stay empty.

## Options

Set any of these before the plugin loads (defaults shown):

```tmux
set -g @claude_launch_key     'y'        # prefix key: launch/open for current dir
set -g @claude_list_key       'g'        # prefix key: open the picker
set -g @claude_command        'claude'   # command run in new sessions
set -g @claude_args           ''         # extra args appended to the command
set -g @claude_session_prefix 'claude-'  # tmux session name prefix
set -g @claude_popup_width     '90%'     # popup width
set -g @claude_popup_height    '90%'     # popup height
set -g @claude_fzf_options    ''         # extra options passed to the fzf picker
set -g @claude_picker_cache   'on'       # paint the picker's first frame from a cache
set -g @claude_sort           'status'   # picker order: 'status' or 'recent'
set -g @claude_forward_bell   'off'      # highlight the origin window on a bell
set -g @claude_bell           'on'       # the Claude plugin rings the bell on done / blocked
set -g @claude_dot            '…'        # how @claude_state is drawn; see Agent states
set -g @claude_status_dir     '~/.cache/claude-agent-status'  # model and context % per session
set -g @claude_short_name     ''         # regex that shortens a custom name; see Window name
```

For example, to skip permission prompts in launched sessions:

```tmux
set -g @claude_args '--dangerously-skip-permissions'
```

## Manual installation

If you don't use tpm:

```sh
git clone https://github.com/SerhatTeker/tmux-claude-agents ~/clone/path
```

Add to `~/.tmux.conf`, then reload (`prefix` + <kbd>r</kbd> or
`tmux source ~/.tmux.conf`):

```tmux
run-shell ~/clone/path/claude_agents.tmux
```

## Customizations

### Making Claude ring the bell

Forwarding relays a bell; it cannot create one. Claude Code has to emit it. The
[Claude Code plugin](#optional-claude-code-plugin) takes care of that; the
alternatives below do the same job by hand.

#### Via Claude's own notification settings

Two settings decide this — and they live in **different files**.

**How** it notifies — `~/.claude/settings.json`:

```json
{
  "preferredNotifChannel": "terminal_bell"
}
```

Only `terminal_bell` and `iterm2_with_bell` write a real `\a`. `iterm2`, `kitty`
and `ghostty` send escape sequences that tmux does not count as a bell,
`notifications_disabled` sends nothing, and the default `auto` picks by terminal —
so pin it.

**When** it notifies — `~/.claude.json`, the global config (`settings.json`
ignores this key and drops it silently):

```json
{
  "messageIdleNotifThresholdMs": 0
}
```

Claude rings once it has sat idle this long. The default is 60000, long enough
that you'd normally have gone back to look before it fires; `0` rings the moment a
turn ends.

#### Via a hook

A hook is the way to keep the bell while pointing `preferredNotifChannel` at an
OS-notification channel instead. This is what the Claude Code plugin registers;
to wire it by hand, in `~/.claude/settings.json`:

```json
{
  "hooks": {
    "Stop": [
      {
        "matcher": "",
        "hooks": [
          {
            "type": "command",
            "command": "printf '\\a' 2>/dev/null > /dev/tty || { [ -n \"$TMUX_PANE\" ] && printf '\\a' 2>/dev/null > \"$(tmux display-message -p -t \"$TMUX_PANE\" '#{pane_tty}' 2>/dev/null)\"; } || true"
          }
        ]
      }
    ]
  }
}
```

`Stop` fires the moment a turn ends, with no idle timer involved. The bell goes to
`/dev/tty` — the hook's controlling terminal, which inside tmux is the pane's own
pty, exactly where Claude's built-in bell would land. The `$TMUX_PANE` branch
covers a hook running without a controlling terminal, resolving the pane's tty
through tmux instead; the trailing `|| true` keeps a failed bell from failing the
hook.

Note that `2>/dev/null` comes **before** the `/dev/tty` redirection. A failed
redirection is reported by the shell itself, so a trailing `2>/dev/null` is
applied too late to suppress it — with the operands the other way round, a hook
running without a controlling terminal prints
`bash: /dev/tty: Device not configured` on every turn.

Use the same command under `Notification` with the `permission_prompt` matcher to
ring when Claude asks for permission, or under `PreToolUse` matching
`AskUserQuestion` to ring when it asks you a question.

Forwarding is off by default; set `@claude_forward_bell 'on'` to turn it on. To
keep the Claude plugin from ringing at all, set `@claude_bell 'off'`.

### Customizing the fzf picker

`@claude_fzf_options` is passed straight to `fzf`, so you can add your own
bindings. Here is a vim-style example:

```tmux
set -g @claude_fzf_options "\
  --prompt 'nav> ' \
  --bind 'j:down' \
  --bind 'k:up' \
  --bind 'q:abort' \
  --bind 'x:execute-silent(kill {3})+reload(sleep 0.3; \$CLAUDE_PICKER --list)' \
  --bind 'i:unbind(j,k,q,i,a,x)+change-prompt(filter> )' \
  --bind 'a:unbind(j,k,q,i,a,x)+change-prompt(filter> )' \
  --bind 'esc:rebind(j,k,q,i,a,x)+change-prompt(nav> )'"
```

The picker opens in **nav** mode:

| Key       | Action                                                  |
| --------- | ------------------------------------------------------- |
| `j` / `k` | move down / up                                          |
| `i` / `a` | switch to **filter** mode — type to fuzzy-match         |
| `x`       | kill the highlighted agent (like the built-in `ctrl-x`) |
| `q`       | close the picker                                        |
| `enter`   | jump to the agent (both modes)                          |
| `esc`     | filter mode → back to nav                               |

Only the bound keys are special in nav mode; any other key still filters as you
type. `x` reloads the list through `$CLAUDE_PICKER`, a path the picker exports
for exactly this — write it as `\$CLAUDE_PICKER` inside the double-quoted value
above so tmux stores a literal `$` (in a single-quoted value, use a bare
`$CLAUDE_PICKER`).

## License

[MIT](LICENSE) © Takuya Matsuyama, SerhatTeker

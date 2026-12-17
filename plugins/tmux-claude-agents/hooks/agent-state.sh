#!/usr/bin/env bash
# Show this agent's state and name on its tmux window.
#
#   agent-state.sh <state>   idle | working | blocked | done
#   agent-state.sh end       on SessionEnd: undo both
#
# The state goes into the window option @claude_state. The picker (agents.sh)
# reads it, and @claude_dot draws it when a window format includes
#   #{?@claude_state,#{E:@claude_dot} ,}
# States follow herdr: `done` means finished and not looked at yet. A turn that
# ends in the window on screen goes straight to idle, and the tmux hooks in
# claude_agents.tmux turn `done` idle once the window is switched to.
#
# The window takes the session's name from Claude's session file. A derived
# name (`nameSource: derived`, `<start folder>-<xx>`) is cut to `xx`: the tmux
# session usually says which project it is already. A custom name (--name or
# /rename) is kept as it is, unless @claude_short_name holds an extended regex
# that matches all of it: then the window shows the first capture group, if any.
# `{folder}` in the regex stands for the start folder's base name. Off when
# empty; a bad regex changes nothing.
#
# Only windows nobody named are taken over, and they get their name back on
# SessionEnd.
#
# Interactive sessions only: `claude -p` runs hooks too, but is gone before
# anyone looks, and must not rename the window it runs in.
#
# Never fails and never prints: hook output lands in the transcript, and a
# failed hook must not fail the turn.

[ -n "${TMUX_PANE:-}" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
# Claude sets this to 0 for `claude -p`, which writes no session file either, so
# the `kind` check below cannot catch it.
[ "${CLAUDE_CODE_SESSION_ATTENDED:-1}" != 0 ] || exit 0

action="${1:-}"
input="$(cat)"
sid="$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null)"

# Field separator for multi-value reads. Not a tab: tab is IFS whitespace, so
# an empty field in the middle would collapse and shift the rest.
US=$'\x1f'

# entry <session-id>
#   kind US name US name-source US cwd, from the session's file; empty when not found
#   (it may not be written yet on SessionStart).
entry() {
  [ -n "$1" ] || return 0
  local files
  files=("${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/sessions/*.json)
  [ -f "${files[0]}" ] || return 0
  jq -r --arg sid "$1" \
    'select(.sessionId == $sid) | [.kind // "", .name // "", .nameSource // "", .cwd // ""] | join("\u001f")' \
    "${files[@]}" 2>/dev/null | head -n 1
}

IFS=$US read -r kind name source cwd <<<"$(entry "$sid")"
[ -z "$kind" ] || [ "$kind" = interactive ] || exit 0

# A name nobody chose.
generic_name() {
  case "$1" in
    zsh | bash | sh | fish) return 0 ;;
  esac
  [[ $1 =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

# ere_escape <text>: <text> as an extended regex that matches it literally.
ere_escape() {
  local in="$1" out="" c i
  for ((i = 0; i < ${#in}; i++)); do
    c="${in:i:1}"
    case "$c" in
      [].[\\^\$*+?\(\)\{\}\|]) out+="\\$c" ;;
      *) out+="$c" ;;
    esac
  done
  printf '%s' "$out"
}

# user_short <regex>: the name to show for a custom name under @claude_short_name.
user_short() {
  local re="$1" folder out=""
  folder="$(ere_escape "${cwd##*/}")"
  while [[ $re == *"{folder}"* ]]; do
    out+="${re%%"{folder}"*}$folder"
    re="${re#*"{folder}"}"
  done
  re="$out$re"
  # A bad regex makes =~ return 2, quietly: the name stays whole.
  if [[ $name =~ $re ]] && [ "${BASH_REMATCH[0]}" = "$name" ] &&
    [ -n "${BASH_REMATCH[1]:-}" ]; then
    printf '%s' "${BASH_REMATCH[1]}"
  else
    printf '%s' "$name"
  fi
}

rename_window() {
  [ -n "$name" ] || return 0
  local short="$name" current auto ours pattern
  # A format, not show-options: it resolves automatic-rename and
  # @claude_short_name through the session and global values when the window
  # does not set its own.
  IFS=$US read -r current auto ours pattern <<<"$(tmux display-message -p -t "$TMUX_PANE" \
    "#W$US#{automatic-rename}$US#{@claude_name}$US#{@claude_short_name}" 2>/dev/null)"
  if [ "$source" = derived ]; then
    short="${name##*-}"
  elif [ "$source" = user ] && [ -n "$pattern" ]; then
    short="$(user_short "$pattern")"
  fi
  [ "$current" = "$short" ] && return 0
  if [ "$auto" = 1 ] || generic_name "$current" ||
    { [ -n "$ours" ] && [ "$current" = "$ours" ]; }; then
    tmux rename-window -t "$TMUX_PANE" "$short" 2>/dev/null
    tmux set-option -w -t "$TMUX_PANE" @claude_name "$short" 2>/dev/null
  fi
}

case "$action" in
  idle | working | blocked | done)
    state="$action"
    if [ "$state" = "done" ] &&
      [ "$(tmux display-message -p -t "$TMUX_PANE" '#{&&:#{window_active},#{session_attached}}' 2>/dev/null)" = 1 ]; then
      state=idle
    fi
    tmux set-option -w -t "$TMUX_PANE" @claude_state "$state" 2>/dev/null
    rename_window
    ;;
  end)
    IFS=$US read -r current ours <<<"$(tmux display-message -p -t "$TMUX_PANE" \
      "#W$US#{@claude_name}" 2>/dev/null)"
    if [ -n "$ours" ] && [ "$current" = "$ours" ]; then
      # Unset rather than `on`, so the window follows the global setting again.
      tmux set-option -wu -t "$TMUX_PANE" automatic-rename 2>/dev/null
    fi
    tmux set-option -wu -t "$TMUX_PANE" @claude_name 2>/dev/null
    tmux set-option -wu -t "$TMUX_PANE" @claude_state 2>/dev/null
    ;;
esac

exit 0

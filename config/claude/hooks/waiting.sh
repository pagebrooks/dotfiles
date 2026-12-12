#!/usr/bin/env bash
# Claude Code hook: mark this tmux pane while its Claude session is waiting for me, so the status bar of
# every other window can say so (config/tmux/claude-waiting.sh draws the chip).
#   Notification (permission prompt, question, idle)  -> @claude_waiting = ask | idle
#   Stop (turn finished)                              -> @claude_waiting = idle
#   UserPromptSubmit, PreToolUse, PostToolUse, SessionEnd -> cleared: Claude is working again, or gone
# Wired into ~/.claude/settings.json by link.sh. Prints nothing (UserPromptSubmit stdout would reach Claude)
# and never fails Claude: no tmux, no jq -> exit 0.
set -u
command -v jq >/dev/null && command -v tmux >/dev/null && [ -n "${TMUX_PANE:-}" ] || exit 0

payload=$(cat)
event=$(jq -r '.hook_event_name // empty' <<<"$payload")
cwd=$(jq -r '.cwd // empty' <<<"$payload")

state=
case $event in
    Notification)
        case $(jq -r '.notification_type // empty' <<<"$payload") in
            permission_prompt | elicitation_dialog | elicitation_url_dialog | agent_needs_input) state=ask ;;
            idle_prompt) state=idle ;;
            *) exit 0 ;; # auth, quota, plugin notices: not a session waiting for me
        esac
        ;;
    Stop) state=idle ;;
esac

if [ -z "$state" ]; then
    # PreToolUse comes before the permission prompt of that same call, and other calls can start while a
    # prompt is open, so it only clears "idle"; an open question is cleared once the call has run
    if [ "$event" = PreToolUse ] && [ "$(tmux display -p -t "$TMUX_PANE" '#{@claude_waiting}' 2>/dev/null)" = ask ]; then
        exit 0
    fi
    tmux set -p -u -t "$TMUX_PANE" @claude_waiting 2>/dev/null
else
    # an idle notice must not hide a question that is still open
    if [ "$state" = idle ] && [ "$(tmux display -p -t "$TMUX_PANE" '#{@claude_waiting}' 2>/dev/null)" = ask ] &&
        [ "$event" = Notification ]; then
        exit 0
    fi
    # label: the repo, or repo/worktree inside one of Claude's worktrees
    case $cwd in
        */.claude/worktrees/*)
            repo=${cwd%%/.claude/worktrees/*}
            wt=${cwd#*/.claude/worktrees/}
            label="${repo##*/}/${wt%%/*}"
            ;;
        *)
            top=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null) || top=$cwd
            label=${top##*/}
            ;;
    esac
    tmux set -p -t "$TMUX_PANE" @claude_waiting "$state" 2>/dev/null
    tmux set -p -t "$TMUX_PANE" @claude_waiting_label "$label" 2>/dev/null
fi

# redraw every client's status bar now instead of at the next status-interval
tmux list-clients -F '#{client_name}' 2>/dev/null | while IFS= read -r client; do
    tmux refresh-client -S -t "$client" 2>/dev/null
done
exit 0

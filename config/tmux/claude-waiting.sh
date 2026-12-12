#!/usr/bin/env bash
# Status-right chip: the Claude sessions waiting for me in other windows, on any session of this server.
#
#   " ? maxdop, dotfiles/claude-hooks "   pink: asked a question or wants a permission
#   " ✓ pledge "                          cyan: finished its turn
#
# $1 is the window the bar belongs to; a Claude in that window is on screen already, so it is left out.
# The panes are marked by config/claude/hooks/waiting.sh. Prints nothing when nobody is waiting.
cur="${1:-}"
ask=()
fin=()

while IFS='|' read -r state win cmd label; do
    [ -n "$state" ] && [ "$win" != "$cur" ] || continue
    case $cmd in bash | zsh | fish | sh | dash) continue ;; esac # Claude was killed; the mark is stale
    label=${label:-claude}
    label=${label//#/##} # the output is parsed for #[styles]
    case $state in
        ask) [[ " ${ask[*]} " == *" $label "* ]] || ask+=("$label") ;;
        *) [[ " ${fin[*]} " == *" $label "* ]] || fin+=("$label") ;;
    esac
done < <(tmux list-panes -a -F '#{@claude_waiting}|#{window_id}|#{pane_current_command}|#{@claude_waiting_label}' 2>/dev/null)

chip() { # chip <background> <mark> <labels...>: at most three names, then +N
    local bg=$1 mark=$2 text
    shift 2
    [ $# -gt 0 ] || return
    text=$(printf '%s, ' "${@:1:3}")
    text=${text%, }
    [ $# -gt 3 ] && text+=" +$(($# - 3))"
    printf '#[bg=%s]#[fg=#282a36]#[bold] %s %s #[default] ' "$bg" "$mark" "$text"
}

chip '#ff79c6' '?' "${ask[@]}"
chip '#8be9fd' '✓' "${fin[@]}"

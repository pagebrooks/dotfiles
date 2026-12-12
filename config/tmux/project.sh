#!/usr/bin/env bash
# Project picker: fuzzy-pick a directory under ~/projects (or one of its Claude worktrees) and cd the
# calling pane into it. No new session or window: the shell you pressed the key in just changes directory.
# Directories with uncommitted files (untracked ones count) carry an orange ●N, N being how many: work
# waiting for a commit, the same orange as the status bar's dirty chip. Ctrl-D narrows the list to those.
#
# tmux.conf binds it to prefix + f in a popup. Usage: project.sh [pane]
#   pane      tmux pane to cd (tmux.conf passes #{pane_id}; popups inherit a stale TMUX_PANE from the server)
#   PROJECTS  root to scan (default ~/projects)
set -euo pipefail
PATH="$HOME/.fzf/bin:$HOME/.local/bin:$PATH" # popups run a non-interactive shell: no .bashrc, no fzf on PATH

root="${PROJECTS:-$HOME/projects}"
pane="${1:-${TMUX_PANE:-}}"

candidates() { # top-level projects, then any Claude worktrees inside them
    {
        find "$root" -mindepth 1 -maxdepth 1 -type d -not -name '.*'
        find "$root" -mindepth 4 -maxdepth 4 -type d -path '*/.claude/worktrees/*'
    } 2>/dev/null | sort
}

# one line per project: "<~/path>[ ●N]\t<full path>"; fzf shows the first field, we keep the second.
# --no-optional-locks: never take the index lock or rewrite the index of a repo nvim or Claude is using.
entry() {
    local d="$1" n mark=""
    n=$(git -C "$d" --no-optional-locks status --porcelain 2>/dev/null | wc -l)
    [ "$n" -gt 0 ] && mark=$(printf '  \033[38;2;255;184;108m●%d\033[0m' "$n") # Dracula orange
    printf '%s%s\t%s\n' "${d/#$HOME/\~}" "$mark" "$d"
}
export -f entry

# git status runs once per directory, eight at a time, so the list still opens at once with dozens of
# worktrees; sorting on the full path afterwards puts each project's worktrees back under it.
# shellcheck disable=SC2016 # $1 is for the inner bash, not this shell
dir=$(candidates | xargs -d '\n' -P 8 -I{} bash -c 'entry "$1"' _ {} | sort -t$'\t' -k2 \
    | fzf --prompt='project> ' --reverse --no-info --ansi --delimiter='\t' --with-nth=1 \
        --header='● uncommitted files   ctrl-d: only those' --bind='ctrl-d:change-query(●)' \
        --preview='git -C {2} --no-optional-locks -c color.status=always status --short 2>/dev/null | head -15; git -C {2} log --oneline -8 2>/dev/null; echo; ls -1 {2}' \
        --preview-window='right:45%' \
    | cut -f2)
[ -n "$dir" ] || exit 0

# The popup's shell dies with the popup, so the cd is typed into the pane's shell instead. Refuse when the
# pane is running something else (nvim, claude, ...) rather than feed it a stray "cd" line.
running=$(tmux display-message -p -t "$pane" '#{pane_current_command}')
case $running in
    bash | zsh | sh | fish) tmux send-keys -t "$pane" "cd $(printf '%q' "$dir")" C-m ;;
    *) tmux display-message "project.sh: pane is running $running, not a shell; cd skipped" ;;
esac

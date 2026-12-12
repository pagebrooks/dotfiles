#!/usr/bin/env bash
# Symlink this repo's files into $HOME. Safe to re-run: links that are already right are skipped,
# and anything real that is in the way is moved to <path>.bak-<timestamp>.
set -euo pipefail

dotfiles=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
stamp=$(date +%Y%m%d-%H%M%S)

link() { # link <repo-relative source> <absolute target>
    local src="$dotfiles/$1" dst="$2"
    if [ -L "$dst" ] && [ "$(readlink -f "$dst")" = "$src" ]; then
        echo "ok      $dst"
        return
    fi
    if [ -e "$dst" ] || [ -L "$dst" ]; then
        mv "$dst" "$dst.bak-$stamp"
        echo "backup  $dst -> $dst.bak-$stamp"
    fi
    mkdir -p "$(dirname "$dst")"
    ln -s "$src" "$dst"
    echo "linked  $dst -> $src"
}

# git reads ~/.config/git/config as well as ~/.gitconfig, so an old one there would layer over the link
if [ -f "$HOME/.config/git/config" ] && [ ! -L "$HOME/.config/git/config" ]; then
    mv "$HOME/.config/git/config" "$HOME/.config/git/config.bak-$stamp"
    echo "backup  $HOME/.config/git/config -> $HOME/.config/git/config.bak-$stamp (move anything you need into ~/.gitconfig.local)"
fi

link home/bashrc             "$HOME/.bashrc"
link home/gitconfig          "$HOME/.gitconfig"
link home/tmux.conf          "$HOME/.tmux.conf"
link home/wezterm.lua        "$HOME/.wezterm.lua"
link home/inputrc            "$HOME/.inputrc"
link config/nvim             "$HOME/.config/nvim"      # whole dir: vim.pack rewrites the lockfile in place
link config/tmux             "$HOME/.config/tmux"
link config/git/ignore       "$HOME/.config/git/ignore"
link config/git/message      "$HOME/.config/git/message" # commit.template: Conventional Commits reminder
link config/mise/config.toml "$HOME/.config/mise/config.toml"
link config/claude/rules/personal.md "$HOME/.claude/rules/personal.md" # Claude Code loads ~/.claude/rules/*.md next to ~/.claude/CLAUDE.md
link config/claude/statusline.sh     "$HOME/.claude/statusline.sh"      # settings.json statusLine runs it
link config/claude/hooks             "$HOME/.claude/hooks"              # settings.json hooks, wired below
# one link per skill: ~/.claude/skills also holds skills that are not from this repo (e.g. synced/)
for skill in "$dotfiles"/config/claude/skills/*/; do
    skill=$(basename "$skill")
    link "config/claude/skills/$skill" "$HOME/.claude/skills/$skill"
done
# bin/ -> ~/.local/bin, one link per command, next to the tools the install scripts put there
for cmd in "$dotfiles"/bin/*; do
    [ -f "$cmd" ] && [ -x "$cmd" ] || continue # commands only, not e.g. a stray __pycache__
    link "bin/$(basename "$cmd")" "$HOME/.local/bin/$(basename "$cmd")"
done

# ~/.claude/settings.json stays a per-machine file because Claude Code rewrites it (/config, /model);
# only the statusLine key, the hooks below and the permission rules are set from here, each once.
# cat > keeps the file's permissions.
settings="$HOME/.claude/settings.json"
statusline_cmd='~/.claude/statusline.sh'
edits='Edit|Write|MultiEdit'

set_json() { # set_json <jq filter> [jq args...]: rewrite $settings through the filter
    local tmp filter=$1
    shift
    tmp=$(mktemp)
    jq "$@" "$filter" "$settings" > "$tmp"
    cat "$tmp" > "$settings"
    rm -f "$tmp"
}

add_hook() { # add_hook <event> <matcher or ''> <script in ~/.claude/hooks> <async|sync> [timeout seconds]
    local event=$1 matcher=$2 cmd="~/.claude/hooks/$3" mode=$4 timeout=${5:-0}
    # added once; any other hooks already in the file are left alone
    if [ "$(jq -r --arg e "$event" --arg cmd "$cmd" '[.hooks[$e][]?.hooks[]? | select(.command == $cmd)] | length' "$settings")" != "0" ]; then
        echo "ok      $event hook $3 in $settings"
        return
    fi
    set_json '.hooks[$e] = ((.hooks[$e] // []) + [
            (if $m == "" then {} else { matcher: $m } end) + { hooks: [
                { type: "command", command: $cmd }
                + (if $mode == "async" then { async: true } else {} end)
                + (if $t > 0 then { timeout: $t } else {} end) ] } ])' \
        --arg e "$event" --arg m "$matcher" --arg cmd "$cmd" --arg mode "$mode" --argjson t "$timeout"
    echo "set     $event hook in $settings -> $cmd"
}

add_rule() { # add_rule <allow|deny> <rule>
    if [ "$(jq -r --arg l "$1" --arg r "$2" '[.permissions[$l][]? | select(. == $r)] | length' "$settings")" != "0" ]; then
        echo "ok      $1 $2 in $settings"
        return
    fi
    set_json '.permissions[$l] = ((.permissions[$l] // []) + [$r])' --arg l "$1" --arg r "$2"
    echo "set     permissions.$1 $2 in $settings"
}

if ! command -v jq >/dev/null; then
    echo "note: jq missing (install/deps.sh); set statusLine, the hooks and the permission rules in $settings by hand"
else
    [ -f "$settings" ] || echo '{}' > "$settings"
    if [ "$(jq -r '.statusLine.command // empty' "$settings")" = "$statusline_cmd" ]; then
        echo "ok      statusLine in $settings"
    else
        set_json '.statusLine = { type: "command", command: $cmd }' --arg cmd "$statusline_cmd"
        echo "set     statusLine in $settings -> $statusline_cmd"
    fi

    # nvim follows Claude into worktrees and reloads the files it edits
    add_hook PostToolUse "EnterWorktree|ExitWorktree|$edits|NotebookEdit" nvim-follow.sh async
    # the tmux status bar names the Claude sessions waiting for me: marked when one asks or finishes,
    # cleared when it is working again
    for event in Notification Stop UserPromptSubmit PreToolUse PostToolUse SessionEnd; do
        add_hook "$event" '' waiting.sh async
    done
    # lint findings (shellcheck) on a script Claude edited go straight back to Claude (sync: it has to see them)
    add_hook PostToolUse "$edits" shellcheck-edit.sh sync 40
    # dotnet format once per turn, on the .cs files Claude edited in it
    add_hook PostToolUse "$edits" dotnet-format.sh async
    add_hook Stop '' dotnet-format.sh sync 300

    # Freedcamp reads (bin/fc) run without a prompt; fc post/delete still ask, so every write is approved
    add_rule allow 'Bash(fc get:*)'
    # Claude has no business reading the keyring or the password store: commands like fc fetch their own
    # secret. This stops the plain command, not a determined one (sh -c, a script): a guard, not a wall.
    add_rule deny 'Bash(secret-tool lookup:*)'
    add_rule deny 'Bash(secret-tool search:*)'
    add_rule deny 'Bash(pass show:*)'
fi

# this repo is public: its pre-commit hook (.pre-commit-config.yaml) scans staged changes with gitleaks.
# --allow-missing-config: a worktree on a branch from before the config existed can still commit.
# Not from a worktree: its hooks directory is the main checkout's.
if [ "$(git -C "$dotfiles" rev-parse --git-dir 2>/dev/null)" != "$(git -C "$dotfiles" rev-parse --git-common-dir 2>/dev/null)" ]; then
    echo "skip    pre-commit hook ($dotfiles is a worktree)"
elif command -v pre-commit >/dev/null; then
    (cd "$dotfiles" && pre-commit install --allow-missing-config >/dev/null) && echo "ok      pre-commit hook in $dotfiles"
else
    echo "note: pre-commit missing (uv tool install pre-commit); commits here are not scanned for secrets"
fi

[ -f "$HOME/.bashrc.local" ] || echo "note: no ~/.bashrc.local; create it for secrets and machine-specific settings"
[ -f "$HOME/.gitconfig.local" ] || echo "note: no ~/.gitconfig.local; create it with [user] email + signingkey and [credential] helpers"

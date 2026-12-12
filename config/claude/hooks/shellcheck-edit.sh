#!/usr/bin/env bash
# Claude Code PostToolUse hook (Edit / Write / MultiEdit): run shellcheck on the shell script Claude just
# changed. Findings go to stderr with exit 2, which Claude Code shows to Claude so it fixes them in the same
# turn. A clean file, a file that is not a shell script, or no shellcheck -> silent exit 0.
# Wired into ~/.claude/settings.json by link.sh.
set -u
command -v jq >/dev/null && command -v shellcheck >/dev/null || exit 0

file=$(jq -r '.tool_input.file_path // empty')
[ -n "$file" ] && [ -f "$file" ] || exit 0

case $file in
    *.sh | *.bash) ;;
    *)
        # no extension to go by: a sh, bash, dash or ksh shebang
        IFS= read -r first <"$file" || true
        [[ $first =~ ^#!.*[/[:space:]](ba|da|k)?sh([[:space:]]|$) ]] || exit 0
        ;;
esac

if ! out=$(cd "$(dirname "$file")" && timeout 30 shellcheck --color=never "$file" 2>&1); then
    printf 'shellcheck reports problems in %s:\n%s\n' "$file" "$out" >&2
    exit 2
fi
exit 0

#!/usr/bin/env bash
# Claude Code hook: run `dotnet format` once per turn, on the C# files Claude changed in that turn.
#   PostToolUse (Edit / Write / MultiEdit) -> remember the .cs file for this session
#   Stop                                   -> format the remembered files, per solution (or project)
# Formatting on every edit would cost a workspace load each time; on Stop it runs once, when Claude is done.
# If dotnet format fails, the error goes to stderr with exit 2 so Claude sees it and carries on, once per
# turn (stop_hook_active). No dotnet, no solution or project above the file -> silent exit 0.
# Wired into ~/.claude/settings.json by link.sh.
set -u
command -v jq >/dev/null || exit 0

payload=$(cat)
event=$(jq -r '.hook_event_name // empty' <<<"$payload")
session=$(jq -r '.session_id // empty' <<<"$payload")
session=${session//[^A-Za-z0-9_-]/}
[ -n "$session" ] || exit 0
dir="${XDG_RUNTIME_DIR:-/tmp}/claude-dotnet-format"
list="$dir/$session"

if [ "$event" = PostToolUse ]; then
    file=$(jq -r '.tool_input.file_path // empty' <<<"$payload")
    case $file in
        *.cs) mkdir -p "$dir" && printf '%s\n' "$file" >>"$list" ;;
    esac
    exit 0
fi

[ "$event" = Stop ] && [ -s "$list" ] || exit 0
mapfile -t files < <(sort -u "$list")
rm -f "$list"

# the solution nearest above the file, else the project nearest above it; stops at the repository root
workspace() {
    local d proj='' f
    d=$(dirname "$1")
    while :; do
        for f in "$d"/*.sln "$d"/*.slnx; do
            [ -f "$f" ] && { printf '%s\n' "$f"; return; }
        done
        if [ -z "$proj" ]; then
            for f in "$d"/*.csproj; do
                [ -f "$f" ] && { proj=$f; break; }
            done
        fi
        [ -e "$d/.git" ] || [ "$d" = / ] && break
        d=$(dirname "$d")
    done
    [ -n "$proj" ] && printf '%s\n' "$proj"
}

declare -A by_ws=()
for file in "${files[@]}"; do
    [ -f "$file" ] || continue # deleted again later in the turn
    ws=$(workspace "$file")
    [ -n "$ws" ] || continue
    by_ws[$ws]+="$file"$'\n'
done

failed=''
for ws in "${!by_ws[@]}"; do
    wsdir=$(dirname "$ws")
    # dotnet comes from mise, whose shim only works inside a project that names a version
    (cd "$wsdir" && dotnet --version >/dev/null 2>&1) || continue
    mapfile -t include < <(printf '%s' "${by_ws[$ws]}" | xargs -r -d '\n' realpath --relative-to="$wsdir")
    if ! out=$(cd "$wsdir" && timeout 240 dotnet format "$(basename "$ws")" --include "${include[@]}" 2>&1); then
        failed+="dotnet format $(basename "$ws") --include ${include[*]} (in $wsdir) failed:"$'\n'"$out"$'\n'
    fi
done

if [ -n "$failed" ] && [ "$(jq -r '.stop_hook_active // false' <<<"$payload")" != true ]; then
    printf '%s' "$failed" >&2
    exit 2
fi
exit 0

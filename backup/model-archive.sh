#!/usr/bin/env bash
# Weekly archive of open-weight models from Hugging Face on the NAS: the newest revision of every repo in the
# list, and nothing older. model-archive.timer runs it.
# Opt-in per machine: install/model-archive.sh links this into ~/.local/bin and writes the settings file.
#   model-archive.sh            fetch what changed upstream, verify it, then drop the revision it replaces
#   model-archive.sh --dry-run  show what would be downloaded and removed; changes nothing
#   model-archive.sh --verify   re-hash every archived file against its manifest; downloads nothing
# Settings: ~/.config/model-archive.env (per machine, not in the repo) sets MODEL_ARCHIVE_DIR and, to use
# another list than model-archive.list beside this script, MODEL_ARCHIVE_LIST.
#
# Layout: <dir>/<org>/<model>/<revision>/ holds the repo's files plus MANIFEST.sha256 and SOURCE, and
# <dir>/<org>/<model>/latest links to it. A new revision is built beside the old one, every file checked
# against the hash Hugging Face publishes for it, and only then does it replace the old one. Files the two
# revisions share are hard-linked, not downloaded again.
# Losing the upstream copy is what the archive is for: a repo that is gone, refused, or comes back with less
# than half its weight keeps the revision already archived, and the run counts as failed so it is noticed.
#
# A list line is a repo id, then optionally which of its files to keep, as globs on the path in the repo
# (`*` also matches `/`): `unsloth/X-GGUF UD-Q4_K_XL/*` keeps one quant of many, `openai/X !metal/*` drops a
# folder. With a glob, a file has to match one; with a `!glob`, it must match none. The README, licence and
# notice files at the top of the repo are kept unless a `!glob` names them. A selection that matches nothing
# upstream fails like a vanished repo: a renamed folder upstream must not empty the archive.
set -euo pipefail

conf="${XDG_CONFIG_HOME:-$HOME/.config}/model-archive.env"
if [ ! -r "$conf" ]; then
    echo "model-archive: no $conf; run install/model-archive.sh from the dotfiles" >&2
    exit 1
fi
# shellcheck source=/dev/null
. "$conf"
: "${MODEL_ARCHIVE_DIR:?set MODEL_ARCHIVE_DIR in $conf}"
[[ "$MODEL_ARCHIVE_DIR" == /* ]] || { echo "MODEL_ARCHIVE_DIR must be an absolute path in $conf" >&2; exit 1; }
archive=${MODEL_ARCHIVE_DIR%/}
list=${MODEL_ARCHIVE_LIST:-$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/model-archive.list}
[ -r "$list" ] || { echo "model-archive: no model list at $list" >&2; exit 1; }

mode=run
case "${1:-}" in
    "") ;;
    --dry-run) mode=dry ;;
    --verify) mode=verify ;;
    *) echo "usage: model-archive.sh [--dry-run | --verify]" >&2; exit 2 ;;
esac

if [ "$mode" != dry ]; then
    logfile="${XDG_DATA_HOME:-$HOME/.local/share}/model-archive/archive.log"
    mkdir -p "$(dirname "$logfile")"
    if [ -t 1 ]; then
        exec > >(tee -a "$logfile") 2>&1
    else
        exec >>"$logfile" 2>&1
    fi
    # one run at a time: the first one can take longer than a week on a slow line
    exec 9>"${XDG_RUNTIME_DIR:-/tmp}/model-archive.lock"
    if ! flock -n 9; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] another run is still going; this one is skipped"
        exit 0
    fi
fi

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }
human() { numfmt --to=iec-i --suffix=B "$1"; }
failed=0
fail() { log "FAIL $*"; failed=$((failed + 1)); }

# The NAS share is a systemd automount, so the mount point exists even when the NAS does not; look inside
# it instead, which also triggers the mount. Retry for 5 minutes: the timer can fire before the network is up.
share=$(dirname "$archive")
share_ready() { timeout -k 5 20 test -d "$share"; }
for _ in $(seq 30); do
    share_ready && break
    [ "$mode" = dry ] && break
    sleep 10
done
if ! share_ready; then
    if [ "$mode" = dry ]; then
        log "note: $share is not reachable; planning as if the archive were empty"
    else
        log "ERROR: $share not reachable — archive not updated"
        exit 1
    fi
fi

repos=()
declare -A selection=() # repo -> its globs, space-separated; empty for the whole repo
while read -r line; do
    line=${line%%#*}
    read -r repo globs <<<"$line" || true
    [ -n "${repo:-}" ] || continue
    if ! [[ "$repo" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
        echo "model-archive: '$repo' in $list is not an <org>/<model> repo id" >&2
        exit 1
    fi
    if [ -n "${selection[$repo]+set}" ]; then
        echo "model-archive: $repo is in $list twice" >&2
        exit 1
    fi
    repos+=("$repo")
    selection[$repo]=$(printf '%s' "$globs" | tr -s '[:space:]' ' ')
done <"$list"

if [ "$mode" = verify ]; then
    log "Verifying $archive"
    for repo in "${repos[@]}"; do
        dir="$archive/$repo/latest"
        if [ ! -f "$dir/MANIFEST.sha256" ]; then
            log "skip $repo: nothing archived yet"
            continue
        fi
        if (cd "$dir" && sha256sum --check --quiet --strict MANIFEST.sha256); then
            log "ok   $repo $(readlink "$dir" | cut -c1-10)"
        else
            fail "$repo: files do not match MANIFEST.sha256; to fetch it again, remove $archive/$repo/latest"
        fi
    done
    log "Done, $failed failed"
    [ "$failed" -eq 0 ]
    exit
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

api_get() { # api_get <url> <out file>; prints the HTTP status, 000 when the request never got an answer
    curl -sS --retry 3 --retry-delay 10 --connect-timeout 30 --max-time 120 -o "$2" -w '%{http_code}' "$1" \
        || true
}

download() { # download <url> <dest> <size>; resumes a .part, also one left by an interrupted run
    local part="$2.part" have attempt
    for attempt in 1 2 3 4 5 6; do
        have=$(stat -c %s "$part" 2>/dev/null || echo 0)
        if [ "$have" -gt "$3" ]; then
            rm -f "$part"
            have=0
        fi
        [ "$have" -eq "$3" ] && break
        # each attempt resumes from what is on disk; curl's own --retry would restart from the first offset
        curl -fL -sS --connect-timeout 30 --speed-limit 10240 --speed-time 120 -C - -o "$part" "$1" && continue
        [ "$attempt" -lt 6 ] && sleep $((attempt * 30))
    done
    [ "$(stat -c %s "$part" 2>/dev/null || echo 0)" -eq "$3" ] || return 1
    mv -f "$part" "$2"
}

file_ok() { # file_ok <file> <sha256 or ""> <git blob id>: the hash Hugging Face publishes for the file
    if [ -n "$2" ]; then
        [ "$(sha256sum <"$1" | cut -d' ' -f1)" = "$2" ]
    else
        [ "$(git hash-object --no-filters "$1")" = "$3" ]
    fi
}

# selected <path>: is the file in this repo's selection? Reads the caller's globs array and sets its
# include_hit when an include glob matches, so a selection that matches nothing can be told apart.
selected() {
    local g has_include=""
    for g in "${globs[@]}"; do
        if [[ "$g" == '!'* ]]; then
            # shellcheck disable=SC2053 # the glob is meant to match
            [[ "$1" == ${g:1} ]] && return 1
        else
            has_include=1
            # shellcheck disable=SC2053
            if [[ "$1" == $g ]]; then
                include_hit=1
                return 0
            fi
        fi
    done
    [ -z "$has_include" ] && return 0
    local up=${1^^}
    [[ "$1" != */* && ( "$up" == README* || "$up" == LICEN[CS]E* || "$up" == NOTICE* ) ]]
}

archive_repo() {
    local repo=$1 dest="$archive/$1" cur="" cur_sel="" code meta="$tmp/meta.json" files="$tmp/files.tsv"
    local sel=${selection[$1]} include_hit="" globs=()
    read -ra globs <<<"$sel" || true
    if [ -L "$dest/latest" ] && [ -f "$dest/latest/MANIFEST.sha256" ]; then
        cur=$(readlink "$dest/latest")
        cur_sel=$(sed -n 's/^select=//p' "$dest/$cur/SOURCE" 2>/dev/null)
    fi

    code=$(api_get "https://huggingface.co/api/models/$repo/revision/main?blobs=true" "$meta")
    case "$code" in
        200) ;;
        401 | 403 | 404 | 410 | 451)
            fail "$repo: Hugging Face answered $code (gone, gated or blocked); keeping ${cur:-nothing archived}"
            return ;;
        *)
            fail "$repo: Hugging Face API unreachable (HTTP $code); keeping ${cur:-nothing archived}"
            return ;;
    esac

    local rev
    rev=$(jq -r '.sha // empty' "$meta")
    [[ "$rev" =~ ^[0-9a-f]{40}$ ]] || { fail "$repo: no revision in the API answer"; return; }
    if [ "$rev" = "$cur" ] && [ "$sel" = "$cur_sel" ]; then
        log "ok   $repo ${rev:0:10} (unchanged)"
        return
    fi

    # path, size, sha256 (large files) and git blob id (small ones), one line each. An empty column is "-":
    # tab is whitespace to read, so two tabs in a row would run together and shift the columns.
    jq -r '.siblings[] | [.rfilename, (.lfs.size // .size // -1), (.lfs.sha256 // "-"), (.blobId // "-")] | @tsv' \
        "$meta" >"$tmp/upstream.tsv"
    local path size sha blob total=0 fetch=0 nfiles=0 nupstream=0
    : >"$files"
    while IFS=$'\t' read -r path size sha blob; do
        [ "$sha" = - ] && sha=""
        [ "$blob" = - ] && blob=""
        # the paths come from upstream: nothing absolute, nothing that climbs out, nothing that clashes
        # with the names this script writes
        if [[ "$path" == /* || "/$path/" == */../* || "$path" == */ || -z "$path" ]] \
            || [ "$size" -lt 0 ] || { [ -z "$sha" ] && [ -z "$blob" ]; } \
            || [[ "$path" == MANIFEST.sha256 || "$path" == SOURCE || "$path" == *.part ]]; then
            fail "$repo: refusing upstream file entry '$path'"
            return
        fi
        nupstream=$((nupstream + 1))
        selected "$path" || continue
        printf '%s\t%s\t%s\t%s\n' "$path" "$size" "${sha:--}" "${blob:--}" >>"$files"
        total=$((total + size))
        nfiles=$((nfiles + 1))
        if [ -z "$cur" ] || [ -z "$sha" ] || ! grep -q "^$sha  " "$dest/$cur/MANIFEST.sha256"; then
            fetch=$((fetch + size))
        fi
    done <"$tmp/upstream.tsv"

    local g has_include=""
    for g in "${globs[@]}"; do
        [[ "$g" == '!'* ]] || has_include=1
    done
    if { [ -n "$has_include" ] && [ -z "$include_hit" ]; } || [ "$nfiles" -eq 0 ]; then
        fail "$repo: '$sel' matches none of its $nupstream files upstream; keeping ${cur:-nothing archived}"
        return
    fi
    # a new selection is meant to change the size; the guard is for the same selection shrinking
    if [ -n "$cur" ] && [ "$sel" = "$cur_sel" ]; then
        local old_total
        old_total=$(sed -n 's/^bytes=//p' "$dest/$cur/SOURCE")
        if [ "${old_total:-0}" -gt 0 ] && [ "$total" -lt $((old_total / 2)) ]; then
            fail "$repo: revision ${rev:0:10} is $(human "$total"), under half of the archived $(human "$old_total"); keeping ${cur:0:10}"
            return
        fi
    fi

    local what="new ${rev:0:10}" of="" replaced=""
    if [ -n "$cur" ]; then
        what="${cur:0:10} -> ${rev:0:10}"
        [ "$rev" = "$cur" ] && what="${rev:0:10}, new selection"
        [ "$rev" != "$cur" ] && replaced=", then remove ${cur:0:10}"
    fi
    [ -n "$sel" ] && of=" of $nupstream ($sel)"
    if [ "$mode" = dry ]; then
        log "would $repo: $what, $nfiles files$of, $(human "$total"), $(human "$fetch") to download$replaced"
        return
    fi

    local work="$dest/.partial-$rev" avail
    mkdir -p "$work"
    avail=$(df -B1 --output=avail "$work" | tail -1)
    if [ "$fetch" -gt "$avail" ]; then
        fail "$repo: needs $(human "$fetch"), the share has $(human "$avail") free"
        return
    fi
    log "get  $repo: $what, $nfiles files$of, $(human "$fetch") to download"

    local start=$SECONDS manifest="$tmp/manifest" target old url
    : >"$manifest"
    while IFS=$'\t' read -r -u 3 path size sha blob; do
        [ "$sha" = - ] && sha=""
        [ "$blob" = - ] && blob=""
        target="$work/$path"
        mkdir -p "$(dirname "$target")"
        old=""
        if [ -n "$cur" ] && [ -n "$sha" ]; then
            old=$(grep -m1 "^$sha  " "$dest/$cur/MANIFEST.sha256" | cut -c67- || true)
        fi
        if [ -n "$old" ] && [ ! -e "$target" ]; then
            # verified when it was archived; the hard link costs no space and no download
            ln "$dest/$cur/$old" "$target" 2>/dev/null || cp "$dest/$cur/$old" "$target"
        else
            if [ ! -f "$target" ] || ! file_ok "$target" "$sha" "$blob"; then
                rm -f "$target"
                url="https://huggingface.co/$repo/resolve/$rev/$(jq -rn --arg p "$path" '$p | split("/") | map(@uri) | join("/")')"
                if ! download "$url" "$target" "$size"; then
                    fail "$repo: download of $path failed; the partial copy is kept for the next run"
                    return
                fi
                if ! file_ok "$target" "$sha" "$blob"; then
                    rm -f "$target"
                    fail "$repo: $path does not match the hash Hugging Face publishes for it"
                    return
                fi
            fi
        fi
        if [ -n "$sha" ]; then
            printf '%s  %s\n' "$sha" "$path" >>"$manifest"
        else
            printf '%s  %s\n' "$(sha256sum <"$target" | cut -d' ' -f1)" "$path" >>"$manifest"
        fi
    done 3<"$files"

    # a partial build from an interrupted run with another selection can hold files this one does not keep;
    # the archived revision is exactly what its manifest lists
    cut -c67- "$manifest" >"$tmp/keep"
    (cd "$work" && find . -type f -printf '%P\n') | { grep -vxFf "$tmp/keep" || true; } | while read -r path; do
        rm -f "$work/$path"
    done
    find "$work" -mindepth 1 -type d -empty -delete
    cp "$manifest" "$work/MANIFEST.sha256"
    {
        echo "repo=$repo"
        echo "revision=$rev"
        echo "url=https://huggingface.co/$repo/tree/$rev"
        echo "license=$(jq -r '.cardData.license // ([.tags[]? | select(startswith("license:")) | ltrimstr("license:")] | first) // "unknown"' "$meta")"
        echo "upstream_modified=$(jq -r '.lastModified // "unknown"' "$meta")"
        echo "archived=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
        echo "select=$sel"
        echo "files=$nfiles"
        echo "bytes=$total"
    } >"$work/SOURCE"

    rm -rf "${dest:?}/$rev"
    mv "$work" "$dest/$rev"
    ln -sfn "$rev" "$dest/latest.new"
    mv -T "$dest/latest.new" "$dest/latest"

    # only now that the new revision is complete and verified: the ones it replaces, and stale partials
    local d
    for d in "$dest"/* "$dest"/.partial-*; do
        [ -d "$d" ] && [ ! -L "$d" ] || continue
        [ "$(basename "$d")" = "$rev" ] && continue
        rm -rf "${d:?}"
        log "     $repo: removed $(basename "$d")"
    done
    log "done $repo ${rev:0:10}, $(human "$total") in $(((SECONDS - start) / 60)) min"
}

log "Starting: ${#repos[@]} repos into $archive"
[ "$mode" = run ] && mkdir -p "$archive"
for repo in "${repos[@]}"; do
    archive_repo "$repo"
done

# repos taken off the list stay archived: removing them is a decision, not something a weekly job does
if [ -d "$archive" ]; then
    declare -A listed=()
    for repo in "${repos[@]}"; do
        listed[$repo]=1
    done
    for d in "$archive"/*/*/; do
        [ -d "$d" ] || continue
        r=${d%/}
        r=${r#"$archive"/}
        [ -n "${listed[$r]:-}" ] || log "note $r is archived but not in the list; kept"
    done
fi

if [ "$mode" = run ]; then
    log "Done: $(du -sh "$archive" 2>/dev/null | cut -f1) archived, $failed failed"
fi
[ "$failed" -eq 0 ]

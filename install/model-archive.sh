#!/usr/bin/env bash
# Opt-in: a weekly archive of open-weight models from Hugging Face on the NAS, with a desktop notification
# when a run fails. Run it only on the machine that should do the downloading: link.sh links nothing from
# backup/. Safe to re-run. Needs the NAS share mounted already, which install/backup.sh sets up.
#   install/model-archive.sh            set up; asks for the archive directory the first time
#   install/model-archive.sh --dry-run  print what it would do; changes nothing
# The archive directory goes in ~/.config/model-archive.env, which is not in the repo. Which models are kept
# is backup/model-archive.list.
set -euo pipefail

dotfiles=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
stamp=$(date +%Y%m%d-%H%M%S)
dry=""
[ "${1:-}" = "--dry-run" ] && dry=1

run() { # run <command...>: print it in a dry run, otherwise execute it
    if [ -n "$dry" ]; then
        echo "would   $*"
    else
        "$@"
    fi
}

link() { # link <repo-relative source> <absolute target>; anything real in the way is kept as .bak-<stamp>
    local src="$dotfiles/$1" dst="$2"
    if [ -L "$dst" ] && [ "$(readlink -f "$dst")" = "$src" ]; then
        echo "ok      $dst"
        return
    fi
    if [ -e "$dst" ] || [ -L "$dst" ]; then
        run mv "$dst" "$dst.bak-$stamp"
    fi
    [ -d "$(dirname "$dst")" ] || run mkdir -p "$(dirname "$dst")"
    run ln -s "$src" "$dst"
}

# --- tools: all in Debian's base or one apt package away ---
missing=()
for c in curl jq git flock sha256sum numfmt; do
    command -v "$c" >/dev/null || missing+=("$c")
done
if [ ${#missing[@]} -gt 0 ]; then
    echo "missing: ${missing[*]} (sudo apt-get install curl jq git util-linux coreutils)" >&2
    exit 1
fi
echo "ok      curl, jq, git, flock, sha256sum, numfmt"

# --- settings: asked once, kept per machine ---
conf="${XDG_CONFIG_HOME:-$HOME/.config}/model-archive.env"
if [ -r "$conf" ]; then
    echo "ok      $conf"
    # shellcheck source=/dev/null
    . "$conf"
else
    default_dir=/mnt/nas-backups/backups/models
    restic_conf="${XDG_CONFIG_HOME:-$HOME/.config}/restic-backup.env"
    if [ -r "$restic_conf" ]; then
        # shellcheck source=/dev/null
        default_dir=$(. "$restic_conf" && echo "${NAS_MOUNT:-/mnt/nas-backups}/backups/models")
    fi
    echo "No $conf yet. Where the models go; its parent directory has to exist when the share is mounted."
    read -rp "  archive directory [$default_dir]: " MODEL_ARCHIVE_DIR
    MODEL_ARCHIVE_DIR=${MODEL_ARCHIVE_DIR:-$default_dir}
    if [ -n "$dry" ]; then
        echo "would   write $conf: MODEL_ARCHIVE_DIR=$MODEL_ARCHIVE_DIR"
    else
        mkdir -p "$(dirname "$conf")"
        printf 'MODEL_ARCHIVE_DIR=%s\n' "$MODEL_ARCHIVE_DIR" >"$conf"
        echo "wrote   $conf"
    fi
fi
[[ "${MODEL_ARCHIVE_DIR:-}" == /* ]] || { echo "MODEL_ARCHIVE_DIR must be an absolute path in $conf" >&2; exit 1; }
if timeout -k 5 20 test -d "$(dirname "$MODEL_ARCHIVE_DIR")"; then
    echo "ok      $(dirname "$MODEL_ARCHIVE_DIR") reachable"
else
    echo "note:   $(dirname "$MODEL_ARCHIVE_DIR") is not reachable now; runs fail until it is (install/backup.sh mounts the share)"
fi

# --- scripts and user units ---
for f in model-archive.sh model-archive-failed.sh; do
    link "backup/$f" "$HOME/.local/bin/$f"
done
for f in model-archive.service model-archive.timer model-archive-failed.service; do
    link "backup/$f" "$HOME/.config/systemd/user/$f"
done
run systemctl --user daemon-reload
run systemctl --user enable --now model-archive.timer

echo "done.   model-archive.sh --dry-run shows what the first run would fetch; the first full run is large,"
echo "        so start it by hand (systemctl --user start model-archive.service) when the line is free"

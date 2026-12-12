#!/usr/bin/env bash
# Weekly restic backup of $HOME to a repository on the NAS; restic-backup.timer runs it.
# Opt-in per machine: install/backup.sh links this into ~/.local/bin and writes the settings file.
#   restic-backup.sh            back up, then prune to 52 weekly snapshots; output goes to the log
#   restic-backup.sh --dry-run  show what would be backed up and pruned on the terminal; changes nothing
# Settings: ~/.config/restic-backup.env (per machine, not in the repo) sets RESTIC_REPOSITORY and, if it is
# not ~/.config/restic/password, RESTIC_PASSWORD_FILE.
set -euo pipefail

conf="${XDG_CONFIG_HOME:-$HOME/.config}/restic-backup.env"
if [ ! -r "$conf" ]; then
    echo "restic-backup: no $conf; run install/backup.sh from the dotfiles" >&2
    exit 1
fi
set -a
# shellcheck source=/dev/null
. "$conf"
set +a
: "${RESTIC_REPOSITORY:?set RESTIC_REPOSITORY in $conf}"
export RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-$HOME/.config/restic/password}"

dry=()
if [ "${1:-}" = "--dry-run" ]; then
    dry=(--dry-run)
else
    logfile="${XDG_DATA_HOME:-$HOME/.local/share}/restic/backup.log"
    mkdir -p "$(dirname "$logfile")"
    exec >>"$logfile" 2>&1
fi

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

# Check the NAS is really there. The mount point is a systemd automount, so `mountpoint` says yes even when
# the mount itself fails; open the repository instead, which also triggers the mount. Retry for 5 minutes:
# the timer can fire right after login, before the network is up. Exit 1, not 0, so systemd records a
# failure and restic-backup-failed.service sends a notification.
repo_ready() { timeout -k 5 20 test -e "$RESTIC_REPOSITORY/config"; }
for _ in $(seq 30); do
    repo_ready && break
    [ ${#dry[@]} -gt 0 ] && break # a dry run reports right away
    sleep 10
done
if ! repo_ready; then
    log "ERROR: restic repository not reachable at $RESTIC_REPOSITORY — backup not run"
    exit 1
fi

log "Starting backup"

restic backup "$HOME" \
    --exclude "$HOME/.cache" \
    --exclude "$HOME/.local/share/Trash" \
    --exclude "$HOME/.thumbnails" \
    --exclude '**/node_modules' \
    --exclude '**/__pycache__' \
    --exclude '**/.cache' \
    --exclude '**/Cache' \
    --exclude '**/.tmp' \
    --exclude "$HOME/Downloads/*.iso" \
    --exclude "$HOME/Downloads/*.img" \
    --exclude "$HOME/.local/share/containers" \
    "${dry[@]}"

# the failure notifier finds the last good run by this line
log "Backup complete — pruning old snapshots"

restic forget --keep-weekly 52 --prune "${dry[@]}"

log "Done"

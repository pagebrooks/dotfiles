#!/usr/bin/env bash
# Is the backup healthy? Timer, last run, snapshots and the end of the log, in one screen.
conf="${XDG_CONFIG_HOME:-$HOME/.config}/restic-backup.env"
if [ ! -r "$conf" ]; then
    echo "backup-status: no $conf; run install/backup.sh from the dotfiles" >&2
    exit 1
fi
set -a
# shellcheck source=/dev/null
. "$conf"
set +a
export RESTIC_PASSWORD_FILE="${RESTIC_PASSWORD_FILE:-$HOME/.config/restic/password}"

echo "=== Restic Timer ==="
systemctl --user list-timers restic-backup.timer --no-pager

echo ""
echo "=== Restic Last Run ==="
systemctl --user status restic-backup.service --no-pager -n 5

echo ""
echo "=== Restic Snapshots ==="
restic snapshots --compact

echo ""
echo "=== Restic Recent Log ==="
tail -20 "${XDG_DATA_HOME:-$HOME/.local/share}/restic/backup.log"

if command -v timeshift >/dev/null; then
    echo ""
    echo "=== Timeshift Snapshots ==="
    sudo timeshift --list
fi

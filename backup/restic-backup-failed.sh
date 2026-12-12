#!/usr/bin/env bash
# Run by restic-backup.service's OnFailure: a desktop notification that stays until dismissed.
# busctl rather than notify-send, so nothing extra has to be installed.
log="${XDG_DATA_HOME:-$HOME/.local/share}/restic/backup.log"
last_ok=$(grep -F 'Backup complete' "$log" 2>/dev/null | tail -1 | cut -c2-11)
reason=$(tail -1 "$log" 2>/dev/null | cut -c1-200)
busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications \
    org.freedesktop.Notifications Notify 'susssasa{sv}i' \
    "restic-backup" 0 "dialog-error" "Backup failed" \
    "Last good backup: ${last_ok:-never}. ${reason}" 0 1 urgency y 2 0 >/dev/null

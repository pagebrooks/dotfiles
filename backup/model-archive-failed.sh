#!/usr/bin/env bash
# Run by model-archive.service's OnFailure: a desktop notification that stays until dismissed, naming what
# failed. busctl rather than notify-send, so nothing extra has to be installed.
log="${XDG_DATA_HOME:-$HOME/.local/share}/model-archive/archive.log"
last_ok=$(grep -E '\] Done: .*, 0 failed$' "$log" 2>/dev/null | tail -1 | cut -c2-11)
reason=$(grep -E '\] (FAIL|ERROR)' "$log" 2>/dev/null | tail -1 | cut -c23-220)
busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications \
    org.freedesktop.Notifications Notify 'susssasa{sv}i' \
    "model-archive" 0 "dialog-error" "Model archive failed" \
    "Last clean run: ${last_ok:-never}. ${reason}" 0 1 urgency y 2 0 >/dev/null

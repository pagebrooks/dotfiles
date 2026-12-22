#!/usr/bin/env bash
# OpenMono Nerd (https://openmono.com/, OFL 1.1): the Nerd Font build of OpenMono, which wezterm.lua uses.
# Only the 4-style Nerd family is installed (11MB); the full 90-style OpenMonoAll.zip is 113MB and a
# terminal needs none of it. Debian: ~/.local/share/fonts. WSL: wezterm runs on Windows, so the fonts
# are installed there for the current Windows user (no admin) instead.
# Usage: install/openmono.sh [version]   version = 1.001 (default) | any release tag without the 'v'
# Safe to re-run: skips when that version is already in place.
set -euo pipefail

version=${1:-1.001}
family=OpenMonoNerd
url="https://github.com/anomalyco/openmono/releases/download/v$version/$family-$version.zip"
on_wsl=${WSL_DISTRO_NAME:-}

# win_env NAME: a Windows environment variable, read through Windows PowerShell by its full path: no
# Windows directories are on PATH, and wslu (wslvar) is in Ubuntu's archive only up to 24.04.
win_env() {
    /mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe -NoProfile -NonInteractive \
        -Command "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; \$env:$1" </dev/null | tr -d '\r'
}

if [ -n "$on_wsl" ]; then
    win_local=$(win_env LOCALAPPDATA)
    [ -n "$win_local" ] || { echo "could not read %LOCALAPPDATA% from Windows"; exit 1; }
    win_dir=$win_local'\Microsoft\Windows\Fonts' # per-user font dir, Windows 10 1809+
    dest=$(wslpath "$win_dir")
else
    dest="$HOME/.local/share/fonts/OpenMono"
fi
marker="$dest/.openmono-version"

if [ "$(cat "$marker" 2>/dev/null)" = "$version" ]; then
    echo "ok      OpenMono Nerd $version in $dest"
    exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/font.zip" "$url"
unzip -q "$tmp/font.zip" "$family-$version/ttf/*.ttf" -d "$tmp"
mkdir -p "$dest"

if [ -n "$on_wsl" ]; then
    # Windows only picks up a per-user font once it is registered under HKCU. reg.exe by full path:
    # no Windows directories are on PATH (deps.sh turns off appendWindowsPath).
    reg=/mnt/c/Windows/System32/reg.exe
    key='HKCU\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
    for f in "$tmp/$family-$version"/ttf/*.ttf; do
        name=$(basename "$f")
        style=${name#"$family"-}
        style=${style%.ttf}
        style=${style/BoldItalic/Bold Italic}
        # a font Windows has open can't be overwritten; it is replaced after the next sign-in instead
        cp -f "$f" "$dest/$name" 2>/dev/null || echo "note: $name is in use; close wezterm and re-run"
        "$reg" add "$key" /v "OpenMono Nerd $style (TrueType)" /t REG_SZ /d "$win_dir\\$name" /f >/dev/null
    done
else
    install -m 644 "$tmp/$family-$version"/ttf/*.ttf "$dest/"
    command -v fc-cache >/dev/null && fc-cache -f "$dest"
fi

echo "$version" > "$marker"
echo "installed OpenMono Nerd $version in $dest; restart wezterm to use it"

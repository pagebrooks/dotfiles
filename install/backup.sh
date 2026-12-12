#!/usr/bin/env bash
# Opt-in: weekly restic backup of $HOME to an NFS share on a NAS, with a desktop notification when a run
# fails. Run it only on the machines that should back up: link.sh links nothing from backup/. Safe to re-run.
#   install/backup.sh            set up; asks for the NAS details the first time and uses sudo
#   install/backup.sh --dry-run  print what it would do; changes nothing and never calls sudo
# Per-machine settings go in ~/.config/restic-backup.env, which is not in the repo (the repo is public, the
# NAS address is not its business). The repository password stays in ~/.config/restic/password, mode 600.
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

# --- settings: asked once, kept per machine ---
conf="${XDG_CONFIG_HOME:-$HOME/.config}/restic-backup.env"
if [ -r "$conf" ]; then
    echo "ok      $conf"
    # shellcheck source=/dev/null
    . "$conf"
else
    echo "No $conf yet. The NAS details for this machine:"
    read -rp "  NAS address or host name: " NAS_HOST
    read -rp "  NFS export on the NAS (e.g. /volume1/backups): " NAS_EXPORT
    read -rp "  mount point [/mnt/nas-backups]: " NAS_MOUNT
    NAS_MOUNT=${NAS_MOUNT:-/mnt/nas-backups}
    default_repo="$NAS_MOUNT/backups/$(hostname)/restic-repo"
    read -rp "  restic repository [$default_repo]: " RESTIC_REPOSITORY
    RESTIC_REPOSITORY=${RESTIC_REPOSITORY:-$default_repo}
    echo "  If this machine runs Tailscale and accepts a route to the NAS's network, name that network"
    echo "  (e.g. 192.168.1.0/24) so the NAS is reached directly when you are on it. Empty otherwise."
    read -rp "  home network: " HOME_SUBNET
    settings="NAS_HOST=$NAS_HOST
NAS_EXPORT=$NAS_EXPORT
NAS_MOUNT=$NAS_MOUNT
RESTIC_REPOSITORY=$RESTIC_REPOSITORY
HOME_SUBNET=$HOME_SUBNET"
    if [ -n "$dry" ]; then
        echo "would   write $conf:"
        printf '%s\n' "$settings" | sed 's/^/          /'
    else
        mkdir -p "$(dirname "$conf")"
        (umask 077 && printf '%s\n' "$settings" >"$conf")
        echo "wrote   $conf"
    fi
fi
[ -n "${NAS_HOST:-}" ] && [ -n "${NAS_EXPORT:-}" ] || { echo "NAS_HOST and NAS_EXPORT are required in $conf" >&2; exit 1; }
[[ "${NAS_MOUNT:-}" == /* ]] || { echo "NAS_MOUNT must be an absolute path in $conf" >&2; exit 1; }
[ -n "${RESTIC_REPOSITORY:-}" ] || { echo "RESTIC_REPOSITORY is required in $conf" >&2; exit 1; }
if [ -n "${HOME_SUBNET:-}" ] && ! [[ "$HOME_SUBNET" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}/[0-9]{1,2}$ ]]; then
    echo "HOME_SUBNET in $conf must look like 192.168.1.0/24" >&2
    exit 1
fi

# --- packages ---
need=()
command -v restic >/dev/null || need+=(restic)
[ -x /sbin/mount.nfs ] || need+=(nfs-common)
if [ ${#need[@]} -gt 0 ]; then
    run sudo apt-get install -y -q "${need[@]}"
else
    echo "ok      restic and nfs-common installed"
fi

# --- the NFS share: mounted on first use (automount), so a NAS that is off never blocks boot ---
if awk -v m="$NAS_MOUNT" '$1 !~ /^#/ && $2 == m { found = 1 } END { exit !found }' /etc/fstab; then
    echo "ok      $NAS_MOUNT in /etc/fstab"
else
    fstab_line="$NAS_HOST:$NAS_EXPORT $NAS_MOUNT nfs4 vers=4.1,_netdev,noauto,x-systemd.automount 0 0"
    run sudo mkdir -p "$NAS_MOUNT"
    if [ -n "$dry" ]; then
        echo "would   append to /etc/fstab: $fstab_line"
    else
        echo "$fstab_line" | sudo tee -a /etc/fstab >/dev/null
        echo "added   $NAS_MOUNT to /etc/fstab"
    fi
    run sudo systemctl daemon-reload
    run sudo systemctl start "$(systemd-escape -p --suffix=automount "$NAS_MOUNT")"
fi

# --- Tailscale: keep the home network on the local link ---
# With accepted routes, Tailscale on Linux sends traffic for the home network through its subnet router
# even when the machine is on that network; the NAS then sees the router, not this machine, and refuses
# the NFS mount. The unit adds one routing rule at boot that prefers the local network when it is there.
if [ -n "${HOME_SUBNET:-}" ]; then
    unit=/etc/systemd/system/lan-before-tailscale.service
    want=$(sed "s|@SUBNET@|$HOME_SUBNET|g" "$dotfiles/backup/lan-before-tailscale.service.in")
    if [ -f "$unit" ] && [ "$(cat "$unit")" = "$want" ]; then
        echo "ok      $unit"
    elif [ -n "$dry" ]; then
        echo "would   install $unit for $HOME_SUBNET, enable and start it"
    else
        printf '%s\n' "$want" | sudo tee "$unit" >/dev/null
        sudo systemctl daemon-reload
        sudo systemctl enable lan-before-tailscale.service
        sudo systemctl restart lan-before-tailscale.service
        echo "set     $unit for $HOME_SUBNET"
    fi
fi

# --- the repository password: never in the repo, never in the environment of other programs ---
pwfile="${RESTIC_PASSWORD_FILE:-$HOME/.config/restic/password}"
if [ -s "$pwfile" ]; then
    [ "$(stat -c %a "$pwfile")" = 600 ] || run chmod 600 "$pwfile"
    echo "ok      $pwfile"
else
    echo "missing $pwfile: the repository password, on one line. Create it, then run this again:"
    echo "          install -D -m 600 /dev/null $pwfile && \${EDITOR:-nano} $pwfile"
    echo "        For an existing repository it has to be that repository's password."
    [ -n "$dry" ] || exit 1
fi

# --- scripts and user units ---
for f in restic-backup.sh restic-backup-failed.sh backup-status.sh; do
    link "backup/$f" "$HOME/.local/bin/$f"
done
for f in restic-backup.service restic-backup.timer restic-backup-failed.service; do
    link "backup/$f" "$HOME/.config/systemd/user/$f"
done
run systemctl --user daemon-reload
run systemctl --user enable --now restic-backup.timer

if timeout -k 5 20 test -e "$RESTIC_REPOSITORY/config"; then
    echo "ok      restic repository at $RESTIC_REPOSITORY"
else
    echo "note:   no restic repository at $RESTIC_REPOSITORY (or the NAS is not reachable). To create one:"
    echo "          RESTIC_PASSWORD_FILE=$pwfile restic -r $RESTIC_REPOSITORY init"
fi
echo "done.   backup-status.sh shows the timer and snapshots; restic-backup.sh --dry-run tries a run"

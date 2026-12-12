#!/usr/bin/env bash
# The bootstrap from scratch, as the README gives it, for the image built from Containerfile.debian.
# CI runs this (.github/workflows/ci.yml); by hand:
#   podman build -t dotfiles-test -f Containerfile.debian . && podman run --rm dotfiles-test bash test/bootstrap.sh
# Not for a real machine: it installs packages and links into $HOME.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

[ -f /.dockerenv ] || [ -f /run/.containerenv ] || { echo "run this inside the test container" >&2; exit 1; }

install/deps.sh
install/nvim.sh
install/tree-sitter-cli.sh
./link.sh

# a second run must find nothing left to do
if again=$(./link.sh | grep -E '^(linked|backup|set) '); then
    printf 'link.sh is not idempotent; its second run did:\n%s\n' "$again" >&2
    exit 1
fi

# first start: vim.pack clones the plugins at the lockfile revisions (the treesitter parsers build in the
# background and are not waited for)
~/.local/bin/nvim --headless +qa
plugins=$(find ~/.local/share/nvim/site/pack -mindepth 3 -maxdepth 3 -type d | wc -l)
[ "$plugins" -gt 0 ] || { echo "nvim started but vim.pack installed no plugins" >&2; exit 1; }
echo
echo "bootstrap ok: $plugins plugins installed"

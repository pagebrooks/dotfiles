#!/usr/bin/env bash
# tree-sitter CLI: required by nvim-treesitter (main branch) to build parsers.
set -euo pipefail

# no version given: the latest release, through the download redirect (the releases API is rate-limited
# for callers without a token, CI runners above all)
asset=tree-sitter-linux-x64.gz
if [ -n "${1:-}" ]; then
    url="https://github.com/tree-sitter/tree-sitter/releases/download/$1/$asset"
else
    url="https://github.com/tree-sitter/tree-sitter/releases/latest/download/$asset"
fi
tmp=$(mktemp -d)
curl -fsSL -o "$tmp/tree-sitter.gz" "$url"
gunzip "$tmp/tree-sitter.gz"
mkdir -p "$HOME/.local/bin"
install -m 755 "$tmp/tree-sitter" "$HOME/.local/bin/tree-sitter"
rm -rf "$tmp"
echo "installed tree-sitter $("$HOME/.local/bin/tree-sitter" --version) to ~/.local/bin"

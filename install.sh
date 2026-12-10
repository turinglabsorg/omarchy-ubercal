#!/usr/bin/env bash
# Install the ubercal bar widget for Omarchy: the helper in ~/.local/bin, the
# plugin in ~/.config/omarchy/plugins, the widget next to the clock, then sign in.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
command -v node >/dev/null || { echo "Node.js 18+ is required (omarchy pkg add nodejs)"; exit 1; }
install -Dm755 "$here/bin/ubercal-bar" "$HOME/.local/bin/ubercal-bar"
dest="$HOME/.config/omarchy/plugins/sebnotseb.ubercal"
mkdir -p "$dest"
cp -r "$here/plugin/sebnotseb.ubercal/." "$dest/"
omarchy plugin validate "$dest"
omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
jq -e '.bar.layout | .. | objects | select(.id? == "sebnotseb.ubercal")' "$HOME/.config/omarchy/shell.json" >/dev/null 2>&1 \
  || omarchy bar put sebnotseb.ubercal --section center
"$HOME/.local/bin/ubercal-bar" events | grep -q '"reason":"login"' && "$HOME/.local/bin/ubercal-bar" login || true

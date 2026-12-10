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
omarchy plugin enable sebnotseb.ubercal >/dev/null 2>&1 || true
# The widget is the bar's clock: it takes omarchy.clock's place and format.
cfg="$HOME/.config/omarchy/shell.json"
if ! jq -e '.bar.layout | .. | objects | select(.id? == "sebnotseb.ubercal")' "$cfg" >/dev/null 2>&1; then
  if jq -e '.bar.layout.center | map(.id) | index("omarchy.clock")' "$cfg" >/dev/null 2>&1; then
    cp "$cfg" "$cfg.bak.$(date +%s)"
    jq '.bar.layout.center |= map(if .id == "omarchy.clock" then {id: "sebnotseb.ubercal", format: "HH:mm"} else . end)' "$cfg" > "$cfg.tmp" && mv "$cfg.tmp" "$cfg"
  else
    omarchy bar put sebnotseb.ubercal --section center
  fi
fi
"$HOME/.local/bin/ubercal-bar" events | grep -q '"reason":"login"' && "$HOME/.local/bin/ubercal-bar" login || true

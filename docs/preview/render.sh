#!/bin/bash
# Render the preview images from docs/preview/preview.html with FICTIONAL data.
# Usage: docs/preview/render.sh            (needs chromium and JetBrainsMono Nerd Font)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd)
BROWSER=${BROWSER:-$(command -v chromium || command -v chromium-browser || command -v google-chrome-stable)}
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
mkdir -p "$ROOT/docs/screenshots"

# Inline the real catalogs so the mockup shows exactly the plugin's strings.
{
  printf '<script>window.CATALOGS = {'
  for f in "$ROOT"/i18n/*.json; do printf '"%s": %s,' "$(basename "$f" .json)" "$(jq -c . "$f")"; done
  printf '};</script>\n'
  cat "$HERE/preview.html"
} >"$WORK/page.html"

shot() { # shot <scene> <lang> <output>
  "$BROWSER" --headless=new --disable-gpu --hide-scrollbars --no-first-run --no-default-browser-check \
    --user-data-dir="$WORK/profile" --window-size=1280,800 --force-device-scale-factor=2 \
    --virtual-time-budget=1500 --screenshot="$3" "file://$WORK/page.html?scene=$1&lang=$2" >/dev/null 2>&1
  echo "  $3"
}

shot main en "$ROOT/preview.png"
shot ports en "$ROOT/docs/screenshots/ports.png"
shot expired en "$ROOT/docs/screenshots/expired.png"
shot main es "$ROOT/docs/screenshots/main-es.png"

#!/bin/sh
# Regenerates the macOS app icon PNGs from the brand SVGs. Dev-time only; needs Google Chrome.
# Uses the small-size master for 16 and 32 px renditions and the full icon above that.
set -eu
here=$(cd "$(dirname "$0")/.." && pwd)
svgdir="$here/../docs/brand/keepsort-logo"
dest="$here/Keepsort/Assets.xcassets/AppIcon.appiconset"
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

render() { # size svg out
  printf '<html><body style="margin:0;background:transparent"><img src="file://%s" width="%s" height="%s" style="display:block"></body></html>' "$2" "$1" "$1" > "$tmp/page.html"
  "$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
    --default-background-color=00000000 --window-size="$1,$1" --screenshot="$3" "file://$tmp/page.html" >/dev/null 2>&1
}

for px in 16 32 64 128 256 512 1024; do
  if [ "$px" -le 32 ]; then svg="$svgdir/keepsort-app-icon-small.svg"; else svg="$svgdir/keepsort-app-icon.svg"; fi
  render "$px" "$svg" "$dest/icon_${px}.png"
done
echo "wrote $dest"

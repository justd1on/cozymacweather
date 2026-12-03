#!/bin/bash
# Renders easter-eggs.html to a tall phone-width PNG (1080 px wide, as tall as the content) on the Desktop.
# Headless Chrome; the fonts come from Google Fonts, so be online.
set -euo pipefail
cd "$(dirname "$0")"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
OUT="${1:-$HOME/Desktop/CozyMacWeather Easter Eggs.png}"
PAGE="file://$PWD/easter-eggs.html"
# 1) measure the page height (the page writes it into its <title> once the fonts are in)
H=$("$CHROME" --headless=new --disable-gpu --allow-file-access-from-files --window-size=540,2000 \
     --virtual-time-budget=8000 --dump-dom "$PAGE" 2>/dev/null | sed -n 's:.*<title>H\([0-9]*\)</title>.*:\1:p' | head -1)
[ -n "$H" ] || { echo "couldn't measure the page" >&2; exit 1; }
# 2) screenshot exactly that tall, at 2x: 540 CSS px -> 1080 px
"$CHROME" --headless=new --disable-gpu --allow-file-access-from-files --hide-scrollbars --force-device-scale-factor=2 \
  --window-size=540,"$H" --virtual-time-budget=8000 --screenshot="$OUT" "$PAGE" 2>/dev/null
echo "Saved $OUT ($(sips -g pixelWidth -g pixelHeight "$OUT" | awk '/pixel/{printf "%s ", $2}' | sed 's/ $//;s/ /x/') px)"

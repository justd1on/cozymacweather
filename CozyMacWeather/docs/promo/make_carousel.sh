#!/bin/bash
# Renders an Instagram carousel page to 1080x1440 (3:4) slides on the Desktop. Headless Chrome; fonts from Google Fonts.
#   make_carousel.sh                                  # easter eggs: carousel.html, 5 slides
#   make_carousel.sh themes-carousel.html 11 "Themes"  # the themes, 11 slides
set -euo pipefail
cd "$(dirname "$0")"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
PAGE="${1:-carousel.html}"; COUNT="${2:-5}"; NAME="${3:-Easter Eggs}"
OUT="${4:-$HOME/Desktop/CozyMacWeather $NAME Carousel}"
mkdir -p "$OUT"
for s in $(seq 1 "$COUNT"); do
  f=$(printf "%02d.png" "$s")
  "$CHROME" --headless=new --disable-gpu --allow-file-access-from-files --hide-scrollbars --force-device-scale-factor=2 \
    --window-size=540,720 --virtual-time-budget=10000 --screenshot="$OUT/$f" "file://$PWD/$PAGE?s=$s" 2>/dev/null
done
echo "Saved $COUNT slides to $OUT"

#!/bin/bash
# Builds web/public/CozyMacWeather-Manual.pdf from manual.html (headless Chrome; fonts come from Google Fonts, so be online).
set -euo pipefail
cd "$(dirname "$0")"
OUT=../../../web/public/CozyMacWeather-Manual.pdf
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless=new --disable-gpu --no-pdf-header-footer \
  --virtual-time-budget=8000 --allow-file-access-from-files --print-to-pdf="$OUT" "file://$PWD/manual.html" 2>/dev/null
echo "Built $OUT ($(du -h "$OUT" | cut -f1))"

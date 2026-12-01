#!/bin/zsh
# Promo pictures for the website: each theme's demo world with its moment (Santa, fireworks, a storm, Cupid…) over
# its cartoon wallpaper, on a desktop with no windows and a mock Dock. Needs a debug build (swift build).
#   scripts/make_promo_shots.sh <out folder>
set -e
cd "$(dirname "$0")/.."
OUT=${1:-/tmp/promo}; mkdir -p "$OUT/raw"
BIN=.build/debug/CozyMacWeather
COMMON=(-changesWallpaper NO --assume-wallpaper --demo-world --no-windows --no-occlusion)
shot() { # theme seconds extra-flags…
  local theme=$1 t=$2; shift 2
  $BIN -theme $theme $COMMON "$@" --capture-characters "$OUT/raw/${theme}_c.png" $t --capture-weather "$OUT/raw/${theme}_w.png" >/dev/null 2>&1 || true
}
shot rain 3.4 --storm-now --slow-bolts
shot christmas 14 --deep-snow
shot newYear 7 --finale-in 2
shot easter 12 --grass-now --hunt-now
shot valentine 6.3 --cupid-now
shot halloween 8.5 --spooky-now
shot thanksgiving 6
shot stPatrick 6.5 --rainbow-now
shot summer 5 --gulls-now
/usr/local/bin/python3 scripts/compose_promo.py "$OUT"

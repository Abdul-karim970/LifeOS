#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ "$(uname -s)" == Darwin ]] || { echo "Run on your Mac."; exit 1; }
if [[ $# -gt 0 ]]; then APP="$1"; elif [[ -d /Applications/LifeOS.app ]]; then APP=/Applications/LifeOS.app; else APP="$PWD/build/LifeOS.app"; fi
[[ -f "$APP/Contents/MacOS/LifeOS" ]] || { echo "Build LifeOS first or pass the installed app path."; exit 1; }
APP="$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")"
ROOT="$HOME/Library/Application Support/LifeOS"
DOT="$ROOT/Dot"
mkdir -p "$ROOT/bin" "$DOT/requests" "$DOT/processing" "$DOT/responses"
chmod 700 "$DOT" "$DOT/requests" "$DOT/processing" "$DOT/responses"
install -m 700 Dot/lifeos-dot "$ROOT/bin/lifeos-dot"
install -m 600 Dot/DOT-GUIDE.md "$DOT/DOT-GUIDE.md"
umask 077
printf '%s\n' "$APP" > "$DOT/app-path.txt"
touch "$DOT/enabled"
echo "Dot-local access enabled."
echo "Test: \"$ROOT/bin/lifeos-dot\" '{\"op\":\"summary\"}'"

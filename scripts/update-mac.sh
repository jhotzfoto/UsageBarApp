#!/bin/zsh
# What the app's Update button runs. Picks the fastest way to the latest version:
#   1. the ready-built copy in dist/ is already the latest version -> install it (seconds, no build);
#   2. otherwise, with Xcode and xcodegen -> build it here, for Apple silicon and Intel,
#      and save it in dist/ so Macs without Xcode get the same version;
#   3. otherwise -> install the ready-built copy anyway (newest one available).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
SRC="$(sed -n 's/.*MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\}.*/\1/p' "$ROOT/mac/project.yml" | head -1)"
BUILT="$(cat "$ROOT/dist/version.txt" 2>/dev/null | tr -d '[:space:]')"
if [ -n "$BUILT" ] && [ "$BUILT" = "$SRC" ] && [ -f "$ROOT/dist/UsageBarApp.zip" ]; then
  echo "The ready-built $BUILT is the latest: installing it (no build needed)…"
  zsh "$HERE/install-prebuilt.sh"
elif xcode-select -p 2>/dev/null | grep -q "Xcode" && command -v xcodegen >/dev/null 2>&1; then
  echo "Building $SRC for Apple silicon and Intel…"
  zsh "$HERE/install-mac.sh"
else
  echo "No Xcode here: installing the ready-built ${BUILT:-copy}…"
  zsh "$HERE/install-prebuilt.sh"
fi

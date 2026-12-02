#!/bin/zsh
# Used by the app's Update button: builds from source when this Mac has Xcode and xcodegen,
# otherwise installs the ready-built copy from dist/.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
if xcode-select -p 2>/dev/null | grep -q "Xcode" && command -v xcodegen >/dev/null 2>&1; then
  echo "Building from source (Xcode found)…"
  zsh "$HERE/install-mac.sh"
else
  echo "No Xcode here: installing the ready-built copy…"
  zsh "$HERE/install-prebuilt.sh"
fi

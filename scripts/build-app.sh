#!/usr/bin/env bash
# Builds build/Continent.app from the Swift package. No Xcode needed.
# Usage: scripts/build-app.sh [debug|release]   (default: release)
set -euo pipefail

cd "$(dirname "$0")/.."
config="${1:-release}"

swift build -c "$config" --product Continent
bin_dir="$(swift build -c "$config" --show-bin-path)"

app="build/Continent.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/Continent" "$app/Contents/MacOS/Continent"
cp Resources/Info.plist "$app/Contents/Info.plist"

# Ad-hoc signature: enough to run locally and register as a login item.
codesign --force --sign - "$app"

echo "Built $app"

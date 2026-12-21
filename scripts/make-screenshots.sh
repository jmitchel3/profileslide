#!/usr/bin/env bash
# Renders docs/command-bar.png and docs/setup-tabs.png. Run it on a Retina display.
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd -P)"
mkdir -p build/screenshots
sources=()
for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || sources+=("$f"); done
swiftc -swift-version 6 -strict-concurrency=complete -default-isolation MainActor \
  -module-cache-path build/screenshots/module-cache "${sources[@]}" scripts/screenshots/main.swift -o build/screenshots/render
build/screenshots/render

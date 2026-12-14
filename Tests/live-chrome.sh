#!/usr/bin/env bash
# Opt-in. Starts a separate Chrome instance twice with temporary local files.
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd -P)"
mkdir -p build/tests
swiftc -swift-version 6 -strict-concurrency=complete -default-isolation MainActor \
    -module-cache-path build/tests/module-cache Sources/Profiles.swift Sources/SessionStore.swift \
    Sources/ChromeAutomation.swift Sources/TabTransactions.swift Tests/LiveChrome/main.swift -o build/tests/live-chrome
build/tests/live-chrome

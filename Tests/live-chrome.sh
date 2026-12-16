#!/usr/bin/env bash
# Opt-in. Starts separate Chrome instances with temporary local files.
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd -P)"
mkdir -p build/tests
swiftc -swift-version 6 -strict-concurrency=complete -default-isolation MainActor \
    -module-cache-path build/tests/module-cache Sources/KeyboardShortcut.swift Sources/Profiles.swift Sources/SessionStore.swift \
    Sources/LinkRouting.swift Sources/PageRequest.swift Sources/ChromeLaunch.swift Sources/SleepPlan.swift \
    Sources/ChromeAutomation.swift Sources/TabTransactions.swift Tests/LiveChrome/main.swift -o build/tests/live-chrome
build/tests/live-chrome

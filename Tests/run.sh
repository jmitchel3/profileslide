#!/usr/bin/env bash
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd -P)"
mkdir -p build/tests
swiftc -module-cache-path build/tests/module-cache Sources/ScrollGesture.swift Sources/Profiles.swift Sources/QuickSwitcherModel.swift Sources/PinnedTabLogic.swift Tests/main.swift -o build/tests/regressions
build/tests/regressions
swiftc -module-cache-path build/tests/module-cache Sources/PromptInput.swift Tests/PromptInput/main.swift -o build/tests/prompt-input
build/tests/prompt-input
swiftc -module-cache-path build/tests/module-cache Sources/Profiles.swift Sources/SessionStore.swift \
    Sources/ChromeAutomation.swift Sources/TabTransactions.swift Tests/TabActions/main.swift -o build/tests/tab-actions
build/tests/tab-actions
swiftc -module-cache-path build/tests/module-cache Sources/PinnedTabLogic.swift Sources/PinnedTabs.swift \
    Tests/TabStrip/main.swift -o build/tests/tab-strip
build/tests/tab-strip

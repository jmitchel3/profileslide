#!/usr/bin/env bash
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd -P)"
mkdir -p build/tests
flags=(-swift-version 6 -strict-concurrency=complete -default-isolation MainActor -module-cache-path build/tests/module-cache)
swiftc "${flags[@]}" Sources/ScrollGesture.swift Sources/Profiles.swift Sources/QuickSwitcherModel.swift Sources/PinnedTabLogic.swift Tests/main.swift -o build/tests/regressions
build/tests/regressions
swiftc "${flags[@]}" Sources/PromptInput.swift Tests/PromptInput/main.swift -o build/tests/prompt-input
build/tests/prompt-input
swiftc "${flags[@]}" Sources/Profiles.swift Sources/SessionStore.swift \
    Sources/ChromeAutomation.swift Sources/TabTransactions.swift Tests/TabActions/main.swift -o build/tests/tab-actions
build/tests/tab-actions
swiftc "${flags[@]}" Sources/PinnedTabLogic.swift Sources/PinnedTabs.swift Sources/ChromeSidebar.swift \
    Tests/TabStrip/main.swift -o build/tests/tab-strip
build/tests/tab-strip
swiftc "${flags[@]}" Sources/Profiles.swift Sources/ProfileCatalog.swift Sources/TopSites.swift \
    Tests/ProfileCatalog/main.swift -o build/tests/profile-catalog
build/tests/profile-catalog

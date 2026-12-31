#!/usr/bin/env bash
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd -P)"
mkdir -p build/tests
flags=(-swift-version 6 -strict-concurrency=complete -default-isolation MainActor -module-cache-path build/tests/module-cache)
profiles=(Sources/KeyboardShortcut.swift Sources/Profiles.swift)
sessions=("${profiles[@]}" Sources/SessionStore.swift Sources/TabTransactions.swift)
swiftc "${flags[@]}" "${sessions[@]}" Sources/LinkRouting.swift Sources/ScrollGesture.swift Sources/SleepPlan.swift \
    Sources/QuickSwitcherModel.swift Sources/PinnedTabLogic.swift Tests/main.swift -o build/tests/regressions
build/tests/regressions
swiftc "${flags[@]}" "${profiles[@]}" Sources/ScrollGesture.swift Sources/ChromeSidebar.swift Sources/EventTap.swift \
    Tests/GestureInput/main.swift -o build/tests/gesture-input
build/tests/gesture-input
swiftc "${flags[@]}" "${profiles[@]}" Sources/PromptInput.swift Tests/PromptInput/main.swift -o build/tests/prompt-input
build/tests/prompt-input
swiftc "${flags[@]}" "${sessions[@]}" Sources/ChromeAutomation.swift Tests/TabActions/main.swift -o build/tests/tab-actions
build/tests/tab-actions
swiftc "${flags[@]}" Sources/PinnedTabLogic.swift Sources/PinnedTabs.swift Sources/ChromeSidebar.swift Sources/ChromeThemeReset.swift \
    Tests/TabStrip/main.swift -o build/tests/tab-strip
build/tests/tab-strip
swiftc "${flags[@]}" "${profiles[@]}" Sources/ProfileCatalog.swift Sources/ProfileTheme.swift Sources/TopSites.swift \
    Tests/ProfileCatalog/main.swift -o build/tests/profile-catalog
build/tests/profile-catalog
swiftc "${flags[@]}" Sources/LinkRouting.swift Tests/LinkRouting/main.swift -o build/tests/link-routing
build/tests/link-routing
swiftc "${flags[@]}" "${sessions[@]}" Sources/SleepPlan.swift Tests/SessionHistory/main.swift -o build/tests/session-history
build/tests/session-history
swiftc "${flags[@]}" "${profiles[@]}" Sources/SessionStore.swift Sources/LinkRouting.swift Sources/PageRequest.swift \
    Tests/Shortcuts/main.swift -o build/tests/shortcuts
build/tests/shortcuts

# Changelog

## 0.0.40 (2026-12-31)

- Recognize short Magic Mouse swipes, add optional whole-window switching and reset Chrome themes per profile

## 0.0.39 (2026-12-30)

- Scroll vertically over profile dots, recognize covered sidebars and verify Chrome window focus

## 0.0.38 (2026-12-30)

- Slide between profile dots by dragging or scrolling horizontally over a remote desktop

## 0.0.37 (2026-12-30)

- Add Uninstall Theme, name theme folders by color, and warn when Chrome loads a different theme

## 0.0.36 (2026-12-30)

- Guide users to allow Chrome's folder when macOS blocks it, and finish setup after any successful switch

## 0.0.35 (2026-12-23)

- Dock slim profile dots below Chrome's New Tab button when the tab list is full

## 0.0.34 (2026-12-21)

- Add optional built-in Chrome themes that give each profile a solid window color

## 0.0.33 (2026-12-21)

- Show the setup screenshot with its default button active

## 0.0.32 (2026-12-21)

- Redraw the demo, social and setup images with flat color and realistic Chrome profiles

## 0.0.31 (2026-12-21)

- Match Chrome windows with pinned or status-suffixed active tabs

## 0.0.30 (2026-12-16)

- Rewrite the README around swiping between Chrome profiles and move reference docs into docs/

## 0.0.29 (2026-12-16)

- Add a script that installs the landed version on this Mac and relaunches it

## 0.0.28 (2026-12-15)

- Add opt-in idle sleep and Keep Awake, and fix the Swift 6.3 link routing build

## 0.0.27 (2026-12-15)

- Add cross-profile tab search, custom shortcuts, link routing and Sleep Others with session history

## 0.0.26 (2026-12-14)

- Show Quick Switcher actions only when they are available

## 0.0.25 (2026-12-14)

- Exercise Move, Sleep and wake across a disposable Chrome restart

## 0.0.24 (2026-12-14)

- Keep concurrent profile launches and wake checks independent

## 0.0.23 (2026-12-14)

- Separate Chrome and UI state and enforce Swift 6 concurrency checks

## 0.0.22 (2026-12-14)

- Defer locked tab fallback selection until after the keyboard callback

## 0.0.21 (2026-12-14)

- Verify the app architecture with the Xcode input order

## 0.0.20 (2026-12-14)

- Choose the best search match and protect tabs during rapid switching

## 0.0.19 (2026-12-14)

- Verify Chrome sessions and destination tabs before closing originals

## 0.0.18 (2026-12-14)

- Test on macOS Intel and verify the Apple silicon app in CI

## 0.0.17 (2026-12-14)

- Run regression tests and verify the signed macOS build in CI

## 0.0.16 (2026-12-11)

- Lock Chrome tab groups so ⌘W switches tabs instead of closing them

## 0.0.15 (2026-12-10)

- Lock pinned tabs so ⌘W switches to another tab instead of closing them

## 0.0.14 (2026-12-10)

- Recognize swipes over Chrome 159's sidebar overlay layers

## 0.0.13 (2026-12-10)

- Detect Chrome's vertical tab sidebar in windows with few tabs

## 0.0.12 (2026-12-10)

- Ignore headless Chrome instances so switching survives Chrome restarts and updates

## 0.0.11 (2026-11-25)

- Open Chrome profiles via Profiles menu or direct executable to eliminate launch delays

## 0.0.10 (2026-11-25)

- Default menu bar icon to off

## 0.0.9 (2026-11-24)

- Prevent duplicate profile opens and focus newly opened Chrome windows

## 0.0.8 (2026-11-24)

- Dock profile dots cleanly above Chrome's New Tab button with Retina emojis and frosted capsule

## 0.0.7 (2026-11-24)

- Add Unified Window Mode, Quick Switcher, Switch HUD, Move Tab, Sleep Profile, and Menu Bar companion

## 0.0.6 (2026-11-24)

- Record approved write access for the Paracord project

## 0.0.5 (2026-11-24)

- Link ProfileSlide to its Paracord project

## 0.0.4 (2026-11-20)

- Automatically push completed changes on main and sync their changelog versions

## 0.0.3 (2026-11-20)

- Dismiss the open-profile prompt when typing or clicking back in Chrome

## 0.0.2 (2026-11-20)

- Automatically update the app version and changelog when changes land (#9)

## 0.0.1 (2026-11-20)

- Switch between Chrome profiles with a sidebar swipe or Control+number. Closed profiles prompt before opening.
- Keep profile settings across renames using Chrome's directory IDs, and distinguish profiles with the same account name.
- Follow the first-launch guide to enable vertical tabs and Accessibility access.

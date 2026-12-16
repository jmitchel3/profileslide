# ProfileSlide

**Arc is dead. ProfileSlide brings smooth profile switching to Chrome: keyboard shortcuts and mouse slides.**

![ProfileSlide: swipe the tab sidebar to switch profiles, ⌃number to jump, and open closed profiles](docs/demo.gif)

## Give this to your agent

Paste this prompt into Claude Code, Codex, or another coding agent on your Mac.

```text
Install ProfileSlide (https://github.com/jmitchel3/profileslide) on my Mac.
Check for macOS 26+, Google Chrome, and the Xcode command line tools. Clone the repo,
run ./build.sh, copy build/ProfileSlide.app to /Applications, and open the installed app.
Walk me through the three screens in the app’s illustrated setup guide.
If I dismiss it, I can resume anytime in Settings > Show Setup Guide.

1. Start with Chrome’s tabs. Ask me to open Chrome and choose View > Show Tabs Vertically.
   If the tabs are already on the left, I can continue. Wait until I confirm the sidebar is visible.
2. Explain that ProfileSlide needs Accessibility to recognize swipes and bring Chrome windows
   forward. Have me enable ProfileSlide in System Settings > Privacy & Security > Accessibility.
   The guide advances when macOS grants access. If access is already allowed, choose Continue.
3. Help me switch to another Chrome profile. Swipe sideways over the tab sidebar.
   If the other profile is closed, choose Open when prompted. If I have
   only one profile, show me Chrome’s profile icon > Add Chrome profile, or let me finish later.
   Wait until I see the other profile’s window.

After the switch, show me how to reopen Settings by right-clicking the dots or launching
ProfileSlide again. Offer to customize my emoji, profile order, and hidden profiles. If I
want changes, read ~/Library/Application Support/ProfileSlide/config.json, list my profiles,
and preserve my other settings when saving my choices.
```

## What it does

Arc-style space switching for Google Chrome on macOS. Swipe sideways with two fingers (trackpad or Magic Mouse) on Chrome's vertical tab sidebar to move between Chrome profiles. A row of profile icons sits at the bottom of the sidebar, like Arc's space dots.

- Swipe left or right on the sidebar to select the next or previous profile in dot order, with live swipe feedback, trackpad haptics, and a frosted-glass profile switch HUD. Open profiles come forward immediately. For a closed profile, choose **Open** or press Return to open it, press Esc to cancel, or swipe again to keep browsing (or turn off confirmation to open immediately).
- **Unified Window Mode**: switching to another open profile on the same display automatically aligns its window frame to the current window so Chrome feels like one single browser with Arc spaces.
- **Interactive profile dots** at the bottom of the sidebar tracked in real time via `AXObserver`: hover to preview name and shortcut, click to jump/open, **⌥-click** to move the current tab to that profile, or right-click to switch, move tabs, or **Sleep** (save tabs & close window to free RAM).
- **Command Bar** searches profiles, open tabs and sleeping profiles’ saved pages. Press `⌃Space` in Chrome or `⌃⌥Space` in any app.
- **Customizable shortcuts** jump to a profile by position or by a key that stays with it. Press Control + backtick to return to the previous profile.
- **Link Routing** can open links from Mail, Slack and other apps in the right Chrome profile. Set rules for specific hosts, subdomains and paths.
- **Arc-style pinned tab & tab group lock**: pressing `⌘W` on a pinned tab or a tab inside a Chrome Tab Group jumps back to your previous unlocked tab (or cycles to another tab) instead of closing it, middle-clicking won't close locked tabs or group headers, and moving a locked tab opens it in the target profile while keeping the source tab in place.
- **Optional menu bar companion**: jump to any Chrome profile, move the active tab, or sleep open profiles from any app (off by default; enable in Settings).
- An emoji per profile, custom order, swipe sensitivity & reverse direction, and hide profiles you don't use.
- Per profile, choose what it opens with when it has no window: a new tab, its last session, or a fixed list of pages (fill it from the current tabs or the profile's top sites). Sleeping a profile saves its tabs for a one-time restore the next time you wake it.

## Finding tabs and switching profiles

<img src="docs/command-bar.png" width="510" alt="Searching for github shows matching tabs from Personal and Work and a saved page from the sleeping Design profile.">

Open the Command Bar and type part of a title, address, profile name, email or emoji. Open tabs are fetched from Chrome when you start typing. Profile switching still works if Automation access is unavailable. Hidden profiles and Incognito tabs are excluded from results. Chrome windows that can’t be matched to a profile unambiguously are skipped.

| In the Command Bar | Action |
| --- | --- |
| ↑ and ↓ or Tab and Shift-Tab | Select a result |
| Return | Switch profiles, focus the exact open tab, or wake a sleeping profile and select the saved page |
| Shift-Return | Move the active tab to the selected profile when Chrome is in front |
| Command-Return | Open the typed web address or search Google in the indicated profile |
| Command-A and Command-V | Select the query and paste text |
| Esc or Command-W | Close the Command Bar |

With an empty query, Return switches back to the last visible profile you used that’s still open. If there’s no previous profile, it selects the next one in dot order. Swiping and `⌃←` / `⌃→` always follow dot order.

In **Settings → Command Bar & Shortcuts → Customize…**, click a shortcut to record a combination, press Esc to cancel, or use the × to turn it off. Number keys (`⌃1`–`⌃9` by default) follow the visible order. Individual shortcuts stay with their Chrome profile through renames and reordering. A hidden profile’s shortcut is inactive. If macOS already uses a combination, choose another.

**Open the Command Bar with ⌘T** is off by default. When enabled, ⌘T in a recognized, visible Chrome profile puts the new-tab action first. Press Return on an empty query to open Chrome’s New Tab page (or a blank page if the menu command is unavailable), type an address or search to open it in that profile, or arrow down to an existing tab. In the regular Command Bar, pressing Return on a local search never sends it to Google.

## Routing links from other apps

Open **Settings → Link Routing…**. Add rules there, or right-click the dots on a regular webpage, choose **Always Open This Site In**, and review the rule before saving. To receive external links, choose **Make Default…** and confirm with macOS. You can switch back with **Use Chrome…** or change the default browser in System Settings. Links followed inside Chrome stay in Chrome.

| Rule | What it matches |
| --- | --- |
| `github.com` | The exact host, including any path |
| `github.com/my-org/*` | The organization page and its descendants, excluding `my-org-other` |
| `*.figma.com` | Subdomains such as `www.figma.com`. Add a separate rule for `figma.com` |

Rules apply to HTTP and HTTPS. Exact hosts take priority over wildcards, then more specific subdomains and longer paths win. Paths are case-sensitive. Queries and fragments pass through to Chrome without affecting the match. For unmatched links, choose **Ask every time** (the default), **Active Chrome profile** or **Specific profile**. An unavailable or hidden destination always prompts. Opening a link in a sleeping profile also restores its saved pages.

## Saving, sleeping and moving tabs

**Sleep** saves the profile’s URLs before closing the captured windows. If Chrome denies access, the file cannot be saved, or the app cannot tell identically positioned windows apart, the originals stay open. Try changing the active tab or moving one window. A profile with only blank New Tab pages stays open.

A moon on a dot marks a sleeping profile. **Sleep Other Profiles…** is available from the Command Bar, dot menu and optional menu bar. Review the list before confirming. The results show which profiles slept and any failures.

In **Settings → Profile Sleep**, choose **Keep Awake** to pin profiles. Both Sleep Other Profiles and automatic sleep skip pinned, active and hidden profiles. You can still sleep an individual pinned profile yourself.

**Sleep idle profiles** is off by default. Choose 1, 2 or 4 hours and confirm to enable it. ProfileSlide checks every 30 seconds while Chrome is in front. Visiting a profile resets its timer. If a profile is idle, ProfileSlide saves its URLs and closes its windows without another prompt. Pin profiles with calls, media, downloads or unfinished forms that could be interrupted.

Select a profile’s opening mode in Settings, then **Session History…**. Review its current saved URLs and up to five distinct earlier snapshots. **Restore** opens missing pages alongside current tabs. **Undo Sleep** recovers a pending sleep. **Clear History…** removes earlier snapshots while preserving the current session. Only profiles using Last Session are captured periodically.

Switch to a sleeping profile to restore its pages. ProfileSlide checks the URLs in Chrome before clearing the pending restore, including repeated pages. If a window remained open or a page redirected, go to the profile in **Settings → Restore Missing Pages**. After checking redirected pages yourself, you can choose **Mark as Restored** to resume automatic snapshots.

**Move** opens a URL in the other profile. It closes the source only after verifying a new destination tab and rechecking the original. Locked tabs and moves started with Chrome in the background leave the original open. If Chrome redirects the new page or verification fails, check both profiles before retrying.

These features transfer URLs only. Save unfinished work first. Form data, navigation history, window layout, active selection, pinned state and tab groups are outside the saved session. With **Last Session**, a successful snapshot of only New Tab pages clears the old list.

## Privacy

ProfileSlide stores its data locally and makes no network requests of its own. Opening a URL loads the page in the selected Chrome profile. Choosing Search Google opens a Google search in Chrome. Local results do not use a search service.

- **Accessibility** lets ProfileSlide read Chrome’s window titles and tab controls, position the dots, and focus windows. A system-wide event tap checks scroll, mouse and keyboard events for gestures, shortcuts and tab locks. Typed text filters local results while the Command Bar is visible. Command-V pastes into the query.
- **Automation** lets ProfileSlide ask Chrome for window metadata and read tab titles and URLs for the Command Bar, the current-site rule, Last Session, Save Now, Use Current Tabs, Sleep, restore verification and Move. Selecting a live result changes the active tab in that window. The Command Bar discards tab results when dismissed. Move checks both profiles. Sleep (including optional automatic sleep) and Move can also ask Chrome to close verified windows or tabs. The app skips Incognito windows when requesting tabs.
- Profile names and theme colors come from Chrome’s Local State and Preferences files. Choosing **Add Top Site** reads that profile’s Top Sites and History databases.
- Under `~/Library/Application Support/ProfileSlide/`, `config.json` stores preferences, shortcut bindings and fixed pages. `routes.json` stores your routing rules and fallback. `sessions.json` stores full URLs, save times, restore status and up to five earlier snapshots per profile. URLs remain after a restore and can include private paths and query strings. Routine logs omit profile names, page titles, URLs, pointer coordinates and typed queries.

## Requirements

- macOS 26 or later
- Google Chrome (the setup guide shows how to turn on vertical tabs)
- Xcode 26 or later, or its command line tools, with Swift 6.2 or later to build

## Build and run

The [GitHub release](https://github.com/jmitchel3/profileslide/releases/latest) includes a locally signed, unnotarized app for Apple silicon on macOS 26 or later. To build from source, run these commands on your Mac.

```sh
./build.sh
open build/ProfileSlide.app
```

The first launch opens an illustrated guide.

<img src="docs/setup-tabs.png" width="510" alt="Step 1 of ProfileSlide setup shows Chrome tabs moving from the top of the window into the left sidebar.">

1. In Chrome, choose **View → Show Tabs Vertically**. Return to ProfileSlide and select **My tabs are on the side**. [Chrome’s vertical tabs guide](https://support.google.com/chrome/answer/2391819?hl=en)
2. Choose **Open Accessibility Settings** and turn on **ProfileSlide**. If access is already allowed, choose **Continue**.
3. Swipe sideways over the sidebar. If the profile is closed, choose **Open** when prompted. You can also click a dimmed dot to open that profile directly. If you have one profile, use Chrome’s profile icon to add a second. [Chrome’s profiles guide](https://support.google.com/chrome/answer/2364824?hl=en)

The guide appears automatically once. **Finish later**, Esc, or closing the window saves your place. Open **Settings → Show Setup Guide…** to resume. Once you switch profiles successfully, the guide closes and the same Settings button lets you replay it.

To keep the permission across rebuilds, sign with a stable identity. `build.sh` uses a local self-signed identity in `~/Library/Application Support/ProfileSlide/signing/signing.keychain-db` if one exists, and otherwise falls back to ad-hoc signing (macOS then asks again after each rebuild).

## Settings

After closing the guide, reopen the running app from Spotlight or Finder to see Settings, or right-click the profile dots and choose **Settings…**. While Setup or Settings is open the app has a Dock icon. Close the windows or press ⌘Q to return it to the background. **Quit Completely** (or ⌥⌘Q) stops it.

Settings are stored in `~/Library/Application Support/ProfileSlide/config.json`:

```json
{
  "controlNumberShortcuts": true,
  "profiles": [
    { "dir": "Default", "emoji": "🎮", "hidden": false },
    { "dir": "Profile 2", "emoji": "💼", "hidden": false }
  ]
}
```

`dir` is Chrome’s profile directory. It stays the same when you rename a profile. Older entries using `match` still work when the email or profile name identifies one profile. Settings writes directory IDs on the next save. The list order is the dot and swipe order. Profiles not listed follow in Chrome's order. An empty `emoji` draws a dot in the profile's theme color.

Logs: `~/Library/Logs/ProfileSlide/poc.log`.

## How it works

- The event tap switches profiles by swipe when Chrome is frontmost and the gesture starts over Chrome's vertical tab strip, which Chrome exposes to the Accessibility API as a tall `AXTabGroup`. Its live frame is used, so resizing the sidebar just works.
- Chrome suffixes window titles with the profile name when more than one profile exists. That maps windows to profiles listed in Chrome's `Local State` file.
- Profile colors come from each profile's theme in its `Preferences` file.
- The dots are a borderless, non-activating panel positioned over the bottom of the sidebar.

## Testing

`Tests/run.sh` compiles the regression suites with the same Swift 6 concurrency settings as the app. They replay gestures and keyboard input locally, use simulated Chrome windows and Accessibility trees, and create disposable session files and SQLite databases. The tests do not send input to the desktop or open Chrome.

The macOS checks workflow runs these tests and cross-compiles the Apple silicon app on a macOS 26 Intel runner. It verifies the architecture, deployment target, signature and bundle versions. By default, local builds target the current Mac.

For an optional live check, `Tests/live-chrome.sh` starts a separate Google Chrome from `/Applications` with temporary profiles and local pages. It may briefly bring Chrome forward and request Automation permission. The test verifies the process and data directory before reading windows. It checks cross-profile search and selection, a failed launch, moving a tab with a duplicate title, Sleep, selecting a restored page after a restart, cold launches of two profiles and the blank-tab fallback. It also simulates an hour of inactivity and verifies that only the background profile closes. It supplies the Accessibility profile labels from the test setup. Check real sidebar gestures, pinned and grouped tabs, and multi-display focus separately on a Mac with Accessibility enabled.

## Versioning

Each change that lands on `main` increments the patch version and build number and adds an entry to the [changelog](CHANGELOG.md). Use a descriptive PR title when squash-merging, or a descriptive commit subject when pushing directly. `build.sh` reads both version numbers from `version.json`.

To enable automatic pushes in a development clone, run `git config --local core.hooksPath .githooks` once. Committing on `main` then pushes the change to `origin/main` and waits briefly for GitHub’s version and changelog commit so the next change starts from that version.

## License

MIT

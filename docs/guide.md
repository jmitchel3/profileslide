# ProfileSlide guide

[Back to the README](../README.md)

- [Setup](#setup)
- [All features](#all-features)
- [Finding tabs and switching profiles](#finding-tabs-and-switching-profiles)
- [Routing links from other apps](#routing-links-from-other-apps)
- [Saving, sleeping and moving tabs](#saving-sleeping-and-moving-tabs)
- [Coloring each profile’s windows](#coloring-each-profiles-windows)
- [Settings](#settings)

## Setup

The first launch opens an illustrated guide.

<img src="setup-tabs.png" width="510" alt="Step 1 of ProfileSlide setup shows Chrome tabs moving from the top of the window into the left sidebar.">

1. In Chrome, choose **View → Show Tabs Vertically**. Return to ProfileSlide and select **My tabs are on the side**. [Chrome’s vertical tabs guide](https://support.google.com/chrome/answer/2391819?hl=en)
2. Choose **Open Accessibility Settings** and turn on **ProfileSlide**. If access is already allowed, choose **Continue**. If macOS blocks Chrome’s profile list, the guide then asks you to choose **Open Full Disk Access Settings**. Turn on **ProfileSlide**, click **Choose Folders** and allow the **Google** folder.
3. Point at the sidebar or profile dots. Slide one finger sideways on a Magic Mouse or two fingers on a trackpad, without clicking. If the profile is closed, choose **Open** when prompted. You can also click a dimmed dot to open that profile directly. If you have one profile, use Chrome’s profile icon to add a second. [Chrome’s profiles guide](https://support.google.com/chrome/answer/2364824?hl=en)

The guide appears automatically once. **Finish later**, Esc, or closing the window saves your place. Open **Settings → Show Setup Guide…** to resume. Once you switch profiles successfully, the guide closes and the same Settings button lets you replay it.

Under **Settings → Switching & Feel**, choose **Light** for shorter swipes or **Reverse swipe direction** to swap left and right. **Swipe anywhere in the Chrome window** also lets you start a swipe over a page. This is off by default because it replaces horizontal page scrolling and swipe navigation in the focused window. Vertical page scrolling still works.

## All features

- With a mouse or remote desktop, drag from one dot to another and release to switch. Release outside the dots to cancel. Scroll up or down directly over the dots to switch profiles, or swipe horizontally anywhere on the tab sidebar.
- Swipe left or right on the sidebar to select the next or previous profile in dot order, with live swipe feedback, trackpad haptics, and a frosted-glass profile switch HUD. Open profiles come forward immediately. For a closed profile, choose **Open** or press Return to open it, press Esc to cancel, or swipe again to keep browsing (or turn off confirmation to open immediately).
- **Unified Window Mode**: switching to another open profile on the same display automatically aligns its window frame to the current window so Chrome feels like one browser.
- **Interactive profile dots** at the bottom of the sidebar tracked in real time via `AXObserver`: hover to preview name and shortcut, click to jump/open, **⌥-click** to move the current tab to that profile, or right-click to switch, move tabs, or **Sleep** (save tabs & close window to free RAM).
- **Command Bar** searches profiles, open tabs and sleeping profiles’ saved pages. Press `⌃Space` in Chrome or `⌃⌥Space` in any app.
- **Customizable shortcuts** jump to a profile by position or by a key that stays with it. Press Control + backtick to return to the previous profile.
- **Link Routing** can open links from Mail, Slack and other apps in the right Chrome profile. Set rules for specific hosts, subdomains and paths.
- **Pinned tab & tab group lock**: pressing `⌘W` on a pinned tab or a tab inside a Chrome Tab Group jumps back to your previous unlocked tab (or cycles to another tab) instead of closing it, middle-clicking won't close locked tabs or group headers, and moving a locked tab opens it in the target profile while keeping the source tab in place.
- **Optional menu bar companion**: jump to any Chrome profile, move the active tab, or sleep open profiles from any app (off by default; enable in Settings).
- **Window colors**: make a solid Chrome theme for each profile. The dots match it.
- An emoji per profile, custom order, swipe sensitivity & reverse direction, and hide profiles you don't use.
- Per profile, choose what it opens with when it has no window: a new tab, its last session, or a fixed list of pages (fill it from the current tabs or the profile's top sites). Sleeping a profile saves its tabs for a one-time restore the next time you wake it.

## Finding tabs and switching profiles

<img src="command-bar.png" width="510" alt="Searching for lisbon shows matching tabs from Work and Personal and a saved page from the sleeping Band profile.">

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

## Coloring each profile’s windows

Chrome’s own color picker gives windows a pale tint. ProfileSlide has optional themes built in, and can make one in any solid color, so each profile’s windows and tab sidebar are easy to tell apart. The profile’s dot, switch banner and search labels use the same color.

1. In Settings, click the palette next to a profile. Under **Window Color**, pick a color and choose **Install Theme…**. ProfileSlide copies the theme’s folder path and opens Chrome’s Extensions page in that profile.
2. Turn on **Developer mode** at the top right, then choose **Load unpacked**.
3. Press ⇧⌘G, paste, and press Return. Check that the folder has the color’s name, then choose **Select**. If Chrome loads a different color, ProfileSlide tells you and copies the path again.

Chrome doesn’t let other apps install themes, so you do steps 2 and 3 once for each color in each profile. Themes stay in `~/Library/Application Support/ProfileSlide/themes/`. Keep the folder: Chrome loads them from there.

To restore the default, click the palette next to the profile in **Settings**. Under **Window Color**, choose **Reset Theme…** and confirm the profile name. If it’s closed, open it first. This works for Chrome’s built-in colors and installed themes. ProfileSlide keeps the theme folders so other profiles can keep using them.

ProfileSlide opens that profile’s **Appearance** settings and tries to press Chrome’s theme reset button. If Chrome needs you to finish, choose **Reset to default** next to **Theme** on `chrome://settings/appearance`. Leave the separate **Reset settings** page alone. It changes other browser preferences too.

Themes from the Chrome Web Store work too. The dot picks up their color.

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

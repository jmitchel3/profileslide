# ProfileSlide

**Switch Chrome profiles with a swipe.**

Keep work, personal and side projects in separate Chrome profiles, and move between them as if they were one browser. Free and open source for macOS.

![ProfileSlide: swipe the tab sidebar to switch profiles, press Control and a number to jump, and open closed profiles](docs/demo.gif)

### [⬇ Download for Mac](https://github.com/jmitchel3/profileslide/releases/latest)

Needs an Apple silicon Mac, macOS 26 or later, and Google Chrome. On an Intel Mac, [build from source](#build-from-source).

## Why ProfileSlide

Chrome profiles keep accounts, logins and tabs apart. Getting between them means hunting for the right window or opening the profile menu. ProfileSlide makes it one gesture, in the Chrome you already use.

### Swipe to switch

Point at Chrome’s vertical tabs or the profile dots. Slide **one finger on a Magic Mouse** or **two fingers on a trackpad** sideways. To switch while pointing at a page, enable **Swipe anywhere in the Chrome window** in Settings. You can also press `⌃1` to `⌃9`, or click a profile’s dot at the bottom of the sidebar. The next profile’s window lines up with the one you left.

### Search tabs across every profile

Press `⌃Space` in Chrome, or `⌃⌥Space` in any app. Type a few letters to find an open tab in any profile, or a saved page in a sleeping one.

<img src="docs/command-bar.png" width="510" alt="Searching for lisbon shows matching tabs from Work and Personal and a saved page from the sleeping Band profile.">

### Open links in the right profile

Send GitHub links from Slack to Work and everything else to Personal. Set rules by site, subdomain or path, or have ProfileSlide ask each time.

### Give each profile its own color

Optional Chrome themes are built in, in any solid color, so you can tell Work from Personal at a glance. The [guide](docs/guide.md#coloring-each-profiles-windows) shows how to load a theme in Chrome and restore the default with **Reset Theme…**.

### Sleep profiles you’re not using

Save a profile’s tabs and close its windows to free memory. Its pages come back when you switch to it again. Idle profiles can sleep automatically after 1, 2 or 4 hours (off by default).

There’s more in the [guide](docs/guide.md): custom shortcuts, an emoji for each profile, moving tabs between profiles, and protection against closing pinned or grouped tabs with `⌘W`.

## Private by design

ProfileSlide makes no network requests of its own. It has no account and no analytics, and its data stays on your Mac. The code is all here to read.

ProfileSlide needs these permissions:

- **Accessibility**, to recognize swipes and shortcuts and to bring Chrome windows forward.
- **Automation**, to read, open and close Chrome tabs for search, Sleep and Move. Incognito tabs are left alone.
- **Chrome’s folder**, on Macs where macOS blocks it, to read your list of profiles. macOS doesn’t ask for this one, so the setup guide shows you where to allow it.

[What each permission is used for, and what is stored](docs/privacy.md)

## Install

1. Download the ZIP from the [latest release](https://github.com/jmitchel3/profileslide/releases/latest), unzip it, and move ProfileSlide to Applications.
2. Open ProfileSlide. The app isn’t notarized by Apple yet, so macOS blocks the first launch. Dismiss the warning, then go to **System Settings → Privacy & Security** and choose **Open Anyway**.
3. Follow the three-step setup guide in the app. It shows you how to turn on Chrome’s vertical tabs, allow Accessibility, and make your first switch.

After you update the downloaded app, macOS may ask you to allow Accessibility again.

### Have your coding agent do it

Paste this prompt into Claude Code, Codex, or another coding agent on your Mac. It builds the app from source and walks you through setup.

<details>
<summary>Show the prompt</summary>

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
3. Help me switch to another Chrome profile. Swipe sideways over the tab sidebar with one
   finger on a Magic Mouse or two on a trackpad.
   If the other profile is closed, choose Open when prompted. If I have
   only one profile, show me Chrome’s profile icon > Add Chrome profile, or let me finish later.
   Wait until I see the other profile’s window.

After the switch, show me how to reopen Settings by right-clicking the dots or launching
ProfileSlide again. Offer to customize my emoji, profile order, and hidden profiles. If I
want changes, read ~/Library/Application Support/ProfileSlide/config.json, list my profiles,
and preserve my other settings when saving my choices.
```

</details>

### Build from source

You need Xcode 26 or later, or its command line tools, with Swift 6.2 or later.

```sh
git clone https://github.com/jmitchel3/profileslide.git
cd profileslide
./build.sh
open build/ProfileSlide.app
```

## Learn more

- [Guide](docs/guide.md): every feature, shortcut and setting
- [Privacy and permissions](docs/privacy.md)
- [Development](docs/development.md): how it works, testing and versioning
- [Changelog](CHANGELOG.md)

## License

[MIT](LICENSE)

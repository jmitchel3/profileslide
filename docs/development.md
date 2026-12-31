# Development

[Back to the README](../README.md)

## Build

You need macOS 26 or later, and Xcode 26 or later or its command line tools, with Swift 6.2 or later.

```sh
./build.sh
open build/ProfileSlide.app
```

To keep the permission across rebuilds, sign with a stable identity. `build.sh` uses a local self-signed identity in `~/Library/Application Support/ProfileSlide/signing/signing.keychain-db` if one exists, and otherwise falls back to ad-hoc signing (macOS then asks again after each rebuild).

## How it works

- With Chrome in front, the event tap uses the overlay’s verified tab strip frame to recognize horizontal swipes. The dots also accept vertical scrolling. Optional whole-window swipes require an identified, focused profile. AppKit handles discrete swipes and scrolls that miss the tap. Both input paths use the same direction and sensitivity settings for scrolling.
- Chrome suffixes window titles with the profile name when more than one profile exists. That maps windows to profiles listed in Chrome's `Local State` file.
- Profile colors come from each profile's theme in its `Preferences` file. If a theme is installed, that file has its folder, and the color comes from the theme's `manifest.json`. Reset uses the theme-specific Accessibility button on Chrome’s Appearance page and checks Preferences for the result.
- The dots are a borderless, non-activating panel positioned over the bottom of the sidebar.

## Testing

`Tests/run.sh` compiles the regression suites with the same Swift 6 concurrency settings as the app. They replay gestures and keyboard input locally, use simulated Chrome windows and Accessibility trees, and create disposable session files and SQLite databases. The tests do not send input to the desktop or open Chrome.

The macOS checks workflow runs these tests and cross-compiles the Apple silicon app on a macOS 26 Intel runner. It verifies the architecture, deployment target, signature and bundle versions. By default, local builds target the current Mac.

For an optional live check, `Tests/live-chrome.sh` starts a separate Google Chrome from `/Applications` with temporary profiles and local pages. It may briefly bring Chrome forward and request Automation permission. The test verifies the process and data directory before reading windows. It checks cross-profile search and selection, a failed launch, moving a tab with a duplicate title, Sleep, selecting a restored page after a restart, cold launches of two profiles and the blank-tab fallback. It also simulates an hour of inactivity and verifies that only the background profile closes. It supplies the Accessibility profile labels from the test setup. Check real sidebar gestures, pinned and grouped tabs, and multi-display focus separately on a Mac with Accessibility enabled.

## Images

The demo and social images come from one page, `scripts/demo/scene.html`. Open it in Chrome to preview changes. Rendering needs [uv](https://docs.astral.sh/uv/), ffmpeg and Google Chrome.

```sh
uv run scripts/make-demo-gif.py            # docs/demo.gif
uv run scripts/make-demo-gif.py --cta      # docs/demo-cta.gif, with an end card for sharing
uv run scripts/make-demo-gif.py --social   # docs/social-preview.png
scripts/make-screenshots.sh                # docs/command-bar.png and docs/setup-tabs.png
```

The screenshots are the app’s own views with made-up profiles. GitHub doesn’t read the social image from the repository. After changing it, upload it under **Settings → General → Social preview**.

## Versioning

Each change that lands on `main` increments the patch version and build number and adds an entry to the [changelog](../CHANGELOG.md). Use a descriptive PR title when squash-merging, or a descriptive commit subject when pushing directly. `build.sh` reads both version numbers from `version.json`.

To enable automatic pushes in a development clone, run `git config --local core.hooksPath .githooks` once. Committing on `main` then pushes the change to `origin/main` and waits briefly for GitHub’s version and changelog commit so the next change starts from that version.

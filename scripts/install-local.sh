#!/usr/bin/env bash
# Builds the version on main, installs it in /Applications and relaunches it.
set -euo pipefail
cd "$(cd "$(dirname "$0")/.." && pwd -P)"

BUILT=build/ProfileSlide.app
INSTALLED=/Applications/ProfileSlide.app
BUNDLE_ID=io.github.profileslide
version_of() { plutil -extract CFBundleShortVersionString raw "$1/Contents/Info.plist"; }

# Only install what has landed, after GitHub has recorded its version.
git fetch --quiet origin main
if [[ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]]; then
  echo "This checkout isn't at origin/main. Sync it first." >&2
  exit 1
fi
if [[ -n "$(git status --porcelain -- Sources Resources/AppIcon.icns build.sh version.json)" ]]; then
  echo "The app's source files have uncommitted changes." >&2
  exit 1
fi
PENDING=$(git rev-list --count "$(plutil -extract lastChange raw version.json)..HEAD" -- . ':(exclude)version.json' ':(exclude)CHANGELOG.md')
if [[ "$PENDING" != 0 ]]; then
  echo "GitHub hasn't recorded this version yet. Try again after Record landed changes finishes." >&2
  exit 1
fi

./build.sh
codesign --verify --strict "$BUILT"
VERSION=$(version_of "$BUILT")

# Copy first, so the app is only stopped for the swap.
STAGE=$(mktemp -d /Applications/.ProfileSlide.XXXXXX)
trap 'rm -rf "$STAGE"' EXIT
ditto "$BUILT" "$STAGE/new.app"

# Ask for a normal quit. This needs no Automation permission.
osascript -l JavaScript - "$BUNDLE_ID" >/dev/null <<'JS'
ObjC.import('AppKit');
function run(argv) {
  const running = () => ObjC.unwrap($.NSRunningApplication.runningApplicationsWithBundleIdentifier(argv[0]));
  running().forEach(app => app.terminate);
  for (let i = 0; i < 50 && running().length; i++) {
    $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(0.2));
  }
  if (running().length) throw new Error('ProfileSlide did not quit. Nothing was replaced.');
}
JS

if [[ -d "$INSTALLED" ]]; then mv "$INSTALLED" "$STAGE/old.app"; fi
if ! mv "$STAGE/new.app" "$INSTALLED"; then
  if [[ -d "$STAGE/old.app" ]]; then mv "$STAGE/old.app" "$INSTALLED"; open "$INSTALLED"; fi
  exit 1
fi
open "$INSTALLED"

for _ in $(seq 1 20); do
  if pgrep -f "^$INSTALLED/Contents/MacOS/ProfileSlide" >/dev/null; then
    echo "Running ProfileSlide $(version_of "$INSTALLED") from $INSTALLED"
    exit 0
  fi
  sleep 0.5
done
echo "Installed ProfileSlide $VERSION, but it didn't start." >&2
exit 1

#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
stable="/Applications/MorphCursor.app"
candidate="$root/dist/MorphCursor.app"
for bundle in "$stable" "$candidate"; do
    test -x "$bundle/Contents/MacOS/MorphCursor"
    test "$(plutil -extract CFBundleIdentifier raw "$bundle/Contents/Info.plist")" = "com.librajiang.MorphCursor"
    codesign --verify --deep --strict "$bundle"
done
if [[ "${1:-}" == "--preflight" ]]; then
    printf 'Ready: %s\n' "$candidate"
    exit 0
fi
if [[ $# -ne 0 ]]; then
    printf 'Usage: bash scripts/try-hybrid.sh [--preflight]\n' >&2
    exit 64
fi

stable_running() {
    pgrep -f '^/Applications/MorphCursor[.]app/Contents/MacOS/MorphCursor( +--start-minimized)?$' >/dev/null
}

restore_stable() {
    if ! stable_running; then
        open -g "$stable" --args --start-minimized
    fi
}

stable_running || { printf 'Start the installed MorphCursor first.\n' >&2; exit 1; }
trap restore_stable EXIT
swift -e 'import AppKit
import Carbon
guard !IsSecureEventInputEnabled(), NSEvent.pressedMouseButtons == 0 else { exit(1) }
let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.librajiang.MorphCursor")
guard let app = apps.first(where: { $0.bundleURL?.path == "/Applications/MorphCursor.app" }),
      app.terminate() else { exit(1) }'
for attempt in {1..50}; do
    if ! stable_running; then break; fi
    sleep 0.1
done
if stable_running; then
    printf 'The installed app has not exited. Trial cancelled.\n' >&2
    exit 1
fi
"$candidate/Contents/MacOS/MorphCursor" --hybrid-trial

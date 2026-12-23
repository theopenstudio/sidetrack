#!/bin/bash
# Package a signed Sidetrack ZIP, or install the app in /Applications with --install.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ($# -eq 1 && "$1" != "--install") ]]; then
  echo "Usage: $0 [--install]" >&2
  exit 1
fi

swift build -c release
stage=$(mktemp -d "${TMPDIR:-/tmp}/sidetrack-build.XXXXXX")
trap 'rm -rf "$stage"' EXIT
APP="$stage/Sidetrack.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Sidetrack "$APP/Contents/MacOS/Sidetrack"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

set_option() {
  local key="$1" value="$2"
  if [[ -n "$value" ]]; then
    plutil -replace "$key" -string "$value" "$APP/Contents/Info.plist" 2>/dev/null ||
      plutil -insert "$key" -string "$value" "$APP/Contents/Info.plist"
  fi
}
set_option SidetrackFeedbackEndpoint "${SIDETRACK_FEEDBACK_ENDPOINT:-}"
set_option SidetrackTodoistClientID "${SIDETRACK_TODOIST_CLIENT_ID:-}"
set_option SidetrackTodoistRedirectURI "${SIDETRACK_TODOIST_REDIRECT_URI:-}"

# A stable identity keeps Screen Recording permission across rebuilds.
IDENTITY="${SIDETRACK_SIGNING_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')}"
if [[ -n "$IDENTITY" ]]; then
  codesign --force --sign "$IDENTITY" --identifier com.theopenstudio.sidetrack "$APP"
  echo "Signed with $IDENTITY"
else
  codesign --force --sign - --identifier com.theopenstudio.sidetrack "$APP"
  echo "Ad-hoc signed: macOS permissions may need to be granted again after installation."
fi
codesign --verify --strict "$APP"

if [[ "${1:-}" == "--install" ]]; then
  DEST=/Applications/Sidetrack.app
  # Quit only an instance running from the intended destination.
  pids=$(pgrep -f "^${DEST}/Contents/MacOS/Sidetrack( |$)" || true)
  if [[ -n "$pids" ]]; then
    while IFS= read -r pid; do kill -TERM "$pid" 2>/dev/null || true; done <<< "$pids"
    for attempt in {1..50}; do
      pgrep -f "^${DEST}/Contents/MacOS/Sidetrack( |$)" >/dev/null || break
      sleep .2
    done
    if pgrep -f "^${DEST}/Contents/MacOS/Sidetrack( |$)" >/dev/null; then
      echo "Sidetrack did not quit. Installation cancelled." >&2
      exit 1
    fi
  fi
  if [[ -d "$DEST" ]]; then mv "$DEST" "$stage/previous.app"; fi
  if ! mv "$APP" "$DEST"; then
    [[ ! -d "$stage/previous.app" ]] || mv "$stage/previous.app" "$DEST"
    exit 1
  fi
  codesign --verify --strict "$DEST"
  open "$DEST"
  echo "Installed and launched $DEST"
else
  mkdir -p build
  ditto -c -k --sequesterRsrc --keepParent "$APP" build/Sidetrack.zip
  echo "Packaged build/Sidetrack.zip"
fi

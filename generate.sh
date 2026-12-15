#!/bin/bash
# Builds one "Ardia (<profile>).app" per Ardia profile. Each app opens the links it
# receives in that profile, so Velja (or anything else) can pick it as a browser.
#
# Usage: ./generate.sh [-o <output dir>] [-n] [--no-prune]
#   -o DIR      where to put the apps (default: ~/Applications/Veljardia)
#   -n          dry run: list the profiles and what would happen, change nothing
#   --no-prune  keep apps for profiles that no longer exist (or were renamed)
#
# Needs Ardia running and its `ardia` CLI (ARDIA_CLI, default: the one on PATH), which
# both this script and the apps use. Apps whose profile and source are unchanged are
# left alone.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SRC="$HERE/src/main.swift"
ARDIA="${ARDIA_APP:-/Applications/Ardia.app}"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
OUT="$HOME/Applications/Veljardia"
DRY=0
PRUNE=1

while [ $# -gt 0 ]; do
  case "$1" in
    -o) OUT="${2:?-o needs a directory}"; shift 2 ;;
    -n|--dry-run) DRY=1; shift ;;
    --no-prune) PRUNE=0; shift ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

[ -d "$ARDIA" ] || { echo "Ardia not found at $ARDIA (set ARDIA_APP)" >&2; exit 1; }
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"

ARDIA_CLI="${ARDIA_CLI:-$(command -v ardia || echo "$HOME/.local/bin/ardia")}"
[ -x "$ARDIA_CLI" ] || { echo "ardia CLI not found at $ARDIA_CLI (set ARDIA_CLI)" >&2; exit 1; }

# One "id<TAB>name" line per profile, in Ardia's sidebar order.
PROFILES="$("$ARDIA_CLI" call profiles.list --json | /usr/bin/python3 -I -c '
import json, sys
for p in json.load(sys.stdin):
    print(p["id"].replace("\t", " ") + "\t" + p["name"].replace("\t", " ").replace("\n", " "))
')" || { echo "Couldn't read the profiles from Ardia. Is it running?" >&2; exit 1; }
[ -n "$PROFILES" ] || { echo "Ardia reported no profiles" >&2; exit 1; }

BIN=""
build_binary() {
  [ -n "$BIN" ] && return
  BIN="$(mktemp -d)/ArdiaProfileOpener"
  swiftc -O -o "$BIN" "$SRC"
}

# Ardia's full icon lives in its asset catalog (up to 1024 px, with dark and tinted
# variants); AppIcon.icns only goes up to 256 px and stays as the fallback.
ICON_SUM="$(cat "$ARDIA/Contents/Resources/AppIcon.icns" "$ARDIA/Contents/Resources/Assets.car" | shasum | cut -d' ' -f1)"
SRC_SUM="$(shasum "$SRC" "$0" | shasum | cut -d' ' -f1)"
KEEP=()

while IFS=$'\t' read -r ID NAME; do
  [ -n "$ID" ] || continue
  # "/" and ":" can't appear in a file name.
  SAFE_NAME="$(printf '%s' "$NAME" | tr '/:' '--')"
  SLUG="$(printf '%s' "$ID" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//; s/-*$//')"
  APP="$OUT/Ardia ($SAFE_NAME).app"
  KEEP+=("$APP")
  STAMP="$(printf '%s\n' "$SRC_SUM" "$ICON_SUM" "$ARDIA_CLI" "$ID" "$NAME" | shasum | cut -d' ' -f1)"

  if [ "$(cat "$APP/Contents/Resources/build-stamp" 2>/dev/null)" = "$STAMP" ]; then
    echo "unchanged  $NAME  ($ID)  →  $APP"
    continue
  fi
  echo "build      $NAME  ($ID)  →  $APP"
  [ "$DRY" = 1 ] && continue

  build_binary
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  cp "$BIN" "$APP/Contents/MacOS/ArdiaProfileOpener"
  cp "$ARDIA/Contents/Resources/AppIcon.icns" "$ARDIA/Contents/Resources/Assets.car" "$APP/Contents/Resources/"
  echo "$STAMP" > "$APP/Contents/Resources/build-stamp"

  P="$APP/Contents/Info.plist"
  cat > "$P" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>ArdiaProfileOpener</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1.0</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>Web URL</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>CFBundleURLSchemes</key><array><string>http</string><string>https</string></array>
  </dict></array>
  <key>CFBundleDocumentTypes</key>
  <array><dict>
    <key>CFBundleTypeName</key><string>Web document</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSItemContentTypes</key><array><string>public.html</string><string>public.xhtml</string></array>
  </dict></array>
</dict>
</plist>
PLIST
  # plutil does the XML escaping for names with &, < or quotes.
  plutil -insert CFBundleIdentifier -string "local.ardia-profile.$SLUG" "$P"
  plutil -insert CFBundleName -string "Ardia ($NAME)" "$P"
  plutil -insert ArdiaCLI -string "$ARDIA_CLI" "$P"
  plutil -insert ArdiaProfileID -string "$ID" "$P"
  plutil -insert ArdiaProfileName -string "$NAME" "$P"

  codesign --force -s - "$APP" 2>/dev/null
  "$LSREGISTER" -f "$APP"
done <<< "$PROFILES"

# Remove apps this script made earlier whose profile is gone or was renamed.
if [ "$PRUNE" = 1 ]; then
  for APP in "$OUT"/*.app; do
    [ -e "$APP" ] || continue
    plutil -extract ArdiaProfileID raw "$APP/Contents/Info.plist" >/dev/null 2>&1 || continue
    for K in "${KEEP[@]}"; do [ "$K" = "$APP" ] && continue 2; done
    echo "remove     $APP"
    [ "$DRY" = 1 ] && continue
    "$LSREGISTER" -u "$APP" 2>/dev/null || true
    rm -rf "$APP"
  done
fi

[ -n "$BIN" ] && rm -rf "$(dirname "$BIN")"
exit 0

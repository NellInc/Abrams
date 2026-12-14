#!/bin/sh
# Gives checkout runs on macOS the approved Abrams icon in the Dock, the app
# switcher and Stage Manager, which otherwise show the stock engine's icon.
#
# Builds .runtime/Godot-Abrams.app: the pinned engine's Info.plist with only the
# icon swapped (and its document types dropped), the approved icon from
# docs/images conformed to the system outline by tools/app_icon.py, and a link
# to the engine binary. The engine bundle is never modified and the binary is
# the same file, so behaviour is unchanged. tools/godot.sh prefers this wrapper
# whenever it exists. Re-running leaves an up-to-date wrapper untouched.
#
# Usage:  tools/dev_app_icon.sh            build or rebuild the wrapper
#         tools/dev_app_icon.sh --remove   go back to the stock engine icon
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
ENGINE="$ROOT/.runtime/Godot.app"
APP="$ROOT/.runtime/Godot-Abrams.app"
ICON="$ROOT/docs/images/abrams-icon.png"
PYTHON=${ABRAMS_PYTHON:-python3}
"$PYTHON" "$ROOT/tools/source_guard.py" "$ROOT/.runtime" "$APP"

if [ "${1:-}" = --remove ]; then
  rm -rf "$APP"
  echo "Removed $APP"
  exit 0
fi
if [ "$(uname -s)" != Darwin ]; then
  echo 'tools/dev_app_icon.sh: macOS only; other platforms take the window icon from the game itself.' >&2
  exit 2
fi
if [ ! -x "$ENGINE/Contents/MacOS/Godot" ]; then
  echo "tools/dev_app_icon.sh: no pinned engine at $ENGINE" >&2
  exit 2
fi
if [ ! -f "$ICON" ]; then
  echo "tools/dev_app_icon.sh: missing $ICON" >&2
  exit 2
fi

WORK=$(mktemp -d "$ROOT/.runtime/godot-abrams.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/app/Contents/MacOS" "$WORK/app/Contents/Resources"
"$PYTHON" "$ROOT/tools/app_icon.py" icns "$ICON" "$WORK/app/Contents/Resources/Abrams.icns"

cp "$ENGINE/Contents/Info.plist" "$WORK/app/Contents/Info.plist"
plutil -replace CFBundleIconFile -string Abrams.icns "$WORK/app/Contents/Info.plist"
# An asset-catalogue icon name would win over the icon file, and the wrapper
# must not register itself as a second handler for the engine's file types.
for key in CFBundleIconName CFBundleDocumentTypes UTExportedTypeDeclarations UTImportedTypeDeclarations; do
  plutil -remove "$key" "$WORK/app/Contents/Info.plist" >/dev/null 2>&1 || true
done
# Through the checkout's own engine link, so a re-pinned engine is picked up.
ln -s ../../../Godot.app/Contents/MacOS/Godot "$WORK/app/Contents/MacOS/Godot"

if [ -d "$APP" ] && [ ! -L "$APP" ] \
  && cmp -s "$WORK/app/Contents/Info.plist" "$APP/Contents/Info.plist" \
  && cmp -s "$WORK/app/Contents/Resources/Abrams.icns" "$APP/Contents/Resources/Abrams.icns" \
  && [ "$(readlink "$APP/Contents/MacOS/Godot")" = "$(readlink "$WORK/app/Contents/MacOS/Godot")" ]; then
  echo "Up to date: $APP"
  exit 0
fi
# Swap rather than delete first, so a launch through tools/godot.sh never sees
# a half-built wrapper.
if [ -e "$APP" ] || [ -L "$APP" ]; then mv "$APP" "$WORK/previous"; fi
mv "$WORK/app" "$APP"
touch "$APP"
"$APP/Contents/MacOS/Godot" --version >/dev/null
echo "Built $APP"

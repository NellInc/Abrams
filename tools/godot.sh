#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
# The pinned checkout engine wins over whatever Godot happens to be on PATH;
# tools/validate.sh also refuses an untested version.
if [ -n "${GODOT_BIN:-}" ]; then
  BIN=$GODOT_BIN
# Same engine binary in a bundle that carries the Abrams icon (tools/dev_app_icon.sh).
elif [ -x "$ROOT/.runtime/Godot-Abrams.app/Contents/MacOS/Godot" ]; then
  BIN="$ROOT/.runtime/Godot-Abrams.app/Contents/MacOS/Godot"
elif [ -x "$ROOT/.runtime/Godot.app/Contents/MacOS/Godot" ]; then
  BIN="$ROOT/.runtime/Godot.app/Contents/MacOS/Godot"
elif command -v godot >/dev/null 2>&1; then
  BIN=$(command -v godot)
elif [ -x /Applications/Godot.app/Contents/MacOS/Godot ]; then
  BIN=/Applications/Godot.app/Contents/MacOS/Godot
else
  echo 'Godot 4 is required. Set GODOT_BIN to its executable.' >&2
  exit 127
fi
# ABRAMS_GODOT_PROJECT runs another checkout's project with this launcher
# (artifacts capture-head.sh renders the clean HEAD worktree this way).
PROJECT=${ABRAMS_GODOT_PROJECT:-$ROOT/godot}

# ABRAMS_GODOT_BACKGROUND=1 (macOS, windowed runs; tools/validate.sh sets it):
# the run never activates Godot or raises its window, so checks and captures
# leave the owner's keyboard focus alone. Godot itself activates on startup
# (GodotApplication activateApplication, display_server_macos show_window), so
# a small library injected at exec time blocks activation and makes the
# window invisible and click-through before ordering it behind other apps.
# The engine keeps drawing on the real GPU. Play and ordinary runs never set it.
if [ "${ABRAMS_GODOT_BACKGROUND:-0}" = 1 ] && [ "$(uname -s)" = Darwin ]; then
  windowed=1
  for argument do
    case "$argument" in
      --|++) break ;;
      --headless|--version|--help) windowed=0; break ;;
    esac
  done
  if [ "$windowed" = 1 ]; then
      CACHE="$ROOT/.runtime/godot-background"
      "${ABRAMS_PYTHON:-python3}" "$ROOT/tools/source_guard.py" "$CACHE"
      mkdir -p "$CACHE"
      WORK=$(mktemp -d "$CACHE/build.XXXXXX")
      trap 'rm -f "$WORK/source.m" "$WORK/library.dylib"; rmdir "$WORK"' EXIT
      SRC="$WORK/source.m"
      cat > "$SRC" <<'OBJC'
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

static IMP set_policy;
static void no_op(id self, SEL cmd) {}
static void no_op_flag(id self, SEL cmd, BOOL flag) {}
static BOOL no_activation(id self, SEL cmd, NSApplicationActivationOptions options) { return NO; }
static BOOL accessory(id self, SEL cmd, NSApplicationActivationPolicy policy) {
	return ((BOOL (*)(id, SEL, NSApplicationActivationPolicy))set_policy)(self, cmd, NSApplicationActivationPolicyAccessory);
}
static void back(NSWindow *self, SEL cmd, id sender) {
	// Ordering alone leaves a visible, clickable window anywhere the
	// desktop is exposed. Only the Mac window changes, never the viewport.
	self.ignoresMouseEvents = YES;
	self.hasShadow = NO;
	self.alphaValue = 0.0;
	[self orderBack:sender];
}
static void back_regardless(NSWindow *self, SEL cmd) { back(self, cmd, nil); }
static NSWindowOcclusionState visible(id self, SEL cmd) { return NSWindowOcclusionStateVisible; }
static IMP swap(Class cls, SEL sel, IMP imp) {
	Method m = class_getInstanceMethod(cls, sel);
	return m ? class_replaceMethod(cls, sel, imp, method_getTypeEncoding(m)) : NULL;
}

__attribute__((constructor)) static void abrams_background(void) {
	unsetenv("DYLD_INSERT_LIBRARIES"); // the bridge host and other children start clean
	Class godot = objc_getClass("GodotApplication");
	if (godot) {
		swap(godot, @selector(activateApplication), (IMP)no_op); // includes the unbundled-launch focus hack
	}
	Class app = [NSApplication class];
	swap(app, @selector(activateIgnoringOtherApps:), (IMP)no_op_flag);
	swap(app, @selector(activate), (IMP)no_op);
	set_policy = method_getImplementation(class_getInstanceMethod(app, @selector(setActivationPolicy:)));
	swap(app, @selector(setActivationPolicy:), (IMP)accessory); // no Dock icon or menu bar
	swap([NSRunningApplication class], @selector(activateWithOptions:), (IMP)no_activation);
	Class window = [NSWindow class];
	swap(window, @selector(makeKeyAndOrderFront:), (IMP)back);
	swap(window, @selector(orderFront:), (IMP)back);
	swap(window, @selector(orderFrontRegardless), (IMP)back_regardless);
	// Godot stops drawing a fully covered window; a window at the back must still render.
	swap(window, @selector(occlusionState), (IMP)visible);
	fprintf(stderr, "ABRAMS_GODOT_BACKGROUND: activation disabled (GodotApplication %s)\n", godot ? "found" : "missing");
}
OBJC
      # A single atomic rename publishes a cache entry for this exact recipe.
      digest=$(shasum -a 256 < "$SRC")
      LIB="$CACHE/no-activate-${digest%% *}.dylib"
      if [ -L "$LIB" ] || [ -d "$LIB" ]; then
        echo "Unsafe activation library path: $LIB" >&2
        exit 1
      fi
      if [ ! -s "$LIB" ]; then
        if ! clang -dynamiclib -arch arm64 -arch x86_64 -fobjc-arc -Wno-deprecated-declarations -framework AppKit -O2 \
            -o "$WORK/library.dylib" "$SRC" >&2; then
          echo 'ABRAMS_GODOT_BACKGROUND=1 needs clang (Xcode command line tools) to build its activation blocker; unset it to run in the foreground.' >&2
          exit 1
        fi
        mv -f "$WORK/library.dylib" "$LIB"
      fi
      rm -f "$SRC"
      rmdir "$WORK"
      trap - EXIT
      # Set here, at the final exec: macOS strips DYLD_* from the environment of
      # every system binary (sh, env, perl) between the caller and this line.
      export DYLD_INSERT_LIBRARIES="$LIB"
  fi
fi
exec "$BIN" --path "$PROJECT" "$@"

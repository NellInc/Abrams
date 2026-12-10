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
# a small library injected at exec time turns those calls into no-ops, orders
# the window to the back and keeps reporting it visible, which keeps the
# engine drawing on the real GPU. Play and ordinary runs never set it.
if [ "${ABRAMS_GODOT_BACKGROUND:-0}" = 1 ] && [ "$(uname -s)" = Darwin ]; then
  case " $* " in
    *" --headless "*|*" --version "*|*" --help "*) ;;
    *)
      CACHE="$ROOT/.runtime/godot-background"
      mkdir -p "$CACHE"
      SRC="$CACHE/source.$$.m"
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
static void back(NSWindow *self, SEL cmd, id sender) { [self orderBack:sender]; }
static void back_regardless(NSWindow *self, SEL cmd) { [self orderBack:nil]; }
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
      LIB="$CACHE/no-activate.dylib"
      if ! cmp -s "$SRC" "$CACHE/source.m" || [ ! -f "$LIB" ]; then
        if ! clang -dynamiclib -arch arm64 -arch x86_64 -fobjc-arc -Wno-deprecated-declarations -framework AppKit -O2 \
            -o "$LIB.$$" "$SRC" >&2; then
          rm -f "$SRC" "$LIB.$$"
          echo 'ABRAMS_GODOT_BACKGROUND=1 needs clang (Xcode command line tools) to build its activation blocker; unset it to run in the foreground.' >&2
          exit 1
        fi
        # Library first, then source: a matching source.m always has its library in place.
        mv -f "$LIB.$$" "$LIB"
        mv -f "$SRC" "$CACHE/source.m"
      fi
      rm -f "$SRC"
      # Set here, at the final exec: macOS strips DYLD_* from the environment of
      # every system binary (sh, env, perl) between the caller and this line.
      export DYLD_INSERT_LIBRARIES="$LIB"
      ;;
  esac
fi
exec "$BIN" --path "$PROJECT" "$@"

"""Frozen runtime entry. Gameplay modules remain in the verified versioned kit."""
# These runtime libraries are intentionally collected; no globally installed
# Python or Pillow is consulted by the frozen executable.
import argparse, ast, base64, collections, contextlib, ctypes, dataclasses
import datetime, functools, hashlib, importlib, io, itertools, json
import math, os, pathlib, platform, re, runpy, select, shutil, stat, struct
import subprocess, sys, tempfile, time, traceback, typing, wave, zipfile, zlib
from PIL import Image, PngImagePlugin
if os.name == "nt":
    import msvcrt
else:
    import fcntl


def bundle_path():
    # Nearest first. macOS keeps its manifest in X.app/Contents/Resources, below
    # the app root, so that manifest names the app. A portable folder's own
    # manifest wins over any unrelated *.app folder further up the path.
    for parent in pathlib.Path(sys.executable).resolve().parents:
        if parent.suffix=='.app' and (parent/'Contents/Resources').is_dir():return parent
        if (parent/'RUNTIME.json').is_file():
            if parent.name=='Resources' and parent.parent.name=='Contents' and parent.parent.parent.suffix=='.app':
                return parent.parent.parent
            return parent
    raise RuntimeError('Run this helper from its Abrams application bundle')


def main():
    bundle=bundle_path()
    is_app=bundle.suffix == '.app' and (bundle/'Contents/Resources').is_dir()
    resources=bundle/'Contents/Resources' if is_app else bundle
    args=sys.argv[1:]
    if args and args[0]=='-u':args=args[1:]
    if args and args[0] == '--launcher':
        script=resources/'kit/tools/standalone/portable_launcher.py'
        sys.path.insert(0,str(resources/'kit'))
        sys.argv=[str(script),'--bundle',str(bundle),*args[1:]]
    elif args and args[0].endswith('pc_bridge_host.py'):
        sys.path.insert(0,str(resources/'kit'))
        from tools.standalone.runtime import app_resources, is_link, managed, profile_home
        raw_script=pathlib.Path(args[0])
        if is_link(raw_script):
            raise RuntimeError('Unexpected bridge entry point')
        script=raw_script.resolve()
        expected=(resources/'kit/tools/pc_bridge_host.py').resolve()
        _, manifest=app_resources(bundle)
        home=profile_home(bundle, os.environ.get('ABRAMS_DATA_HOME'))
        installed_raw=home/'versions'/manifest['build_id']/'tools/pc_bridge_host.py'
        allowed={expected}
        try:
            managed(home, installed_raw)
            if installed_raw.is_file():
                allowed.add(installed_raw.resolve())
        except ValueError:
            pass
        # Only the bundled host or its exact versioned installation copy runs,
        # and only the bundled kit joins sys.path.
        if script not in allowed or not script.is_file() or script.read_bytes()!=expected.read_bytes():
            raise RuntimeError('Unexpected bridge entry point')
        sys.argv=[str(script),*args[1:]]
    else:
        script=resources/'kit/tools/standalone/runtime.py'
        sys.path.insert(0,str(resources/'kit'))
        sys.argv=[str(script),'--bundle',str(bundle),*args]
    runpy.run_path(str(script),run_name='__main__')

if __name__=='__main__':main()

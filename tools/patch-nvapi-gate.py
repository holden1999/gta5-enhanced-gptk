#!/usr/bin/env python3
"""Allow BridgePlay's NVAPI shim on a DXVK backend for this app only.

BridgePlay enables Apple's nvapi64/nvngx, the DLSS-on-MetalFX pair, only when its graphics
backend is d3dmetal:

    if [ "$gamefix_nvapi" = 1 ] && [ "$backend" = d3dmetal ]; then

GTA V Enhanced needs BACKEND=dxvk for the Rockstar launcher's D3D11, so the shim is staged
and then never enabled. This tool widens that one condition to accept app 3240220 as well.
Every other title and the else branch stay untouched.

A BridgePlay update replaces the script; run ./install.sh again to re-apply.

  patch-nvapi-gate.py --check
  patch-nvapi-gate.py --apply
  patch-nvapi-gate.py --revert
"""
import argparse
import glob
import os
import shutil
import sys

OLD = '    if [ "$gamefix_nvapi" = 1 ] && [ "$backend" = d3dmetal ]; then'
NEW = ('    if [ "$gamefix_nvapi" = 1 ] && { [ "$backend" = d3dmetal ] || '
       '[ "${STEAM_COMPAT_APP_ID:-}" = 3240220 ]; }; then')


def find_script():
    base = os.path.expanduser("~/Library/Application Support/Steam/compatibilitytools.d")
    for path in sorted(glob.glob(os.path.join(base, "bridgeplay-proton*", "run"))):
        if os.path.isfile(path):
            return path
    return None


def main():
    ap = argparse.ArgumentParser()
    group = ap.add_mutually_exclusive_group(required=True)
    group.add_argument("--check", action="store_true")
    group.add_argument("--apply", action="store_true")
    group.add_argument("--revert", action="store_true")
    args = ap.parse_args()

    path = find_script()
    if not path:
        print("BridgePlay compatibility tool not found", file=sys.stderr)
        return 1

    text = open(path, encoding="utf-8", errors="surrogateescape").read()
    patched = NEW in text
    original = OLD in text

    if args.check:
        print(path)
        print("  gate: %s" % ("patched for app 3240220" if patched else "unpatched"))
        return 0 if (patched or original) else 2

    if args.apply:
        if patched:
            print("gate already patched")
            return 0
        if not original:
            print("expected condition not found; BridgePlay changed its script", file=sys.stderr)
            return 2
        backup = path + ".gptk-bak"
        if not os.path.exists(backup):
            shutil.copy2(path, backup)
        open(path, "w", encoding="utf-8", errors="surrogateescape").write(text.replace(OLD, NEW, 1))
        print("patched %s" % path)
        return 0

    if not patched:
        print("gate is not patched")
        return 0
    backup = path + ".gptk-bak"
    if os.path.exists(backup):
        shutil.copy2(backup, path)
        print("restored %s from backup" % path)
    else:
        open(path, "w", encoding="utf-8", errors="surrogateescape").write(text.replace(NEW, OLD, 1))
        print("reverted the condition in %s" % path)
    return 0


if __name__ == "__main__":
    sys.exit(main())

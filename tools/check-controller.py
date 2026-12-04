#!/usr/bin/env python3
"""Report whether a PlayStation controller reaches the game through Wine.

Three layers have to agree:

  1. macOS sees the pad (USB or Bluetooth HID).
  2. Wine enumerates it into the prefix (a HID node under BTHENUM or USB).
  3. DirectInput lists it for a Windows program. The probe needs mingw-w64; without it the
     first two layers are still checked.

  ./tools/check-controller.py
  ./tools/check-controller.py --verbose

Exit 0 when a controller is listed by DirectInput, 1 when it is only seen by Wine, 2 when
nothing is found.
"""
import argparse
import glob
import os
import re
import subprocess
import sys
import tempfile

APPID = "3240220"
SONY = ("054c",)  # Sony vendor id; DualShock 4 09cc, DualSense 0ce6


def find_prefix():
    steam = os.environ.get("STEAM_SUPPORT", os.path.expanduser("~/Library/Application Support/Steam"))
    roots = [steam]
    vdf = os.path.join(steam, "steamapps", "libraryfolders.vdf")
    if os.path.isfile(vdf):
        for line in open(vdf, encoding="utf-8", errors="replace"):
            m = re.search(r'"path"\s*"([^"]+)"', line)
            if m:
                roots.append(m.group(1))
    for root in roots:
        pfx = os.path.join(root, "steamapps", "compatdata", APPID, "pfx")
        if os.path.isdir(pfx):
            return pfx
    return None


def macos_hid():
    out = subprocess.run(["ioreg", "-r", "-c", "IOHIDDevice", "-l"],
                         capture_output=True, text=True).stdout
    names = set()
    for m in re.finditer(r'"Product"\s*=\s*"([^"]+)"', out):
        name = m.group(1)
        if re.search(r"dualshock|dualsense|wireless controller|playstation", name, re.I):
            names.add(name)
    return sorted(names)


def wine_enumeration(pfx):
    reg = os.path.join(pfx, "system.reg")
    if not os.path.isfile(reg):
        return []
    text = open(reg, encoding="utf-8", errors="replace").read()
    found = []
    for m in re.finditer(r"HID\\\\VID_([0-9A-Fa-f]{4})&PID_([0-9A-Fa-f]{4})", text):
        vid, pid = m.group(1).lower(), m.group(2).lower()
        if vid in SONY:
            found.append("VID_%s&PID_%s" % (vid.upper(), pid.upper()))
    return sorted(set(found))


def wine_loader():
    base = os.path.expanduser("~/Library/Application Support/bridgeplay/runners")
    for path in sorted(glob.glob(os.path.join(base, "*", "CrossOver", "lib", "wine",
                                               "x86_64-unix", "wine"))):
        if os.path.isfile(path):
            return path
    return None


def directinput(pfx):
    src = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                       "probes", "dinput_enum.c")
    cc = None
    for cand in ("x86_64-w64-mingw32-gcc", "/opt/homebrew/bin/x86_64-w64-mingw32-gcc"):
        if subprocess.run(["which", cand], capture_output=True).returncode == 0:
            cc = cand
            break
    loader = wine_loader()
    if not (os.path.isfile(src) and cc and loader):
        return None
    with tempfile.TemporaryDirectory(prefix="gta5-pad-") as td:
        out = os.path.join(td, "dinput_enum.exe")
        build = subprocess.run([cc, "-O2", src, "-o", out, "-ldinput8", "-ldxguid"],
                               capture_output=True, text=True)
        if build.returncode != 0:
            return None
        env = dict(os.environ, WINEPREFIX=pfx, WINEMSYNC="1")
        run = subprocess.run([loader, out], capture_output=True, text=True, env=env, timeout=60)
        lines = [l for l in run.stdout.splitlines() if l.strip()]
        return lines or []


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args()

    pfx = find_prefix()
    if not pfx:
        print("no prefix; start the game once through BridgePlay", file=sys.stderr)
        return 2

    mac = macos_hid()
    print("macOS HID         %s" % (", ".join(mac) if mac else "nothing"))
    wine = wine_enumeration(pfx)
    print("Wine enumeration  %s" % (", ".join(wine) if wine else "nothing"))

    if args.verbose and wine:
        for line in open(os.path.join(pfx, "system.reg"), encoding="utf-8", errors="replace"):
            if "VID_054C" in line and line.startswith("["):
                print("  %s" % line.strip("[]\n"))

    pads = directinput(pfx)
    if pads is None:
        print("DirectInput       skipped (needs mingw-w64 and a BridgePlay runner)")
        return 1 if wine else 2
    print("DirectInput       %s" % (", ".join(pads) if pads else "nothing"))

    if pads:
        print("\nPASS: a Windows program in this prefix sees a game controller.")
        print("If the game still ignores it, connect by USB and check Settings > Controls.")
        return 0
    print("\nThe pad reaches Wine but not DirectInput. Connect by USB, then try again.")
    return 1


if __name__ == "__main__":
    sys.exit(main())

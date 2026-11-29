#!/usr/bin/env python3
"""Set GTA V Enhanced's video mode and focus handling in settings.xml.

Alt-tab freezes the picture when the game owns a fullscreen display mode: it asks the
WIN32 display for 2560x1440@60, Wine answers -2, and the swapchain does not resume on
return. Windowed Borderless never changes the mode, and PauseOnFocusLoss=0 keeps the
simulation running while another app is in front.

  set-video-settings.py --check
  set-video-settings.py --mode windowed-borderless --pause-on-focus-loss off

Modes: fullscreen (0), windowed (1), windowed-borderless (2), borderless (3).
The game rewrites settings.xml when it exits, so this refuses while it runs.
"""
import argparse
import glob
import os
import re
import shutil
import subprocess
import sys

MODES = {"fullscreen": 0, "windowed": 1, "windowed-borderless": 2, "borderless": 3}
NAMES = {v: k for k, v in MODES.items()}

GAME = "Grand Theft Auto V Enhanced"
APPID = "3240220"


def default_path():
    steam = os.environ.get("STEAM_SUPPORT", os.path.expanduser("~/Library/Application Support/Steam"))
    roots = [steam]
    vdf = os.path.join(steam, "steamapps", "libraryfolders.vdf")
    if os.path.isfile(vdf):
        for line in open(vdf, encoding="utf-8", errors="replace"):
            m = re.search(r'"path"\s*"([^"]+)"', line)
            if m:
                roots.append(m.group(1))
    for root in roots:
        for user in glob.glob(os.path.join(root, "steamapps", "compatdata", APPID,
                                           "pfx", "drive_c", "users", "*")):
            p = os.path.join(user, "Documents", "Rockstar Games", "GTAV Enhanced", "settings.xml")
            if os.path.isfile(p):
                return p
    return None


def game_running():
    out = subprocess.run(["ps", "-axo", "comm="], capture_output=True, text=True).stdout
    return "GTA5_Enhanced.exe" in out


def current(text, key):
    m = re.search(r"<%s value=\"([^\"]*)\" />" % key, text)
    return m.group(1) if m else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--file")
    ap.add_argument("--mode", choices=sorted(MODES))
    ap.add_argument("--pause-on-focus-loss", choices=["on", "off"])
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--force", action="store_true", help="write even while the game runs")
    args = ap.parse_args()

    path = args.file or default_path()
    if not path or not os.path.isfile(path):
        print("settings.xml not found; start the game once so it writes one", file=sys.stderr)
        return 1

    raw = open(path, "rb").read()
    text = raw.decode("utf-8", "surrogateescape")
    mode = current(text, "Windowed")
    pause = current(text, "PauseOnFocusLoss")
    print("%s" % path)
    print("  Windowed          %s (%s)" % (mode, NAMES.get(int(mode), "unknown") if mode else "unset"))
    print("  PauseOnFocusLoss  %s" % pause)

    if args.check or (args.mode is None and args.pause_on_focus_loss is None):
        return 0

    if game_running() and not args.force:
        print("the game is running; quit it first, it rewrites settings.xml on exit", file=sys.stderr)
        return 2

    new = text
    if args.mode is not None:
        new = re.sub(r'(<Windowed value=")\d+(" />)', r"\g<1>%d\g<2>" % MODES[args.mode], new, count=1)
    if args.pause_on_focus_loss is not None:
        want = "0" if args.pause_on_focus_loss == "off" else "1"
        new = re.sub(r'(<PauseOnFocusLoss value=")\d+(" />)', r"\g<1>%s\g<2>" % want, new, count=1)

    if new == text:
        print("nothing to change")
        return 0

    if not os.path.exists(path + ".gptk-bak"):
        shutil.copy2(path, path + ".gptk-bak")
    open(path, "wb").write(new.encode("utf-8", "surrogateescape"))
    print("wrote Windowed=%s PauseOnFocusLoss=%s" % (current(new, "Windowed"), current(new, "PauseOnFocusLoss")))
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Print where the last launch spent its time, from the Rockstar launcher log.

  ./tools/launch-timeline.py

The log marks: process start, "Time to start up", sign-in, the launch attempt and the
game path. Everything between sign-in and the launch attempt is RGL's own work; the game
then loads on its own.
"""
import datetime
import os
import re
import sys

STAMP = re.compile(r"^\[(\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+)\]")


def log_path():
    steam = os.environ.get("STEAM_SUPPORT", os.path.expanduser("~/Library/Application Support/Steam"))
    roots = [steam]
    vdf = os.path.join(steam, "steamapps", "libraryfolders.vdf")
    if os.path.isfile(vdf):
        for line in open(vdf, encoding="utf-8", errors="replace"):
            m = re.search(r'"path"\s*"([^"]+)"', line)
            if m:
                roots.append(m.group(1))
    for root in roots:
        base = os.path.join(root, "steamapps", "compatdata", "3240220", "pfx", "drive_c",
                            "users")
        for user in sorted(os.listdir(base)) if os.path.isdir(base) else []:
            p = os.path.join(base, user, "Documents", "Rockstar Games", "Launcher", "launcher.log")
            if os.path.isfile(p):
                return p
    return None


def main():
    path = log_path()
    if not path:
        print("launcher.log not found; start the game once", file=sys.stderr)
        return 1

    lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    starts = [i for i, l in enumerate(lines) if "startupinfo] Command line" in l]
    if not starts:
        print("no launch in the log", file=sys.stderr)
        return 1

    rows = []
    for line in lines[starts[-1]:]:
        m = STAMP.match(line)
        if not m:
            continue
        ts = datetime.datetime.strptime(m.group(1), "%Y-%m-%d %H:%M:%S.%f")
        msg = line.split("] ", 2)[-1]
        for key in ("Command line", "Time to start up", "SIGNED IN", "Attempting external title launch", "Launch Path"):
            if key in msg and key not in [r[1] for r in rows]:
                rows.append((ts, key, msg))

    if not rows:
        print("no milestones in the last launch", file=sys.stderr)
        return 1

    t0 = rows[0][0]
    print(path)
    for ts, key, msg in rows:
        note = ""
        if key == "Time to start up":
            mm = re.search(r"(\d+) ms", msg)
            note = "  (RGL measured %s ms)" % mm.group(1) if mm else ""
        print("  %6.1fs  %-32s%s" % ((ts - t0).total_seconds(), key, note))

    print("\nThe game process starts after the last line; the wrapper adds its own wine start.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

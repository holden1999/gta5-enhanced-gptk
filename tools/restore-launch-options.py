#!/usr/bin/env python3
"""Restore one app's LaunchOptions from a localconfig.vdf backup.

Only that app's key is copied. Restoring the whole file would also revert every other
title's launch options to whatever they were when the installer ran.

  restore-launch-options.py --appid 3240220 --file <localconfig.vdf> --backup <file.gptk-bak>
  ... --check     report only, write nothing
"""
import argparse
import re
import sys


def skip_string(text, i):
    """i points at an opening quote; return the index after the closing quote."""
    i += 1
    while i < len(text):
        if text[i] == "\\":
            i += 2
            continue
        if text[i] == '"':
            return i + 1
        i += 1
    return i


def find_app_block(text, appid):
    key = '"%s"' % appid
    pos = 0
    while True:
        k = text.find(key, pos)
        if k < 0:
            return None
        j = k + len(key)
        while j < len(text) and text[j] in " \t\r\n":
            j += 1
        if j < len(text) and text[j] == "{":
            depth = 0
            i = j
            while i < len(text):
                c = text[i]
                if c == '"':
                    i = skip_string(text, i)
                    continue
                if c == "{":
                    depth += 1
                elif c == "}":
                    depth -= 1
                    if depth == 0:
                        return j, i + 1
                i += 1
            return None
        pos = k + len(key)


def launch_options(block):
    m = re.search(r'"LaunchOptions"\s*"((?:[^"\\]|\\.)*)"', block)
    return m.group(1) if m else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--appid", required=True)
    ap.add_argument("--file", required=True)
    ap.add_argument("--backup", required=True)
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()

    try:
        text = open(args.file, encoding="utf-8", errors="replace").read()
        backup = open(args.backup, encoding="utf-8", errors="replace").read()
    except OSError as exc:
        print("cannot read: %s" % exc, file=sys.stderr)
        return 1

    found = find_app_block(text, args.appid)
    if not found:
        print("app %s has no block in %s" % (args.appid, args.file))
        return 0
    start, end = found
    block = text[start:end]
    have = launch_options(block)

    old = find_app_block(backup, args.appid)
    want = launch_options(backup[old[0]:old[1]]) if old else None

    if have == want:
        print("LaunchOptions for %s already %s" % (args.appid, want if want else "(unset)"))
        return 0
    if args.check:
        print("would set LaunchOptions for %s: %s -> %s" % (args.appid, have, want))
        return 0

    if want is None:
        new_block = re.sub(r'\s*"LaunchOptions"\s*"(?:[^"\\]|\\.)*"', "", block, count=1)
    elif have is None:
        new_block = block[:1] + '\n\t\t\t\t\t\t"LaunchOptions"\t\t"%s"' % want + block[1:]
    else:
        new_block = re.sub(r'("LaunchOptions"\s*")(?:[^"\\]|\\.)*(")', r"\g<1>%s\g<2>" % want, block, count=1)

    open(args.file, "w", encoding="utf-8").write(text[:start] + new_block + text[end:])
    print("LaunchOptions for %s: %s -> %s" % (args.appid, have, want))
    return 0


if __name__ == "__main__":
    sys.exit(main())

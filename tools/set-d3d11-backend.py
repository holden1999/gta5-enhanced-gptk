#!/usr/bin/env python3
"""Switch the launcher's D3D11 path between DXVK and Apple's D3DMetal.

GTA5_Enhanced.exe already renders through D3DMetal. The Rockstar launcher's CEF uses D3D11,
which currently goes D3D11 -> DXVK -> MoltenVK -> Metal. Apple's GPTK also ships a D3D11
front end (d3d11.dll, d3d10.dll, d3d11.so) that goes straight to D3DMetal, so the launcher
can take the shorter path. The game is unaffected: it loads its own dxgi.dll and d3d12.dll
from the game folder.

  set-d3d11-backend.py check
  set-d3d11-backend.py apple
  set-d3d11-backend.py dxvk
"""
import argparse
import glob
import hashlib
import os
import re
import shutil
import sys

APPID = "3240220"


def steam_support():
    base = os.environ.get("STEAM_SUPPORT", os.path.expanduser("~/Library/Application Support/Steam"))
    libs = [base]
    vdf = os.path.join(base, "steamapps", "libraryfolders.vdf")
    if os.path.isfile(vdf):
        text = open(vdf, encoding="utf-8", errors="replace").read()
        for m in re.finditer(r'"path"\s+"([^"]+)"', text):
            libs.append(m.group(1))
    for lib in libs:
        pfx = os.path.join(lib, "steamapps", "compatdata", APPID, "pfx")
        if os.path.isdir(pfx):
            return lib, pfx
    return None, None


def runner_gptk(lib):
    root = os.path.expanduser("~/Library/Application Support/bridgeplay/runners")
    build_file = os.path.join(lib, "steamapps", "compatdata", APPID, "notproton-build")
    candidates = []
    if os.path.isfile(build_file):
        build = open(build_file).read().split()[0]
        candidates.append(os.path.join(root, "crossover-%s" % build, "CrossOver", "lib64", "apple_gptk"))
    for path in glob.glob(os.path.join(root, "crossover-*", "CrossOver", "lib64", "apple_gptk")):
        if path not in candidates:
            candidates.append(path)
    for gptk in candidates:
        if os.path.isdir(gptk) and os.path.isfile(os.path.join(gptk, "external", "libd3dshared.dylib")):
            return gptk
    return None


def digest(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest() if os.path.isfile(path) else None


def set_backend(name):
    conf = os.path.expanduser("~/Library/Application Support/bridgeplay/gamefixes/3240220.conf")
    if not os.path.isfile(conf):
        return
    text = open(conf, encoding="utf-8").read()
    new = re.sub(r"^BACKEND=.*$", "BACKEND=" + name, text, count=1, flags=re.M)
    if new != text:
        open(conf, "w", encoding="utf-8").write(new)
        print("conf   BACKEND=%s" % name)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", nargs="?", default="check", choices=["check", "apple", "dxvk"])
    args = ap.parse_args()

    lib, pfx = steam_support()
    if not pfx:
        print("Wine prefix not found", file=sys.stderr)
        return 1
    gptk = runner_gptk(lib)
    if not gptk:
        print("BridgePlay runner not found", file=sys.stderr)
        return 1
    sys32 = os.path.join(pfx, "drive_c", "windows", "system32")

    apple_pairs = [
        (os.path.join(gptk, "wine", "x86_64-windows", "d3d11.dll"), "d3d11.dll"),
        (os.path.join(gptk, "wine", "x86_64-windows", "d3d10.dll"), "d3d10.dll"),
        (os.path.join(gptk, "wine", "x86_64-windows", "dxgi.dll"), "dxgi.dll"),
        (os.path.join(gptk, "wine", "x86_64-unix", "d3d11.so"), "d3d11.so"),
        (os.path.join(gptk, "wine", "x86_64-unix", "dxgi.so"), "dxgi.so"),
    ]

    if args.mode == "check":
        for src, name in apple_pairs:
            dst = os.path.join(sys32, name)
            if not os.path.exists(dst):
                state = "missing"
            elif digest(dst) == digest(src):
                state = "apple"
            elif os.path.exists(dst + ".d3d11-bak"):
                state = "dxvk"
            else:
                state = "other"
            print("%-10s %s" % (name, state))
        return 0

    if args.mode == "apple":
        for src, name in apple_pairs:
            if not os.path.isfile(src):
                print("missing in runner: %s" % src, file=sys.stderr)
                return 2
            dst = os.path.join(sys32, name)
            backup = dst + ".d3d11-bak"
            if os.path.exists(dst) and not os.path.exists(backup):
                shutil.copy2(dst, backup)
            elif not os.path.exists(dst) and not os.path.exists(backup):
                open(backup + ".absent", "w").close()
            tmp = dst + ".new"
            shutil.copy2(src, tmp)
            os.replace(tmp, dst)
            print("apple  %s" % name)
        open(os.path.join(pfx, ".d3d11-apple"), "w").close()
        set_backend("d3dmetal")
        print("launcher D3D11 now goes to D3DMetal; restart the game for it to apply")
        return 0

    for src, name in apple_pairs:
        dst = os.path.join(sys32, name)
        backup = dst + ".d3d11-bak"
        if os.path.exists(backup):
            tmp = dst + ".new"
            shutil.copy2(backup, tmp)
            os.replace(tmp, dst)
            print("dxvk   %s (restored)" % name)
        elif os.path.exists(backup + ".absent"):
            if os.path.exists(dst):
                os.remove(dst)
            print("dxvk   %s (removed)" % name)
        else:
            print("skip   %s (no backup)" % name)
    marker = os.path.join(pfx, ".d3d11-apple")
    if os.path.exists(marker):
        os.remove(marker)
    set_backend("dxvk")
    print("launcher D3D11 is back on the staged backend; restart the game")
    return 0


if __name__ == "__main__":
    sys.exit(main())

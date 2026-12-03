#!/usr/bin/env python3
"""Write a memory-sane graphics profile for GTA V Enhanced.

The game asks D3DMetal for 12 GB of video memory and then fills it: Very High textures,
every ray-tracing feature at quality 3, and full-resolution RT reflections. On a 16 GB
Apple Silicon Mac the unified memory is the video memory, so the Wine app reaches 10 GB+
and the machine swaps.

  set-graphics-profile.py --check
  set-graphics-profile.py --profile memory

The profile turns ray tracing off and takes the texture and effect sliders down one step.
Nothing else is touched. The game rewrites settings.xml on exit, so quit it first.
"""
import argparse
import glob
import os
import re
import shutil
import subprocess
import sys

APPID = "3240220"

MEMORY = {
    "TextureQuality": "1",
    "ShaderQuality": "1",
    "ShadowQuality": "2",
    "ReflectionQuality": "2",
    "WaterQuality": "2",
    "GrassQuality": "2",
    "ParticleQuality": "2",
    "Tessellation": "2",
    "AnisotropicFiltering": "4",
    "HDTextureSwapsPerFrame": "50",
    "Raytracing_Enabled": "false",
    "Raytracing_StaticBvhEnabled": "false",
    "Raytracing_DynamicBvhEnabled": "false",
    "Raytracing_TreeBvhEnabled": "false",
    "Raytracing_GrassBvhEnabled": "false",
    "RTShadows_Enabled": "false",
    "RTAmbientOcclusion_Enabled": "false",
    "RTReflection_Enabled": "false",
    "RTIndirectDiffuse_Enabled": "false",
    "RTCharacterShadow_Enabled": "false",
    "RTReflection_FullRes_Enabled": "false",
    "RTApplyAOToFillLights": "false",
}

PROFILES = {"memory": MEMORY}

# For a 16 GB Mac that still swaps with the memory profile: Normal textures, every effect at
# its lowest useful step, shorter LOD distance, fewer streamed peds and vehicles.
LOW = dict(MEMORY)
LOW.update({
    "TextureQuality": "0",
    "ShadowQuality": "1",
    "ReflectionQuality": "1",
    "WaterQuality": "1",
    "GrassQuality": "1",
    "ParticleQuality": "1",
    "Tessellation": "1",
    "AnisotropicFiltering": "2",
    "HDTextureSwapsPerFrame": "25",
    "LodScale": "0.800000",
    "MaxLodScale": "0.800000",
    "CityDensity": "0.800000",
    "PedVarietyMultiplier": "0.800000",
    "VehicleVarietyMultiplier": "0.800000",
})
PROFILES["low"] = LOW

# Every ray-tracing feature at its highest quality, full-resolution RT reflections, all BVH
# types. Composes with whatever base the other profiles set: only RT keys are touched.
MAX_RT = {
    "Raytracing_Enabled": "true",
    "Raytracing_StaticBvhEnabled": "true",
    "Raytracing_DynamicBvhEnabled": "true",
    "Raytracing_TreeBvhEnabled": "true",
    "Raytracing_GrassBvhEnabled": "true",
    "RTShadows_Enabled": "true",
    "RTShadows_Quality": "3",
    "RTAmbientOcclusion_Enabled": "true",
    "RTAmbientOcclusion_Quality": "3",
    "RTReflection_Enabled": "true",
    "RTReflection_Quality": "3",
    "RTIndirectDiffuse_Enabled": "true",
    "RTIndirectDiffuse_Quality": "3",
    "RTCharacterShadow_Enabled": "true",
    "RTApplyAOToFillLights": "true",
    "RTIndirectDiffuse_SecondBounce_Enabled": "true",
    "RTReflection_FullRes_Enabled": "true",
}
PROFILES["max-rt"] = MAX_RT

# Cuts the memory that textures and effects cost, and leaves ray tracing exactly as the game
# has it. Use when RT stays on but Very High textures push the Wine app past 10 GB.
SMALL = {key: value for key, value in LOW.items()
         if not key.startswith("Raytracing_") and not key.startswith("RT")}
PROFILES["small"] = SMALL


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


def value(text, key):
    m = re.search(r'<%s value="([^"]*)" />' % key, text)
    return m.group(1) if m else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--file")
    ap.add_argument("--profile", choices=sorted(PROFILES))
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--force", action="store_true")
    args = ap.parse_args()

    path = args.file or default_path()
    if not path or not os.path.isfile(path):
        print("settings.xml not found; start the game once so it writes one", file=sys.stderr)
        return 1

    text = open(path, "rb").read().decode("utf-8", "surrogateescape")
    print(path)
    for key in MEMORY:
        print("  %-32s %s" % (key, value(text, key)))

    if args.check or args.profile is None:
        return 0

    if game_running() and not args.force:
        print("the game is running; quit it first, it rewrites settings.xml on exit", file=sys.stderr)
        return 2

    new = text
    missing = []
    for key, want in PROFILES[args.profile].items():
        pattern = r'(<%s value=")[^"]*(" />)' % key
        if not re.search(pattern, new):
            missing.append(key)
            continue
        new = re.sub(pattern, r"\g<1>%s\g<2>" % want, new, count=1)

    if new == text:
        print("nothing to change")
        return 0

    if not os.path.exists(path + ".gptk-bak"):
        shutil.copy2(path, path + ".gptk-bak")
    open(path, "wb").write(new.encode("utf-8", "surrogateescape"))
    print("wrote profile %s" % args.profile)
    if missing:
        print("keys not present in this build: %s" % ", ".join(missing))
    return 0


if __name__ == "__main__":
    sys.exit(main())

# gta5-enhanced-gptk

Run **Grand Theft Auto V Enhanced** (Steam app 3240220, Windows build) on an Apple
Silicon Mac through **BridgePlay** and **Apple's Game Porting Toolkit (D3DMetal)**.

One command applies every patch this setup needs:

```sh
./install.sh
```

Then press Play in Steam. The Rockstar launcher updates itself on the first run that
starts, closes, and asks for a restart; press Play once more and the game opens. Story
mode only: BattlEye stays disabled, GTA Online does not work.

Nothing here is a crack. The game is bought on Steam, the launcher (Rockstar Games
Launcher) is the shipped one, and no DRM is touched. The repository ships no Apple
binaries and no game files: the installer copies D3DMetal and DXVK out of **your own**
BridgePlay engines, and copies the patch DLLs built from `src/`.

## Requirements

| Item | Why |
|---|---|
| Apple Silicon Mac, macOS 15+ | D3DMetal needs Metal 3/4; tested on M4 with macOS 27.2 |
| Steam + **GTA V Enhanced** (3240220) installed | the game itself |
| [BridgePlay](https://bridgeplay.app) with the CrossOver **26.3**-style runner (`runners/*/CrossOver/lib64/apple_gptk`) | provides WineCX + Apple GPTK 4.0b3 |
| A BridgePlay engine that ships **DXVK** (`engines/*.app/.../notproton-backends/dxvk`, WineCX 11.x) | gives the Rockstar launcher a D3D11-capable `dxgi`, which Apple's D3DMetal does not have |
| The game started **once** through BridgePlay | creates the prefix `compatdata/3240220/pfx` and the gamefix folder |
| `mingw-w64` (`brew install mingw-w64`) | only to rebuild `dist/`; not needed to install |

The prefix must already exist. If `install.sh` says `no Wine prefix`, launch the game
once (it will fail with a DirectX dialog), close it, and run the installer again.

## Install

```sh
git clone https://github.com/holden1999/gta5-enhanced-gptk.git
cd gta5-enhanced-gptk
./install.sh            # or: ./install.sh --check   (report only)
./verify.sh             # optional: proves the D3D12 chain without launching the game
```

`--dry-run` prints every write and changes nothing. `--check` reports what is already
in place. Every replaced file is copied once to `<file>.gptk-bak`; `./uninstall.sh`
restores them.

Close Steam before the install if you want the launch options written for you. The
installer refuses to edit `localconfig.vdf` while Steam runs, because Steam would
overwrite the file on quit. The gamefix alone is enough to start the title.

## What the installer changes

**BridgePlay runner** (`~/Library/Application Support/bridgeplay/runners/<runner>/CrossOver`)

| File | Change |
|---|---|
| `lib/wine/x86_64-windows/dxgi.dll` | replaced with Apple's D3DMetal `dxgi` |
| `lib/wine/x86_64-unix/dxgi.so` | symlink to `lib64/apple_gptk/.../dxgi.so` → `libd3dshared.dylib` |
| `lib/wine/x86_64-windows/d3d12.dll` | symlink to the Apple D3DMetal PE (already so on 26.3) |
| `lib/notproton-backends/dxvk/x86_64-windows/` | `dxgi.dll`, `d3d10core.dll`, `d3d11.dll` copied from a DXVK-carrying engine. `rockstar-shim/.../dxgx.dll` IS DXVK's `dxgi` |

**Prefix** (`compatdata/3240220/pfx/drive_c/windows/system32`)

| File | Change |
|---|---|
| `d3d12_gptk.dll`, `d3d12_gptk.so` | Apple D3DMetal pair + unix half |
| `D3DMetal.framework` | copied next to the unix half so `@loader_path` resolves it |
| `d3d12_wine.dll` | stock Wine D3D12 kept as the fallback for a game host whose Apple PE is missing |
| `d3d12.dll` | agility proxy (see below) |

The installer leaves `system32\dxgi.dll` alone: the wrapper stages DXVK's copy there on
every launch, and that is the launcher's DXGI.

**Game folder** (`steamapps/common/Grand Theft Auto V Enhanced`)

| File | Change |
|---|---|
| `d3d12.dll` | agility proxy built from `src/d3d12_agility_proxy.c` |
| `d3d12core.dll` | the same proxy exporting `D3D12SDKVersion` = 619 and the core exports |
| `dxgi.dll`, `dxgi.so` | Apple D3DMetal DXGI pair. The game loads these from its own folder because of `dxgi=n,b` |

**BridgePlay gamefix** (`~/Library/Application Support/bridgeplay/gamefixes/3240220.conf`)

```ini
NVAPI=0
BACKEND=dxvk
ROCKSTAR_SHIM=1
ARGS=-nobattleye
DLLOVERRIDES=dxgi=n,b;d3d12=n,b;d3d12core=n,b;d3d11=n,b;d3d10core=n,b
```

**Game video settings** (`Documents/Rockstar Games/GTAV Enhanced/settings.xml`, only when the
game is closed)

| Key | Value | Why |
|---|---|---|
| `Windowed` | `1` (Windowed) | a fullscreen swapchain does not resume after alt-tab; the Enhanced build normalizes `2` back to `1` |
| `PauseOnFocusLoss` | `0` | the title keeps running while another app is in front |

Set `GTA5_KEEP_VIDEO=1` to leave both alone.

**Steam launch options** (`localconfig.vdf`, only when Steam is closed)

```
WINEMSYNC=1 CX_GRAPHICS_BACKEND=dxvk %command%
```

## Why this is needed

GTA V Enhanced is Direct3D 12 only and activates the **D3D12 Agility SDK** at startup.
Four things break on a stock BridgePlay bottle:

1. **Wine's `dxgi` crashes Apple's D3D12.** D3DMetal's `D3D12CreateDevice` calls
   `CreateDXGIFactory2(0, &iid, NULL)`; Wine's DXGI writes through that null. Apple's
   DXGI treats it as a warm-up. The game must use Apple's `dxgi`.
2. **Wine cannot resolve a PE forwarder from a native DLL.** The shipped
   `d3d12core.dll` only forwards `D3D12GetInterface` to `d3d12.dll`. Wine aborts with
   `unimplemented function d3d12core.dll.D3D12GetInterface`, and the game shows
   `ERR_GFX_INIT — reinstall latest DirectX runtime`. The proxy implements the export.
3. **The Agility stub must answer.** `ID3D12SDKConfiguration`, `ID3D12SDKConfiguration1`
   and `ID3D12DeviceFactory` do not exist in D3DMetal 4.0b3. The proxy supplies them
   and forwards device creation to the real D3DMetal PE. `D3D12SDKVersion` = 619 is
   the value the shipped core reported.
4. **The launcher needs D3D11, the game needs D3D12.** Rockstar's launcher draws its
   Chromium window through D3D11 and asks DXGI for `DXGID3D10CreateDevice`. Apple's
   DXGI and DXMT answer neither, so the launcher stops at
   `[subsystem] Initializing group 1...` and never starts the game. DXVK answers both.
   The two DXGI pairs therefore live in different places: DXVK's in `system32` for the
   launcher, Apple's beside `GTA5_Enhanced.exe` for the game.

```
Game -> d3d12core.dll (proxy, SDK 619)
      -> D3D12GetInterface / SetSDKVersion / CreateDeviceFactory
      -> system32\d3d12_gptk.dll (Apple D3DMetal 4.0b3)
      -> Metal
Game -> game folder dxgi.dll (Apple, dxgi=n,b) -> swapchain -> Metal
Launcher -> system32 dxgi/d3d11/d3d10core (DXVK) -> D3D11 -> Metal
Launcher -> d3d12.dll (proxy) -> "D3D12 not offered to this host"
```

The proxy selects by host executable. A name containing `gta5` or `playgtav` gets
Apple's `d3d12_gptk.dll`. Every other host is answered `E_NOINTERFACE`, so the launcher
keeps its D3D11 path instead of loading Wine's vkd3d on top of DXVK.

Full detail: [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md). Feature map, request to Metal
answer: [docs/FEATURE-MAP.md](docs/FEATURE-MAP.md). Component map, module to Metal decision:
[docs/COMPONENT-MAP.md](docs/COMPONENT-MAP.md).
Symptom to fix: [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md).

## Verify

`./verify.sh` runs a probe that walks the same path the game walks: core export,
`D3D12GetInterface`, `SetSDKVersion`, device factory, device, queue, Apple DXGI factory,
flip-discard swapchain, present, device-removed reason. It stages the game-folder
`dxgi` pair too, so it measures the same DLL selection the game gets. It prints `PASS`
or the first failing step, and does not launch the game.

If the launcher pauses about 20 s before sign-in, check the host name. Wine resolves the Mac's
name to every address on the machine, including a virtual bridge with no route, and CEF waits
for the lookup to time out. `./tools/launch-timeline.py` shows where a launch spent its time,
and `./tools/pin-hostname.sh --check` shows the addresses.

Expected on a working install:

```
d3d12core!D3D12SDKVersion                  ok
  SDK version = 619
D3D12GetInterface(SDKConfiguration)        ok   0x00000000
SetSDKVersion(619)                         ok   0x00000000
CreateDeviceFactory(619)                   ok   0x00000000
DeviceFactory::CreateDevice(12_0)          ok   0x00000000
CheckFeatureSupport(SHADER_MODEL)          ok   0x00000000
  highest shader model = 0x66
CreateCommandQueue(DIRECT)                 ok   0x00000000
CreateDXGIFactory2                         ok   0x00000000
CreateSwapChainForHwnd(flip-discard)       ok   0x00000000
Present                                    ok   0x00000000
GetDeviceRemovedReason                     ok   0x00000000
PASS
```

## Native `.app` launcher

```sh
sh app/build-app.sh        # builds ~/Applications/GTA V Enhanced.app
```

The bundle runs a preflight (proxy pair, Apple `dxgi` pair, `BACKEND=dxvk` or
`d3dmetal`, `d3d12core=n,b`, `dxgi=n,b`) and then opens `steam://rungameid/3240220`, so
Steam, BridgePlay and the gamefix start the title exactly as Play does. It is a launcher,
**not** a recompiled binary: the game still runs x86-64 under Rosetta, and the bundle
changes launch and TCC identity, not frame time.

[Grand-V](https://github.com/SebasKitten/Grand-V) is a different runtime: a WASM/WebGPU
port served by its own Rust `.app`. It does not read or convert `GTA5_Enhanced.exe`, and
its macOS gameplay validation is still pending. What a native build would take is written
down in [docs/PORTING.md](docs/PORTING.md).

## Controller

The game supports DualShock 4 and DualSense directly, and Wine passes the pad through to
DirectInput. Check the whole chain with:

```
./tools/check-controller.py
```

Example output when the pad reaches DirectInput:

```
macOS HID         DUALSHOCK 4 Wireless Controller
Wine enumeration  VID_054C&PID_09CC
DirectInput       Wireless Controller	Wireless Controller
PASS: a Windows program in this prefix sees a game controller.
```

The probe compiles `probes/dinput_enum.c` with mingw-w64 and runs it in the game's own
prefix. Without mingw it still checks the macOS HID node and the Wine enumeration.

Connect the pad before the game starts. If it shows up as an Xbox pad with Xbox glyphs,
Steam Input is translating it: turn the per-game Steam Input override off (Properties >
Controller) so the game reads the DualShock itself and keeps the touchpad and PS prompts.

## Performance

```sh
./perf.sh              # pid, CPU, RSS, thread count, HUD state
./perf.sh hud on       # MTL_HUD_ENABLED=1 for the next launch
```

Levers that matter on this stack, largest first:

1. DLSS maps to MetalFX only through a manual shim: BridgePlay's `nvapi64` shim plus
   Apple's `nvapi.dll`/`nvngx` in `system32`, with `nvapi64=n,b;nvngx=n,b` and FSR2,
   FSR3, and frame generation off. `install.sh` does not stage it, keeps `NVAPI=0`, and
   `./perf.sh nvapi on` refuses. Without that shim, FSR is the only upscaler.
2. `ResScalingType` in `settings.xml` renders below the window size and lets a scaler bring
   it back. Leave it at `0` when DLSS or FSR is on, or the two scalers stack.
3. `FrameLimit` in `settings.xml` is an FPS value. Keep it under the panel refresh; `60`
   matches the game's own `RefreshRate`.
4. `./perf.sh hud on` sets `MTL_HUD_ENABLED=1` for the next launch. Read GPU time and frame
   interval there, not by feel.

`./install.sh` writes `NVAPI=0` and keeps an existing `MTL_HUD_ENABLED=` line instead of
resetting it.

On a 16 GB Mac, apply the memory profile first: the Maximum RT preset asks for 12 GB of
video memory, and video memory is system memory. The profile costs ray tracing and one
step of texture quality, and it took the Wine app from over 10 GB to about 4 GB:

```sh
./tools/set-graphics-profile.py --profile memory   # game closed
```

## Rebuilding the patch DLLs

```sh
brew install mingw-w64
./build.sh
```

`build.sh` writes `dist/d3d12core.dll`, a copy as `dist/d3d12.dll`, and the
`dist/verify.exe` probe. The same file serves both DLL names; `d3d12core.dll` is the
one that must export `D3D12SDKVersion`, otherwise the game reads a garbage version.

## After a BridgePlay update or a Steam file check

- A **BridgePlay runner update** replaces the runner's `dxgi.dll`, `d3d12.dll` and the
  `dxvk` backend folder: run `./install.sh` again.
- **Steam → Verify integrity of game files** restores the shipped `d3d12core.dll`
  forwarder and removes the game-folder `dxgi` pair: run `./install.sh` again.
- A **BridgePlay prefix rebuild** wipes the prefix staging (`d3d12_gptk.dll`,
  `D3DMetal.framework`, `d3d12_wine.dll`, the system32 proxy): run `./install.sh`
  again, then `./verify.sh`.
- `./install.sh` is safe to run at any time; it skips files whose content already matches.

## Uninstall

```sh
./uninstall.sh          # --check to preview
```

Restores the `.gptk-bak` files, including `settings.xml`, removes the staged DLLs, the
winebus `DisableHidraw` value, the DXVK backend folder and the gamefix, and puts the
Steam launch options back.

## Notes and limits

- **Story mode only.** `-nobattleye` is required; BattlEye needs a Windows kernel driver.
- **Alt-tab needs a windowed mode.** The game asks Wine for a display mode, Wine answers
  `-2`, and a fullscreen swapchain does not resume on return. The `.app` launcher sets
  Windowed Borderless plus `PauseOnFocusLoss=0` before it starts Steam; for a plain Steam
  launch, run `./tools/set-video-settings.py --mode windowed-borderless
  --pause-on-focus-loss off` while the game is closed.
- **Not a native port.** D3D12 is translated by D3DMetal; shader translation warnings
  and pipeline-compile hitches are normal for this path.
- **DXVK serves the launcher only.** The game must keep Apple's `d3d12` and `dxgi`;
  `dxgi=n,b` plus the game-folder pair is what enforces that split. Do not stage DXVK
  over the game's `dxgi`.
- **D3DMetal version matters.** The installer reads the version from the runner and
  copies that same framework into the prefix; a mixed 3.0/4.0 pair fails with
  `Assertion failed: (GFXTHandle && \"Failed to dlopen D3DMetal\")`.
- **The launcher self-updates once.** Its first start that reaches the title list ends
  with `Launcher needs to restart to be made up-to-date` and exit code 0. That is not a
  failure; press Play again.

## License

MIT — see [LICENSE](LICENSE). D3DMetal, GPTK and BridgePlay belong to their owners and
are not distributed here.

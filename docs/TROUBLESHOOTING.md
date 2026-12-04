# Troubleshooting

Run `./install.sh --check` first: it names the missing piece. Then `./verify.sh` to see
which D3D12 step fails, before touching anything.

## Where the logs are

| File | What it answers |
|---|---|
| `steamapps/compatdata/3240220/bridgeplay-run.log` | launch arguments, environment, applied gamefix keys, runner build, staged DLLs |
| `~/Library/Application Support/bridgeplay/launchers/3240220/bridgeplay-wine.log` | Wine stderr, Metal/overlay messages |
| `pfx/drive_c/users/steamuser/Documents/Rockstar Games/Launcher/launcher.log` | `[titlestorage]`, `[gamelaunch] Found game window:`, the exit code |
| `pfx/.../AppData/Local/Rockstar Games/Social Club/Launcher/Renderer/socialclub_helper.log` | the launcher's Chromium host. A new line proves the window subsystem started |
| `pfx/.../AppData/Local/Rockstar Games/Launcher/stub.log` | `PlayGTAV.exe`'s view: the RGL exit code |
| `pfx/drive_c/agility-proxy.log` | every proxy export call, the host it routed, the adapter pointer and the `HRESULT` |
| `pfx/.../AppData/Local/Rockstar Games/GTAV Enhanced/CrashLogs/` | minidump and `crashcontext.log` (adapter, factory state) |

## Symptoms

### The launcher exits 2-3 s after Play, no window

Read `launcher.log`. If it ends at `[subsystem] Initializing group 1...` and
`socialclub_helper.log` has no new entry, the launcher never created its window. Check
the DXVK trio and the backend:

```sh
grep -E 'BACKEND|dxgi=n,b' "$HOME/Library/Application Support/bridgeplay/gamefixes/3240220.conf"
grep -E 'backend=|staged lib/notproton-backends/dxvk' \
  "/path/to/SteamLibrary/steamapps/compatdata/3240220/bridgeplay-run.log" | tail -6
```

A run that logs `backend=wined3d` or `dxgi=b` is not on the working path. Run
`./install.sh`, then check that
`runners/<runner>/CrossOver/lib/notproton-backends/dxvk/x86_64-windows/` holds `dxgi.dll`,
`d3d10core.dll` and `d3d11.dll`. Without a DXVK-carrying engine the installer cannot
build it; install the WineCX 11.x engine in BridgePlay first.

### `Application exited with code 3221225477` in `stub.log`

`0xC0000005` from `Launcher.exe` right after the launcher's auto-update. Confirm in
`agility-proxy.log` that every `launcher.exe` block says
`proxy: D3D12 not offered to this host`. If a block says
`provider=d3d12_stock.dll` and `real d3d12 at ...d3d12_wine.dll`, the proxy is older
than this repository: rebuild with `./build.sh` and re-run `./install.sh`. Wine's vkd3d
on DXVK's `dxgi` is what faults.

### The launcher closes after about 50 s and says it needs a restart

That is the launcher's own update, not a failure:

```
[titleupdater] Update of Rockstar Games Launcher succeeded; needs restart to complete.
```

Press Play again. The second run signs in and launches the game.

### `ERR_GFX_INIT` — "Failed to initialize graphics device. Please reboot or reinstall latest DirectX runtime"

The game's Agility core could not answer `D3D12GetInterface`. Either the shipped
forwarder is back or the override is missing:

```sh
grep DLLOVERRIDES "$HOME/Library/Application Support/bridgeplay/gamefixes/3240220.conf"
# must contain d3d12core=n,b
shasum -a 256 "/path/to/Grand Theft Auto V Enhanced/d3d12core.dll"   # must match dist/
```

A Steam "Verify integrity" restores the shipped forwarder. Run `./install.sh` again.

### `ERR_GFX_D3D_NOD3D12` and a window with that title

The game sees an adapter it cannot use. Two causes:

- `NVAPI=1` advertises an NVIDIA adapter that D3DMetal does not back, and it also aborts the
  launcher (next section). The installer writes `NVAPI=0`.
- The game is loading DXVK's `dxgi` instead of Apple's. Check that `dxgi.dll` and
  `dxgi.so` exist in the game folder and that the gamefix carries `dxgi=n,b`.
  `bridgeplay-wine.log` saying `backend=dxvk` is expected: that backend is for the
  launcher, and the game-folder pair overrides it for the game.

### The Rockstar launcher closes and the game never starts

The launcher log ends with `Exception: 0x80000101` right after "Retrieving apps and packages
list". That code is `EXCEPTION_WINE_ASSERTION`: the launcher's CEF loaded Apple's builtin
`nvapi64` and aborted. The pair must not be in the engine:

```sh
for R in "$HOME/Library/Application Support/bridgeplay/runners/"*/CrossOver/lib/wine; do
  rm -f "$R/x86_64-windows/nvapi64.dll" "$R/x86_64-windows/nvngx.dll" \
        "$R/x86_64-unix/nvapi64.so" "$R/x86_64-unix/nvngx.so"
done
./perf.sh nvapi off
```

The installer writes `NVAPI=0` for this reason. A manual shim in `system32` (not
`lib/wine`) avoids this crash; see `docs/COMPONENT-MAP.md`.

### `ERR_SYS_SYSREQ_GPU`

The title fell back to Wine's vkd3d path: the prefix got Wine's `d3d12` instead
of Apple's. Re-run `./install.sh`; confirm `system32\d3d12_gptk.dll` and
`system32\d3d12_gptk.so` exist and the framework sits beside them.

### `Assertion failed: (GFXTHandle && "Failed to dlopen D3DMetal")`

`libd3dshared.dylib` cannot open the framework. The unix half is not next to a
`D3DMetal.framework`, or the framework version differs from the one the runner was
built against. `./install.sh` copies the runner's own framework into the prefix; do not
mix a 3.0 framework with 4.0 shims.

### The game exits about 3 seconds after `[gamelaunch] Launch Path`, no window

The proxy loaded but the real D3DMetal DLL is missing or is another proxy. Check
`agility-proxy.log`:

```
proxy: host=gta5_enhanced.exe provider=d3d12_gptk.dll
proxy: gptk load failed, err=...
```

Re-run `./install.sh`. If `system32\d3d12_gptk.dll` is a small file (~90 KB) it is the
stock D3D12, not D3DMetal (196,608 B).

### The launcher paints, but the game window never appears

`[gamelaunch] Found game window:` missing from `launcher.log` while
`GTA5_Enhanced.exe` runs means the title is still initialising. Check the open `.rpf`
count and CPU before calling it a hang:

```sh
lsof -p "$(pgrep -f 'GTA5_Enhanced.exe' | head -1)" | grep -c '\.rpf'
```

Three or more open archives and real CPU mean loading. Zero archives and 0 % CPU mean
the render thread failed; read `agility-proxy.log` for the device result.

### Alt-tab freezes the picture, or the game does not come back

The game asked Windows for a display mode and Wine refused it:

```
err:system:NtUserChangeDisplaySettings Changing L"\\\\.\\DISPLAY1" display settings returned -2.
```

With a fullscreen or borderless-fullscreen swapchain, the mode switch on focus loss leaves
the picture stale when focus returns. Quit the game first, because it rewrites
`settings.xml` on exit, then set a windowed mode and stop pausing on focus loss:

```sh
./tools/set-video-settings.py --mode windowed --pause-on-focus-loss off
./tools/set-video-settings.py --check
```

The `.app` launcher applies the same pair on every start. Override it with
`GTA5_VIDEO_MODE=windowed|windowed-borderless|borderless|fullscreen|keep`. The Enhanced build
normalizes `windowed-borderless` (2) back to `windowed` (1), so `1` is the value that holds.

Proof that the title came back alive: switch to another app, wait, switch back, then capture
the game window twice about five seconds apart. Different images are a live frame. The game
window can be captured by its id:

```sh
swift /tmp/winlist.swift | grep 'Grand Theft Auto V'    # id=...
screencapture -x -l<id> /tmp/a.png
```

### The Wine app uses 10 GB or more and the Mac swaps

D3DMetal reports 12 GB of video memory, and video memory is system memory on Apple Silicon.
The Maximum RT preset then fills it with Very High textures and ray tracing at quality 3. On
a 16 GB Mac that pushes the Wine app past 10 GB. Apply the memory profile with the game
closed:

```sh
./tools/set-graphics-profile.py --profile memory
./tools/set-graphics-profile.py --check
```

It turns ray tracing off and takes the texture and effect sliders down one step. Measured on
M4 / 16 GB: `GTA5_Enhanced.exe` 3.7 GB instead of over 10 GB for the whole Wine app. The
previous values are kept in `settings.xml.gptk-bak`; copy them back to undo.

### The Rockstar launcher sits for a minute before the game starts

Measure it instead of guessing:

```sh
./tools/launch-timeline.py
```

A measured launch on M4 / macOS 27.2:

```
   0.0s  Command line
  16.4s  Time to start up        (RGL measured 16902 ms)
  48.0s  SIGNED IN
  49.3s  Attempting external title launch
```

So the launcher itself takes about 50 s, and the wrapper then starts the game. Two of the
gaps are CEF and the account calls; Wine resolves the Mac's host name to every address on the
machine, including a virtual bridge such as `192.168.2.1` that has no route, and CEF waits for
that lookup to time out. Check and pin it:

```sh
./tools/pin-hostname.sh --check        # lists 127.0.0.1, 192.168.2.1, 192.168.100.4
sudo ./tools/pin-hostname.sh           # pins the LAN address in /etc/hosts
sudo ./tools/pin-hostname.sh --remove  # undo the pin
```

Upstream Bridgeplay traces a 60 s CEF timeout to this lookup. The rest of the wait is
Rockstar's own sign-in over the network; it does not shrink with Wine settings.

### The DualShock or DualSense does not respond

Run the chain check:

```sh
./tools/check-controller.py
```

It reports three layers: the macOS HID node, the Wine enumeration in the prefix, and a
DirectInput probe (`probes/dinput_enum.c`) run inside the same prefix. With a DualShock 4
over Bluetooth the last line reads:

```
DirectInput       Wireless Controller	Wireless Controller
```

If XInput still reports no pad, Wine's HID bus is preferring the raw HID node. The `+hid`
trace says `ignoring non-hidraw device 054c:09cc with usages 0001:0005`, and the raw node is
not a gamepad to XInput. Let the bus use SDL's device instead:

```sh
WINEPREFIX=<prefix> wine reg add "HKLM\System\CurrentControlSet\Services\winebus" \
  /v DisableHidraw /t REG_DWORD /d 1 /f
```

`./install.sh` writes this. Restart the game and run `check-controller.py` again. If XInput
still reports `0x48F` for every slot, the bus is still choosing the raw node and the key did
not help on that prefix. Connect the pad before the game starts, because Wine does not hot-plug a
Bluetooth pad into a running winebus.

A DualShock 3 is not a macOS GameController and does not work over Bluetooth. Use USB.

### The game runs but the intro stutters and pipelines "compile" for seconds

That is shader translation in D3DMetal, not a broken install. Watch the Metal HUD
(`MTL_HUD_ENABLED=1` in the global gamefix) to separate GPU time from a compile stall.

## Reading the proxy log correctly

`agility-proxy.log` grows one block per process:

```
proxy: host=<exe> provider=<d3d12_gptk.dll | d3d12_stock.dll>
proxy: real d3d12 at <path>
proxy: D3D12CreateDevice(adapter=..., level=0xc000) -> 0x00000000
```

`0x00000000` is success. A `gta5_enhanced.exe` block that stops right after
`provider=` means the real DLL failed to load. A block that shows
`D3D12GetInterface(CLSID_D3D12SDKConfiguration)` proves the Agility path reached the
proxy. A `launcher.exe` block that says `proxy: D3D12 not offered to this host` is
correct and expected.

## Starting over

```sh
./uninstall.sh
# Steam: right-click the game -> Properties -> Installed Files -> Verify integrity
./install.sh
```

BridgePlay itself is untouched by the uninstaller except for the per-app gamefix and
the DXVK backend folder the installer created.

# How the stack works

## The launch chain

```
Steam (Play) -> BridgePlay wrapper (compatibilitytools.d/bridgeplay-proton-26.3/run)
  -> CrossOver WineCX 26.3 loader
    -> PlayGTAV.exe
      -> Rockstar Games Launcher (CEF)  -> auth, title list
        -> GTA5_Enhanced.exe -nobattleye
          -> d3d12core.dll  (our proxy, SDK 619)
            -> system32\d3d12_gptk.dll   (Apple D3DMetal 4.0b3 PE)
              -> libd3dshared.dylib -> D3DMetal.framework -> Metal
          -> game folder dxgi.dll (Apple, dxgi=n,b) -> swapchain -> Metal
```

The same launcher process tree uses a second graphics path:

```
Rockstar Games Launcher -> system32 dxgi.dll / d3d11.dll / d3d10core.dll (DXVK)
                       -> D3D11 -> Metal
Rockstar Games Launcher -> d3d12.dll (our proxy) -> "D3D12 not offered to this host"
```

The game never imports `d3d12.dll` or `dxgi.dll` in its PE import table: it resolves
them at run time, and its Agility runtime loads `d3d12core.dll` from the game folder by
name.

## Wall 1: Wine's DXGI writes through a null pointer

Apple's `d3d12.dll` starts device creation with a warm-up:

```
0x180002a4a  lea rdx, [guid]      ; IID for the factory
0x180002a51  xor ecx, ecx         ; flags = 0
0x180002a53  xor r8d, r8d         ; ppFactory = NULL
0x180002a56  call CreateDXGIFactory2
```

Apple's `dxgi.dll` accepts a null out-parameter there. Wine's `dxgi.dll` stores the
factory through it and faults: `page fault on write ... at dxgi+0xf464`, every time,
before a window exists. That is why the game needs Apple's `dxgi`.

## Wall 2: Wine aborts on a forwarder inside a native DLL

The game ships an Agility core whose only job is to forward:

```
d3d12core.dll
  [0] D3D12GetInterface -> forwarder "d3d12.D3D12GetInterface"
  [1] D3D12SDKVersion   -> 619
```

Wine resolves forwards for its own builtins, not for a native PE, so the call aborts:

```
wine: Call ... to unimplemented function d3d12core.dll.D3D12GetInterface, aborting
```

RAGE catches it as `ERR_GFX_INIT` ("reinstall latest DirectX runtime") and its render
thread then fails with second dialog (`ERR_GFX_RENDERTHREAD`). The fix is to
replace the forwarder with a real DLL. `src/d3d12_agility_proxy.c` is compiled twice:
`d3d12.dll` for the game root and `d3d12core.dll` with `D3D12SDKVersion` plus the six
core exports.

`d3d12core=n,b` in `DLLOVERRIDES` is required: without it Wine substitutes its own
`d3d12core.dll` stub and the abort returns.

## Wall 3: the launcher draws through D3D11

The Rockstar launcher is a Chromium shell. It does not use D3D12 for its own window: it
creates a D3D11 device and asks DXGI for `DXGID3D10CreateDevice`. Apple's `dxgi.dll`
answers with a jump-table stub (`E_NOTIMPL`), and DXMT does not export the entry at all.
The launcher then stops 2-3 s after `[subsystem] Initializing group 1...`, writes no new
`socialclub_helper.log`, and exits 0. `stub.log` calls that "Unable to launch game".

DXVK answers the call. It cannot serve the game, because its `dxgi` also replaces the
one D3DMetal needs. The split is by directory:

| Host | `dxgi` it loads | Why |
|---|---|---|
| `GTA5_Enhanced.exe` | game folder `dxgi.dll` (Apple) | `dxgi=n,b` searches the exe's folder first |
| `Launcher.exe`, helpers | `system32\dxgi.dll` (DXVK) | no app-local copy, so the native system32 one wins |

`system32\d3d11.dll` and `system32\d3d10core.dll` are DXVK's too: `d3d11` needs DXVK's
`dxgi`, and `d3d10core` is the module that actually answers `DXGID3D10CreateDevice`.
Stage all three or none.

The 26.3 runner ships an empty `lib/notproton-backends`, so the installer builds a
`dxvk` backend from a DXVK-carrying engine (`rockstar-shim/.../dxgx.dll` copied as
`dxgi.dll`, plus `d3d10core.dll` and `d3d11.dll`). `BACKEND=dxvk` in the gamefix then
makes the wrapper stage that trio into the prefix on every launch.

## What the proxy implements

The proxy also records the capability permutation. After a device is created it asks the
device what it supports and writes one line per feature to `C:\agility-proxy.log`:

```
proxy: caps feature_level=0xC200 (12_2)
proxy: caps shader_model=0x67
proxy: caps architecture tile_based=0 uma=0 coherent_uma=0 isolated_mmu=0
proxy: caps wave_ops=1 lanes=32..32 total=1024
proxy: caps render_passes_tier=2 raytracing_tier=11 (1_1)
proxy: caps vrs_tier=0 tile=0 background=1
proxy: caps mesh_shader_tier=10 sampler_feedback_tier=0
```

A refused feature level is retried on the next lower one (`12_2` to `12_1` to `12_0`) and the
step is logged, so a host that asks for more than the Metal device offers still gets a device.
A successful request is returned unchanged. The measured table lives in
[FEATURE-MAP.md](FEATURE-MAP.md).

`D3D12GetInterface` answers three CLSIDs that D3DMetal 4.0b3 does not:

| CLSID | Returned object |
|---|---|
| `CLSID_D3D12SDKConfiguration` | `ID3D12SDKConfiguration` / `ID3D12SDKConfiguration1` |
| `CLSID_D3D12DeviceFactory` | `ID3D12DeviceFactory` |

`SetSDKVersion` returns `S_OK` and logs the request. `CreateDeviceFactory` and
`DeviceFactory::CreateDevice` forward to the real `D3D12CreateDevice` in
`system32\d3d12_gptk.dll`. Everything else (`D3D12GetDebugInterface`,
experimental features, root-signature serialization, core layered-device exports)
forwards too, or answers `E_NOTIMPL` when the real module has no such export.

The proxy routes by host executable. A name containing `gta5` or `playgtav` gets
Apple's `d3d12_gptk.dll`. Every other host is answered `E_NOINTERFACE` and logs
`proxy: D3D12 not offered to this host`, so the launcher keeps the D3D11 path that
works. Without that answer, Wine's vkd3d (`d3d12_wine.dll`) runs on top of DXVK's
`dxgi` and the launcher faults at `rip=0` right after its auto-update.

`d3d12_wine.dll` stays in the prefix as the fallback for a game host whose Apple PE is
missing: the proxy loads it only after `d3d12_gptk.dll` fails.

## Feature surface measured on this stack

| Item | Value |
|---|---|
| Device | 12_2 request accepted, 12_0/12_2 creation `S_OK` |
| Interfaces | `ID3D12Device` … `ID3D12Device10` |
| Shader model | 6.7 |
| Wave ops | yes, lane 32, 1024 total |
| Resource binding | Tier 3, tiled Tier 2 |
| Ray tracing | Tier 1.1, mesh shaders Tier 1 |
| Swapchain | flip-discard `S_OK`, present `S_OK`, device removed reason 0 |

`./verify.sh` re-measures the chain without launching the game.

## What is deliberately not done

- No DRM, Steam stub, Rockstar token or BattlEye file is modified. The game files are
  the shipped ones; only four DLLs are added beside the exe.
- No game archive is patched. The static-recompilation route is out of scope for a
  55 MB RAGE 9 binary with BattlEye and the Rockstar token chain.
- No Apple binary is redistributed. The installer reads D3DMetal from the BridgePlay
  runner and DXVK from a BridgePlay engine the user installed.

## Reference build

macOS 27.2, Apple M4, BridgePlay with the `crossover-26.3.0.39832` runner, Apple GPTK
**4.0b3** (`libd3dshared.dylib` 250,672 B, `d3d12.dll` 196,608 B), DXVK
`v1.10.3-20230507-async (macOS)` from the WineCX 11.17 engine, game build 1.0.1158.16.

# Component map: what the game ships, what Metal has

Each module in the game folder either maps to a Metal feature, falls back to a CPU or file
path, stays inert, or is disabled. This is the rule the installer follows.

| Game component | Nearest Metal feature | Decision | Where it is handled |
|---|---|---|---|
| `nvngx_dlss.dll` | MetalFX temporal upscaler, reached through Apple's `nvngx`/`nvapi64` | Map | `NVAPI=1`, stager in `install.sh`, gate patch |
| `nvngx_dlssg.dll`, `sl.dlss_g.dll` | MetalFX frame interpolation | Off | Opt-in only; BridgePlay records a WindowServer hang on a D3DMetal build |
| `sl.interposer.dll`, `sl.common.dll`, `sl.pcl.dll` | No Metal API; they only swap DLSS and Reflex into the device | Inert | Its D3D12 hooks pass through D3DMetal |
| `sl.reflex.dll` | None. `MTLSharedEvent` is not a latency API | Inert | No Metal equivalent to map to |
| `amd_fidelityfx_dx12.dll` | D3D12 compute on D3DMetal | Partial | FSR upscaling runs; FSR3 frame generation is unverified and off |
| `GFSDK_Aftermath_Lib.x64.dll` | `MTLCommandBuffer.error` is the nearest, not an after-crash API | Inert | Never engaged without NVAPI |
| `dstorage.dll`, `dstoragecore.dll` | Metal 3 `MTLIOCommandQueue` is the nearest, with no DirectStorage bridge | Fallback | The game reports `Direct Storage Enabled: false` and uses file I/O |
| `GTA5_Enhanced_BE.exe` | None, it needs a Windows kernel driver | Disabled | `-nobattleye` |
| `bink2w64.dll` | AVFoundation is the nearest, not wired | CPU | Rosetta |
| Media Foundation (`MF.dll`, `MFPlat.dll`, `MFReadWrite.dll`) | VideoToolbox is the nearest, not wired | CPU | Wine `mfplat` |
| `oo2core_5_win64.dll`, `opus.dll`, `opusenc.dll`, `fvad.dll`, `libtox.dll`, `XCurl.dll`, `libcurl.dll`, `zlib1.dll` | None needed | CPU | Rosetta |
| `steam_api64.dll` | None | Native bridge | Wine `steamclient` |
| `dxgi.dll` (Apple) | `CAMetalLayer` swapchain | Map | Staged beside the exe |
| `d3d12.dll`, `d3d12core.dll` (proxy) | D3DMetal | Map | Agility proxy |

## The DLSS gate

BridgePlay applies Apple's `nvapi64`/`nvngx` pair only when its graphics backend is
`d3dmetal`. This setup sets `BACKEND=dxvk` so the Rockstar launcher keeps its D3D11 path, so
the pair was staged and then disabled.

`tools/patch-nvapi-gate.py` widens that one condition to accept app 3240220. The gate patch is
reversible and `install.sh` re-applies it after a BridgePlay update.

```sh
./tools/patch-nvapi-gate.py --check
./tools/patch-nvapi-gate.py --revert
```

## What cannot be mapped

Metal has no equivalent for three of the components:

- **Reflex**: no driver-level latency marker API. The nearest is presenting earlier, not an
  API the game can call.
- **Aftermath**: no after-crash GPU dump API. Metal reports command buffer errors instead.
- **DirectStorage**: Metal I/O exists, but the Windows API surface has no bridge here.

Those stay inert or fall back. Nothing is lost that the game needs to render.

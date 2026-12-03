# Feature permutation: Direct3D 12 to Metal

The game asks for a Direct3D 12 feature level and a set of capabilities. Apple's D3DMetal
answers with what the Metal device can do, and the proxy in `src/d3d12_agility_proxy.c`
records the answer and retries a lower level when a request is refused.

Read the live values from the proxy log after any launch or after `./verify.sh`:

```sh
grep caps '/Volumes/Samsung/SteamLibrary/steamapps/compatdata/3240220/pfx/drive_c/agility-proxy.log'
```

## Measured on M4 / macOS 27.2 / D3DMetal 4.0b3

| D3D12 request | Answer | Metal side | Answered by |
|---|---|---|---|
| Feature level `12_2` | `0xC200` accepted | Metal 3 device, Apple GPU family 9 | D3DMetal |
| Shader model | `0x67` (6.7) | Metal Shading Language 3.x | D3DMetal (DXIL to AIR) |
| Architecture | `tile_based=0 uma=0 coherent_uma=0` | Apple GPU is a tile-based, unified-memory device | D3DMetal reports zeros; the game runs with them |
| Wave operations | yes, 32 lanes, 32 max, 1024 total | SIMD-group functions, 32-wide | D3DMetal |
| Render passes | tier 2 | Metal render passes with load/store actions | D3DMetal |
| Ray tracing | tier `1_1` (11) | `MTLAccelerationStructure`, hardware on M3 and later | D3DMetal |
| Mesh shaders | tier `1_0` (10) | Metal object and mesh stages | D3DMetal |
| Variable rate shading | tier 0, tile 0, background 1 | `MTLRasterizationRateMap` exists in Metal, not exposed here | D3DMetal reports none |
| Sampler feedback | tier 0 | no direct Metal equivalent | D3DMetal reports none |

The two `0` architecture fields are a report, not a hardware fact. D3DMetal answers both
`D3D12_FEATURE_ARCHITECTURE` and `ARCHITECTURE1` with zeros, while the M4 is tile-based and
shares one memory pool. The proxy records the answer and does not rewrite it, because the
game has already sized its pools from it.

## What the proxy permutes

| Situation | Action |
|---|---|
| Host asks for `12_2`, device refused | retry `12_1`, then `12_0`, log each step |
| Host is the launcher | answer `E_NOINTERFACE`, keep the D3D11 path |
| Host is the game, Apple PE present | load `d3d12_gptk.dll` |
| Host is the game, Apple PE missing | load `d3d12_wine.dll` |

The ladder only runs after a failure. A successful `12_2` creation is returned unchanged.

## Where the rest of the translation happens

| Game call | Translation | Metal object |
|---|---|---|
| `ID3D12Device` | D3DMetal | `MTLDevice` |
| `ID3D12CommandQueue` | D3DMetal | `MTLCommandQueue` |
| `ID3D12GraphicsCommandList` | D3DMetal | `MTLCommandBuffer` + `MTLRenderCommandEncoder` |
| `ID3D12PipelineState` | D3DMetal, shader compiled here | `MTLRenderPipelineState` |
| `ID3D12Resource` | D3DMetal | `MTLBuffer` / `MTLTexture` in shared memory |
| `ID3D12DescriptorHeap` | D3DMetal | `MTLHeap` + argument buffers |
| `IDXGISwapChain` | Apple `dxgi` | `CAMetalLayer` drawable |
| `Present` | Apple `dxgi` + Core Animation | `MTLCommandBuffer presentDrawable` |

Shader translation is the slow part at first launch: the game ships DXIL, D3DMetal builds a
Metal library per pipeline, and the driver compiles it for the GPU. Pipelines are cached after
the first run.

# The Metal Engine (DXMT)

Sommelier's default runtime is Gcenx Wine 11 with WineD3D/DXVK. That stack
cannot run games that require **Direct3D 11 feature level 11_1** (many Unity 6
titles, including R.E.P.O.): DXVK 1.10 only exposes 11_0, and DXVK 3.x requires
geometry shaders that MoltenVK does not implement. DXMT translates D3D11 to
Metal directly, but needs a Wine build whose macOS driver symbols are visible to
third-party renderers.

Sommelier therefore offers an optional, pinned engine:

| Component | Version | License | Source |
| --- | --- | --- | --- |
| Wine | 10.0 (Sikarugir) | LGPL-2.1+ | `Sikarugir-App/Engines` |
| DXMT | Highball branch, 2026-10-17 | MIT | `gauthierpiarrette/highball-engine` |
| MoltenVK | 1.4.1 (shadow patches) | Apache-2.0 | `gauthierpiarrette/highball` |
| GStreamer/frameworks | Template 1.0.11 | LGPL-2.1 / mixed | `Sikarugir-App/Template` |
| d9vk | DXVK 3.1 macOS | zlib | `gauthierpiarrette/highball-engine` |

The installer downloads each archive from its upstream GitHub release, checks a
pinned SHA-256, and extracts it to:

```
runtimes/highball-r30/
  engine/                  Wine (bin/wine, lib/wine/...)
  frameworks/              GStreamer, MoltenVK, audio helper
  renderers/dxmt/wine/     DXMT x86_64/i386 DLLs and winemetal
  renderers/d9vk-modern/   DXVK's D3D9
  runtime.json             Sommelier runtime record
```

The `dxmt` renderer in `WineRunner` sets `WINEDLLPATH_PREPEND` to the DXMT
overlay and the engine's `DYLD_FALLBACK_*`/`GST_PLUGIN_PATH` to the frameworks.
The patched Wine loads DXMT for the game; the existing Steam prefix is reused.

This engine is optional and is not bundled in the app download. It is installed
only when the user presses **Install Metal Engine** or runs
`sommelier graphics install`. Credits to the Highball, Sikarugir and DXMT
projects; their licenses apply to their components.

# Sommelier

**A wine cellar for Windows games on Apple Silicon.**

Sommelier is a native macOS app and CLI that gives every Windows game its own
Wine *bottle*: an isolated Windows prefix with the right graphics translation,
the right dependencies, and logs you can actually read. It targets the indie
games that never got a macOS build. (It is unrelated to Google's Chrome OS
`sommelier` project.)

<p align="center"><img src="docs/icon.png" width="120" alt="Sommelier icon"></p>

> **Status: 0.1.0, early.** Developed and verified on an M5 Pro (24 GB) running
> macOS 27.0.1 with Wine 11.21: runtime installation, prefix creation, launching
> a real Windows PE, DXVK installation into a prefix, recipe application and the
> CLI/GUI all work end-to-end. No full 3D game has been verified *by this
> project* yet — that is the next milestone, and community reports are what will
> fill the compatibility table. Treat the bundled recipes as starting points,
> not guarantees.

## Why this exists

Running a Windows game on a Mac needs four translations:

1. **Windows API calls → macOS**, handled by Wine.
2. **x86-64 machine code → Apple Silicon**, handled by Rosetta 2.
3. **Direct3D → Metal**, handled by DXVK + MoltenVK, WineD3D, or Apple's D3DMetal.
4. **Per-game fixes** — Visual C++ runtimes, DLL overrides, registry tweaks, the
   right renderer — which is where most of the pain actually lives.

Writing a Wine replacement from scratch is a multi-decade, multi-million-line
project; that is not the useful contribution here. Sommelier owns layer 4 and
makes layers 1–3 reproducible: it downloads and verifies a known-good Wine
runtime, creates a bottle per game, applies a shareable recipe, launches the
game, and captures the log. When something breaks, you get a file to debug
instead of a silent crash.

## Features

- **One bottle per game.** Separate prefixes mean one game's DLL overrides and
  registry edits cannot break another.
- **Verified runtimes.** Downloads pinned Wine builds from GitHub and checks
  their SHA-256 before unpacking. No Wine is bundled in this repository.
- **Real graphics options.** DXVK (Direct3D 10/11 → Vulkan → MoltenVK → Metal),
  WineD3D (OpenGL fallback), and D3DMetal when you supply Apple's Game Porting
  Toolkit.
- **Recipes.** JSON compatibility profiles for games and engines, stored in the
  repo and applied exactly once per bottle. Easy to share, review and override.
- **Dependencies without hand-editing.** Winetricks integration (pinned release)
  for `vcrun2022`, `dotnet48`, `xact` and friends, plus a direct CLI escape
  hatch.
- **Logs that help.** Every launch writes a timestamped log with the command,
  environment overrides and merged stdout/stderr, and the CLI suggests likely
  fixes from common failure signatures.
- **Steam library scan.** Finds installed games and their executables; flags
  games that already have a native macOS build.
- **No telemetry, no sudo, no game downloads.** Everything lives in
  `~/Library/Application Support/Sommelier`.

## How a frame gets to the screen

```
   Windows game (x86-64 PE)
            │
            ▼
     Wine 11 (x86-64, Rosetta 2)
            │
   Direct3D 10/11 ──► DXVK ──► Vulkan ──► MoltenVK ──► Metal
            │                                            (fast path)
   Direct3D 9 ─────► WineD3D ──► OpenGL ───────────────► GPU
            │                                        (compatibility path)
   Direct3D 12 ────► D3DMetal (Game Porting Toolkit) ──► Metal
            │              (only if you install GPTK)
   Vulkan (Godot 4) ──────────────────► MoltenVK ──────► Metal
```

The macOS DXVK repack Sommelier installs covers **Direct3D 10/11**; Direct3D 9
stays on WineD3D. Direct3D 12 needs D3DMetal: Sommelier never redistributes it,
but it can register a GPTK or CrossOver installation you already have.

## Requirements

- Apple Silicon Mac (M1 or later; developed on an **M5 Pro**)
- macOS 14 Sonoma or newer
- **Rosetta 2** for the x86-64 Wine build:
  `softwareupdate --install-rosetta --agree-to-license`
- ~1 GB per bottle plus the game (a fresh prefix is roughly 350 MB)
- 16 GB of unified memory is comfortable; 8 GB works for small 2D games

> **Rosetta is on a clock.** Apple says Rosetta 2 remains available through
> macOS 27 and will afterwards be limited to select older games. Sommelier
> currently depends on x86-64 Wine + Rosetta. Moving to a native arm64 Wine with
> FEX/ARM64EC is the top roadmap item; `sommelier doctor` warns about this.

## Install

### Build the app (no Xcode required)

Sommelier builds with the **Command Line Tools** alone. The only Apple-specific
quirk is that SwiftUI's `@State` is a macro whose plugin ships with Xcode, so the
app uses `@StateObject` view models instead.

```bash
git clone <this-repository-url>
cd sommelier
make app
open dist/Sommelier.app
```

The bundle is ad-hoc signed. On first launch macOS may block it: right-click →
**Open**, or run `xattr -dr com.apple.quarantine dist/Sommelier.app`.

A prebuilt `Sommelier-<version>-macos-arm64.zip` is attached to GitHub releases
once a release is tagged.

### Use the CLI

```bash
make build                 # debug build
./.build/debug/sommelier --help
```

Or copy/link it somewhere on your `PATH`:

```bash
ln -sf "$PWD/.build/release/sommelier" /usr/local/bin/sommelier
```

## Quick start

### App

1. Open Sommelier. It offers to install a Wine runtime (~226 MB, one time).
2. **Add Game** → pick a game from the Steam library, or choose any Windows
   `.exe` (itch.io, GOG, a downloaded build).
3. Press **Play**. The first launch creates the prefix and can take a minute.
4. If it does not work, open the **Log** card and run **Doctor**; both are
   designed to tell you what to do next.

### CLI

```bash
# 1. Check the machine (macOS, Rosetta, Metal, disk, runtimes)
sommelier doctor

# 2. Install the newest Wine build (SHA-256 verified)
sommelier runtimes install latest

# 3. Find games in your Steam library
sommelier scan

# 4. Create a bottle and launch
sommelier play --exe "/path/to/Game.exe" --name "Game"

# Later
sommelier bottles list
sommelier run "Game" --debug -- -windowed
sommelier logs "Game" --tail 120
```

## Commands

| Command | What it does |
| --- | --- |
| `sommelier doctor [--json]` | Host, Rosetta, Metal, disk and runtime checks |
| `sommelier runtimes list \| available` | Installed and downloadable runtimes |
| `sommelier runtimes install <id\|latest>` | Download, verify and unpack Wine |
| `sommelier runtimes add <name> <path>` | Register GPTK/CrossOver/Wine you already have |
| `sommelier runtimes remove <id>` | Delete a runtime |
| `sommelier scan [--json]` | Scan the Steam library (and `~/Games`) |
| `sommelier play --exe <exe> [--name …]` | Create/reuse a bottle and launch |
| `sommelier run <bottle> [--debug] [-- <args>]` | Launch an existing bottle |
| `sommelier bottles list \| show \| delete` | Inspect or remove bottles |
| `sommelier dxvk install <bottle>` | Install DXVK into a bottle's prefix |
| `sommelier winetricks <bottle> <verb…>` | Install a Windows dependency directly |
| `sommelier recipes list \| show \| validate` | Inspect and validate recipes |
| `sommelier logs <bottle> [--tail N] [--follow]` | Read launch logs |
| `sommelier selftest` | End-to-end check of the Wine stack |

Use `--json` on read-only commands for scripts.

## Recipes

A recipe records what one game (or engine family) needs:

```json
{
  "schemaVersion": 1,
  "id": "ultrakill",
  "title": "ULTRAKILL",
  "steamAppID": 1229490,
  "engine": "Unity",
  "status": "unverified",
  "steps": [{ "type": "winetricks", "verbs": ["vcrun2022"] }],
  "environment": { "DXVK_ASYNC": "1" },
  "sources": ["https://store.steampowered.com/app/1229490/"]
}
```

- Bundled recipes live in [`Resources/recipes`](Resources/recipes).
- User recipes live in `~/Library/Application Support/Sommelier/recipes` and
  override bundled recipes with the same id.
- `verified` means the author actually played it on Apple Silicon. The initial
  set is deliberately `unverified`; see
  [`Resources/recipes/README.md`](Resources/recipes/README.md) for the rules.
- Schema: [`Resources/schema/recipe.schema.json`](Resources/schema/recipe.schema.json).

## Where everything lives

```
~/Library/Application Support/Sommelier/
├── runtimes/<id>/            Wine builds (runtime.json + Wine .app)
├── bottles/<id>/
│   ├── bottle.json           game, runtime, renderer, settings
│   └── prefix/               the Windows C: drive (~350 MB)
├── logs/<bottle-id>/*.log    one file per launch
├── recipes/                  your recipe overrides
└── cache/                    runtime archives, winetricks
```

Nothing outside that folder is modified, except files the game itself writes
inside its prefix.

## Troubleshooting

Run `sommelier doctor` first; it catches Rosetta, disk, Metal and runtime
problems before a game does. Then read the newest log:

```bash
sommelier logs "Game" --tail 150
```

| Symptom | First thing to try |
| --- | --- |
| `0xc000007b` or an "Unhandled exception" banner | `sommelier winetricks "Game" vcrun2022` |
| Black screen / instant close in a Direct3D 10/11 game | Switch renderer to **WineD3D** in the bottle, or reinstall DXVK |
| `err:module:import_dll` for `MSVCP140.dll` / `VCRUNTIME140.dll` | `vcrun2022` (above) |
| Game runs but DXVK is clearly not used | `sommelier dxvk install "Game"`; keep the renderer on Automatic/DXVK |
| "wine: could not load ..." | Reinstall the runtime: `runtimes remove` then `runtimes install latest` |
| Download fails with a checksum error | Retry; the pinned archive may be partially cached. Delete it from `cache/` |
| Game needs Direct3D 12 | Install Apple's GPTK, register it, set renderer to D3DMetal |
| Multiplayer game cannot sign in | Install the Windows Steam client into the same bottle and launch from there |
| Anti-cheat game refuses to start | Not supported: EAC/BattlEye kernel drivers do not run under Wine |

More detail: [`docs/TROUBLESHOOTING.md`](docs/TROUBLESHOOTING.md).

## Limitations (honest list)

- **Anti-cheat** games (Fortnite, Valorant, many competitive shooters) will not
  work. No userspace translation layer fixes kernel anti-cheat.
- **Direct3D 12 without GPTK** is not supported; DXVK on MoltenVK is not a
  viable D3D12 path on macOS.
- **32-bit** games rely on Wine's WoW64 support; some old installers still fail.
- **Steam integration** stops at scanning: you point Sommelier at an `.exe`. It
  does not sign in to Steam, download games, or inject launch options.
- **Windows-only launchers** (Rockstar, Ubisoft, Epic) are hit or miss.
- **No notarization yet.** Releases are ad-hoc signed; Gatekeeper needs a
  right-click-Open on first run.
- **Performance varies enormously.** 2D indies are usually fine; 3D titles are
  a generation or two behind native, and shader stutter on first launch is
  expected.

## Roadmap

- [ ] Verify and mark the first real games `playable` / `verified` on M-series
- [ ] Native arm64 Wine + FEX backend before Rosetta disappears
- [ ] One-click "install Windows Steam into this bottle" for multiplayer indies
- [ ] Auto-detect GPTK and CrossOver paths and register them as runtimes
- [ ] Export a bottle as a double-clickable `.app` (Sikarugir/Wineskin-style)
- [ ] Compatibility website generated from `Resources/recipes`
- [ ] Notarized, universal release + Homebrew cask
- [ ] Per-game launch options in Steam (`sommelier run` as a Steam shortcut)

## Contributing

The most valuable contribution is a **tested recipe**: play a game, then record
your chip, macOS version, runtime and result. Code, docs and bug reports are
welcome too. See [`CONTRIBUTING.md`](CONTRIBUTING.md).

```bash
make test        # offline test suite, no network
make recipes     # validate every bundled recipe
```

Architecture notes: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Legal and credits

- Sommelier is **MIT licensed** (see [`LICENSE`](LICENSE)).
- **Wine** is LGPL-2.1-or-later; it is downloaded from upstream/Gcenx builds, not
  bundled. **DXVK** is zlib-licensed. **MoltenVK** is Apache-2.0.
- **Apple's Game Porting Toolkit** and **CrossOver** are proprietary and are
  never redistributed here. If you use GPTK, you obtained it from Apple and are
  bound by its license; CrossOver requires a CodeWeavers license.
- Sommelier does not download games, bypass DRM, or modify Steam.
- Thanks to Gcenx for the macOS Wine and DXVK builds, the WineHQ and winetricks
  communities, and the DXVK/MoltenVK maintainers.

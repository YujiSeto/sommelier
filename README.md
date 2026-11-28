# Sommelier

[Website](https://yujiseto.github.io/sommelier/) · [Latest release](https://github.com/YujiSeto/sommelier/releases/latest) · [Catalog](docs/CATALOG.md) · [Architecture](docs/ARCHITECTURE.md)

**A wine cellar for Windows games on Apple Silicon.**

Sommelier is a native macOS app and CLI that gives every Windows game its own
Wine *bottle*: an isolated Windows prefix with the right graphics translation,
the right dependencies, and logs you can actually read. It targets the indie
games that never got a macOS build. (It is unrelated to Google's Chrome OS
`sommelier` project.)

<p align="center"><img src="docs/icon.png" width="120" alt="Sommelier icon"></p>

> **Status: 0.6.2, early.** Developed and tested on an M5 Pro (24 GB) running
> macOS 27.0.1 with Wine 11.21: runtime installation, prefix creation, launching
> a real Windows PE, DXVK installation, recipe application, the CLI/GUI, the
> **Steam store bottle** (install → patched CEF UI → login window), and the new
> **release/update system** (GitHub Releases, notifications, checksum-verified
> self-update) all work end-to-end. Signing in and downloading a Steam game still
> needs a real account, so that last step is yours to confirm. The app now has a
> reliable Open/Restart Steam, the optional **Metal Engine (DXMT)** for Unity 6 /
> Direct3D 11.1 games such as R.E.P.O., a Library with Steam artwork, a
> one-click setup and Doctor fixes. The catalog lists games that work with DXMT
> without verification tiers. The next milestone is the one-app direct-download
> flow; see the roadmap.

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
- **Store bottles.** Install the **Windows** Steam client in one click, sign in,
  and let Steam download/update games itself. Sommelier lists what Steam
  installed and launches it through Steam so DRM and the Steam API keep working.
  Epic, GOG and Amazon use the same architecture and are next.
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

### Install a release (recommended)

Friends can install the latest release in one command:

```bash
curl -fsSL https://raw.githubusercontent.com/YujiSeto/sommelier/main/scripts/install.sh | bash
```

The script downloads the latest `Sommelier-macos-arm64.zip`, verifies its
SHA-256 against the release checksums, installs to `~/Applications/Sommelier.app`,
clears the quarantine flag, and opens it.

You can also download `Sommelier-macos-arm64.zip` or the `.dmg` from the
[Releases page](https://github.com/YujiSeto/sommelier/releases/latest) and drag
the app to Applications. Builds are ad-hoc signed, so the first launch may need
right-click → **Open**.

### Build the app (no Xcode required)

Sommelier builds with the **Command Line Tools** alone. The only Apple-specific
quirk is that SwiftUI's `@State` is a macro whose plugin ships with Xcode, so the
app uses `@StateObject` view models instead.

```bash
git clone https://github.com/YujiSeto/sommelier.git
cd sommelier
make app
open dist/Sommelier.app
```

`make app` produces `dist/Sommelier.app`, a versioned zip, a stable
`Sommelier-macos-arm64.zip`, and (when the host permits `hdiutil`) a `.dmg`.
The bundle is ad-hoc signed. On first launch macOS may block it: right-click →
**Open**, or run `xattr -dr com.apple.quarantine dist/Sommelier.app`.

### Updates

Sommelier checks GitHub Releases once a day on launch (and with
**Sommelier → Check for Updates…**, ⇧⌘U). When a newer release exists it shows a
banner, downloads it automatically, verifies the published SHA-256, and offers
**Restart & Update**. The update helper waits for the app to quit, swaps the
bundle, clears quarantine, re-signs ad-hoc, and relaunches.

- Toggles live in **Doctor → Updates**.
- Self-update needs a writable install location; `~/Applications` is ideal.
- `sommelier update check [--json]` and `sommelier update download` expose the
  same pipeline for debugging.
- The update repository is baked into `packaging/Info.plist`
  (`SommelierGitHubRepository`) and injected from CI.

### Maintaining a release

```bash
# 1. bump the version (Info.plist + Sources/SommelierKit/Updater.swift)
# 2. commit, then tag and push
git tag v0.3.0
git push origin main v0.3.0
```

The `Release` workflow checks that the tag matches the app version, builds the
app, zip and DMG, writes `SHA256SUMS.txt`, and publishes the GitHub release.
The one-line installer always points at the newest release.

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
2. **Stores → Install Steam** if you want Steam to download the games for you.
   The first run downloads Steam's own ~2 GB client. Sign in inside Steam.
3. Or **Add Game** → pick a game from the macOS Steam library, or choose any
   Windows `.exe` (itch.io, GOG offline installer, a downloaded build).
4. Press **Play**. The first launch creates the prefix and can take a minute.
5. If it does not work, open the **Log** card and run **Doctor**; both are
   designed to tell you what to do next.

### CLI

```bash
# 1. Check the machine (macOS, Rosetta, Metal, disk, runtimes)
sommelier doctor

# 2. Install the newest Wine build (SHA-256 verified)
sommelier runtimes install latest

# 3. Find games in your Steam library
sommelier scan

# 4a. Or install the Windows Steam client and use Steam itself
sommelier store install steam
sommelier store open steam          # sign in there
sommelier store games steam         # games Steam installed
sommelier store play steam 2231450  # launch by app id

# 4b. Or create a bottle for a single executable and launch it
sommelier play --exe "/path/to/Game.exe" --name "Game"

# Later
sommelier bottles list
sommelier run "Game" --debug -- -windowed
sommelier logs "Game" --tail 120
```

## Stores, and why the Windows client is the answer

The macOS Steam client can **never** launch a Windows-only game: it asks
Steam's CDN for a macOS depot, doesn't find one, and shows the game as
unsupported. No setting, plugin or launcher can change that. CrossOver gets
around it the same way Sommelier now does: it installs the **Windows** Steam
client into a Wine bottle, where Steam sees a Windows PC and behaves normally.

What the Stores tab does:

1. Downloads Valve's `SteamSetup.exe` and installs it silently into a dedicated
   bottle (not redistributed; fetched from Valve at install time).
2. Lets Steam's first run download the ~2 GB client and commit its manifest.
3. Renames Steam's `steamwebhelper.exe` and drops in a **67 KB MIT-licensed
   shim** that adds `--disable-gpu --single-process`. Without it, the 2026 CEF
   UI paints a hidden/black window under Wine. The shim is checksum-pinned and
   built from source in [`Resources/steam`](Resources/steam).
4. Patches Steam's local file manifest for the shim's size and adds
   `steam.cfg`, so Steam does not "repair" the shim away on the next launch.
5. Opens Steam in its own window. You sign in there; Sommelier never sees your
   password or Steam Guard code.
6. Reads `steamapps/appmanifest_*.acf` inside the bottle and lists the games
   Steam installed. **Play** runs `Steam.exe -applaunch <appid>`, so updates,
   DLC, Workshop and the Steam API keep working.

Steam's own client updates are paused by `steam.cfg` (game updates are not).
To update Steam: remove `steam.cfg`, open Steam once, then run
`sommelier store repair steam`.

Epic, GOG and Amazon use the same store-bottle machinery. They are marked
**planned** because each launcher has its own CEF/anti-cheat problems and needs
testing before it is advertised as working.

## Commands

| Command | What it does |
| --- | --- |
| `sommelier doctor [--json]` | Host, Rosetta, Metal, disk and runtime checks |
| `sommelier store list` | Store support and installation state |
| `sommelier store install steam` | Install the Windows Steam client |
| `sommelier store open steam` | Open Steam (sign in there) |
| `sommelier store games steam` | List the games Steam installed |
| `sommelier store play steam <appid>` | Launch a game through Steam |
| `sommelier store repair steam` | Re-apply the CEF shim and update lock |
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

Recipes are internal compatibility profiles. The app applies them automatically;
the Recipes tab was removed in 0.5.0 and you never manage them.

- Bundled recipes live in [`Resources/recipes`](Resources/recipes).
- User recipes live in `~/Library/Application Support/Sommelier/recipes` and
  override bundled recipes with the same id.
- The JSON `status` field is internal metadata for recipe authors. The app no
  longer exposes a Recipes tab or compatibility tiers; recipes are applied
  automatically.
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
- **Store coverage** is Steam today. Epic, GOG and Amazon are planned; their
  launchers need their own CEF fixes and testing.
- **Steam client updates are paused** so the UI shim survives. Games still
  update; the client itself needs the manual repair step above.
- **Sommelier never handles store credentials.** Sign-in happens in the store's
  own window; there is no account storage or token extraction.
- **Windows-only launchers** (Rockstar, Ubisoft, Epic) are hit or miss.
- **No notarization yet.** Releases are ad-hoc signed; Gatekeeper needs a
  right-click-Open on first run.
- **Performance varies enormously.** 2D indies are usually fine; 3D titles are
  a generation or two behind native, and shader stutter on first launch is
  expected.

## Roadmap

- [x] Store bottles: Windows Steam client, CEF shim, game scanning and launch
- [x] GitHub Releases, one-line installer, in-app notifications and self-update
- [ ] One-app direct downloads: SteamCMD installs + hidden Steam on demand
- [ ] Sign in and install a real game through the Store tab (needs a test account)
- [ ] Keep the DXMT compatibility catalog current with new game versions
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
- **Steam's client** is downloaded from Valve's CDN at install time and is not
  redistributed. The `steamwebhelper` shim is MIT, built from
  [`Resources/steam`](Resources/steam), and contains no Valve code.
- Sommelier does not download games, bypass DRM, or modify Steam.
- Thanks to Gcenx for the macOS Wine and DXVK builds, the WineHQ and winetricks
  communities, and the DXVK/MoltenVK maintainers.

Developed by **[YujiSeto](https://yujiseto.github.io/en/)**.

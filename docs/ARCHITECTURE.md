# Architecture

Sommelier is deliberately small: one Swift package, one library, two front ends
(a SwiftUI app and a CLI), and no third-party dependencies. Everything that
touches Wine goes through `SommelierKit`.

## Goals and non-goals

**Goals**

- Make one Windows indie game run on Apple Silicon with as few decisions as
  possible, while keeping every knob reachable when it does not.
- Keep per-game state isolated and inspectable.
- Make fixes reproducible and shareable (recipes).
- Stay legal: no Wine, GPTK, CrossOver or game binaries in the repository.

**Non-goals**

- Reimplementing Wine or a graphics driver.
- Bypassing DRM or anti-cheat.
- Managing game purchases or downloads.
- A cross-platform launcher (macOS only, by design).

## Layers

```
Sommelier.app (SwiftUI)      sommelier (CLI)
        │                          │
        └──────── SommelierKit ────┘
                     │
         ┌───────────┼──────────────┐
         ▼           ▼              ▼
   Wine runtime   winetricks     DXVK archive
   (Gcenx build)  (pinned)       (Gcenx build)
```

| File | Responsibility |
| --- | --- |
| `AppPaths` | The only place that knows the on-disk layout |
| `WineRuntime`, `Bottle`, `Recipe` | Codable domain models |
| `RuntimeManager` | Install/remove/discover runtimes |
| `Downloader`, `HTTP`, `Hashing` | Network + SHA-256 verification |
| `WinetricksManager` | Pinned winetricks download and execution |
| `ComponentInstaller` | DXVK into a prefix |
| `WineRunner` | Prefix boot, environment, recipe application, launch, shutdown |
| `BottleStore` | `bottle.json` CRUD |
| `RecipeStore` | Load/validate/merge recipes, match games |
| `GameScanner` | Steam VDF/ACF parsing, executable ranking |
| `StoreCatalog`, `StoreManager` | Store definitions, installer flow, CEF shim, installed-game scanning |
| `Updater`, `UpdateInstaller` | GitHub release checks, checksum-verified download, staging and bundle swap |
| `Doctor` | Host and runtime checks |
| `GameLog`, `LogStore` | Launch logs |
| `sommelier` | Argument parsing, rendering, exit codes |
| `SommelierApp` | `AppModel` (observable state) + SwiftUI views |

## On-disk layout

```
~/Library/Application Support/Sommelier/
  runtimes/<runtime-id>/runtime.json
  runtimes/<runtime-id>/Wine Devel.app/...
  bottles/<bottle-id>/bottle.json
  bottles/<bottle-id>/prefix/            WINEPREFIX
  logs/<bottle-id>/<timestamp>.log
  recipes/<user overrides>.json
  cache/<archive>.tar.xz, winetricks
```

`SOMMELIER_HOME` overrides the root. The test runner and CI use it to sandbox
themselves. `SOMMELIER_RECIPES` adds recipe directories (colon-separated).

A bottle id is the first eight hex characters of a UUID. It is stable, short
enough to type, and used for both the metadata directory and the log directory.

## Launch sequence

`sommelier run` and the app's Play button both call `WineRunner.launch`:

1. Resolve the runtime from `bottle.runtimeID`; fail with a clear message if it
   is missing.
2. Verify the game executable still exists.
3. Create the log file **before** any slow work, so a failed `wineboot` is
   diagnosable.
4. If `prefix/drive_c/windows/system32` is absent, run `wineboot -u` with a
   10-minute timeout. On success, the prefix is ~350 MB.
5. If the bottle references a recipe, apply every step whose `stepID` is not in
   `bottle.appliedSteps`. Each successful step is saved immediately.
6. Compose the environment (see below).
7. `Process.start` the Wine loader with the Windows executable path, the
   recipe/bottle/extra arguments, and the game's directory as the working
   directory.
8. Stream merged stdout/stderr to the log and to the caller. Update
   `lastPlayedAt`. Return a handle with the PID and log URL.
9. On exit, close the log and invoke callbacks. `RunningProcess.onExit` handles
   the case where the game exits before an observer attaches (common for tiny
   test binaries).

`sommelier selftest` exercises steps 4 and 7 with `cmd.exe /c echo` without
touching the user's games.

## Environment contract

| Variable | Value |
| --- | --- |
| `WINEPREFIX` | `bottles/<id>/prefix` (always wins over recipe/bottle values) |
| `WINEARCH` | `win64` during prefix creation |
| `WINEDEBUG` | `-all`, or `warn+all` with `--debug` |
| `WINEDLLOVERRIDES` | bottle overrides + renderer overrides, `;`-separated |
| `PATH` | Wine's `bin` first, then Homebrew/system paths |
| `DXVK_ASYNC` | `1` when DXVK is active |
| `MVK_CONFIG_LOG_LEVEL` | `0` normally, `3` in debug |

Renderer → overrides:

- `dxvk`: `d3d10core=native,builtin`, `d3d11=native,builtin`
- `wined3d`: `d3d10core=builtin`, `d3d11=builtin` (defeats installed DXVK DLLs)
- `auto`: DXVK overrides only if the DLLs exist in the prefix
- `d3dmetal`: no overrides; GPTK ships its own

DLL overrides are **not** persisted when derived from the renderer; changing the
renderer takes effect immediately without editing `bottle.json`.

## Recipe lifecycle

1. `RecipeStore` loads every `*.json` from the search paths; later paths win.
2. Each recipe is validated (`schemaVersion`, id shape, step completeness).
   Invalid files are reported, never silently ignored.
3. A recipe is selected explicitly (`--recipe` / the picker) or auto-matched by
   Steam app id, title or alias.
4. `WineRunner.apply` runs steps in order:
   - `winetricks`: `/bin/bash winetricks -q <verbs>` with the bottle's prefix
   - `dllOverride`: merged into `bottle.dllOverrides`
   - `env`: merged into `bottle.environment`
   - `registry`: `wine reg add <key> /v <name> /d <value> /f`
5. The step id (`env:FOO:1`, `dll:xaudio2_7:native,builtin`, …) is appended and
   `bottle.json` is saved. Re-running is a no-op.

A failing step aborts the launch and leaves the bottle unchanged for that step,
so the next run resumes from the failure instead of replaying everything.

## Runtime installation

1. Reuse a cached archive only if its SHA-256 matches the pinned catalog value.
2. Otherwise download to `<archive>.part` with progress, verify, then move.
3. `tar -xJf` into `runtimes/.staging-*`.
4. If the archive contains a single `.app`, move it under
   `runtimes/<id>/`; otherwise move the tree.
5. Locate the loader (`Contents/Resources/wine/bin/wine`, `bin/wine`, or a
   bounded search for GPTK/CrossOver layouts).
6. Run `wine --version` as a probe. This also reveals a missing Rosetta before
   the user's first game.
7. Write `runtime.json`.

Nothing is installed system-wide and no sudo is required.

## Store bottles

A store bottle is an ordinary `Bottle` with `store` set (currently `.steam`)
and a launcher such as `C:\Program Files (x86)\Steam\Steam.exe` instead of a
game executable. It is excluded from the game library and shown in the Stores
tab. The rationale is simple: the macOS store client cannot download Windows
builds, while the Windows client inside a bottle sees a Windows PC and does
everything itself.

`StoreManager.install` runs:

1. Create a store bottle (executable validation skipped; it does not exist yet)
   and boot its prefix.
2. Download the vendor installer to `cache/stores/<kind>/` and run it silently
   (`/S` for Steam's NSIS installer, `msiexec /i … /quiet` for MSI stores).
3. Steam only installs a bootstrap; its first launch downloads the real client
   (~2 GB). Sommelier waits for **`package/steam_client_win32.installed`**,
   not the visible window: the client can paint its UI before the update is
   committed, and killing it in that window corrupts the install.
4. Shut Steam down gracefully and patch it (below). A bootstrap-only directory
   from an interrupted run is detected (`isCompleteSteamInstall`) and moved
   aside before reinstalling. Store installs write a persistent log under
   `logs/store-install-<store>/`, and the first-run wait aborts after four
   minutes without updater log progress instead of hanging for 15.
5. Store the launcher path and mark the bottle ready.

### The Steam CEF shim

Steam 2026 uses CEF 126. Under Wine it either paints a hidden/black window or
loses its UI because the out-of-process NetworkService trips a winsock/TLS bug.
The fix is to make the web helper run as a single, software-rendered process:

```
steamwebhelper.exe  (67 KB shim)  →  steamwebhelper_real.exe --disable-gpu --single-process …
```

`prepareSteam` (run before every store launch) is idempotent:

- For each 64-bit `bin/cef/cef.*` directory, preserve Valve's binary as
  `steamwebhelper_real.exe` and install the shim as `steamwebhelper.exe`.
- Patch the size entry for that helper in
  `package/steam_client_win32.installed`. Steam verifies installed sizes at
  startup; without this it "repairs" the 67 KB shim and throws it away.
- Write `steam.cfg` with `BootStrapperInhibitAll=enable` so the bootstrapper
  does not re-extract the helper. If the manifest could not be patched, remove
  the lock instead so Steam can repair itself rather than refusing to start.

The shim is MIT, built from `Resources/steam/steamwebhelper-wrapper.c`
(adapted from notpop/steam-on-m1-wine), and its SHA-256 is pinned in
`StoreManager.steamWrapperSHA256`. It contains no Valve code.

### Games and launches

`installedGames` reads `steamapps/appmanifest_*.acf` inside the prefix (VDF
pairs), skips redistributables, and reports whether `common/<installdir>`
exists. Playing a game runs `Steam.exe -applaunch <appid>`: Steam stays the
owner of DRM, updates, DLC and the Steam API, so Sommelier does not need to
find or guess the game's executable.

For Direct3D 11.1 titles (Unity 6), the optional **Metal Engine** installs a
pinned Wine 10.0 (Sikarugir) runtime plus the DXMT overlay under
`runtimes/highball-r30/{engine,frameworks,renderers}`. The `dxmt` renderer sets
`WINEDLLPATH_PREPEND` to the overlay and the engine's frameworks, and the
patched Wine loads DXMT instead of WineD3D. The same Steam prefix is reused, so
the store client and game installs do not move. This path was verified with
R.E.P.O. under Steam (feature level 11_1, Steamworks initialized).

The Library is a compact icon list. Selecting a Steam game loads its public
`appdetails` payload (description, genres, release date, developer, screenshots)
and shows a vertical cover with a compatibility verdict and a Mac-specific
starting recommendation. Artwork comes from Steam's CDN (`logo.png` for the
icon, `library_600x900_2x.jpg` for the cover); responses are cached under
`cache/storefront/`. The recommendation only chooses a renderer and advises
resolution/quality/fullscreen — in-game quality is not patched per engine.

The app opens on a **Catalog** of provenance-labelled tested games. The catalog
is deliberately small; community entries link to the CC0 Highball database, and
only R.E.P.O. is marked verified by Sommelier. A single “Set Up Everything”
flow chains the Wine runtime, Steam install and Metal Engine install, then opens
Steam; per-game Play starts Steam from Sommelier so the microphone permission
applies. Doctor checks carry concrete `DoctorFix` actions (install/repair
runtime, Steam, engine, prefix, DXVK; remove invalid profile files). Recipes are
an internal compatibility mechanism and are no longer exposed in navigation or
forms.

`launchUI` appends `steam://open/main` on every Steam launch, which reopens the
main window even when the client is already running in the Windows tray;
`restartUI` quits the client first for the rare case where the window is stuck.
`installedGames` is rescanned when the Stores tab appears and when the app
becomes active, so games downloaded in Steam show up without a restart.

This design deliberately does **not** use undocumented store APIs, does not
store credentials, and does not bypass DRM. The Windows client is the official
one, signed in by the user.

## Self-updates

Updates are deliberately dependency-free (no Sparkle) and use GitHub Releases as
the feed:

1. **Check**: `GET https://api.github.com/repos/<repo>/releases/latest`, parsed
   by `ReleaseParser`. The tag is compared with the bundle version using a
   numeric semantic comparison; prereleases sort below the final release. The
   repository is baked into `Info.plist` at build time and can be overridden
   with `SOMMELIER_UPDATE_REPOSITORY` / `SOMMELIER_UPDATE_API` for testing.
2. **Download**: the `.zip` asset (preferring `macos-arm64`) is downloaded with
   progress to `~/Library/Application Support/Sommelier/updates/<version>/`
   and its SHA-256 is compared with the `digest` published by GitHub for that
   asset. A release without a digest is rejected.
3. **Stage**: `ditto -x -k` unpacks it; the bundle must have
   `CFBundleIdentifier == com.sommelier.app`, the expected version, and an
   executable.
4. **Install**: a generated bash helper waits for the app PID to exit, moves the
   current bundle to `.old`, `ditto`s the staged bundle into place, clears
   quarantine, re-signs ad-hoc, relaunches, and removes the backup. The app must
   live somewhere writable (`~/Applications` by default); translocated or
   read-only locations are rejected with instructions.
5. **UI**: the app checks once a day, posts a notification/Dock badge when an
   update exists, downloads automatically (toggleable), and shows a banner with
   **Restart & Update**. Installation is never silent: the user restarts.

Trust model: HTTPS to GitHub plus the release asset SHA-256. Builds are ad-hoc
signed, not notarized, so Gatekeeper is bypassed explicitly by the installer
(`xattr -dr com.apple.quarantine`). A future notarized release pipeline would
allow normal Gatekeeper verification and a stable Team ID.

## Process and log handling

`ProcessRunner` merges stdout/stderr into one pipe, reads it on a background
queue, and keeps a byte buffer plus an optional streaming handler. Timeouts
send SIGTERM and then SIGKILL five seconds later. `GameLog` appends with a lock
and never throws into the game path; logging failures are ignored by design.

## Testing

XCTest needs a full Xcode installation; Sommelier is built with the Command Line
Tools. `sommelier-tests` is therefore a plain executable with a tiny assertion
harness (124 checks): hashing, parsing, recipe validation/override, bottle CRUD,
runtime discovery, environment composition, DXVK detection, executable ranking,
logs and Doctor. It runs offline and in CI:

```bash
swift run sommelier-tests
```

The integration path (real Wine, prefix boot, process launch) is covered
manually by `sommelier selftest`, because it needs a 226 MB runtime.

## Packaging

`scripts/build-app.sh` builds all products, copies the GUI binary, CLI, Info.plist,
icon and recipes into `dist/Sommelier.app`, ad-hoc signs it, and zips it.
`scripts/make-icon.swift` regenerates the icon with AppKit drawing.

The GUI uses `@StateObject` view models instead of `@State` because the SwiftUI
`State` macro's compiler plugin only ships with Xcode. This keeps the project
buildable with the free Command Line Tools.

## Security posture

- No network calls except: pinned runtime archives, GitHub's release API,
  DXVK, and the pinned winetricks script.
- Every downloaded archive is verified against a SHA-256 compiled into the app.
- No telemetry, analytics, accounts, or auto-update channel.
- Trust boundary: a Wine runtime is executable code. Users can also register
  local GPTK/CrossOver installations, which are trusted as-is.
- The app never asks for admin rights.

## Known architectural debt

- x86-64 Wine depends on Rosetta; an arm64 Wine + FEX backend is required for
  the post-Rosetta era.
- Steam support is read-only scanning, not bottle provisioning.
- The GUI has no automated UI test; the snapshot helper used during development
  could not rasterize `NavigationSplitView`.
- The runtime catalog is compiled in; refreshing it requires a release. A signed
  remote catalog is the obvious next step.
- Store support is Steam-first. Epic/GOG/Amazon need per-launcher work and will
  reuse the same bottle + installer + CEF-shim pattern.
- The CEF shim depends on Steam's current binary layout (`bin/cef/cef.*`,
  `steamwebhelper.exe`). A major Steam client change can break it; `store repair`
  is the recovery path.

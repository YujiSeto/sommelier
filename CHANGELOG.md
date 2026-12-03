# Changelog

All notable changes to Sommelier are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/).

## [0.6.4] — 2026-12-03

### Changed

- The app sidebar no longer prints `yujiseto.github.io/en`; **Developed by
  YujiSeto** is now the clickable name only.
- Added a **Sommelier website** link in the sidebar and a Help menu with
  **Sommelier Website** and **Developed by YujiSeto**.
- The social card keeps only the Sommelier URL, with the author credit as a
  name.
- 124 offline tests.

## [0.6.3] — 2026-12-03

### Fixed

- **Closing Sommelier now closes Steam.** The last window closes the app, and
  termination synchronously runs `wineserver -k` for the Steam/Wine bottle (and
  any running game bottle) before the app exits. The Wine Steam process no
  longer survives in the Dock after Sommelier is gone.
- 124 offline tests.

## [0.6.2] — 2026-11-28

### Changed

- **One catalog, one verdict: “Works with DXMT.”** Removed the VERIFIED /
  COMMUNITY badges, source labels and test-report wording from the app and the
  website. The catalog is now a short list of games known to run through the
  Metal Engine, with the settings that matter.
- Rewrote the Palworld entry as a normal compatibility note (no “your report”
  or test caveats).
- Added **“Developed by YujiSeto”** with <https://yujiseto.github.io/en/> to the
  app sidebar, the website footer, README and the social card.
- Updated README, catalog, architecture, troubleshooting and website docs.
- 124 offline tests.

## [0.6.1] — 2026-11-28

### Fixed

- The Library list used Steam's **wordmark logo** instead of the game's square
  client icon. It now reads the 32×32 client icon Steam caches at
  `Steam/appcache/librarycache/<appid>/<hash>.jpg`, with the wordmark only as a
  fallback when Steam has not cached an icon.
- 124 offline tests.

## [0.6.0] — 2026-11-28

### Added

- **Steam storefront artwork and details in the Library.** The list is a compact
  icon + name; the right pane shows the vertical cover, screenshots,
  description, developer/publisher, release date, genres and Steam appid, pulled
  from Steam's public `appdetails` endpoint and cached under
  `cache/storefront/`.
- **Compatibility verdict in the detail pane**: VERIFIED (R.E.P.O.), COMMUNITY
  (including Palworld, from your report) or UNTESTED, plus the active engine.
- **Recommended for this Mac** card: uses the chip, memory and logical display
  size to suggest resolution, quality and fullscreen, with a Copy settings
  button. Sommelier selects the DXMT engine; resolution/quality remain in the
  game's graphics menu.
- Palworld (appid 1623730) in the catalog as a community/user report.
- 124 offline tests.

## [0.5.1] — 2026-11-28

### Fixed

- **Installed Steam games now appear in the Library.** The Library previously
  listed only Sommelier's own game bottles, so a Steam-only library looked
  empty. It now has a **Steam** section with every installed Steam title and a
  Play button, plus the Sommelier bottles section. The sidebar count includes
  both.
- 119 offline tests.

## [0.5.0] — 2026-11-28

### Added

- **Catalog** tab with a small, provenance-labelled tested-games list:
  R.E.P.O. (verified here), plus community-tested Lethal Company, Among Us,
  Hades II, Balatro and Vampire Survivors from the CC0 Highball database.
- **One-button “Set Up Everything”**: installs the Wine runtime, the Windows
  Steam client and the Metal Engine (DXMT) in one sequence, then opens Steam.
  Steam sign-in is the only manual step.
- **Doctor fixes**: red items now carry a Fix button (install Wine/Steam/Metal
  Engine, repair Steam, repair a prefix, install DXVK, remove invalid profile
  files) and a **Fix All** action.
- **Recipes are gone from the UI.** Compatibility is applied automatically;
  users never have to pick or understand a recipe. The Add Game form and bottle
  detail show “Automatic” instead.

### Changed

- Sommelier opens on **Catalog** by default, so a new user sees the setup button
  and tested games first.
- 119 offline tests.

## [0.4.1] — 2026-11-28

### Fixed

- **Microphone permission.** The app now declares
  `NSMicrophoneUsageDescription`/`NSAudioCaptureUsageDescription` and shows an
  **Allow Microphone** button in Stores. macOS can grant Sommelier access, which
  its Wine child processes inherit; without the usage key voice chat could never
  receive audio.
- **Guidance for fullscreen and voice chat.** The Steam card explains that
  R.E.P.O. must be set to Fullscreen/native 1800×1169 in its own Display
  settings, and to enable Voice Chat after restarting Steam.
- 114 offline tests.

## [0.4.0] — 2026-11-28

### Added

- **Metal Engine (DXMT)** for games that need Direct3D 11 feature level 11_1
  (Unity 6 titles such as R.E.P.O.). It is a one-time ~280 MB download of the
  pinned Wine 10.0 (Sikarugir) + DXMT r30 engine, installed under
  `runtimes/highball-r30`; it reuses the existing Steam bottle, so there is no
  second Steam and no second game install.
- A **Graphics engine** card in Stores: install, switch the Steam bottle to
  DXMT, progress and errors, and a Restart Steam shortcut.
- `sommelier graphics install|status` for the same engine from the CLI.
- The `dxmt` renderer in the bottle model and runner, using the engine's
  `WINEDLLPATH_PREPEND` overlay, frameworks and DXMT `winemetal` layer.

### Verified

- **R.E.P.O.** rendered at 1800×1169 through Steam under Wine 10 + DXMT
  (Steamworks initialized; DXMT reports maximum feature level 11_1).
- The engine was tested against an APFS clone of the real Steam prefix before
  switching the live bottle.
- The one-time installer was exercised end-to-end in a clean Sommelier home.

### Notes

- Steam's "Cloud Out of Date" dialog can appear after switching engines. Choose
  **Play anyway**; saves are local under the bottle and were not changed.
- Engine components are upstream builds: Wine (LGPL-2.1+), DXMT (MIT), MoltenVK
  (Apache-2.0) and the Highball/Sikarugir packaging. See `docs/ENGINE.md`.
- 113 offline tests.

## [0.3.2] — 2026-11-28

### Fixed

- **Steam window can be reopened.** `Open Steam` now launches
  `steam://open/main`, so an already-running client whose window was closed to
  the Windows tray comes back instead of silently doing nothing.
- **Restart Steam** button in the Stores tab quits and relaunches the client —
  the reliable escape hatch if the window is lost.
- **Auto-refresh installed games** when the Stores tab appears or Sommelier
  becomes active again after downloading in Steam.
- 110 offline tests.

## [0.3.1] — 2026-11-28

### Fixed

- **Interrupted Steam installs now self-heal.** If a first run leaves only the
  bootstrap (`Steam.exe` without `clientui`/manifest), `Install Steam` moves the
  partial directory aside and reinstalls instead of reopening the same broken
  updater.
- **Stalled updater detection.** If Steam's bootstrap stops producing log output
  for four minutes (usually a modal error or a second Steam instance), Sommelier
  aborts with an actionable message instead of waiting 15 minutes.
- **Persistent store install logs** in
  `~/Library/Application Support/Sommelier/logs/store-install-<store>/`, and the
  log path is included in the error shown by the app.
- The Stores tab now warns that double-clicking `Steam.exe` in Finder produces a
  macOS "not compatible" error — it is a Windows program and must be opened from
  Sommelier.

### Verified

- Repaired a real 0.3.0 installation that had a bootstrap-only Steam directory:
  clean reinstall, shim in both CEF directories, manifest patched, login window
  rendered at 700×440 with a single-process helper.
- 109 offline tests.

## [0.3.0] — 2026-11-28

### Added

- **GitHub Releases pipeline**: the tag release workflow verifies the tag
  against `CFBundleShortVersionString`, builds the app, versioned zip, stable
  `Sommelier-macos-arm64.zip`, optional DMG, and `SHA256SUMS.txt`.
- **One-line installer** (`scripts/install.sh`): downloads the latest stable
  asset, verifies SHA-256, installs to `~/Applications`, clears quarantine and
  opens the app.
- **In-app updates**: daily GitHub check, update banner, system notification and
  Dock badge, automatic download, SHA-256 verification, staged install,
  "Restart & Update", and a helper that swaps the bundle after the app quits,
  re-signs ad-hoc and relaunches.
- **Doctor → Updates** card with automatic-check/download toggles and a manual
  check; **Sommelier → Check for Updates…** (⇧⌘U).
- `sommelier update check [--json]`, `update download`, `update script`.
- 109 offline tests, including version comparison, release parsing, checksum
  validation, installer script and version/manifest consistency.

### Changed

- HTTP metadata requests use an ephemeral URL session, removing CFNetwork cache
  noise from CLI output.
- Version bumped to 0.3.0.

### Verified

- Local simulated GitHub release: CLI and the running app both checked,
  downloaded, SHA-256-verified and staged the new bundle automatically.
- Self-replacement script tested on disposable app copies: backup, swap,
  ad-hoc re-sign, marker file and signature verified.
- DMG creation is best-effort locally (sandbox); CI builds it when possible.

## [0.2.0] — 2026-11-28

### Added

- **Store bottles**: install the Windows Steam client in one click, let Steam
  download/update games, and launch them from Sommelier via `-applaunch`.
- Steam CEF shim (`Resources/steam`): a 67 KB MIT wrapper that forces
  `--disable-gpu --single-process`, fixing the hidden/black 2026 Steam UI under
  Wine. Checksum-pinned; source and rebuild script included.
- Manifest-size patching plus `steam.cfg` so Steam does not repair the shim
  away; failures leave updates enabled instead of locking Steam out.
- `sommelier store list|install|open|games|play|repair`.
- Stores tab in the app: installation progress, "Open Steam", repair, and a
  list of games Steam installed with Play buttons.
- Store bottles are hidden from the game library and counted separately.

### Changed

- Bottle metadata gains an optional `store` field; bottles written by 0.1.0
  still decode.
- Version bumped to 0.2.0.

### Verified

- Clean Steam install through Sommelier in 47 s (2.4 MB installer + ~2 GB
  client), shim installed in `cef.win7x64`, manifest patched, login window
  renders at 705×440 with `--single-process` and zero `LogonFailure` entries.
- 83 offline tests pass.

### Known limitations

- Signing in and downloading a game through Steam still needs a real account;
  not exercised by this project yet.
- Epic, GOG and Amazon are marked planned, not implemented.
- Steam client updates are pinned; games still update normally.

## [0.1.0] — 2026-11-28

First public, usable slice. Verified on an M5 Pro (24 GB), macOS 27.0.1.

### Added

- Native SwiftUI app: library, bottle detail, add-game sheet (Steam scan or
  manual `.exe`), runtime manager, recipe browser, Doctor, live log viewer.
- `sommelier` CLI with `doctor`, `runtimes`, `recipes`, `scan`, `bottles`,
  `play`/`run`, `dxvk`, `winetricks`, `logs` and `selftest`.
- Pinned, SHA-256-verified Wine 11.21 runtime download (Gcenx build, MoltenVK
  included); `latest` resolves the newest release from GitHub.
- Per-game bottles with isolated Windows prefixes.
- Renderer selection: DXVK (Direct3D 10/11 → Vulkan → MoltenVK → Metal),
  WineD3D fallback, D3DMetal for GPTK runtimes.
- DXVK installation into a bottle; detection and renderer switching.
- Recipe engine with winetricks, DLL override, environment and registry steps;
  steps are idempotent and persisted in `bottle.json`.
- Ten starter recipes (Pizza Tower, ULTRAKILL, Lethal Company, Buckshot
  Roulette, Content Warning, Chained Together, DELTARUNE, plus Unity, GameMaker
  and Unreal engine profiles), all honestly marked `unverified`.
- Steam library scanning with executable ranking and native-macOS detection.
- Doctor checks: macOS, Apple Silicon, Rosetta 2, memory, disk, Metal, runtimes,
  winetricks helpers, GPTK/CrossOver discovery, Rosetta sunset warning.
- Launch logs with command, environment overrides and failure hints.
- Offline test suite (70 checks), GitHub Actions CI and tag-based releases.
- App icon, ad-hoc signing script, `.app` + zip packaging.

### Known limitations

- No full 3D game has been verified by this project yet.
- x86-64 Wine requires Rosetta 2.
- Direct3D 12 requires a user-supplied Game Porting Toolkit runtime.
- Kernel anti-cheat is unsupported.
- Steam integration is read-only: no client provisioning or sign-in.

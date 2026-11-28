# Changelog

All notable changes to Sommelier are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/).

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

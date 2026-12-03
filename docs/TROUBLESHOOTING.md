# Troubleshooting

Start with the two commands that answer most questions:

```bash
sommelier doctor
sommelier logs "<game name>" --tail 150
```

The Doctor catches host problems (Rosetta, Metal, disk, missing runtime). The log
contains the exact command, `WINEDLLOVERRIDES`, and everything Wine printed.

## First launch takes a minute

That is `wineboot -u` creating a ~350 MB prefix (registry, system DLLs, Mono and
Gecko). It happens once per bottle. Later launches start in seconds.

## The game exits immediately

Look at the last 120 lines of the log for `err:module` or `Unhandled exception`.

| Log signature | Meaning | Fix |
| --- | --- | --- |
| `0xc000007b`, `Unhandled exception` | Often a missing Visual C++ runtime | `sommelier winetricks "<game>" vcrun2022` |
| `err:module:import_dll Library MSVCP140.dll` | Missing MSVC runtime | `vcrun2022` (or `vcrun2019` for older games) |
| `err:module:import_dll Library d3dx9_43.dll` | DirectX 9 helper DLLs | `sommelier winetricks "<game>" d3dx9` |
| `err:module:import_dll Library XAudio2_7.dll` | Legacy XAudio | `sommelier winetricks "<game>" xact` |
| `wine: could not load kernel32.dll` | Broken/incomplete runtime | Reinstall the runtime |
| `Failed to initialize graphics` | Renderer problem | Switch to WineD3D, or install DXVK |
| `DXVK: ... failed` / Vulkan errors | DXVK cannot initialise | Renderer → WineD3D, update runtime |
| `Unhandled page fault ... address 0000...` | Null deref, often shader/audio init | Try WineD3D; check the game's own support forums |

You can also install dependencies directly without a recipe:

```bash
sommelier winetricks "My Game" vcrun2022
```

Winetricks needs network access the first time. `cabextract` (via
`brew install cabextract`) helps with some installers; `doctor` warns if it is
missing.

## Black screen but audio plays

Classic Direct3D initialisation failure. In the bottle's **Compatibility** card:

1. Renderer → **WineD3D**. Relaunch.
2. If that works, try **DXVK** again after reinstalling it.
3. For Direct3D 12 titles, only **D3DMetal** (GPTK) is realistic.

## The game runs but is slow

- Lower resolution and disable fullscreen: `sommelier run "Game" -- -windowed -w 1280 -h 720`.
- Turn off shadows, anti-aliasing and post-processing first.
- Shader compilation stutter is normal for the first minutes with DXVK; keep
  `DXVK_ASYNC=1` (the default Sommelier sets).
- 2D indies are usually CPU-bound by translation; close other apps.
- Check Activity Monitor: if `wine64-preloader` is at 100% of one core with low
  GPU use, the game is CPU-limited by Wine, not by your Mac.

## "DXVK is not installed" but I installed it

The DLLs live in the **bottle's** prefix, not system-wide. Verify:

```bash
ls ~/Library/Application\ Support/Sommelier/bottles/*/prefix/drive_c/windows/system32/d3d11.dll
```

If the prefix was deleted while `bottle.json` kept the component marker, run
`sommelier dxvk install "<game>"` again.

## Multiplayer / Steam sign-in fails

Games that use the Steam API need a **Windows** Steam client running inside the
same prefix. Sommelier does not automate that yet. Outline:

1. Create a bottle with the game.
2. Download the Windows Steam installer.
3. `sommelier run` it with the bottle's Wine (or install Steam into the prefix
   manually), sign in, then launch the game through that Steam.

Anti-cheat games (EAC, BattlEye) will still refuse to run.

## Rosetta errors

If `sommelier doctor` says Rosetta is missing:

```bash
softwareupdate --install-rosetta --agree-to-license
```

On macOS versions where Apple has already restricted Rosetta, x86-64 Wine may
stop working entirely. An arm64 Wine + FEX backend is on the roadmap.

## Checksum mismatch

Sommelier refuses to unpack an archive that does not match the pinned SHA-256.
Delete the cached file and retry:

```bash
rm -rf ~/Library/Application\ Support/Sommelier/cache/*.tar.xz*
sommelier runtimes install latest
```

If it persists, the upstream release changed; file an issue with the runtime id.

## A bottle is wedged

Kill every Windows process in it:

Stop the game from the app's Stop button, or kill the bottle's processes:

```bash
pkill -f "bottles/<bottle-id>"
```

The reliable reset is to delete the bottle (game files are untouched) and create
it again:

```bash
sommelier bottles delete "Game" --yes
```

## Steam (Stores tab)

**The Steam window disappeared and Open Steam does nothing.** Steam keeps
running in the Windows tray after its window is closed. `Open Steam` now uses
`steam://open/main` to bring it back. If that still fails, press **Restart
Steam** in the Stores tab (this quits Steam and starts it again; an in-progress
game or download will be interrupted and resumed).

**What is a recipe? Do I need to choose one?** No. Recipes are Sommelier's
internal per-game compatibility settings (DLL overrides, components, Windows
tweaks). The app applies them automatically; the Recipes tab was removed in
0.5.0 so you never have to manage them.

**Steam stays in the Dock after quitting Sommelier.** 0.6.3 closes the Wine
Steam bottle when the last Sommelier window closes or the app quits. Update to
0.6.3 or newer. If it still happens, quit Sommelier and check Activity Monitor
for a Wine/Steam process left by an older version.

**Microphone/voice chat does not work.** Open **Stores → Allow Microphone** and
grant Sommelier in the macOS prompt. Then press **Restart Steam** in Sommelier
(not from a terminal) so the game is a child of the permission-holding app. In
R.E.P.O. enable Voice Chat and select the microphone; Steam's own **Settings →
Voice** has a microphone test. If Sommelier is not listed, open **System
Settings → Privacy & Security → Microphone** and enable it.

**A game opens windowed or at a low resolution.** Set the game's own Display
Mode to **Fullscreen** and its resolution to the Mac's logical native size
(R.E.P.O.: 1800×1169) rather than a windowed preset. `Alt+Enter`/`F11` often
toggles fullscreen. As a fallback, Steam launch options can force Unity:
`-screen-fullscreen 1 -screen-width 1800 -screen-height 1169`.

**A Unity game says "Failed to initialize graphics" / "DirectX 11".** Unity 6
titles can require Direct3D 11 feature level 11_1, which DXVK cannot provide on
MoltenVK. Open **Stores → Graphics engine → Install Metal Engine** (one-time
~280 MB), let it switch the Steam bottle to DXMT, restart Steam, then launch the
game. R.E.P.O. runs with this engine.

**Steam shows "Cloud Out of Date" after switching engines.** Choose **Play
anyway**. The saves are local in the bottle and the engine switch does not touch
them; Steam only cannot upload the newest save yet.

**The Metal engine download fails or is interrupted.** Run
`sommelier graphics install` again; downloads are checksum-verified and resume
from the cached components. The engine lives at
`~/Library/Application Support/Sommelier/runtimes/highball-r30`.

**"Steam is not compatible" after install.** Do not double-click `Steam.exe` in
Finder: it is a Windows program and macOS will refuse it. Open Sommelier →
**Stores → Open Steam**. If the *install* stopped early, 0.3.1 detects the
bootstrap-only directory and reinstalls automatically; on 0.3.0, remove the
incomplete Steam folder (or reinstall from scratch) and run Install Steam again.

**Steam opens no window, or a 1×1/black window.** The CEF shim is missing or
Steam overwrote it. Run:

```bash
sommelier store repair steam
sommelier store open steam
```

Then check that the helper is single-process:

```bash
ps aux | grep steamwebhelper | grep single-process
```

You should see one `steamwebhelper_real.exe ... --disable-gpu --single-process`.

**Startup log says "Suppressing Steam update" and nothing starts.** Steam wants
to repair its helper but updates are pinned. `store repair steam` re-patches the
manifest; if it cannot, remove the lock and let Steam repair:

```bash
find ~/Library/Application\ Support/Sommelier/bottles -path "*Steam/steam.cfg" -delete
sommelier store open steam
```

Then let Steam finish updating and run `sommelier store repair steam`.

**Sign-in fails / "No Connection".** The single-process shim is what fixes
Wine's winsock/TLS path for CEF. Confirm the shim is active (`store repair
steam`) and that the Mac itself has network access. Sommelier never sees or
stores the password; type it into Steam's window.

**Games installed in Steam do not appear.** Press the refresh button in the
Stores tab (or `sommelier store games steam`). Steam writes an app manifest only
after a download completes. If the game is installed but missing, check that it
was installed into this bottle's default library.

**Updating the Steam client.** Remove `steam.cfg`, open Steam once and let it
update, then `sommelier store repair steam`. Game updates are unaffected and
keep working through Steam.

**Epic / GOG / Amazon.** Not implemented yet: they are marked *planned* in the
Stores tab. GOG games are DRM-free and can already be installed from their
offline installers with `sommelier play --exe`.

## Updates

**No update banner appears.** The app checks at most once a day. Run
**Sommelier → Check for Updates…** (⇧⌘U) or:

```bash
sommelier update check
```

A 404 means no full release exists yet (drafts and prereleases are ignored). If
you changed the repository, confirm `SommelierGitHubRepository` in
`Sommelier.app/Contents/Info.plist` is `YujiSeto/sommelier`.

**"No write access" / the app does not replace itself.** Self-update needs a
writable install location. Move Sommelier to `~/Applications` (the one-line
installer does this) and try again. Apps run from a translocated Downloads
folder cannot update themselves.

**The update downloads but nothing changes.** Read the install log:

```bash
cat ~/Library/Application\ Support/Sommelier/updates/install.log
```

You can regenerate the helper with `sommelier update script`; it swaps the
bundle only after the app has exited.

**Checksum mismatch.** The downloaded zip does not match the release digest.
Retry; if it persists, download the zip manually from the releases page. The
updater deliberately refuses an unverified bundle.

**No notification, only the banner.** Notifications may be unavailable for
ad-hoc signed builds. The in-app banner and Dock badge are the reliable paths.

**One-line installer fails.** It needs a release with
`Sommelier-macos-arm64.zip` and `SHA256SUMS.txt`. Check the
[latest release](https://github.com/YujiSeto/sommelier/releases/latest), then
install the zip manually.

## Collect a useful bug report

Please include:

1. Chip and macOS version (`sommelier doctor` output).
2. Runtime id (`sommelier runtimes list`).
3. The bottle metadata: `sommelier bottles show "<game>" --json`.
4. The full log file, not a screenshot: `sommelier logs "<game>" --tail 400`.
5. The game's Steam app id, if any.

Remove any personal paths from logs if you are not comfortable sharing them;
they are local to your Mac.

# Recipes

A recipe is a small JSON file that records how one Windows game (or one engine
family) needs to be set up under Wine. Sommelier applies the steps to a bottle's
prefix and saves them in `bottle.json`, so a fix is applied exactly once.

Recipes are the part of Sommelier meant to be shared: send a file to a friend,
open a pull request, or drop it in your user folder to override a bundled recipe.

## Status values

| Status | Meaning |
| --- | --- |
| `verified` | The author played it end-to-end on Apple Silicon with this runtime. |
| `playable` | Runs and is playable, with known cosmetic or performance issues. |
| `launchable` | Starts and reaches the menu, but gameplay is not usable yet. |
| `broken` | Known not to run with the current stack. |
| `unverified` | Suggested steps, not confirmed on Apple Silicon. |

**Do not mark a recipe `verified` unless you actually played it.** Most of the
initial set is `unverified` on purpose; that is an invitation, not a claim.

## Bundled recipes vs engine profiles

Per-game recipes use the game title and `steamAppID` for automatic matching.
Files such as `unity-dx11` or `gamemaker-gms2` are engine starting points: they
are selected manually from the app or with `--recipe`, and are not auto-matched.

## Step types

```json
{ "type": "winetricks", "verbs": ["vcrun2022"] }
{ "type": "dllOverride", "name": "xaudio2_7", "value": "native,builtin" }
{ "type": "env", "name": "DXVK_ASYNC", "value": "1" }
{ "type": "registry", "key": "HKEY_CURRENT_USER\\Software\\Wine", "name": "Foo", "value": "bar" }
```

Winetricks steps are run with the pinned winetricks release and the bottle's own
Wine. They need network access the first time and can take minutes.

## What to test before submitting

1. `sommelier doctor` is green.
2. `sommelier play --exe /path/to/game.exe --name "Game"` reaches the main menu.
3. Play for at least ten minutes: audio, input, save/load, window resize.
4. `sommelier logs <bottle> --tail 120` has no repeated `err:` lines.
5. Record the result in `testedOn` with your chip, macOS version and runtime id.

```json
"testedOn": [
  {
    "chip": "M5 Pro",
    "macOS": "27.0",
    "runtime": "gcenx-wine-devel-11.21",
    "result": "playable",
    "date": "2026-11-28",
    "notes": "60 fps at 1440x900, minor shader stutter in the first area."
  }
]
```

## Validate

```bash
sommelier recipes validate Resources/recipes/*.json
```

The schema lives in `Resources/schema/recipe.schema.json`.

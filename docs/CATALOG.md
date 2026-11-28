# Tested-game catalog

Sommelier ships a deliberately small catalog. Every entry carries provenance:

- **Verified** — tested on this Mac by the Sommelier project. R.E.P.O.
  (Steam appid 3241660) is currently the only verified entry: it was rendered at
  1800×1169 through Steam with DXMT, with Steamworks initialized.
- **Community** — reported through the [CC0 Highball compatibility
  database](https://github.com/gauthierpiarrette/highball-db). These are not
  long-session guarantees by Sommelier. Current entries: Lethal Company, Among
  Us, Hades II, Balatro and Vampire Survivors, all on the DXMT engine.

All catalog entries currently require the Metal Engine (Wine 10 + DXMT). The
catalog is intentionally not inflated with untested AAA titles. New entries are
added only with a report and a renderer verdict.

The “Set Up Everything” button installs the Wine runtime, Steam and the Metal
Engine in one sequence. Pressing Play in the catalog starts Steam from Sommelier
so the app's microphone permission applies to the game. Games themselves are
still purchased and downloaded in Steam.

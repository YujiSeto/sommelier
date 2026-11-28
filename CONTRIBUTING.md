# Contributing to Sommelier

Thanks for helping. The most valuable contribution is not code: it is a **tested
game recipe** with an honest status. Second most valuable: a precise bug report
with a log.

## Ways to help

- **Test a game** and add or correct its recipe (`Resources/recipes/`).
- **Report a host problem** (Rosetta, Metal, download failures) with
  `sommelier doctor` output.
- **Improve a recipe** you already use: add the exact winetricks verb, DLL
  override or launch argument that made it work.
- **Test a store**: try Steam sign-in and a game install, and report the log.
  Epic/GOG/Amazon launcher research is especially useful.
- **Code**: Swift in `Sources/`, docs in `docs/`. No third-party dependencies
  please; the project builds offline and with the Command Line Tools alone.

## Set up

```bash
git clone <repository-url>
cd sommelier
make build      # debug binaries
make test       # 70 offline checks
make app        # dist/Sommelier.app + zip
```

Requirements: macOS 14+, Swift 6 toolchain (Command Line Tools are enough), no
Xcode project. If you have Xcode, everything still works.

## Code guidelines

- Swift 5 language mode, no external packages.
- Keep `SommelierKit` free of SwiftUI. The app owns presentation; the kit owns
  Wine, files and processes.
- Every user-visible failure should be a `SommelierError` case with a message
  that tells the user what to do next.
- New on-disk state needs a test in `Sources/SommelierTests/main.swift`, using
  `SOMMELIER_HOME` so it never touches a real cellar.
- Do not add background daemons, privileged helpers or telemetry.
- Avoid `@State` in views: it requires Xcode's SwiftUI macro plugin. Use
  `@StateObject` view models (see `AddGameView`).

Before opening a pull request:

```bash
make test
make recipes
make app         # must assemble without warnings you introduced
```

## Recipe contributions

Read [`Resources/recipes/README.md`](../Resources/recipes/README.md) first.

A recipe PR should include:

- [ ] A stable lowercase `id`, and `steamAppID` when the game is on Steam.
- [ ] Every step justified: does this game actually need `vcrun2022`? If unsure,
      leave the step out and explain in `notes`.
- [ ] `status` that matches reality: `unverified` until you have played it.
- [ ] `testedOn` with your chip, macOS version, runtime id and result.
- [ ] A `sources` link (Steam page, ProtonDB, the game's own support thread).
- [ ] At least ten minutes of gameplay tested: menu, audio, input, save/load.

Do not mark a recipe `verified` based on "it launched" or on someone else's
report.

## Bug reports

Include:

1. `sommelier doctor --json`
2. `sommelier bottles show "<game>" --json`
3. The newest log: `sommelier logs "<game>" --tail 400`
4. What you expected, what happened, and whether the same game works in
   CrossOver/Whisky (that is useful signal).

If the log contains personal paths you would rather not publish, redact the
username; keep the rest.

## Releasing

1. Bump the version in **both** `packaging/Info.plist` and
   `Sources/SommelierKit/Updater.swift` (`SommelierVersion.current`); the test
   suite fails if they disagree.
2. Run `make test` and `make app`.
3. Commit, then tag and push:

   ```bash
   git tag v0.3.0
   git push origin main v0.3.0
   ```

4. The `Release` workflow verifies the tag, builds the app/zip/DMG and checksums,
   and publishes the GitHub release. The one-line installer always picks up the
   latest release.

Do not tag a version you have not tested locally. Update notes should call out
Wine/Steam compatibility changes and any new recipes.

## Pull requests

- One topic per PR.
- Explain *why*, not just *what*; include the failing log snippet for bug fixes.
- Update `README.md` / `docs/` when behaviour or commands change.
- The maintainer may ask for a log or a recipe test report before merging.

## Scope and legal

- No game binaries, no Steam/Epic/GOG client redistribution, no Wine/GPTK/
  CrossOver redistribution, no DRM or anti-cheat circumvention.
- Store bottles use the official clients, signed in by the user. Do not add
  credential storage, token extraction or download-API workarounds.
- Recipes describe configuration only; they must not ship proprietary DLLs.
- Be kind. Technical disagreement is fine; dismissing someone's game report is
  not.

# Steam CEF shim

`steamwebhelper.exe` is a tiny Windows wrapper around Steam's own
`steamwebhelper_real.exe`. It prepends two Chromium flags:

```
--disable-gpu --single-process
```

Without them, Steam's CEF 126 UI paints a hidden/black window under Wine
(and its out-of-process NetworkService hits a Wine winsock/TLS bug). With
them, the 2026 Steam client renders and signs in inside a normal Wine
bottle.

## Provenance

- Source: `steamwebhelper-wrapper.c`, adapted from
  [notpop/steam-on-m1-wine](https://github.com/notpop/steam-on-m1-wine)
  (MIT). We only adjusted the header/build notes.
- Binary: built from that source by the Sommelier maintainers with
  llvm-mingw (x86-64, UCRT). SHA-256 is pinned in
  `StoreManager.steamWrapperSHA256` and checked at runtime.
- The wrapper never bundles Valve code: at install time it renames Valve's
  own helper to `steamwebhelper_real.exe` and forwards to it.

Rebuild:

```bash
scripts/build-steam-wrapper.sh
```

Then update `steamWrapperSHA256` in `Sources/SommelierKit/StoreManager.swift`.

## Why the manifest patch exists

Steam verifies installed file sizes at startup. The shim is ~67 KB while
Valve's helper is ~7 MB, so Steam would "repair" the shim on every launch.
Sommelier updates Steam's local `package/steam_client_win32.installed`
size entry for the 64-bit helper and pins the client with `steam.cfg`
(`BootStrapperInhibitAll=enable`). If the manifest cannot be patched, the
lock is removed so Steam can repair itself instead of refusing to start.

Steam's own client updates are therefore paused. Games still update
normally through Steam. To update the Steam client, remove `steam.cfg`,
launch Steam once, then run `sommelier store repair steam`.

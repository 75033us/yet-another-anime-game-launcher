# winemac.drv neutral-icon patch

A tiny source patch to Wine's Mac driver (`dlls/winemac.drv/window.c`, `set_app_icon()`), so the
game window's Dock and Cmd-Tab icon can be a neutral image instead of the Windows exe's icon.

- With the environment variable `YAAGL_APP_ICON` set to a readable `.png` or `.icns` path, that image
  becomes the application icon. Anything else (unset, empty, unreadable file) behaves exactly as before.
- `WINEDEBUG=+macdrv` logs `using YAAGL_APP_ICON "<path>"` when the override is used.
- No other change. The patch is in `0001-winemac-YAAGL_APP_ICON-neutral-app-icon.patch`.

## Newer upstream Wine

[`11.23/`](11.23/README.md) holds patches and a build script for upstream `wine-11.23`. It builds the
whole tree (with Homebrew `mingw-w64`) and runs console programs, but it is not usable for the game.
Changing `build.sh` alone is **not** enough to use 11.23 (x86_64 libraries, more patches, packaging,
a launcher distro entry and a prefix wipe are involved); the full list is in that README. Everything
below is about the 11.0 based driver that is installed.

## Source it applies to

CodeWeavers CrossOver 26.1.0 source (Wine 11.0 base), public LGPL tarball:
`https://media.codeweavers.com/pub/crossover/source/crossover-sources-26.1.0.tar.gz`
(sha256 `e4ec87d5821a009dd1f1d2e36ffe2e24b8fcbae9516375ea42f95a16928ab8fa`).

This is what the yaagl `11.0-1-crossover-signed-experimental` Wine distro was built from, as far as
could be verified: an unpatched build of this tree has the same exported symbols as the shipped
`winemac.so` (`___wine_unix_call_funcs`, `___wine_unix_call_wow64_funcs`, `_macdrv_functions`) and
almost the same code size. riverfog7's DXMT export patch (0014) is not needed and must not be applied:
CrossOver 26.1.0 already exports `macdrv_functions` from `d3dmetal.c`.

The CrossOver source and any built binary are NOT committed here (LGPL source stays at CodeWeavers;
a binary would be a redistribution). `build.sh` downloads and verifies the tarball itself.

## Build (local, Apple Silicon Mac, x86_64 output)

```
brew install bison          # Apple's bison 2.3 is too old; nothing else is needed
WORKDIR=/tmp/winemac-build bash wine-patches/build.sh
```

Result: `$WORKDIR/out/winemac.so` (x86_64, debug info stripped, ad-hoc signed like the shipped one).
It builds only `winemac.so` (plus link stubs `ntdll.so` and `win32u.so` in the build tree), no full
Wine, no mingw. A few minutes.

## Install into a Wine folder (manual, with backup)

Run only after you decide to. Quit the launcher, the game and any wine process first.
The file is the same in both places on this Mac (sha256 `61ab4fab...01e0` for the original).

```
W="$HOME/Games/Genshin-package/yaagl-support/wine/lib/wine/x86_64-unix"
B="$HOME/Games/Genshin-package/neutral-icon-backup-20261202"
cp -p "$W/winemac.so" "$B/winemac.so.orig-61ab4fab"        # backup first
cp /tmp/winemac-build/out/winemac.so "$W/winemac.so"      # install (your $WORKDIR/out/winemac.so)
codesign --verify "$W/winemac.so"
```

Same for `"$HOME/Library/Application Support/Yaagl OS/wine/lib/wine/x86_64-unix/winemac.so"` if that
copy is the one the launcher runs.

Undo: `cp -p "$B/winemac.so.orig-61ab4fab" "$W/winemac.so"`.

The launcher sets `YAAGL_APP_ICON` to its `sidecar/icons/GameWindowIconF.png` (`src/wine/wine.ts`);
without that variable the patched driver behaves like the stock one.

## Put back after a distribution install (automatic)

A distribution install deletes `wine/` and unpacks a fresh download. After unpacking, the launcher
copies the patched driver back in (`src/wine/neutral-driver.ts`), only when all of these hold:

- the distribution is `11.0-1-crossover-signed-experimental`
- the unpacked `lib/wine/x86_64-unix/winemac.so` has sha256
  `61ab4fabe3beb557f87e806224dd3e84ead33a1c8b096b29e930cb7513e601e0`
- the stored copy, `neutral-driver/winemac.so` in the launcher data folder (for the OS build
  `~/Library/Application Support/Yaagl OS/neutral-driver/winemac.so`), has sha256
  `912ea8e542f96d10c36a97597a0e622632d14adc7dde1a195cb3ba1125d3993b`

Otherwise, or on any error, the stock driver stays, the install goes on, and one line starting
`neutral driver:` in `neutralinojs.log` says why (nothing is logged for other distributions).

The stored copy is placed by hand; the build does not ship it. The launcher's Uninstall button
removes it together with the whole data folder. A rebuilt driver is not expected to have the same
hash: after a rebuild (or a new upstream stock file) update the hashes in `neutral-driver.ts`,
rebuild the app and replace the stored copy.

## Test results (2026-12-02, on a copy of the Wine folder, temporary prefix, notepad.exe)

- Unpatched shipped `winemac.so`, patched build without the variable, patched build with a bad path:
  same icon (the exe icon path, 256x256 as read back from `NSApp`).
- Patched build with `YAAGL_APP_ICON=...NeutralTile.png`: `NSApp.applicationIconImage` became the
  1024x1024 tile; with an `.icns` file it became the 512x512 icns image.
- Test-only readback used a temporary debug print that is not part of this patch. Dock rendering
  itself was not looked at (no screen capture permission), and the real game was never launched.

## Risks

- CrossOver and Wine source is LGPL. Do not commit the tarball or a built binary.
- The change runs inside the game's process like any Wine driver code. Anti-cheat behavior is unknown
  and untested with the real game. The game files are untouched.
- A distribution install replaces `wine/` (and installing a different non-D3DMetal distro wipes the
  prefix). Only the case described above gets the patched driver back by itself; a manual swap into
  any other Wine must be redone. Never switch distro to "apply" this.

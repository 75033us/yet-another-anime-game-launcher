# Upstream Wine 11.23 for Yaagl: patches and partial build

**State: not a runnable Wine.** `build.sh` builds the macOS side of `wine-11.23` (wineserver, the
loader and the `*.so` modules) with the patches here. The Windows (PE) modules are not built, because
no PE linker is installed. Nothing has run a game or even a Windows program with this build.

## Source

- WineHQ tag `wine-11.23`, commit `6a4bd25bb98dd0a840bef4a5ee8e8f4e07f3a987`
  (<https://gitlab.winehq.org/wine/wine/-/tags/wine-11.23>).
- `build.sh` downloads `wine-11.23.tar.xz` from `dl.winehq.org` and checks a pinned SHA-512.
- Checked once by hand (2026-12-03): the tarball, `sha512sums.asc` and the Git tag carry good
  signatures from key `DA23579A74D4AD9AF9D3F945CEFAC8EAAF17519D` (Alexandre Julliard; key from a
  public keyserver), and the tarball tree equals the tag tree.
- No source tarball or built binary is committed.

## Build and check

```
brew install bison          # already installed on this Mac
WORKDIR="$HOME/wine-11.23-build" bash wine-patches/11.23/build.sh
WORKDIR="$HOME/wine-11.23-build" bash wine-patches/11.23/smoke-test.sh
```

Use a new, empty `WORKDIR`. A few minutes.

## Result (2026-12-03, Mac Studio, macOS 27.2, Xcode clang)

- `build.sh` completed from an empty folder.
- `wine --version` prints `wine-11.23`; `wineserver` started and stopped with a scratch prefix.
- The built modules load, and `macdrv_functions` is exported with the expected entries.
- `ws2_32/socket.c` and `wow64cpu/cpu.c` (Windows side) compile to objects for x86_64 with the
  installed Homebrew clang; they were not linked.
- Not tested: the icon switch, the DXMT view code, the timeout fix and the Rosetta fixes at run time.

## Patches

| File | What it does | Origin |
|---|---|---|
| `0001` | `YAAGL_APP_ICON` neutral window icon | ours, rebased |
| `0002` | exports `macdrv_functions`, without which DXMT cannot draw | written for 11.23, after CrossOver hack 22435 |
| `0003` | request timeout fix (`WINE_ENABLE_TIMEOUT_FIX`) | dwproton, via `riverfog7/macports-wine` |
| `0004` | Rosetta notices code written from another process | CrossOver hack 18947 |
| `0005` | 32-bit code switching under Rosetta | CrossOver hack 20760 |

Not ported, although the 11.0 based distros carry them (`riverfog7/macports-wine`, branch
`crossover-wine`; upstream repository, read only):

| Patch | State on 11.23 |
|---|---|
| Rosetta `ntdll` hacks 23427, 24256, 24265 and Wine bug 56441 | do not apply (`signal_x86_64.c` changed) |
| Rosetta hacks 24945, 25719 (faults on writable and executable pages) | apply only with fuzz; 11.23 rewrote this fault handling, so they need testing |
| Rosetta hack 20186 | applies only with fuzz |
| `kernelbase` hacks (extra command line, 13322/17315/21883) | do not apply |
| Game video (Media Foundation) patch | applies only with fuzz (`mfreadwrite/reader.c` changed) |
| Hack 22435 `ntdll` part | applies; only D3DMetal needs it |
| CN `crypt32` fix | not needed for the global game |
| msync | left out; the Genshin launch file does not switch it on |

Expect crashes or broken video until the Rosetta, `kernelbase` and video rows are dealt with.

## Known weak points of the ported code (from review, fix before running a game)

- `0002`: Wine caches one Metal view per window view without an extra reference. Two live creates for
  the same window, then two releases, would release it twice. Whether DXMT does that is not known.
- `0002`: a child window's view is re-placed only when that window itself moves, and the view stays
  until the window is destroyed.
- `0002`: DXMT does not check for an empty answer, so a window without driver data would crash it.
- `0004` (as in the original hack): it also toggles data pages of program images and does not check
  whether changing the protection worked.

## "To use 11.23, do I only need to change `build.sh`?"

No. The old `../build.sh` builds a single file, `winemac.so`, from CrossOver 26.1.0 source. To run
the game on 11.23 all of the following has to change:

1. **A whole Wine, not one module.** An 11.23 `winemac.so` cannot be mixed into the 11.0-1 distro:
   the driver interface is 110 against 108 (`include/wine/gdi_driver.h`; `win32u` rejects a mismatch,
   `dlls/win32u/driver.c`), and the `wineserver` protocol is 988 against 1809 in the CrossOver source.
2. **A PE toolchain, which is a new install.** 11.23 `configure` refuses `--without-mingw` on x86_64
   macOS. The smallest option is `brew install lld` next to the installed Homebrew LLVM (Homebrew's
   `lld` 23.1.7 depends on `llvm`, so expect an LLVM upgrade from 23.1.3; about 1.8 GB installed).
   The alternative is `mingw-w64`. Then configure with `--enable-archs=i386,x86_64`.
3. **x86_64 libraries.** FreeType, GnuTLS, SDL2, MoltenVK and GStreamer exist on this Mac only as
   arm64 Homebrew builds, or inside the installed distro. `build.sh` leaves them all out; a real
   build needs them (without FreeType and GnuTLS there are no fonts and no TLS).
4. **Game patches.** Finish the table of patches that are not ported.
5. **DXMT.** The launcher copies DXMT build `654f547` into the Wine folder. Whether it works with
   11.23 is untested.
6. **Our icon patch.** Done here (`0001`); the old patch does not apply to 11.23.
7. **Packaging.** A `.tar.xz` with a top folder `wine` (`bin/wine`, `bin/wineserver`,
   `lib/wine/...`), the bundled libraries, Mono and Gecko, ad-hoc signatures.
8. **The launcher's distro list.** A new entry in `src/wine/distro.ts` (id, name, `remoteUrl`,
   `checksum`, `renderBackend: "dxmt"`, `winePath: "wine"`); to make it the default also
   `DEFAULT_WINE_DISTRO_TAG` in `src/clients/` and `RECOMMENDED_WINE_TAG` / `RECOMMENDED_WINE_URL` in
   `src/config/index.tsx`. Then rebuild the launcher.
9. **Hosting.** The launcher downloads `remoteUrl` with aria2, so the archive needs a URL: a release
   on this fork (publishing; the LGPL then also asks for the source) or a web server on the Mac only.
   Copying a folder into place by hand under an unlisted tag makes the launcher reinstall over it.
10. **Prefix wipe.** Switching distro deletes the Wine prefix (`src/wine/wine-install-program.ts`,
    `rmrf_dangerously(wineAbsPrefix)`). Expect to redo Windows settings and probably sign in again.

## Risks

- A newer Wine may change compatibility and performance with the game. Anti-cheat reaction and the
  risk to the account are unknown and cannot be tested without running the game.
- All patched code runs inside the game's process. The game files are not touched.
- Staying on CrossOver based source (11.0 base) keeps every game patch in one tree and is the safer
  way to a working update, but it is not 11.23.

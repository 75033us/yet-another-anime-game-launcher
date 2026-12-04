# Upstream Wine 11.23 for Yaagl: patches and a local build

**State: builds in full and runs console programs; not usable for the game.** `build.sh` builds
`wine-11.23` (macOS side and the i386 and x86_64 Windows modules) with the patches here. Fonts, TLS,
controller and video libraries are left out, some game patches are not ported, nothing is packaged,
and no game, launcher or window has ever run on it.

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
brew install bison mingw-w64      # both already installed on this Mac
WORKDIR="$HOME/wine-11.23-build" bash wine-patches/11.23/build.sh
WORKDIR="$HOME/wine-11.23-build" bash wine-patches/11.23/smoke-test.sh
```

Use a new, empty `WORKDIR`. The build takes a few minutes on a Mac Studio (18 cores). Nothing is
`make install`ed; Wine runs from `$WORKDIR/build`.

`smoke-test.sh` keeps its prefixes inside `WORKDIR`. Its Windows checks also use a scratch `HOME`
there (a prefix links its Documents, Desktop and Downloads folders to `HOME`), and switch off the
Mono and Gecko installers, menu entries and the Mac driver, so that nothing opens a window. The
version and `wineserver` checks before them run with your own `HOME`.

## Result (2026-12-03, Mac Studio, macOS 27.2, Xcode clang, mingw-w64 14.0.0 with GCC 16.2.0)

First full build (patches `0001`-`0005`; `build.sh` then allowed fuzzy patching, checked fewer
patch markers and had Vulkan switched on). `smoke-test.sh` printed:

```
loader: wine-11.23
wineserver: started and stopped (prefix <WORKDIR>/smoke-prefix)
macdrv_functions: found, 8 of 10 entries set as designed

Microsoft Windows 10.0.19045
64-bit program
rewritten code in this process: ok
code rewritten in another process: ok
32-bit program
rewritten code in this process: ok
code rewritten in another process: ok
```

The version of the script that ran then reported success whatever happened before its last command
(since fixed), so the lines above are the evidence, not its verdict. `wineboot --init` created the
prefix and the programs ran in it; its exit status was not checked. **The fixed script has not been
run.**

The committed `build.sh` and patches, again from an empty folder: the build completes; `wine
--version` prints `wine-11.23`; `wineserver` started and stopped with a scratch prefix;
`check-exports.c` found `macdrv_functions` as expected. **The Windows checks were not repeated on
this final build:** later in the same session its worktree guard refused a command that redirected
`HOME` for a Wine run, and the session did not work around the refusal. Run `smoke-test.sh` to do
them. The same patches plus `unproven/0006` also compile.

Not tested: the icon switch, the DXMT view code, drawing, sound, video, the timeout fix, and whether
the Rosetta patches `0004` and `0005` are needed or work (in the first build's run the check programs
printed "ok" with them; there is no run without them).

## Patches applied

| File | What it does | Origin |
|---|---|---|
| `0001` | `YAAGL_APP_ICON` neutral window icon | ours, rebased |
| `0002` | exports `macdrv_functions`, without which DXMT cannot draw | written for 11.23, after CrossOver hack 22435 |
| `0003` | request timeout fix (`WINE_ENABLE_TIMEOUT_FIX`) | dwproton, via `riverfog7/macports-wine` |
| `0004` | Rosetta notices code written from another process | CrossOver hack 18947 |
| `0005` | 32-bit code switching under Rosetta | CrossOver hack 20760 |

## Patches not applied

The 11.0 based distros carry these (`riverfog7/macports-wine`, branch `crossover-wine`; upstream
repository, read only).

| Patch | Assessment on 11.23 and this Mac |
|---|---|
| Rosetta hacks 24945, 25719 (faults on writable and executable pages) | ported by hand in `unproven/0006`; it compiles, no program has run with it, and we cannot raise the fault on demand |
| Rosetta hack 20186 (CET instruction) | not ported: `rosetta-probe.c` runs `rdsspd` without a fault |
| Rosetta hack 23427 (`xgetbv`) | not ported: the probe runs `xgetbv` without a fault |
| Wine bug 56441 (`fndisi`) | not ported: the probe runs `fndisi` without a fault |
| Rosetta hacks 24256, 24265 (`MXCSR` in signal handlers) | not ported: in the probe the signal context holds the value that was set, after a signal and after a bad system call |
| `kernelbase` hacks (13322, 17315, 21883 and the table they use) | not needed: they add switches for the Steam web helper |
| Game video (Media Foundation) patch | not ported: 2 of 9 hunks fail without fuzzy matching, and this build has no media backend to try it with |
| Hack 22435 `ntdll` part | not ported; only D3DMetal needs it |
| `winemetal` placeholder module | not ported; the launcher copies DXMT's own `winemetal` files into place |
| CN `crypt32` fix | not needed for the global game |
| msync | left out; the Genshin launch file does not switch it on |
| esync | not in this build; the launch file sets `WINEESYNC=1`, but a string scan of the installed 11.0-1 `ntdll.so` and `wineserver` finds no esync either |

The probe is one small single-threaded program (`clang -arch x86_64 -o rosetta-probe
rosetta-probe.c`). It shows that those four conditions did not occur here, not that a game on
another macOS version cannot meet them.

## Left out of the build

Only the system, Xcode, `bison` and `mingw-w64` are used. The Homebrew libraries on this Mac are
arm64 and cannot be linked into this x86_64 Wine. Sizes are those of the x86_64 copies bundled in the
installed 11.0-1 distro (`wine/lib`), to show what a real build would need.

| Library | Without it | x86_64 files in the installed distro |
|---|---|---|
| FreeType (with libpng, brotli, bzip2) | no fonts: text in Windows programs does not draw | about 1.9 MB |
| GnuTLS (with nettle, hogweed, gmp, p11-kit, libtasn1, libidn2, libunistring, libintl, libiconv, libffi) | no TLS for Windows programs (`schannel`, public key parts of `bcrypt`) | about 9.4 MB |
| SDL2 | controllers only through macOS HID | 1.6 MB |
| GStreamer (FFmpeg is left out too) | no video or compressed audio decoding | `GStreamer.framework`, 820 MB on disk |
| MoltenVK / Vulkan | no Vulkan; DXMT draws with Metal and does not use it | 5.5 MB |

An old universal Vulkan SDK (2023) lies in `/usr/local/lib` on this Mac. The build ignores it
(`--without-vulkan`). Building these libraries also needs their headers. Mono and Gecko are not
included either.

## Known weak points of the ported code (from review, fix before running a game)

- `0002`: Wine caches one Metal view per window view without an extra reference. Two live creates for
  the same window, then two releases, would release it twice. Whether DXMT does that is not known.
- `0002`: a child window's view is re-placed only when that window itself moves, and the view stays
  until the window is destroyed.
- `0002`: DXMT does not check for an empty answer, so a window without driver data would crash it.
- `0002`: every position change shows the DXMT view again, over any other view of that window
  (OpenGL, Vulkan), even after DXMT released its Metal view, until the window is destroyed.
- `0004` (as in the original hack): it also toggles data pages of program images and does not check
  whether changing the protection worked. It restores the first page's old protection on the whole
  written range, and it only looks at the protection the memory was allocated with, so memory
  allocated writable and made executable later is not toggled.

## "To use 11.23, do I only need to change `build.sh`?"

No. The old `../build.sh` builds a single file, `winemac.so`, from CrossOver 26.1.0 source. To run
the game on 11.23 all of the following has to change:

1. **A whole Wine, not one module.** An 11.23 `winemac.so` cannot be mixed into the 11.0-1 distro:
   the driver interface is 110 against 108 (`include/wine/gdi_driver.h`; `win32u` rejects a mismatch,
   `dlls/win32u/driver.c`), and the `wineserver` protocol is 988 against 1809 in the CrossOver source.
2. **A PE toolchain.** 11.23 `configure` refuses `--without-mingw` on x86_64 macOS. Done here with
   Homebrew `mingw-w64` and `--enable-archs=i386,x86_64`.
3. **x86_64 libraries.** See "Left out of the build"; none of them is in yet.
4. **Game patches.** See "Patches not applied".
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

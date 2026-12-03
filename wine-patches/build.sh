#!/bin/bash
# build.sh - build ONLY winemac.so (x86_64) from CodeWeavers CrossOver 26.1.0 source
# with the YAAGL_APP_ICON patch, locally on an Apple Silicon Mac (Rosetta not needed to
# build; the result runs under Rosetta like the rest of the Wine distro).
#
# Usage:   WORKDIR=/tmp/winemac-build bash build.sh
# Output:  $WORKDIR/out/winemac.so  (stripped of debug info, ad-hoc signed)
#
# Needs: Xcode command line tools (Apple clang, flex, make) and Homebrew bison 3+:
#          brew install bison
#        (Apple's own bison is 2.3 and too old.) Nothing else is installed.
# Nothing is copied into any Wine install; installing is a separate manual step (README).
#
# These are the exact steps that were run for job 707 (2026-12-02).
set -euo pipefail

WORKDIR="${WORKDIR:-/tmp/winemac-build}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PATCH="$HERE/0001-winemac-YAAGL_APP_ICON-neutral-app-icon.patch"
URL="https://media.codeweavers.com/pub/crossover/source/crossover-sources-26.1.0.tar.gz"
SHA256="e4ec87d5821a009dd1f1d2e36ffe2e24b8fcbae9516375ea42f95a16928ab8fa"
TARBALL="$WORKDIR/crossover-sources-26.1.0.tar.gz"
BISON_BIN="${BISON_BIN:-/opt/homebrew/opt/bison/bin}"

[ -x "$BISON_BIN/bison" ] || { echo "need Homebrew bison: brew install bison" >&2; exit 1; }
mkdir -p "$WORKDIR/out"

# 1. Download and verify the public CrossOver source (LGPL). NOT committed anywhere.
if [ ! -f "$TARBALL" ]; then
  curl -fL --retry 3 -o "$TARBALL" "$URL"
fi
echo "$SHA256  $TARBALL" | shasum -a 256 -c -

# 2. Extract (tarball root is "sources/"; Wine is sources/wine) and apply our patch.
#    The installed distro's winemac.so matches this tree unpatched (same exports and
#    the same CrossOver d3dmetal.c macdrv_functions), so riverfog7's DXMT export patch
#    is NOT applied: this tree already exports macdrv_functions and the patch would
#    clash (duplicate symbol).
[ -d "$WORKDIR/sources/wine" ] || tar -xzf "$TARBALL" -C "$WORKDIR"
SRC="$WORKDIR/sources/wine"
if grep -q YAAGL_APP_ICON "$SRC/dlls/winemac.drv/window.c"; then
  echo "patch already applied"
else
  (cd "$SRC" && patch -p1 < "$PATCH")
fi

# 3. Configure a minimal x86_64 tree. Notes:
#    - CC/--build/--host force x86_64 (the host is arm64; plain `arch -x86_64` does not
#      make Apple's clang target x86_64).
#    - --without-mingw plus ac_cv_mabi_ms=yes: no mingw is installed and PE modules are
#      not needed, only the unix-side winemac.so. The cache override only skips a
#      configure check that matters for PE builds.
#    - vulkan must stay enabled in configure (win32u/vulkan.c needs SONAME_LIBVULKAN).
BUILD="$WORKDIR/build"
mkdir -p "$BUILD"
cd "$BUILD"
export PATH="$BISON_BIN:/usr/bin:/bin:/usr/sbin:/sbin"
"$SRC/configure" CC="clang -arch x86_64" CXX="clang++ -arch x86_64" ac_cv_mabi_ms=yes \
  --build=x86_64-apple-darwin --host=x86_64-apple-darwin --enable-win64 --without-mingw \
  --disable-tests --without-x --without-alsa --without-capi --without-cups --without-dbus \
  --without-ffmpeg --without-fontconfig --without-freetype --without-gettext \
  --without-gettextpo --without-gnutls --without-gphoto --without-gssapi \
  --without-gstreamer --without-inotify --without-krb5 --without-netapi --without-opencl \
  --without-oss --without-pcap --without-pcsclite --without-pulse --without-sane \
  --without-sdl --without-udev --without-unwind --without-usb --without-v4l2 \
  --without-wayland > "$WORKDIR/configure.log" 2>&1

# 4. Build only winemac.so (also builds the ntdll.so/win32u.so link stubs; a few minutes).
make -j"$(sysctl -n hw.ncpu)" dlls/winemac.drv/winemac.so > "$WORKDIR/make.log" 2>&1

# 5. Strip debug info and ad-hoc sign, the same way the shipped winemac.so is signed.
cp dlls/winemac.drv/winemac.so "$WORKDIR/out/winemac.so"
strip -S "$WORKDIR/out/winemac.so"
codesign --force --sign - "$WORKDIR/out/winemac.so"
codesign --verify --verbose "$WORKDIR/out/winemac.so"
file "$WORKDIR/out/winemac.so"
echo "built: $WORKDIR/out/winemac.so"

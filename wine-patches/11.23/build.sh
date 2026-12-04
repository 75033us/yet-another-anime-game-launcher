#!/bin/bash
# build.sh - build upstream Wine 11.23 with the patches in this folder, on an
# Apple Silicon Mac: the macOS side (x86_64, runs under Rosetta) and the Windows
# (PE) modules for i386 and x86_64.
#
# This is NOT a replacement for the launcher's Wine distro: libraries such as
# FreeType and GnuTLS are left out and several game patches are not ported.
# See README.md for everything that is still missing.
#
# Usage:   WORKDIR=/path/to/empty/folder bash build.sh
# Output:  $WORKDIR/build  (run Wine from there; nothing is "make install"ed)
#
# Needs: Xcode command line tools (Apple clang, flex, make), Homebrew bison 3+
# and Homebrew mingw-w64. This script installs nothing, and nothing is copied
# into any Wine install.
set -euo pipefail

WINE_VERSION="11.23"
URL="https://dl.winehq.org/wine/source/11.x/wine-$WINE_VERSION.tar.xz"
# From the signed https://dl.winehq.org/wine/source/11.x/sha512sums.asc
SHA512="1b90677301529e9c3f6c00b7b663a93b3399867500a8a7c230c02a2a333edf869a999d08e2db31fb38c70481c09ce0ef6c0683d6a9ecb5b9e8342b2b4bdad4f5"

function die() {
  echo "build.sh: $*" >&2
  exit 1
}

function fetch_source() {
  local tarball="$1"
  if [ ! -f "$tarball" ]; then
    curl -fL --retry 3 -o "$tarball" "$URL"
  fi
  echo "$SHA512  $tarball" | shasum -a 512 -c -
}

function check_landed() {
  grep -q "$2" "$1" || die "patch did not land: no '$2' in $1"
}

# Extract a fresh tree and apply every patch with patch(1), without fuzzy
# matching. (git apply is not used: inside another repository it skips the files
# and still exits 0.)
function prepare_source() {
  local workdir="$1" tarball="$2" patch_dir="$3"
  local src="$workdir/src/wine-$WINE_VERSION" patch_file patch_sum
  patch_sum="$(cat "$patch_dir"/0*.patch | shasum -a 256)"
  if [ -f "$src/.yaagl-patched" ]; then
    [ "$(cat "$src/.yaagl-patched")" = "$patch_sum" ] || die "patches changed since $src was prepared; use a new WORKDIR"
    return 0
  fi
  [ ! -e "$src" ] || die "half-prepared source in $src; use a new WORKDIR"
  mkdir -p "$workdir/src"
  tar -xf "$tarball" -C "$workdir/src"
  for patch_file in "$patch_dir"/0*.patch; do
    echo "applying $(basename "$patch_file")"
    patch -p1 -F0 --forward --batch -d "$src" -i "$patch_file"
  done
  check_landed "$src/dlls/winemac.drv/window.c" YAAGL_APP_ICON
  check_landed "$src/dlls/winemac.drv/window.c" macdrv_functions
  check_landed "$src/dlls/ws2_32/socket.c" WINE_ENABLE_TIMEOUT_FIX
  check_landed "$src/dlls/ntdll/unix/virtual.c" toggle_executable_pages_for_rosetta
  check_landed "$src/dlls/wow64cpu/cpu.c" use_rosetta2_workaround
  echo "$patch_sum" >"$src/.yaagl-patched"
}

# CC/--build/--host force x86_64 (the host is arm64). PATH holds only bison, the
# mingw-w64 cross compilers and the system, so no pkg-config can bring in the
# arm64 Homebrew libraries. The --without-* options name libraries that are left
# out or do not exist on macOS. Vulkan is turned off so that whatever happens to
# lie in /usr/local/lib does not change the build.
function build_wine() {
  local workdir="$1" bison_bin="$2" mingw_bin="$3"
  local src="$workdir/src/wine-$WINE_VERSION" build="$workdir/build"
  mkdir -p "$build"
  (
    cd "$build"
    export PATH="$bison_bin:$mingw_bin:/usr/bin:/bin:/usr/sbin:/sbin"
    "$src/configure" CC="clang -arch x86_64" CXX="clang++ -arch x86_64" \
      --build=x86_64-apple-darwin --host=x86_64-apple-darwin --enable-archs=i386,x86_64 \
      --disable-tests --without-x --without-alsa --without-capi --without-dbus \
      --without-ffmpeg --without-fontconfig --without-freetype --without-gettext \
      --without-gettextpo --without-gnutls --without-gphoto --without-gssapi \
      --without-gstreamer --without-inotify --without-krb5 --without-netapi \
      --without-oss --without-pulse --without-sane --without-sdl --without-udev \
      --without-usb --without-v4l2 --without-vulkan --without-wayland \
      >"$workdir/configure.log" 2>&1 || die "configure failed, see $workdir/configure.log"
    make -j"$(sysctl -n hw.ncpu)" >"$workdir/make.log" 2>&1 || die "make failed, see $workdir/make.log"
  )
}

function check_output() {
  local build="$1/build" driver exports arch
  driver="$build/dlls/winemac.drv/winemac.so"
  [ -f "$driver" ] || die "winemac.so was not built"
  exports="$(nm -gU "$driver")"
  [[ "$exports" == *" _macdrv_functions"* ]] || die "winemac.so does not export macdrv_functions"
  grep -a -q YAAGL_APP_ICON "$driver" || die "winemac.so lacks the icon switch"
  for arch in i386 x86_64; do
    [ -f "$build/dlls/ntdll/$arch-windows/ntdll.dll" ] || die "no $arch ntdll.dll"
    grep -a -q WINE_ENABLE_TIMEOUT_FIX "$build/dlls/ws2_32/$arch-windows/ws2_32.dll" ||
      die "$arch ws2_32.dll lacks the timeout switch"
  done
  [ -f "$build/dlls/wow64cpu/x86_64-windows/wow64cpu.dll" ] || die "no wow64cpu.dll"
  file "$driver"
  echo "built: $build"
}

function main() {
  local here workdir bison_bin mingw_bin tarball
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  workdir="${WORKDIR:-$HOME/wine-$WINE_VERSION-build}"
  bison_bin="${BISON_BIN:-/opt/homebrew/opt/bison/bin}"
  mingw_bin="${MINGW_BIN:-/opt/homebrew/opt/mingw-w64/bin}"
  [ -x "$bison_bin/bison" ] || die "need Homebrew bison (brew install bison)"
  [ -x "$mingw_bin/x86_64-w64-mingw32-gcc" ] && [ -x "$mingw_bin/i686-w64-mingw32-gcc" ] ||
    die "need the mingw-w64 cross compilers (brew install mingw-w64)"
  mkdir -p "$workdir"
  workdir="$(cd "$workdir" && pwd)"
  tarball="$workdir/wine-$WINE_VERSION.tar.xz"
  fetch_source "$tarball"
  prepare_source "$workdir" "$tarball" "$here"
  build_wine "$workdir" "$bison_bin" "$mingw_bin"
  check_output "$workdir"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi

#!/bin/bash
# build.sh - build the macOS side (x86_64) of upstream Wine 11.23 with the
# patches in this folder, on an Apple Silicon Mac.
#
# This is NOT a runnable Wine: the Windows (PE) modules are not built, because
# that needs a PE linker (lld or mingw-w64) that this script does not install.
# See README.md for everything that is still missing.
#
# Usage:   WORKDIR=/path/to/empty/folder bash build.sh
# Output:  $WORKDIR/build  (wineserver, the loader and the *.so modules)
#
# Needs: Xcode command line tools (Apple clang, flex, make) and Homebrew bison 3+.
# Nothing is installed or copied into any Wine install.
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

# Extract a fresh tree and apply every patch with patch(1). (git apply is not
# used: inside another repository it skips the files and still exits 0.)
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
    patch -p1 --forward --batch -d "$src" -i "$patch_file"
  done
  grep -q YAAGL_APP_ICON "$src/dlls/winemac.drv/window.c" || die "icon patch did not land"
  grep -q macdrv_functions "$src/dlls/winemac.drv/window.c" || die "DXMT patch did not land"
  grep -q WINE_ENABLE_TIMEOUT_FIX "$src/dlls/ws2_32/socket.c" || die "timeout patch did not land"
  echo "$patch_sum" >"$src/.yaagl-patched"
}

# CC/--build/--host force x86_64 (the host is arm64). --enable-archs=none turns
# the PE modules off. The --without-* options keep out libraries that exist only
# as arm64 builds on this Mac.
function build_unix_side() {
  local workdir="$1" bison_bin="$2"
  local src="$workdir/src/wine-$WINE_VERSION" build="$workdir/build"
  mkdir -p "$build"
  (
    cd "$build"
    export PATH="$bison_bin:/usr/bin:/bin:/usr/sbin:/sbin"
    "$src/configure" CC="clang -arch x86_64" CXX="clang++ -arch x86_64" \
      --build=x86_64-apple-darwin --host=x86_64-apple-darwin --enable-archs=none \
      --disable-tests --without-x --without-alsa --without-capi --without-cups --without-dbus \
      --without-ffmpeg --without-fontconfig --without-freetype --without-gettext \
      --without-gettextpo --without-gnutls --without-gphoto --without-gssapi \
      --without-gstreamer --without-inotify --without-krb5 --without-netapi --without-opencl \
      --without-oss --without-pcap --without-pcsclite --without-pulse --without-sane \
      --without-sdl --without-udev --without-unwind --without-usb --without-v4l2 \
      --without-wayland >"$workdir/configure.log" 2>&1 || die "configure failed, see $workdir/configure.log"
    make -j"$(sysctl -n hw.ncpu)" >"$workdir/make.log" 2>&1 || die "make failed, see $workdir/make.log"
  )
}

function check_output() {
  local driver="$1/build/dlls/winemac.drv/winemac.so" exports
  [ -f "$driver" ] || die "winemac.so was not built"
  exports="$(nm -gU "$driver")"
  [[ "$exports" == *" _macdrv_functions"* ]] || die "winemac.so does not export macdrv_functions"
  grep -a -q YAAGL_APP_ICON "$driver" || die "winemac.so lacks the icon switch"
  file "$driver"
  echo "built: $1/build (macOS side only, not a runnable Wine)"
}

function main() {
  local here workdir bison_bin tarball
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  workdir="${WORKDIR:-$HOME/wine-$WINE_VERSION-build}"
  bison_bin="${BISON_BIN:-/opt/homebrew/opt/bison/bin}"
  [ -x "$bison_bin/bison" ] || die "need Homebrew bison (brew install bison)"
  mkdir -p "$workdir"
  workdir="$(cd "$workdir" && pwd)"
  tarball="$workdir/wine-$WINE_VERSION.tar.xz"
  fetch_source "$tarball"
  prepare_source "$workdir" "$tarball" "$here"
  build_unix_side "$workdir" "$bison_bin"
  check_output "$workdir"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi

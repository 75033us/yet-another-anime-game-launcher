#!/bin/bash
# smoke-test.sh - check what build.sh produced: version, wineserver start and
# stop, DXMT's lookup table, then wineboot and console programs (64- and
# 32-bit).  Its WINEPREFIXes are inside WORKDIR (reused by a second run), and
# the Windows checks use a scratch HOME there too.  It does not test drawing,
# sound, video or any game.
#
# Usage: WORKDIR=/the/build.sh/workdir bash smoke-test.sh
set -euo pipefail

function die() {
  echo "smoke-test.sh: $*" >&2
  exit 1
}

function check_version() {
  local build="$1" version
  version="$("$build/loader/wine" --version)"
  echo "loader: $version"
  [ "$version" = "wine-11.23" ] || die "unexpected version"
}

# -k exits non-zero when no server was running for this prefix.
function check_wineserver() {
  local build="$1" prefix="$2"
  mkdir -p "$prefix"
  WINEPREFIX="$prefix" "$build/server/wineserver" -p30
  WINEPREFIX="$prefix" "$build/server/wineserver" -k || die "wineserver was not running"
  echo "wineserver: started and stopped (prefix $prefix)"
}

function check_exports() {
  local build="$1" here="$2" out="$3"
  clang -arch x86_64 -Wall -Werror -o "$out" "$here/check-exports.c"
  "$out" "$build/dlls/ntdll/ntdll.so" "$build/dlls/win32u/win32u.so" \
    "$build/dlls/winemac.drv/winemac.so"
}

function compile_windows_checks() {
  local here="$1" workdir="$2" mingw_bin="$3"
  "$mingw_bin/x86_64-w64-mingw32-gcc" -Wall -Werror -O1 -o "$workdir/windows-check64.exe" "$here/windows-check.c"
  "$mingw_bin/i686-w64-mingw32-gcc" -Wall -Werror -O1 -o "$workdir/windows-check32.exe" "$here/windows-check.c"
}

# Runs Wine in a prefix inside WORKDIR with a scratch HOME (a prefix links its
# Documents, Desktop and Downloads to HOME).  No Mono or Gecko installer, no menu
# entries and no Mac driver, so that nothing opens a window.  The subshell ends
# this prefix's wineserver however it exits.  Bash ignores "set -e" in a subshell
# that is followed by "||", so every command needs its own "|| exit 1".
function check_windows() {
  local build="$1" workdir="$2"
  mkdir -p "$workdir/smoke-home"
  (
    export HOME="$workdir/smoke-home" WINEPREFIX="$workdir/windows-prefix"
    export WINEDLLOVERRIDES="mscoree,mshtml=;winemenubuilder.exe=d;winemac.drv=d"
    export WINEDEBUG="err+all,fixme-all"
    trap '"$build/server/wineserver" -k || true' EXIT
    "$build/loader/wine" wineboot --init || exit 1
    "$build/loader/wine" cmd /c ver || exit 1
    "$build/loader/wine" "$workdir/windows-check64.exe" || exit 1
    "$build/loader/wine" "$workdir/windows-check32.exe" || exit 1
  ) 2>"$workdir/smoke-wine.log" || die "a Windows check failed, see $workdir/smoke-wine.log"
  echo "windows: wineboot, cmd and both check programs passed (log $workdir/smoke-wine.log)"
}

function main() {
  local here workdir mingw_bin
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  [ -n "${WORKDIR:-}" ] || die "set WORKDIR to the folder build.sh used"
  workdir="$(cd "$WORKDIR" && pwd)"
  mingw_bin="${MINGW_BIN:-/opt/homebrew/opt/mingw-w64/bin}"
  check_version "$workdir/build"
  check_wineserver "$workdir/build" "$workdir/smoke-prefix"
  check_exports "$workdir/build" "$here" "$workdir/check-exports"
  compile_windows_checks "$here" "$workdir" "$mingw_bin"
  check_windows "$workdir/build" "$workdir"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi

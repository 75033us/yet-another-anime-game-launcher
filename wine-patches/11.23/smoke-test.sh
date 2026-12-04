#!/bin/bash
# smoke-test.sh - check what build.sh produced, as far as that can go without
# the Windows modules: version, wineserver start and stop, DXMT's lookup table.
# Uses only a new scratch WINEPREFIX inside WORKDIR.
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

function main() {
  local here workdir
  here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  [ -n "${WORKDIR:-}" ] || die "set WORKDIR to the folder build.sh used"
  workdir="$(cd "$WORKDIR" && pwd)"
  check_version "$workdir/build"
  check_wineserver "$workdir/build" "$workdir/smoke-prefix"
  check_exports "$workdir/build" "$here" "$workdir/check-exports"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi

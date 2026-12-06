#!/bin/sh
# Builds both launchers from rxmap.c against the game's tracked Ruby libraries: rxmap for Linux
# with gcc, and rxmap.exe for Windows with MinGW-w64 (Debian and Ubuntu: gcc-mingw-w64-x86-64).
# The Linux one needs no newer glibc than libruby does (2.35), so build on a distro no newer in
# the symbols it picks; build.sh refuses a result that needs more.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root="$here/../.."

# The rpath is DT_RPATH, not the default DT_RUNPATH: only DT_RPATH also serves the libraries'
# own lookups, so that libruby finds libcrypt.so.1 beside it too. libruby's other dependencies
# need be present only when it runs.
gcc -O2 -s -o "$here/rxmap" "$here/rxmap.c" "$root/lib64/libruby.so.3.1" \
    -Wl,-rpath,'$ORIGIN' -Wl,--disable-new-dtags \
    -Wl,-rpath-link,"$root/lib64" -Wl,--allow-shlib-undefined

newest=$(strings "$here/rxmap" | grep -o 'GLIBC_2\.[0-9.]*' | sort -V | tail -n 1)
minor=$(echo "${newest#GLIBC_2.}" | cut -d. -f1)
if [ "$minor" -gt 35 ]; then
    echo "rxmap needs $newest, newer than libruby's GLIBC_2.35" >&2
    rm "$here/rxmap"
    exit 1
fi

# Links the DLL directly, with no import library. MinGW's default C runtime, msvcrt, is the
# DLL's own. No timestamp, so an unchanged source rebuilds to the same bytes.
x86_64-w64-mingw32-gcc -O2 -s -o "$here/rxmap.exe" "$here/rxmap.c" "$root/x64-msvcrt-ruby310.dll" \
    -Wl,--no-insert-timestamp

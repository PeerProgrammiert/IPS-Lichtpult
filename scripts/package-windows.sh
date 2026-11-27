#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root=$PWD
build="$root/build/windows"
mkdir -p "$build" "$root/build/release"
cxx=${CXX:-x86_64-w64-mingw32-clang++}
windres=${WINDRES:-x86_64-w64-mingw32-windres}
nsis=${MAKENSIS:-makensis}
cd windows
"$windres" desk.rc -O coff -o "$build/desk-res.o"
"$cxx" -std=c++20 -O2 -DNDEBUG -D_WIN32_WINNT=0x0A00 -DUNICODE -D_UNICODE \
  -ffile-prefix-map="$root"=. -municode -mwindows -static -s desk.cpp stream.cpp \
  "$build/desk-res.o" -o "$build/IPSLichtpult.exe" -lgdiplus -lole32 -lcomctl32 \
  -lsetupapi -lcfgmgr32 -ladvapi32 -lgdi32 -luser32 -lshell32 -lws2_32 -lbcrypt -luuid
"$nsis" -V2 "-DPAYLOAD=$build" "-DOUTFILE=$root/build/release/IPS-Lichtpult-1.2-Windows-x64.exe" setup.nsi

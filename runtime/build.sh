#!/bin/sh
# Compile the launcher: sh runtime/build.sh OUTPUT
# Set NDK, or CC for another compiler that targets Android arm64.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
revision=${REVISION:-$(git -C "$here" rev-parse --short HEAD 2>/dev/null || echo unknown)}
if [ "${1-}" = --revision ]; then echo "$revision"; exit; fi
: "${1:?usage: sh runtime/build.sh OUTPUT}"
[ -n "${CC-}" ] || CC=${NDK:?set NDK to the Android NDK directory}/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android26-clang
# The include path locates configure.sh, which provision.c embeds.
$CC -Os -Wall -Wextra -Werror -Wa,-I"$here" \
    -DVERSION="\"$(cat "$here/../VERSION")\"" -DREVISION="\"$revision\"" \
    "$here"/*.c -o "$1"
chmod 0755 "$1"

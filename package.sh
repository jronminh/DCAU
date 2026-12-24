#!/bin/sh
# Build the complete Android installation archive on a Debian host.
set -eu
: "${NDK:?set NDK to the Android NDK directory}"
: "${OUT:?set OUT to the output archive path}"
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d /tmp/dcau-package.XXXXXX)
trap 'rm -rf "$work"' EXIT
root=$work/rootfs

# Build the Android launcher independently of Debian.
cc=$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android26-clang
"$cc" -Os -Wall -Wextra -Werror -Wa,-I"$here" "$here"/runtime/*.c -o "$work/launch"
chmod 0755 "$work/launch"

sh "$here/image/build.sh" "$root"

# Read the target release directly, without executing target code.
release=$root/usr/lib/os-release
version=$(sed -n 's/^VERSION_ID="\{0,1\}\([0-9]*\)"\{0,1\}$/\1/p' "$release")
codename=$(sed -n 's/^VERSION_CODENAME=//p' "$release")
: "${version:?missing Debian version}" "${codename:?missing Debian codename}"
revision=${REVISION:-$(git -C "$here" rev-parse --short HEAD 2>/dev/null || echo unknown)}
cat >"$work/payload.info" <<EOF
NAME=dcau
DCAU_VERSION=$(cat "$here/VERSION")
ARCH=arm64
DEBIAN_VERSION=$version
DEBIAN_CODENAME=$codename
DEBIAN_VARIANT=minbase
BUILD_DATE=$(date -u +%F)
REVISION=$revision
EOF
chmod 0644 "$work/payload.info"

# The device supplies /dev during both provisioning and normal use.
tar --numeric-owner --exclude='rootfs/dev/*' -C "$work" -czf "$OUT" \
    payload.info launch rootfs

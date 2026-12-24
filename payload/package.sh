#!/bin/sh
# Compile the launcher and join it with a tree from payload/tree.sh.
# Needs no root. Set NDK, or CC for another Android arm64 compiler.
set -eu
: "${TREE:?set TREE to the archive written by payload/tree.sh}"
: "${OUT:?set OUT to the output archive path}"
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/dcau-package.XXXXXX")
trap 'rm -rf "$work"' EXIT
sh "$here/../runtime/build.sh" "$work/launch"

# Read the target release directly, without executing target code.
tar -xOf "$TREE" rootfs/usr/lib/os-release >"$work/os-release"
version=$(sed -n 's/^VERSION_ID="\{0,1\}\([0-9]*\)"\{0,1\}$/\1/p' "$work/os-release")
codename=$(sed -n 's/^VERSION_CODENAME=//p' "$work/os-release")
: "${version:?missing Debian version}" "${codename:?missing Debian codename}"
cat >"$work/payload.info" <<EOF
NAME=dcau
FORMAT_VERSION=3
DCAU_VERSION=$(cat "$here/../VERSION")
REVISION=$(sh "$here/../runtime/build.sh" --revision)
ARCH=arm64
DEBIAN_VERSION=$version
DEBIAN_CODENAME=$codename
DEBIAN_VARIANT=minbase
BUILD_DATE=$(date -u +%F)
EOF
chmod 0644 "$work/payload.info"

cp "$TREE" "$work/payload.tar"
tar --owner=0 --group=0 --numeric-owner -C "$work" -rf "$work/payload.tar" \
    payload.info launch
gzip -9 <"$work/payload.tar" >"$OUT"

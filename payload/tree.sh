#!/bin/sh
# Build the Debian tree as root on an arm64 Debian or Ubuntu host.
# Usage: sh payload/tree.sh /absolute/path/to/tree.tar
# payload/package.sh adds the launcher, which can be compiled on another machine.
set -eu
die() { echo "build: $*" >&2; exit 1; }
case ${1-} in
    /*) out=$1 ;;
    *) die "usage: sh payload/tree.sh /absolute/path/to/tree.tar" ;;
esac
[ "$(id -u)" = 0 ] || die "run as root"
# finish.sh runs Debian's own programs to configure the packages.
[ "$(uname -m)" = aarch64 ] || die "needs an arm64 host"

here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/var/tmp}/dcau-build.XXXXXX")
trap 'rm -rf --one-file-system "$work"' EXIT
root=$work/rootfs

debootstrap --foreign --arch=arm64 --variant=minbase \
    --keyring=/usr/share/keyrings/debian-archive-keyring.gpg \
    trixie "$root" https://deb.debian.org/debian
cp "$here/finish.sh" "$root/finish.sh"
chroot "$root" /bin/sh /finish.sh
rm "$root/finish.sh"

# debootstrap copies these from the host.
rm -f "$root/etc/resolv.conf" "$root/etc/hostname"
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' >"$root/etc/resolv.conf"
# The launcher configures the tree on first use while this directory has content.
mkdir "$root/provision"
touch "$root/provision/new"

# The device supplies /dev during both provisioning and normal use.
tar --numeric-owner --one-file-system --exclude='rootfs/dev/*' \
    -C "$work" -cf "$out" rootfs

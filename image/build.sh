#!/bin/sh
# Build the offline payload as root on a Debian host (WSL works).
# Usage: sh image/build.sh /absolute/path/to/new/rootfs
set -eu
case ${1-} in
    /*) root=$1 ;;
    *) echo "usage: sh image/build.sh /absolute/path/to/new/rootfs" >&2; exit 2 ;;
esac
mkdir "$root"

# Prepare the build tools in a temporary directory.
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d /tmp/dcau-build.XXXXXX)
trap 'rm -rf "$W"' EXIT
cd "$W"
apt-get download -q debootstrap wget gpgv
for p in *.deb; do dpkg-deb -x "$p" tool; done
export PATH="$W/tool/usr/bin:$PATH" DEBOOTSTRAP_DIR="$W/tool/usr/share/debootstrap"

# Bootstrap Debian minbase with DCAU's extra packages for offline installation.
# Stage 2 runs on the phone, so the host never executes arm64 binaries.
tool/usr/sbin/debootstrap --foreign --arch=arm64 --variant=minbase \
  --include=ca-certificates,tzdata,sudo,runit,openssh-server \
  --keyring=/usr/share/keyrings/debian-archive-keyring.gpg \
  trixie "$root" https://deb.debian.org/debian

# Prepare the payload for first use. The installer is temporary.
# dcau-configure stays available for maintenance.
install -D -m 0755 "$HERE/configure" "$root/usr/local/sbin/dcau-configure"
install -D -m 0755 "$HERE/provision.sh" "$root/provision/install"
# debootstrap copies these from the host.
rm -f "$root/etc/resolv.conf" "$root/etc/hostname"

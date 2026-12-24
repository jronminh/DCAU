#!/system/bin/sh
# delete.sh NAME: erase a tree that is off
set -eu
export PATH=/system/bin:/system/xbin:/system_ext/bin:/product/bin:$PATH
die() { echo "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "Root access denied"

case $1 in
    ''|[!a-zA-Z0-9]*|*[!a-zA-Z0-9._-]*|*.patch) die "Invalid name: $1" ;;
esac
tree=/data/local/chroot/$1
[ -d "$tree/rootfs" ] && [ ! -L "$tree" ] && [ ! -L "$tree/rootfs" ] || die "There is no tree named $1"

# This needs no launcher. DCAU 0.1 used no cgroup, but its processes have the
# tree as their root directory.
! grep -qs "^populated 1" "/sys/fs/cgroup/chroot/$1/cgroup.events" || die "$1 is running. Stop it first"
! ls -l /proc/[0-9]*/root 2>/dev/null | grep -qF -- " -> $tree/mnt" ||
    die "$1 still has processes started by an older launcher. Close them or restart the phone"
# A mount below the tree would lead rm to files outside it.
! grep -qF " $tree/" /proc/mounts || die "Something is mounted inside $1. Restart the phone first"
rm -rf "$tree"

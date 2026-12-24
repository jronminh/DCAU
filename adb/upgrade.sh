#!/bin/sh
# Upgrade a tree in /data/local/chroot and keep everything in its rootfs.
# Usage: sh adb/upgrade.sh LAUNCH NAME
set -eu
die() { echo "upgrade: $*" >&2; exit 1; }
[ "$#" -eq 2 ] || die "usage: $0 LAUNCH NAME"
launch=$1 name=$2
[ -f "$launch" ] && [ -r "$launch" ] || die "cannot read $launch"
case $name in ''|*[!a-zA-Z0-9._-]*) die "invalid name: $name" ;; esac
. "$(dirname "$0")/common.sh"

hash=$(sha256sum < "$launch")
hash=${hash%% *}
push "$launch" "$tmp/launch"
device shell -T "su -c 'sh $tmp/script/setup/upgrade.sh $name $tmp/launch $hash'" </dev/null

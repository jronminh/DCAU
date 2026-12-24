#!/bin/sh
# Install a trusted DCAU archive as a new tree in /data/local/chroot.
# Usage: sh adb/install.sh ARCHIVE NAME
set -eu
die() { echo "install: $*" >&2; exit 1; }
[ "$#" -eq 2 ] || die "usage: $0 ARCHIVE NAME"
archive=$1 name=$2
[ -f "$archive" ] && [ -r "$archive" ] || die "cannot read $archive"
case $name in ''|*[!a-zA-Z0-9._-]*) die "invalid name: $name" ;; esac
. "$(dirname "$0")/common.sh"

hash=$(sha256sum < "$archive")
hash=${hash%% *}
push "$archive" "$tmp/archive.tar.gz"
device shell -T "echo '$hash  $tmp/archive.tar.gz' | sha256sum -c - >/dev/null" </dev/null ||
    die "the archive was damaged on the way"
device shell -T "su -c 'sh $tmp/script/setup/install.sh $name $tmp/archive.tar.gz'" </dev/null

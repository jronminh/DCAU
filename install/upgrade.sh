#!/bin/sh
# Replace the launcher of an installed tree and keep everything in rootfs/.
# Usage: sh install/upgrade.sh LAUNCH /data/local/chroot/debian
set -eu
die() { echo "upgrade: $*" >&2; exit 1; }
[ "$#" -eq 2 ] || die "usage: $0 LAUNCH /absolute/path/to/installation"
launch=$1
dest=$2
[ -f "$launch" ] && [ -r "$launch" ] || die "cannot read $launch"
case "$dest/" in
    *[!a-zA-Z0-9_./-]*|*//*|*/../*|*/./*) die "invalid installation path: $dest" ;;
    /*/*/*) ;;
    *) die "invalid installation path: $dest" ;;
esac
if command -v adb >/dev/null; then adb=adb
elif command -v adb.exe >/dev/null; then adb=adb.exe
else die "ADB not found"; fi

# Pin every command to the device selected by ADB.
serial=${ANDROID_SERIAL:-$("$adb" get-serialno | tr -d '\r')}
[ -n "$serial" ] || die "select one device with ANDROID_SERIAL"
device() { "$adb" -s "$serial" "$@"; }

hash=$(sha256sum < "$launch")
hash=${hash%% *}
if [ "$adb" = adb.exe ]; then launch=$(wslpath -w "$launch"); fi
tmp=$(device shell -T 'mktemp /data/local/tmp/dcau.XXXXXXXX' </dev/null | tr -d '\r')
case "$tmp" in
    *[!a-zA-Z0-9_./-]*) die "invalid temporary path" ;;
    /data/local/tmp/dcau.????????) ;;
    *) die "invalid temporary path" ;;
esac
device push "$launch" "$tmp"

here=$(dirname "$0")
status=0
{ echo "set -- upgrade $dest $tmp $hash"; cat "$here/device.sh"; } |
    device shell -T "su -c sh" || status=$?
device shell -T "rm -f $tmp" </dev/null
exit "$status"

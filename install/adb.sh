#!/bin/sh
# Install a trusted DCAU archive from Debian or WSL.
set -eu
die() { echo "install: $*" >&2; exit 1; }
[ "$#" -eq 2 ] || die "usage: $0 ARCHIVE /absolute/path/to/new/directory"
archive=$1
dest=$2
[ -f "$archive" ] && [ -r "$archive" ] || die "cannot read $archive"
case "$dest/" in
    *[!a-zA-Z0-9_./-]*|*//*|*/../*|*/./*) die "invalid installation path: $dest" ;;
    /*/*/*) ;;
    *) die "use an absolute path under a root-only parent" ;;
esac
parent=${dest%/*}
if command -v adb >/dev/null; then adb=adb
elif command -v adb.exe >/dev/null; then adb=adb.exe
else die "ADB not found"; fi

# Pin every command to the device selected by ADB.
serial=${ANDROID_SERIAL:-$("$adb" get-serialno | tr -d '\r')}
[ -n "$serial" ] || die "select one device with ANDROID_SERIAL"
device() { "$adb" -s "$serial" "$@"; }
remote() { device shell -T "su -c '$1'"; }

remote "
    set -e
    test \"\$(id -u)\" = 0
    mkdir -p -m 0700 $parent
    test \"\$(stat -c %u:%a $parent)\" = 0:700 || {
        echo \"install: $parent must be owned by root with mode 0700\" >&2
        exit 1
    }
    mkdir $dest
"

# Use ADB's file transfer protocol even when running adb.exe from WSL.
hash=$(sha256sum < "$archive")
hash=${hash%% *}
if [ "$adb" = adb.exe ]; then archive=$(wslpath -w "$archive"); fi
tmp=$(device shell -T 'mktemp /data/local/tmp/dcau.XXXXXXXX' | tr -d '\r')
case "$tmp" in
    *[!a-zA-Z0-9_./-]*) die "invalid temporary path" ;;
    /data/local/tmp/dcau.????????) ;;
    *) die "invalid temporary path" ;;
esac
device push "$archive" "$tmp"
remote "
    set -e
    cd $dest
    mv $tmp payload.tar.gz
    echo \"$hash  payload.tar.gz\" | sha256sum -c -
    tar --numeric-owner -xpzf payload.tar.gz
    rm payload.tar.gz
    exec ./launch true
"
echo "Installed in $dest"

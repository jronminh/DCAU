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

{ echo "dest=$dest tmp=$tmp hash=$hash"; cat <<'EOF'; } | device shell -T "su -c sh"
set -eu
die() { rm -f "$tmp" launch.new; echo "upgrade: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "root access denied"
cd "$dest" 2>/dev/null || die "no installation in $dest"
[ -d rootfs/usr ] && { [ -x launch ] || [ -x dcau ]; } || die "no installation in $dest"
if [ -n "$(ls -A rootfs/provision 2>/dev/null)" ] && [ ! -f rootfs/provision/complete ]; then
    die "finish the installation first"
fi
echo "$hash  $tmp" | sha256sum -c - >/dev/null || die "damaged transfer"
cp "$tmp" launch.new && rm "$tmp"
chmod 0755 launch.new
version=$(./launch.new --version 2>/dev/null) || die "the new launcher does not run"

# Running sessions keep their mounts. Only new ones use the new launcher.
# DCAU 0.1 named its launcher dcau. It stays beside launch for going back.
if [ -e launch ]; then cp -p launch launch.old; fi
if [ -e dcau.fstab ] && [ ! -e mount.fstab ]; then cp -p dcau.fstab mount.fstab; fi
mv launch.new launch
if ! ./launch --configure </dev/null; then
    if [ -e launch.old ]; then mv launch.old launch; else rm launch; fi
    die "configuration failed; the previous launcher is back"
fi

# The Debian fields keep describing the tree as it was installed.
{ [ ! -f payload.info ] || grep -vE '^(DCAU_VERSION|REVISION)=' payload.info || :
  echo "$version"; } >payload.info.new
chmod 0644 payload.info.new
mv payload.info.new payload.info
echo "Upgraded $dest"
echo "$version"
EOF

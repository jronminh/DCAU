# Shared by install.sh and upgrade.sh, which run in Debian or WSL. Puts script/
# in a temporary directory on the phone and runs it there as root.
if command -v adb >/dev/null; then adb=adb
elif command -v adb.exe >/dev/null; then adb=adb.exe
else die "ADB not found"; fi

# Pin every command to the device selected by ADB.
serial=${ANDROID_SERIAL:-$("$adb" get-serialno | tr -d '\r')}
[ -n "$serial" ] || die "select one device with ANDROID_SERIAL"
device() { "$adb" -s "$serial" "$@"; }
push() { # LOCAL REMOTE, also when adb.exe runs from WSL
    if [ "$adb" = adb.exe ]; then device push "$(wslpath -w "$1")" "$2"; else device push "$1" "$2"; fi
}

tmp=$(device shell -T 'mktemp -d /data/local/tmp/dcau.XXXXXXXX' </dev/null | tr -d '\r')
case "$tmp" in
    *[!a-zA-Z0-9_./-]*) die "invalid temporary path" ;;
    /data/local/tmp/dcau.????????) ;;
    *) die "invalid temporary path" ;;
esac
trap 'device shell -T "rm -rf $tmp" </dev/null' EXIT
push "$(dirname "$0")/../script" "$tmp/script"

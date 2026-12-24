#!/system/bin/sh
# Run as root from a disposable directory with launch and a provisioned rootfs.
set -eu
test -x ./launch
test -d rootfs/usr
test ! -e rootfs/provision
if [ -e mount.fstab ] || [ -L mount.fstab ]; then
    echo "Refusing to replace mount.fstab" >&2
    exit 1
fi

./launch /bin/sh -ec 'test ! -e /extra; test ! -e /apex-copy' </dev/null

src=$(pwd -P)/fstab-source
mkdir "$src"
(set -C; : >mount.fstab)
trap 'rm -f mount.fstab "$src/value"; rmdir "$src"' EXIT
echo initial >"$src/value"
cat >mount.fstab <<EOF
# Android source, guest destination, type, options
$src /extra/read none bind,ro
$src /extra/write none bind,rw
$src/value /extra/file none bind,ro
/apex /apex-copy none rbind,ro
EOF
./launch /bin/sh -es <<'GUEST'
test "$(cat /extra/read/value)" = initial
if (echo unexpected >/extra/read/value) 2>/dev/null; then exit 1; fi
echo changed >/extra/write/value
test "$(cat /extra/read/value)" = changed
test "$(cat /extra/file)" = changed
if (echo unexpected >/extra/file) 2>/dev/null; then exit 1; fi
awk '
    $5 ~ /^\/apex\// { original++ }
    $5 ~ /^\/apex-copy\// { copies++ }
    $5 ~ /^\/apex-copy(\/|$)/ && $6 !~ /^ro,/ { bad++ }
    END { print "APEX submounts", original, copies, "rw", bad+0
          exit (!original || original != copies || bad) }
' /proc/self/mountinfo
GUEST
test "$(cat "$src/value")" = changed
echo writable >"$src/value"

reject() {
    printf '%s\n%s\n' "${2:-$src /extra none bind,rw}" "$1" >mount.fstab
    if result=$(./launch /bin/echo workload-ran </dev/null 2>&1); then
        echo "Unexpected success for $1" >&2
        exit 1
    fi
    echo "$result"
    case "$result" in *workload-ran*) exit 1 ;; esac
    echo "$result" | grep -Fq 'mount.fstab:2'
}
reject "$src /system none bind,ro"
reject "$src /extra none bind,ro"
reject "$src /extra none bind,ro" "$src /extra/child none bind,rw"
reject "$src /sdcard none bind,ro"
reject "$src /../escape none bind,ro"
reject "$src /broken none bind,ro,rw"
reject "$src /broken none"
reject "$src /broken none bind,unknown"
echo fstab-verified

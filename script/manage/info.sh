#!/system/bin/sh
# info.sh NAME: describe one tree
set -eu
export PATH=/system/bin:/system/xbin:/system_ext/bin:/product/bin:$PATH
die() { echo "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "Root access denied"

case $1 in
    ''|[!a-zA-Z0-9]*|*[!a-zA-Z0-9._-]*|*.patch) die "Invalid name: $1" ;;
esac
tree=/data/local/chroot/$1
[ -d "$tree/rootfs" ] && [ ! -L "$tree" ] && [ ! -L "$tree/rootfs" ] || die "There is no tree named $1"
cd "$tree"

echo "SU=$(command -v su || :)"
ip -o -4 addr show scope global 2>/dev/null | sed -n 's/.* inet \([0-9.]*\).*/ADDRESS=\1/p'
grep -sE '^(DCAU_VERSION|REVISION)=' payload.info || :
[ ! -f rootfs/etc/debian_version ] || echo "DEBIAN=$(head -n 1 rootfs/etc/debian_version)"
[ ! -f rootfs/etc/passwd ] || awk -F: '$3 >= 1000 && $3 < 60000 { print "USER=" $1; exit }' rootfs/etc/passwd
for file in launch dcau; do
    [ ! -x "$file" ] || { echo "LAUNCHER=$tree/$file"; break; }
done
if [ -x launch ]; then
    ./launch --status </dev/null || : # STATE, and ANDROID and STARTED while it is on
    ./launch --list </dev/null | sed '1d; s/^/SESSION=/' || :
fi
# Addresses where an sshd of this tree listens.
netstat -ltnp 2>/dev/null </dev/null | sed -n 's/^tcp6\{0,1\}  *[0-9]*  *[0-9]*  *\([^ ]*\) .* \([0-9]*\)\/sshd.*/\1 \2/p' |
    while read -r address pid; do
        ! grep -qs "/chroot/$1/" "/proc/$pid/cgroup" || echo "SSH=$address"
    done
echo END

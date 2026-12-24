#!/system/bin/sh
# upgrade.sh NAME LAUNCH SHA256: bring a tree of an older DCAU to the version of LAUNCH
set -eu
export PATH=/system/bin:/system/xbin:/system_ext/bin:/product/bin:$PATH
die() { echo "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "Root access denied"

# Runs in Debian and removes what the launcher of DCAU 0.1 needed there. The
# new launcher blocks session keyrings, so PAM files can be as Debian ships
# them. The owner's sudo and SSH settings stay. It can run again.
migrate='set -eu
for file in /etc/pam.d/*; do
    if grep -q "^# dcau: " "$file"; then sed -i "s/^# dcau: //" "$file"; fi
done
rm -f /usr/local/sbin/dcau-configure'

version_in() { sed -n 's/^DCAU_VERSION=//p'; }
# A version with a suffix, such as 0.3.0-dev, comes just before the one without.
number() { echo "$1" | awk -F'[.-]' '{ print ($1 * 10000 + $2 * 100 + $3) * 2 + (NF < 4) }'; }

case $1 in
    ''|[!a-zA-Z0-9]*|*[!a-zA-Z0-9._-]*|*.patch) die "Invalid name: $1" ;;
esac
tree=/data/local/chroot/$1
# Configuring through a link would change another tree.
[ -d "$tree/rootfs" ] && [ ! -L "$tree" ] && [ ! -L "$tree/rootfs" ] || die "There is no tree named $1"
cd "$tree"
[ -f payload.info ] || die "$1 has no payload.info. DCAU cannot upgrade it"
if [ -n "$(ls -A rootfs/provision 2>/dev/null)" ] && [ ! -f rootfs/provision/complete ]; then
    die "The installation of $1 was not finished. Delete it and install again"
fi
trap 'rm -f launch.new' EXIT
cp "$2" launch.new
echo "$3  launch.new" | sha256sum -c - >/dev/null 2>&1 || die "The new launcher is damaged"
chmod 0755 launch.new
info=$(./launch.new --version </dev/null 2>/dev/null) || die "The new launcher does not run"

new=$(echo "$info" | version_in)
old=$(version_in <payload.info)
if [ "$(number "$old")" -gt "$(number "$new")" ]; then
    die "$1 has DCAU $old, which is newer than $new"
elif [ "$(number "$old")" = "$(number "$new")" ]; then
    echo "$1 already has DCAU $old"
    exit 0
fi

# A running tree keeps its mounts. The previous launcher stays, as launch.old
# or as dcau. After an interrupted upgrade launch is the new one already.
if [ -e launch ] && ! cmp -s launch launch.new; then cp -p launch launch.old; fi
if [ -e dcau.fstab ] && [ ! -e mount.fstab ]; then cp -p dcau.fstab mount.fstab; fi
mv launch.new launch
# --configure checks the tree first, so a refusal leaves it unchanged.
if ! ./launch --configure </dev/null || ! ./launch /bin/sh -c "$migrate" </dev/null; then
    if [ -e launch.old ]; then mv launch.old launch; else rm launch; fi
    die "Configuration failed. The previous launcher is back"
fi

# The version comes last, so an interrupted upgrade can simply run again.
# The Debian fields keep describing the tree as it was installed.
{ grep -vE '^(FORMAT_VERSION|DCAU_VERSION|REVISION)=' payload.info || :
  echo "$info"; } >payload.info.new
chmod 0644 payload.info.new
mv payload.info.new payload.info
echo "Upgraded $1 from DCAU $old to $new"

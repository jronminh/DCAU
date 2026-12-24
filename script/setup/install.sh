#!/system/bin/sh
# install.sh NAME ARCHIVE: install a payload or backup as a new tree
set -eu
export PATH=/system/bin:/system/xbin:/system_ext/bin:/product/bin:$PATH
die() { echo "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "Root access denied"

name=$1 archive=$2 tree=/data/local/chroot/$1
case $name in
    ''|[!a-zA-Z0-9]*|*[!a-zA-Z0-9._-]*) die "Use letters, digits, dots, dashes and underscores for the name" ;;
    *.patch) die "Names ending in .patch are for trees being installed" ;;
esac
[ -f "$archive" ] || die "Cannot read $archive"
mkdir -p -m 0700 /data/local/chroot
[ "$(stat -c %u:%a /data/local/chroot)" = 0:700 ] || die "/data/local/chroot must be owned by root with mode 0700"
[ ! -e "$tree" ] || die "$name already exists"

# The tree is configured and tried in NAME.patch, then moved into place. Whatever
# an interrupted installation of the same name left there is removed.
rm -rf "$tree.patch"
trap 'cd /; rm -rf "$tree.patch"' EXIT
mkdir -m 0700 "$tree.patch"
cd "$tree.patch"
tar --numeric-owner -xpzf "$archive" || die "The archive is damaged, or the phone is out of space"
launcher=launch
[ -x launch ] || launcher=dcau # DCAU 0.1
[ -d rootfs/usr ] && [ -f payload.info ] && [ -x "$launcher" ] || die "This is not a DCAU archive"

# The first run of a new payload configures Debian instead of running the command.
if ! "./$launcher" /bin/true </dev/null || [ "$("./$launcher" /usr/bin/id -u </dev/null)" != 0 ]; then
    tail -n 5 rootfs/provision/install.log >&2 2>/dev/null || :
    die "The new tree does not work and was removed"
fi
cd /
mv "$tree.patch" "$tree"
echo "Installed $name"

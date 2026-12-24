#!/system/bin/sh
# list.sh: print the name, state and DCAU version of every tree
set -eu
export PATH=/system/bin:/system/xbin:/system_ext/bin:/product/bin:$PATH
die() { echo "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "Root access denied"

state() {
    if [ -x launch ]; then
        ./launch --status </dev/null | sed -n 's/^STATE=//p'
    elif [ -x dcau ] && [ -f payload.info ] && [ -d rootfs/usr ]; then # DCAU 0.1
        if ls -l /proc/[0-9]*/root 2>/dev/null | grep -qF -- " -> $PWD/mnt"; then echo old-on; else echo old; fi
    fi
}

for tree in /data/local/chroot/*/; do
    tree=${tree%/}
    case $tree in *.patch) continue ;; esac # Being installed, or interrupted.
    [ -d "$tree/rootfs" ] && [ ! -L "$tree" ] && [ ! -L "$tree/rootfs" ] || continue
    cd "$tree"
    now=$(state) || :
    echo "TREE=${tree##*/}"
    echo "STATE=${now:-unknown}"
    # The version that upgrade.sh compares.
    grep -s '^DCAU_VERSION=' payload.info || :
done
echo END

# Manage trees in /data/local/chroot from an Android root shell. The app and
# install/upgrade.sh put "set -- COMMAND ARGS" in front of this file.
#
#   list                        describe every tree
#   install NAME ARCHIVE        extract a payload or backup and finish it
#   resume NAME                 finish an interrupted installation
#   upgrade DIR LAUNCH SHA256   replace the launcher
#   run NAME yes|no COMMAND     run COMMAND in the background, yes = with Android
#   stop NAME [ID]
#   configure NAME
#   backup NAME                 write a .tar.gz to standard output
#   delete NAME
set -eu
export PATH=/system/bin:/system/xbin:/system_ext/bin:/product/bin:$PATH
trees=/data/local/chroot
die() { echo "$*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "Root access denied"

valid() {
    case $1 in
        ''|[!a-zA-Z0-9]*|*[!a-zA-Z0-9._-]*) die "Use letters, digits, dots, dashes and underscores for the name" ;;
    esac
}
enter() { # change to an existing tree
    valid "$1"
    [ -d "$trees/$1/rootfs" ] && [ ! -L "$trees/$1" ] && [ ! -L "$trees/$1/rootfs" ] || die "There is no tree named $1"
    cd "$trees/$1"
}
# Processes whose root is this tree. Also finds those of DCAU 0.1.
processes() {
    ls -l /proc/[0-9]*/root 2>/dev/null </dev/null | grep -c -- " -> $PWD/mnt\$" || :
}
state() {
    if [ -x launch ]; then
        ./launch --status </dev/null | sed -n 's/^STATE=//p'
    elif [ -x dcau ] && [ -d rootfs/usr ]; then
        if [ "$(processes)" = 0 ]; then echo old; else echo old-on; fi
    else
        echo unknown
    fi
}
require_off() {
    case $(state) in on|busy|installing|old-on) die "$1 is running. Stop it first" ;; esac
    [ "$(processes)" = 0 ] || die "$1 still has processes started by an older launcher. Close them or restart the phone"
}

describe() {
    echo "TREE=${PWD##*/}"
    now=$(state)
    echo "STATE=$now"
    [ ! -f rootfs/etc/debian_version ] || echo "DEBIAN=$(head -n 1 rootfs/etc/debian_version)"
    if [ -x launch ]; then ./launch --version </dev/null; elif [ -f payload.info ]; then
        grep -E '^(DCAU_VERSION|REVISION)=' payload.info || :
    fi
    awk -F: '$3 >= 1000 && $3 < 60000 { print "USER=" $1; exit }' rootfs/etc/passwd
    [ "$now" = on ] || return 0
    ./launch --status </dev/null | grep '^ANDROID=' || :
    sessions=$(./launch --list </dev/null | sed 1d)
    [ -z "$sessions" ] || echo "$sessions" | sed 's/^/SESSION=/'
    # Addresses where an sshd of this tree listens.
    netstat -ltnp 2>/dev/null </dev/null | sed -n 's/^tcp6\{0,1\}  *[0-9]*  *[0-9]*  *\([^ ]*\) .* \([0-9]*\)\/sshd.*/\1 \2/p' |
        while read -r address pid; do
            ! grep -q "/chroot/${PWD##*/}/" "/proc/$pid/cgroup" 2>/dev/null || echo "SSH=$address"
        done
}

finish() {
    case $(state) in
        new|incomplete)
            ./launch </dev/null || { tail -n 5 rootfs/provision/install.log >&2; die "Configuration failed. It can be resumed"; }
            # The next start clears the installation files.
            ./launch true </dev/null ;;
    esac
}

command=${1-}
[ $# = 0 ] || shift
case $command in
list)
    ip -o -4 addr show scope global 2>/dev/null | sed -n 's/.* inet \([0-9.]*\).*/ADDRESS=\1/p'
    for tree in "$trees"/*/; do
        [ -d "$tree/rootfs" ] && [ ! -L "${tree%/}" ] && [ ! -L "${tree}rootfs" ] || continue
        cd "$tree"
        describe || echo "ERROR=cannot read this tree"
    done
    echo END ;;

install)
    valid "$1"
    [ -f "$2" ] || die "Cannot read $2"
    mkdir -p -m 0700 "$trees"
    [ "$(stat -c %u:%a "$trees")" = 0:700 ] || die "$trees must be owned by root with mode 0700"
    [ ! -e "$trees/$1" ] || die "$1 already exists"
    mkdir -m 0700 "$trees/$1"
    cd "$trees/$1"
    # Only this new directory is removed when the archive is unusable.
    if ! tar --numeric-owner -xpzf "$2" || [ ! -d rootfs/usr ] || { [ ! -f launch ] && [ ! -f dcau ]; }; then
        cd "$trees"
        rm -rf "${trees:?}/$1"
        die "This is not a usable DCAU archive, or the phone is out of space"
    fi
    finish ;;

resume)
    enter "$1"
    finish ;;

upgrade)
    cd "$1" 2>/dev/null || die "There is no installation in $1"
    [ -d rootfs/usr ] && { [ -x launch ] || [ -x dcau ]; } || die "There is no installation in $1"
    # Configuring through a link would change another tree.
    [ ! -L rootfs ] || die "$1/rootfs is a symbolic link"
    if [ -n "$(ls -A rootfs/provision 2>/dev/null)" ] && [ ! -f rootfs/provision/complete ]; then
        die "Finish the installation first"
    fi
    trap 'rm -f launch.new' EXIT
    cp "$2" launch.new
    echo "$3  launch.new" | sha256sum -c - >/dev/null 2>&1 || die "The new launcher is damaged"
    chmod 0755 launch.new
    version=$(./launch.new --version </dev/null 2>/dev/null) || die "The new launcher does not run"

    # A running tree keeps its mounts. DCAU 0.1 named its launcher dcau. It
    # stays beside launch for going back.
    if [ -e launch ]; then cp -p launch launch.old; fi
    if [ -e dcau.fstab ] && [ ! -e mount.fstab ]; then cp -p dcau.fstab mount.fstab; fi
    mv launch.new launch
    if ! ./launch --configure </dev/null; then
        if [ -e launch.old ]; then mv launch.old launch; else rm launch; fi
        die "Configuration failed. The previous launcher is back"
    fi

    # The Debian fields keep describing the tree as it was installed.
    { [ ! -f payload.info ] || grep -vE '^(DCAU_VERSION|REVISION)=' payload.info || :
      echo "$version"; } >payload.info.new
    chmod 0644 payload.info.new
    mv payload.info.new payload.info
    echo "Upgraded $1"
    echo "$version" ;;

run)
    enter "$1"
    if [ "$2" = yes ]; then set -- "$3"; else set -- "$3" --no-android; fi
    line=$1
    shift
    setsid ./launch "$@" /bin/sh -c "$line" </dev/null >run.log 2>&1 &
    pid=$!
    sleep 1.5
    # Report commands that fail at once. Daemons may detach and exit with 0.
    if ! kill -0 $pid 2>/dev/null && ! wait $pid; then
        tail -n 5 run.log >&2
        die "The command failed"
    fi ;;

stop)
    enter "$1"
    ./launch --stop ${2:+"$2"} </dev/null ;;

configure)
    enter "$1"
    ./launch --configure </dev/null ;;

backup)
    enter "$1"
    require_off "$1"
    exec tar --numeric-owner --exclude='rootfs/dev/*' -czf - $(ls -A) ;;

delete)
    enter "$1"
    require_off "$1"
    # A mount below the tree would lead rm to files outside it.
    ! grep -qF " $PWD/" /proc/mounts || die "Something is mounted inside $1. Restart the phone first"
    cd "$trees"
    rm -rf "${trees:?}/$1" ;;

*)
    die "Unknown command: $command" ;;
esac

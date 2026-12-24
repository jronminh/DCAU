# Manage trees in /data/local/chroot from an Android root shell. The app and
# install/upgrade.sh put "set -- COMMAND ARGS" in front of this file.
#
#   list                        describe every tree
#   install NAME ARCHIVE        extract a payload or backup and finish it
#   resume NAME                 finish an interrupted installation
#   upgrade DIR LAUNCH SHA256   replace the launcher
#   send NAME yes|no COMMAND    start COMMAND and print its ID, yes = with Android
#   watch NAME                  report commands and their output until input ends
#   clear NAME                  forget commands that have ended
#   start NAME yes|no           build the tree and keep it on, yes = with Android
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
# The generation of a tree, from the files beside rootfs:
#   1  launcher graft, no payload.info
#   2  launcher dcau (DCAU 0.1), FORMAT_VERSION missing in the release
#   3  launcher launch
format=3
format_of() {
    value=$(sed -n 's/^FORMAT_VERSION=//p' payload.info 2>/dev/null) || :
    case $value in
        [1-9]) echo "$value" ;;
        '') if [ -x launch ]; then echo 3; elif [ -x dcau ]; then echo 2; elif [ -x graft ]; then echo 1; else echo 0; fi ;;
        *) echo 0 ;;
    esac
}
# Runs in Debian and removes what launchers before format 3 needed there. The
# new launcher blocks session keyrings, so PAM files can be as Debian ships
# them. The owner's sudo and SSH settings stay. It can run again.
migrate='set -eu
for file in /etc/pam.d/*; do
    if grep -Eq "^# (dcau|graft): " "$file"; then sed -Ei "s/^# (dcau|graft): //" "$file"; fi
done
rm -f /usr/local/sbin/dcau-configure /usr/local/sbin/graft-configure'
state() {
    if [ -x launch ]; then
        ./launch --status </dev/null | sed -n 's/^STATE=//p'
    elif [ -d rootfs/usr ] && case $(format_of) in 1|2) ;; *) false ;; esac; then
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
    for file in launch dcau graft; do
        [ ! -x "$file" ] || { echo "LAUNCHER=$PWD/$file"; break; }
    done
    [ "$now" = on ] || return 0
    ./launch --status </dev/null | grep -E '^(ANDROID|STARTED)=' || :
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

# Commands sent from the app keep id, boot, command, output and status in
# commands/TIME/. The session of a daemon outlives its command.
populated() { # PWD/ID or the whole tree
    local field='' value=0
    { read -r field value </sys/fs/cgroup/chroot/"$1"/cgroup.events; } 2>/dev/null || :
    [ "$field $value" = "populated 1" ]
}
command_state() { # sets now
    read -r id <"$1/id" && read -r boot <"$1/boot" || { now=interrupted; return; }
    alive=no
    if [ "$boot" = "$this_boot" ] && populated "$name/$id"; then alive=yes; fi
    if [ -s "$1/status" ]; then
        read -r now <"$1/status"
        [ $alive = no ] || now="daemon $now"
    elif [ $alive = yes ]; then now=running
    # The launcher has not made its session yet.
    elif [ "$boot" = "$this_boot" ] && [ -d "/proc/$id" ]; then now=running
    else now=interrupted
    fi
}
forget() { # keep the newest $1 commands and those that run
    name=${PWD##*/}
    read -r this_boot </proc/sys/kernel/random/boot_id
    for dir in $(ls -r commands 2>/dev/null | tail -n +$(($1 + 1))); do
        command_state "commands/$dir"
        case $now in running|daemon*) ;; *) rm -r "commands/${dir:?}" ;; esac
    done
}

# Prints "on" or "off", "command KEY ID TEXT", "state KEY STATE" and
# "output KEY BYTES" followed by that many bytes.
watch() {
    name=${PWD##*/}
    read -r this_boot </proc/sys/kernel/random/boot_id
    seen=' ' ended=' ' power=
    while [ -d rootfs ]; do
        if populated "$name"; then now=on; else now=off; fi
        [ "$now" = "$power" ] || { power=$now; echo "$now"; }
        for dir in commands/*/; do
            dir=${dir%/} key=${dir##*/}
            case $ended in *" $key "*) continue ;; esac
            [ -f "$dir/command" ] || continue
            # Read the state first, so that output written before it is sent.
            command_state "$dir"
            size=$(stat -c %s "$dir/output" 2>/dev/null) || continue
            case $seen in
                *" $key "*) eval "sent=\$sent_$key last=\$last_$key" ;;
                *)  seen="$seen$key "
                    sent=0 last=
                    [ "$size" -le 65536 ] || sent=$((size - 65536))
                    echo "command $key $id $(cat "$dir/command")" ;;
            esac
            [ "$size" -ge "$sent" ] || sent=0
            if [ "$size" -gt "$sent" ]; then
                # Skip ahead when a command prints faster than the app reads.
                [ $((size - sent)) -le 65536 ] || sent=$((size - 65536))
                echo "output $key $((size - sent))"
                tail -c "+$((sent + 1))" "$dir/output" | head -c $((size - sent))
                sent=$size
            fi
            [ "$now" = "$last" ] || echo "state $key $now"
            eval "sent_$key=\$sent last_$key=\$now"
            case $now in running|daemon*) ;; *) ended="$ended$key " ;; esac
        done
        # The app closes this input when it leaves the page.
        code=0
        read -r -t 0.4 line || code=$?
        [ $code != 1 ] || exit 0
    done
}

command=${1-}
[ $# = 0 ] || shift
case $command in
list)
    echo "SU=$(command -v su || :)"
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
    if ! tar --numeric-owner -xpzf "$2" || [ ! -d rootfs/usr ] || [ "$(format_of)" = 0 ]; then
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
    from=$(format_of)
    [ -d rootfs/usr ] && [ "$from" != 0 ] || die "There is no installation in $1 that this version knows"
    [ "$from" -le $format ] || die "$1 has format $from. Use a newer version of DCAU"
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

    # A running tree keeps its mounts. The previous launcher stays, as
    # launch.old or under its own name.
    rm -f launch.old
    if [ -e launch ]; then cp -p launch launch.old; fi
    if [ -e dcau.fstab ] && [ ! -e mount.fstab ]; then cp -p dcau.fstab mount.fstab; fi
    mv launch.new launch
    # --configure checks the tree first, so a refusal leaves it unchanged.
    if ! ./launch --configure </dev/null ||
        ! { [ "$from" = $format ] || ./launch /bin/sh -c "$migrate" </dev/null; }; then
        if [ -e launch.old ]; then mv launch.old launch; else rm launch; fi
        die "Configuration failed. The previous launcher is back"
    fi

    # The Debian fields keep describing the tree as it was installed.
    { [ ! -f payload.info ] || grep -vE '^(FORMAT_VERSION|DCAU_VERSION|REVISION)=' payload.info || :
      echo "FORMAT_VERSION=$format"
      echo "$version"; } >payload.info.new
    chmod 0644 payload.info.new
    mv payload.info.new payload.info
    echo "Upgraded $1"
    echo "$version" ;;

send)
    enter "$1"
    android=--no-android
    [ "$2" = no ] || android=
    forget 20
    mkdir -p -m 0700 commands
    # Names sort by time.
    new=commands/$(date +%s%N)
    mkdir "$new"
    cat /proc/sys/kernel/random/boot_id >"$new/boot"
    : >"$new/output"
    # The launcher's PID is the ID of the session. The command file comes last
    # because it makes the command visible to watch.
    setsid sh -c '
        dir=$1 line=$2
        shift 2
        ./launch "$@" /usr/bin/env HOME=/root USER=root LOGNAME=root SHELL=/bin/bash TERM=dumb \
            DEBIAN_FRONTEND=noninteractive \
            /bin/bash -lc "cd; eval \"\$1\"" bash "$line" >"$dir/output" 2>&1 </dev/null &
        echo $! >"$dir/id"
        printf "%s" "$line" | tr "\n" " " >"$dir/command.new"
        mv "$dir/command.new" "$dir/command"
        status=0
        wait $! || status=$?
        echo $status >"$dir/status"
    ' sh "$new" "$3" $android </dev/null >/dev/null 2>&1 &
    until [ -f "$new/command" ]; do sleep 0.05; done
    cat "$new/id" ;;

watch)
    enter "$1"
    watch ;;

clear)
    enter "$1"
    forget 0 ;;

start)
    enter "$1"
    if [ "$2" = no ]; then ./launch --no-android --start </dev/null; else ./launch --start </dev/null; fi ;;

stop)
    enter "$1"
    ./launch --stop ${2:+"$2"} </dev/null ;;

configure)
    enter "$1"
    ./launch --configure </dev/null ;;

backup)
    enter "$1"
    require_off "$1"
    exec tar --numeric-owner --exclude='rootfs/dev/*' -czf - $(ls -A | grep -vx commands) ;;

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

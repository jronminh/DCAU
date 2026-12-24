#!/system/bin/sh
# Run as Android root: sh device-test.sh SCRIPT_DIR PAYLOAD LAUNCH
# Creates and deletes dcau-test-a, -b and -l. Leaves all other trees alone.
script=$1 payload=$2 launch=$3 fail=0 D=/data/local/chroot
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
do_() { c=$1; shift; sh "$script"/*/"$c.sh" "$@" </dev/null; }
field() { # TREE KEY, from list.sh or info.sh
    case $2 in
        STATE|DCAU_VERSION) do_ list | awk -v t="$1" -v k="$2" -F= '/^TREE=/{on=($2==t)} on && $1==k {print $2; exit}' ;;
        *) do_ info "$1" | sed -n "s/^$2=//p" ;;
    esac
}
others=$(ls -A "$D" | grep -vxE 'dcau-test-([abl]|b.patch)')
a=dcau-test-a b=dcau-test-b
sum_of() { sha256sum <"$1" | cut -d" " -f1; }
version() { sed -i "s/^DCAU_VERSION=.*/DCAU_VERSION=$1/" $D/$b/payload.info; }

ok "install" 'do_ install $a "$payload" && [ "$(field $a STATE)" = off ]'
ok "existing trees are not overwritten" '! do_ install $a "$payload" 2>/dev/null && [ "$(field $a STATE)" = off ]'
echo junk >junk
ok "a bad archive leaves nothing" 'do_ install $b "$PWD/junk" 2>&1 | grep -q "archive is damaged" && [ ! -e $D/$b ] && [ ! -e $D/$b.patch ]'
mkdir -p broken/rootfs/usr; echo DCAU_VERSION=0 >broken/payload.info; cp "$launch" broken/launch
tar -C broken -czf broken.tar.gz payload.info launch rootfs; rm -r broken
ok "a tree that does not run leaves nothing" '! do_ install $b "$PWD/broken.tar.gz" 2>/dev/null && [ ! -e $D/$b ] && [ ! -e $D/$b.patch ]'
rm broken.tar.gz
# Kill the script and tar together, as when the phone turns off.
setsid sh "$script/setup/install.sh" $b "$payload" </dev/null >/dev/null 2>&1 & pid=$!
until [ -d $D/$b.patch/rootfs/usr ]; do sleep 0.02; done
kill -9 -$pid; wait $pid 2>/dev/null
ok "an interrupted installation is not a tree" '[ -d $D/$b.patch ] && [ ! -e $D/$b.patch/launch ] && [ ! -e $D/$b ] && ! do_ list | grep -q "^TREE=$b"'
ok "names of temporary trees are refused" '! do_ install $b.patch "$payload" 2>/dev/null && ! do_ delete $b.patch 2>/dev/null && [ -d $D/$b.patch ]'
ok "another tree can be installed meanwhile" 'do_ install dcau-test-l "$payload" >/dev/null && [ "$(field dcau-test-l STATE)" = off ] && [ -d $D/$b.patch ] && do_ delete dcau-test-l'
ok "the name can be used again" 'do_ install $b "$payload" >/dev/null && [ "$(field $b STATE)" = off ] && [ ! -e $D/$b.patch ] && do_ delete $b'
ok "bad names are refused" '! do_ install ../x "$payload" 2>/dev/null && ! do_ delete .. 2>/dev/null && ! do_ delete "" 2>/dev/null && ! do_ delete . 2>/dev/null && ! do_ delete "a b" 2>/dev/null'
ok "a missing tree is refused" '! do_ delete dcau-test-none 2>/dev/null'
# The app sends a command like this. The first line of the output is the session ID.
send() { sh -c 'echo $$; exec "$@"' sh $D/$a/launch --no-android /usr/bin/env HOME=/root /bin/bash -lc "cd; eval \"\$1\"" bash "$1" </dev/null; }
ok "output and exit status" 'send "echo \"it'"'"'s\"; echo broken >&2; exit 3" >out 2>&1; [ $? = 3 ] && [ "$(sed 1d out)" = "it'"'"'s
broken" ] && [ "$(field $a STATE)" = off ]'
send "exec sleep 8101" >out & pid=$!; sleep 1
ok "a command turns the tree on" '[ "$(field $a STATE)$(field $a ANDROID)" = onno ]'
ok "sessions are listed" 'do_ info $a | grep -q "^SESSION=$(cat out)	1	sleep 8101"'
ok "no delete or backup while on" '! do_ delete $a 2>/dev/null && ! do_ backup $a >/dev/null 2>&1 && [ -d $D/$a/rootfs/usr ]'
ok "stop one command" '$D/$a/launch --stop $(cat out); ! wait $pid && [ "$(field $a STATE)" = off ]'
mkdir $D/$a/commands # Left by the app of DCAU 0.2.0.
echo mine >$D/$a/rootfs/home/user/note; chown 2000:2000 $D/$a/rootfs/home/user/note
ok "backup" 'do_ backup $a >backup.tar.gz'
ok "restore under another name" 'do_ install $b "$PWD/backup.tar.gz" && [ "$(field $b STATE)" = off ]'
ok "the copy is complete" '(cd $D/$a/rootfs && find . -path ./dev -prune -o -exec stat -c "%a %u:%g %F %N" {} + | sort) >1; (cd $D/$b/rootfs && find . -path ./dev -prune -o -exec stat -c "%a %u:%g %F %N" {} + | sort) >2; cmp 1 2'
ok "commands are not backed up" '[ -d $D/$a/commands ] && [ ! -e $D/$b/commands ]'
ok "the copy works" '[ "$($D/$b/launch runuser -l user -c "cat note" </dev/null)" = mine ]'
own=$(field $b DCAU_VERSION)
echo >>$D/$b/launch # Still runs, but differs from the new launcher.
ok "the same version is left alone" 'do_ upgrade $b "$launch" $(sum_of "$launch") >/dev/null && [ ! -e $D/$b/launch.old ] && ! cmp -s $D/$b/launch "$launch"'
version 99.0.0
ok "a newer version is refused" 'do_ upgrade $b "$launch" $(sum_of "$launch") 2>&1 | grep -q "is newer than" && ! cmp -s $D/$b/launch "$launch"'
version 0.1.9
ok "a damaged launcher is refused" 'do_ upgrade $b "$PWD/junk" $(sum_of "$launch") 2>&1 | grep -q "is damaged" && [ ! -e $D/$b/launch.new ] && [ "$(field $b STATE)" = off ]'
ok "an older version is upgraded" 'do_ upgrade $b "$launch" $(sum_of "$launch") >/dev/null && cmp $D/$b/launch "$launch" && [ -e $D/$b/launch.old ] && grep -qx "DCAU_VERSION=$own" $D/$b/payload.info'
version 0.1.9
ok "an interrupted upgrade runs again" 'do_ upgrade $b "$launch" $(sum_of "$launch") >/dev/null && ! cmp -s $D/$b/launch.old "$launch" && grep -qx "DCAU_VERSION=$own" $D/$b/payload.info'
# A version ending in -dev comes just before the same version without it.
case $own in
    *-dev)
        version ${own%-dev}
        ok "a final version is newer than its dev version" 'do_ upgrade $b "$launch" $(sum_of "$launch") 2>&1 | grep -q "is newer than"'
        version $own ;;
    *)
        version $own-dev
        ok "a dev version is upgraded to the final one" 'do_ upgrade $b "$launch" $(sum_of "$launch") >/dev/null && grep -qx "DCAU_VERSION=$own" $D/$b/payload.info' ;;
esac
mv $D/$b/payload.info info
ok "a tree without payload.info is refused" 'do_ upgrade $b "$launch" $(sum_of "$launch") 2>&1 | grep -q "has no payload.info"'
mv info $D/$b/payload.info
sed -i "s/^LANG=.*/LANG=C/" $D/$b/rootfs/etc/default/locale
ok "configure repairs settings" '$D/$b/launch --configure </dev/null && grep -qx LANG=C.UTF-8 $D/$b/rootfs/etc/default/locale'
mkdir $D/dcau-test-l; ln -s $D/$b/rootfs $D/dcau-test-l/rootfs; cp "$launch" $D/dcau-test-l/launch
ok "a linked rootfs is refused" '! do_ upgrade dcau-test-l "$launch" $(sum_of "$launch") 2>/dev/null && ! do_ list | grep -q dcau-test-l'
rm -r $D/dcau-test-l
ok "info describes a tree" '[ "$(field $b USER)" = user ] && [ "$(field $b LAUNCHER)" = $D/$b/launch ] && [ -n "$(field $b DEBIAN)" ] && [ "$(do_ info $b | tail -n 1)" = END ]'
rm $D/$b/launch
ok "backup without a launcher" '[ "$(field $b STATE)" = unknown ] && do_ backup $b | tar -tzf - | grep -x payload.info >/dev/null'
ok "delete one" 'do_ delete $b && [ ! -e $D/$b ] && [ -d $D/$a/rootfs/usr ]'
ok "start" '$D/$a/launch --no-android --start </dev/null && [ "$(field $a STATE)$(field $a ANDROID)$(field $a STARTED)" = onnoyes ] && $D/$a/launch --stop && [ "$(field $a STATE)" = off ]'
mkdir $D/$a/rootfs/provision; touch $D/$a/rootfs/provision/new
ok "start finishes an installation" '$D/$a/launch --start </dev/null >/dev/null && [ "$(field $a STATE)$(field $a STARTED)" = onyes ] && $D/$a/launch --stop && [ ! -e $D/$a/rootfs/provision ]'
do_ delete $a
ok "other trees are untouched" '[ "$(ls -A "$D")" = "$others" ]'
rm -f junk out id 1 2 backup.tar.gz
[ $fail = 0 ] && echo device-verified
exit $fail

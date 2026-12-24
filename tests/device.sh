#!/system/bin/sh
# Run as Android root: sh device-test.sh DEVICE_SH PAYLOAD LAUNCH
# Creates and deletes trees named dcau-test-*. Leaves all others alone.
script=$1 payload=$2 launch=$3 fail=0 D=/data/local/chroot
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
do_() { sh "$script" "$@" </dev/null; }
field() { do_ list | awk -v t="$1" -v k="$2" -F= '/^TREE=/{on=($2==t)} on && $1==k {sub(/^[^=]*=/,""); print; exit}'; }
others=$(ls "$D" | grep -v ^dcau-test-)
a=dcau-test-a b=dcau-test-b
line="echo \"it's\"; exec sleep 8101"

ok "install" 'do_ install $a "$payload" && [ "$(field $a STATE)" = off ]'
ok "existing trees are not overwritten" '! do_ install $a "$payload" 2>/dev/null && [ "$(field $a STATE)" = off ]'
echo junk >junk
ok "a bad archive leaves nothing" '! do_ install $b junk 2>/dev/null && [ ! -e $D/$b ]'
ok "bad names are refused" '! do_ install ../x "$payload" 2>/dev/null && ! do_ delete .. 2>/dev/null && ! do_ delete "" 2>/dev/null && ! do_ delete . 2>/dev/null && ! do_ delete "a b" 2>/dev/null'
ok "a missing tree is refused" '! do_ delete dcau-test-none 2>/dev/null'
ok "send a command" 'id=$(do_ send $a no "$line") && [ "$(field $a STATE)$(field $a ANDROID)" = onno ]'
ok "sessions are listed" 'do_ list | grep -q "^SESSION=[0-9.]*	1	sleep 8101"'
# Input that stays open for a while, then ends.
watch() { sleep "$1" | sh "$script" watch $a; }
ok "output and exit status" 'do_ send $a no "echo broken >&2; exit 3" >/dev/null; watch 2 >out; grep -q "^broken$" out && grep -q "^state [0-9]* 3$" out && grep -q "^it.s$" out && grep -q "^state [0-9]* running$" out && [ "$(head -n 1 out)" = on ]'
ok "output arrives while watching" '(sleep 1; do_ send $a no "printf one; sleep 1; printf two; exit 4" >/dev/null) & watch 4 >out; wait; grep -Eq "^one(state|output) " out && grep -Eq "^two(state|output) " out && grep -Eq "state [0-9]+ 4$" out'
ok "a daemon outlives its command" 'do_ send $a no "sleep 8102 >/dev/null 2>&1 & exit 0" >id; watch 2 | grep -q "^state [0-9]* daemon 0$" && do_ stop $a $(cat id) && [ "$(field $a STATE)" = on ]'
ok "long output is cut" 'do_ send $a no "head -c 3000000 /dev/zero | tr \\\\0 x" >/dev/null; sleep 2; watch 1 >out; [ $(stat -c %s out) -lt 80000 ]'
ok "clear keeps what runs" 'do_ clear $a && [ "$(ls $D/$a/commands | wc -l)" = 1 ]'
ok "no delete or backup while on" '! do_ delete $a 2>/dev/null && ! do_ backup $a >/dev/null 2>&1 && [ -d $D/$a/rootfs/usr ]'
ok "stop" 'do_ stop $a $id && [ "$(field $a STATE)" = off ]'
echo mine >$D/$a/rootfs/home/user/note; chown 2000:2000 $D/$a/rootfs/home/user/note
ok "backup" 'do_ backup $a >backup.tar.gz'
ok "restore under another name" 'do_ install $b "$PWD/backup.tar.gz" && [ "$(field $b STATE)" = off ]'
ok "the copy is complete" '(cd $D/$a/rootfs && find . -path ./dev -prune -o -exec stat -c "%a %u:%g %F %N" {} + | sort) >1; (cd $D/$b/rootfs && find . -path ./dev -prune -o -exec stat -c "%a %u:%g %F %N" {} + | sort) >2; cmp 1 2'
ok "commands are not backed up" '[ -d $D/$a/commands ] && [ ! -e $D/$b/commands ]'
ok "the copy works" '[ "$($D/$b/launch runuser -l user -c "cat note" </dev/null)" = mine ]'
ok "upgrade" 'do_ upgrade $D/$b "$launch" $(sha256sum <"$launch" | cut -d" " -f1) >/dev/null && [ -e $D/$b/launch.old ]'
ok "a damaged launcher is refused" '! do_ upgrade $D/$b junk $(sha256sum <"$launch" | cut -d" " -f1) 2>/dev/null && [ ! -e $D/$b/launch.new ] && [ "$(field $b STATE)" = off ]'
mkdir $D/dcau-test-l; ln -s $D/$b/rootfs $D/dcau-test-l/rootfs; cp "$launch" $D/dcau-test-l/launch
ok "a linked rootfs is refused" '! do_ upgrade $D/dcau-test-l "$launch" $(sha256sum <"$launch" | cut -d" " -f1) 2>/dev/null && ! do_ configure dcau-test-l 2>/dev/null && ! do_ list | grep -q dcau-test-l'
rm -r $D/dcau-test-l
ok "delete one" 'do_ delete $b && [ ! -e $D/$b ] && [ -d $D/$a/rootfs/usr ]'
ok "start" 'do_ start $a no && [ "$(field $a STATE)$(field $a ANDROID)$(field $a STARTED)" = onnoyes ] && do_ stop $a && [ "$(field $a STATE)" = off ]'
mkdir $D/$a/rootfs/provision; touch $D/$a/rootfs/provision/new
ok "resume" '[ "$(field $a STATE)" = new ] && do_ resume $a >/dev/null && [ "$(field $a STATE)" = off ]'
touch $D/$a/rootfs/provision/new 2>/dev/null || { mkdir $D/$a/rootfs/provision; touch $D/$a/rootfs/provision/new; }
ok "start finishes an installation" 'do_ start $a yes >/dev/null && [ "$(field $a STATE)$(field $a STARTED)" = onyes ] && do_ stop $a && [ ! -e $D/$a/rootfs/provision ]'
do_ delete $a
ok "other trees are untouched" '[ "$(ls "$D")" = "$others" ]'
rm -f junk out id 1 2 backup.tar.gz
[ $fail = 0 ] && echo device-verified
exit $fail

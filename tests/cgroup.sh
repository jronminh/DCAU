#!/system/bin/sh
# Run as Android root from an installed tree. Stops everything in that tree.
tree=$(basename "$PWD")
G=/sys/fs/cgroup/chroot/$tree
fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
start() { # start a session in the background, print nothing
    setsid ./launch "$@" </dev/null >/dev/null 2>&1 &
    last=$!
}
settle() { sleep 1.5; }
now() { date +%s%N | cut -c6-13; } # milliseconds; Android sh has 32-bit integers
timed() { s=$(now); "$@"; rc=$?; ms=$(($(now) - s)); }

./launch --stop
out=$(./launch sh -c 'grep ^0: /proc/self/cgroup; cat /proc/self/oom_score_adj')
echo "$out" | tr '\n' ' '; echo
ok "session has its own group" 'echo "$out" | grep -q "^0::/chroot/$tree/[0-9]"'
ok "oom_score_adj is 0" 'echo "$out" | grep -qx 0'
ok "exit status is kept" './launch sh -c "exit 7"; [ $? = 7 ]'
ok "Android bridge works" '[ "$(./launch getprop ro.product.model)" = "$(getprop ro.product.model)" ]'

# A daemon that outlives the command.
./launch sh -c 'setsid sleep 7101 </dev/null >/dev/null 2>&1 &'
settle; ./launch --list
p=$(pgrep -f '^sleep 7101')
ok "daemon stays in the group" 'grep -q "^0::/chroot/$tree/" /proc/$p/cgroup'
id=$(sed -n 's,^0::/chroot/[^/]*/,,p' /proc/$p/cgroup)
timed ./launch --stop "$id"; echo "stop: $ms ms"
ok "daemon is stopped" '[ $rc = 0 ] && [ ! -d /proc/$p ] && [ ! -d $G/$id ]'

# Two sessions, one stopped.
start sleep 7201; sleep 0.5; start sleep 7202; settle
a=$(pgrep -f '^sleep 7201'); b=$(pgrep -f '^sleep 7202')
./launch --stop $(sed -n 's,^0::/chroot/[^/]*/,,p' /proc/$a/cgroup)
ok "only the chosen session stops" '[ ! -d /proc/$a ] && [ -d /proc/$b ]'
ok "bad IDs are refused" '! ./launch --stop ../uid_0 2>/dev/null && ! ./launch --stop "" 2>/dev/null && ! ./launch --stop .. 2>/dev/null && ! ./launch --stop 999999 2>/dev/null'
ok "refused IDs stop nothing" '[ -d /proc/$b ]'

# Processes that ignore polite signals, and a session that keeps forking.
start bash -c 'trap "" TERM HUP; while :; do sleep 0.1; done'
sleep 0.5
# 20 lineages: each process forks its successor and exits, so PIDs keep changing.
start bash -c 'trap "" TERM HUP; f() { sleep 0.01; f & }; for i in $(seq 20); do f & done; sleep 7501'
settle; ./launch --list
ok "both sessions are running" '[ "$(./launch --list | grep -cE "bash|7501|sleep 0")" -ge 2 ]'
timed ./launch --stop; echo "stop all: $ms ms"
ok "stubborn sessions are killed" '[ $rc = 0 ] && [ -z "$(ls -d $G/*/ 2>/dev/null)" ]'

# The caller can be a member of the tree it stops.
start sleep 7301; settle
( echo 0 >$G/$(ls $G | grep '^[0-9]' | head -1)/cgroup.procs; exec ./launch --stop )
ok "a member can stop the tree" '[ $? = 0 ] && [ -z "$(pgrep -f "^sleep 7301")" ] && [ ! -d $G ]'

# The unprivileged user cannot leave, and nested groups are found.
ok "user cannot leave" '! ./launch runuser -u user -- sh -c "echo 0 >/sys/fs/cgroup/cgroup.procs" 2>/dev/null'
start sh -c 'g=/sys/fs/cgroup$(sed -n s,^0::,,p /proc/self/cgroup)/sub; mkdir $g; echo 0 >$g/cgroup.procs; exec sleep 7401'
settle; ./launch --list
timed ./launch --stop
ok "nested groups are stopped" '[ $rc = 0 ] && [ -z "$(pgrep -f "^sleep 7401")" ] && [ -z "$(ls -d $G/*/ 2>/dev/null)" ]'

# One tree, one set of mounts.
state() { ./launch --status | sed -n 's/^STATE=//p'; }
ns() { ./launch readlink /proc/self/ns/mnt; }
ok "off without processes" '[ $(state) = off ] && ./launch --stop'
start sh -c 'echo shared >/tmp/mark; exec sleep 7501'; settle
ok "on with a process" '[ $(state) = on ] && ./launch --status | grep -qx ANDROID=yes'
ok "later commands join" '[ "$(./launch cat /tmp/mark)" = shared ] && [ "$(ns)" = "$(ns)" ]'
ok "root stays read-only and hidden mounts stay hidden" './launch sh -c "! touch /x 2>/dev/null && test ! -e /data/data && test \$(pwd) = /"'
ok "the joined root is a real chroot" '[ "$(./launch stat -c %d:%i /usr)" = "$(stat -c %d:%i rootfs/usr)" ]'
ok "users log in when joining" '[ "$(./launch runuser -l user -c "id -un" </dev/null)" = user ]'
ok "the filter applies when joining" './launch perl -e "syscall(219,1,0,0,0,0); exit !\$!{EPERM}"'
ok "configure works while on" './launch --configure'
ok "the other kind is refused" '! ./launch --no-android true 2>/dev/null'
start unshare -m sleep 7502; settle
# The kernel reuses namespace numbers, so look for the old /tmp instead.
./launch --stop $(sed -n 's,^0::/chroot/[^/]*/,,p' /proc/$(pgrep -f '^sleep 7501')/cgroup)
ok "a private namespace is not joined" '[ -n "$(pgrep -f "^sleep 7502")" ] && [ $(state) = busy ] && ./launch test ! -e /tmp/mark'
./launch --stop
ok "off again, with a new /tmp" '[ $(state) = off ] && ! ./launch test -e /tmp/mark'

# A tree without a command.
status() { ./launch --status | sed -n "s/^$1=//p"; }
timed ./launch --start; echo "start: $ms ms"
ok "start keeps the tree on" '[ $rc = 0 ] && [ $(status STATE) = on ] && [ $(status STARTED) = yes ]'
./launch sh -c 'echo kept >/tmp/mark'
ok "start again changes nothing" './launch --start && [ $(./launch --list | sed 1d | wc -l) = 1 ] && [ "$(./launch cat /tmp/mark)" = kept ]'
ok "it does not hold the caller" '[ "$(./launch --start; echo done)" = done ]'
h=$(pgrep -f '^./launch --start')
ok "it keeps only its lock open" '[ "$(ls /proc/$h/fd | wc -l)" = 4 ]'
ok "it is a session" './launch --stop $(./launch --list | sed -n "s/	.*--start$//p") && [ $(state) = off ]'
start sleep 7801; settle
ok "a running tree is not started" '[ $(status STARTED) = no ]'
./launch sh -c 'echo mine >/tmp/mark'; ./launch --start
./launch --stop $(sed -n 's,^0::/chroot/[^/]*/,,p' /proc/$(pgrep -f '^sleep 7801')/cgroup)
ok "start works while on" '[ $(status STARTED) = yes ] && [ "$(./launch cat /tmp/mark)" = mine ]'
./launch --stop
ok "stop ends it" '[ $(state) = off ]'
./launch --no-android --start
ok "start without Android" '[ $(status ANDROID) = no ] && [ $(status STARTED) = yes ]'
./launch --stop
i=0; while [ $i -lt 10 ]; do ./launch --start & i=$((i + 1)); done; wait
ok "10 parallel starts leave one" '[ $(./launch --list | sed 1d | wc -l) = 1 ]'
./launch --stop

# Another installation with the same Debian files keeps its own processes.
other=$PWD-other; mkdir -m 700 "$other" && cp launch "$other/" && ln -s "$PWD/rootfs" "$other/rootfs"
start sleep 7601; "$other/launch" sleep 7602 </dev/null >/dev/null 2>&1 & settle
ok "trees are listed apart" '[ $(./launch --list | sed 1d | wc -l) = 1 ] && "$other/launch" --list | grep -q "sleep 7602"'
./launch --stop
ok "stopping one tree spares the other" '[ -z "$(pgrep -f "^sleep 7601")" ] && [ -n "$(pgrep -f "^sleep 7602")" ]'
"$other/launch" --stop; rm -r "$other/mnt" "$other/launch" "$other/rootfs"; rmdir "$other"

# Launchers racing to create and prune groups.
i=0; bad=0; pids=
while [ $i -lt 30 ]; do ./launch /bin/true & pids="$pids $!"; i=$((i + 1)); done
for p in $pids; do wait $p || bad=$((bad + 1)); done
ok "30 parallel launches ($bad failed)" '[ $bad = 0 ]'
i=0; while [ $i -lt 20 ]; do start sh -c 'readlink /proc/self/ns/mnt >>/tmp/ns; exec sleep 7701'; i=$((i + 1)); done; settle
ok "20 parallel launches build one tree" '[ "$(./launch sh -c "wc -l </tmp/ns; sort -u /tmp/ns | wc -l" | xargs)" = "20 1" ]'
./launch --stop
[ $fail = 0 ] && echo cgroup-verified
exit $fail

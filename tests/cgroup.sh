#!/system/bin/sh
# Run as Android root from an installed tree. Stops every DCAU session.
G=/sys/fs/cgroup/chroot
fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
start() { # start a session in the background, print nothing
    setsid ./launch "$@" </dev/null >/dev/null 2>&1 &
    last=$!
}
stop_all() { # every listed session; keep the last failure
    r=0
    for g in $(./launch --list | sed 1d | cut -f1); do ./launch --stop $g || r=1; done
    return $r
}
settle() { sleep 1.5; }
now() { date +%s%N | cut -c6-13; } # milliseconds; Android sh has 32-bit integers
timed() { s=$(now); "$@"; rc=$?; ms=$(($(now) - s)); }

stop_all
out=$(./launch sh -c 'grep ^0: /proc/self/cgroup; cat /proc/self/oom_score_adj')
echo "$out" | tr '\n' ' '; echo
ok "session has its own group" 'echo "$out" | grep -q "^0::/chroot/[0-9]"'
ok "oom_score_adj is 0" 'echo "$out" | grep -qx 0'
ok "exit status is kept" './launch sh -c "exit 7"; [ $? = 7 ]'
ok "Android bridge works" '[ "$(./launch getprop ro.product.model)" = "$(getprop ro.product.model)" ]'

# A daemon that outlives the command.
./launch sh -c 'setsid sleep 7101 </dev/null >/dev/null 2>&1 &'
settle; ./launch --list
p=$(pgrep -f '^sleep 7101')
ok "daemon stays in the group" 'grep -q "^0::/chroot/" /proc/$p/cgroup'
id=$(sed -n 's,^0::/chroot/,,p' /proc/$p/cgroup)
timed ./launch --stop "$id"; echo "stop: $ms ms"
ok "daemon is stopped" '[ $rc = 0 ] && [ ! -d /proc/$p ] && [ ! -d $G/$id ]'

# Two sessions, one stopped.
start sleep 7201; sleep 0.5; start sleep 7202; settle
a=$(pgrep -f '^sleep 7201'); b=$(pgrep -f '^sleep 7202')
./launch --stop $(sed -n 's,^0::/chroot/,,p' /proc/$a/cgroup)
ok "only the chosen session stops" '[ ! -d /proc/$a ] && [ -d /proc/$b ]'
ok "bad IDs are refused" '! ./launch --stop ../uid_0 2>/dev/null && ! ./launch --stop "" 2>/dev/null && ! ./launch --stop 2>/dev/null && ! ./launch --stop .. 2>/dev/null && ! ./launch --stop 999999 2>/dev/null'
ok "refused IDs stop nothing" '[ -d /proc/$b ]'

# Processes that ignore polite signals, and a session that keeps forking.
start bash -c 'trap "" TERM HUP; while :; do sleep 0.1; done'
sleep 0.5
# 20 lineages: each process forks its successor and exits, so PIDs keep changing.
start bash -c 'trap "" TERM HUP; f() { sleep 0.01; f & }; for i in $(seq 20); do f & done; sleep 7501'
settle; ./launch --list
ok "both sessions are running" '[ "$(./launch --list | grep -cE "bash|7501|sleep 0")" -ge 2 ]'
timed stop_all; echo "stop all: $ms ms"
ok "stubborn sessions are killed" '[ $rc = 0 ] && [ -z "$(ls -d $G/*/ 2>/dev/null)" ]'

# A session that stops itself.
start sh -c 'cat >/tmp/d <&3; chmod 755 /tmp/d; setsid sleep 7301 & /tmp/d --stop $(sed -n s,^0::/chroot/,,p /proc/self/cgroup)' 3<./launch
settle; settle
ok "a session can stop itself" '[ -z "$(pgrep -f "^sleep 7301")" ] && [ -z "$(ls -d $G/*/ 2>/dev/null)" ]'

# The unprivileged user cannot leave, and nested groups are found.
ok "user cannot leave" '! ./launch runuser -u user -- sh -c "echo 0 >/sys/fs/cgroup/cgroup.procs" 2>/dev/null'
start sh -c 'g=/sys/fs/cgroup$(sed -n s,^0::,,p /proc/self/cgroup)/sub; mkdir $g; echo 0 >$g/cgroup.procs; exec sleep 7401'
settle; ./launch --list
timed stop_all
ok "nested groups are stopped" '[ $rc = 0 ] && [ -z "$(pgrep -f "^sleep 7401")" ] && [ -z "$(ls -d $G/*/ 2>/dev/null)" ]'

# Launchers racing to create and prune groups.
i=0; bad=0; pids=
while [ $i -lt 30 ]; do ./launch /bin/true & pids="$pids $!"; i=$((i + 1)); done
for p in $pids; do wait $p || bad=$((bad + 1)); done
ok "30 parallel launches ($bad failed)" '[ $bad = 0 ]'
stop_all
[ $fail = 0 ] && echo cgroup-verified
exit $fail

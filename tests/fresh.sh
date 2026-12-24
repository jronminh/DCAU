#!/bin/sh
# Inside a fresh, disposable tree only. Run with launch /bin/sh -es < tests/fresh.sh.
set -eu
id
test "$(id -u)" = 0
test "$(pwd)" = /
test ! -e /provision
test ! -e /usr/local/sbin/dcau-configure
test "$(readlink /usr/local/bin/getprop)" = /run/android/run
test -x /run/android/run
test -c /dev/binder
mountpoint /mnt/shared
test "$(stat -c %i /mnt/shared)" = "$(stat -c %i /storage/emulated/0)"
awk '$5 ~ /^\/(apex|system|vendor|product|odm|linkerconfig|system_ext)(\/|$)/ {n++; if ($6 !~ /^ro,/) bad++} END {print "Android mounts",n,"rw",bad+0; exit (!n || bad)}' /proc/self/mountinfo
for f in / /proc/sys /dev /dev/block /usr /etc /mnt/shared; do findmnt -no TARGET,OPTIONS "$f"; done
test ! -e /data/data
set -C
: >/etc/dcau-test
set +C
unlink /etc/dcau-test
grep -E 'Seccomp|NoNewPrivs' /proc/self/status
perl -e 'for (430,432) {syscall($_,-1,0,0); die "$!" unless $!{ENOSYS}}
    syscall(219,1,0,0,0,0); die "keyring: $!" unless $!{EPERM}'
grep -q '^session.*pam_keyinit' /etc/pam.d/runuser-l
dpkg --verify login login.defs util-linux passwd | grep -v '/usr/share/' || :
dpkg --audit >/tmp/audit
cat /tmp/audit
test ! -s /tmp/audit
passwd -S root
cat /etc/resolv.conf /etc/timezone
test "$(passwd -S root | cut -d' ' -f2)" = L
grep -qx 'nameserver 1.1.1.1' /etc/resolv.conf
test "$(cat /etc/timezone)" = "$(getprop persist.sys.timezone)"
grep -qx 'Port 2222' /etc/ssh/sshd_config.d/dcau.conf
grep -qx 'user ALL=(ALL:ALL) ALL' /etc/sudoers.d/dcau-user
runuser -l user -c '
    set -e
    id
    test "$(id -u):$(id -g)" = 2000:2000
    getprop ro.product.model
    cmd package path android | grep "^package:"
'
echo verify-done

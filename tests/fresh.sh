#!/bin/sh
# Inside a fresh, disposable tree only. Run with dcau /bin/sh -es < tests/fresh.sh.
set -eu
id
test "$(id -u)" = 0
test "$(pwd)" = /
test ! -e /provision
test -x /usr/local/sbin/dcau-configure
test "$(readlink /usr/local/bin/getprop)" = /.dcau/android
test -x /.dcau/android
test ! -L /etc/service/ssh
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
perl -e 'for (430,432) {syscall($_,-1,0,0); die "$!" unless $!{ENOSYS}}'
dpkg --audit >/tmp/audit
cat /tmp/audit
test ! -s /tmp/audit
passwd -S root
cat /etc/resolv.conf /etc/timezone
test "$(passwd -S root | cut -d' ' -f2)" = L
grep -qx 'nameserver 1.1.1.1' /etc/resolv.conf
test "$(cat /etc/timezone)" = "$(getprop persist.sys.timezone)"
mkdir -p /run/sshd
sshd -T >/tmp/ssh-settings
for line in 'port 2222' 'allowusers user' 'permitrootlogin no' 'passwordauthentication yes' 'pubkeyauthentication yes'; do
    grep -qx "$line" /tmp/ssh-settings
done
grep -E '^(port |allowusers |permitrootlogin |passwordauthentication |pubkeyauthentication )' /tmp/ssh-settings
runuser -l user -c '
    set -e
    id
    test "$(id -u):$(id -g)" = 2000:2000
    getprop ro.product.model
    cmd package path android | grep "^package:"
    if sudo -kn true; then exit 1; fi
    test "$(echo debian | sudo -Sk id -u)" = 0
'
echo verify-done

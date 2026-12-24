#!/system/bin/sh
# Run as Android root from an installed tree. Compares both kinds of session.
fail=0
./launch --stop # The first command after this decides the kind.
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
off() { ./launch --no-android "$@"; }
now() { date +%s%N | cut -c6-13; }
seen='ls -d /system /vendor /apex /linkerconfig /product /system_ext /odm /storage /sdcard /run/android 2>/dev/null | wc -l'

ok "default session has Android" '[ "$(./launch getprop ro.product.model </dev/null)" = "$(getprop ro.product.model)" ] && [ $(./launch sh -c "$seen") -ge 8 ]'
ok "default session has storage" './launch mountpoint -q /mnt/shared'
ok "no Android paths" '[ $(off sh -c "$seen") = 0 ]'
ok "the root looks like Debian's" '[ "$(off ls -A /)" = "$(ls -A rootfs | grep -v ^lost.found)" ]'
ok "nothing hidden is added with Android" '[ -z "$(./launch ls -A / | grep "^[.]")" ]'
ok "no shared storage" '! off mountpoint -q /mnt/shared && [ -z "$(off ls -A /mnt/shared)" ]'
ok "no Android mounts" '! off grep -qE " /(system|vendor|apex|product|odm|storage)[/ ]" /proc/self/mountinfo'
ok "no Android commands" '! off sh -c "command -v getprop" >/dev/null'
ok "no binder" '! off test -e /dev/binderfs/binder'
ok "arguments and status are kept" '[ "$(off printf "%s|" "a b" "")" = "a b||" ] && { off sh -c "exit 7"; [ $? = 7 ]; }'
ok "user can log in" '[ "$(off runuser -l user -c "id -un" </dev/null)" = user ]'
ok "devices, cgroup and root seal remain" 'off sh -c "test -c /dev/null && test -c /dev/urandom && grep -q ^0::/chroot/ /proc/self/cgroup && ! touch /x 2>/dev/null"'
ok "packages install" 'off apt-get update >/dev/null 2>&1 && off apt-get install -y --reinstall hostname >/dev/null 2>&1 && [ -z "$(off dpkg --audit)" ]'
setsid ./launch --no-android sleep 7601 </dev/null >/dev/null 2>&1 &
sleep 0.7
ok "status tells the kind" './launch --status | grep -qx ANDROID=no'
ok "a plain launch joins either kind" '[ $(./launch sh -c "$seen") = 0 ]'
ok "--stop works" './launch --stop && [ -z "$(pgrep -f "^sleep 7601")" ]'
for mode in "" --no-android; do
    s=$(now); i=0; while [ $i -lt 20 ]; do ./launch $mode /bin/true; i=$((i + 1)); done
    echo "$((($(now) - s) / 20)) ms, $(./launch $mode cat /proc/self/mountinfo | wc -l) mounts: launch $mode"
done
[ $fail = 0 ] && echo android-verified
exit $fail

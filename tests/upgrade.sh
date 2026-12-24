#!/system/bin/sh
# Run as Android root in a disposable copy of an installed DCAU 0.1 tree:
#   sh upgrade.sh NEW_LAUNCHER
# Replaces the launcher, runs --configure and lists every changed file.
new=$1 fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
snap() { # type, mode, owner, name; then contents
    (cd rootfs && find . \( -path ./proc -o -path ./dev \) -prune -o \( -type f -o -type l \) -exec stat -c '%a %u:%g %N' {} + | sort
     cd rootfs 2>/dev/null; find etc usr var -type f -exec md5sum {} + | sort -k2)
}
run() { ./dcau "$@" </dev/null; }
before=$(run sh -c 'getent shadow user; cat /etc/resolv.conf; cat /etc/ssh/sshd_config.d/dcau.conf; ls -l /etc/service' | md5sum)
snap >before.txt
cp "$new" dcau.new && chmod 755 dcau.new && cp -p dcau dcau.old && mv dcau.new dcau
ok "new launcher runs the old tree" 'run getprop ro.product.model'
ok "configure" './dcau --configure'
snap >after.txt
echo "changed:"; diff -U0 before.txt after.txt | grep '^[-+][^-+]' | cut -c1-110
after=$(run sh -c 'getent shadow user; cat /etc/resolv.conf; cat /etc/ssh/sshd_config.d/dcau.conf; ls -l /etc/service' | md5sum)
ok "password, DNS and SSH are kept" '[ "$before" = "$after" ]'
ok "script left the tree" '[ ! -e rootfs/usr/local/sbin/dcau-configure ]'
ok "second configure changes nothing" './dcau --configure && snap >again.txt && cmp after.txt again.txt'
ok "packages are intact" '[ -z "$(run dpkg --audit)" ] && run apt-get check >/dev/null'
ok "user logs in" '[ "$(run runuser -l user -c "id -un")" = user ]'
cp -p dcau dcau.next; mv dcau.old dcau
ok "old launcher still works" '[ "$(run runuser -l user -c "id -un")" = user ]'
mv dcau.next dcau
[ $fail = 0 ] && echo upgrade-verified
exit $fail

#!/system/bin/sh
# Run as Android root in a disposable tree of DCAU 0.1 in /data/local/chroot:
#   sh upgrade.sh SCRIPT_DIR NEW_LAUNCHER
# Upgrades it and lists every changed file.
script=$1 new=$2 fail=0
hash=$(sha256sum <"$new" | cut -d' ' -f1)
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
upgrade() { sh "$script/setup/upgrade.sh" "${PWD##*/}" "$new" "$hash" </dev/null; }
run() { ./launch "$@" </dev/null; }
snap() { # type, mode, owner, name; then contents
    # Starting any tree sets the time zone.
    (cd rootfs && find . \( -path ./proc -o -path ./dev \) -prune -o \( -type f -o -type l \) -exec stat -c '%a %u:%g %N' {} + | sort
     cd rootfs 2>/dev/null; find etc usr var home -type f -exec md5sum {} + | sort -k2) | grep -vE 'etc/(timezone|localtime)'
}
kept() { # what belongs to the owner
    (cd rootfs/etc && cat shadow resolv.conf ssh/sshd_config.d/* sudoers.d/dcau-user 2>/dev/null; ls -l runit/runsvdir/current/ 2>/dev/null) | md5sum
}
version() { sed -n 's/^DCAU_VERSION=//p' payload.info; }
before=$(kept) old=$(version)
[ ! -e launch ] || { echo "this tree has the new launcher already"; exit 1; }

ok "the tree is listed as old" 'sh "$script/manage/list.sh" </dev/null | sed -n "/^TREE=${PWD##*/}\$/,/^STATE=/p" | grep -Eq "^STATE=old(-on)?$"'
snap >before.txt
cp rootfs/etc/passwd passwd.bak
sed -i 's/^user:x:2000:/user:x:2001:/' rootfs/etc/passwd
ok "an unsuitable tree is refused" '! upgrade 2>/dev/null'
cat passwd.bak >rootfs/etc/passwd; rm passwd.bak
snap >after.txt
ok "a refusal changes nothing" 'cmp before.txt after.txt && [ "$(version)" = "$old" ] && [ ! -e launch ]'

ok "upgrade" 'upgrade'
snap >after.txt
echo "changed:"; diff -U0 before.txt after.txt | grep '^[-+][^-+]' | cut -c1-110
ok "the version is recorded" './launch --version </dev/null | grep -qx "DCAU_VERSION=$(version)"'
ok "password, DNS, SSH and sudo are kept" '[ "$before" = "$(kept)" ]'
ok "nothing of the old launcher is left" '! grep -l "^# dcau: " rootfs/etc/pam.d/* && ! ls rootfs/usr/local/sbin/*-configure 2>/dev/null && ! ls -l rootfs/usr/local/bin | grep -E "/\.dcau/"'
ok "second upgrade changes nothing" 'upgrade >/dev/null && snap >again.txt && cmp after.txt again.txt'
ok "Android commands work" '[ "$(run getprop ro.product.model)" = "$(getprop ro.product.model </dev/null)" ]'
ok "packages are intact" '[ -z "$(run dpkg --audit)" ] && run apt-get check >/dev/null'
ok "user logs in" '[ "$(run runuser -l user -c "id -un")" = user ]'
rm before.txt after.txt again.txt
[ $fail = 0 ] && echo upgrade-verified
exit $fail

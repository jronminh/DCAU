# Built into the launcher: "launch --configure" and the first run execute it in Debian.
# Every step can run again. Only --first-install sets the password, DNS and SSH.
set -eu
export HOME=/root LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive
umask 022
die() { echo "configure: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run as root inside Debian"
case $#:${1-} in
    0:) first=no ;;
    1:--first-install) first=yes ;;
    *) die "unexpected arguments" ;;
esac
# Check both directions before making changes to an existing installation.
account=$(getent passwd user || :)
if [ -n "$account" ]; then
    IFS=: read -r name pass uid gid gecos home shell <<EOF
$account
EOF
    [ "$uid:$gid:$home:$shell" = 2000:2000:/home/user:/bin/bash ] ||
        die "user must have UID:GID 2000:2000, home /home/user and shell /bin/bash"
fi
# Android's shell UID, so Android services accept calls from user.
owner=$(getent passwd 2000 || :)
[ "$owner" = "$account" ] || die "UID 2000 conflicts with an existing account"

group() {
    entry=$(getent group "$1" || :)
    owner=$(getent group "$2" || :)
    [ "$entry" = "$owner" ] || die "group $1 conflicts with GID $2"
    if [ -z "$entry" ]; then groupadd -g "$2" "$1"; fi
}
# Android's groups under Debian names. user is in the first list only; the
# reasons are in spec/users.md.
default='aid_graphics:1003 aid_input:1004 aid_audio:1005 aid_camera:1006
    aid_usb:1018 aid_inet:3003 aid_readproc:3009'
optional='aid_log:1007 aid_adb:1011 aid_media:1013 aid_sdcard_rw:1015
    media_rw:1023 aid_mtp:1024 aid_sdcard_r:1028 aid_ext_data_rw:1078
    aid_ext_obb_rw:1079 aid_net_bt_admin:3001 aid_net_bt:3002
    aid_net_bw_stats:3006 aid_uhid:3011 aid_readtracefs:3012 everybody:9997'
for entry in $default $optional; do group "${entry%:*}" "${entry#*:}"; done
group user 2000
[ "$(id -g _apt)" = 3003 ] || usermod -g aid_inet _apt

# Keep comments and unrelated local settings.
setting() {
    file=$1 key=$2 line=$3 pattern="^[[:space:]]*$2([[:space:]]|=)"
    if [ -f "$file" ] && grep -Eq "$pattern" "$file"; then
        if grep -E "$pattern" "$file" | grep -Fxv "$line" >/dev/null; then
            sed -Ei "s|^[[:space:]]*$key([[:space:]=].*)$|$line|" "$file"
        fi
    else
        echo "$line" >> "$file"
    fi
}
for kind in UID GID; do
    setting /etc/login.defs "${kind}_MIN" "${kind}_MIN 8000"
    setting /etc/login.defs "${kind}_MAX" "${kind}_MAX 8999"
    [ -f /etc/adduser.conf ] || continue # Creating it would conflict with the package.
    setting /etc/adduser.conf "FIRST_$kind" "FIRST_$kind=8000"
    setting /etc/adduser.conf "LAST_$kind" "LAST_$kind=8999"
done

if [ -z "$account" ]; then
    useradd -m -d /home/user -u 2000 -g user -s /bin/bash -p '*' user
elif [ ! -d /home/user ]; then
    install -d -o user -g user -m 0750 /home/user
fi
for entry in $default; do
    case " $(id -G user) " in
        *" ${entry#*:} "*) ;;
        *) usermod -aG "${entry%:*}" user ;;
    esac
done
shadow=$(getent shadow root)
case $shadow in
    'root:!'*|'root:*'*) ;;
    *) passwd -l root ;;
esac

# sudo is optional. The rule is ready for when it is installed.
[ -d /etc/sudoers.d ] || mkdir -m 0750 /etc/sudoers.d
rule='user ALL=(ALL:ALL) ALL'
sudoers=/etc/sudoers.d/dcau-user
if ! echo "$rule" | cmp -s "$sudoers" -; then
    # sudo ignores dotted names until the checked rule is ready.
    echo "$rule" > "$sudoers.new"
    chmod 0440 "$sudoers.new"
    if command -v visudo >/dev/null; then visudo -cf "$sudoers.new"; fi
    mv "$sudoers.new" "$sudoers"
fi
[ "$(stat -c %a "$sudoers")" = 440 ] || chmod 0440 "$sudoers"

write() {
    printf '%s\n' "$2" | cmp -s "$1" - || printf '%s\n' "$2" > "$1"
}
# The launcher blocks new session keyrings, so Debian's PAM files can stay as
# shipped. Undo the edits of DCAU 0.1 and of graft, its earlier name.
for file in /etc/pam.d/*; do
    if grep -Eq '^# (dcau|graft): ' "$file"; then sed -Ei 's/^# (dcau|graft): //' "$file"; fi
done

setting /etc/default/locale LANG LANG=C.UTF-8
setting /etc/environment LANG LANG=C.UTF-8
write /etc/profile.d/dcau-lang.sh 'export LANG=C.UTF-8'
write /etc/hostname localhost
if ! grep -Eqs '^127\.0\.0\.1[[:space:]]+([^#]*[[:space:]])?localhost([[:space:]]|$)' /etc/hosts; then
    echo '127.0.0.1 localhost' >> /etc/hosts
fi
write /usr/sbin/policy-rc.d '#!/bin/sh
exit 101'
[ "$(stat -c %a /usr/sbin/policy-rc.d)" = 755 ] || chmod 0755 /usr/sbin/policy-rc.d
mkdir -p /mnt/shared

# Android commands by name. The launcher writes the script at each start.
for name in am pm cmd svc getprop dumpsys logcat settings content screencap input wm; do
    link=/usr/local/bin/$name
    case $(readlink "$link" || :) in
        /run/android/run) ;;
        /.dcau/android) ln -sfn /run/android/run "$link" ;; # DCAU 0.1
        *) ln -s /run/android/run "$link" ;;
    esac
done

# DCAU 0.1 installed this script in the tree.
rm -f /usr/local/sbin/dcau-configure

# Maintenance must preserve the owner's password, DNS and SSH switch.
[ "$first" = yes ] || exit 0
if [ -L /etc/service/ssh ]; then unlink /etc/service/ssh; fi
echo 'user:debian' | chpasswd
write /etc/resolv.conf 'nameserver 1.1.1.1
nameserver 8.8.8.8'
# These settings wait for openssh-server, which is optional too.
mkdir -p /etc/ssh/sshd_config.d
write /etc/ssh/sshd_config.d/dcau.conf 'Port 2222
AllowUsers user
PermitRootLogin no
PasswordAuthentication yes
PubkeyAuthentication yes
KbdInteractiveAuthentication no'
if command -v sshd >/dev/null; then mkdir -p /run/sshd; sshd -t; fi
tr -d - </provision/uuid >/etc/machine-id
touch /provision/complete

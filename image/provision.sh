#!/bin/sh
# First use only, inside the installation root.
set -eu
export HOME=/root LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive
export LIBMOUNT_FORCE_MOUNT2=always
/debootstrap/debootstrap --second-stage
apt-get clean
cat >>/etc/apt/sources.list <<'EOF'
deb https://deb.debian.org/debian trixie-updates main
deb https://security.debian.org/debian-security trixie-security main
EOF
dcau-configure --first-install
tr -d - </provision/uuid >/etc/machine-id
touch /provision/complete

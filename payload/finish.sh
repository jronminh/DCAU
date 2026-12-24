#!/bin/sh
# Build step, run once inside the new tree on arm64: configure the packages,
# then drop everything apt can fetch again and everything unique to a machine.
set -eu
export HOME=/root LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive
export LIBMOUNT_FORCE_MOUNT2=always
/debootstrap/debootstrap --second-stage
# apt checks signatures itself, so plain HTTP works before ca-certificates.
cat >/etc/apt/sources.list <<'EOF'
deb http://deb.debian.org/debian trixie main
deb http://deb.debian.org/debian trixie-updates main
deb http://security.debian.org/debian-security trixie-security main
EOF
# Translated package descriptions would double the download of apt update.
echo 'Acquire::Languages "none";' >/etc/apt/apt.conf.d/90languages
apt-get clean
rm -rf /var/lib/apt/lists/* /var/cache/apt/*.bin /var/cache/debconf/*-old \
    /var/lib/dpkg/*-old /var/cache/ldconfig/aux-cache /etc/machine-id \
    /usr/share/man/* /usr/share/info/* /usr/share/locale/*
find /var/log -type f -delete
find /usr/share/doc -mindepth 1 ! -type d ! -name copyright -delete
find /usr/share/doc -mindepth 1 -type d -empty -delete

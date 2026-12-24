#!/bin/sh
# First use only, inside the installation root. Needs no network.
# Every step can run again after an interruption.
set -eu
export HOME=/root LANG=C.UTF-8 DEBIAN_FRONTEND=noninteractive
dcau-configure --first-install
tr -d - </provision/uuid >/etc/machine-id
touch /provision/complete

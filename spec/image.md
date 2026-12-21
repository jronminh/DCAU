# Debian image

## Payload and first use

[package.sh](../package.sh) builds one format 2 archive on an x86-64
Debian host. It compiles the Android launcher with the Linux NDK for
arm64 API 26 and runs [image/build.sh](../image/build.sh) to prepare
Debian. The archive has three top-level entries.

| Entry | Purpose |
| --- | --- |
| `dcau` | Native launcher, mode 0755 |
| `payload.info` | Build metadata, mode 0644 |
| `rootfs/` | Debian stage 1, cached packages and installer |

The [ADB installer](../install/adb.sh) checks the transferred archive
against the host SHA-256, extracts it with numeric ownership and permissions
preserved, then runs `./dcau true`. For manual deployment, extract into a
fresh [installation directory](location.md) as root and run the same command.

[main.c](../runtime/main.c) selects the startup path using files under
`rootfs/provision/`. The following cases are listed in priority order.

| State | Action |
| --- | --- |
| `complete` is a regular file | Remove the provisioning area before mounting, then run the requested workload. |
| `started` exists without completion | Stop and preserve diagnostics. |
| Fresh provisioning directory | Create `started/`, record a UUID and run `/provision/install` instead of the requested command. |
| Provisioning directory absent | Assemble the [normal runtime tree](tree-layout.md) and run the requested workload. |

Installation binds the writable Debian tree directly with `dev,suid` and
uses a temporary tmpfs for `/dev`. It skips the normal Android mounts and
optional configuration. [provision.sh](../image/provision.sh) completes
debootstrap offline, cleans the package cache, adds update and security
sources, applies initial settings and writes `/etc/machine-id` from the UUID.
It creates `complete` last. If provisioning fails, inspect
`rootfs/provision/install.log` and retry in a fresh directory.

## Build inputs

To build the Debian tree alone, run `sh image/build.sh /absolute/path/rootfs`
as root with a new destination on a Linux filesystem. The host runs
`debootstrap --foreign` for Debian 13 (trixie) arm64 minbase with
`ca-certificates`, `tzdata`, `sudo`, `runit` and `openssh-server`.
It removes the copied host hostname and resolver settings.

`payload.info` records `NAME=dcau`, `FORMAT_VERSION=2`, `DCAU_VERSION`
from [VERSION](../VERSION), architecture, Debian version, codename,
variant, UTC build date and source revision. Debian version and codename
come from `rootfs/usr/lib/os-release`. Set `REVISION` to override the short
Git HEAD revision, which defaults to `unknown` if unavailable. This file
describes the original archive even after Debian upgrades.

## Maintenance

[dcau-configure](../image/configure) manages accounts, Android command
links, PAM and system defaults. Only provisioning passes `--first-install`.
Later runs preserve the user's password, DNS settings and SSH service link.
Use Debian's package manager to update an existing installation.

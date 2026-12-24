# Payload

## Contents

The installation archive has three top-level entries.

| Entry | Purpose |
| --- | --- |
| `launch` | Native launcher, mode 0755 |
| `payload.info` | Build metadata, mode 0644 |
| `rootfs/` | Configured Debian minbase tree |

## Installation

[install.sh](../script/setup/install.sh) installs an archive or a backup as
`/data/local/chroot/NAME`. The app and [adb/install.sh](../adb/install.sh) run it.

1. Extract into `NAME.patch`, with numeric ownership and permissions preserved.
   What an earlier attempt with this name left there is deleted.
2. Run the launcher of the archive once, which configures a new payload, and
   once more to run a command in Debian.
3. Rename `NAME.patch` to `NAME`. If a step fails, delete it.

An interrupted installation is never listed as a tree. To install by hand
instead, extract into a fresh [installation directory](location.md) as root and
run `./launch true`.

## First use

[provision.c](../runtime/provision.c) selects the startup path using files
under `rootfs/provision/`.

| State | Action |
| --- | --- |
| Directory absent or empty | Run the requested workload. |
| `complete` exists | Remove the directory, `complete` last, then run the workload. |
| Another launcher holds the lock | Refuse to start. |
| Any other content | Configure Debian instead of running the requested command. |

First use needs no network. It binds the Debian tree directly with
`dev,suid`, mounts a temporary `/dev` and `/proc`, and runs the
[configuration](#configuration) with `--first-install`. That run also sets
the password, DNS, SSH settings and `/etc/machine-id`, then creates
`complete`. An interrupted run starts again on the next invocation and
keeps its UUID. The output is appended to `rootfs/provision/install.log`.

If `rootfs/provision/install` exists, the launcher runs it in place of the
configuration. The tests use this hook.

## Configuration

[configure.sh](../runtime/configure.sh) is compiled into the launcher and
passed to Debian's `sh`. It runs on first use and on `./launch --configure`,
never during a normal start. It manages accounts, UID ranges, Android
command links, locale and `policy-rc.d`. Every step can run again. Later
runs preserve the password, DNS and SSH settings.

Run it after installing `adduser`, whose default UIDs belong to Android.

## Upgrades

The app and [adb/upgrade.sh](../adb/upgrade.sh) run
[upgrade.sh](../script/setup/upgrade.sh). It compares `DCAU_VERSION` in
`payload.info` with the version of the new launcher.

| Tree | Result |
| --- | --- |
| Older | Upgraded |
| Same version | Left alone |
| Newer, or without `payload.info` | Refused |

A version with a suffix, such as `0.3.0-dev`, comes just before the same version
without it.

It replaces `launch` by rename and runs `./launch --configure`, which checks
the tree before it changes anything. Then it removes what DCAU 0.1 needed in
Debian: changes to PAM files and the old configuration script. It copies
`dcau.fstab` to `mount.fstab`. Last it records `DCAU_VERSION` and `REVISION` in
`payload.info`, so an interrupted upgrade can run again. If a step fails, it
restores the previous launcher; settings that were already changed stay changed.

It refuses a tree whose first use has not finished. Use `apt` to update Debian.

To go back, rename `launch.old` to `launch`. The launcher `dcau` still starts
Debian afterwards but without the Android commands.

## Build

The [release workflow](../.github/workflows/release.yml) builds everything. To
build it yourself, prepare the Debian tree on an arm64 Debian or Ubuntu host
with root, internet access, `debootstrap` and `debian-archive-keyring`.

```sh
sudo sh payload/tree.sh /absolute/path/tree.tar
```

Compile the launcher and join them. This needs the Android NDK r27c for Linux
and no root, and can run on another machine.

```sh
NDK=/path/to/android-ndk-r27c TREE=/path/tree.tar OUT=/path/dcau.tar.gz sh payload/package.sh
```

`NDK=... sh runtime/build.sh launch` compiles the launcher alone.
[android/build.sh](../android/build.sh) puts the archive into the app. Its first
lines list the tools it needs.

### Build inputs


[tree.sh](../payload/tree.sh) runs as root on an arm64 host. It bootstraps
Debian 13 (trixie) minbase and runs [finish.sh](../payload/finish.sh) inside
the tree. That script configures the packages, adds the update and security
sources, and removes package archives, apt lists, logs, manual pages,
translations and documentation except copyright files. apt skips translated
package descriptions through `/etc/apt/apt.conf.d/90languages`.

[package.sh](../payload/package.sh) compiles the launcher with
[runtime/build.sh](../runtime/build.sh) for arm64 API 26 and adds it to the
tree archive. The [release workflow](../.github/workflows/release.yml) runs
the two steps on arm64 and x86-64 machines.

`payload.info` records `NAME=dcau`, `DCAU_VERSION` from
[VERSION](../VERSION), source revision, architecture, Debian version,
codename, variant and UTC build date. Set `REVISION` to override the short
Git HEAD revision, which defaults to `unknown` if unavailable. The Debian
fields describe the original archive even after Debian upgrades.

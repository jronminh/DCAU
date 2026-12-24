# Debian image

## Payload and first use

The installation archive has three top-level entries.

| Entry | Purpose |
| --- | --- |
| `launch` | Native launcher, mode 0755 |
| `payload.info` | Build metadata, mode 0644 |
| `rootfs/` | Configured Debian minbase tree |

The [ADB installer](../install/adb.sh) checks the transferred archive
against the host SHA-256, extracts it with numeric ownership and permissions
preserved, then runs `./launch true`. For manual deployment, extract into a
fresh [installation directory](location.md) as root and run the same command.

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

[upgrade.sh](../install/upgrade.sh) replaces `launch` by rename, runs
`./launch --configure` and updates `DCAU_VERSION` and `REVISION` in
`payload.info`. If configuration fails, it restores the previous launcher.
Settings that were already changed stay changed. It refuses a tree whose
first use has not finished. Use `apt` to update Debian.

To go back, rename `launch.old` to `launch`.

For a tree from 0.1, the upgrade also removes `dcau-configure`, restores
the PAM files, points the command links at `/run/android` and copies
`dcau.fstab` to `mount.fstab`. The old launcher, `dcau`, still starts
Debian afterwards but without the Android commands.

## Build inputs

[build.sh](../image/build.sh) runs as root on an arm64 host. It bootstraps
Debian 13 (trixie) minbase and runs [finish.sh](../image/finish.sh) inside
the tree. That script configures the packages, adds the update and security
sources, and removes package archives, apt lists, logs, manual pages,
translations and documentation except copyright files. apt skips translated
package descriptions through `/etc/apt/apt.conf.d/90languages`.

[package.sh](../package.sh) compiles the launcher with
[runtime/build.sh](../runtime/build.sh) for arm64 API 26 and adds it to the
tree archive. The [release workflow](../.github/workflows/release.yml) runs
the two steps on arm64 and x86-64 machines.

`payload.info` records `NAME=dcau`, `DCAU_VERSION` from
[VERSION](../VERSION), source revision, architecture, Debian version,
codename, variant and UTC build date. Set `REVISION` to override the short
Git HEAD revision, which defaults to `unknown` if unavailable. The Debian
fields describe the original archive even after Debian upgrades.

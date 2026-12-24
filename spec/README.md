# DCAU

The [project goal](goal.md) explains why Android services and devices
remain accessible inside Debian. To install DCAU, start with the
[README](../README.md), or with [ADB and the command line](adb.md).

## From archive to process

| Topic | Scope |
| --- | --- |
| [ADB and the command line](adb.md) | Installing, upgrading and using trees without the app |
| [Payload](payload.md) | Package contents, installation, first use, configuration, upgrades and build |
| [Installation directory](location.md) | File placement and executable-relative paths |
| [Command line](cli.md) | Arguments, credentials, terminal and exec |
| [Tree layout](tree-layout.md) | Mount sources, permissions, shared storage and optional `mount.fstab` |
| [Lifecycle](lifecycle.md) | Sessions, stopping them, what survives between invocations and when Android state is read |

## Inside Debian

| Topic | Scope |
| --- | --- |
| [Environment](environment.md) | Process variables, Android command bridge, OOM score and seccomp |
| [Accounts](users.md) | User IDs, group access, sudo and PAM |
| [Hardware](hardware.md) | Android services and kernel interfaces |
| [Network](network.md) | Android networking and Debian DNS |
| [Services](services.md) | Service management and SSH defaults |

# Tree layout

Turning a tree on creates a mount namespace with recursive slave propagation.
Later invocations [join it](lifecycle.md#one-invocation).
DCAU mounts stay inside the namespace. Changes to shared files and kernel
state can affect Android and survive the last process exiting.

[First use](payload.md#payload-and-first-use) binds `rootfs/` directly with
`dev,suid` and mounts a temporary `/dev` and `/proc`. The rest of this page describes
[normal assembly](../runtime/layout.c).

## Placement

DCAU builds a synthetic root. Android partitions keep their original paths
for Bionic, ART and vendor libraries. Debian supplies the remaining
top-level directories and symlinks. The base layout omits Android's
`/data` and any mirror of the Android root.

| Debian path | Source and policy |
| --- | --- |
| `/` | Private `tree-root` tmpfs, `size=128k,mode=0755`, read-only after assembly |
| `/usr /etc /var /home /root /opt /srv ...` | Bind directories present in `rootfs/` writable with `suid,nodev`. Recreate its top-level symlinks. |
| `/tmp`, `/run`, `/dev/shm` | Separate private writable tmpfs mounts |
| `/run/tree` | Identity of the mount namespace, used to [join the tree](lifecycle.md#choosing-a-process-to-join) |
| `/run/android` | [Android command script and environment](environment.md#selected-android-commands) |
| `/system /vendor /apex /linkerconfig` | Recursive binds at the same paths, read-only including submounts |
| `/product /system_ext /odm` | Follow the ROM layout. Preserve symlinks or recursively bind directories read-only, including submounts. Skip absent optional paths. |
| `/dev` | Plain read-only bind. Device I/O follows node permissions. Cover `/dev/block` with an empty read-only `nodev,nosuid` tmpfs. |
| `/dev/pts`, `/dev/binderfs` | Bind Android's devpts and, when present, binderfs separately with their source access flags |
| `/proc` | Mount procfs for the shared PID namespace. Bind and remount `/proc/sys` read-only to prevent accidental sysctl changes. |
| `/sys` | Plain sysfs bind with source flags for hardware interfaces such as power, thermal and CPU frequency controls |

A read-only parent leaves child mounts unchanged. For recursive read-only
binds, [mount.c](../runtime/mount.c) reads `/proc/self/mountinfo` and
remounts each writable descendant separately.

## Without Android

[layout.c](../runtime/layout.c) builds the base from kernel interfaces and
Debian. [android.c](../runtime/android.c) adds everything a session takes
from Android. `--no-android` skips that second part.

- The partitions `/system`, `/vendor`, `/apex`, `/linkerconfig`,
  `/product`, `/system_ext` and `/odm`.
- `/run/android` with the command wrapper. The links in `/usr/local/bin`
  remain but lead nowhere.
- `/dev/binderfs`, `/storage`, `/sdcard` and the bind on `/mnt/shared`.

The choice is made when the tree turns on. `--no-android` refuses to join a
tree that runs with Android. A launch without the option joins either kind. `/dev`, `/sys` and the kernel mounts below stay, as do the entries
of `mount.fstab`. Older phones without binderfs keep their Binder nodes in
`/dev`. This option reduces clutter and accidents. It is no security
boundary.

## Root tmpfs budget

The root tmpfs has a 128 KiB data limit and holds only directories, links
and mount points. Files the launcher writes go to `/run`. Debian binds,
Android mounts, `/run`, `/tmp` and `/dev/shm` have separate storage.

DCAU adds no names of its own to the root. Without Android it lists the
same entries as a Debian installation. With Android it also holds the
paths that Android programs expect there.

## Selected kernel mounts

Plain binds of `/dev` and `/sys` exclude submounts such as USB FunctionFS
and debugfs. DCAU adds the following mounts when both the Android source
path and filesystem type match. The default target equals the source.
`rw` preserves source restrictions. `ro` adds a read-only restriction.

| Android source | Filesystem | Debian access and placement |
| --- | --- | --- |
| `/sys/fs/selinux` | selinuxfs | rw |
| `/sys/fs/cgroup` | cgroup2 | rw |
| `/dev/cpuctl /dev/cpuset /dev/blkio /dev/memcg` | cgroup | rw |
| `/dev/stune /dev/freezer` | cgroup | rw where present |
| `/acct` | cgroup | rw where present, omitted without Android |
| `/sys/kernel/tracing` | tracefs | ro |
| `/sys/fs/bpf` | bpf | ro |
| `/sys/fs/pstore` | pstore | ro |
| `/sys/fs/fuse/connections` | fusectl | ro |
| `/config` | configfs | ro at `/sys/kernel/config` only |

## Shared storage

At startup DCAU requires an empty `rootfs/mnt/shared`. If Android has
a FUSE mount at `/storage/emulated` and user 0's directory is ready, DCAU
makes that mount private in the new namespace and adds two plain binds.
This leaves separate `Android/data` and `Android/obb` submounts out of
the tree. Otherwise `/mnt/shared` stays empty until a new invocation.

| Debian path | How to provide it |
| --- | --- |
| `/storage/emulated` | Plain bind of Android's FUSE mount at the same path, retaining source flags |
| `/storage/self/primary` | Symlink to `/storage/emulated/0` |
| `/sdcard` | Symlink to `/storage/self/primary` |
| `/mnt/shared` | Plain bind of the tree's `/storage/emulated/0` so Debian tools see a mount point |

Use shared storage to exchange files with Android. Keep workloads that
require Unix modes, links, locks or executable files on Debian storage.

## /dev/shm

DCAU creates the mount point in Android's volatile `/dev` if missing.
The tree mounts a separate tmpfs there with `mode=1777,nosuid,nodev`.

## Binder

A plain bind of `/dev` omits separate binderfs mounts. DCAU binds
`/dev/binderfs` separately when `/dev/binderfs/binder` exists so that
[Android services](hardware.md) remain reachable.

## Optional mounts in mount.fstab

The native launcher reads a trusted, user-written `mount.fstab` beside
the executable each time the tree turns on, after shared storage and before
sealing the root. First-use provisioning skips it. Omit the file to use
the base layout alone.

Each line has four whitespace-separated fields. For example, if these
Android paths exist, a user might add the following mounts.

```fstab
# Android source     Debian target    Type    Options
/data/local/models   /opt/models      none    bind,ro
/data/local/work     /workspace       none    bind,rw
/prism               /prism           none    rbind,ro
```

- Use absolute paths without spaces. A `#` starts a comment. There is
  no escape syntax. The third field must be `none`.
- Choose one of `bind` (directory or regular file) and `rbind` (directory
  including submounts), plus one of `ro` and `rw`. The latter inherits
  source permissions and flags, including any read-only restriction.
  `ro` makes the new view read-only, including recursive submounts.
- Use a target without symlinks, trailing slash, empty components, `.`
  or `..`. Entries run in order. A target cannot hide an existing mount
  at that path or below it, including earlier entries.
- Missing target directories and file placeholders are created where
  writable. Under a persistent directory such as /opt these remain on
  disk. A bad entry stops startup before the command runs and reports
  the line number. Earlier filesystem changes can persist.

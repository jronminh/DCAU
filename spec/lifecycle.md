# Lifecycle

## One invocation

The launcher resolves the [installation](location.md), enters its own
cgroup and creates a mount namespace. It sets recursive slave propagation
before adding any mounts. Android mount events can propagate in, while
DCAU mounts stay inside the namespace.

[First use](image.md#payload-and-first-use) configures Debian. Later
invocations build the [runtime layout](tree-layout.md) and replace
the launcher with the [requested command](cli.md#execution-handoff).
No resident launcher remains to manage the session.

## Sessions

[cgroup.c](../runtime/cgroup.c) creates `/sys/fs/cgroup/chroot/<id>` for
each invocation. The ID is the launcher's PID, with a suffix if an older
session still uses that number. Children stay in the group, including
daemons that start a new session or outlive the command. Apps started
through `am` belong to Android and stay outside.

`--stop` sends SIGTERM, SIGHUP and SIGCONT, waits up to five seconds,
then repeats SIGKILL until the group is empty. It covers groups created
below the session. A session can stop itself. Each launcher removes the
empty groups of finished sessions.

The groups are owned by root, so `user` cannot move a process out. Root
can. Without a cgroup2 mount the launcher prints a warning and starts
the command outside any session.

## What persists

Processes started by the command inherit its mount namespace. A child can
keep that namespace alive after the command exits. The kernel releases
the temporary mounts when the last reference to the namespace goes away.

Each invocation gets a new root tmpfs, `/tmp`, `/run` and `/dev/shm`.
Changes to the underlying Debian files persist and are visible to other
invocations using the same installation. Shared mounts expose live Android
state. Ending the session does not undo writes through them.

DCAU has no boot hook or session manager. Programs share
Android's process list. See [service management](services.md) before
starting daemons inside Debian.

## Clock and time zone

Debian shares Android's kernel clock. Before building a normal runtime
tree, DCAU reads `persist.sys.timezone`. If the zone names a file under
Debian's `/usr/share/zoneinfo`, it updates `/etc/localtime` and
`/etc/timezone` when they differ. It replaces both files by rename, so
sessions can start together. An absent or invalid value leaves both unchanged.

## Shared storage

The launcher checks [shared storage](tree-layout.md#shared-storage)
during assembly. If Android storage becomes available later, start a new
invocation to attach it. DCAU runs no watcher.

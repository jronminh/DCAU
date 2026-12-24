# Lifecycle

## One invocation

The launcher resolves the [installation](location.md) and enters its own
[cgroup](#trees-and-sessions). What follows depends on the tree.

- **Not configured yet:** [first use](payload.md#payload-and-first-use)
  configures Debian and exits.
- **Off:** the launcher creates a mount namespace with recursive slave
  propagation, builds the [runtime layout](tree-layout.md) and runs the
  [requested command](cli.md#execution-handoff). Android mount events can
  propagate in, while DCAU mounts stay inside the namespace.
- **On:** the launcher joins the mount namespace and root of the running
  tree and runs the command there.

A lock on the installation directory lets one launcher build while others
wait to join. No resident launcher remains, except after `--start`.

## Trees and sessions

[cgroup.c](../runtime/cgroup.c) keeps one cgroup per tree, named after the
installation directory, and one below it per invocation.

```text
/sys/fs/cgroup/chroot/debian/        the tree
/sys/fs/cgroup/chroot/debian/16755/  one invocation, a session
```

The tree is on while its cgroup has processes in the tree's mounts. It
turns off when the last one exits, and the kernel releases the mounts. A
daemon keeps its tree on.

`--start` builds the tree without a command and leaves one idle process in
[start.c](../runtime/start.c), because the kernel drops mounts that no
process uses. It can run at any time: on a tree that is on it adds only this
process, and it does nothing if the process is there. The process is a
session, which `--stop` ends with the rest. It holds a lock on `/run/tree`,
from which `--status` reads `STARTED`.

Give installations different directory names, because equal names share a
cgroup.

A session ID is the launcher's PID, with a suffix if an older session still
uses that number. Children stay in the group, including daemons that start
a new session or outlive the command. Apps started through `am` belong to
Android and stay outside.

`--status` prints `KEY=value` lines for programs that manage trees.

| `STATE` | Meaning |
| --- | --- |
| `new` | Extracted, never configured |
| `installing` | First use is running |
| `incomplete` | First use was interrupted. The next invocation resumes it. |
| `off` | Installed, no processes |
| `on` | Running. `ANDROID=yes` or `no` tells the [kind](tree-layout.md#without-android), `STARTED=yes` or `no` whether `--start` keeps it on. |
| `busy` | Processes remain, but none that a new invocation could join |

`--stop` stops the whole tree and `--stop ID` one session. Both send
SIGTERM, SIGHUP and SIGCONT, wait up to five seconds, then repeat SIGKILL
until the group is empty. Groups created below a session are included.
Sessions from launchers before 0.2 have no group and are not found.

The groups are owned by root, so `user` cannot move a process out. Root
can. Without a cgroup2 mount the launcher prints a warning, and every
invocation builds its own mounts.

### Choosing a process to join

cgroups do not hold mounts, so a launcher joins through a process of the
tree. While building, it writes the namespace's identity to `/run/tree`.
A process qualifies if its namespace matches that file and its `/usr` is
the installation's own. This leaves out programs that unshared their
mounts or changed their root. If only such programs remain, the tree is
`busy` and the next invocation builds new mounts beside them.

## What persists

Processes started by the command inherit its mount namespace. A child can
keep that namespace alive after the command exits. The kernel releases
the temporary mounts when the last reference to the namespace goes away.

The root tmpfs, `/tmp`, `/run` and `/dev/shm` are new each time the tree
turns on.
Changes to the underlying Debian files persist and are visible to other
installations that use the same files. Shared mounts expose live Android
state. Stopping the tree does not undo writes through them.

DCAU has no boot hook or session manager. Programs share
Android's process list. See [service management](services.md) before
starting daemons inside Debian.

## Clock and time zone

Debian shares Android's kernel clock. When the tree turns on, DCAU reads `persist.sys.timezone`. If the zone names a file under
Debian's `/usr/share/zoneinfo`, it updates `/etc/localtime` and
`/etc/timezone` when they differ. It replaces both files by rename, so
sessions can start together. An absent or invalid value leaves both unchanged.

## Shared storage

The launcher checks [shared storage](tree-layout.md#shared-storage)
during assembly. If Android storage becomes available later, stop the tree
and start it again to attach it. DCAU runs no watcher.

# Installation directory

Each installation has its own directory. The app and the scripts in
[script](../script/) use `/data/local/chroot`, which must belong to root with
mode 0700. A name has letters, digits, dots, underscores and hyphens, starts
with a letter or digit and does not end in `.patch`, which marks a tree that
is [being installed](payload.md#installation). The launcher itself works in any
directory.

```text
/data/local/chroot/debian/
    launch           Native Android launcher
    launch.old       Previous launcher after an upgrade
    payload.info     Build metadata
    rootfs/          Persistent Debian files
    mount.fstab      Optional user-supplied mounts
    mnt/             Mount point created by the launcher
```

The directory's name identifies the running [tree](lifecycle.md#trees-and-sessions).
Keep the executable beside its matching `rootfs/`. The launcher resolves
its own path through `/proc/self/exe`, so a symlink on the caller's
`PATH` works from any directory. Protect the installation and
[optional configuration](tree-layout.md#optional-mounts-in-mountfstab)
from untrusted writers.

The Debian files share free space with the phone's filesystem. DCAU
mounts the temporary root on `mnt/` in the running tree's namespace.
The underlying directory normally appears empty to Android.

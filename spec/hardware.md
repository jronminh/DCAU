# Hardware access

DCAU shares Android's kernel and devices. The [mount layout](tree-layout.md)
provides two routes from Debian.

| Interface | Use |
| --- | --- |
| Android services over Binder | Use [Android commands](environment.md#selected-android-commands) such as `settings`, `cmd` and `dumpsys` when Android manages the resource. |
| Kernel interfaces in `/dev` and `/sys` | Debian applications can read sysfs attributes or issue device-specific `ioctl` calls directly when the driver and permissions allow. |

The launcher preserves Android partitions and Binder paths. A vendor
library built for Bionic can still require an Android executable to load
it. Available device nodes and driver interfaces depend on the phone.

## Risks

A read-only bind of `/dev` still permits I/O through device nodes.
The base layout hides block devices under `/dev/block`, but sysfs writes
and device commands can change the running phone. Start with reads and
avoid competing with Android for active devices such as cameras or audio.
Access depends on [UID and groups](users.md), SELinux and service policy.

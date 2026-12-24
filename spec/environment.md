# Process environment

## Variables

At [handoff](../runtime/enter.c), DCAU clears the Android environment,
sets `PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`
and preserves `TERM` if set. Debian controls login variables such as
`HOME` and `USER`. [Configuration](image.md#configuration) sets the login
locale to `C.UTF-8`.

## Selected Android commands

The Debian image provides twelve symlinks in `/usr/local/bin` pointing to
`/.android/run`. This lets shells and programs find these commands by
name while keeping Android directories out of the Debian search path.

| Purpose | Commands |
| --- | --- |
| Activities, packages and services | `am`, `pm`, `cmd`, `svc` |
| Properties, diagnostics and logs | `getprop`, `dumpsys`, `logcat` |
| Settings and content providers | `settings`, `content` |
| Display and input | `screencap`, `input`, `wm` |

### Execution

On each start with Android [android.c](../runtime/android.c) writes the Bash
wrapper and `/.android/env` on the [root tmpfs](tree-layout.md#root-tmpfs-budget).
The launcher reads `PATH` from `/proc/1/environ` and collects exports from
`/init.environ.rc` and `/data/system/environ/classpath`. Startup requires
a PATH and absolute values for `BOOTCLASSPATH` and `ANDROID_ROOT`.

The wrapper reads literal `NAME=value` lines and runs the corresponding
`/system/bin/<name>` with that environment and the original arguments.
It preserves the working directory and caller credentials. Android
variables stay local to the command and its children.

Terminals and pipes pass through directly. The wrapper relays regular
files through pipes because Android services can reject Debian file
descriptors. It keeps stdout and stderr separate and waits for output
relays before returning the command status. When reading a loop's input
from a file, redirect unused command stdin from `/dev/null` to prevent
the relay consuming subsequent lines.

## Encryption keys

Android can keep the keys for encrypted storage in the session keyring.
A login that joins a new keyring could then read cached files but not
create any. The seccomp filter refuses `KEYCTL_JOIN_SESSION_KEYRING` with
`EPERM`. Debian's PAM files call it through the optional `pam_keyinit`
and need no changes. Phones with fscrypt v2 policies keep these keys in
the filesystem and do not depend on the filter.

## Out-of-memory score

Magisk's `su` passes on an `oom_score_adj` of -1000, which would protect
memory-intensive Debian processes at the expense of Android apps. The
launcher resets it to 0.

## Mount syscalls

DCAU installs a seccomp filter before entering either root. It returns
`ENOSYS` for `fsopen` and `fsmount` to avoid a Samsung kernel hang. The
filter requires `CAP_SYS_ADMIN` and leaves setuid available for `sudo`.
The [tree build](../image/finish.sh) also sets `LIBMOUNT_FORCE_MOUNT2`
to request the legacy mount interface.

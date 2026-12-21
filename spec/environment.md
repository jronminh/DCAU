# Process environment

## Variables

At [handoff](../runtime/enter.c), DCAU clears the Android environment,
sets `PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`
and preserves `TERM` if set. Debian controls login variables such as
`HOME` and `USER`. [dcau-configure](../image/configure) sets the login
locale to `C.UTF-8`.

## Selected Android commands

The Debian image provides twelve symlinks in `/usr/local/bin` pointing to
`/.dcau/android`. This lets shells and programs find these commands by
name while keeping Android directories out of the Debian search path.

| Purpose | Commands |
| --- | --- |
| Activities, packages and services | `am`, `pm`, `cmd`, `svc` |
| Properties, diagnostics and logs | `getprop`, `dumpsys`, `logcat` |
| Settings and content providers | `settings`, `content` |
| Display and input | `screencap`, `input`, `wm` |

### Execution

On each normal start [android.c](../runtime/android.c) writes the Bash
wrapper and `/.dcau/android.env` on the [root tmpfs](tree-layout.md#root-tmpfs-budget).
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

Android uses the session keyring for encrypted storage. Creating a new
keyring at login can break file creation. The configurator disables
`pam_keyinit` in Debian PAM files. Rerun `sudo dcau-configure` after
installing packages that provide new PAM files.

## Out-of-memory score

The launcher inherits the caller's `oom_score_adj`. A protected Android
root shell can also protect memory-intensive Debian processes.

## Mount syscalls

DCAU installs a seccomp filter before entering either root. It returns
`ENOSYS` for `fsopen` and `fsmount` to avoid a Samsung kernel hang. The
filter requires `CAP_SYS_ADMIN` and leaves setuid available for `sudo`.
[Provisioning](../image/provision.sh) also sets `LIBMOUNT_FORCE_MOUNT2`
to request the legacy mount interface.

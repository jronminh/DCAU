# Device tests

Use an unlocked phone with ADB and root access. Run the host commands
from the repository root in a Debian shell. Select the phone with
`ANDROID_SERIAL` if necessary. The examples use native `adb`.

## Fresh installation

Follow [Install](../README.md#install) using a disposable directory.
Run this check as the first workload after provisioning, before changing
the initial password, DNS or SSH settings. Keep SSH disabled. Android
shared storage must be ready and the phone must have a valid time zone.

```sh
tree=/data/local/chroot/debian
adb shell -T "su -c 'cd $tree && exec ./launch /bin/sh -es'" < tests/fresh.sh
```

Expect exit 0 and `verify-done`. [fresh.sh](fresh.sh) runs inside Debian.
It checks mount permissions, shared storage, the Android bridge, seccomp,
package state, unmodified PAM files and the settings for SSH and sudo.

## Optional mounts

Run [fstab.sh](fstab.sh) from the same installation after the fresh check.
This script runs in the Android root shell. It creates temporary fixtures
and refuses to replace an existing [mount.fstab](../spec/tree-layout.md#optional-mounts-in-mountfstab).

```sh
adb shell -T "su -c 'cd $tree && exec /system/bin/sh -s'" < tests/fstab.sh
```

Expect exit 0 and `fstab-verified`. The test checks file and directory
binds, recursive APEX mounts and write restrictions. It prints expected
line 2 errors for invalid entries and checks that no workload ran.

## Sessions and Android

Run these in the Android root shell from the same installation.

- [cgroup.sh](cgroup.sh) checks `--status`, `--list` and `--stop`, joining a
  running tree, daemons, and processes that ignore signals or keep forking.
  It takes about 40 seconds and **stops everything in the tree**. Expect
  `cgroup-verified`.
- [android.sh](android.sh) compares both kinds of tree. It stops the tree
  and downloads package lists. Expect `android-verified`.

## Interrupted installation

[provision.sh](provision.sh) builds a tiny tree with a fake installer in a
new directory, interrupts it and removes the directory at the end.

```sh
sh provision.sh /path/to/launch /data/local/chroot/debian/rootfs /data/local/chroot/provtest
```

Expect `provision-verified`.

## Scripts

[device.sh](device.sh) checks the scripts in [script](../script/), and the
launcher the way the app calls it. Copy it to the phone as `device-test.sh` and
run it as Android root in a directory with space for a backup. It creates and
deletes the trees `dcau-test-a`, `dcau-test-b` and `dcau-test-l` and leaves all
others alone.

```sh
sh device-test.sh /path/to/script /path/to/dcau.tar.gz /path/to/launch
```

Expect `device-verified`.

## Upgrade from DCAU 0.1

Install the archive of the release v0.1.0-dev as a disposable tree. Run
[upgrade.sh](upgrade.sh) as Android root inside its directory. It lists every
file that changes.

```sh
sh upgrade.sh /path/to/script /path/to/launch
```

Expect `upgrade-verified`.

## Launcher timings

Build [startup.c](startup.c) with the same Linux NDK used for DCAU.

```sh
cc="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android26-clang"
"$cc" -Os -Wall -Wextra -Werror tests/startup.c -o /tmp/startup
```

Place the executable in a trusted, root-only test directory on the phone.
Use two compatible launchers with the same already provisioned `rootfs`
and mount settings. Run as Android root, adjusting both paths.

```sh
./startup /data/local/chroot/base/launch /data/local/chroot/candidate/launch
```

The program alternates launch order, discards two warm-up pairs and prints
20 pairs as CSV (`pair,baseline_ms,candidate_ms`). Each time spans fork
through exit of a launcher running `/bin/true`, including mount setup.
Compare the median of each column. The benchmark stops on a failed command.

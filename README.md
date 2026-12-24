<img src="android/icon.svg" width="96" alt="">

# Debian Chroot-Android Unified Userspace (DCAU)

DCAU runs Debian 13 arm64 on a rooted Android phone. The native `launch`
launcher combines a persistent Debian filesystem with Android partitions,
devices and services. From Debian you can run `apt`, call `getprop` and
use Android commands such as `am`, `pm` and `dumpsys`.

## Requirements

- **Phone:** Android arm64 with root access through `su`. The root shell
  must be able to create mount namespaces, mount filesystems, enter a
  chroot and install a seccomp filter.
- **Launcher build:** any host with the Android NDK r27c for Linux.
- **Tree build:** an arm64 Debian or Ubuntu host with root and internet access.
- **Install from a computer:** ADB (`adb` or `adb.exe`).

Version 0.2 was tested on the LG G8 (LineageOS 21, Android 14) only. Version
0.1 also ran on the Samsung Galaxy S21 FE (Android 15).

## Build

The [release workflow](.github/workflows/release.yml) builds both parts.
To build them yourself, prepare the Debian tree on an arm64 host with
`debootstrap` and `debian-archive-keyring` installed.

```sh
sudo sh image/build.sh /absolute/path/tree.tar
```

Then compile the launcher and join them. This step can run on another
machine and needs no root.

```sh
NDK=/path/to/android-ndk-r27c TREE=/path/tree.tar OUT=/path/dcau.tar.gz sh package.sh
```

`NDK=... sh runtime/build.sh launch` compiles the launcher alone.

## Install

The phone needs root access through `su`. Choose one of the methods below.

### Android app

Download `dcau-installer.apk` from the
[latest release](https://github.com/jronminh/DCAU/releases/latest)
and install it on the phone. The app requires Android 10 or newer. It
contains the payload and does not use the network.

Grant the app root access in Magisk. Magisk 31.1 and newer do not show a
root prompt: open **Superuser > Grant Superuser** and enable DCAU. Older
versions ask when the app first runs `su`.

The app lists every tree in `/data/local/chroot` and whether it is on.
**Install a new tree** in the menu asks for a name and installs the payload
or a backup stored on the phone.

Tap a tree to send it commands. Each one runs as root in its own shell, so
`cd` does not carry over to the next. The output appears as it is written,
and commands keep running when the app closes. Tap an earlier command to
edit it, or the line under a running one to stop it. `clear` forgets the
commands that have ended. Commands get no input; use a terminal or SSH for
interactive programs.

**Launch** builds the tree and keeps it on in the background, like
`launch --start`. Otherwise it is on only while a command or daemon runs. A
restart of the phone turns it off. **Terminate** stops everything in the
tree. The menu has the rest:

- **Info** has the paths of `su`, the launcher and the rootfs, a command that
  opens a shell, and the SSH address while `sshd` runs. Tap one to copy it.
  While the tree is off, **Android inside** chooses whether the app starts it
  with `--no-android`.
- **Upgrade** appears for a tree made by another version of DCAU. It does the
  same as [install/upgrade.sh](#upgrade).
- **Back up** writes `Download/NAME-YYYYMMDD-HHMMSS.tar.gz`. The tree must
  be off, and the app offers to terminate it.
- **Delete** erases the tree with all its files.

A tree started by DCAU 0.1 cannot be stopped from the app. Upgrade it, then
restart the phone. The app source and build script are in
[android](android/). It runs [install/device.sh](install/device.sh) as root.

### ADB

Connect the phone, authorize ADB and choose a **new** directory under a
root-owned parent with mode 0700. Set `ANDROID_SERIAL` if multiple devices
are connected. The installer creates missing directories and refuses to
overwrite an existing installation.

```sh
sh install/adb.sh /mnt/c/path/dcau.tar.gz /data/local/chroot/debian
```

The installer transfers the archive, checks its SHA-256 and configures
Debian on the phone. This needs no network. If it is interrupted, run
`./launch` in the installation directory to resume.
See [first use](spec/image.md#payload-and-first-use).

## Upgrade

DCAU itself is one file, `launch`. Upgrading replaces it and keeps your
Debian files, packages, password, DNS and SSH settings.

```sh
sh install/upgrade.sh /path/to/launch /data/local/chroot/debian
```

Take `launch` from a release or build it. The previous launcher stays
beside it as `launch.old`, or under its own name if that was `dcau` or
`graft`. A running tree keeps its mounts until it stops. If you start DCAU by
path, change the old name to `launch`.
See [upgrades](spec/image.md#upgrades) for going back.

## Use

From an Android root shell after installation, choose a command or enter
a shell.

```sh
cd /data/local/chroot/debian
./launch getprop ro.product.model
./launch runuser -l user           # Debian login
./launch                           # Debian root shell
./launch --no-android              # Debian without Android's files and commands
./launch --status                  # is the tree running?
./launch --list                    # what runs in it
./launch --stop                    # stop everything in it
```

Files in Debian persist between commands. The first command turns the tree
on, later ones join it, and it turns off when the last process exits.
`/tmp` and `/run` last until then. Shared storage appears at `/mnt/shared` when
Android's FUSE mount is ready at launch.

The tree starts with 78 packages, including `apt`. Add what you need.

```sh
./launch apt-get update
./launch apt-get install sudo ca-certificates
```

## Configuration

- **Password:** the account `user` starts with password `debian`.
  **Change it with `passwd` before installing sudo or
  [SSH](spec/services.md#ssh).** With sudo installed, `user` can run any
  command as root.
- For extra mounts, place [mount.fstab](spec/tree-layout.md#optional-mounts-in-mountfstab)
  beside `launch`. The default layout needs no configuration file.
- Use `apt` for Debian updates. Run `./launch --configure` after installing
  `adduser`, so that new accounts avoid Android's UIDs.

## Limitations

DCAU shares Android's kernel, process list and network. Root commands can
affect the entire phone. Use only trusted archives and mount configurations.
DCAU does not start at boot, supervise services or join existing sessions.
Stopping a tree relies on cgroups. A root process can leave its cgroup.

## Documentation

See the [specification](spec/README.md) for the [command interface](spec/cli.md),
[filesystem layout](spec/tree-layout.md) and [Android integration](spec/environment.md).
The design builds on [FHS on Android](https://github.com/jronminh/fhs-on-android/blob/41aa9de48314e67fea80f7a6348b7864349a0185/tree/root.md).

See [device tests and launcher timings](tests/README.md) for verification.

## License

[GPL-3.0](LICENSE).

The robot in the app icon is modified from work created and
[shared by Google](https://developer.android.com/distribute/marketing-tools/brand-guidelines)
and used according to terms described in the
[Creative Commons 3.0 Attribution License](https://creativecommons.org/licenses/by/3.0/).
DCAU is not affiliated with Google, LineageOS or Debian.

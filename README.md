# Debian Chroot-Android Unified Userspace (DCAU)

DCAU runs Debian 13 arm64 on a rooted Android phone. The native `dcau`
launcher combines a persistent Debian filesystem with Android partitions,
devices and services. From Debian you can run `apt`, call `getprop` and
use Android commands such as `am`, `pm` and `dumpsys`.

## Requirements

- **Phone** ? Android arm64 with root access through `su`. The root shell
  must be able to create mount namespaces, mount filesystems, enter a
  chroot and install a seccomp filter.
- **Build host** ? x86-64 Debian or Debian on WSL, root access, internet
  access, Linux Android NDK r27c and ADB (`adb` or `adb.exe`).

DCAU was tested on the LG G8 (Android 14) and Samsung Galaxy S21 FE
(Android 15). The launcher builds the tree without BusyBox or a shell.

## Build

From the repository root on the host, build the Debian payload archive as
root. Set `NDK` to the extracted NDK. Use an absolute output path in an
existing directory. The example uses a Windows drive mounted in WSL.

```sh
NDK=/path/to/android-ndk-r27c OUT=/mnt/c/path/dcau.tar.gz sh package.sh
```

## Install

The phone needs root access through `su`. Choose one of the methods below.

### Android app

Download `dcau-installer.apk` from the
[latest release](https://github.com/jronminh/debian-chroot-android-unified-userspace/releases/latest)
and install it on the phone. The app requires Android 10 or newer.

Grant the app root access in Magisk. Magisk 31.1 and newer do not show a
root prompt: open **Superuser > Grant Superuser** and enable DCAU. Older
versions ask when the app first runs `su`.

- **Install** downloads the latest `dcau.tar.gz` from GitHub, checks its
  SHA-256 and installs it into `/data/local/chroot/debian`.
- **Local file** installs a `.tar.gz` payload or backup stored on the
  phone.
- **Backup** writes a compressed copy of an installed tree to
  `Download/dcau-backup-YYYYMMDD-HHMMSS.tar.gz`.
- **Delete** removes `/data/local/chroot/debian`.

Installation starts in an empty destination; delete an existing tree
first to replace it. On failure the app reports the error and an
incomplete installation can be deleted and retried. The app source and
build script are in [android](android/).

### ADB

Connect the phone, authorize ADB and choose a **new** directory under a
root-owned parent with mode 0700. Set `ANDROID_SERIAL` if multiple devices
are connected. The installer creates missing directories and refuses to
overwrite an existing installation.

```sh
sh install/adb.sh /mnt/c/path/dcau.tar.gz /data/local/chroot/debian
```

The installer transfers the archive, checks its SHA-256 and runs Debian's
offline setup on the phone. On failure, inspect `rootfs/provision/install.log`
if present and retry in a fresh directory. See [first use](spec/image.md#payload-and-first-use).

## Use

From an Android root shell after installation, choose a command or enter
a shell. The first workload cleans up the installer automatically.

```sh
cd /data/local/chroot/debian
./dcau getprop ro.product.model
./dcau runuser -l user           # Debian login
./dcau                           # Debian root shell
```

Files in Debian persist between commands. Each invocation gets a separate
mount namespace. Shared storage appears at `/mnt/shared` when Android's
FUSE mount is ready at launch.

## Configuration

- **SSH** is disabled by default. The account `user` starts with password
  `debian` and has sudo access. **Change it with `passwd` before enabling
  [SSH](spec/services.md#ssh).** Root login over SSH is disabled.
- For extra mounts, place [dcau.fstab](spec/tree-layout.md#optional-mounts-in-dcaufstab)
  beside `dcau`. The default layout needs no configuration file.
- Use `apt` for Debian updates. Run `sudo dcau-configure` after installing
  packages that add PAM configuration files.

## Limitations

DCAU shares Android's kernel, process list and network. Root commands can
affect the entire phone. Use only trusted archives and mount configurations.
DCAU does not start at boot, supervise services or join existing sessions.

## Documentation

See the [specification](spec/README.md) for the [command interface](spec/cli.md),
[filesystem layout](spec/tree-layout.md) and [Android integration](spec/environment.md).
The design builds on [FHS on Android](https://github.com/jronminh/fhs-on-android/blob/41aa9de48314e67fea80f7a6348b7864349a0185/tree/root.md).

See [device tests and launcher timings](tests/README.md) for verification.

## License

[GPL-3.0](LICENSE).

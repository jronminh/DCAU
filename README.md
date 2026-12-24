<img src="android/icon.svg" width="96" alt="">

# DCAU Manager

DCAU Manager runs Debian 13 on a rooted Android phone. Each Debian system is a
**tree**: it keeps its files, packages and accounts, and works beside Android
instead of replacing it. Inside, you can use `apt` as well as Android commands
such as `getprop`, `am` and `pm`.

DCAU stands for Debian Chroot-Android Unified Userspace.

## Requirements

- An arm64 phone with Android 10 or newer
- Root access through Magisk

Version 0.3.0-dev was tested on the Sony Xperia XZ1 Compact (Android 14) only.
Version 0.2 ran on the LG G8 and version 0.1 on the Samsung Galaxy S21 FE.

## Get started

1. Install `dcau-installer.apk` from the
   [latest release](https://github.com/jronminh/DCAU/releases/latest). It
   contains Debian, so nothing else is downloaded.
2. Open Magisk, go to **Superuser > Grant Superuser** and enable DCAU Manager.
   Older versions of Magisk ask when the app starts.
3. Tap <img src="spec/icons/add.svg" width="20" align="absmiddle" alt=""> **Install a new tree**, choose a name and tap **Install**.
4. Tap <img src="spec/icons/play.svg" width="20" align="absmiddle" alt=""> on the card to turn the tree on.

To work in Debian, use a terminal app. **Info** in the <img src="spec/icons/more.svg" width="20" align="absmiddle" alt=""> menu of the
card has a command that logs in as `user`; tap it to copy it. To install packages, open a root shell instead:

```sh
su -c /data/local/chroot/debian/launch
apt update
apt install sudo ca-certificates
```

**Change the password of `user` before installing sudo or
[SSH](spec/services.md#ssh).** It starts as `debian`. Run `passwd user` in the
root shell.

## Manage trees

Every tree has a card with its state, a button to turn it on or off and a menu.

| Menu | What it does |
| --- | --- |
| Send command | Checks processes, disk space, packages, network or Android access |
| Info | Shows paths, the shell command and SSH addresses. **Android inside** chooses whether the tree gets Android's files and commands |
| Upgrade | Brings a tree of an older version to the version of the app. Your files, packages and settings are kept |
| Back up | Saves the tree to Download. Restore it with <img src="spec/icons/add.svg" width="20" align="absmiddle" alt=""> and **From a backup** |
| Delete | Erases the tree with all its files |

A tree stays on when you close the app. Restarting the phone turns it off.

## Install with ADB

You can also install and upgrade trees from a computer, and run everything from
a shell. See [Using ADB and the command line](spec/adb.md).

## Limitations

- DCAU shares Android's kernel, processes and network. It is no security
  boundary: root in Debian is root on the phone. Install only archives you trust.
- It does not start at boot or supervise services.
- After upgrading a tree that DCAU 0.1 had started, restart the phone once.

## More

- [Specification](spec/README.md): how DCAU works
- [Build](spec/payload.md#build): the payload, the launcher and the app
- [Device tests](tests/README.md)

The design builds on [FHS on Android](https://github.com/jronminh/fhs-on-android/blob/41aa9de48314e67fea80f7a6348b7864349a0185/tree/root.md).

## License

[GPL-3.0](LICENSE).

The robot in the app icon is modified from work created and
[shared by Google](https://developer.android.com/distribute/marketing-tools/brand-guidelines)
and used according to terms described in the
[Creative Commons 3.0 Attribution License](https://creativecommons.org/licenses/by/3.0/).
DCAU is not affiliated with Google, LineageOS or Debian.

# Using ADB and the command line

[DCAU Manager](../README.md) does the same with fewer steps. Use this page to
work from a computer or in a shell.

## Requirements

- A shell on Linux or WSL with `adb`, or with `adb.exe` in WSL
- A phone with USB debugging that has authorized the computer, and root access
  through `su` for the ADB shell

Set `ANDROID_SERIAL` if multiple devices are connected. Run the commands from
the repository root. Take `dcau.tar.gz` and `launch` from a
[release](https://github.com/jronminh/DCAU/releases) or
[build them](payload.md#build).

## Install

```sh
sh adb/install.sh /path/to/dcau.tar.gz debian
```

This installs the tree `/data/local/chroot/debian`, or restores a backup under
that name. It checks the SHA-256 after the transfer and needs no network. If it
is interrupted, run it again. See [installation](payload.md#installation).

**Change the [initial password](users.md#accounts) before installing sudo or
[SSH](services.md#ssh).**

## Upgrade

```sh
sh adb/upgrade.sh /path/to/launch debian
```

DCAU itself is one file, `launch`. This replaces it and keeps your files,
packages, password, DNS and SSH settings. See [upgrades](payload.md#upgrades)
for what it changes and how to go back.

Before 0.2 the launcher was called `dcau`. Change scripts that use the old name.

## Use

In an Android root shell on the phone:

```sh
cd /data/local/chroot/debian
./launch                           # Debian root shell
./launch runuser -l user           # Debian login
./launch getprop ro.product.model  # one command
./launch --no-android              # Debian without Android's files and commands
./launch --start                   # keep the tree on
./launch --status                  # is the tree running?
./launch --list                    # what runs in it
./launch --stop                    # stop everything in it
```

The first command turns the tree on, later ones join it, and it turns off when
the last process exits. Files in Debian persist, `/tmp` and `/run` do not.
Shared storage appears at `/mnt/shared` if Android has mounted it by then.
See the [command line](cli.md) for all options.

## Configure

- For extra mounts, place [mount.fstab](tree-layout.md#optional-mounts-in-mountfstab)
  beside `launch`.
- Run `./launch --configure` after installing `adduser`, so that new accounts
  avoid Android's UIDs.

## Without the scripts

The scripts in [script](../script/) run on the phone by themselves, as root.
Each begins with a line that explains its arguments.

```sh
sh script/manage/list.sh
sh script/manage/backup.sh debian >/sdcard/Download/debian.tar.gz
```

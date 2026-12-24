# Users

## Identity and groups

[Configuration](payload.md#configuration) assigns `user` UID and primary GID
2000, home `/home/user` and shell `/bin/bash`. Binder sees Android's shell
UID even for processes started over SSH. SELinux and device permissions
still apply. The account has the following supplementary groups before
using sudo.

| GID | Debian group assigned to `user` | Purpose |
| --- | --- | --- |
| 1003 | `aid_graphics` | Graphics devices |
| 1004 | `aid_input` | Input events |
| 1005 | `aid_audio` | Sound devices |
| 1006 | `aid_camera` | Camera devices exposed by the vendor |
| 1018 | `aid_usb` | USB devices and accessories |
| 3003 | `aid_inet` | Network compatibility |
| 3009 | `aid_readproc` | Process visibility on Android procfs |

Configuration adds missing memberships and preserves extra ones. It
defines optional Android groups without granting them to `user`. Access to
[shared storage](tree-layout.md#shared-storage) uses the FUSE view. Any
writes allowed there affect real files on the phone.

## Accounts

`./launch` starts a root shell. Use `./launch runuser -l user` for a Debian
login. The root password is locked and SSH refuses root login. The
`user` account can run any command with sudo using its own password. sudo
is not installed by default, but its rule is in `/etc/sudoers.d/dcau-user`.

First installation sets the password for `user` to `debian`. **Run
`passwd` as `user` before installing sudo or [SSH](services.md#ssh).**
Later configuration runs preserve the changed password.

## UIDs

Debian's usual first UID, 1000, identifies Android's system account.
DCAU sets the default range for additional regular UIDs and GIDs to
8000-8999 in `/etc/login.defs`, and in `/etc/adduser.conf` if `adduser` is
installed. Configuration
rejects conflicting mappings for `user` and the managed groups.

## Network group

For Android network compatibility, `aid_inet` (3003) is a supplementary
group for `user` and the primary group for `_apt`.

## sudo needs suid

The runtime enables setuid on Debian directory binds inside its mount
namespace so that sudo can raise privileges. Android's own `/data` mount
keeps its original flags.

# Services

DCAU runs the requested program in a fresh mount namespace. It starts no
supervisor automatically. A service or supervisor can keep that namespace
alive after the launching shell exits. Each new invocation of `launch` gets
its own `/run` and `/tmp`.

The image includes no supervisor. To supervise services, install `runit`
and run `runsvdir` against a directory of service definitions. Each service
needs an executable `run` script. Use `sv` to control supervised services.
[Configuration](image.md#configuration) installs `/usr/sbin/policy-rc.d`
with exit status 101 to deny service starts through Debian's policy
mechanism during package installation.

[`launch --stop`](lifecycle.md#sessions) stops a session with all its
services.

DCAU shares Android's PID namespace. Avoid init and system-wide shutdown
commands such as `killall5`, `halt` or `reboot`. They can affect Android.

## SSH

First use writes `/etc/ssh/sshd_config.d/dcau.conf`, which applies once
`openssh-server` is installed.

**Change the [initial password](users.md#accounts) before starting SSH.**
Check the [network exposure](network.md#ssh). Then install and start it.

```sh
./launch apt-get install openssh-server
./launch sh -c 'mkdir -p /run/sshd && exec /usr/sbin/sshd -D'
```

`/run` is a new tmpfs in every session, so create `/run/sshd` in the
session where sshd will run. With runit installed, the package can add a
link under `/etc/service`. It has no effect without a running supervisor
that watches that directory.

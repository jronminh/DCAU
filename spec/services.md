# Services

DCAU runs the requested program in a fresh mount namespace. It starts no
supervisor automatically. A service or supervisor can keep that namespace
alive after the launching shell exits. Each new invocation of `launch` gets
its own `/run` and `/tmp`.

The image includes runit. To supervise services, explicitly run
`runsvdir` against a directory of service definitions. Each service
needs an executable `run` script. Use `sv` to control supervised services.
[dcau-configure](../image/configure) installs `/usr/sbin/policy-rc.d`
with exit status 101 to deny service starts through Debian's policy
mechanism during package installation.

DCAU shares Android's PID namespace. Avoid init and system-wide shutdown
commands such as `killall5`, `halt` or `reboot`. They can affect Android.

## SSH

First installation configures OpenSSH, removes the `/etc/service/ssh`
symlink if present and checks `sshd -t`. Subsequent runs of
`dcau-configure` leave the link alone.

**Change the [initial password](users.md#accounts) before starting SSH.**
Check the [network exposure](network.md#ssh). A link under `/etc/service`
alone cannot start a daemon. It needs a working service definition and
a running supervisor watching that directory. Ensure `/run/sshd` exists
in the namespace where sshd will run. The directory created during
provisioning is hidden by the new runtime tmpfs on `/run`.

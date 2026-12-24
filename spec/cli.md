# Command line

Run `launch` as root on Android. The launcher finds the
[installation directory](location.md) through `/proc/self/exe`. The
calling directory and the name of a symlink used to start it do not
select the Debian tree.

| Invocation | Behavior |
| --- | --- |
| `./launch --help` | Print usage and exit before inspecting the payload or creating mounts. |
| `./launch --version` | Print the version and revision as `payload.info` fields. |
| `./launch --status` | Print the [state](lifecycle.md#trees-and-sessions) of this tree as `KEY=value` lines. |
| `./launch [--no-android] --start` | Build the tree and [keep it on](lifecycle.md#trees-and-sessions) without running a command. |
| `./launch --list` | List this tree's sessions with their ID, process count and first command, separated by tabs. |
| `./launch --stop [ID]` | Stop the tree, or only one session. |
| `./launch --configure` | Check and repair [DCAU's settings](payload.md#configuration) in Debian. |
| `./launch` | Run Debian's `/bin/sh` as root. |
| `./launch COMMAND [ARG...]` | Execute a program directly, preserving empty arguments and argument boundaries. |
| `./launch --no-android [COMMAND [ARG...]]` | Do the same [without Android](tree-layout.md#without-android). |
| `./launch runuser -l user` | Ask Debian to start a login shell for [user](users.md#accounts). |

Options must come first. For every invocation that builds a tree, [first-use provisioning](payload.md#payload-and-first-use)
takes precedence over the requested program. The installer exits after
setup. The next invocation removes the completed provisioning area and
executes its own command. `--start` does both steps in one invocation.

Use `./launch sh -c '...'` when the command needs shell syntax inside Debian.
The launcher itself does not interpret pipes, redirects or variables.

## Execution handoff

[enter.c](../runtime/enter.c) prepares the [process environment](environment.md#variables),
installs the [mount filter](environment.md#mount-syscalls), enters the
assembled root and changes the working directory to `/`. It leaves the
caller's credentials and umask in place. A login program can then switch
accounts.

When standard input is a terminal and the process lacks a controlling
terminal, DCAU tries `TIOCSCTTY`. Failure produces a warning and execution
continues. A terminal is optional.

The launcher uses `execvp` without a supervisor or a new session.
It joins a new [cgroup](lifecycle.md#trees-and-sessions) first.
On success the program keeps the launcher's PID and inherits open
descriptors according to their close-on-exec flags. Its exit status
or signal termination goes directly to the caller. Provisioning redirects
output and errors to its installation log.

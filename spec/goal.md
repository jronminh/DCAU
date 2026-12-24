# Goal

DCAU lets programs built and managed in Debian use the hardware and
services of an Android phone. Android keeps managing the device, drivers,
power and application framework. Debian supplies its standard arm64
packages, development tools and user accounts.

The launcher combines those environments at the filesystem boundary.
It keeps Android libraries and system paths available to Android executables
while Debian programs use Debian's own libraries and configuration.
The [command bridge](environment.md) supplies the Android environment
only when a program needs it.

## Scope

- Keep DCAU in the launcher and leave the tree to Debian and its owner.
- Use stock Debian packages. Provision accounts, services and package
  settings inside the [Debian tree](payload.md).
- Give each running tree one [mount layout](tree-layout.md) and one cgroup.
  Hand control directly to the requested program.
- Provide the means to start, inspect and stop a tree. When to do so is
  for the app, scripts or the owner to decide.
- Keep both [hardware access paths](hardware.md) available. Prefer Android
  services when the framework already coordinates access to a device.

The shared kernel, process list, devices and network allow a privileged
program in Debian to change the phone. The mount restrictions reduce
accidental writes. They provide no security boundary against hostile root code.

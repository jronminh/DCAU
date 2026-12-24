# TODO

## In progress: 0.3.0-dev

Started on 2026-12-24 on the branch `refactor/install-scripts`, which contains
the hotfix 0.2.1. Not pushed or released yet.

- [x] Split `install/device.sh` into one script per function in `script/`,
  which runs on the phone. `adb/` runs on a computer and uses the same scripts.
- [x] Rename `image/` to `payload/` and `spec/image.md` to `spec/payload.md`.
  `payload/tree.sh` was `image/build.sh`. `package.sh` moved to `payload/`.
- [x] `setup/`: rewrite `install` and `upgrade`, drop `resume`. Check with
  `tests/device.sh` (`device-verified`) and `tests/upgrade.sh`
  (`upgrade-verified`) on a phone.
- [x] `manage/`: `backup`, `delete` and `list` stand alone, and `info` has the
  details of one tree that `list` used to print for all. Same check.
- [x] Remove `command/`. The app calls the launcher itself. Tried in the app on
  the XZ1 Compact on 2026-12-24: install, start, stop, commands, info, backup
  and upgrade from 0.1. Not tried: restore and delete.
- [x] Rebuild the app as one page of cards, named DCAU Manager. Tried on the
  XZ1 Compact on 2026-12-24 through a test APK: every item of a card, restore,
  deleting a tree that is on, the time limit and an error in a card.

- [x] Shorten the README around the app. ADB and the command line are in
  `spec/adb.md`, the build in `spec/payload.md`.

### Before a release

- [x] Let `0.3.0-dev` count as older than `0.3.0`, in `upgrade.sh` and
  `Tree.java`. Checked by `tests/device.sh`.
- [x] Publish tags with a suffix as pre-releases. The workflow has not run yet.
- [ ] Release the hotfix 0.2.1 from the branch `hotfix/0.2.1` first.
- [ ] Build the launcher, payload and APK of this version in the workflow. All
  tests so far used the launcher and payload of 0.2.0.
- [ ] Run `tests/` with that build on a phone, and install the APK over 0.2.0.

### Decided

- Every script stands alone and knows only `/data/local/chroot`. What the
  launcher does by itself, such as `--start`, `--stop` and `--configure`, gets
  no script.
- The main purpose of the app is to run `script/setup/` and `script/manage/`.
  It calls the launcher itself to turn a tree on and off and to send commands.
- The app is one page with a card for each tree. Left: name and short state.
  Right: a play or stop button, then an overflow menu with Send command, Info,
  Upgrade, Back up and Delete. There is no page of a tree and no history.
- Send command offers fixed commands for diagnosis only, never free text. The
  card grows to show the output, and the next output replaces it. A command is
  one run of the launcher and belongs to the app. Other work belongs in a
  terminal emulator.
- The commands are running processes, disk space, packages, network and Android
  access. They stop after 30 seconds. Errors of other actions appear in the
  card in red until the next action. Refresh also clears every output.
- One mksh script per function, grouped in `script/`. They are made for the
  app; `adb/` is a second way in. Scripts that build something stay beside
  what they build.
- A tree is installed in `NAME.patch`, tried there and then renamed. An
  interrupted installation is deleted, never resumed.
- An upgrade compares `DCAU_VERSION` in `payload.info` with the version the app
  carries. Older trees are upgraded, equal ones are left alone and newer ones
  refused. Builds for testing therefore need their own version number.
- Trees without `payload.info` (`graft`) are not supported.

### Known problems

- [ ] After upgrading a 0.1 tree that is on, its state is `off` while the old
  processes still run. Nothing stops a second start.
- [ ] Two installations of the same name at once disturb each other.
- [ ] `NAME.patch` of an interrupted installation takes space until the same
  name is installed again.

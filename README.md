# Default Apps for Denial

A [Denial](https://github.com/denialwm/denial) shell plugin from
[Licorice Plugins](https://github.com/licorice-plugins).

Pick the browser, mail client, file manager, open/save dialog, text editor
and the image, video, music, PDF and archive applications in one place. The
choice applies to the whole system: the plugin writes the
`[Default Applications]` section of `~/.config/mimeapps.list`, the same file
that `xdg-open`, GTK, Qt, Electron and Denial's "Open with" read. The rest of
the file is left alone, writes are atomic and the first write keeps a copy in
`mimeapps.list.bak`. "System default" removes only the lines of that category.

When a file that outranks `~/.config/mimeapps.list` (such as
`~/.config/denial-mimeapps.list`) decides a category, the plugin writes nothing
and the row says "Could not save: set in <file>". It never edits that other
file.

The open/save dialog comes from the `FileChooser` portal. When you pick
another backend, the plugin creates
`~/.config/xdg-desktop-portal/denial-portals.conf` by copying the system file
and changing only the `FileChooser` line. When you already have a portal file
of your own there (`denial-portals.conf` or `portals.conf`), the plugin edits
it in place: it adds one `FileChooser` line marked with a comment and, if you
had a `FileChooser` line, comments it out. The new dialog is used after the
portal service restarts, which only happens when you ask for it. "System
default" deletes the file only when the plugin created it; in a file of your
own it removes just the marked line and restores yours.

Loaf is offered when it is installed and has its `--portal` mode, even when
its package does not register the portal. Choosing it creates, for your user
only, `~/.local/share/xdg-desktop-portal/portals/loaf.portal` and
`~/.local/share/dbus-1/services/org.freedesktop.impl.portal.desktop.loaf.service`
(both marked as generated) and writes `FileChooser=loaf;gtk`. Choosing another
dialog or "System default" deletes both files. A file without the marker is
never replaced or deleted.

Denial's built-in screenshot opens no dialog: it saves to
`$DENIAL_SCREENSHOT_DIR` or `~/Pictures/Screenshots`.

The plugin never runs `Exec=` lines and never calls `xdg-mime` or `gio`.

## Screenshots

<p align="center">
  <img src="docs/screenshots/default-apps.png" width="49%" alt="The Default applications page: browser, email, file manager, open/save dialog, text, images and video">
  <img src="docs/screenshots/default-apps-more.png" width="49%" alt="The rest of the page: music, PDF and archives">
  <img src="docs/screenshots/choose-app.png" width="49%" alt="Choosing the browser">
</p>

Real captures of the plugin page in [Desktop Settings for Denial](https://github.com/licorice-plugins/licorice_desktop_settings).

## Install

From a terminal, with Denial running, one line adds the plugin and applies it:

```sh
denial-plugins add https://github.com/licorice-plugins/licorice_default_apps.git && denial-plugins apply
```

Then open **Settings -> Plugins -> Default Apps for Denial**.

This repository is a single Dart package at its root, so `--path` is not
needed. To undo it later:

```sh
denial-plugins remove licorice_default_apps && denial-plugins apply
```

### If you had it as `denial_default_apps`

The package was renamed, so Denial sees a new plugin. Swap the two in one go;
your settings and shortcuts are kept:

```sh
denial-plugins remove denial_default_apps && denial-plugins add https://github.com/licorice-plugins/licorice_default_apps.git && denial-plugins apply
```

The portal and Loaf files that `denial_default_apps` wrote are still known as
the plugin's own, so "System default" undoes them as before.

## How it works

- `lib/core.dart`: pure Dart (scan, `mimeapps.list`, portal file, the
  controller, the row builder, the reconciler and the file watcher). Tested
  with plain `dart test`. `flutter test test_shell` tests the rest.
- `lib/licorice_default_apps.dart`: the Settings page, the
  `licorice_default_apps.restartPortal` action and one invisible applier, a
  `ShellSurface` placed only on the main output (one logical pixel inside the
  work area, desktop layer, no input region, draws nothing, wrapped in
  `IgnorePointer`, `ExcludeFocus` and `ExcludeSemantics`). Its logic lives in
  `ApplierSession` (`lib/src/applier.dart`); the widget only starts and
  closes it.
- Why a visible 1×1 surface: the SDK never builds a surface whose first
  placement is hidden (`_hasShown` in the SDK's
  `shell_surface_transition.dart`), so a hidden applier would never run. It
  stays visible on the lock screen, in fullscreen and in the overview so it
  keeps running. This is a workaround until the SDK can build a hidden
  surface.
- The applier shows the files' real values in Settings and marks those saves
  as its own (origin "sync"); they are never written back. It writes only a
  value the user picked that differs from what the files say. It watches
  `~/.config` (`*mimeapps.list`) and `~/.config/xdg-desktop-portal/` and
  re-reads them 300 ms after the last change. It also watches each
  `applications/` directory (`$XDG_DATA_HOME` and `$XDG_DATA_DIRS`) for
  `.desktop` files and `mimeinfo.cache`, so an app installed or removed while
  the shell runs updates the cached state the page is built from.
- MIME aliases come from shared-mime-info (`mime/aliases` in
  `$XDG_DATA_HOME` and `$XDG_DATA_DIRS`): an app that declares
  `audio/x-flac` counts for `audio/flac`. Only canonical types are written.
- Portal files are looked up like xdg-desktop-portal 1.22
  (`src/xdp-portal-config.c`): one file per directory (`DESKTOP-portals.conf`,
  then `portals.conf`), in the order `$XDG_CONFIG_HOME`, `$XDG_CONFIG_DIRS`,
  `/etc`, `$XDG_DATA_HOME`, `$XDG_DATA_DIRS`, `/usr/share`, and the files
  cascade when one names no installed backend. `/etc` and `/usr/share` are
  only the last entries: a missing directory or unreadable file is skipped.
  Desktop names from `XDG_CURRENT_DESKTOP` are kept only when they use
  letters, digits, `-` or `_` (lowercased, as xdg-desktop-portal does); with
  none left, the user file is `portals.conf`. When `XDG_DESKTOP_PORTAL_DIR`
  is set (a test override of xdg-desktop-portal), portals and configuration
  come only from it: the plugin reads it, writes nothing and the row says the
  choice is set there.
- Key files follow GLib: a repeated group is merged, the last copy of a key
  wins, a leading byte order mark is ignored (and dropped when the plugin
  rewrites the file) and CRLF line ends are kept.
- Loaf 0.5.3 answers the FileChooser portal with `loaf --portal`, but its
  package installs no `loaf.portal` nor D-Bus service. When `loaf` is in
  `PATH` and its binary names `org.freedesktop.impl.portal.desktop.loaf`, it
  is offered; choosing it writes both files under `$XDG_DATA_HOME` (first
  line `generatedProviderHeader`) and `FileChooser=loaf;gtk`. The service runs
  `env -u QT_QPA_PLATFORMTHEME loaf --portal` (`env` is the first executable
  one in `PATH`, else `/usr/bin/env`): with the session's
  `QT_QPA_PLATFORMTHEME=xdgdesktopportal`, Loaf asks the portal for settings
  before owning its bus name while xdg-desktop-portal waits for Loaf, and the
  file chooser is lost after a 25 s timeout. Files without the header are
  never replaced or deleted; a `loaf.portal` from a package or the user is
  used as is. Listing never writes. Directories under `$XDG_DATA_HOME` that
  the plugin created are recorded in its own file and removed again, when
  empty, by "System default". The restart first asks the bus to
  `ReloadConfig` with `busctl`, then `gdbus`, then `dbus-send` (dbus-broker
  does not see new service files otherwise). Without systemd (no
  `$XDG_RUNTIME_DIR/systemd`, or no `systemctl`) nothing is stopped or killed:
  the row says "On this system, the change applies after you log out and back in".
- "Restart portal service" is a momentary switch: it goes back off by
  itself, and does nothing unless a new dialog waits for the restart. The
  shortcut action always restarts.

## Known limits

- **Settings only rebuilds a plugin page now and then**: when the shell
  starts, or when its appearance, animations, language or clock format
  changes. Until then the app names, the list of choices and the row
  descriptions stay as they were: a newly installed app, "⚠ Pending",
  "Set outside this plugin", coverage notes and error messages show up
  only after that. The selected value itself follows the files at once.
- Installed apps are watched only at the top of each existing
  `applications/` directory: an app in a subdirectory (`kde4/`), or in an
  `applications/` directory created after the shell started, shows up after
  the next change elsewhere or a shell restart.
- The restart switch is always on the page: a plugin cannot show, hide or
  disable a row by itself (the SDK's `SwitchOption` has no enabled flag), so
  without systemd the switch stays on and the row explains it.
- "Pending" is kept in memory: after the shell restarts it is forgotten,
  although the new dialog may still wait for a portal restart.
- The applier needs a main output; with no output nothing is written and the
  page shows the files as read the first time it was built (the page uses the
  applier's cached state and never scans on its own after that).
- An unexpected error while saving shows "Could not save" on the row and
  is logged with `debugPrint`; it never escapes into the shell.
- If Loaf is registered but cannot start, xdg-desktop-portal has no file
  chooser at all: the `gtk` fallback in `loaf;gtk` only helps when
  `loaf.portal` is missing. "System default" and a restart undo it; when a
  restart fails while Loaf is in effect, the restart row says so.
- Applications that draw their own dialogs without the portal (GTK 3 without
  `GTK_USE_PORTAL=1`, Qt without `QT_QPA_PLATFORMTHEME=xdgdesktopportal`)
  keep their own dialog.
- A generated portal file is rebuilt from the system file on each change, but
  not when the system file changes on its own.
- "System default" for an app category shows the first installed app in
  scan order when no `mimeapps.list` names one. `gio` and other tools may
  pick another app in that case (seen with `kitty-open` for folders).
- `TryExec=` is checked against the shell's `PATH`, which can differ from a
  terminal's `PATH`; like GLib, it must name an executable regular file.
- The plugin reads its own process environment (`XDG_DATA_DIRS`,
  `XDG_CURRENT_DESKTOP`); xdg-desktop-portal reads the systemd user
  environment. They normally match; Flatpak and Snap exports are seen through
  `XDG_DATA_DIRS`.
- The applier lives on the desktop layer of the main output. The SDK gives a
  plugin no form factor or shell profile, so the mobile shell is not detected.
- A hand-written portal file with no `[preferred]` group keeps an empty
  `[preferred]` header after "System default".
- Each write replaces the file (`mimeapps.list`, the portal file) with a new
  one made with the process umask, normally mode 0644, even when the old file
  had other permissions.
- The `gnome` file chooser backend outside GNOME is not validated yet: it may
  need GNOME services, so it is not recommended yet.
- A hand-edited portal file with a `FileChooser` line of its own and no
  plugin marker is left alone by "system default" (the row says so).

## Checks

```sh
"$DENIAL_PLUGIN_FLUTTER" pub get
"$DENIAL_PLUGIN_DART" format --output=none --set-exit-if-changed lib test test_shell
"$DENIAL_PLUGIN_DART" analyze --fatal-infos lib test test_shell
FLUTTER_ROOT="$(dirname "$(dirname "$DENIAL_PLUGIN_FLUTTER")")" \
  "$DENIAL_PLUGIN_DART" test
```

Tests only use temporary directories through `XDG_CONFIG_HOME` and friends;
they never touch the real `~/.config`. The shortcut kept from the old package
name needs the shell's own classes, so its test is apart:

```sh
"$DENIAL_PLUGIN_FLUTTER" test test_shell
```

## More plugins

- [Launcher+ for Denial](https://github.com/licorice-plugins/licorice_launcher_plus): a new
  app launcher for Denial, with a big app grid or a short Rofi-style list,
  favorites and settings inside.
- Every plugin from this organization is listed on
  [Licorice Plugins](https://github.com/licorice-plugins).

## Trademarks

Licorice Plugins is not affiliated with the Denial project. Denial™ and the
Denial logo are trademarks of Doctor Logix. See the
[trademark policy](https://github.com/denialwm/denial/blob/main/TRADEMARKS.md).

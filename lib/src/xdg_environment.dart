import 'dart:io';

/// The XDG base directories and desktop names the plugin reads and writes,
/// resolved once from an environment map so tests can point them anywhere.
final class XdgEnvironment {
  XdgEnvironment({
    required this.home,
    required this.configHome,
    required this.configDirs,
    required this.dataHome,
    required this.dataDirs,
    required this.currentDesktops,
    required this.path,
    this.runtimeDir,
    this.portalDir,
  });

  /// Reads the variables from [environment], defaulting to the process
  /// environment, and applies the XDG Base Directory defaults.
  factory XdgEnvironment.fromEnvironment([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final home = env['HOME'] ?? '';
    String single(String key, String fallback) {
      final value = env[key];
      return value != null && value.startsWith('/') ? value : fallback;
    }

    String? absolute(String key) {
      final value = env[key];
      return value != null && value.startsWith('/') ? value : null;
    }

    List<String> list(String key, List<String> fallback) {
      final parts = (env[key] ?? '')
          .split(':')
          .where((part) => part.startsWith('/'))
          .toList();
      return parts.isEmpty ? fallback : parts;
    }

    return XdgEnvironment(
      home: home,
      configHome: single('XDG_CONFIG_HOME', '$home/.config'),
      configDirs: list('XDG_CONFIG_DIRS', const ['/etc/xdg']),
      dataHome: single('XDG_DATA_HOME', '$home/.local/share'),
      dataDirs: list('XDG_DATA_DIRS', const ['/usr/local/share', '/usr/share']),
      currentDesktops: (env['XDG_CURRENT_DESKTOP'] ?? '')
          .split(':')
          .where((name) => name.isNotEmpty)
          .toList(),
      path: (env['PATH'] ?? '').split(':').where((p) => p.isNotEmpty).toList(),
      runtimeDir: absolute('XDG_RUNTIME_DIR'),
      portalDir: absolute('XDG_DESKTOP_PORTAL_DIR'),
    );
  }

  final String home;
  final String configHome;
  final List<String> configDirs;
  final String dataHome;
  final List<String> dataDirs;

  /// `XDG_CURRENT_DESKTOP` entries in order, as written (e.g. `Denial`).
  final List<String> currentDesktops;

  /// `PATH` entries, for `TryExec=` lookups.
  final List<String> path;

  /// `XDG_RUNTIME_DIR`, when set to an absolute path.
  final String? runtimeDir;

  /// `XDG_DESKTOP_PORTAL_DIR`, when set to an absolute path. With it
  /// `xdg-desktop-portal` reads `.portal` files and its configuration only
  /// from there (a test override in 1.22; NixOS does not set it).
  final String? portalDir;

  /// Lower-case desktop names, as used in `NAME-mimeapps.list` and
  /// `NAME-portals.conf` file names. Like `validate_xdg_desktop()` in
  /// xdg-desktop-portal, a name with anything but letters, digits, `-` and
  /// `_` is dropped, so no name can point outside the directory.
  List<String> get desktopFileNames => [
    for (final name in currentDesktops)
      if (_validDesktopName.hasMatch(name)) name.toLowerCase(),
  ];

  static final _validDesktopName = RegExp(r'^[A-Za-z0-9_-]+$');

  /// Application directories in precedence order: user first.
  List<String> get applicationDirs => [
    '$dataHome/applications',
    for (final dir in dataDirs) '$dir/applications',
  ];

  /// The user's `mimeapps.list`, the only file this plugin writes defaults to.
  String get userMimeAppsPath => '$configHome/mimeapps.list';
}

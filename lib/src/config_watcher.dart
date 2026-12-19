import 'dart:async';
import 'dart:io';

/// Calls [onChange] when a `mimeapps.list` in [configHome] or a file in its
/// `xdg-desktop-portal` directory changes, and when an app is installed,
/// changed or removed in one of [applicationDirs] (a `.desktop` file or
/// `mimeinfo.cache`). Bursts (an atomic save is a write, a rename and a
/// delete; a package install touches many files) are merged: [onChange] runs
/// once, [debounce] after the last event.
final class ConfigWatcher {
  ConfigWatcher(
    this.configHome,
    this.onChange, {
    this.applicationDirs = const [],
    this.debounce = const Duration(milliseconds: 300),
  });

  final String configHome;
  final void Function() onChange;

  /// `applications/` directories to watch, not recursively. Missing ones are
  /// skipped.
  final List<String> applicationDirs;
  final Duration debounce;

  StreamSubscription<FileSystemEvent>? _home;
  StreamSubscription<FileSystemEvent>? _portal;
  final List<StreamSubscription<FileSystemEvent>> _apps = [];
  Timer? _timer;
  var _closed = false;

  String get _portalDir => '$configHome/xdg-desktop-portal';

  /// Starts watching. A missing [configHome] is not watched.
  void start() {
    if (_closed || _home != null || _apps.isNotEmpty) return;
    _watchApplicationDirs();
    final home = Directory(configHome);
    if (!home.existsSync()) return;
    _home = home.watch().listen(_onHomeEvent, onError: (_) {});
    _watchPortalDir();
  }

  void _watchApplicationDirs() {
    for (final path in applicationDirs.toSet()) {
      final dir = Directory(path);
      try {
        if (!dir.existsSync()) continue;
        _apps.add(dir.watch().listen(_onAppEvent, onError: (_) {}));
      } on FileSystemException {
        continue;
      }
    }
  }

  void _onAppEvent(FileSystemEvent event) {
    final names = [
      _name(event.path),
      if (event case FileSystemMoveEvent(:final destination?))
        _name(destination),
    ];
    if (names.any(
      (name) => name.endsWith('.desktop') || name == 'mimeinfo.cache',
    )) {
      _schedule();
    }
  }

  void _watchPortalDir() {
    if (_closed || _portal != null) return;
    final dir = Directory(_portalDir);
    if (!dir.existsSync()) return;
    _portal = dir.watch().listen(
      (_) => _schedule(),
      onError: (_) {},
      onDone: () => _portal = null,
    );
  }

  void _onHomeEvent(FileSystemEvent event) {
    final names = [
      _name(event.path),
      if (event case FileSystemMoveEvent(:final destination?))
        _name(destination),
    ];
    if (names.contains('xdg-desktop-portal')) {
      _watchPortalDir();
      _schedule();
    } else if (names.any((name) => name.endsWith('mimeapps.list'))) {
      _schedule();
    }
  }

  static String _name(String path) => path.substring(path.lastIndexOf('/') + 1);

  void _schedule() {
    if (_closed) return;
    _timer?.cancel();
    _timer = Timer(debounce, onChange);
  }

  /// Stops watching. Nothing runs after this.
  Future<void> close() async {
    _closed = true;
    _timer?.cancel();
    await _home?.cancel();
    await _portal?.cancel();
    for (final subscription in _apps) {
      await subscription.cancel();
    }
    _apps.clear();
    _home = null;
    _portal = null;
  }
}

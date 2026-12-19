import 'dart:async';

import 'config_watcher.dart';
import 'controller.dart';
import 'reconciler.dart';

/// Reads the plugin's option values from Settings.
typedef ReadOptions = Map<String, Object?> Function();

/// Saves one option value to Settings.
typedef SaveOption = void Function(String id, Object value);

/// Everything the invisible applier does, outside any widget so it is tested
/// with plain `dart test`: show the files' values in Settings (marked as the
/// plugin's own, never written back), write only the user's different
/// choices, and follow outside changes to the files and to installed apps. The widget only calls
/// [start], [onSettingsChanged] and [close].
final class ApplierSession {
  ApplierSession({
    required this.controller,
    required this.reconciler,
    required ReadOptions readOptions,
    required SaveOption saveOption,
    this.debounce = const Duration(milliseconds: 300),
  }) : _read = readOptions,
       _save = saveOption;

  final DefaultAppsController controller;
  final OptionReconciler reconciler;
  final ReadOptions _read;
  final SaveOption _save;

  /// Quiet time after the last file change before it is read.
  final Duration debounce;
  ConfigWatcher? _watcher;
  var _closed = false;

  /// Seeds from Settings, reads the files, starts watching them and, in a
  /// microtask (Settings must not change while the tree builds), shows the
  /// files' values in Settings.
  void start() {
    final values = _read();
    controller.seed(values);
    reconciler.start(values);
    controller.reload();
    final environment = controller.environment;
    _watcher = ConfigWatcher(
      environment.configHome,
      _onFiles,
      // New apps must reach the cached snapshot the page is built from.
      applicationDirs: [
        for (final dir in [environment.dataHome, ...environment.dataDirs])
          '$dir/applications',
      ],
      debounce: debounce,
    )..start();
    scheduleMicrotask(sync);
  }

  /// Saves the values that make Settings show the files.
  void sync() {
    if (_closed) return;
    reconciler
        .sync(controller.snapshot.effectiveValues, _read())
        .forEach(_save);
  }

  void _onFiles() {
    if (_closed) return;
    controller.reload();
    sync();
  }

  /// Applies the user's choices among [values]; the completed future is for
  /// tests.
  Future<void> onSettingsChanged(Map<String, Object?> values) {
    if (_closed) return Future.value();
    final changes = reconciler.changes(
      values,
      controller.snapshot.effectiveValues,
    );
    return Future.wait([
      for (final MapEntry(key: id, value: value) in changes.entries)
        controller.apply(id, value).whenComplete(() => scheduleMicrotask(sync)),
    ]);
  }

  /// Stops watching; later calls do nothing.
  Future<void> close() async {
    _closed = true;
    await _watcher?.close();
  }
}

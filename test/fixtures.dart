import 'dart:io';

import 'package:licorice_default_apps/core.dart';

/// A throwaway home with its own XDG directories. Nothing outside it is read
/// or written, so the real ~/.config/mimeapps.list is never touched.
final class FakeHome {
  FakeHome._(this.root);

  /// The fake `$XDG_RUNTIME_DIR` has a `systemd` directory, as under a
  /// systemd user manager.
  static Future<FakeHome> create() async {
    final root = await Directory.systemTemp.createTemp(
      'licorice_default_apps_',
    );
    await Directory('${root.path}/run/systemd').create(recursive: true);
    return FakeHome._(root);
  }

  final Directory root;

  String get home => '${root.path}/home';
  String get configHome => '$home/.config';
  String get dataHome => '$home/.local/share';
  String get systemData => '${root.path}/usr/share';
  String get flatpakData => '${root.path}/flatpak/exports/share';
  String get systemConfig => '${root.path}/etc/xdg';
  String get runtimeDir => '${root.path}/run';

  XdgEnvironment environment({
    String desktop = 'Denial',
    Map<String, String> extra = const {},
  }) => XdgEnvironment.fromEnvironment({
    'HOME': home,
    'XDG_CONFIG_HOME': configHome,
    'XDG_CONFIG_DIRS': systemConfig,
    'XDG_DATA_HOME': dataHome,
    'XDG_DATA_DIRS': '$flatpakData:$systemData',
    'XDG_CURRENT_DESKTOP': desktop,
    'XDG_RUNTIME_DIR': runtimeDir,
    'PATH': '${root.path}/bin',
    ...extra,
  });

  /// Every path under the fake root with its content (files) or `/` (dirs),
  /// to show that something wrote nothing.
  Map<String, String> tree() => {
    for (final entity in root.listSync(recursive: true, followLinks: false))
      entity.path: entity is File ? entity.readAsStringSync() : '/',
  };

  /// A fake Loaf in the fake `PATH` that answers its portal bus name.
  Future<File> loaf() async {
    final file = await write(
      '${root.path}/bin/loaf',
      'ELF... org.freedesktop.impl.portal.desktop.loaf ...',
    );
    await Process.run('chmod', ['+x', file.path]);
    return file;
  }

  Future<File> write(String path, String content) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    return file.writeAsString(content);
  }

  Future<void> app(
    String dir,
    String id, {
    required String name,
    List<String> mime = const [],
    String extra = '',
  }) => write(
    '$dir/applications/$id',
    '[Desktop Entry]\nType=Application\nName=$name\nExec=/bin/false %u\n'
        '${mime.isEmpty ? '' : 'MimeType=${mime.join(';')};\n'}$extra',
  );

  Future<void> dispose() => root.delete(recursive: true);
}

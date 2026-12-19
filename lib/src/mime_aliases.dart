import 'dart:io';

import 'xdg_environment.dart';

/// MIME type aliases from shared-mime-info (`mime/aliases`), e.g.
/// `audio/x-flac` for `audio/flac`. Applications often declare an alias;
/// the plugin compares and writes canonical types only.
final class MimeAliases {
  const MimeAliases(this._canonical);

  /// No aliases: every type is its own canonical name.
  static const none = MimeAliases({});

  /// Reads `mime/aliases` in `$XDG_DATA_HOME`, then each `$XDG_DATA_DIRS`
  /// entry. The first definition of an alias wins. Unreadable files are
  /// skipped.
  factory MimeAliases.load(XdgEnvironment environment) {
    final canonical = <String, String>{};
    for (final dir in [environment.dataHome, ...environment.dataDirs]) {
      final file = File('$dir/mime/aliases');
      try {
        if (!file.existsSync()) continue;
        canonical.addAll({
          for (final (alias, target) in parse(file.readAsStringSync()))
            if (!canonical.containsKey(alias)) alias: target,
        });
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
    return MimeAliases(canonical);
  }

  /// The `alias canonical` pairs of an aliases file, lower case.
  static Iterable<(String, String)> parse(String content) sync* {
    for (final raw in content.split('\n')) {
      final parts = raw.trim().split(RegExp(r'\s+'));
      if (parts.length != 2 || parts[0].startsWith('#')) continue;
      yield (parts[0].toLowerCase(), parts[1].toLowerCase());
    }
  }

  final Map<String, String> _canonical;

  /// The canonical name of [mimeType], lower case.
  String canonical(String mimeType) {
    final lower = mimeType.toLowerCase();
    return _canonical[lower] ?? lower;
  }
}

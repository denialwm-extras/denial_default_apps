import 'dart:io';

import 'mime_aliases.dart';
import 'xdg_environment.dart';

/// One application's `.desktop` file, reduced to what choosing a default
/// application needs. Its `Exec=` line is never read or run.
final class DesktopEntry {
  const DesktopEntry({
    required this.id,
    required this.path,
    required this.names,
    this.type = 'Application',
    this.mimeTypes = const [],
    this.hidden = false,
    this.noDisplay = false,
    this.tryExec,
    this.onlyShowIn = const [],
    this.notShowIn = const [],
    this.icon,
  });

  /// The desktop file ID, e.g. `org.gnome.Loupe.desktop`.
  final String id;

  /// Where the file was read from.
  final String path;

  /// `Name` values by locale key; the untranslated one is under `''`.
  final Map<String, String> names;
  final String type;
  final List<String> mimeTypes;
  final bool hidden;

  /// Hidden from menus; the entry can still be a default handler.
  final bool noDisplay;
  final String? tryExec;
  final List<String> onlyShowIn;
  final List<String> notShowIn;
  final String? icon;

  /// [id] without the `.desktop` suffix, the value a settings choice stores.
  String get choiceValue =>
      id.endsWith('.desktop') ? id.substring(0, id.length - 8) : id;

  /// Whether the entry lives in a Flatpak export directory.
  bool get isFlatpak => path.contains('/flatpak/exports/');

  /// The `Name` best matching [locale] (e.g. `pt_BR`, `pt_BR.UTF-8`,
  /// `sr_RS@latin`), following the Desktop Entry locale matching rules.
  String name([String? locale]) {
    for (final key in localeKeys(locale)) {
      final value = names[key];
      if (value != null && value.isNotEmpty) return value;
    }
    return names[''] ?? choiceValue;
  }

  /// Whether the entry handles [mimeType] (case-insensitive).
  bool handles(String mimeType) {
    final wanted = mimeType.toLowerCase();
    return mimeTypes.any((type) => type.toLowerCase() == wanted);
  }

  /// Whether this entry is a usable application on a desktop named by
  /// [currentDesktops], with `TryExec=` checked by [executableExists].
  bool isAvailable({
    required List<String> currentDesktops,
    required bool Function(String program) executableExists,
  }) {
    if (hidden || type != 'Application') return false;
    final desktops = {for (final d in currentDesktops) d.toLowerCase()};
    if (onlyShowIn.isNotEmpty &&
        !onlyShowIn.any((d) => desktops.contains(d.toLowerCase()))) {
      return false;
    }
    if (notShowIn.any((d) => desktops.contains(d.toLowerCase()))) {
      return false;
    }
    final program = tryExec;
    if (program != null && program.isNotEmpty && !executableExists(program)) {
      return false;
    }
    return true;
  }
}

/// Locale keys to try, most specific first, for a POSIX locale string
/// `lang_COUNTRY.ENCODING@MODIFIER`. The encoding is ignored.
List<String> localeKeys(String? locale) {
  if (locale == null || locale.isEmpty || locale == 'C' || locale == 'POSIX') {
    return const [];
  }
  var rest = locale;
  String? modifier;
  final at = rest.indexOf('@');
  if (at >= 0) {
    modifier = rest.substring(at + 1);
    rest = rest.substring(0, at);
  }
  final dot = rest.indexOf('.');
  if (dot >= 0) rest = rest.substring(0, dot);
  rest = rest.replaceAll('-', '_');
  final underscore = rest.indexOf('_');
  final lang = underscore >= 0 ? rest.substring(0, underscore) : rest;
  final country = underscore >= 0 ? rest.substring(underscore + 1) : null;
  return [
    if (country != null && modifier != null) '${lang}_$country@$modifier',
    if (country != null) '${lang}_$country',
    if (modifier != null) '$lang@$modifier',
    lang,
  ];
}

/// Parses the `[Desktop Entry]` group of a `.desktop` file. Returns null when
/// the group is missing. Other groups (`[Desktop Action …]`) are ignored. As
/// in GLib, a repeated group is merged and a repeated key keeps its last
/// value.
DesktopEntry? parseDesktopEntry(
  String content, {
  required String id,
  required String path,
}) {
  var inMain = false;
  var found = false;
  final values = <String, String>{};
  final names = <String, String>{};
  for (final raw in content.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('[')) {
      inMain = line == '[Desktop Entry]';
      found |= inMain;
      continue;
    }
    if (!inMain) continue;
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim();
    final value = unescapeValue(line.substring(eq + 1).trim());
    if (key == 'Name') {
      names[''] = value;
    } else if (key.startsWith('Name[') && key.endsWith(']')) {
      names[key.substring(5, key.length - 1)] = value;
    } else {
      values[key] = value;
    }
  }
  if (!found) return null;
  bool flag(String key) => values[key]?.toLowerCase() == 'true';
  return DesktopEntry(
    id: id,
    path: path,
    names: names,
    type: values['Type'] ?? '',
    mimeTypes: splitList(values['MimeType']),
    hidden: flag('Hidden'),
    noDisplay: flag('NoDisplay'),
    tryExec: values['TryExec'],
    onlyShowIn: splitList(values['OnlyShowIn']),
    notShowIn: splitList(values['NotShowIn']),
    icon: values['Icon'],
  );
}

/// Unescapes `\s`, `\n`, `\t`, `\r` and `\\` in a string value. `\;` is
/// kept so [splitList] can tell an escaped separator from a real one.
String unescapeValue(String value) {
  if (!value.contains(r'\')) return value;
  final out = StringBuffer();
  for (var i = 0; i < value.length; i++) {
    final c = value[i];
    if (c != r'\' || i + 1 == value.length) {
      out.write(c);
      continue;
    }
    final next = value[++i];
    switch (next) {
      case 's':
        out.write(' ');
      case 'n':
        out.write('\n');
      case 't':
        out.write('\t');
      case 'r':
        out.write('\r');
      case r'\':
        out.write(r'\');
      default:
        out
          ..write(r'\')
          ..write(next);
    }
  }
  return out.toString();
}

/// Splits a `;`-separated list value, honouring `\;` and dropping empties.
List<String> splitList(String? value) {
  if (value == null || value.isEmpty) return const [];
  final items = <String>[];
  final current = StringBuffer();
  for (var i = 0; i < value.length; i++) {
    final c = value[i];
    if (c == r'\' && i + 1 < value.length && value[i + 1] == ';') {
      current.write(';');
      i++;
    } else if (c == ';') {
      final item = current.toString().trim();
      if (item.isNotEmpty) items.add(item);
      current.clear();
    } else {
      current.write(c);
    }
  }
  final last = current.toString().trim();
  if (last.isNotEmpty) items.add(last);
  return items;
}

/// Finds the installed applications by the XDG desktop entry rules.
final class DesktopEntryScanner {
  DesktopEntryScanner(
    this.environment, {
    bool Function(String)? exists,
    MimeAliases? aliases,
  }) : _exists = exists ?? _executableExistsIn(environment.path),
       aliases = aliases ?? MimeAliases.load(environment);

  final XdgEnvironment environment;
  final bool Function(String program) _exists;

  /// Declared types are stored by their canonical name, so an app that
  /// says `audio/x-flac` handles `audio/flac`.
  final MimeAliases aliases;

  /// Every entry by desktop file ID. For an ID found in several directories
  /// the one with the highest precedence wins, including a `Hidden=true`
  /// one, which hides the application (that is how users "delete" a system
  /// entry). Unreadable files and directories are skipped.
  ///
  /// Synchronous on purpose: Settings rows are built synchronously, and a
  /// scan of a few hundred small files takes milliseconds.
  Map<String, DesktopEntry> scanAllSync() {
    final entries = <String, DesktopEntry>{};
    for (final dir in environment.applicationDirs) {
      final root = Directory(dir);
      if (!root.existsSync()) continue;
      for (final file in _desktopFiles(root)) {
        final id = desktopFileId(root.path, file.path);
        if (entries.containsKey(id)) continue;
        try {
          final parsed = parseDesktopEntry(
            file.readAsStringSync(),
            id: id,
            path: file.path,
          );
          if (parsed != null) entries[id] = _canonicalized(parsed);
        } on FileSystemException {
          continue;
        } on FormatException {
          continue; // Not UTF-8.
        }
      }
    }
    return entries;
  }

  /// The entries a user can choose: not hidden, shown on this desktop and
  /// with an existing `TryExec` program. `NoDisplay` entries stay included.
  Map<String, DesktopEntry> scanAvailableSync() => scanAllSync()
    ..removeWhere(
      (_, entry) => !entry.isAvailable(
        currentDesktops: environment.currentDesktops,
        executableExists: _exists,
      ),
    );

  DesktopEntry _canonicalized(DesktopEntry entry) {
    final types = {for (final type in entry.mimeTypes) aliases.canonical(type)};
    if (types.length == entry.mimeTypes.length &&
        types.every(entry.mimeTypes.contains)) {
      return entry;
    }
    return DesktopEntry(
      id: entry.id,
      path: entry.path,
      names: entry.names,
      type: entry.type,
      mimeTypes: types.toList(),
      hidden: entry.hidden,
      noDisplay: entry.noDisplay,
      tryExec: entry.tryExec,
      onlyShowIn: entry.onlyShowIn,
      notShowIn: entry.notShowIn,
      icon: entry.icon,
    );
  }

  /// The `.desktop` files under [root], following links. A directory
  /// reached twice (a symlink loop or a second link to it) is read once,
  /// by its resolved path.
  static Iterable<File> _desktopFiles(
    Directory root, [
    Set<String>? visited,
  ]) sync* {
    final seen = visited ?? <String>{};
    try {
      if (!seen.add(root.resolveSymbolicLinksSync())) return;
    } on FileSystemException {
      return;
    }
    final List<FileSystemEntity> children;
    try {
      children = root.listSync(followLinks: true);
    } on FileSystemException {
      return;
    }
    children.sort((a, b) => a.path.compareTo(b.path));
    for (final child in children) {
      if (child is Directory) {
        yield* _desktopFiles(child, seen);
      } else if (child is File && child.path.endsWith('.desktop')) {
        yield child;
      } else if (child is Link && child.path.endsWith('.desktop')) {
        yield File(child.path);
      }
    }
  }
}

/// The desktop file ID of [filePath] under the applications directory
/// [root]: the relative path with `/` replaced by `-`.
String desktopFileId(String root, String filePath) {
  final base = root.endsWith('/') ? root : '$root/';
  final relative = filePath.startsWith(base)
      ? filePath.substring(base.length)
      : filePath.split('/').last;
  return relative.replaceAll('/', '-');
}

/// `TryExec=` as GLib checks it: an absolute path must be an executable
/// file; a bare name must be one in `PATH`; anything else fails.
bool Function(String) _executableExistsIn(List<String> path) => (program) {
  bool executable(String file) {
    final stat = FileStat.statSync(file);
    return stat.type == FileSystemEntityType.file && stat.mode & 0x49 != 0;
  }

  if (program.startsWith('/')) return executable(program);
  if (program.contains('/')) return false;
  return path.any((dir) => executable('$dir/$program'));
};

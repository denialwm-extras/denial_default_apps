import 'dart:io';

import 'atomic_file.dart';
import 'desktop_entries.dart';
import 'xdg_environment.dart';

const defaultApplicationsGroup = 'Default Applications';
const addedAssociationsGroup = 'Added Associations';
const removedAssociationsGroup = 'Removed Associations';

/// A `mimeapps.list` kept line by line, so editing one key leaves every other
/// byte of the file (comments, unknown groups and keys, blank lines, line
/// endings) exactly as it was.
final class MimeAppsDocument {
  MimeAppsDocument._(this._lines, this._newline, this._trailingNewline);

  /// Parses [content]. An empty string is an empty document.
  factory MimeAppsDocument.parse(String content) {
    final newline = content.contains('\r\n') ? '\r\n' : '\n';
    final trailing = content.endsWith('\n');
    final body = trailing
        ? content.substring(0, content.length - newline.length)
        : content;
    final lines = body.isEmpty && !trailing ? <String>[] : body.split(newline);
    return MimeAppsDocument._(lines, newline, trailing || content.isEmpty);
  }

  final List<String> _lines;
  final String _newline;
  final bool _trailingNewline;

  /// The document as text; unchanged documents round-trip byte for byte.
  @override
  String toString() {
    if (_lines.isEmpty) return '';
    final body = _lines.join(_newline);
    return _trailingNewline ? '$body$_newline' : body;
  }

  /// The desktop IDs listed for [mimeType] in [group], in order, or empty.
  /// As in GLib, a repeated group is merged and the last repeated key wins.
  List<String> values(String group, String mimeType) {
    final lines = _keyLines(group, mimeType);
    return lines.isEmpty ? const [] : splitList(_valueOf(_lines[lines.last]));
  }

  /// Every key in [group], in file order, once.
  List<String> keys(String group) => {
    for (final (start, end) in _groupRanges(group))
      for (var i = start + 1; i < end; i++) ?_keyOf(_lines[i]),
  }.toList();

  /// Sets [mimeType] in [group] to [desktopIds] (written as `a;b;`). An empty
  /// list removes the key, every copy of it. The last copy is the one
  /// changed; a new key goes after the first group's last key line, and the
  /// group is appended when missing. Nothing else changes.
  void setValues(String group, String mimeType, List<String> desktopIds) {
    final existing = _keyLines(group, mimeType);
    if (desktopIds.isEmpty) {
      for (final index in existing.reversed) {
        _lines.removeAt(index);
      }
      return;
    }
    final line = '$mimeType=${desktopIds.join(';')};';
    if (existing.isNotEmpty) {
      _lines[existing.last] = line;
      return;
    }
    var range = _groupRanges(group).firstOrNull;
    if (range == null) {
      if (_lines.isNotEmpty && _lines.last.trim().isNotEmpty) _lines.add('');
      _lines.add('[$group]');
      range = (_lines.length - 1, _lines.length);
    }
    var insert = range.$1 + 1;
    for (var i = range.$1 + 1; i < range.$2; i++) {
      if (_lines[i].trim().isNotEmpty) insert = i + 1;
    }
    _lines.insert(insert, line);
  }

  // For each `[group]` header: its index and the index after its last line.
  // trim() also drops a byte order mark before the first header.
  List<(int, int)> _groupRanges(String group) {
    final header = '[$group]';
    return [
      for (var i = 0; i < _lines.length; i++)
        if (_lines[i].trim() == header) (i, _groupEnd(i)),
    ];
  }

  int _groupEnd(int header) {
    var end = header + 1;
    while (end < _lines.length && !_lines[end].trimLeft().startsWith('[')) {
      end++;
    }
    return end;
  }

  List<int> _keyLines(String group, String key) => [
    for (final (start, end) in _groupRanges(group))
      for (var i = start + 1; i < end; i++)
        if (_keyOf(_lines[i]) == key) i,
  ];

  static String? _keyOf(String line) {
    final trimmed = line.trimLeft();
    if (trimmed.isEmpty || trimmed.startsWith('#')) return null;
    final eq = trimmed.indexOf('=');
    return eq <= 0 ? null : trimmed.substring(0, eq).trim();
  }

  static String _valueOf(String line) =>
      line.substring(line.indexOf('=') + 1).trim();
}

/// Where a default came from.
enum DefaultSource {
  /// A `[Default Applications]` entry in a `mimeapps.list`.
  defaultApplications,

  /// No default entry applies: the most preferred association instead
  /// (`[Added Associations]`, then the installed `MimeType=` claims).
  association,
}

/// The application that opens a MIME type, and why.
final class ResolvedDefault {
  const ResolvedDefault(this.desktopId, this.source, {this.file});

  final String desktopId;
  final DefaultSource source;

  /// The `mimeapps.list` that decided it, when one did.
  final String? file;
}

/// Reads the effective defaults from every `mimeapps.list` in XDG order and
/// writes the user's choices to `$XDG_CONFIG_HOME/mimeapps.list`.
/// Not final so tests can make one fail.
base class MimeApps {
  MimeApps(this.environment);

  final XdgEnvironment environment;

  /// Every `mimeapps.list` path in precedence order (mime-apps spec 1.0.1):
  /// for each directory, the desktop-specific files then the generic one.
  List<String> get lookupPaths {
    final dirs = [
      environment.configHome,
      ...environment.configDirs,
      '${environment.dataHome}/applications',
      for (final dir in environment.dataDirs) '$dir/applications',
    ];
    return [
      for (final dir in dirs) ...[
        for (final desktop in environment.desktopFileNames)
          '$dir/$desktop-mimeapps.list',
        '$dir/mimeapps.list',
      ],
    ];
  }

  /// Parses every existing file in [lookupPaths], keeping their order.
  List<(String, MimeAppsDocument)> readAllSync() {
    final documents = <(String, MimeAppsDocument)>[];
    for (final path in lookupPaths) {
      try {
        final file = File(path);
        if (!file.existsSync()) continue;
        documents.add((path, MimeAppsDocument.parse(file.readAsStringSync())));
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
    }
    return documents;
  }

  /// The application that opens [mimeType] now.
  ///
  /// The first `[Default Applications]` ID, in file precedence order, that
  /// is in [installed] wins. Otherwise the most preferred association:
  /// `[Added Associations]` in order, then installed entries claiming the
  /// type, skipping IDs a `[Removed Associations]` of a file of equal or
  /// higher precedence removes. Null when nothing opens it.
  ResolvedDefault? resolve(
    String mimeType,
    List<(String, MimeAppsDocument)> documents,
    Map<String, DesktopEntry> installed,
  ) {
    for (final (path, document) in documents) {
      for (final id in document.values(defaultApplicationsGroup, mimeType)) {
        if (installed.containsKey(id)) {
          return ResolvedDefault(
            id,
            DefaultSource.defaultApplications,
            file: path,
          );
        }
      }
    }
    final removed = <String>{};
    for (final (path, document) in documents) {
      removed.addAll(document.values(removedAssociationsGroup, mimeType));
      for (final id in document.values(addedAssociationsGroup, mimeType)) {
        if (installed.containsKey(id) && !removed.contains(id)) {
          return ResolvedDefault(id, DefaultSource.association, file: path);
        }
      }
    }
    for (final entry in installed.values) {
      if (entry.handles(mimeType) && !removed.contains(entry.id)) {
        return ResolvedDefault(entry.id, DefaultSource.association);
      }
    }
    return null;
  }

  /// The user's file, parsed; empty when it does not exist yet.
  MimeAppsDocument readUserSync() {
    final file = File(environment.userMimeAppsPath);
    if (!file.existsSync()) return MimeAppsDocument.parse('');
    return MimeAppsDocument.parse(file.readAsStringSync());
  }

  /// The file that decides [mimeType] instead of the user's
  /// `mimeapps.list`, or null when that file decides as wanted.
  ///
  /// [expectedId] is the app the user's file names; null means "system
  /// default": no file in `$XDG_CONFIG_HOME` may decide then. A desktop
  /// specific file such as `~/.config/denial-mimeapps.list` comes before
  /// `mimeapps.list` and can win. [userDocument] stands for the user's
  /// file when given, to check a change before writing it.
  String? overridingFile(
    String mimeType,
    String? expectedId,
    Map<String, DesktopEntry> installed, {
    MimeAppsDocument? userDocument,
  }) {
    final userPath = environment.userMimeAppsPath;
    final documents = [
      for (final (path, document) in readAllSync())
        if (path != userPath) (path, document),
    ];
    final user =
        userDocument ?? (File(userPath).existsSync() ? readUserSync() : null);
    if (user != null) {
      final index = lookupPaths.indexOf(userPath);
      final position = documents.indexWhere(
        (doc) => lookupPaths.indexOf(doc.$1) > index,
      );
      documents.insert(position < 0 ? documents.length : position, (
        userPath,
        user,
      ));
    }
    final resolved = resolve(mimeType, documents, installed);
    if (expectedId != null) {
      if (resolved?.desktopId == expectedId) return null;
      return resolved?.file ?? userPath;
    }
    final file = resolved?.file;
    if (resolved?.source == DefaultSource.defaultApplications &&
        file != null &&
        file != userPath &&
        file.startsWith('${environment.configHome}/')) {
      return file;
    }
    return null;
  }

  /// Applies [changes] (MIME type to desktop IDs; an empty list removes the
  /// default) to the user's `[Default Applications]` and writes the file
  /// atomically. The first write keeps the previous file as
  /// `mimeapps.list.bak`. Nothing is written when nothing changes.
  ///
  /// With [check], the change is first tried in memory: when another file
  /// would still decide `check.mimeType` (see [overridingFile]) nothing is
  /// written and [WriteDefaultsResult.overriddenBy] names that file. The
  /// files are read again after writing, for a change made meanwhile.
  Future<WriteDefaultsResult> writeDefaults(
    Map<String, List<String>> changes, {
    DefaultsCheck? check,
  }) async {
    final document = readUserSync();
    final before = document.toString();
    for (final MapEntry(key: mimeType, value: ids) in changes.entries) {
      document.setValues(defaultApplicationsGroup, mimeType, ids);
    }
    String? overriddenBy() => check == null
        ? null
        : overridingFile(
            check.mimeType,
            check.expectedId,
            check.installed,
            userDocument: document,
          );
    if (overriddenBy() case final file?) {
      return WriteDefaultsResult(written: false, overriddenBy: file);
    }
    final after = document.toString();
    if (after == before) return const WriteDefaultsResult(written: false);
    await writeFileAtomically(
      environment.userMimeAppsPath,
      after,
      backupPath: '${environment.userMimeAppsPath}.bak',
    );
    final late = check == null
        ? null
        : overridingFile(check.mimeType, check.expectedId, check.installed);
    return WriteDefaultsResult(written: true, overriddenBy: late);
  }
}

/// What [MimeApps.writeDefaults] verifies: that [mimeType] opens with
/// [expectedId] afterwards (null: that no user file decides it).
typedef DefaultsCheck = ({
  String mimeType,
  String? expectedId,
  Map<String, DesktopEntry> installed,
});

/// The outcome of [MimeApps.writeDefaults].
final class WriteDefaultsResult {
  const WriteDefaultsResult({required this.written, this.overriddenBy});

  /// Whether the user's file changed.
  final bool written;

  /// The file that decides instead, so the choice does not hold. Null when
  /// it holds.
  final String? overriddenBy;
}

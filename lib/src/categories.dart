import 'desktop_entries.dart';
import 'mimeapps.dart';

/// A kind of file or link the user picks one application for. The first MIME
/// type is the main one: an application is a candidate when it handles it.
enum DefaultAppCategory {
  browser('browser', [
    'x-scheme-handler/http',
    'x-scheme-handler/https',
    'text/html',
    'application/xhtml+xml',
  ]),
  mail('mail', ['x-scheme-handler/mailto']),
  fileManager('fileManager', ['inode/directory']),
  text('text', [
    'text/plain',
    'text/markdown',
    'text/x-shellscript',
    'text/x-python',
    'text/x-csrc',
    'text/x-chdr',
    'text/x-c++src',
    'text/x-c++hdr',
    'text/x-java',
    'text/x-log',
  ]),
  image('image', [
    'image/png',
    'image/jpeg',
    'image/gif',
    'image/webp',
    'image/avif',
    'image/svg+xml',
    'image/bmp',
    'image/tiff',
    'image/heif',
    'image/jxl',
  ]),
  video('video', [
    'video/mp4',
    'video/webm',
    'video/matroska',
    'video/quicktime',
    'video/vnd.avi',
    'video/mpeg',
    'video/ogg',
  ]),
  audio('audio', [
    'audio/mpeg',
    'audio/flac',
    'audio/ogg',
    'audio/vnd.wave',
    'audio/mp4',
    'audio/opus',
    'audio/aac',
  ]),
  pdf('pdf', ['application/pdf']),
  archive('archive', [
    'application/zip',
    'application/x-tar',
    'application/x-7z-compressed',
    'application/vnd.rar',
    'application/gzip',
    'application/x-xz',
    'application/zstd',
  ]);

  const DefaultAppCategory(this.key, this.mimeTypes);

  /// Stable key; the settings option is `licorice_default_apps.<key>`.
  final String key;

  /// The MIME types the category sets, main one first.
  final List<String> mimeTypes;

  String get primaryMimeType => mimeTypes.first;

  String get optionId => 'licorice_default_apps.$key';
}

/// The choice value that leaves a category to the system.
const systemChoice = 'system';

/// One application offered for a category.
final class Candidate {
  const Candidate(this.entry, this.label);

  final DesktopEntry entry;

  /// The localized name, disambiguated when two candidates share one.
  final String label;

  /// The settings value: the desktop ID without `.desktop`.
  String get value => entry.choiceValue;
}

/// The applications that can be chosen for [category]: the [available]
/// entries handling its main MIME type, sorted by localized name. Equal
/// names get ` (Flatpak)` or, failing that, ` (desktop id)` appended.
List<Candidate> candidatesFor(
  DefaultAppCategory category,
  Iterable<DesktopEntry> available, {
  String? locale,
}) {
  final entries = [
    for (final entry in available)
      if (entry.handles(category.primaryMimeType)) entry,
  ];
  int byName(DesktopEntry a, DesktopEntry b) {
    final names = a
        .name(locale)
        .toLowerCase()
        .compareTo(b.name(locale).toLowerCase());
    return names != 0 ? names : a.id.compareTo(b.id);
  }

  entries.sort(byName);
  final counts = <String, int>{};
  for (final entry in entries) {
    final name = entry.name(locale);
    counts[name] = (counts[name] ?? 0) + 1;
  }
  final flatpaks = <String, int>{};
  for (final entry in entries.where((e) => e.isFlatpak)) {
    final name = entry.name(locale);
    flatpaks[name] = (flatpaks[name] ?? 0) + 1;
  }
  return [
    for (final entry in entries)
      Candidate(entry, () {
        final name = entry.name(locale);
        if (counts[name] == 1) return name;
        if (entry.isFlatpak && flatpaks[name] == 1) return '$name (Flatpak)';
        return '$name (${entry.choiceValue})';
      }()),
  ];
}

/// What a category looks like now.
final class CategoryState {
  const CategoryState({
    required this.category,
    required this.current,
    required this.currentEntry,
    required this.candidates,
    required this.userSet,
    this.missingDefaultId,
  });

  final DefaultAppCategory category;

  /// The effective default for the main MIME type, or null when nothing
  /// opens it.
  final ResolvedDefault? current;

  /// The available entry of [current].
  final DesktopEntry? currentEntry;
  final List<Candidate> candidates;

  /// Whether a user config file (`$XDG_CONFIG_HOME/*mimeapps.list`) decides
  /// the default, rather than the distribution or the application itself.
  final bool userSet;

  /// The first ID the user's file lists for the main type when none of the
  /// IDs it lists there is installed.
  final String? missingDefaultId;

  /// The choice value that shows the real state: the missing application,
  /// the user's application, or [systemChoice] when the user sets nothing.
  String get selectedValue {
    if (missingDefaultId case final id?) return choiceValueOf(id);
    if (userSet && currentEntry != null) return currentEntry!.choiceValue;
    return systemChoice;
  }
}

/// [desktopId] without the `.desktop` suffix.
String choiceValueOf(String desktopId) => desktopId.endsWith('.desktop')
    ? desktopId.substring(0, desktopId.length - 8)
    : desktopId;

/// Reads [category]'s state from the parsed [documents] (as returned by
/// [MimeApps.readAll]) and the [available] entries.
CategoryState categoryState(
  DefaultAppCategory category,
  MimeApps mimeApps,
  List<(String, MimeAppsDocument)> documents,
  Map<String, DesktopEntry> available, {
  String? locale,
}) {
  final primary = category.primaryMimeType;
  final current = mimeApps.resolve(primary, documents, available);
  final configHome = '${mimeApps.environment.configHome}/';
  String? missing;
  for (final (path, document) in documents) {
    if (!path.startsWith(configHome)) continue;
    final ids = document.values(defaultApplicationsGroup, primary);
    if (ids.isEmpty) continue;
    // The system skips missing IDs and uses the next installed one.
    if (!ids.any(available.containsKey)) missing = ids.first;
    break;
  }
  return CategoryState(
    category: category,
    current: current,
    currentEntry: current == null ? null : available[current.desktopId],
    candidates: candidatesFor(category, available.values, locale: locale),
    userSet:
        current?.source == DefaultSource.defaultApplications &&
        current!.file!.startsWith(configHome),
    missingDefaultId: missing,
  );
}

/// The user-file changes that make [entry] the default for [category]: every
/// MIME type of the category the entry handles gets it first, followed by
/// the IDs the user file listed before (so a fallback survives). Types the
/// entry does not handle are left alone.
Map<String, List<String>> planChoice(
  DefaultAppCategory category,
  DesktopEntry entry,
  MimeAppsDocument userDocument,
) => {
  for (final mimeType in category.mimeTypes)
    if (entry.handles(mimeType))
      mimeType: [
        entry.id,
        for (final id in userDocument.values(
          defaultApplicationsGroup,
          mimeType,
        ))
          if (id != entry.id) id,
      ],
};

/// The user-file changes for "system default": the category's keys are
/// removed from the user's `[Default Applications]`, nothing else.
Map<String, List<String>> planSystemDefault(DefaultAppCategory category) => {
  for (final mimeType in category.mimeTypes) mimeType: const <String>[],
};

/// Whether [entry] handles every MIME type of [category].
bool coversCategory(DefaultAppCategory category, DesktopEntry entry) =>
    category.mimeTypes.every(entry.handles);

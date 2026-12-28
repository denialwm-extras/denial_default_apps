import 'dart:async';
import 'dart:io';

import 'categories.dart';
import 'desktop_entries.dart';
import 'mimeapps.dart';
import 'portal_file_chooser.dart';
import 'xdg_environment.dart';

/// The option that picks the backend of open/save dialogs.
const fileChooserOptionId = 'licorice_default_apps.fileChooser';

/// The momentary switch that restarts `xdg-desktop-portal`.
const restartPortalOptionId = 'licorice_default_apps.restartPortal';

/// Every option the plugin shows, in page order.
final List<String> allOptionIds = [
  DefaultAppCategory.browser.optionId,
  DefaultAppCategory.mail.optionId,
  DefaultAppCategory.fileManager.optionId,
  fileChooserOptionId,
  restartPortalOptionId,
  DefaultAppCategory.text.optionId,
  DefaultAppCategory.image.optionId,
  DefaultAppCategory.video.optionId,
  DefaultAppCategory.audio.optionId,
  DefaultAppCategory.pdf.optionId,
  DefaultAppCategory.archive.optionId,
];

/// Something a row says instead of its normal description.
enum OptionNoticeKind {
  /// Writing failed; [OptionNotice.detail] has the reason.
  saveFailed,

  /// The choice does not hold: [OptionNotice.detail] is the file that
  /// decides instead (e.g. `~/.config/denial-mimeapps.list`).
  overridden,

  /// Nothing was written: the chosen app or dialog is not installed.
  notInstalled,

  /// Nothing was written: the chosen app opens none of these types.
  cannotOpen,

  /// The chosen app opens only part of the category;
  /// [OptionNotice.detail] has its name.
  partialCoverage,

  /// Another program changed the default.
  setElsewhere,

  /// A new dialog backend waits for a portal restart.
  portalPending,

  /// The user's portal file was written by hand and was kept.
  handEdited,

  /// The portal is restarting.
  restarting,

  /// The restart failed; [OptionNotice.detail] has the reason.
  restartFailed,

  /// The restart failed while the dialog in effect is a provider the
  /// plugin registered (Loaf); the row also suggests "system default".
  restartFailedNoDialog,

  /// No systemd user manager to restart the portal: a new session applies.
  needsRelogin,
}

final class OptionNotice {
  const OptionNotice(this.kind, [this.detail = '']);

  final OptionNoticeKind kind;
  final String detail;

  @override
  bool operator ==(Object other) =>
      other is OptionNotice && other.kind == kind && other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, detail);

  @override
  String toString() => 'OptionNotice($kind, $detail)';
}

/// What the files say now.
final class DefaultAppsSnapshot {
  const DefaultAppsSnapshot({
    required this.categories,
    required this.available,
    required this.backends,
    required this.systemBackends,
    required this.fileChooserValue,
    this.systemDefaults = const {},
  });

  final Map<DefaultAppCategory, CategoryState> categories;
  final Map<String, DesktopEntry> available;

  /// Installed portal backends with a file chooser.
  final List<PortalBackend> backends;

  /// The file chooser backends the system configuration prefers.
  final List<String> systemBackends;

  /// [systemChoice], or the backend the user's portal file picks.
  final String fileChooserValue;

  /// What each category opens with when the user's files set nothing: the
  /// app "system default" stands for. Missing when nothing opens it.
  final Map<DefaultAppCategory, DesktopEntry> systemDefaults;

  /// The value each option must show. The restart switch is always off.
  Map<String, Object> get effectiveValues => {
    for (final MapEntry(key: category, value: state) in categories.entries)
      category.optionId: state.selectedValue,
    fileChooserOptionId: fileChooserValue,
    restartPortalOptionId: false,
  };
}

/// Reads and writes the default applications and the dialog backend. Plain
/// Dart: the Flutter side only forwards Settings changes here.
final class DefaultAppsController {
  DefaultAppsController(
    this.environment, {
    PortalFileChooser? portal,
    MimeApps? mimeApps,
    this.locale,
    void Function(String message)? log,
  }) : mimeApps = mimeApps ?? MimeApps(environment),
       scanner = DesktopEntryScanner(environment),
       portal = portal ?? PortalFileChooser(environment),
       _log = log ?? _ignore;

  static void _ignore(String _) {}

  /// Where unexpected errors are reported; the plugin passes `debugPrint`.
  final void Function(String message) _log;

  final XdgEnvironment environment;
  final MimeApps mimeApps;
  final DesktopEntryScanner scanner;
  final PortalFileChooser portal;

  /// Locale for application names, e.g. `de_DE`.
  String? locale;

  final Map<String, OptionNotice> _notices = {};
  Map<String, Object>? _known;
  DefaultAppsSnapshot? _snapshot;
  Future<void> _queue = Future.value();
  var _restarting = false;

  /// The notice each option shows instead of its description.
  Map<String, OptionNotice> get notices => Map.unmodifiable(_notices);

  /// Whether a new dialog backend waits for a portal restart.
  bool portalPending = false;

  /// The last read state; read once if nothing was read yet.
  DefaultAppsSnapshot get snapshot => _snapshot ?? reload();

  /// The values Settings held before this session. A category whose file
  /// value differs from them was changed by another program meanwhile.
  void seed(Map<String, Object?> settingsValues) {
    _known ??= {
      for (final id in allOptionIds)
        if (settingsValues[id] case final Object value) id: value,
    };
  }

  /// Reads the files again. Categories changed by something other than this
  /// plugin get [OptionNoticeKind.setElsewhere]; [ownChange] is the option
  /// this plugin just wrote.
  DefaultAppsSnapshot reload({String? ownChange}) {
    final available = scanner.scanAvailableSync();
    final documents = mimeApps.readAllSync();
    final categories = {
      for (final category in DefaultAppCategory.values)
        category: categoryState(
          category,
          mimeApps,
          documents,
          available,
          locale: locale,
        ),
    };
    final configHome = '${environment.configHome}/';
    final systemDocuments = [
      for (final document in documents)
        if (!document.$1.startsWith(configHome)) document,
    ];
    final systemDefaults = <DefaultAppCategory, DesktopEntry>{
      for (final category in DefaultAppCategory.values)
        if (mimeApps.resolve(
              category.primaryMimeType,
              systemDocuments,
              available,
            )
            case final resolved?)
          category: ?available[resolved.desktopId],
    };
    final user = portal.userConfigSync()?.content;
    final userBackends = user == null
        ? const <String>[]
        : preferredBackends(user, fileChooserInterface);
    final snapshot = DefaultAppsSnapshot(
      categories: categories,
      available: available,
      backends: portal.availableBackendsSync(),
      systemBackends: portal.effectiveBackendsSync(includeUser: false),
      fileChooserValue: userBackends.isEmpty
          ? systemChoice
          : userBackends.first,
      systemDefaults: systemDefaults,
    );
    final effective = snapshot.effectiveValues;
    final known = _known;
    if (known != null) {
      for (final category in DefaultAppCategory.values) {
        final id = category.optionId;
        if (id != ownChange &&
            known.containsKey(id) &&
            known[id] != effective[id]) {
          _notices[id] = const OptionNotice(OptionNoticeKind.setElsewhere);
        }
      }
    }
    _known = Map.of(effective);
    _snapshot = snapshot;
    return snapshot;
  }

  /// Applies the user's choice of [value] for option [id]. Calls run one
  /// after another, never at the same time.
  Future<void> apply(String id, Object value) {
    final done = _queue.then((_) => _apply(id, value));
    _queue = done.catchError((_) {});
    return done;
  }

  /// Any error, expected or not, ends as a `saveFailed` notice on the row
  /// and a log line, never as an unhandled error in the shell.
  Future<void> _apply(String id, Object value) async {
    try {
      await _applyUnguarded(id, value);
    } on Object catch (error, stack) {
      _log('licorice_default_apps: applying $id failed: $error\n$stack');
      _notices[id] = OptionNotice(
        OptionNoticeKind.saveFailed,
        _shortReason(error),
      );
    }
  }

  static String _shortReason(Object error) {
    final text = error is FileSystemException
        ? _reason(error)
        : '$error'.trim().split('\n').first;
    return text.length > 120 ? '${text.substring(0, 119)}…' : text;
  }

  Future<void> _applyUnguarded(String id, Object value) async {
    if (id == restartPortalOptionId) {
      if (value == true) await restartPortal(onlyIfPending: true);
      return;
    }
    if (value is! String) return;
    if (id == fileChooserOptionId) {
      await _applyFileChooser(value);
    } else {
      for (final category in DefaultAppCategory.values) {
        if (category.optionId == id) await _applyCategory(category, value);
      }
    }
    reload(ownChange: id);
  }

  Future<void> _applyCategory(DefaultAppCategory category, String value) async {
    final id = category.optionId;
    _notices.remove(id);
    final Map<String, List<String>> changes;
    DesktopEntry? entry;
    if (value == systemChoice) {
      changes = planSystemDefault(category);
    } else {
      final available = snapshot.available;
      entry = available['$value.desktop'] ?? available[value];
      if (entry == null) {
        _notices[id] = const OptionNotice(OptionNoticeKind.notInstalled);
        return;
      }
      changes = planChoice(category, entry, mimeApps.readUserSync());
      if (changes.isEmpty) {
        _notices[id] = const OptionNotice(OptionNoticeKind.cannotOpen);
        return;
      }
    }
    final primary = category.primaryMimeType;
    final WriteDefaultsResult result;
    try {
      result = await mimeApps.writeDefaults(
        changes,
        check: (
          mimeType: changes.containsKey(primary) ? primary : changes.keys.first,
          expectedId: entry?.id,
          installed: snapshot.available,
        ),
      );
    } on FileSystemException catch (error) {
      _notices[id] = OptionNotice(OptionNoticeKind.saveFailed, _reason(error));
      return;
    }
    if (result.overriddenBy case final file?) {
      _notices[id] = OptionNotice(OptionNoticeKind.overridden, file);
      return;
    }
    if (entry != null && !coversCategory(category, entry)) {
      _notices[id] = OptionNotice(
        OptionNoticeKind.partialCoverage,
        entry.name(locale),
      );
    }
  }

  Future<void> _applyFileChooser(String value) async {
    _notices.remove(fileChooserOptionId);
    if (portal.fixedDir case final dir?) {
      // XDG_DESKTOP_PORTAL_DIR: xdg-desktop-portal reads only that directory.
      _notices[fileChooserOptionId] = OptionNotice(
        OptionNoticeKind.overridden,
        dir,
      );
      return;
    }
    try {
      if (value == systemChoice) {
        final reset = await portal.resetToSystem();
        if (await portal.removeUnusedProviderFiles()) portalPending = true;
        switch (reset) {
          case PortalResetResult.deleted || PortalResetResult.removedOwnLine:
            portalPending = true;
          case PortalResetResult.keptHandEdited:
            _notices[fileChooserOptionId] = const OptionNotice(
              OptionNoticeKind.handEdited,
            );
            return;
          case PortalResetResult.nothingToDelete:
            break;
        }
      } else {
        if (!snapshot.backends.any((backend) => backend.name == value)) {
          _notices[fileChooserOptionId] = const OptionNotice(
            OptionNoticeKind.notInstalled,
          );
          return;
        }
        if (await portal.chooseBackend(value)) portalPending = true;
      }
    } on FileSystemException catch (error) {
      _notices[fileChooserOptionId] = OptionNotice(
        OptionNoticeKind.saveFailed,
        _reason(error),
      );
      return;
    }
    if (portalPending) {
      _notices[fileChooserOptionId] = const OptionNotice(
        OptionNoticeKind.portalPending,
      );
    }
  }

  /// Restarts `xdg-desktop-portal`. With [onlyIfPending] (the Settings
  /// switch) nothing happens unless a new backend waits. Returns null when
  /// nothing was done.
  Future<PortalRestartResult?> restartPortal({
    bool onlyIfPending = false,
  }) async {
    if (_restarting || (onlyIfPending && !portalPending)) return null;
    _restarting = true;
    _notices[restartPortalOptionId] = const OptionNotice(
      OptionNoticeKind.restarting,
    );
    try {
      final result = await portal.restartService();
      if (result.success) {
        portalPending = false;
        _notices.remove(restartPortalOptionId);
        if (_notices[fileChooserOptionId]?.kind ==
            OptionNoticeKind.portalPending) {
          _notices.remove(fileChooserOptionId);
        }
      } else if (result.needsRelogin) {
        _notices[restartPortalOptionId] = const OptionNotice(
          OptionNoticeKind.needsRelogin,
        );
      } else {
        final effective = portal.effectiveBackendsSync().firstOrNull;
        final provider = portal.providers.any((p) => p.name == effective);
        _notices[restartPortalOptionId] = OptionNotice(
          provider
              ? OptionNoticeKind.restartFailedNoDialog
              : OptionNoticeKind.restartFailed,
          result.message,
        );
      }
      return result;
    } finally {
      _restarting = false;
    }
  }

  static String _reason(FileSystemException error) {
    final os = error.osError?.message;
    return os != null && os.isNotEmpty ? os : error.message;
  }
}

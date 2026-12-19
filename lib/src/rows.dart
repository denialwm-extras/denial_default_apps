import 'categories.dart';
import 'controller.dart';
import 'strings.dart';

/// One Settings row, without Flutter. The plugin turns it into a
/// `SettingsRow`.
final class RowSpec {
  const RowSpec({
    required this.id,
    required this.label,
    required this.description,
    this.choices = const {},
    this.isSwitch = false,
  });

  final String id;
  final String label;
  final String description;

  /// Value to label, in order. Empty for the switch.
  final Map<String, String> choices;
  final bool isSwitch;

  /// The value a choice row shows before any is saved.
  String get initial => systemChoice;
}

/// The page's rows in the order of the UI spec: three categories, the
/// dialog, the restart switch (always shown: rows cannot appear on their
/// own), then the other categories.
List<RowSpec> buildDefaultAppsRows(
  DefaultAppsSnapshot snapshot,
  Map<String, OptionNotice> notices,
  DefaultAppsStrings strings, {
  String? locale,
}) {
  RowSpec category(DefaultAppCategory category) =>
      _categoryRow(snapshot, notices, strings, category, locale);
  return [
    category(DefaultAppCategory.browser),
    category(DefaultAppCategory.mail),
    category(DefaultAppCategory.fileManager),
    _fileChooserRow(snapshot, notices, strings),
    RowSpec(
      id: restartPortalOptionId,
      label: strings.restartLabel,
      description:
          _noticeText(notices[restartPortalOptionId], strings) ??
          strings.restartDescription,
      isSwitch: true,
    ),
    category(DefaultAppCategory.text),
    category(DefaultAppCategory.image),
    category(DefaultAppCategory.video),
    category(DefaultAppCategory.audio),
    category(DefaultAppCategory.pdf),
    category(DefaultAppCategory.archive),
  ];
}

RowSpec _categoryRow(
  DefaultAppsSnapshot snapshot,
  Map<String, OptionNotice> notices,
  DefaultAppsStrings strings,
  DefaultAppCategory category,
  String? locale,
) {
  final state = snapshot.categories[category]!;
  final systemApp = snapshot.systemDefaults[category];
  final choices = <String, String>{
    systemChoice: systemApp == null
        ? strings.system
        : strings.systemWith(systemApp.name(locale)),
    for (final candidate in state.candidates) candidate.value: candidate.label,
  };
  final selected = state.selectedValue;
  if (!choices.containsKey(selected)) {
    final name = state.missingDefaultId == null
        ? state.currentEntry?.name(locale) ?? selected
        : selected;
    choices[selected] = state.missingDefaultId == null
        ? name
        : strings.notInstalledSuffix(name);
  }
  final description =
      _noticeText(notices[category.optionId], strings) ??
      (state.candidates.isEmpty
          ? strings.noApps
          : strings.categoryDescriptions[category]!);
  return RowSpec(
    id: category.optionId,
    label: strings.categoryLabels[category]!,
    description: description,
    choices: choices,
  );
}

/// [path] with the home directory written as `~`.
String _shortPath(String path) {
  final home = RegExp(r'^/home/[^/]+/').firstMatch(path);
  return home == null ? path : '~/${path.substring(home.end)}';
}

RowSpec _fileChooserRow(
  DefaultAppsSnapshot snapshot,
  Map<String, OptionNotice> notices,
  DefaultAppsStrings strings,
) {
  final installed = [for (final backend in snapshot.backends) backend.name];
  String labelOf(String backend) => strings.backendLabels[backend] ?? backend;
  final systemBackend = snapshot.systemBackends
      .where((name) => name != '*' && name != 'none')
      .firstOrNull;
  final choices = <String, String>{
    systemChoice: systemBackend == null
        ? strings.system
        : strings.systemWith(labelOf(systemBackend)),
    for (final known in strings.backendLabels.keys)
      if (installed.contains(known)) known: labelOf(known),
    for (final other in installed)
      if (!strings.backendLabels.containsKey(other)) other: other,
  };
  final selected = snapshot.fileChooserValue;
  if (!choices.containsKey(selected)) {
    choices[selected] = strings.notInstalledSuffix(labelOf(selected));
  }
  return RowSpec(
    id: fileChooserOptionId,
    label: strings.fileChooserLabel,
    description:
        _noticeText(notices[fileChooserOptionId], strings) ??
        strings.fileChooserDescription,
    choices: choices,
  );
}

String? _noticeText(
  OptionNotice? notice,
  DefaultAppsStrings strings,
) => switch (notice) {
  null => null,
  OptionNotice(kind: OptionNoticeKind.saveFailed, :final detail) =>
    strings.saveFailed(detail),
  OptionNotice(kind: OptionNoticeKind.overridden, :final detail) =>
    strings.saveFailed(strings.definedIn(_shortPath(detail))),
  OptionNotice(kind: OptionNoticeKind.notInstalled) => strings.saveFailed(
    strings.notInstalled,
  ),
  OptionNotice(kind: OptionNoticeKind.cannotOpen) => strings.saveFailed(
    strings.cannotOpen,
  ),
  OptionNotice(kind: OptionNoticeKind.partialCoverage, :final detail) =>
    strings.partialCoverage(detail),
  OptionNotice(kind: OptionNoticeKind.setElsewhere) => strings.setElsewhere,
  OptionNotice(kind: OptionNoticeKind.portalPending) => strings.portalPending,
  OptionNotice(kind: OptionNoticeKind.handEdited) => strings.handEdited,
  OptionNotice(kind: OptionNoticeKind.restarting) => strings.restarting,
  OptionNotice(kind: OptionNoticeKind.restartFailed, :final detail) =>
    strings.restartFailed(detail),
  OptionNotice(kind: OptionNoticeKind.restartFailedNoDialog, :final detail) =>
    '${strings.restartFailed(detail)} ${strings.noDialogHint}',
  OptionNotice(kind: OptionNoticeKind.needsRelogin) => strings.needsRelogin,
};

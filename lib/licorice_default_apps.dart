/// Default applications for Denial: one choice per kind of file or link,
/// written to the XDG `mimeapps.list` so it holds for the whole system, plus
/// the portal backend that draws open/save dialogs.
///
/// The files are the source of truth. An invisible applier on the main
/// output shows their values in Settings and writes only the user's own
/// choices. The pure logic lives in `core.dart`.
@Plugin()
library;

import 'dart:async';

import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_sdk/composition.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core.dart';
import 'src/old_names.dart';

/// One controller and one reconciler for the whole shell: the Settings page,
/// the action and the applier share them.
final DefaultAppsController _controller = DefaultAppsController(
  XdgEnvironment.fromEnvironment(),
  log: debugPrint,
);
final OptionReconciler _reconciler = OptionReconciler();

String _localeOf(BuildContext context) {
  final locale = Localizations.maybeLocaleOf(context);
  if (locale == null) return 'en';
  final country = locale.countryCode;
  return country == null || country.isEmpty
      ? locale.languageCode
      : '${locale.languageCode}_$country';
}

@Provides(ShellSettingsPage)
final class DefaultAppsSettings implements ShellSettingsPage {
  const DefaultAppsSettings();

  @override
  String get id => 'licorice_default_apps.settings';

  @override
  String title(BuildContext context) =>
      DefaultAppsStrings.of(_localeOf(context)).pageTitle;

  /// Built when Settings publishes the page. Choices, labels and notices
  /// stay as they are until the next publication (see the README).
  @override
  List<SettingsRow> rows(BuildContext context) {
    final locale = _localeOf(context);
    final strings = DefaultAppsStrings.of(locale);
    _controller.locale = locale;
    final rows = buildDefaultAppsRows(
      // The cached snapshot the applier keeps fresh: no scan on the UI
      // isolate at each publication. The first call reads once.
      _controller.snapshot,
      _controller.notices,
      strings,
      locale: locale,
    );
    return [
      for (final row in rows)
        SettingsRow(
          row.isSwitch
              ? SwitchOption(row.id)
              : ChoiceOption(row.id, initial: row.initial),
          label: row.label,
          description: row.description,
          choices: row.choices,
        ),
    ];
  }
}

@Provides(ShellAction)
final class RestartPortalAction implements ShellAction {
  const RestartPortalAction();

  @override
  String get id => restartPortalOptionId;

  @override
  String get provider => 'Default Apps for Denial';

  @override
  String label(BuildContext context) =>
      DefaultAppsStrings.of(_localeOf(context)).restartLabel;

  @override
  String description(BuildContext context) =>
      DefaultAppsStrings.of(_localeOf(context)).restartDescription;

  /// A shortcut is an explicit request: restart even with nothing pending.
  @override
  Future<void> invoke(ShellActionContext context) =>
      _controller.restartPortal();
}

/// The single applier. It draws nothing and takes no input; it lives on the
/// main output only, so exactly one instance runs.
@Provides(ShellSurface)
final class DefaultAppsApplier implements ShellSurface {
  const DefaultAppsApplier();

  @override
  String get id => 'licorice_default_apps.applier';

  @override
  ShellSurfaceLayer get layer => ShellSurfaceLayer.desktop;

  /// One logical pixel inside the work area of the main output, always
  /// visible, even when locked, fullscreen or in the overview.
  ///
  /// Why visible: the SDK never builds a surface whose first placement is
  /// hidden (`_hasShown` in the SDK's `shell_surface_transition.dart`
  /// returns `SizedBox.shrink()` until a visible placement), and the applier
  /// must be alive to keep Settings and the files in step. It draws nothing,
  /// has no input region and takes no focus, clicks or semantics. A request
  /// to build hidden surfaces is on the list for the SDK.
  @override
  ShellSurfacePlacement? place(ShellSurfaceEnvironment environment) {
    if (!environment.isMainOutput) return null;
    final area = environment.workArea;
    if (!area.isFinite || area.width < 1 || area.height < 1) return null;
    return ShellSurfacePlacement(
      bounds: Rect.fromLTWH(area.left, area.top, 1, 1),
      visible: true,
      occupiesDesktop: false,
    );
  }

  @override
  Widget build(BuildContext context, {required ShellSurfaceContext surface}) =>
      const IgnorePointer(
        child: ExcludeFocus(child: ExcludeSemantics(child: _Applier())),
      );
}

class _Applier extends ConsumerStatefulWidget {
  const _Applier();

  @override
  ConsumerState<_Applier> createState() => _ApplierState();
}

/// Only mounts and disposes an [ApplierSession]; the logic lives there.
class _ApplierState extends ConsumerState<_Applier> {
  late final ApplierSession _session;
  late final OldNames _oldNames;

  static Map<String, Object?> _values(ShellSettings settings) => {
    for (final id in allOptionIds) id: settings.plugins.values[id],
  };

  @override
  void initState() {
    super.initState();
    _oldNames = OldNames(ProviderScope.containerOf(context, listen: false));
    _session = ApplierSession(
      controller: _controller,
      reconciler: _reconciler,
      readOptions: () => _values(ref.read(shellSettingsProvider)),
      saveOption: (id, value) =>
          ref.read(shellSettingsProvider.notifier).setPluginOption(id, value),
    )..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.locale = _localeOf(context);
  }

  @override
  void dispose() {
    _oldNames.close();
    unawaited(_session.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      shellSettingsProvider,
      (_, next) => unawaited(_session.onSettingsChanged(_values(next))),
    );
    return const SizedBox.shrink();
  }
}

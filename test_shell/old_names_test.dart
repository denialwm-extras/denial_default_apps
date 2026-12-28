/// The shortcuts set up as `denial_default_apps` follow the new name. This one
/// needs Flutter: `flutter test test_shell`.
library;

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licorice_default_apps/src/old_names.dart';

class Keys extends ShortcutConfigurationController {
  Keys(this.bindings, {required this.listed});
  List<DenialShortcutBinding> bindings;
  List<String> listed;

  ShortcutConfigurationState get _now => ShortcutConfigurationState(
    loading: false,
    configuration: DenialShortcutConfiguration(
      revision: 1,
      shortcuts: bindings,
      supportedActions: const [],
      supportedInputs: const [],
      pluginActions: [
        for (final id in listed)
          PluginActionDescriptor(
            id: id,
            label: id,
            description: '',
            provider: '',
          ),
      ],
    ),
  );

  @override
  ShortcutConfigurationState build() => _now;

  void list(List<String> ids) {
    listed = ids;
    state = _now;
  }

  @override
  Future<bool> updateShortcut({
    required String existingShortcut,
    required DenialShortcutBinding shortcut,
  }) async {
    bindings = [
      for (final b in bindings) b.shortcut == existingShortcut ? shortcut : b,
    ];
    state = _now;
    return true;
  }

  Map<String, String> get targets => {
    for (final b in bindings)
      if (b.target case DenialShortcutPluginActionTarget(:final id))
        b.shortcut: id,
  };
}

DenialShortcutBinding key(String shortcut, String action) =>
    DenialShortcutBinding(
      shortcut: shortcut,
      target: DenialShortcutPluginActionTarget(action),
    );

Future<void> rest() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('all shortcuts move, once the new actions are there', () async {
    final keys = Keys(
      [
        key('Super+A', 'denial_default_apps.restartPortal'),
        key('Super+B', 'denial_default_apps.restartPortal'),
        key('Super+C', 'other.toggle'),
      ],
      listed: ['denial_default_apps.restartPortal'],
    );
    final c = ProviderContainer(
      overrides: [shortcutConfigurationProvider.overrideWith(() => keys)],
    );
    addTearDown(c.dispose);
    final names = OldNames(c);
    await rest();
    // The old plugin still runs.
    expect(keys.targets['Super+A'], 'denial_default_apps.restartPortal');
    keys.list(['licorice_default_apps.restartPortal']);
    await rest();
    expect(keys.targets, {
      'Super+A': 'licorice_default_apps.restartPortal',
      'Super+B': 'licorice_default_apps.restartPortal',
      'Super+C': 'other.toggle',
    });
    names.close();
  });
}

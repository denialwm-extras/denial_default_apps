import 'package:licorice_default_apps/core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

DesktopEntry app(
  String id,
  String name,
  List<String> mime, {
  String path = '/usr/share/applications/x.desktop',
  Map<String, String> names = const {},
}) => DesktopEntry(
  id: id,
  path: path,
  names: {'': name, ...names},
  mimeTypes: mime,
);

void main() {
  test('categories match the UI option IDs and the tech plan', () {
    expect(DefaultAppCategory.values.map((c) => c.optionId), [
      'licorice_default_apps.browser',
      'licorice_default_apps.mail',
      'licorice_default_apps.fileManager',
      'licorice_default_apps.text',
      'licorice_default_apps.image',
      'licorice_default_apps.video',
      'licorice_default_apps.audio',
      'licorice_default_apps.pdf',
      'licorice_default_apps.archive',
    ]);
    expect(DefaultAppCategory.browser.primaryMimeType, 'x-scheme-handler/http');
    expect(DefaultAppCategory.fileManager.mimeTypes, ['inode/directory']);
    for (final category in DefaultAppCategory.values) {
      expect(category.mimeTypes.toSet().length, category.mimeTypes.length);
    }
  });

  test('candidates handle the main type, sort by localized name and '
      'tell equal names apart', () {
    final entries = [
      app('b.desktop', 'Zen', ['x-scheme-handler/http']),
      app('a.desktop', 'firefox', ['x-scheme-handler/http']),
      app('org.mozilla.firefox.desktop', 'firefox', [
        'x-scheme-handler/http',
      ], path: '/var/lib/flatpak/exports/share/applications/f.desktop'),
      app('c.desktop', 'Chromium', ['text/html']),
      app(
        'd.desktop',
        'Browser',
        ['x-scheme-handler/http'],
        names: {'fr_FR': 'Raccourci'},
      ),
    ];
    final labels = candidatesFor(
      DefaultAppCategory.browser,
      entries,
      locale: 'fr_FR.UTF-8',
    ).map((c) => '${c.value}=${c.label}');
    expect(labels, [
      'a=firefox (a)',
      'org.mozilla.firefox=firefox (Flatpak)',
      'd=Raccourci',
      'b=Zen',
    ]);
  });

  test('a choice sets every type the app handles, keeping fallbacks', () {
    final user = MimeAppsDocument.parse(
      '[Default Applications]\nimage/png=old.desktop;imv.desktop;\n',
    );
    final imv = app('imv.desktop', 'imv', ['image/png', 'image/jpeg']);
    expect(planChoice(DefaultAppCategory.image, imv, user), {
      'image/png': ['imv.desktop', 'old.desktop'],
      'image/jpeg': ['imv.desktop'],
    });
    expect(coversCategory(DefaultAppCategory.image, imv), isFalse);
    final system = planSystemDefault(DefaultAppCategory.pdf);
    expect(system, {'application/pdf': <String>[]});
  });

  group('categoryState', () {
    late FakeHome home;
    setUp(() async => home = await FakeHome.create());
    tearDown(() => home.dispose());

    Future<CategoryState> state(
      DefaultAppCategory category,
      Map<String, DesktopEntry> available,
    ) async {
      final mimeApps = MimeApps(home.environment());
      return categoryState(
        category,
        mimeApps,
        mimeApps.readAllSync(),
        available,
      );
    }

    final loupe = app('org.gnome.Loupe.desktop', 'Loupe', ['image/png']);
    final imv = app('imv.desktop', 'imv', ['image/png']);
    final available = {loupe.id: loupe, imv.id: imv};

    test('system when only the distribution decides', () async {
      await home.write(
        '${home.systemData}/applications/mimeapps.list',
        '[Default Applications]\nimage/png=org.gnome.Loupe.desktop;\n',
      );
      final s = await state(DefaultAppCategory.image, available);
      expect(s.selectedValue, systemChoice);
      expect(s.currentEntry, same(loupe));
      expect(s.candidates.map((c) => c.value), ['imv', 'org.gnome.Loupe']);
    });

    test('the user file shows the chosen app', () async {
      await home.write(
        '${home.configHome}/mimeapps.list',
        '[Default Applications]\nimage/png=imv.desktop;\n',
      );
      final s = await state(DefaultAppCategory.image, available);
      expect(s.userSet, isTrue);
      expect(s.selectedValue, 'imv');
    });

    test('a default that is not installed stays visible', () async {
      await home.write(
        '${home.configHome}/mimeapps.list',
        '[Default Applications]\nimage/png=removed.app.desktop;\n',
      );
      final s = await state(DefaultAppCategory.image, available);
      expect(s.missingDefaultId, 'removed.app.desktop');
      expect(s.selectedValue, 'removed.app');
      expect(s.current!.desktopId, 'org.gnome.Loupe.desktop');
    });

    test('not installed only when none of the listed apps is', () async {
      await home.write(
        '${home.configHome}/mimeapps.list',
        '[Default Applications]\nimage/png=removed.app.desktop;imv.desktop;\n',
      );
      final s = await state(DefaultAppCategory.image, available);
      expect(s.missingDefaultId, null);
      expect(s.current!.desktopId, 'imv.desktop');
    });

    test('nothing installed means system with no candidates', () async {
      final s = await state(DefaultAppCategory.pdf, available);
      expect(s.current, null);
      expect(s.candidates, isEmpty);
      expect(s.selectedValue, systemChoice);
    });
  });
}

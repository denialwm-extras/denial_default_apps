import 'dart:async';
import 'dart:io';

import 'package:denial_default_apps/core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';
import 'real_desktop_files.dart';

void main() {
  late FakeHome home;
  late List<List<String>> calls;
  late int restartExitCode;
  late File userFile;
  late String portalFile;

  setUp(() async {
    home = await FakeHome.create();
    calls = [];
    restartExitCode = 0;
    userFile = File('${home.configHome}/mimeapps.list');
    portalFile = '${home.configHome}/xdg-desktop-portal/denial-portals.conf';
    await home.app(
      home.systemData,
      'firefox.desktop',
      name: 'Firefox',
      mime: ['x-scheme-handler/http', 'x-scheme-handler/https', 'text/html'],
    );
    await home.app(
      home.systemData,
      'chromium.desktop',
      name: 'Chromium',
      mime: ['x-scheme-handler/http'],
    );
    await home.app(
      home.systemData,
      'imv.desktop',
      name: 'imv',
      mime: ['image/png', 'image/jpeg'],
    );
    await home.write(
      '${home.systemConfig}/mimeapps.list',
      '[Default Applications]\nx-scheme-handler/http=chromium.desktop\n',
    );
    await home.write(
      '${home.configHome}/mimeapps.list',
      '# mine\n[Default Applications]\n'
          'x-scheme-handler/http=firefox.desktop\n'
          'text/x-foo=other.desktop\n',
    );
    await home.write(
      '${home.systemData}/xdg-desktop-portal/portals/gtk.portal',
      '[portal]\nDBusName=x\nInterfaces=$fileChooserInterface;\n',
    );
    await home.write(
      '${home.systemData}/xdg-desktop-portal/portals/gnome.portal',
      '[portal]\nDBusName=y\nInterfaces=$fileChooserInterface;\n',
    );
    await home.write(
      '${home.systemConfig}/xdg-desktop-portal/denial-portals.conf',
      '[preferred]\ndefault=gtk\n',
    );
  });

  tearDown(() => home.dispose());

  DefaultAppsController controller() {
    final environment = home.environment();
    return DefaultAppsController(
      environment,
      portal: PortalFileChooser(
        environment,
        systemConfigDirs: ['${home.systemConfig}/xdg-desktop-portal'],
        portalDirs: [
          '${home.dataHome}/xdg-desktop-portal/portals',
          '${home.systemData}/xdg-desktop-portal/portals',
        ],
        run: (executable, arguments) async {
          calls.add([executable, ...arguments]);
          return ProcessResult(1, restartExitCode, '', 'boom');
        },
      ),
    );
  }

  group('sync', () {
    test('showing the files in Settings never writes them', () async {
      final apps = controller();
      final reconciler = OptionReconciler();
      final before = await userFile.readAsString();
      final modified = (await userFile.stat()).modified;

      // Settings from an earlier session, some stale, some missing.
      final settings = <String, Object?>{
        DefaultAppCategory.browser.optionId: 'chromium',
        DefaultAppCategory.image.optionId: 'imv',
      };
      apps.seed(settings);
      reconciler.start(settings);
      final effective = apps.reload().effectiveValues;

      final toSave = reconciler.sync(effective, settings);
      expect(toSave[DefaultAppCategory.browser.optionId], 'firefox');
      expect(toSave[DefaultAppCategory.image.optionId], systemChoice);
      expect(toSave[restartPortalOptionId], false);

      // Settings echoes the saved values back: nothing to write.
      settings.addAll(toSave);
      expect(reconciler.changes(settings, effective), isEmpty);
      // A second echo of the same values changes nothing either.
      expect(reconciler.changes(Map.of(settings), effective), isEmpty);

      expect(await userFile.readAsString(), before);
      expect((await userFile.stat()).modified, modified);
      expect(File('${userFile.path}.bak').existsSync(), isFalse);
      expect(File(portalFile).existsSync(), isFalse);
      expect(calls, isEmpty);
    });

    test('a value the user picks equal to the files is not written', () {
      final apps = controller();
      final reconciler = OptionReconciler()..start({});
      final effective = apps.reload().effectiveValues;
      final settings = <String, Object?>{...effective};
      reconciler.sync(effective, {});
      expect(reconciler.changes(settings, effective), isEmpty);
    });

    test('only the user\'s different choice is applied', () async {
      final apps = controller();
      final reconciler = OptionReconciler();
      final settings = <String, Object?>{};
      reconciler.start(settings);
      var effective = apps.reload().effectiveValues;
      settings.addAll(reconciler.sync(effective, settings));

      settings[DefaultAppCategory.browser.optionId] = 'chromium';
      final changes = reconciler.changes(settings, effective);
      expect(changes, {DefaultAppCategory.browser.optionId: 'chromium'});

      await apps.apply(DefaultAppCategory.browser.optionId, 'chromium');
      final content = await userFile.readAsString();
      expect(content, contains('x-scheme-handler/http=chromium.desktop;'));
      expect(content, contains('# mine'));
      expect(content, contains('text/x-foo=other.desktop'));

      effective = apps.snapshot.effectiveValues;
      expect(effective[DefaultAppCategory.browser.optionId], 'chromium');
      // Chromium does not open https or text/html.
      expect(
        apps.notices[DefaultAppCategory.browser.optionId],
        const OptionNotice(OptionNoticeKind.partialCoverage, 'Chromium'),
      );
      // Its own write is not "set elsewhere", and nothing more to save.
      expect(reconciler.sync(effective, settings), isEmpty);
    });
  });

  group('apply', () {
    test('system default removes only the category keys', () async {
      final apps = controller()..reload();
      await apps.apply(DefaultAppCategory.browser.optionId, systemChoice);
      final content = await userFile.readAsString();
      expect(content, isNot(contains('x-scheme-handler/http=')));
      expect(content, contains('text/x-foo=other.desktop'));
      expect(
        apps.snapshot.effectiveValues[DefaultAppCategory.browser.optionId],
        systemChoice,
      );
    });

    test('an app that is not installed writes nothing', () async {
      final apps = controller()..reload();
      final before = await userFile.readAsString();
      await apps.apply(DefaultAppCategory.browser.optionId, 'ghost');
      expect(await userFile.readAsString(), before);
      expect(
        apps.notices[DefaultAppCategory.browser.optionId]?.kind,
        OptionNoticeKind.notInstalled,
      );
    });

    test('a write error is reported and nothing changes', () async {
      final apps = controller()..reload();
      await userFile.delete();
      await Directory(userFile.path).create();
      await apps.apply(DefaultAppCategory.image.optionId, 'imv');
      expect(
        apps.notices[DefaultAppCategory.image.optionId]?.kind,
        OptionNoticeKind.saveFailed,
      );
    });

    test('another program\'s change is marked', () async {
      final apps = controller()..seed({});
      apps.reload();
      await userFile.writeAsString(
        '[Default Applications]\nx-scheme-handler/http=chromium.desktop\n',
      );
      apps.reload();
      expect(
        apps.notices[DefaultAppCategory.browser.optionId]?.kind,
        OptionNoticeKind.setElsewhere,
      );
      // Choosing clears it (Firefox lacks one type: a coverage note instead).
      await apps.apply(DefaultAppCategory.browser.optionId, 'firefox');
      expect(
        apps.notices[DefaultAppCategory.browser.optionId]?.kind,
        OptionNoticeKind.partialCoverage,
      );
    });

    test(
      'a file that outranks mimeapps.list is named, nothing written',
      () async {
        await home.write(
          '${home.configHome}/denial-mimeapps.list',
          '[Default Applications]\nx-scheme-handler/http=chromium.desktop\n',
        );
        final apps = controller()..reload();
        final id = DefaultAppCategory.browser.optionId;
        expect(apps.snapshot.effectiveValues[id], 'chromium');
        final before = await userFile.readAsString();
        await apps.apply(id, 'firefox');
        expect(await userFile.readAsString(), before);
        expect(File('${userFile.path}.bak').existsSync(), isFalse);
        final notice = apps.notices[id]!;
        expect(notice.kind, OptionNoticeKind.overridden);
        expect(notice.detail, '${home.configHome}/denial-mimeapps.list');
        final row = buildDefaultAppsRows(
          apps.snapshot,
          apps.notices,
          DefaultAppsStrings.of('pt_BR'),
        ).firstWhere((row) => row.id == id);
        expect(row.description, contains('Não deu para salvar: definido em'));
        expect(row.description, contains('denial-mimeapps.list'));
      },
    );
  });

  test('an unexpected error becomes a saveFailed notice and a log', () async {
    final logs = <String>[];
    final environment = home.environment();
    final apps = DefaultAppsController(
      environment,
      mimeApps: _ThrowingMimeApps(environment),
      portal: PortalFileChooser(
        environment,
        systemConfigDirs: const [],
        portalDirs: const [],
        run: (_, _) async => ProcessResult(1, 0, '', ''),
      ),
      log: logs.add,
    )..reload();
    final before = await userFile.readAsString();
    final id = DefaultAppCategory.image.optionId;
    await apps.apply(id, 'imv');
    expect(
      apps.notices[id],
      const OptionNotice(OptionNoticeKind.saveFailed, 'Bad state: boom'),
    );
    expect(logs.single, contains('applying $id failed: Bad state: boom'));
    expect(await userFile.readAsString(), before);
    // The queue keeps working after the failure.
    await apps.apply(id, systemChoice);
    expect(logs, hasLength(2));
  });

  group('portal', () {
    test('a new dialog is pending until the restart', () async {
      final apps = controller()..reload();
      await apps.apply(fileChooserOptionId, 'gnome');
      expect(File(portalFile).readAsStringSync(), startsWith(generatedHeader));
      expect(apps.portalPending, isTrue);
      expect(apps.snapshot.fileChooserValue, 'gnome');
      expect(
        apps.notices[fileChooserOptionId]?.kind,
        OptionNoticeKind.portalPending,
      );

      await apps.apply(restartPortalOptionId, true);
      expect(calls, [
        [
          'busctl',
          '--user',
          'call',
          'org.freedesktop.DBus',
          '/org/freedesktop/DBus',
          'org.freedesktop.DBus',
          'ReloadConfig',
        ],
        ['systemctl', '--user', 'restart', 'xdg-desktop-portal.service'],
      ]);
      expect(apps.portalPending, isFalse);
      expect(apps.notices, isEmpty);
    });

    test('the switch does nothing when nothing is pending', () async {
      final apps = controller();
      final reconciler = OptionReconciler()..start({});
      final settings = <String, Object?>{};
      settings.addAll(reconciler.sync(apps.reload().effectiveValues, {}));

      settings[restartPortalOptionId] = true;
      final effective = apps.snapshot.effectiveValues;
      final changes = reconciler.changes(settings, effective);
      expect(changes, {restartPortalOptionId: true});
      await apps.apply(restartPortalOptionId, true);
      expect(calls, isEmpty);
      // The switch goes back off.
      expect(reconciler.sync(apps.snapshot.effectiveValues, settings), {
        restartPortalOptionId: false,
      });
    });

    test('a failed restart says why and stays pending', () async {
      restartExitCode = 1;
      final apps = controller()..reload();
      await apps.apply(fileChooserOptionId, 'gnome');
      await apps.restartPortal();
      expect(apps.portalPending, isTrue);
      expect(
        apps.notices[restartPortalOptionId],
        const OptionNotice(OptionNoticeKind.restartFailed, 'boom'),
      );
    });

    test('Loaf is offered, registered on choice and removed on undo', () async {
      final loaf = await home.write(
        '${home.root.path}/bin/loaf',
        'ELF... org.freedesktop.impl.portal.desktop.loaf ...',
      );
      await Process.run('chmod', ['+x', loaf.path]);
      final portalPath =
          '${home.dataHome}/xdg-desktop-portal/portals/loaf.portal';
      final servicePath =
          '${home.dataHome}/dbus-1/services/'
          'org.freedesktop.impl.portal.desktop.loaf.service';
      final apps = controller()..reload();
      expect(apps.snapshot.backends.map((b) => b.name), [
        'gnome',
        'gtk',
        'loaf',
      ]);
      expect(File(portalPath).existsSync(), isFalse, reason: 'only offered');

      await apps.apply(fileChooserOptionId, 'loaf');
      expect(
        apps.notices[fileChooserOptionId]?.kind,
        OptionNoticeKind.portalPending,
      );
      expect(apps.snapshot.fileChooserValue, 'loaf');
      expect(
        File(portalFile).readAsStringSync(),
        contains('$fileChooserInterface=loaf;gtk\n'),
      );
      expect(
        File(portalPath).readAsStringSync(),
        startsWith(generatedProviderHeader),
      );
      expect(
        File(servicePath).readAsStringSync(),
        contains(
          'Exec=/usr/bin/env -u QT_QPA_PLATFORMTHEME ${loaf.path} --portal\n',
        ),
      );

      await apps.apply(fileChooserOptionId, 'gnome');
      expect(File(portalPath).existsSync(), isFalse);
      expect(File(servicePath).existsSync(), isFalse);
      expect(apps.snapshot.backends.map((b) => b.name), contains('loaf'));

      await apps.apply(fileChooserOptionId, 'loaf');
      expect(File(servicePath).existsSync(), isTrue);
      await apps.apply(fileChooserOptionId, systemChoice);
      expect(File(portalFile).existsSync(), isFalse);
      expect(File(portalPath).existsSync(), isFalse);
      expect(File(servicePath).existsSync(), isFalse);
      expect(apps.snapshot.fileChooserValue, systemChoice);
      expect(calls, isEmpty, reason: 'nothing restarts on its own');
    });

    test('a failed restart with Loaf suggests system default', () async {
      final loaf = await home.write(
        '${home.root.path}/bin/loaf',
        'ELF... org.freedesktop.impl.portal.desktop.loaf ...',
      );
      await Process.run('chmod', ['+x', loaf.path]);
      restartExitCode = 1;
      final apps = controller()..reload();
      String restartRow(DefaultAppsStrings strings) => buildDefaultAppsRows(
        apps.snapshot,
        apps.notices,
        strings,
      ).firstWhere((row) => row.id == restartPortalOptionId).description;

      await apps.apply(fileChooserOptionId, 'gnome');
      await apps.restartPortal();
      expect(
        apps.notices[restartPortalOptionId],
        const OptionNotice(OptionNoticeKind.restartFailed, 'boom'),
      );
      expect(
        restartRow(DefaultAppsStrings.portuguese),
        'Falhou: boom. Tente de novo ou saia e entre na sessão.',
      );

      await apps.apply(fileChooserOptionId, 'loaf');
      await apps.restartPortal();
      expect(
        apps.notices[restartPortalOptionId],
        const OptionNotice(OptionNoticeKind.restartFailedNoDialog, 'boom'),
      );
      expect(
        restartRow(DefaultAppsStrings.portuguese),
        'Falhou: boom. Tente de novo ou saia e entre na sessão. '
        'Se nenhum diálogo abrir, escolha "Padrão do sistema".',
      );
      expect(
        restartRow(DefaultAppsStrings.english),
        'Failed: boom. Try again or log out and back in. '
        'If no dialog opens, choose "System default".',
      );
      final dialog = buildDefaultAppsRows(
        apps.snapshot,
        apps.notices,
        DefaultAppsStrings.portuguese,
      ).firstWhere((row) => row.id == fileChooserOptionId);
      expect(dialog.choices['loaf'], 'Loaf (gestor de arquivos)');
    });

    test('Loaf without portal mode is not offered', () async {
      final loaf = await home.write('${home.root.path}/bin/loaf', 'old loaf');
      await Process.run('chmod', ['+x', loaf.path]);
      final apps = controller()..reload();
      expect(apps.snapshot.backends.map((b) => b.name), ['gnome', 'gtk']);
      await apps.apply(fileChooserOptionId, 'loaf');
      expect(
        apps.notices[fileChooserOptionId]?.kind,
        OptionNoticeKind.notInstalled,
      );
      expect(File(portalFile).existsSync(), isFalse);
    });

    test('system default keeps a hand-edited file', () async {
      await home.write(portalFile, '[preferred]\ndefault=gnome\n');
      final apps = controller()..reload();
      expect(apps.snapshot.fileChooserValue, 'gnome');
      await apps.apply(fileChooserOptionId, systemChoice);
      expect(File(portalFile).existsSync(), isTrue);
      expect(
        apps.notices[fileChooserOptionId]?.kind,
        OptionNoticeKind.handEdited,
      );
    });
  });

  group('rows', () {
    test('follow the UI spec order and show the real state', () async {
      await home.write(
        '${home.configHome}/mimeapps.list',
        '[Default Applications]\nimage/png=gone.desktop\n',
      );
      final apps = controller()..reload();
      final rows = buildDefaultAppsRows(
        apps.snapshot,
        apps.notices,
        DefaultAppsStrings.portuguese,
      );
      expect([for (final row in rows) row.id], allOptionIds);
      final browser = rows.first;
      expect(browser.label, 'Navegador');
      expect(browser.choices, {
        systemChoice: 'Padrão do sistema (Chromium)',
        'chromium': 'Chromium',
        'firefox': 'Firefox',
      });
      final mail = rows[1];
      expect(mail.choices, {systemChoice: 'Padrão do sistema'});
      expect(mail.description, 'Nenhum app instalado abre isso.');
      final dialog = rows[3];
      expect(dialog.choices, {
        systemChoice: 'Padrão do sistema (GTK)',
        'gtk': 'GTK',
        'gnome': 'GNOME (estilo Nautilus)',
      });
      expect(
        dialog.description,
        'Janela que os apps abrem para salvar ou abrir arquivos '
        '(ex.: salvar um print).',
      );
      expect(
        DefaultAppsStrings.portuguese.categoryDescriptions[DefaultAppCategory
            .fileManager],
        'Abre pastas e "Mostrar na pasta". '
        'A janela de salvar fica em "Diálogo de abrir/salvar".',
      );
      final english = buildDefaultAppsRows(
        apps.snapshot,
        apps.notices,
        DefaultAppsStrings.english,
      );
      expect(
        DefaultAppsStrings.english.categoryDescriptions[DefaultAppCategory
            .fileManager],
        'Opens folders and "Show in folder". '
        'The save window is set in "Open/save dialog".',
      );
      expect(
        english[3].description,
        'The window apps open to save or open files (e.g. saving a screenshot).',
      );
      expect(rows[4].isSwitch, isTrue);
      final image = rows[6];
      expect(image.choices['gone'], 'gone (não instalado)');
      expect(apps.snapshot.effectiveValues[image.id], 'gone');
    });
  });

  group('ApplierSession', () {
    test('start only shows the files; a user choice is written once', () async {
      final settings = <String, Object?>{
        DefaultAppCategory.browser.optionId: 'chromium',
      };
      final saved = <String, Object>{};
      final session = ApplierSession(
        controller: controller(),
        reconciler: OptionReconciler(),
        readOptions: () => Map.of(settings),
        saveOption: (id, value) {
          saved[id] = value;
          settings[id] = value;
        },
        debounce: const Duration(milliseconds: 20),
      )..start();
      final before = await userFile.readAsString();
      await Future<void>.delayed(Duration.zero);
      expect(saved[DefaultAppCategory.browser.optionId], 'firefox');
      expect(await userFile.readAsString(), before);

      // The plugin's own save coming back from Settings writes nothing.
      await session.onSettingsChanged(Map.of(settings));
      expect(await userFile.readAsString(), before);

      settings[DefaultAppCategory.browser.optionId] = 'chromium';
      await session.onSettingsChanged(Map.of(settings));
      expect(
        await userFile.readAsString(),
        contains('x-scheme-handler/http=chromium.desktop'),
      );

      // An outside edit reaches Settings after the debounce.
      await userFile.writeAsString(
        '[Default Applications]\nx-scheme-handler/http=firefox.desktop\n',
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(settings[DefaultAppCategory.browser.optionId], 'firefox');

      await session.close();
      settings[DefaultAppCategory.browser.optionId] = 'chromium';
      final closed = await userFile.readAsString();
      await session.onSettingsChanged(Map.of(settings));
      expect(await userFile.readAsString(), closed);
      expect(calls, isEmpty, reason: 'nothing restarts the portal');
    });
  });

  group('installed apps', () {
    test(
      'an app installed after start reaches the page without a restart',
      () async {
        final apps = controller();
        final settings = <String, Object?>{};
        final session = ApplierSession(
          controller: apps,
          reconciler: OptionReconciler(),
          readOptions: () => Map.of(settings),
          saveOption: (id, value) => settings[id] = value,
          debounce: const Duration(milliseconds: 20),
        )..start();
        List<String> archiveChoices() =>
            buildDefaultAppsRows(
                  apps.snapshot,
                  apps.notices,
                  DefaultAppsStrings.of('pt_BR'),
                )
                .firstWhere(
                  (row) => row.id == DefaultAppCategory.archive.optionId,
                )
                .choices
                .keys
                .toList();
        expect(archiveChoices(), [systemChoice]);

        // Like `pacman -S ark` while the shell runs.
        await home.write(
          '${home.systemData}/applications/org.kde.ark.desktop',
          arkDesktop,
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(archiveChoices(), [systemChoice, 'org.kde.ark']);

        // And removing it takes it away again.
        await File('${home.systemData}/applications/org.kde.ark.desktop')
            .delete();
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(archiveChoices(), [systemChoice]);
        await session.close();
        expect(await userFile.readAsString(), contains('# mine'));
      },
    );

    test('other files in applications/ do not trigger a reload', () async {
      final dir = '${home.systemData}/applications';
      var calls = 0;
      final watcher = ConfigWatcher(
        home.configHome,
        () => calls++,
        applicationDirs: [dir, '${home.dataHome}/applications'],
        debounce: const Duration(milliseconds: 20),
      )..start();
      await home.write('$dir/notes.txt', 'x');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(calls, 0);
      await home.write('$dir/mimeinfo.cache', '[MIME Cache]\n');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(calls, 1);
      await watcher.close();
      await home.write('$dir/late.desktop', '[Desktop Entry]\n');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(calls, 1);
    });
  });

  group('ConfigWatcher', () {
    test('merges a burst of writes into one call', () async {
      await Directory(home.configHome).create(recursive: true);
      var count = 0;
      final watcher = ConfigWatcher(
        home.configHome,
        () => count++,
        debounce: const Duration(milliseconds: 100),
      )..start();
      addTearDown(watcher.close);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await userFile.writeAsString('[Default Applications]\n');
      await userFile.writeAsString('[Default Applications]\nx=y.desktop\n');
      await File('${home.configHome}/unrelated.conf').writeAsString('x');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(count, 1);

      await home.write(portalFile, '[preferred]\n');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(count, 2);
    });

    test('does nothing after close', () async {
      await Directory(home.configHome).create(recursive: true);
      var count = 0;
      final watcher = ConfigWatcher(
        home.configHome,
        () => count++,
        debounce: const Duration(milliseconds: 50),
      )..start();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await userFile.writeAsString('[Default Applications]\n');
      await watcher.close();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(count, 0);
    });
  });
}

final class _ThrowingMimeApps extends MimeApps {
  _ThrowingMimeApps(super.environment);

  @override
  Future<WriteDefaultsResult> writeDefaults(
    Map<String, List<String>> changes, {
    DefaultsCheck? check,
  }) => throw StateError('boom');
}

// Portability and malformed-input cases from the T9 audit. Each group names
// the audit item it covers (review-round5/AUDITORIA.md).
import 'dart:async';
import 'dart:io';

import 'package:denial_default_apps/core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

final bool _isRoot =
    Process.runSync('id', ['-u']).stdout.toString().trim() == '0';

void main() {
  late FakeHome home;
  late List<List<String>> calls;
  setUp(() async {
    home = await FakeHome.create();
    calls = [];
  });
  tearDown(() async {
    // Undo a chmod so the fake home can be deleted.
    await Process.run('chmod', ['-R', 'u+rwx', home.root.path]);
    await home.dispose();
  });

  String portals(String dir) => '$dir/xdg-desktop-portal/portals';

  Future<void> install(String name, {String? dir}) => home.write(
    '${dir ?? portals(home.systemData)}/$name.portal',
    '[portal]\nDBusName=x.$name\nInterfaces=$fileChooserInterface;\n',
  );

  Future<ProcessResult> record(String program, List<String> arguments) async {
    calls.add([program, ...arguments]);
    return ProcessResult(1, 0, '', '');
  }

  PortalFileChooser chooser({
    String desktop = 'Denial',
    Map<String, String> extra = const {},
    ProcessRunner? run,
  }) => PortalFileChooser(
    home.environment(desktop: desktop, extra: extra),
    sysconfDir: null,
    dataDir: null,
    run: run ?? record,
  );

  DefaultAppsController controller({
    Map<String, String> extra = const {},
    ProcessRunner? run,
  }) {
    final environment = home.environment(extra: extra);
    return DefaultAppsController(
      environment,
      portal: PortalFileChooser(
        environment,
        sysconfDir: null,
        dataDir: null,
        run: run ?? record,
      ),
    );
  }

  String userConf(String name) => '${home.configHome}/xdg-desktop-portal/$name';

  group('B5 XDG_CURRENT_DESKTOP', () {
    test('"Denial": denial-portals.conf and denial-mimeapps.list', () {
      final c = chooser();
      expect(c.userConfigPath, userConf('denial-portals.conf'));
      expect(
        MimeApps(home.environment()).lookupPaths.first,
        '${home.configHome}/denial-mimeapps.list',
      );
    });

    test('"Denial:wlroots": writes denial-, reads denial-, wlroots-, '
        'then portals.conf', () async {
      await install('gtk');
      await install('gnome');
      await install('kde');
      final system = '${home.systemData}/xdg-desktop-portal';
      await home.write('$system/portals.conf', '[preferred]\ndefault=kde\n');
      await home.write(
        '$system/wlroots-portals.conf',
        '[preferred]\ndefault=gnome\n',
      );
      final c = chooser(desktop: 'Denial:wlroots');
      expect(c.environment.desktopFileNames, ['denial', 'wlroots']);
      expect(c.userConfigPath, userConf('denial-portals.conf'));
      expect(c.effectiveBackendsSync(), ['gnome']);
      await home.write(
        '$system/denial-portals.conf',
        '[preferred]\ndefault=gtk\n',
      );
      expect(c.effectiveBackendsSync(), ['gtk']);
      expect(await c.setBackend('kde'), isTrue);
      expect(File(userConf('denial-portals.conf')).existsSync(), isTrue);
      expect(c.effectiveBackendsSync(), ['kde']);
    });

    test('empty: only portals.conf is read and written', () async {
      await install('gtk');
      await install('gnome');
      final system = '${home.systemData}/xdg-desktop-portal';
      await home.write(
        '$system/denial-portals.conf',
        '[preferred]\ndefault=gnome\n',
      );
      await home.write('$system/portals.conf', '[preferred]\ndefault=gtk\n');
      final c = chooser(desktop: '');
      expect(c.environment.desktopFileNames, isEmpty);
      expect(c.userConfigPath, userConf('portals.conf'));
      expect(c.effectiveBackendsSync(), ['gtk']);
      expect(await c.setBackend('gnome'), isTrue);
      expect(
        File(userConf('portals.conf')).readAsStringSync(),
        startsWith(generatedHeader),
      );
      expect(c.effectiveBackendsSync(), ['gnome']);
      expect(await c.resetToSystem(), PortalResetResult.deleted);
      expect(File(userConf('portals.conf')).existsSync(), isFalse);
    });

    test('another desktop ("Hyprland") gets its own file', () async {
      await install('gtk');
      await home.write(
        '${home.systemData}/xdg-desktop-portal/denial-portals.conf',
        '[preferred]\ndefault=gtk\n',
      );
      final c = chooser(desktop: 'Hyprland');
      expect(c.userConfigPath, userConf('hyprland-portals.conf'));
      expect(c.systemConfigsSync(), isEmpty, reason: 'denial- is not read');
    });

    test('names xdg-desktop-portal rejects are dropped', () {
      final c = chooser(desktop: '../../evil:De nial:Denial:');
      expect(c.environment.desktopFileNames, ['denial']);
      expect(c.userConfigPath, userConf('denial-portals.conf'));
      expect(
        MimeApps(c.environment).lookupPaths,
        everyElement(isNot(contains('..'))),
      );
    });
  });

  group('B1 XDG_DESKTOP_PORTAL_DIR', () {
    test('only that directory is read and nothing is written', () async {
      final fixed = '${home.root.path}/fixed';
      await install('gtk', dir: fixed);
      await install('gnome', dir: fixed);
      await home.write('$fixed/portals.conf', '[preferred]\ndefault=gnome\n');
      await install('kde');
      await home.write(
        userConf('denial-portals.conf'),
        '[preferred]\n$fileChooserInterface=kde\n',
      );
      await home.loaf();
      final extra = {'XDG_DESKTOP_PORTAL_DIR': fixed};
      final c = chooser(extra: extra);
      expect(c.fixedDir, fixed);
      expect(c.portalDirs, [fixed]);
      expect(c.systemConfigDirs, [fixed]);
      expect(c.availableBackendsSync().map((b) => b.name), ['gnome', 'gtk']);
      expect(c.userConfigSync(), isNull, reason: '~/.config is ignored');
      expect(c.effectiveBackendsSync(), ['gnome']);

      final before = home.tree();
      expect(await c.chooseBackend('gtk'), isFalse);
      final apps = controller(extra: extra)..reload();
      await apps.apply(fileChooserOptionId, 'gtk');
      expect(
        apps.notices[fileChooserOptionId],
        OptionNotice(OptionNoticeKind.overridden, fixed),
      );
      await apps.apply(fileChooserOptionId, systemChoice);
      expect(home.tree(), before);
    });
  });

  group('B2 no /etc, no /usr/share (NixOS, Guix)', () {
    test('missing system directories read as empty and never throw', () async {
      final c = PortalFileChooser(
        home.environment(),
        sysconfDir: '${home.root.path}/no-etc',
        dataDir: '${home.root.path}/no-usr-share',
        run: record,
      );
      expect(c.fileChooserBackendsSync(), isEmpty);
      expect(c.availableBackendsSync(), isEmpty);
      expect(c.systemConfigsSync(), isEmpty);
      expect(c.effectiveBackendsSync(), isEmpty);
      expect(c.userConfigSync(), isNull);
      expect(await c.resetToSystem(), PortalResetResult.nothingToDelete);
      expect(MimeApps(home.environment()).readAllSync(), isEmpty);
      expect(DesktopEntryScanner(home.environment()).scanAllSync(), isEmpty);
    });

    test('the XDG defaults apply when the variables are unset', () {
      final environment = XdgEnvironment.fromEnvironment({'HOME': '/h'});
      expect(environment.configDirs, ['/etc/xdg']);
      expect(environment.dataDirs, ['/usr/local/share', '/usr/share']);
      expect(environment.runtimeDir, isNull);
      expect(environment.portalDir, isNull);
      expect(environment.desktopFileNames, isEmpty);
    });
  });

  group('B3 restart without systemd', () {
    test('ReloadConfig falls back from busctl to gdbus to dbus-send', () async {
      Future<ProcessResult> only(
        String available,
        String program,
        List<String> arguments,
      ) async {
        calls.add([program, ...arguments]);
        if (program != available && program != 'systemctl') {
          throw ProcessException(program, arguments, 'not found');
        }
        return ProcessResult(1, 0, '', '');
      }

      await chooser(run: (p, a) => only('gdbus', p, a)).restartService();
      expect(calls.map((call) => call.first), ['busctl', 'gdbus', 'systemctl']);
      expect(calls[1], [
        'gdbus',
        'call',
        '--session',
        '--dest',
        'org.freedesktop.DBus',
        '--object-path',
        '/org/freedesktop/DBus',
        '--method',
        'org.freedesktop.DBus.ReloadConfig',
      ]);
      calls.clear();
      await chooser(run: (p, a) => only('dbus-send', p, a)).restartService();
      expect(calls.map((call) => call.first), [
        'busctl',
        'gdbus',
        'dbus-send',
        'systemctl',
      ]);
      expect(calls[2], [
        'dbus-send',
        '--session',
        '--print-reply',
        '--dest=org.freedesktop.DBus',
        '/org/freedesktop/DBus',
        'org.freedesktop.DBus.ReloadConfig',
      ]);
    });

    test(
      'no systemd user manager: asks to log in again, kills nothing',
      () async {
        await Directory('${home.runtimeDir}/systemd').delete();
        final result = await chooser().restartService();
        expect(result.success, isFalse);
        expect(result.needsRelogin, isTrue);
        expect(calls.map((call) => call.first), ['busctl']);
      },
    );

    test('no XDG_RUNTIME_DIR and no systemctl: log in again', () async {
      final result = await chooser(
        extra: {'XDG_RUNTIME_DIR': ''},
        run: (program, arguments) async {
          calls.add([program, ...arguments]);
          throw ProcessException(program, arguments, 'not found');
        },
      ).restartService();
      expect(result.needsRelogin, isTrue);
      expect(calls.map((call) => call.first), [
        'busctl',
        'gdbus',
        'dbus-send',
        'systemctl',
      ]);
    });

    test(
      'the row says to log out and back in; the choice stays pending',
      () async {
        await install('gtk');
        await install('gnome');
        await Directory('${home.runtimeDir}/systemd').delete();
        final apps = controller()..reload();
        await apps.apply(fileChooserOptionId, 'gnome');
        await apps.restartPortal();
        expect(apps.portalPending, isTrue);
        expect(
          apps.notices[restartPortalOptionId],
          const OptionNotice(OptionNoticeKind.needsRelogin),
        );
        for (final (strings, text) in [
          (
            DefaultAppsStrings.portuguese,
            'Neste sistema, a troca vale depois de sair e entrar na sessão.',
          ),
          (
            DefaultAppsStrings.english,
            'On this system, the change applies after you log out and back in.',
          ),
        ]) {
          final row = buildDefaultAppsRows(
            apps.snapshot,
            apps.notices,
            strings,
          ).firstWhere((row) => row.id == restartPortalOptionId);
          expect(row.description, text);
        }
        final programs = {for (final call in calls) call.first};
        expect(programs, isNot(contains(anyOf('kill', 'pkill', 'killall'))));
      },
    );

    test('a systemctl error and a timeout are reported', () async {
      final failed = await chooser(
        run: (program, _) async => program == 'systemctl'
            ? ProcessResult(1, 1, '', 'Failed to connect to bus\n')
            : ProcessResult(1, 0, '', ''),
      ).restartService();
      expect(failed.message, 'Failed to connect to bus');
      expect(failed.needsRelogin, isFalse);
      final hanging = await chooser(
        run: (_, _) => Completer<ProcessResult>().future,
      ).restartService(timeout: const Duration(milliseconds: 10));
      expect(hanging.message, contains('no answer'));
    });
  });

  group('B4 env in Exec=', () {
    test('the env in PATH is used, else /usr/bin/env', () async {
      final loaf = await home.loaf();
      await install('gtk');
      final service =
          '${home.dataHome}/dbus-1/services/'
          'org.freedesktop.impl.portal.desktop.loaf.service';
      final c = chooser();
      await c.chooseBackend('loaf');
      expect(
        File(service).readAsStringSync(),
        contains('Exec=/usr/bin/env -u QT_QPA_PLATFORMTHEME ${loaf.path}'),
      );
      final env = await home.write('${home.root.path}/bin/env', '');
      await Process.run('chmod', ['+x', env.path]);
      await c.chooseBackend('loaf');
      expect(
        File(service).readAsStringSync(),
        contains('Exec=${env.path} -u QT_QPA_PLATFORMTHEME ${loaf.path}'),
      );
    });
  });

  group('B6 Loaf and missing backends', () {
    test('no backend at all: only "system default", nothing written', () async {
      final apps = controller()..reload();
      final row = buildDefaultAppsRows(
        apps.snapshot,
        apps.notices,
        DefaultAppsStrings.portuguese,
      ).firstWhere((row) => row.id == fileChooserOptionId);
      expect(row.choices.keys, [systemChoice]);
      final before = home.tree();
      await apps.apply(fileChooserOptionId, 'gtk');
      expect(
        apps.notices[fileChooserOptionId]?.kind,
        OptionNoticeKind.notInstalled,
      );
      await apps.apply(fileChooserOptionId, systemChoice);
      expect(home.tree(), before);
    });

    test('Loaf needs an executable with its bus name', () async {
      await install('gtk');
      final loaf = await home.loaf();
      expect(chooser().availableBackendsSync().map((b) => b.name), [
        'gtk',
        'loaf',
      ]);
      await Process.run('chmod', ['-x', loaf.path]);
      expect(chooser().availableBackendsSync().map((b) => b.name), ['gtk']);
    });

    test('"system default" never leaves an empty FileChooser', () async {
      await install('gtk');
      await install('gnome');
      await home.loaf();
      await home.write(
        '${home.systemData}/xdg-desktop-portal/denial-portals.conf',
        '[preferred]\ndefault=gtk\n',
      );
      final apps = controller()..reload();
      for (final value in ['loaf', 'gnome', systemChoice]) {
        await apps.apply(fileChooserOptionId, value);
        for (final file
            in Directory(home.root.path)
                .listSync(recursive: true)
                .whereType<File>()
                .where((file) => file.path.endsWith('portals.conf'))) {
          final entry = preferredEntry(
            file.readAsStringSync(),
            fileChooserInterface,
          );
          expect(entry, anyOf(isNull, isNotEmpty));
          expect(entry ?? const [], isNot(contains('none')));
        }
      }
      expect(File(userConf('denial-portals.conf')).existsSync(), isFalse);
      expect(apps.portal.effectiveBackendsSync(), ['gtk']);
    });
  });

  group('B7 ~/.local stays clean', () {
    test('reading and listing never write', () async {
      await install('gtk');
      await home.loaf();
      final before = home.tree();
      final apps = controller()..reload();
      apps.portal.availableBackendsSync();
      apps.portal.effectiveBackendsSync();
      buildDefaultAppsRows(
        apps.snapshot,
        apps.notices,
        DefaultAppsStrings.portuguese,
      );
      expect(home.tree(), before);
    });

    test(
      'undo removes the files and the directories the plugin made',
      () async {
        await install('gtk');
        await home.loaf();
        await Directory(home.dataHome).create(recursive: true);
        final c = chooser();
        await c.chooseBackend('loaf');
        final portal =
            '${home.dataHome}/xdg-desktop-portal/portals/loaf.portal';
        expect(
          File(portal).readAsStringSync(),
          contains('$createdDirPrefix${home.dataHome}/xdg-desktop-portal\n'),
        );
        expect(
          parsePortalBackend('loaf', File(portal).readAsStringSync()),
          isNotNull,
        );
        await c.chooseBackend('gtk');
        expect(Directory(home.dataHome).listSync(), isEmpty);
      },
    );

    test('directories that existed or are no longer empty stay', () async {
      await install('gtk');
      await home.loaf();
      final mine = await home.write(
        '${home.dataHome}/dbus-1/services/mine.service',
        '[D-BUS Service]\nName=mine\n',
      );
      final c = chooser();
      await c.chooseBackend('loaf');
      final extra = await home.write(
        '${home.dataHome}/xdg-desktop-portal/portals/other.portal',
        '[portal]\n',
      );
      await c.chooseBackend('gtk');
      expect(mine.existsSync(), isTrue);
      expect(extra.existsSync(), isTrue);
      expect(
        Directory('${home.dataHome}/dbus-1/services').listSync(),
        hasLength(1),
      );
    });
  });

  group('B8 Flatpak and Snap exports', () {
    test('every XDG_DATA_DIRS entry is scanned and watched', () async {
      final snap = '${home.root.path}/var/lib/snapd/desktop';
      final environment = home.environment(
        extra: {
          'XDG_DATA_DIRS': '${home.flatpakData}:$snap:${home.systemData}',
        },
      );
      expect(environment.applicationDirs, [
        '${home.dataHome}/applications',
        '${home.flatpakData}/applications',
        '$snap/applications',
        '${home.systemData}/applications',
      ]);
      await home.app(home.flatpakData, 'org.flatpak.App.desktop', name: 'F');
      await home.app(snap, 'snapapp_snapapp.desktop', name: 'S');
      expect(
        DesktopEntryScanner(environment).scanAvailableSync().keys,
        containsAll(['org.flatpak.App.desktop', 'snapapp_snapapp.desktop']),
      );

      var changes = 0;
      final watcher = ConfigWatcher(
        home.configHome,
        () => changes++,
        applicationDirs: environment.applicationDirs,
        debounce: const Duration(milliseconds: 20),
      )..start();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await home.app(snap, 'other_other.desktop', name: 'O');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await watcher.close();
      expect(changes, 1);
    });
  });

  group('C mimeapps.list', () {
    late MimeApps mimeApps;
    late File user;
    setUp(() {
      mimeApps = MimeApps(home.environment());
      user = File('${home.configHome}/mimeapps.list');
    });

    Future<WriteDefaultsResult> write() => mimeApps.writeDefaults({
      'text/plain': ['a.desktop'],
    });

    test('missing and empty files', () async {
      expect(mimeApps.readUserSync().toString(), '');
      await home.write(user.path, '');
      await write();
      expect(
        user.readAsStringSync(),
        '[Default Applications]\ntext/plain=a.desktop;\n',
      );
    });

    test('a line without "=" and junk stay untouched', () {
      const text = '[Default Applications]\njunk\n=x\ntext/plain=b.desktop\n';
      final document = MimeAppsDocument.parse(text);
      expect(document.keys(defaultApplicationsGroup), ['text/plain']);
      document.setValues(defaultApplicationsGroup, 'text/plain', ['a.desktop']);
      expect(
        document.toString(),
        '[Default Applications]\njunk\n=x\ntext/plain=a.desktop;\n',
      );
    });

    test('a repeated group merges and the last key wins, as in GLib', () {
      final document = MimeAppsDocument.parse(
        '[Default Applications]\ntext/plain=a.desktop\n'
        '[Added Associations]\n'
        '[Default Applications]\ntext/plain=b.desktop\nimage/png=c.desktop\n',
      );
      expect(document.values(defaultApplicationsGroup, 'text/plain'), [
        'b.desktop',
      ]);
      expect(document.keys(defaultApplicationsGroup), [
        'text/plain',
        'image/png',
      ]);
      document.setValues(defaultApplicationsGroup, 'text/plain', ['d.desktop']);
      expect(document.values(defaultApplicationsGroup, 'text/plain'), [
        'd.desktop',
      ]);
      document.setValues(defaultApplicationsGroup, 'text/plain', []);
      expect(document.values(defaultApplicationsGroup, 'text/plain'), isEmpty);
      expect(document.toString(), isNot(contains('text/plain')));
    });

    test('a byte order mark in the text and CRLF are kept', () {
      final document = MimeAppsDocument.parse(
        '\uFEFF[Default Applications]\r\ntext/plain=b.desktop\r\n',
      );
      expect(document.values(defaultApplicationsGroup, 'text/plain'), [
        'b.desktop',
      ]);
      document.setValues(defaultApplicationsGroup, 'text/plain', ['a.desktop']);
      expect(
        document.toString(),
        '\uFEFF[Default Applications]\r\ntext/plain=a.desktop;\r\n',
      );
    });

    test('a broken link or a link loop is never replaced', () async {
      await Directory(home.configHome).create(recursive: true);
      final link = Link(user.path);
      await link.create('${home.root.path}/nowhere');
      await expectLater(write(), throwsA(isA<FileSystemException>()));
      expect(link.targetSync(), '${home.root.path}/nowhere');
      await link.delete();
      await link.create(user.path);
      expect(mimeApps.readAllSync(), isEmpty);
      await expectLater(write(), throwsA(isA<FileSystemException>()));
      expect(FileSystemEntity.isLinkSync(user.path), isTrue);
    });

    test('a directory in place of the file is skipped and kept', () async {
      await Directory(user.path).create(recursive: true);
      expect(mimeApps.readAllSync(), isEmpty);
      await expectLater(write(), throwsA(isA<FileSystemException>()));
      expect(Directory(user.path).existsSync(), isTrue);
      expect(Directory(home.configHome).listSync(), hasLength(1));
    });

    test('no write permission is a saveFailed notice', () async {
      await home.app(
        home.systemData,
        'a.desktop',
        name: 'A',
        mime: ['text/plain'],
      );
      await home.write(user.path, '[Default Applications]\n');
      await Process.run('chmod', ['555', home.configHome]);
      final apps = controller()..reload();
      await apps.apply(DefaultAppCategory.text.optionId, 'a');
      expect(
        apps.notices[DefaultAppCategory.text.optionId]?.kind,
        OptionNoticeKind.saveFailed,
      );
      expect(user.readAsStringSync(), '[Default Applications]\n');
    }, skip: _isRoot ? 'root ignores file permissions' : null);
  });

  group('C denial-portals.conf', () {
    late String path;
    setUp(() async {
      path = userConf('denial-portals.conf');
      await install('gtk');
      await install('gnome');
    });

    test('missing, empty or without [preferred]: not in effect', () async {
      final c = chooser();
      expect(c.userConfigSync(), isNull);
      expect(await c.resetToSystem(), PortalResetResult.nothingToDelete);
      await home.write(path, '');
      expect(c.userConfigSync(), isNull);
      await home.write(path, 'junk without equals\n[other]\n');
      expect(c.userConfigSync(), isNull);
      expect(c.effectiveBackendsSync(), isEmpty);
    });

    test('a hand-written file without [preferred] keeps its lines', () async {
      await home.write(path, '# mine\n[other]\nkey=1\n');
      final c = chooser();
      expect(await c.setBackend('gnome'), isTrue);
      final text = File(path).readAsStringSync();
      expect(text, startsWith('# mine\n[other]\nkey=1\n'));
      expect(text, isNot(startsWith(generatedHeader)));
      expect(c.effectiveBackendsSync(), ['gnome']);
      expect(await c.resetToSystem(), PortalResetResult.removedOwnLine);
      expect(File(path).readAsStringSync(), contains('# mine\n[other]\nkey=1'));
    });

    test('a repeated [preferred] group: the last key wins everywhere', () {
      const text =
          '[preferred]\n$fileChooserInterface=gtk\n'
          '[other]\n'
          '[preferred]\n$fileChooserInterface=kde\nnoequals\n';
      expect(preferredEntry(text, fileChooserInterface), ['kde']);
      final mine = buildUserPortalConfig(text, 'gnome', generated: false);
      expect(preferredEntry(mine, fileChooserInterface), ['gnome']);
      expect(mine, contains('$disabledLinePrefix$fileChooserInterface=gtk'));
      expect(mine, contains('$disabledLinePrefix$fileChooserInterface=kde'));
      expect(removeOwnFileChooserLine(mine), text);
      final generated = buildUserPortalConfig(text, 'gnome');
      expect(
        generated.split('\n').where((l) => l.startsWith(fileChooserInterface)),
        hasLength(1),
      );
      expect(preferredEntry(generated, fileChooserInterface), ['gnome']);
    });

    test('a byte order mark is read and dropped; CRLF is kept', () async {
      // Dart's UTF-8 decoder drops a leading BOM, which GLib would reject.
      await home.write(path, '\uFEFF[preferred]\r\ndefault=gtk\r\n');
      final c = chooser();
      expect(c.userConfigSync()?.path, path);
      expect(await c.setBackend('gnome'), isTrue);
      final set = File(path).readAsStringSync();
      expect(set, startsWith('[preferred]\r\ndefault=gtk\r\n'));
      expect(set, contains('$fileChooserInterface=gnome\r\n'));
      expect(await c.resetToSystem(), PortalResetResult.removedOwnLine);
      expect(File(path).readAsStringSync(), '[preferred]\r\ndefault=gtk\r\n');
    });

    test('a valid link is followed and stays a link', () async {
      final target = await home.write(
        '${home.root.path}/dotfiles/portals.conf',
        '[preferred]\ndefault=gtk\n',
      );
      await Directory(userConf('')).create(recursive: true);
      await Link(path).create(target.path);
      final c = chooser();
      expect(await c.setBackend('gnome'), isTrue);
      expect(FileSystemEntity.isLinkSync(path), isTrue);
      expect(target.readAsStringSync(), contains('=gnome'));
      expect(await c.resetToSystem(), PortalResetResult.removedOwnLine);
      expect(target.readAsStringSync(), '[preferred]\ndefault=gtk\n');
    });

    test('a broken link, a loop or a directory is never replaced', () async {
      await Directory(userConf('')).create(recursive: true);
      for (final make in <Future<void> Function()>[
        () => Link(path).create('${home.root.path}/nowhere'),
        () => Link(path).create(path),
        () => Directory(path).create(),
      ]) {
        await make();
        final before = home.tree();
        final apps = controller()..reload();
        await apps.apply(fileChooserOptionId, 'gnome');
        expect(
          apps.notices[fileChooserOptionId]?.kind,
          OptionNoticeKind.saveFailed,
        );
        await apps.apply(fileChooserOptionId, systemChoice);
        expect(home.tree(), before);
        await (FileSystemEntity.isLinkSync(path)
            ? Link(path).delete()
            : Directory(path).delete());
      }
    });

    test('no write permission is a saveFailed notice', () async {
      await Directory(userConf('')).create(recursive: true);
      await Process.run('chmod', ['555', userConf('')]);
      final apps = controller()..reload();
      await apps.apply(fileChooserOptionId, 'gnome');
      expect(
        apps.notices[fileChooserOptionId]?.kind,
        OptionNoticeKind.saveFailed,
      );
      expect(Directory(userConf('')).listSync(), isEmpty);
    }, skip: _isRoot ? 'root ignores file permissions' : null);
  });

  group('C .desktop entries', () {
    DesktopEntry parse(String body) =>
        parseDesktopEntry(body, id: 'a.desktop', path: '/a.desktop')!;

    test('repeated Name= and groups: the last value wins, as in GLib', () {
      final entry = parse(
        '[Desktop Entry]\nType=Application\nName=First\nName=Second\n'
        'Name[pt_BR]=Um\nName[pt_BR]=Dois\n'
        '[Desktop Action x]\nName=Action\n'
        '[Desktop Entry]\nMimeType=text/plain;\n',
      );
      expect(entry.name(), 'Second');
      expect(entry.name('pt_BR'), 'Dois');
      expect(entry.mimeTypes, ['text/plain']);
    });

    test('CRLF files parse', () {
      final entry = parse(
        '[Desktop Entry]\r\nType=Application\r\nName=A\r\nNoDisplay=true\r\n',
      );
      expect(entry.name(), 'A');
      expect(entry.noDisplay, isTrue);
    });

    test('Hidden, NoDisplay, Type, OnlyShowIn/NotShowIn with two desktops, '
        'TryExec', () async {
      final bin = '${home.root.path}/bin';
      final tool = await home.write('$bin/tool', '');
      await Process.run('chmod', ['+x', tool.path]);
      final plain = await home.write('$bin/plain', '');
      final cases = {
        'hidden.desktop': ('Hidden=true\n', false),
        'nodisplay.desktop': ('NoDisplay=true\n', true),
        'link.desktop': ('Type=Link\n', false),
        'only.desktop': ('OnlyShowIn=GNOME;wlroots;\n', true),
        'onlygnome.desktop': ('OnlyShowIn=GNOME;\n', false),
        'not.desktop': ('NotShowIn=wlroots;\n', false),
        'notgnome.desktop': ('NotShowIn=GNOME;\n', true),
        'tryname.desktop': ('TryExec=tool\n', true),
        'tryabs.desktop': ('TryExec=${tool.path}\n', true),
        'trynoexec.desktop': ('TryExec=${plain.path}\n', false),
        'tryrel.desktop': ('TryExec=bin/tool\n', false),
        'trymissing.desktop': ('TryExec=/nonexistent/tool\n', false),
      };
      for (final MapEntry(key: id, value: (extra, _)) in cases.entries) {
        // A later Type= overrides the fixture's Type=Application.
        await home.app(home.systemData, id, name: id, extra: extra);
      }
      final available = DesktopEntryScanner(
        home.environment(desktop: 'Denial:wlroots'),
      ).scanAvailableSync();
      for (final MapEntry(key: id, value: (_, expected)) in cases.entries) {
        expect(available.containsKey(id), expected, reason: id);
      }
    });
  });
}

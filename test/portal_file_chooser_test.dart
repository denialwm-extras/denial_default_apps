import 'dart:async';
import 'dart:io';

import 'package:licorice_default_apps/core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

// The configuration Denial ships (packaging/arch/denial-portals.conf).
const denialSystemConfig = '''# Denial portal routing
#
# GTK remains the fallback.
[preferred]
default=gtk
org.freedesktop.impl.portal.Settings=denial;gtk
org.freedesktop.impl.portal.Access=denial;gtk
org.freedesktop.impl.portal.AppChooser=denial;gtk
org.freedesktop.impl.portal.RemoteDesktop=denial
org.freedesktop.impl.portal.Inhibit=denial
org.freedesktop.impl.portal.ScreenCast=wlr
org.freedesktop.impl.portal.Screenshot=wlr
''';

void main() {
  group('files written as denial_default_apps', () {
    String asWrittenBefore(String now) => now
        .replaceAll('licorice_default_apps', 'denial_default_apps')
        .replaceAll(
          '(Default Apps for Denial)',
          '(Denial default applications)',
        );

    test('a generated file is still known as our own', () {
      final now = buildUserPortalConfig(denialSystemConfig, 'gnome');
      final then = asWrittenBefore(now);
      expect(then, isNot(now));
      expect(withCurrentMarks(then), now);
    });

    test('so are the marks in a file of the user', () {
      const own = '[preferred]\ndefault=gtk\n$fileChooserInterface=kde\n';
      final now = buildUserPortalConfig(own, 'gnome');
      final then = asWrittenBefore(now);
      expect(withCurrentMarks(then), now);
      expect(withCurrentMarks(own), own);
    });
  });

  group('buildUserPortalConfig', () {
    test('copies the system file and adds only the FileChooser line', () {
      final built = buildUserPortalConfig(denialSystemConfig, 'gnome');
      final lines = built.split('\n');
      expect(lines.first, generatedHeader);
      final body = lines.skip(3).join('\n');
      expect(
        body,
        denialSystemConfig.replaceFirst(
          'Screenshot=wlr\n',
          'Screenshot=wlr\norg.freedesktop.impl.portal.FileChooser=gnome\n',
        ),
      );
      expect(preferredBackends(built, fileChooserInterface), ['gnome']);
      expect(preferredBackends(built, 'org.freedesktop.impl.portal.Access'), [
        'denial',
        'gtk',
      ]);
    });

    test('replaces an existing FileChooser and is stable', () {
      final once = buildUserPortalConfig(denialSystemConfig, 'gnome');
      final twice = buildUserPortalConfig(once, 'kde');
      expect(
        twice.split('\n').where((l) => l.startsWith('#')).length,
        once.split('\n').where((l) => l.startsWith('#')).length,
      );
      expect(twice, once.replaceFirst('FileChooser=gnome', 'FileChooser=kde'));
      expect(buildUserPortalConfig(twice, 'kde'), twice);
    });

    test('adds [preferred] when missing and keeps other groups', () {
      final built = buildUserPortalConfig('[other]\nkey=1\n', 'gtk');
      expect(
        built,
        endsWith(
          '[other]\nkey=1\n\n[preferred]\n'
          'org.freedesktop.impl.portal.FileChooser=gtk\n',
        ),
      );
      expect(
        buildUserPortalConfig('', 'gtk'),
        endsWith('[preferred]\norg.freedesktop.impl.portal.FileChooser=gtk\n'),
      );
    });

    test('the default backend answers when no own key exists', () {
      expect(preferredBackends(denialSystemConfig, fileChooserInterface), [
        'gtk',
      ]);
      expect(preferredBackends('', fileChooserInterface), isEmpty);
    });
  });

  group('PortalFileChooser', () {
    late FakeHome home;
    late List<List<String>> calls;
    setUp(() async {
      home = await FakeHome.create();
      calls = [];
    });
    tearDown(() => home.dispose());

    // sysconfDir and dataDir off: the real /etc and /usr/share are never
    // read, only the fake home's XDG directories.
    PortalFileChooser chooser({ProcessRunner? run}) => PortalFileChooser(
      home.environment(),
      sysconfDir: null,
      dataDir: null,
      run:
          run ??
          (executable, arguments) async {
            calls.add([executable, ...arguments]);
            return ProcessResult(1, 0, '', '');
          },
    );

    Future<void> portal(String name, String interfaces) => home.write(
      '${home.systemData}/xdg-desktop-portal/portals/$name.portal',
      '[portal]\nDBusName=org.freedesktop.impl.portal.desktop.$name\n'
          'Interfaces=$interfaces\nUseIn=gnome\n',
    );

    Future<void> systemConfig() => home.write(
      '${home.systemData}/xdg-desktop-portal/denial-portals.conf',
      denialSystemConfig,
    );

    test('lists only installed backends with a file chooser', () async {
      await portal(
        'gtk',
        '$fileChooserInterface;org.freedesktop.impl.portal.Print;',
      );
      await portal('gnome', '$fileChooserInterface;');
      await portal('wlr', 'org.freedesktop.impl.portal.Screenshot;');
      await home.write(
        '${home.systemData}/xdg-desktop-portal/portals/broken.portal',
        'nothing',
      );
      final names = chooser().fileChooserBackendsSync().map((b) => b.name);
      expect(names, ['gnome', 'gtk']);
    });

    Future<void> fileChoosers() async {
      await portal('gtk', '$fileChooserInterface;');
      await portal('gnome', '$fileChooserInterface;');
      await portal('kde', '$fileChooserInterface;');
    }

    test('writes the user file from the system one and resets it', () async {
      await systemConfig();
      await fileChoosers();
      final c = chooser();
      expect(
        c.userConfigPath,
        '${home.configHome}/xdg-desktop-portal/denial-portals.conf',
      );
      expect(c.effectiveBackendsSync(), ['gtk']);

      expect(await c.setBackend('gnome'), isTrue);
      expect(await c.setBackend('gnome'), isFalse);
      expect(c.effectiveBackendsSync(), ['gnome']);
      expect(c.userConfigSync()?.isGenerated, isTrue);
      expect(
        c.userConfigSync()?.content,
        contains('org.freedesktop.impl.portal.ScreenCast=wlr'),
      );

      expect(await c.resetToSystem(), PortalResetResult.deleted);
      expect(c.userConfigSync()?.content, null);
      expect(c.effectiveBackendsSync(), ['gtk']);
      expect(await c.resetToSystem(), PortalResetResult.nothingToDelete);
      expect(calls, isEmpty, reason: 'nothing restarts on its own');
    });

    test('a hand-edited file keeps its lines through set and reset', () async {
      await systemConfig();
      await fileChoosers();
      const mine =
          '[preferred]\ndefault=gtk\norg.freedesktop.impl.portal.Mine=x\n';
      final path = '${home.configHome}/xdg-desktop-portal/denial-portals.conf';
      await home.write(path, mine);
      final c = chooser();
      expect(await c.resetToSystem(), PortalResetResult.keptHandEdited);
      expect(await File(path).readAsString(), mine);

      expect(await c.setBackend('gnome'), isTrue);
      final set = await File(path).readAsString();
      expect(set, isNot(startsWith(generatedHeader)));
      expect(set, contains('org.freedesktop.impl.portal.Mine=x'));
      expect(set, contains('$ownLineMarker\n$fileChooserInterface=gnome\n'));
      expect(set, isNot(contains('ScreenCast')));
      expect(c.userConfigSync()?.isGenerated, isFalse);
      expect(c.effectiveBackendsSync(), ['gnome']);

      expect(await c.resetToSystem(), PortalResetResult.removedOwnLine);
      expect(File(path).existsSync(), isTrue);
      final reset = await File(path).readAsString();
      expect(reset, mine);
      expect(reset, contains('org.freedesktop.impl.portal.Mine=x'));
      expect(reset, isNot(contains(fileChooserInterface)));
      expect(await c.resetToSystem(), PortalResetResult.keptHandEdited);
    });

    test("the user's own FileChooser line comes back after reset", () async {
      await fileChoosers();
      const mine =
          '# mine\n[preferred]\ndefault=gtk\n'
          'org.freedesktop.impl.portal.FileChooser=kde\n';
      final path = '${home.configHome}/xdg-desktop-portal/portals.conf';
      await home.write(path, mine);
      final c = chooser();
      expect(c.effectiveBackendsSync(), ['kde']);
      expect(await c.setBackend('gnome'), isTrue);
      expect(
        File(c.userConfigPath).existsSync(),
        isFalse,
        reason: 'the portals.conf in effect is changed, no second file',
      );
      expect(c.effectiveBackendsSync(), ['gnome']);
      expect(await c.setBackend('gtk'), isTrue);
      expect(c.effectiveBackendsSync(), ['gtk']);
      expect(await c.resetToSystem(), PortalResetResult.removedOwnLine);
      expect(await File(path).readAsString(), mine);
    });

    test('restarts the portal service only when asked, with errors', () async {
      final c = chooser();
      expect((await c.restartService()).success, isTrue);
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

      final failing = chooser(
        run: (_, _) async => ProcessResult(1, 5, '', 'Unit not found.\nmore'),
      );
      final failed = await failing.restartService();
      expect(failed.success, isFalse);
      expect(failed.message, 'Unit not found.');

      final hanging = chooser(run: (_, _) => Completer<ProcessResult>().future);
      final timedOut = await hanging.restartService(
        timeout: const Duration(milliseconds: 20),
      );
      expect(timedOut.message, contains('no answer'));

      final missing = chooser(
        run: (_, _) =>
            throw const ProcessException('systemctl', [], 'not found'),
      );
      expect((await missing.restartService()).needsRelogin, isTrue);
    });
  });

  group('PortalProvider (Loaf)', () {
    late FakeHome home;
    late String loafPath;
    setUp(() async {
      home = await FakeHome.create();
      loafPath = '${home.root.path}/bin/loaf';
      final bytes = List<int>.filled((1 << 20) - 10, 0x41, growable: true)
        ..addAll('org.freedesktop.impl.portal.desktop.loaf'.codeUnits)
        ..addAll(List<int>.filled(50, 0x42));
      await File(loafPath).parent.create(recursive: true);
      await File(loafPath).writeAsBytes(bytes);
      await Process.run('chmod', ['+x', loafPath]);
      await home.write(
        '${home.systemData}/xdg-desktop-portal/portals/gtk.portal',
        '[portal]\nDBusName=x\nInterfaces=$fileChooserInterface;\n',
      );
      await home.write(
        '${home.systemData}/xdg-desktop-portal/denial-portals.conf',
        denialSystemConfig,
      );
    });
    tearDown(() => home.dispose());

    PortalFileChooser chooser() => PortalFileChooser(
      home.environment(),
      sysconfDir: null,
      dataDir: null,
      run: (_, _) async => ProcessResult(1, 0, '', ''),
    );

    String portalPath() =>
        '${home.dataHome}/xdg-desktop-portal/portals/loaf.portal';
    String servicePath() =>
        '${home.dataHome}/dbus-1/services/'
        'org.freedesktop.impl.portal.desktop.loaf.service';

    test('generated files match what xdg-desktop-portal and D-Bus read', () {
      final loaf = knownPortalProviders.single;
      expect(loaf.configValue, 'loaf;gtk');
      final portal = loaf.portalFile();
      expect(portal, startsWith(generatedProviderHeader));
      final parsed = parsePortalBackend('loaf', portal)!;
      expect(parsed.providesFileChooser, isTrue);
      expect(portal, contains('DBusName=${loaf.dbusName}\n'));
      expect(
        loaf.serviceFile('/usr/bin/loaf').split('\n').skip(2).join('\n'),
        '[D-BUS Service]\n'
        'Name=org.freedesktop.impl.portal.desktop.loaf\n'
        'Exec=/usr/bin/env -u QT_QPA_PLATFORMTHEME /usr/bin/loaf --portal\n',
      );
    });

    test('finds the bus name in a binary over 1 MiB', () {
      expect(
        fileContainsSync(loafPath, knownPortalProviders.single.dbusName),
        isTrue,
      );
      expect(fileContainsSync(loafPath, 'org.example.missing'), isFalse);
      expect(fileContainsSync('${home.root.path}/none', 'x'), isFalse);
    });

    test('chooses Loaf with gtk as fallback and keeps other lines', () async {
      final c = chooser();
      expect(c.availableBackendsSync().map((b) => b.name), ['gtk', 'loaf']);
      expect(await c.chooseBackend('loaf'), isTrue);
      expect(await c.chooseBackend('loaf'), isFalse);
      final config = c.userConfigSync()?.content;
      expect(config, contains('$fileChooserInterface=loaf;gtk'));
      expect(config, contains('org.freedesktop.impl.portal.ScreenCast=wlr'));
      expect(c.effectiveBackendsSync(), ['loaf', 'gtk']);
      expect(c.fileChooserBackendsSync().map((b) => b.name), ['gtk', 'loaf']);

      expect(await c.resetToSystem(), PortalResetResult.deleted);
      expect(await c.removeUnusedProviderFiles(), isTrue);
      expect(File(portalPath()).existsSync(), isFalse);
      expect(File(servicePath()).existsSync(), isFalse);
      expect(await c.removeUnusedProviderFiles(), isFalse);
    });

    test('never replaces or deletes files without the marker', () async {
      await home.write(servicePath(), '[D-BUS Service]\nName=mine\n');
      final c = chooser();
      expect(await c.chooseBackend('loaf'), isTrue);
      expect(
        File(servicePath()).readAsStringSync(),
        '[D-BUS Service]\nName=mine\n',
      );
      expect(
        File(portalPath()).readAsStringSync(),
        startsWith(generatedProviderHeader),
      );
      await c.chooseBackend('gtk');
      expect(File(portalPath()).existsSync(), isFalse);
      expect(
        File(servicePath()).readAsStringSync(),
        '[D-BUS Service]\nName=mine\n',
      );
    });

    test('a loaf.portal from a package or the user is used as is', () async {
      const mine =
          '[portal]\nDBusName=org.freedesktop.impl.portal.desktop.loaf\n'
          'Interfaces=$fileChooserInterface;\n';
      await home.write(portalPath(), mine);
      final c = chooser();
      expect(await c.chooseBackend('loaf'), isTrue);
      expect(File(portalPath()).readAsStringSync(), mine);
      expect(File(servicePath()).existsSync(), isFalse);
      await c.chooseBackend('gtk');
      expect(File(portalPath()).readAsStringSync(), mine);
    });
  });

  group('portal configuration lookup (xdg-desktop-portal 1.22)', () {
    late FakeHome home;
    setUp(() async => home = await FakeHome.create());
    tearDown(() => home.dispose());

    PortalFileChooser chooser() => PortalFileChooser(
      home.environment(),
      sysconfDir: '${home.root.path}/etc',
      dataDir: '${home.root.path}/datadir',
      run: (_, _) async => ProcessResult(1, 0, '', ''),
    );

    Future<void> install(String name) => home.write(
      '${home.systemData}/xdg-desktop-portal/portals/$name.portal',
      '[portal]\nDBusName=x.$name\nInterfaces=$fileChooserInterface;\n',
    );

    test('directories follow load_portal_configurations()', () {
      final c = chooser();
      expect(c.systemConfigDirs, [
        '${home.systemConfig}/xdg-desktop-portal',
        '${home.root.path}/etc/xdg-desktop-portal',
        '${home.dataHome}/xdg-desktop-portal',
        for (final dir in home.environment().dataDirs)
          '$dir/xdg-desktop-portal',
        '${home.root.path}/datadir/xdg-desktop-portal',
      ]);
    });

    test(
      'one file per directory: desktop file first, then portals.conf',
      () async {
        await install('gtk');
        await install('gnome');
        await install('kde');
        // A higher directory's portals.conf beats a lower desktop file.
        await home.write(
          '${home.systemConfig}/xdg-desktop-portal/portals.conf',
          '[preferred]\ndefault=kde\n',
        );
        await home.write(
          '${home.root.path}/etc/xdg-desktop-portal/denial-portals.conf',
          '[preferred]\ndefault=gnome\n',
        );
        final c = chooser();
        expect(c.effectiveBackendsSync(), ['kde']);
        // In the same directory the desktop file wins.
        await home.write(
          '${home.systemConfig}/xdg-desktop-portal/denial-portals.conf',
          '[preferred]\ndefault=gtk\n',
        );
        expect(c.effectiveBackendsSync(), ['gtk']);
        // A file without [preferred] is skipped.
        await home.write(
          '${home.systemConfig}/xdg-desktop-portal/denial-portals.conf',
          '# empty\n',
        );
        expect(c.effectiveBackendsSync(), ['kde']);
        // The user's portals.conf counts.
        await home.write(
          '${home.configHome}/xdg-desktop-portal/portals.conf',
          '[preferred]\n$fileChooserInterface=gnome\n',
        );
        expect(c.effectiveBackendsSync(), ['gnome']);
        expect(c.effectiveBackendsSync(includeUser: false), ['kde']);
      },
    );

    test('the files cascade; none stops; * means any', () async {
      await install('gtk');
      await install('gnome');
      await home.write(
        '${home.systemConfig}/xdg-desktop-portal/portals.conf',
        '[preferred]\n$fileChooserInterface=missing\n',
      );
      await home.write(
        '${home.root.path}/datadir/xdg-desktop-portal/portals.conf',
        '[preferred]\ndefault=gnome\n',
      );
      final c = chooser();
      expect(c.effectiveBackendsSync(), ['gnome']);
      await home.write(
        '${home.systemConfig}/xdg-desktop-portal/portals.conf',
        '[preferred]\ndefault=none\n',
      );
      expect(c.effectiveBackendsSync(), isEmpty);
      await home.write(
        '${home.systemConfig}/xdg-desktop-portal/portals.conf',
        '[preferred]\n$fileChooserInterface=*\n',
      );
      expect(c.effectiveBackendsSync(), ['gnome', 'gtk']);
    });
  });
}

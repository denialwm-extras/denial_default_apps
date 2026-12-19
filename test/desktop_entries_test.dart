import 'dart:io';

import 'package:denial_default_apps/core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';
import 'real_desktop_files.dart';

void main() {
  group('parseDesktopEntry', () {
    test('reads names by locale, lists and flags of the main group only', () {
      final entry = parseDesktopEntry(
        '# comment\n'
        '[Desktop Entry]\n'
        'Type=Application\n'
        'Name=Files\n'
        'Name[pt_BR]=Arquivos\n'
        'Name[pt]=Ficheiros\n'
        'Name[sr@latin]=Datoteke\n'
        'MimeType=inode/directory;application/x-gnome-saved-search;\n'
        'NoDisplay=true\n'
        'TryExec=nautilus\n'
        'OnlyShowIn=GNOME;Denial;\n'
        '\n'
        '[Desktop Action new-window]\n'
        'Name=New Window\n'
        'MimeType=text/plain;\n',
        id: 'org.gnome.Nautilus.desktop',
        path: '/x/org.gnome.Nautilus.desktop',
      )!;
      expect(entry.name(), 'Files');
      expect(entry.name('pt_BR.UTF-8'), 'Arquivos');
      expect(entry.name('pt_PT'), 'Ficheiros');
      expect(entry.name('sr_RS@latin'), 'Datoteke');
      expect(entry.name('de_DE'), 'Files');
      expect(entry.mimeTypes, [
        'inode/directory',
        'application/x-gnome-saved-search',
      ]);
      expect(entry.handles('INODE/Directory'), isTrue);
      expect(entry.handles('text/plain'), isFalse);
      expect(entry.noDisplay, isTrue);
      expect(entry.tryExec, 'nautilus');
      expect(entry.onlyShowIn, ['GNOME', 'Denial']);
      expect(entry.choiceValue, 'org.gnome.Nautilus');
    });

    test('returns null without a [Desktop Entry] group', () {
      expect(parseDesktopEntry('[Other]\nName=x\n', id: 'a', path: 'a'), null);
    });

    test('unescapes values and keeps escaped separators in lists', () {
      expect(unescapeValue(r'a\sb\tc\\d'), 'a b\tc\\d');
      expect(splitList(r'a;b\;c;;d'), ['a', 'b;c', 'd']);
    });

    test('locale keys go from specific to general', () {
      expect(localeKeys('pt_BR.UTF-8@euro'), [
        'pt_BR@euro',
        'pt_BR',
        'pt@euro',
        'pt',
      ]);
      expect(localeKeys('C'), isEmpty);
    });
  });

  group('real files (Ark, Loaf)', () {
    test('Ark is an archive candidate, not a file manager', () {
      final ark = parseDesktopEntry(
        arkDesktop,
        id: 'org.kde.ark.desktop',
        path: '/usr/share/applications/org.kde.ark.desktop',
      )!;
      expect(ark.name('pt_BR'), 'Ark');
      expect(ark.name('sr_RS@latin'), isNotEmpty);
      for (final mime in DefaultAppCategory.archive.mimeTypes) {
        expect(ark.handles(mime), isTrue, reason: mime);
      }
      expect(ark.handles('inode/directory'), isFalse);
      expect(
        candidatesFor(DefaultAppCategory.archive, [ark]).map((c) => c.value),
        ['org.kde.ark'],
      );
      expect(candidatesFor(DefaultAppCategory.fileManager, [ark]), isEmpty);
    });

    test("Loaf keeps its own name; a [Desktop Action] Name= is ignored", () {
      final loaf = parseDesktopEntry(
        loafDesktop,
        id: 'loaf.desktop',
        path: '/usr/share/applications/loaf.desktop',
      )!;
      expect(loaf.name(), 'Loaf');
      expect(loaf.name('pt_BR'), 'Loaf');
      expect(loaf.mimeTypes, ['inode/directory']);
      expect(
        candidatesFor(DefaultAppCategory.fileManager, [
          loaf,
        ]).map((c) => c.value),
        ['loaf'],
      );
      expect(candidatesFor(DefaultAppCategory.archive, [loaf]), isEmpty);
    });
  });

  group('isAvailable', () {
    DesktopEntry entry({
      bool hidden = false,
      String? tryExec,
      List<String> only = const [],
      List<String> not = const [],
      String type = 'Application',
    }) => DesktopEntry(
      id: 'a.desktop',
      path: 'a.desktop',
      names: const {'': 'A'},
      type: type,
      hidden: hidden,
      tryExec: tryExec,
      onlyShowIn: only,
      notShowIn: not,
    );

    bool available(DesktopEntry e) => e.isAvailable(
      currentDesktops: const ['Denial'],
      executableExists: (program) => program == 'present',
    );

    test('applies Hidden, Type, OnlyShowIn, NotShowIn and TryExec', () {
      expect(available(entry()), isTrue);
      expect(available(entry(hidden: true)), isFalse);
      expect(available(entry(type: 'Link')), isFalse);
      expect(available(entry(only: ['GNOME'])), isFalse);
      expect(available(entry(only: ['denial'])), isTrue);
      expect(available(entry(not: ['Denial'])), isFalse);
      expect(available(entry(tryExec: 'missing')), isFalse);
      expect(available(entry(tryExec: 'present')), isTrue);
    });
  });

  group('DesktopEntryScanner', () {
    late FakeHome home;
    setUp(() async => home = await FakeHome.create());
    tearDown(() => home.dispose());

    test('user entries override system ones; Hidden=true removes an app; '
        'NoDisplay apps stay; subdirectories form IDs', () async {
      await home.app(home.systemData, 'mpv.desktop', name: 'mpv system');
      await home.app(home.dataHome, 'mpv.desktop', name: 'mpv user');
      await home.app(home.systemData, 'gone.desktop', name: 'Gone');
      await home.write(
        '${home.dataHome}/applications/gone.desktop',
        '[Desktop Entry]\nHidden=true\n',
      );
      await home.app(
        home.systemData,
        'quiet.desktop',
        name: 'Quiet',
        extra: 'NoDisplay=true\n',
      );
      await home.app(home.systemData, 'kde/dolphin.desktop', name: 'Dolphin');
      await home.app(
        home.systemData,
        'needs.desktop',
        name: 'Needs',
        extra: 'TryExec=needs-binary\n',
      );
      await home.app(
        home.systemData,
        'gnome-only.desktop',
        name: 'GNOME only',
        extra: 'OnlyShowIn=GNOME;\n',
      );
      await home.app(
        home.flatpakData,
        'org.mozilla.firefox.desktop',
        name: 'Firefox',
      );
      await home.write('${home.systemData}/applications/broken.desktop', 'x');

      final scanner = DesktopEntryScanner(home.environment());
      final all = scanner.scanAllSync();
      expect(all['mpv.desktop']!.name(), 'mpv user');
      expect(all['gone.desktop']!.hidden, isTrue);
      expect(all.containsKey('kde-dolphin.desktop'), isTrue);
      expect(all.containsKey('broken.desktop'), isFalse);

      final available = scanner.scanAvailableSync();
      expect(available.keys, containsAll(['mpv.desktop', 'quiet.desktop']));
      expect(available.keys, contains('kde-dolphin.desktop'));
      expect(available.containsKey('gone.desktop'), isFalse);
      expect(available.containsKey('needs.desktop'), isFalse);
      expect(available.containsKey('gnome-only.desktop'), isFalse);
      expect(available['org.mozilla.firefox.desktop']!.isFlatpak, isTrue);

      // TryExec wants an executable file, as GLib does.
      await home.write('${home.root.path}/bin/needs-binary', '');
      expect(
        DesktopEntryScanner(home.environment()).scanAvailableSync(),
        isNot(contains('needs.desktop')),
      );
      await Process.run('chmod', ['+x', '${home.root.path}/bin/needs-binary']);
      final withBinary = DesktopEntryScanner(home.environment())
          .scanAvailableSync();
      expect(withBinary.containsKey('needs.desktop'), isTrue);
    });

    test('alias MIME types count as their canonical type', () async {
      await home.write(
        '${home.systemData}/mime/aliases',
        'audio/x-flac audio/flac\naudio/x-mp3 audio/mpeg\n'
            'video/x-matroska video/matroska\n',
      );
      await home.app(
        home.systemData,
        'player.desktop',
        name: 'Player',
        mime: ['audio/x-flac', 'audio/flac', 'VIDEO/X-MATROSKA', 'audio/x-mp3'],
      );
      final entry = DesktopEntryScanner(home.environment())
          .scanAvailableSync()['player.desktop']!;
      expect(entry.mimeTypes, ['audio/flac', 'video/matroska', 'audio/mpeg']);
      expect(entry.handles('audio/flac'), isTrue);
      final candidates = candidatesFor(DefaultAppCategory.audio, [entry]);
      expect(candidates.map((c) => c.entry.id), ['player.desktop']);
    });

    test('a symlink loop in applications/ ends', () async {
      await home.app(home.systemData, 'a.desktop', name: 'A');
      await Link('${home.systemData}/applications/loop')
          .create('${home.systemData}/applications');
      final all = DesktopEntryScanner(home.environment()).scanAllSync();
      expect(all.keys, contains('a.desktop'));
    });

    test('missing directories are skipped', () async {
      expect(DesktopEntryScanner(home.environment()).scanAllSync(), isEmpty);
      expect(Directory(home.configHome).existsSync(), isFalse);
    });
  });
}

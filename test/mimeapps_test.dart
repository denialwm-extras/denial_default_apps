import 'dart:io';

import 'package:licorice_default_apps/core.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

const sample =
    '# my notes, kept as is\n'
    '[Added Associations]\n'
    'image/png=org.gnome.Loupe.desktop;\n'
    '\n'
    '[Default Applications]\n'
    'image/png=org.gnome.Loupe.desktop;\n'
    '  text/plain = dev.zed.Zed.desktop;\n'
    'x-custom/thing=custom.desktop\n'
    '\n'
    '[Removed Associations]\n'
    'video/mp4=vlc.desktop;\n'
    '[X-Unknown Group]\n'
    'whatever=1\n';

void main() {
  group('MimeAppsDocument', () {
    test('round-trips byte for byte', () {
      for (final content in [
        sample,
        sample.replaceAll('\n', '\r\n'),
        sample.trimRight(),
        '',
        '\n',
        '[Default Applications]',
      ]) {
        expect(MimeAppsDocument.parse(content).toString(), content);
      }
    });

    test('reads values and keys with odd spacing', () {
      final document = MimeAppsDocument.parse(sample);
      expect(document.values(defaultApplicationsGroup, 'text/plain'), [
        'dev.zed.Zed.desktop',
      ]);
      expect(document.values(defaultApplicationsGroup, 'x-custom/thing'), [
        'custom.desktop',
      ]);
      expect(document.values(removedAssociationsGroup, 'video/mp4'), [
        'vlc.desktop',
      ]);
      expect(document.keys(defaultApplicationsGroup), [
        'image/png',
        'text/plain',
        'x-custom/thing',
      ]);
    });

    test('changing one key leaves every other line untouched', () {
      final document = MimeAppsDocument.parse(sample)
        ..setValues(defaultApplicationsGroup, 'image/png', ['imv.desktop'])
        ..setValues(defaultApplicationsGroup, 'video/mp4', ['mpv.desktop'])
        ..setValues(defaultApplicationsGroup, 'text/plain', const []);
      expect(
        document.toString(),
        sample
            .replaceFirst(
              '[Default Applications]\nimage/png=org.gnome.Loupe.desktop;',
              '[Default Applications]\nimage/png=imv.desktop;',
            )
            .replaceFirst('  text/plain = dev.zed.Zed.desktop;\n', '')
            .replaceFirst(
              'x-custom/thing=custom.desktop\n',
              'x-custom/thing=custom.desktop\nvideo/mp4=mpv.desktop;\n',
            ),
      );
    });

    test('adds a missing group at the end and keeps CRLF', () {
      final document = MimeAppsDocument.parse('[Added Associations]\r\n')
        ..setValues(defaultApplicationsGroup, 'application/pdf', ['a.desktop']);
      expect(
        document.toString(),
        '[Added Associations]\r\n\r\n[Default Applications]\r\n'
        'application/pdf=a.desktop;\r\n',
      );
      final empty = MimeAppsDocument.parse(
        '',
      )..setValues(defaultApplicationsGroup, 'a/b', ['x.desktop', 'y.desktop']);
      expect(
        empty.toString(),
        '[Default Applications]\na/b=x.desktop;y.desktop;\n',
      );
    });
  });

  group('MimeApps', () {
    late FakeHome home;
    setUp(() async => home = await FakeHome.create());
    tearDown(() => home.dispose());

    test('lookup order follows the mime-apps spec', () {
      final paths = MimeApps(home.environment()).lookupPaths;
      expect(paths.take(4), [
        '${home.configHome}/denial-mimeapps.list',
        '${home.configHome}/mimeapps.list',
        '${home.systemConfig}/denial-mimeapps.list',
        '${home.systemConfig}/mimeapps.list',
      ]);
      expect(paths, contains('${home.dataHome}/applications/mimeapps.list'));
      expect(paths.last, '${home.systemData}/applications/mimeapps.list');
    });

    test('writes atomically, keeps the rest and backs up only once', () async {
      final env = home.environment();
      final path = env.userMimeAppsPath;
      expect(path, startsWith(home.root.path));
      await home.write(path, sample);
      final mimeApps = MimeApps(env);

      expect(
        (await mimeApps.writeDefaults({
          'image/png': ['imv.desktop'],
        })).written,
        isTrue,
      );
      final first = await File(path).readAsString();
      expect(
        first,
        sample.replaceFirst(
          '[Default Applications]\nimage/png=org.gnome.Loupe.desktop;',
          '[Default Applications]\nimage/png=imv.desktop;',
        ),
      );
      expect(await File('$path.bak').readAsString(), sample);

      await mimeApps.writeDefaults({
        'image/png': ['other.desktop'],
      });
      expect(await File('$path.bak').readAsString(), sample);

      expect(
        (await mimeApps.writeDefaults({
          'image/png': ['other.desktop'],
        })).written,
        isFalse,
      );
      final leftovers = Directory(home.configHome)
          .listSync()
          .map((e) => e.uri.pathSegments.last)
          .where((name) => name.endsWith('.tmp'));
      expect(leftovers, isEmpty);
    });

    test('creates the file without a backup when none exists', () async {
      final env = home.environment();
      await MimeApps(env).writeDefaults({
        'application/pdf': ['org.pwmt.zathura.desktop'],
      });
      expect(
        await File(env.userMimeAppsPath).readAsString(),
        '[Default Applications]\napplication/pdf=org.pwmt.zathura.desktop;\n',
      );
      expect(File('${env.userMimeAppsPath}.bak').existsSync(), isFalse);
    });

    test('a symlinked mimeapps.list stays a link', () async {
      final env = home.environment();
      final target = await home.write(
        '${home.root.path}/dotfiles/mimeapps',
        '',
      );
      await Directory(home.configHome).create(recursive: true);
      await Link(env.userMimeAppsPath).create(target.path);
      await MimeApps(env).writeDefaults({
        'text/plain': ['zed.desktop'],
      });
      expect(FileSystemEntity.isLinkSync(env.userMimeAppsPath), isTrue);
      expect(await target.readAsString(), contains('text/plain=zed.desktop;'));
    });

    test(
      'resolves defaults by precedence, installation and associations',
      () async {
        final env = home.environment();
        await home.write(
          '${home.configHome}/denial-mimeapps.list',
          '[Default Applications]\ntext/plain=missing.desktop;desk.desktop;\n',
        );
        await home.write(
          '${home.configHome}/mimeapps.list',
          '[Default Applications]\ntext/plain=user.desktop;\n'
              'image/png=user.desktop;\n'
              '[Removed Associations]\nvideo/mp4=vlc.desktop;\n',
        );
        await home.write(
          '${home.systemData}/applications/mimeapps.list',
          '[Default Applications]\naudio/flac=gone.desktop;\n'
              '[Added Associations]\naudio/flac=player.desktop;\n',
        );
        DesktopEntry entry(String id, [List<String> mime = const []]) =>
            DesktopEntry(id: id, path: id, names: {'': id}, mimeTypes: mime);
        final installed = {
          for (final e in [
            entry('desk.desktop'),
            entry('user.desktop'),
            entry('player.desktop'),
            entry('vlc.desktop', ['video/mp4']),
            entry('mpv.desktop', ['video/mp4']),
          ])
            e.id: e,
        };
        final mimeApps = MimeApps(env);
        final documents = mimeApps.readAllSync();

        final text = mimeApps.resolve('text/plain', documents, installed)!;
        expect(text.desktopId, 'desk.desktop');
        expect(text.file, '${home.configHome}/denial-mimeapps.list');
        expect(
          mimeApps.resolve('image/png', documents, installed)!.desktopId,
          'user.desktop',
        );
        final flac = mimeApps.resolve('audio/flac', documents, installed)!;
        expect(flac.desktopId, 'player.desktop');
        expect(flac.source, DefaultSource.association);
        expect(
          mimeApps.resolve('video/mp4', documents, installed)!.desktopId,
          'mpv.desktop',
        );
        expect(mimeApps.resolve('application/pdf', documents, installed), null);
      },
    );
  });
  test('MimeAliases.parse reads alias pairs and skips junk', () {
    expect(
      MimeAliases.parse('# c\nAudio/X-Flac audio/flac\nbad\n\na b c\n')
          .toList(),
      [('audio/x-flac', 'audio/flac')],
    );
    final aliases = MimeAliases(const {'audio/x-flac': 'audio/flac'});
    expect(aliases.canonical('AUDIO/X-FLAC'), 'audio/flac');
    expect(aliases.canonical('audio/flac'), 'audio/flac');
    expect(MimeAliases.none.canonical('Text/Plain'), 'text/plain');
  });
}

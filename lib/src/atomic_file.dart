import 'dart:io';

/// Writes [content] to [path] atomically: a temporary file in the same
/// directory is flushed and renamed over the target, so readers see either
/// the old or the new file, never a half-written one.
///
/// A symbolic link at [path] (for example a dotfiles checkout) is followed and
/// its target is replaced, so the link stays. The new file gets the process
/// umask permissions (normally 0644, as for any new config file). When
/// [backupPath] is given and no file exists there yet, the current content is
/// copied to it first: only the first write makes a backup.
Future<void> writeFileAtomically(
  String path,
  String content, {
  String? backupPath,
}) async {
  var target = path;
  if (await FileSystemEntity.isLink(path)) {
    target = await File(path).resolveSymbolicLinks();
  }
  final file = File(target);
  await file.parent.create(recursive: true);
  final exists = await file.exists();

  if (backupPath != null && exists && !await File(backupPath).exists()) {
    await file.copy(backupPath);
  }

  final temporary = File(
    '${file.parent.path}/.${file.uri.pathSegments.last}.'
    '${pid}_${DateTime.now().microsecondsSinceEpoch}.tmp',
  );
  try {
    final sink = await temporary.open(mode: FileMode.writeOnly);
    try {
      await sink.writeString(content);
      await sink.flush();
    } finally {
      await sink.close();
    }
    await temporary.rename(file.path);
  } catch (_) {
    if (await temporary.exists()) await temporary.delete();
    rethrow;
  }
}

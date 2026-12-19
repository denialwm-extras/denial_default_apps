/// The pure Dart core of the default applications plugin: reading and
/// writing `mimeapps.list`, the `.desktop` scan, the portal file and the
/// logic that keeps Settings in step with them. No Flutter, so it is tested
/// with plain `dart test`.
library;

export 'src/applier.dart';
export 'src/categories.dart';
export 'src/config_watcher.dart';
export 'src/controller.dart';
export 'src/desktop_entries.dart';
export 'src/mime_aliases.dart';
export 'src/mimeapps.dart';
export 'src/portal_file_chooser.dart';
export 'src/reconciler.dart';
export 'src/rows.dart';
export 'src/strings.dart';
export 'src/xdg_environment.dart';

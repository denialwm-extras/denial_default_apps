import 'categories.dart';

/// The page's words in Portuguese (Brazil) or English.
final class DefaultAppsStrings {
  const DefaultAppsStrings._({
    required this.pageTitle,
    required this.categoryLabels,
    required this.categoryDescriptions,
    required this.fileChooserLabel,
    required this.fileChooserDescription,
    required this.restartLabel,
    required this.restartDescription,
    required this.system,
    required this.systemWith,
    required this.notInstalledSuffix,
    required this.noApps,
    required this.setElsewhere,
    required this.partialCoverage,
    required this.saveFailed,
    required this.notInstalled,
    required this.definedIn,
    required this.cannotOpen,
    required this.portalPending,
    required this.handEdited,
    required this.restarting,
    required this.restartFailed,
    required this.noDialogHint,
    required this.needsRelogin,
    required this.backendLabels,
  });

  static DefaultAppsStrings of(String locale) =>
      locale.startsWith('pt') ? portuguese : english;

  final String pageTitle;
  final Map<DefaultAppCategory, String> categoryLabels;
  final Map<DefaultAppCategory, String> categoryDescriptions;
  final String fileChooserLabel;
  final String fileChooserDescription;
  final String restartLabel;
  final String restartDescription;
  final String system;
  final String Function(String app) systemWith;
  final String Function(String app) notInstalledSuffix;
  final String noApps;
  final String setElsewhere;
  final String Function(String app) partialCoverage;
  final String Function(String reason) saveFailed;
  final String notInstalled;
  final String Function(String file) definedIn;
  final String cannotOpen;
  final String portalPending;
  final String handEdited;
  final String restarting;
  final String Function(String reason) restartFailed;

  /// Added to [restartFailed] when the dialog in effect is one the plugin
  /// registered itself (Loaf): if it cannot start, no dialog opens at all.
  final String noDialogHint;

  /// Shown instead of restarting when there is no systemd user manager.
  final String needsRelogin;

  /// Labels of the known file chooser backends, in the order they are shown.
  final Map<String, String> backendLabels;

  static final portuguese = DefaultAppsStrings._(
    pageTitle: 'Aplicativos padrão',
    categoryLabels: const {
      DefaultAppCategory.browser: 'Navegador',
      DefaultAppCategory.mail: 'E-mail',
      DefaultAppCategory.fileManager: 'Gestor de arquivos',
      DefaultAppCategory.text: 'Texto',
      DefaultAppCategory.image: 'Imagens',
      DefaultAppCategory.video: 'Vídeo',
      DefaultAppCategory.audio: 'Música',
      DefaultAppCategory.pdf: 'PDF',
      DefaultAppCategory.archive: 'Compactados',
    },
    categoryDescriptions: const {
      DefaultAppCategory.browser: 'Links e páginas web',
      DefaultAppCategory.mail: 'Links mailto:',
      DefaultAppCategory.fileManager:
          'Abre pastas e "Mostrar na pasta". '
          'A janela de salvar fica em "Diálogo de abrir/salvar".',
      DefaultAppCategory.text: 'Arquivos .txt, .md e scripts',
      DefaultAppCategory.image: 'PNG, JPG, WebP, GIF…',
      DefaultAppCategory.video: 'MP4, MKV, WebM…',
      DefaultAppCategory.audio: 'MP3, FLAC, OGG…',
      DefaultAppCategory.pdf: 'Documentos PDF',
      DefaultAppCategory.archive: 'ZIP, TAR, 7z, RAR…',
    },
    fileChooserLabel: 'Diálogo de abrir/salvar',
    fileChooserDescription:
        'Janela que os apps abrem para salvar ou abrir arquivos '
        '(ex.: salvar um print).',
    restartLabel: 'Reiniciar serviço de portal',
    restartDescription:
        'Aplica o novo diálogo agora. Janelas de diálogo abertas fecham.',
    system: 'Padrão do sistema',
    systemWith: (app) => 'Padrão do sistema ($app)',
    notInstalledSuffix: (app) => '$app (não instalado)',
    noApps: 'Nenhum app instalado abre isso.',
    setElsewhere: 'Definido fora deste plugin. Escolha aqui para trocar.',
    partialCoverage: (app) =>
        '$app abre só parte destes tipos; o resto fica como estava.',
    saveFailed: (reason) => 'Não deu para salvar: $reason. Nada foi alterado.',
    notInstalled: 'não está instalado',
    definedIn: (file) => 'definido em $file',
    cannotOpen: 'o app não abre estes arquivos',
    portalPending: '⚠ Pendente: vale após reiniciar o serviço de portal.',
    handEdited: 'Arquivo editado à mão; não foi apagado.',
    restarting: 'Reiniciando…',
    restartFailed: (reason) =>
        'Falhou: $reason. Tente de novo ou saia e entre na sessão.',
    noDialogHint: 'Se nenhum diálogo abrir, escolha "Padrão do sistema".',
    needsRelogin:
        'Neste sistema, a troca vale depois de sair e entrar na sessão.',
    backendLabels: const {
      'gtk': 'GTK',
      'gnome': 'GNOME (estilo Nautilus)',
      'kde': 'KDE (estilo Dolphin)',
      'loaf': 'Loaf (gestor de arquivos)',
      'termfilechooser': 'Gestor no terminal (yazi, ranger, lf)',
    },
  );

  static final english = DefaultAppsStrings._(
    pageTitle: 'Default applications',
    categoryLabels: const {
      DefaultAppCategory.browser: 'Browser',
      DefaultAppCategory.mail: 'Email',
      DefaultAppCategory.fileManager: 'File manager',
      DefaultAppCategory.text: 'Text',
      DefaultAppCategory.image: 'Images',
      DefaultAppCategory.video: 'Video',
      DefaultAppCategory.audio: 'Music',
      DefaultAppCategory.pdf: 'PDF',
      DefaultAppCategory.archive: 'Archives',
    },
    categoryDescriptions: const {
      DefaultAppCategory.browser: 'Links and web pages',
      DefaultAppCategory.mail: 'mailto: links',
      DefaultAppCategory.fileManager:
          'Opens folders and "Show in folder". '
          'The save window is set in "Open/save dialog".',
      DefaultAppCategory.text: '.txt and .md files, scripts',
      DefaultAppCategory.image: 'PNG, JPG, WebP, GIF…',
      DefaultAppCategory.video: 'MP4, MKV, WebM…',
      DefaultAppCategory.audio: 'MP3, FLAC, OGG…',
      DefaultAppCategory.pdf: 'PDF documents',
      DefaultAppCategory.archive: 'ZIP, TAR, 7z, RAR…',
    },
    fileChooserLabel: 'Open/save dialog',
    fileChooserDescription: 'The window apps open to save or open files (e.g. saving a screenshot).',
    restartLabel: 'Restart portal service',
    restartDescription:
        'Applies the new dialog now. Open dialog windows close.',
    system: 'System default',
    systemWith: (app) => 'System default ($app)',
    notInstalledSuffix: (app) => '$app (not installed)',
    noApps: 'No installed app opens this.',
    setElsewhere: 'Set outside this plugin. Pick here to change it.',
    partialCoverage: (app) =>
        '$app opens only some of these types; the rest stays as it was.',
    saveFailed: (reason) => 'Could not save: $reason. Nothing was changed.',
    notInstalled: 'it is not installed',
    definedIn: (file) => 'set in $file',
    cannotOpen: 'the app does not open these files',
    portalPending: '⚠ Pending: applies after the portal service restarts.',
    handEdited: 'File edited by hand; it was not deleted.',
    restarting: 'Restarting…',
    restartFailed: (reason) =>
        'Failed: $reason. Try again or log out and back in.',
    noDialogHint: 'If no dialog opens, choose "System default".',
    needsRelogin:
        'On this system, the change applies after you log out and back in.',
    backendLabels: const {
      'gtk': 'GTK',
      'gnome': 'GNOME (Nautilus style)',
      'kde': 'KDE (Dolphin style)',
      'loaf': 'Loaf (file manager)',
      'termfilechooser': 'Terminal file manager (yazi, ranger, lf)',
    },
  );
}

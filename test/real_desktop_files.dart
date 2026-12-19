/// Copies of real `.desktop` files from the machine where the "Ark does
/// not show up" report came from: Ark 26.12 (`org.kde.ark.desktop`, the
/// translations trimmed to a few, everything else as shipped) and Loaf 0.5.3
/// (`loaf.desktop`, verbatim, with a `[Desktop Action]` that has its own
/// `Name=`).
library;

const arkDesktop =
    '[Desktop Entry]\n'
    'MimeType=application/x-deb;application/x-cd-image;application/x-bcpio;application/x-cpio;application/x-cpio-compressed;application/x-sv4cpio;application/x-sv4crc;application/x-rpm;application/x-compress;application/gzip;application/x-bzip;application/x-bzip2;application/x-lzma;application/x-xz;application/zlib;application/zstd;application/x-lz4;application/x-lzip;application/x-lrzip;application/x-lzop;application/x-source-rpm;application/vnd.debian.binary-package;application/vnd.efi.iso;application/vnd.ms-cab-compressed;application/x-xar;application/x-iso9660-appimage;application/x-archive;application/x-tar;application/x-compressed-tar;application/x-bzip-compressed-tar;application/x-bzip2-compressed-tar;application/x-tarz;application/x-xz-compressed-tar;application/x-lzma-compressed-tar;application/x-lzip-compressed-tar;application/x-tzo;application/x-lrzip-compressed-tar;application/x-lz4-compressed-tar;application/x-zstd-compressed-tar;application/x-7z-compressed;application/vnd.rar;application/zip;application/x-java-archive;application/x-lha;application/x-stuffit;application/x-arj;application/arj;\n'
    'GenericName=Archiving Tool\n'
    'GenericName[ca@valencia]=Eina d\'arxivament\n'
    'GenericName[de]=Archivprogramm\n'
    'GenericName[pt]=Ferramenta de Arquivamento\n'
    'GenericName[pt_BR]=Ferramenta de Arquivamento\n'
    'GenericName[sr@latin]=Alatka za arhiviranje\n'
    'GenericName[zh_CN]=压缩文件管理工具\n'
    'Name=Ark\n'
    'Name[ca@valencia]=Ark\n'
    'Name[de]=Ark\n'
    'Name[pt]=Ark\n'
    'Name[pt_BR]=Ark\n'
    'Name[sr@latin]=Ark\n'
    'Name[zh_CN]=Ark 压缩文件管理工具\n'
    'Exec=ark %U\n'
    'Icon=ark\n'
    'X-DocPath=ark/index.html\n'
    'Type=Application\n'
    'Categories=Qt;KDE;Utility;Archiving;Compression;X-KDE-Utilities-File;\n'
    'InitialPreference=3\n'
    'StartupWMClass=ark\n'
    'Comment=Work with file archives\n'
    'Comment[ca@valencia]=Treball amb arxius de fitxer\n'
    'Comment[de]=Arbeiten mit Dateiarchiven\n'
    'Comment[pt]=Gerir arquivos de ficheiros\n'
    'Comment[pt_BR]=Manipulação de arquivos compactados\n'
    'Comment[sr@latin]=Rad sa fajlovima arhiva\n'
    'Comment[zh_CN]=处理压缩文件\n';

const loafDesktop =
    '[Desktop Entry]\n'
    'Name=Loaf\n'
    'Comment=Material 3 Expressive File Manager\n'
    'GenericName=File Manager\n'
    'Exec=loaf %U\n'
    'Icon=loaf\n'
    'Terminal=false\n'
    'Type=Application\n'
    'StartupNotify=true\n'
    'Categories=System;FileTools;FileManager;Core;\n'
    'MimeType=inode/directory;\n'
    'Keywords=files;folders;explorer;browser;manager;loaf;\n'
    'Actions=NewWindow;\n'
    '\n'
    '[Desktop Action NewWindow]\n'
    'Name=New Window\n'
    'Exec=loaf --new-window\n'
    'Icon=loaf\n';

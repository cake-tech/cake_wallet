import 'dart:io';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

String? _rootDirPath;

const String _tailsData = '/live/persistence/TailsData_unlocked/Persistent';

final bool isSailfish = _osReleaseId() == 'sailfishos';

// Sailjail stores the app at ~/.local/share/<OrganizationName>/<ApplicationName>.
// The desktop file uses the same two names. Inside the sandbox HOME is already
// that directory; the background sync process is not sandboxed and must use
// the absolute path.
const String sailfishOrganization = 'com.cakewallet';
const String sailfishApplication = 'cakewallet';

String? _osReleaseId() {
  try {
    for (final line in File('/etc/os-release').readAsLinesSync()) {
      if (!line.startsWith('ID=')) continue;
      return line.substring(3).replaceAll('"', '').trim();
    }
  } catch (_) {}
  return null;
}

bool get isNonAmnesticTails {
  try {
    final os = File("/etc/os-release").readAsLinesSync();
    for (var line in os) {
      if (!line.startsWith("ID=")) continue;
      if (!line.contains("tails")) continue;
      return Directory(_tailsData).existsSync();
    }
  } catch (e) {
    return false;
  }
  return false;
}

bool showNotice = true;

void setRootDirFromEnv() => _rootDirPath = Platform.environment['CAKE_WALLET_DIR'];

void copyDirectory(Directory source, Directory destination) {
  source.listSync(recursive: false).forEach((var entity) {
    if (entity is Directory) {
      var newDirectory = Directory(p.join(destination.absolute.path, p.basename(entity.path)));
      newDirectory.createSync(recursive: true);
      copyDirectory(entity.absolute, newDirectory);
    } else if (entity is File) {
      destination.createSync(recursive: true);
      entity.copySync(p.join(destination.path, p.basename(entity.path)));
    }
  });
}

Future<void> linuxSymlinkSharedPreferences() async {
  if (!Platform.isLinux) return; // nuh-uh
  final dataHome = Platform.environment["XDG_DATA_HOME"] ??
      p.join(Platform.environment["HOME"] ?? "", ".local", "share");
  var cakeNames = ['com.example.cake_wallet', 'cake_wallet'];
  for (String name in cakeNames) {
    final oldPath = p.join(dataHome, name);
    final newPath = p.join((await getAppDir()).path, "_local_share");
    final oldDir = Directory(oldPath);
    final oldLink = Link(oldPath);
    final newDir = Directory(newPath);
    if (oldDir.existsSync()) {
      if (oldLink.existsSync()) {
        printV("not creating, link exists");
      } else {
        if (newDir.existsSync()) {
          newDir.renameSync("${newPath}_${DateTime.now().millisecondsSinceEpoch ~/ 1000}");
        }
        copyDirectory(oldDir, newDir);
        oldDir.deleteSync(recursive: true);
      }
    }
    if (isSailfish && oldLink.existsSync()) {
      try {
        if (oldLink.targetSync() != newPath) oldLink.deleteSync();
      } catch (_) {
        try {
          oldLink.deleteSync();
        } catch (_) {}
      }
    }
    if (!oldLink.existsSync()) {
      oldLink.create(newPath, recursive: true);
    }
    if (!newDir.existsSync()) {
      newDir.createSync(recursive: true);
    }
  }
}

String? _sailfishRealHome() {
  final home = Platform.environment['HOME'];
  if (home == null || home.isEmpty) return null;
  final marker = '/$sailfishOrganization/$sailfishApplication';
  if (home.endsWith(marker)) {
    return p.dirname(p.dirname(p.dirname(p.dirname(home))));
  }
  return home;
}

String? _sailfishAppDirPath() {
  final home = Platform.environment['HOME'];
  if (home == null || home.isEmpty) return null;
  final marker = '/$sailfishOrganization/$sailfishApplication';
  if (home.endsWith(marker)) return home;
  return p.join(home, '.local', 'share', sailfishOrganization, sailfishApplication);
}

bool _dirHasEntries(Directory dir) {
  try {
    if (!dir.existsSync()) return false;
    return dir.listSync(followLinks: false).isNotEmpty;
  } catch (_) {
    return false;
  }
}

// The Linux search keeps whichever older folder already exists. Sailfish has
// one directory. Move the folder that search would have used, once.
Future<void> _migrateSailfishTree(Directory target) async {
  if (_dirHasEntries(target)) return;
  final realHome = _sailfishRealHome();
  if (realHome == null) return;
  const oldRelatives = ['.config/cake_wallet', '.cake_wallet', 'cake_wallet'];
  for (final relative in oldRelatives) {
    final oldPath = p.join(realHome, relative);
    if (Link(oldPath).existsSync()) continue;
    final old = Directory(oldPath);
    if (!_dirHasEntries(old)) continue;
    try {
      target.parent.createSync(recursive: true);
      if (target.existsSync()) target.deleteSync(recursive: true);
      old.renameSync(target.path);
    } catch (_) {
      try {
        copyDirectory(old, target);
        old.deleteSync(recursive: true);
      } catch (_) {}
    }
    return;
  }
}

Future<Directory> getAppDir() async {
  const String appName = 'cake_wallet';
  Directory dir;

  if (_rootDirPath != null && _rootDirPath!.isNotEmpty) {
    dir = Directory.fromUri(Uri.file(_rootDirPath!));
    dir.create(recursive: true);
  } else {
    if (Platform.isWindows) {
      dir = await getApplicationSupportDirectory();
    } else if (isSailfish) {
      final sailfishPath = _sailfishAppDirPath();
      if (sailfishPath == null) {
        throw StateError('HOME is not set');
      }
      dir = Directory(sailfishPath);
      await _migrateSailfishTree(dir);
      await dir.create(recursive: true);
    } else if (Platform.isLinux) {
      String? appDirPath;
      try {
        dir = await getApplicationDocumentsDirectory();
        appDirPath = '${dir.path}/$appName';
      } catch (e) {
        appDirPath = null;
      }
      // App will try to use last entry in here, so {distro,package}-specific paths can be
      // be put as one of last items (tails - I'm looking at you), and other paths can be
      // added in the order of preference
      // Which currently is $HOME/.config/$appName - as this is the most standard directory
      // for storing things that users in general back-up
      var linuxAppPath = [
        if (appDirPath != null) appDirPath, // old preferred
        p.join('/home', Platform.environment['USER'] ?? "null", appName), // old fallback
        if (Platform.environment['HOME'] != null)
          p.join(Platform.environment['HOME']!, ".$appName"), // old fallback but using HOME
        if (Platform.environment['HOME'] != null)
          p.join(Platform.environment['HOME']!, '.config', appName), // old fallback but using HOME
        if (isNonAmnesticTails) p.join(_tailsData, ".$appName") // tails (if persistance is enabled)
      ];

      String preferredPath = linuxAppPath.last;

      preferredLoop:
      for (String notSoPreferredPath in linuxAppPath) {
        if (notSoPreferredPath == linuxAppPath.last) continue;
        bool useThisOne = Directory(notSoPreferredPath).existsSync();
        if (useThisOne) {
          if (showNotice) {
            showNotice = false;
            printV(
                "Not using $preferredPath because $notSoPreferredPath exists, falling back for backwards compatibility");
            printV(
                "Can't see your wallet? Check\n - ${linuxAppPath.join("\n - ")}\n and move directory that to $preferredPath");
            printV("Or use CAKE_WALLET_DIR=/path/to/app/ ${Platform.executable}");
          }
          preferredPath = notSoPreferredPath;
          break preferredLoop;
        }
      }

      dir = Directory.fromUri(Uri.file(preferredPath));
      await dir.create(recursive: true);
    } else {
      dir = await getApplicationDocumentsDirectory();
    }
  }

  return dir;
}

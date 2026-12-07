import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';

bool get isMobilePlatform => Platform.isAndroid || Platform.isIOS;
bool get isAndroidPlatform => Platform.isAndroid;
bool get isAppleMobilePlatform => Platform.isIOS;
bool get isMacOsPlatform => Platform.isMacOS;
String get platformPathSeparator => Platform.pathSeparator;

Future<Directory> _getFolioBaseDir() async {
  try {
    final dir = await getApplicationSupportDirectory();
    final folioDir = Directory('${dir.path}/Folio');
    if (!await folioDir.exists()) {
      await folioDir.create(recursive: true);
    }
    return folioDir;
  } catch (_) {
    final appData = Platform.environment['APPDATA'] ??
        Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['HOME'];
    final baseDir = appData != null
        ? Directory('$appData/Folio')
        : Directory('${Directory.systemTemp.path}/Folio');
    if (!baseDir.existsSync()) {
      baseDir.createSync(recursive: true);
    }
    return baseDir;
  }
}

Future<String?> readAppDataText(String relativePath, {String? legacySubPath}) async {
  try {
    final baseDir = await _getFolioBaseDir();
    final file = File('${baseDir.path}/$relativePath');
    if (!await file.exists()) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null) {
        final legacyFile = File('$appData/Folio/${legacySubPath ?? relativePath}');
        if (await legacyFile.exists()) {
          final content = await legacyFile.readAsString();
          if (content.trim().isNotEmpty) {
            await file.parent.create(recursive: true);
            await file.writeAsString(content);
            return content;
          }
        }
      }
      return null;
    }
    return await file.readAsString();
  } catch (_) {
    return null;
  }
}

Future<void> writeAppDataText(String relativePath, String content) async {
  try {
    final baseDir = await _getFolioBaseDir();
    final file = File('${baseDir.path}/$relativePath');
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
    }
    await file.writeAsString(content);
  } catch (_) {}
}

Future<bool> appDataExists(String relativePath) async {
  try {
    final baseDir = await _getFolioBaseDir();
    return await File('${baseDir.path}/$relativePath').exists();
  } catch (_) {
    return false;
  }
}

Future<void> deleteAppData(String relativePath) async {
  try {
    final baseDir = await _getFolioBaseDir();
    final file = File('${baseDir.path}/$relativePath');
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}

bool fileExistsSync(String path) => File(path).existsSync();

Future<bool> fileExists(String path) => File(path).exists();

Future<int> fileLength(String path) async {
  try {
    return await File(path).length();
  } catch (_) {
    return 0;
  }
}

Future<Uint8List?> readFileBytes(String path) async {
  try {
    return await File(path).readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<void> writeFileBytes(String path, Uint8List bytes) async {
  await File(path).writeAsBytes(bytes);
}

Future<String?> writeToAppDocuments(String fileName, Uint8List bytes) async {
  final appDir = await getApplicationDocumentsDirectory();
  final targetFile = File('${appDir.path}/$fileName');
  await targetFile.writeAsBytes(bytes);
  return targetFile.path;
}

Future<String?> copyToAppDocuments(String sourcePath, String targetFileName) async {
  final sourceFile = File(sourcePath);
  if (!sourceFile.existsSync()) return null;
  final appDir = await getApplicationDocumentsDirectory();
  final targetFile = File('${appDir.path}/$targetFileName');
  await sourceFile.copy(targetFile.path);
  return targetFile.path;
}

Future<String?> writeToTempShares(String fileName, Uint8List bytes) async {
  final tempDir = Directory.systemTemp;
  final targetDir = Directory('${tempDir.path}/shares');
  if (!targetDir.existsSync()) {
    targetDir.createSync(recursive: true);
  }
  final targetFile = File('${targetDir.path}/$fileName');
  await targetFile.writeAsBytes(bytes);
  return targetFile.path;
}

Future<String?> renameFileInParent(String oldPath, String newFileName) async {
  final file = File(oldPath);
  if (!file.existsSync()) return null;
  final newPath = '${file.parent.path}${Platform.pathSeparator}$newFileName';
  if (File(newPath).existsSync()) {
    throw const FileSystemException('Bu isimde bir dosya zaten mevcut.');
  }
  final renamed = await file.rename(newPath);
  return renamed.path;
}

Future<String?> copyFileToDirectory(String sourcePath, String targetDir, String fileName) async {
  final file = File(sourcePath);
  if (!file.existsSync()) return null;
  final targetFile = File('$targetDir${Platform.pathSeparator}$fileName');
  await file.copy(targetFile.path);
  return targetFile.path;
}

Future<void> appendDebugLog(String message) async {
  try {
    final logDir = Directory.systemTemp.path;
    final f = File('$logDir/folio_debug.log');
    await f.writeAsString(
      '${DateTime.now().toIso8601String()}: $message\n',
      mode: FileMode.append,
    );
  } catch (_) {}
}

void triggerWebDownload(Uint8List bytes, String fileName) {
  // No-op on native IO platforms
}

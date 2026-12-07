import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

bool get isMobilePlatform => false;
bool get isAndroidPlatform => false;
bool get isAppleMobilePlatform => false;
bool get isMacOsPlatform => false;
String get platformPathSeparator => '/';

const String _storagePrefix = 'folio_app_data:';

Future<String?> readAppDataText(String relativePath, {String? legacySubPath}) async {
  try {
    return web.window.localStorage.getItem('$_storagePrefix$relativePath');
  } catch (_) {
    return null;
  }
}

Future<void> writeAppDataText(String relativePath, String content) async {
  try {
    web.window.localStorage.setItem('$_storagePrefix$relativePath', content);
  } catch (_) {}
}

Future<bool> appDataExists(String relativePath) async {
  try {
    return web.window.localStorage.getItem('$_storagePrefix$relativePath') != null;
  } catch (_) {
    return false;
  }
}

Future<void> deleteAppData(String relativePath) async {
  try {
    web.window.localStorage.removeItem('$_storagePrefix$relativePath');
  } catch (_) {}
}

bool fileExistsSync(String path) => false;

Future<bool> fileExists(String path) async => false;

Future<int> fileLength(String path) async => 0;

Future<Uint8List?> readFileBytes(String path) async => null;

Future<void> writeFileBytes(String path, Uint8List bytes) async {}

Future<String?> writeToAppDocuments(String fileName, Uint8List bytes) async => null;

Future<String?> copyToAppDocuments(String sourcePath, String targetFileName) async => null;

Future<String?> writeToTempShares(String fileName, Uint8List bytes) async => null;

Future<String?> renameFileInParent(String oldPath, String newFileName) async => null;

Future<String?> copyFileToDirectory(String sourcePath, String targetDir, String fileName) async => null;

Future<void> appendDebugLog(String message) async {}

void triggerWebDownload(Uint8List bytes, String fileName) {
  final blob = web.Blob(
    <JSUint8Array>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'application/pdf'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
  anchor.href = url;
  anchor.download = fileName;
  anchor.style.display = 'none';
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  web.URL.revokeObjectURL(url);
}

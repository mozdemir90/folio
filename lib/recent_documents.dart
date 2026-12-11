import 'dart:convert';
import 'platform_storage.dart';
import 'app_localizations.dart';

class RecentDocument {
  final String filePath;
  final String fileName;
  final DateTime lastOpened;
  final int fileSize;

  RecentDocument({
    required this.filePath,
    required this.fileName,
    required this.lastOpened,
    required this.fileSize,
  });

  bool get exists => fileExistsSync(filePath);

  String get formattedSize {
    if (fileSize <= 0) return '';
    if (fileSize < 1024) return '$fileSize B';
    if (fileSize < 1024 * 1024) return '${(fileSize / 1024).toStringAsFixed(1)} KB';
    return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String get relativeTime {
    final now = DateTime.now();
    final diff = now.difference(lastOpened);
    if (diff.inMinutes < 1) return S.t('Az önce', 'Just now');
    if (diff.inMinutes < 60) {
      return S.t('${diff.inMinutes} dk önce', '${diff.inMinutes}m ago');
    }
    if (diff.inHours < 24) {
      return S.t('${diff.inHours} saat önce', '${diff.inHours}h ago');
    }
    if (diff.inDays == 1) return S.t('Dün', 'Yesterday');
    if (diff.inDays < 7) {
      return S.t('${diff.inDays} gün önce', '${diff.inDays}d ago');
    }
    return '${lastOpened.day.toString().padLeft(2, '0')}.${lastOpened.month.toString().padLeft(2, '0')}.${lastOpened.year}';
  }

  Map<String, dynamic> toJson() => {
        'filePath': filePath,
        'fileName': fileName,
        'lastOpened': lastOpened.toIso8601String(),
        'fileSize': fileSize,
      };

  factory RecentDocument.fromJson(Map<String, dynamic> json) => RecentDocument(
        filePath: json['filePath'] as String? ?? '',
        fileName: json['fileName'] as String? ?? '',
        lastOpened: DateTime.tryParse(json['lastOpened'] as String? ?? '') ??
            DateTime.now(),
        fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      );
}

class RecentDocumentsService {
  static const int _maxRecents = 25;
  static const String _storageKey = 'recent_documents.json';

  static Future<List<RecentDocument>> getRecentDocuments() async {
    try {
      final content = await readAppDataText(_storageKey);
      if (content == null || content.trim().isEmpty) return [];
      final list = jsonDecode(content) as List<dynamic>;
      return list
          .map((item) => RecentDocument.fromJson(item as Map<String, dynamic>))
          .where((doc) => doc.filePath.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> addDocument(String filePath) async {
    try {
      if (filePath.trim().isEmpty) return;
      if (!await fileExists(filePath)) return;
      final size = await fileLength(filePath);
      if (size <= 0) return;

      final separator = filePath.contains(r'\') ? r'\' : '/';
      final fileName = filePath.split(separator).last;
      final docs = await getRecentDocuments();

      docs.removeWhere((d) => d.filePath.toLowerCase() == filePath.toLowerCase());

      docs.insert(
        0,
        RecentDocument(
          filePath: filePath,
          fileName: fileName,
          lastOpened: DateTime.now(),
          fileSize: size,
        ),
      );

      if (docs.length > _maxRecents) {
        docs.removeRange(_maxRecents, docs.length);
      }

      await writeAppDataText(
        _storageKey,
        jsonEncode(docs.map((d) => d.toJson()).toList()),
      );
    } catch (_) {}
  }

  static Future<void> renameDocument(
    String oldPath,
    String newPath,
    String newFileName,
  ) async {
    try {
      final docs = await getRecentDocuments();
      final index = docs.indexWhere(
        (d) => d.filePath.toLowerCase() == oldPath.toLowerCase(),
      );
      if (index != -1) {
        int size = docs[index].fileSize;
        if (await fileExists(newPath)) {
          final measured = await fileLength(newPath);
          if (measured > 0) size = measured;
        }
        docs[index] = RecentDocument(
          filePath: newPath,
          fileName: newFileName,
          lastOpened: docs[index].lastOpened,
          fileSize: size,
        );
        await writeAppDataText(
          _storageKey,
          jsonEncode(docs.map((d) => d.toJson()).toList()),
        );
      }
    } catch (_) {}
  }

  static Future<void> removeDocument(String filePath) async {
    try {
      final docs = await getRecentDocuments();
      docs.removeWhere((d) => d.filePath.toLowerCase() == filePath.toLowerCase());
      await writeAppDataText(
        _storageKey,
        jsonEncode(docs.map((d) => d.toJson()).toList()),
      );
    } catch (_) {}
  }

  static Future<void> clearAll() async {
    await deleteAppData(_storageKey);
  }
}

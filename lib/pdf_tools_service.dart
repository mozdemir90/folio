import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:pdf/pdf.dart' as p;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart' as rx;
import 'platform_storage.dart';
import 'app_localizations.dart';

class PdfToolResult {
  final String? filePath;
  final String fileName;
  final Uint8List bytes;

  const PdfToolResult({
    this.filePath,
    required this.fileName,
    required this.bytes,
  });
}

class PdfToolsService {
  /// 1. Belge Tarama (WhatsApp / Google Drive benzeri akıllı kamera tarayıcısı)
  static Future<PdfToolResult?> scanDocument(BuildContext context) async {
    if (isAndroidPlatform) {
      DocumentScanner? scanner;
      try {
        scanner = DocumentScanner(
          options: DocumentScannerOptions(
            documentFormats: {DocumentFormat.pdf},
            pageLimit: 100,
            mode: ScannerMode.full,
            isGalleryImport: true,
          ),
        );

        final result = await scanner.scanDocument();

        // 1. Eğer doğrudan PDF üretildiyse
        if (result.pdf != null && result.pdf!.uri.isNotEmpty) {
          final uri = Uri.parse(result.pdf!.uri);
          final sourcePath = uri.isScheme('file') ? uri.toFilePath() : uri.path;
          if (fileExistsSync(sourcePath)) {
            final timestamp = DateTime.now().millisecondsSinceEpoch;
            final fileName = 'Tarama_$timestamp.pdf';
            final bytes = await readFileBytes(sourcePath);
            if (bytes != null) {
              final targetPath = await copyToAppDocuments(sourcePath, fileName);
              return PdfToolResult(
                filePath: targetPath ?? sourcePath,
                fileName: fileName,
                bytes: bytes,
              );
            }
          }
        }

        // 2. Eğer resim listesi döndüyse, bu resimleri temiz bir PDF'e dönüştür
        if (result.images != null && result.images!.isNotEmpty) {
          return await _createPdfFromImagePaths(result.images!, 'Tarama');
        }

        return null;
      } catch (e) {
        debugPrint('Belge tarama hatası: $e');
        final errText = e.toString().toLowerCase();
        // Kullanıcı iptal ettiyse hiçbir hata mesajı gösterme
        if (errText.contains('cancel')) {
          return null;
        }

        if (context.mounted) {
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, color: Color(0xFF4F46E5)),
                  const SizedBox(width: 8),
                  Text(S.t('Tarama Başlatılamadı', 'Scan Could Not Start')),
                ],
              ),
              content: Text(
                S.t(
                  'Cihazınızdaki Google Belge Tarama servisi şu anda yanıt vermedi.\n\nDilerseniz fotoğraflarınızı seçerek veya kameradan çekerek saniyeler içinde PDF\'e dönüştürebilirsiniz.',
                  'Google Document Scanner on your device did not respond.\n\nYou can select photos from your gallery to convert them to PDF in seconds.',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(S.t('Kapat', 'Close')),
                ),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    convertImagesToPdf(context);
                  },
                  icon: const Icon(Icons.photo_library_rounded, size: 18),
                  label: Text(S.t('Fotoğraftan PDF Yap', 'Photo to PDF')),
                ),
              ],
            ),
          );
        }
        return null;
      } finally {
        try {
          await scanner?.close();
        } catch (_) {}
      }
    } else {
      // iOS, Web ve Masaüstü platformları için bilgilendirme ve fotoğraf seçimi
      if (context.mounted) {
        final isAppleMobile = isAppleMobilePlatform;
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Icon(
                  isAppleMobile ? Icons.camera_alt_rounded : Icons.photo_library_rounded,
                  color: const Color(0xFF4F46E5),
                ),
                const SizedBox(width: 8),
                Text(isAppleMobile
                    ? S.t('Belgeyi PDF Yap', 'Scan to PDF')
                    : S.t('Fotoğraftan PDF', 'Photo to PDF')),
              ],
            ),
            content: Text(
              isAppleMobile
                  ? S.t(
                      'Kameranızla çektiğiniz veya galerinizdeki fotoğrafları seçerek saniyeler içinde yüksek kaliteli bir PDF belgesine dönüştürebilirsiniz.',
                      'Select photos from your camera or gallery to convert them into a high-quality PDF document in seconds.',
                    )
                  : S.t(
                      'Bilgisayarınızdaki veya tarayıcınızdaki fotoğrafları seçerek saniyeler içinde PDF belgesine dönüştürebilirsiniz.',
                      'Select photos on your computer or browser to convert them into a PDF document in seconds.',
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(S.t('Vazgeç', 'Cancel')),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  convertImagesToPdf(context);
                },
                icon: const Icon(Icons.photo_library_rounded, size: 18),
                label: Text(S.t('Fotoğraf Seç', 'Select Photos')),
              ),
            ],
          ),
        );
      }
      return null;
    }
  }

  /// 2. Galerideki Görselleri PDF'e Dönüştürme (Image ➔ PDF)
  static Future<PdfToolResult?> convertImagesToPdf(BuildContext context) async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.image,
        dialogTitle: S.t('PDF Yapılacak Fotoğrafları Seçin', 'Select Photos to Convert to PDF'),
      );

      if (files.isEmpty) return null;

      final validImageBytes = <Uint8List>[];
      for (final f in files) {
        if (kIsWeb) {
          final bytes = await f.readAsBytes();
          if (bytes.isNotEmpty) {
            validImageBytes.add(bytes);
          }
        } else if (f.path != null && f.path!.isNotEmpty && fileExistsSync(f.path!)) {
          final bytes = await readFileBytes(f.path!);
          if (bytes != null && bytes.isNotEmpty) {
            validImageBytes.add(bytes);
          }
        }
      }

      if (validImageBytes.isEmpty) return null;
      if (!context.mounted) return null;

      // İlerleme göstergesi
      StateSetter? dialogSetState;
      int processedCount = 0;
      final total = validImageBytes.length;

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
          builder: (context, setDialogState) {
            dialogSetState = setDialogState;
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 8),
                  const CircularProgressIndicator(),
                  const SizedBox(height: 18),
                  Text(
                    S.t('Fotoğraflar PDF\'e Dönüştürülüyor...', 'Converting Photos to PDF...'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    S.t('$processedCount / $total fotoğraf işlendi', '$processedCount / $total photos processed'),
                    style: const TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                ],
              ),
            );
          },
        ),
      );

      final pdfDoc = pw.Document();

      for (int i = 0; i < validImageBytes.length; i++) {
        final image = pw.MemoryImage(validImageBytes[i]);

        pdfDoc.addPage(
          pw.Page(
            pageFormat: p.PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(20),
            build: (pw.Context ctx) {
              return pw.Center(
                child: pw.Image(image, fit: pw.BoxFit.contain),
              );
            },
          ),
        );

        processedCount = i + 1;
        dialogSetState?.call(() {});
      }

      final pdfBytes = await pdfDoc.save();

      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }

      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'Gorseller_$timestamp.pdf';
      final savedPath = await writeToAppDocuments(fileName, pdfBytes);

      return PdfToolResult(
        filePath: savedPath,
        fileName: fileName,
        bytes: pdfBytes,
      );
    } catch (e) {
      if (context.mounted) {
        try {
          Navigator.of(context, rootNavigator: true).pop();
        } catch (_) {}
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(S.t('Dönüştürme başarısız oldu: $e', 'Conversion failed: $e')),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return null;
    }
  }

  /// 3. PDF Birleştirme (Merge PDF)
  static Future<PdfToolResult?> mergePdfFiles(BuildContext context) async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        dialogTitle: S.t(
          'Birleştirilecek PDF Dosyalarını Seçin (En az 2 dosya)',
          'Select PDF Files to Merge (At least 2 files)',
        ),
      );

      if (files.length < 2) {
        if (files.length == 1 && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(S.t(
                'Birleştirme için lütfen en az 2 PDF dosyası seçin.',
                'Please select at least 2 PDF files to merge.',
              )),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return null;
      }

      final validFiles = files.where((f) {
        if (kIsWeb) return true;
        if (f.path != null && f.path!.isNotEmpty && fileExistsSync(f.path!)) {
          return true;
        }
        return false;
      }).toList();

      if (validFiles.length < 2) return null;
      if (!context.mounted) return null;

      // İlerleme dialogu
      StateSetter? dialogSetState;
      int currentDoc = 0;
      final totalDocs = validFiles.length;

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => StatefulBuilder(
          builder: (context, setDialogState) {
            dialogSetState = setDialogState;
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 8),
                  const CircularProgressIndicator(),
                  const SizedBox(height: 18),
                  Text(
                    S.t('PDF Belgeleri Birleştiriliyor...', 'Merging PDF Documents...'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    S.t('$currentDoc / $totalDocs belge aktarılıyor', '$currentDoc / $totalDocs documents merged'),
                    style: const TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                ],
              ),
            );
          },
        ),
      );

      // pdfrx üzerinden yeni belge oluştur
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'Birlesmis_$timestamp.pdf';
      final combinedDoc = await rx.PdfDocument.createNew(sourceName: fileName);
      final allPages = <rx.PdfPage>[];

      for (int i = 0; i < validFiles.length; i++) {
        final f = validFiles[i];
        final rx.PdfDocument doc;
        if (kIsWeb) {
          final bytes = await f.readAsBytes();
          doc = await rx.PdfDocument.openData(bytes);
        } else {
          doc = await rx.PdfDocument.openFile(f.path!);
        }
        allPages.addAll(doc.pages);
        currentDoc = i + 1;
        dialogSetState?.call(() {});
      }

      combinedDoc.pages = allPages;
      final mergedBytes = await combinedDoc.encodePdf();

      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }

      final savedPath = await writeToAppDocuments(fileName, mergedBytes);

      return PdfToolResult(
        filePath: savedPath,
        fileName: fileName,
        bytes: mergedBytes,
      );
    } catch (e) {
      if (context.mounted) {
        try {
          Navigator.of(context, rootNavigator: true).pop();
        } catch (_) {}
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(S.t('Birleştirme başarısız oldu: $e', 'Merge failed: $e')),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return null;
    }
  }

  /// Yardımcı: Resim yollarından otomatik PDF üretme
  static Future<PdfToolResult?> _createPdfFromImagePaths(List<String> imagePaths, String prefix) async {
    try {
      final pdfDoc = pw.Document();
      for (final pth in imagePaths) {
        if (!fileExistsSync(pth)) continue;
        final bytes = await readFileBytes(pth);
        if (bytes == null) continue;
        final image = pw.MemoryImage(bytes);
        pdfDoc.addPage(
          pw.Page(
            pageFormat: p.PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(16),
            build: (pw.Context ctx) => pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)),
          ),
        );
      }

      final bytes = await pdfDoc.save();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = '${prefix}_$timestamp.pdf';
      final savedPath = await writeToAppDocuments(fileName, bytes);
      return PdfToolResult(
        filePath: savedPath,
        fileName: fileName,
        bytes: bytes,
      );
    } catch (_) {
      return null;
    }
  }
}

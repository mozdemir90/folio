import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart' as p;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart' as rx;
import 'annotations.dart';

class PdfExportService {
  /// Renders document pages including any hand-drawn annotations/highlighter strokes
  /// into a standalone PDF file.
  static Future<Uint8List?> exportAnnotatedPdf({
    required rx.PdfDocument document,
    required Map<int, List<DrawingStroke>> annotations,
    void Function(int current, int total)? onProgress,
  }) async {
    final totalPages = document.pages.length;
    if (totalPages == 0) return null;

    final pdf = pw.Document();

    for (int i = 0; i < totalPages; i++) {
      final page = document.pages[i];
      final pageNumber = page.pageNumber;
      final strokes = annotations[pageNumber] ?? [];

      onProgress?.call(i + 1, totalPages);

      // Render at 2.0x scale (144 DPI) for sharp text and crisp drawings
      const scale = 2.0;
      final targetWidth = (page.width * scale).round();
      final targetHeight = (page.height * scale).round();

      final pdfImage = await page.render(
        width: targetWidth,
        height: targetHeight,
        fullWidth: targetWidth.toDouble(),
        fullHeight: targetHeight.toDouble(),
        backgroundColor: 0xFFFFFFFF,
      );

      if (pdfImage == null) continue;

      final uiImage = await pdfImage.createImage();
      pdfImage.dispose();

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, targetWidth.toDouble(), targetHeight.toDouble()),
      );

      // 1. Draw original PDF page
      canvas.drawImage(uiImage, Offset.zero, Paint());
      uiImage.dispose();

      // 2. Draw annotations if present
      if (strokes.isNotEmpty) {
        final strokeScale = (targetWidth / 595.0).clamp(0.5, 4.0);

        for (final stroke in strokes) {
          if (stroke.points.isEmpty) continue;

          final paint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round;

          if (stroke.isHighlighter) {
            paint.color = stroke.color.withValues(alpha: 0.38);
            paint.blendMode = BlendMode.multiply;
            paint.strokeWidth = stroke.strokeWidth * strokeScale;
          } else {
            paint.color = stroke.color;
            paint.blendMode = BlendMode.srcOver;
            paint.strokeWidth = stroke.strokeWidth * strokeScale;
          }

          if (stroke.points.length == 1) {
            final pt = Offset(
              stroke.points[0].x * targetWidth,
              stroke.points[0].y * targetHeight,
            );
            final dotPaint = Paint()
              ..color = stroke.isHighlighter
                  ? stroke.color.withValues(alpha: 0.38)
                  : stroke.color
              ..style = PaintingStyle.fill;
            canvas.drawCircle(pt, paint.strokeWidth / 2, dotPaint);
            continue;
          }

          final path = Path();
          for (int j = 0; j < stroke.points.length; j++) {
            final pt = Offset(
              stroke.points[j].x * targetWidth,
              stroke.points[j].y * targetHeight,
            );
            if (j == 0) {
              path.moveTo(pt.dx, pt.dy);
            } else {
              path.lineTo(pt.dx, pt.dy);
            }
          }
          canvas.drawPath(path, paint);
        }
      }

      final picture = recorder.endRecording();
      final compositeImage = await picture.toImage(targetWidth, targetHeight);
      picture.dispose();

      final byteData = await compositeImage.toByteData(format: ui.ImageByteFormat.png);
      compositeImage.dispose();

      if (byteData == null) continue;
      final imageBytes = byteData.buffer.asUint8List();

      final pageFormat = p.PdfPageFormat(page.width, page.height);
      final pwMemoryImage = pw.MemoryImage(imageBytes);

      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.zero,
          build: (pw.Context ctx) {
            return pw.FullPage(
              ignoreMargins: true,
              child: pw.Image(
                pwMemoryImage,
                fit: pw.BoxFit.fill,
              ),
            );
          },
        ),
      );
    }

    return await pdf.save();
  }
}

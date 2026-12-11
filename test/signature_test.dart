import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_reader/annotations.dart';
import 'package:pdf_reader/app_localizations.dart';
import 'package:pdf_reader/signature_service.dart';

void main() {
  setUp(() {
    S.setLanguage(AppLanguage.tr);
  });
  group('Signature Logic & Normalization Tests', () {
    test('Normalizes multiple strokes within [0.0, 1.0] bounding box', () {
      final line1 = [
        const Offset(100, 100),
        const Offset(200, 150),
        const Offset(300, 200),
      ];
      final line2 = [
        const Offset(150, 120),
        const Offset(250, 180),
      ];

      double minX = double.infinity, maxX = double.negativeInfinity;
      double minY = double.infinity, maxY = double.negativeInfinity;

      for (final line in [line1, line2]) {
        for (final pt in line) {
          if (pt.dx < minX) minX = pt.dx;
          if (pt.dx > maxX) maxX = pt.dx;
          if (pt.dy < minY) minY = pt.dy;
          if (pt.dy > maxY) maxY = pt.dy;
        }
      }

      final boundWidth = (maxX - minX).clamp(1.0, 400.0);
      final boundHeight = (maxY - minY).clamp(1.0, 200.0);

      expect(minX, 100.0);
      expect(maxX, 300.0);
      expect(boundWidth, 200.0);
      expect(boundHeight, 100.0);

      final normalizedStrokes = [line1, line2].map((line) {
        final pts = line.map((pt) {
          final nx = ((pt.dx - minX) / boundWidth).clamp(0.0, 1.0);
          final ny = ((pt.dy - minY) / boundHeight).clamp(0.0, 1.0);
          return DrawingPoint(nx, ny);
        }).toList();
        return DrawingStroke(
          id: 'test',
          points: pts,
          color: const Color(0xFF1E3A8A),
          strokeWidth: 3.2,
          isHighlighter: false,
        );
      }).toList();

      expect(normalizedStrokes.length, 2);
      expect(normalizedStrokes[0].points.first.x, 0.0);
      expect(normalizedStrokes[0].points.first.y, 0.0);
      expect(normalizedStrokes[0].points.last.x, 1.0);
      expect(normalizedStrokes[0].points.last.y, 1.0);

      for (final s in normalizedStrokes) {
        for (final p in s.points) {
          expect(p.x >= 0.0 && p.x <= 1.0, isTrue);
          expect(p.y >= 0.0 && p.y <= 1.0, isTrue);
          expect(p.x.isNaN, isFalse);
          expect(p.y.isNaN, isFalse);
        }
      }
    });

    test('Single-point / zero-area stroke avoids division by zero', () {
      final singlePoint = [const Offset(150, 150)];
      final minX = 150.0, maxX = 150.0;
      final minY = 150.0, maxY = 150.0;

      final boundWidth = (maxX - minX).clamp(1.0, 400.0);
      final boundHeight = (maxY - minY).clamp(1.0, 200.0);

      expect(boundWidth, 1.0);
      expect(boundHeight, 1.0);

      final nx = ((singlePoint[0].dx - minX) / boundWidth).clamp(0.0, 1.0);
      final ny = ((singlePoint[0].dy - minY) / boundHeight).clamp(0.0, 1.0);

      expect(nx, 0.0);
      expect(ny, 0.0);
      expect(nx.isNaN, isFalse);
      expect(ny.isNaN, isFalse);
    });

    test('Translates normalized signature onto target page correctly', () {
      final sampleStroke = DrawingStroke(
        id: 'sig_1',
        points: const [
          DrawingPoint(0.0, 0.0),
          DrawingPoint(0.5, 0.5),
          DrawingPoint(1.0, 1.0),
        ],
        color: const Color(0xFF1E3A8A),
        strokeWidth: 3.0,
        isHighlighter: false,
      );

      const pageSize = Size(595.0, 842.0);
      const signaturePos = Offset(300.0, 700.0);
      const signatureSize = Size(150.0, 65.0);

      final translatedPoints = sampleStroke.points.map((pt) {
        final pageX = (signaturePos.dx + pt.x * signatureSize.width) / pageSize.width;
        final pageY = (signaturePos.dy + pt.y * signatureSize.height) / pageSize.height;
        return DrawingPoint(pageX.clamp(0.0, 1.0), pageY.clamp(0.0, 1.0));
      }).toList();

      expect(translatedPoints[0].x, closeTo(300.0 / 595.0, 0.001));
      expect(translatedPoints[0].y, closeTo(700.0 / 842.0, 0.001));

      expect(translatedPoints[2].x, closeTo((300.0 + 150.0) / 595.0, 0.001));
      expect(translatedPoints[2].y, closeTo((700.0 + 65.0) / 842.0, 0.001));

      for (final p in translatedPoints) {
        expect(p.x >= 0.0 && p.x <= 1.0, isTrue);
        expect(p.y >= 0.0 && p.y <= 1.0, isTrue);
      }
    });

    test('Strokes properly serialize and deserialize to JSON for storage', () {
      final originalStrokes = [
        DrawingStroke(
          id: 'test_stroke_1',
          points: const [
            DrawingPoint(0.12, 0.34),
            DrawingPoint(0.56, 0.78),
          ],
          color: const Color(0xFF1E3A8A),
          strokeWidth: 3.2,
          isHighlighter: false,
        ),
      ];

      final encoded = jsonEncode(originalStrokes.map((s) => s.toJson()).toList());
      final decodedList = jsonDecode(encoded) as List<dynamic>;
      final restoredStrokes = decodedList
          .map((s) => DrawingStroke.fromJson(s as Map<String, dynamic>))
          .toList();

      expect(restoredStrokes.length, 1);
      expect(restoredStrokes[0].id, 'test_stroke_1');
      expect(restoredStrokes[0].color.toARGB32(), const Color(0xFF1E3A8A).toARGB32());
      expect(restoredStrokes[0].strokeWidth, 3.2);
      expect(restoredStrokes[0].points.length, 2);
      expect(restoredStrokes[0].points[0].x, 0.12);
      expect(restoredStrokes[0].points[0].y, 0.34);
    });
  });

  group('Signature Widgets Tests', () {
    testWidgets('SignatureDialog opens with disabled add button until drawn', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SignatureDialog(),
          ),
        ),
      );

      expect(find.text('İmza Oluştur'), findsOneWidget);
      expect(find.text('Parmağınızla imzanızı buraya çizin'), findsOneWidget);
      expect(find.text('Cihazda sakla'), findsOneWidget);
      expect(find.text('İptal'), findsOneWidget);

      final addButtonFinder = find.widgetWithText(FilledButton, 'İmzayı Ekle');
      expect(addButtonFinder, findsOneWidget);
      final FilledButton addButton = tester.widget(addButtonFinder);
      expect(addButton.onPressed, isNull); // Boşken buton devre dışı

      // Çizim alanını bul ve parmak hareketi simüle et
      final canvasFinder = find.byType(CustomPaint).first;
      await tester.drag(canvasFinder, const Offset(60, 40));
      await tester.pumpAndSettle();

      // Çizim yapıldıktan sonra "İmzayı Ekle" butonu aktif olmalı ve "Temizle" butonu çıkmalı
      expect(find.text('Temizle'), findsOneWidget);
      final FilledButton activeAddButton = tester.widget(find.widgetWithText(FilledButton, 'İmzayı Ekle'));
      expect(activeAddButton.onPressed, isNotNull);

      // Temizle butonuna bas
      await tester.tap(find.text('Temizle'));
      await tester.pumpAndSettle();

      // Yeniden boş hale dönmeli
      expect(find.text('Temizle'), findsNothing);
      final FilledButton resetAddButton = tester.widget(find.widgetWithText(FilledButton, 'İmzayı Ekle'));
      expect(resetAddButton.onPressed, isNull);
    });

    testWidgets('MovableSignatureOverlay responds to drag, resize, cancel, and confirm', (WidgetTester tester) async {
      bool cancelled = false;
      Offset? confirmedPos;
      Size? confirmedSize;

      final sampleStrokes = [
        DrawingStroke(
          id: 'test',
          points: const [DrawingPoint(0, 0), DrawingPoint(1, 1)],
          color: Colors.blue,
          strokeWidth: 2,
          isHighlighter: false,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                MovableSignatureOverlay(
                  strokes: sampleStrokes,
                  pageSize: const Size(400, 500),
                  onCancel: () => cancelled = true,
                  onConfirm: (pos, size) {
                    confirmedPos = pos;
                    confirmedSize = size;
                  },
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(MovableSignatureOverlay), findsOneWidget);

      // İptal butonuna (kırmızı daire x) dokun
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pump();
      expect(cancelled, isTrue);

      // Onayla butonuna (yeşil daire check) dokun
      await tester.tap(find.byIcon(Icons.check_rounded));
      await tester.pump();
      expect(confirmedPos, isNotNull);
      expect(confirmedSize, isNotNull);
      expect(confirmedSize!.width >= 80.0, isTrue);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_reader/app_localizations.dart';
import 'package:pdf_reader/main.dart';
import 'package:pdf_reader/settings_service.dart';

void main() {
  testWidgets('Home screen compact cards, Settings & English language switch test',
      (WidgetTester tester) async {
    S.setLanguage(AppLanguage.tr);
    await tester.pumpWidget(const PdfReaderApp());
    await tester.pumpAndSettle();

    expect(find.text('Folio'), findsWidgets);
    expect(find.text('PDF Dosyası Seç'), findsOneWidget);

    // 3 compact tool cards (Turkish)
    expect(find.text('Tara'), findsOneWidget);
    expect(find.text('Foto → PDF'), findsOneWidget);
    expect(find.text('Birleştir'), findsOneWidget);

    // Open Settings screen
    final settingsIcon = find.byIcon(Icons.settings_outlined);
    expect(settingsIcon, findsOneWidget);

    await tester.tap(settingsIcon);
    await tester.pumpAndSettle();

    expect(find.text('Ayarlar ve Hakkında'), findsOneWidget);
    expect(find.text('Uygulama Dili'), findsOneWidget);

    // Switch language to English
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    expect(find.text('Settings & About'), findsOneWidget);
    expect(find.text('App Language'), findsOneWidget);
    expect(find.text('App Theme'), findsOneWidget);

    // Scroll down to inspect Contact & About sections in English
    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('foliopdfreader@gmail.com'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.textContaining('Version ${AppMetadata.appVersion}'), findsWidgets);
    expect(find.textContaining('MozDev'), findsWidgets);

    // Go back to Home Screen and confirm English labels
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Select PDF File'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Photo → PDF'), findsOneWidget);
    expect(find.text('Merge'), findsOneWidget);

    // Reset language back to Turkish for any subsequent tests
    S.setLanguage(AppLanguage.tr);
  });
}

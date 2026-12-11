import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'annotations.dart';
import 'app_localizations.dart';

/// 1. Cihazda Güvenli İmza Saklama Servisi (%100 Yerel ve Çevrimdışı)
class SignatureStorageService {
  static Future<File> _getSignatureFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final targetDir = Directory('${dir.path}/Folio');
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
      return File('${targetDir.path}/saved_signature.json');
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
      return File('${baseDir.path}/saved_signature.json');
    }
  }

  /// Kayıtlı imzanın olup olmadığını kontrol eder
  static Future<bool> hasSavedSignature() async {
    try {
      final file = await _getSignatureFile();
      return await file.exists();
    } catch (_) {
      return false;
    }
  }

  /// Kayıtlı imzayı yükler
  static Future<List<DrawingStroke>?> loadSavedSignature() async {
    try {
      final file = await _getSignatureFile();
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      if (content.trim().isEmpty) return null;

      final decoded = jsonDecode(content) as List<dynamic>;
      return decoded
          .map((s) => DrawingStroke.fromJson(s as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return null;
    }
  }

  /// İmzayı yerel olarak kaydeder
  static Future<void> saveSignature(List<DrawingStroke> strokes) async {
    try {
      final file = await _getSignatureFile();
      final encoded = strokes.map((s) => s.toJson()).toList();
      await file.writeAsString(jsonEncode(encoded));
    } catch (_) {}
  }

  /// Kayıtlı imzayı siler
  static Future<void> clearSavedSignature() async {
    try {
      final file = await _getSignatureFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}

/// 2. İmza Çizim Penceresi (Signature Dialog)
class SignatureDialog extends StatefulWidget {
  const SignatureDialog({super.key});

  @override
  State<SignatureDialog> createState() => _SignatureDialogState();
}

class _SignatureDialogState extends State<SignatureDialog> {
  final List<List<Offset>> _lines = [];
  List<Offset>? _currentLine;
  Color _selectedColor = const Color(0xFF1E3A8A); // Klasik imza laciverti
  bool _saveForFutureUse = true;
  bool _hasSavedSignature = false;

  final List<Color> _availableColors = [
    const Color(0xFF1E3A8A), // Koyu Lacivert / Mavi mürekkep
    const Color(0xFF0F172A), // Kömür Siyahı
  ];

  @override
  void initState() {
    super.initState();
    _checkSavedSignature();
  }

  Future<void> _checkSavedSignature() async {
    final has = await SignatureStorageService.hasSavedSignature();
    if (mounted) {
      setState(() {
        _hasSavedSignature = has;
      });
    }
  }

  Future<void> _useSavedSignature() async {
    final strokes = await SignatureStorageService.loadSavedSignature();
    if (strokes != null && strokes.isNotEmpty && mounted) {
      Navigator.pop(context, strokes);
    }
  }

  void _clearCanvas() {
    setState(() {
      _lines.clear();
      _currentLine = null;
    });
  }

  List<DrawingStroke> _buildNormalizedStrokes(Size canvasSize) {
    if (_lines.isEmpty) return [];

    // 1. Çizimin gerçek sınırlarını (bounding box) bul
    double minX = double.infinity;
    double maxX = double.negativeInfinity;
    double minY = double.infinity;
    double maxY = double.negativeInfinity;

    for (final line in _lines) {
      for (final pt in line) {
        if (pt.dx < minX) minX = pt.dx;
        if (pt.dx > maxX) maxX = pt.dx;
        if (pt.dy < minY) minY = pt.dy;
        if (pt.dy > maxY) maxY = pt.dy;
      }
    }

    final double boundWidth = (maxX - minX).clamp(1.0, canvasSize.width);
    final double boundHeight = (maxY - minY).clamp(1.0, canvasSize.height);

    // 2. Noktaları 0.0 - 1.0 aralığına normalize et
    final List<DrawingStroke> normalizedStrokes = [];
    for (int i = 0; i < _lines.length; i++) {
      final line = _lines[i];
      final List<DrawingPoint> points = line.map((pt) {
        final normX = ((pt.dx - minX) / boundWidth).clamp(0.0, 1.0);
        final normY = ((pt.dy - minY) / boundHeight).clamp(0.0, 1.0);
        return DrawingPoint(normX, normY);
      }).toList();

      normalizedStrokes.add(
        DrawingStroke(
          id: 'sig_${DateTime.now().microsecondsSinceEpoch}_$i',
          points: points,
          color: _selectedColor,
          strokeWidth: 3.2,
          isHighlighter: false,
        ),
      );
    }

    return normalizedStrokes;
  }

  void _confirmSignature(Size canvasSize) async {
    final strokes = _buildNormalizedStrokes(canvasSize);
    if (strokes.isEmpty) return;

    if (_saveForFutureUse) {
      await SignatureStorageService.saveSignature(strokes);
    }

    if (mounted) {
      Navigator.pop(context, strokes);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogBg = isDark ? const Color(0xFF1E2024) : Colors.white;
    final canvasBg = isDark ? const Color(0xFF121417) : const Color(0xFFF8FAFC);
    final borderColor = isDark ? const Color(0xFF2E3238) : const Color(0xFFE2E8F0);

    return Dialog(
      backgroundColor: dialogBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Başlık ve Temizle Butonu
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF7C3AED).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.draw_rounded,
                      color: Color(0xFF7C3AED),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      S.t('İmza Oluştur', 'Create Signature'),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (_lines.isNotEmpty)
                    TextButton.icon(
                      onPressed: _clearCanvas,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(S.t('Temizle', 'Clear')),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),

              // Kayıtlı İmza Varsa Hızlı Seçim Butonu
              if (_hasSavedSignature) ...[
                OutlinedButton.icon(
                  onPressed: _useSavedSignature,
                  icon: const Icon(Icons.history_edu_rounded, size: 18, color: Color(0xFF7C3AED)),
                  label: Text(S.t('Kayıtlı İmzayı Kullan', 'Use Saved Signature')),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    side: const BorderSide(color: Color(0xFF7C3AED)),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: Divider(color: borderColor)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        S.t('veya yeni imza çizin', 'or draw a new signature'),
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                        ),
                      ),
                    ),
                    Expanded(child: Divider(color: borderColor)),
                  ],
                ),
                const SizedBox(height: 12),
              ],

              // Çizim Alanı
              LayoutBuilder(
                builder: (context, constraints) {
                  final canvasWidth = constraints.maxWidth;
                  const canvasHeight = 180.0;
                  final canvasSize = Size(canvasWidth, canvasHeight);

                  return Container(
                    height: canvasHeight,
                    width: canvasWidth,
                    decoration: BoxDecoration(
                      color: canvasBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderColor, width: 1.5),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        children: [
                          // Alt çizgi kılavuzu (İmza çizgisi)
                          Positioned(
                            left: 32,
                            right: 32,
                            bottom: 40,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.close_rounded,
                                  size: 16,
                                  color: (isDark ? Colors.white30 : Colors.black26),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Container(
                                    height: 1.5,
                                    color: (isDark ? Colors.white24 : Colors.black12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_lines.isEmpty && _currentLine == null)
                            Center(
                              child: Text(
                                S.t('Parmağınızla imzanızı buraya çizin', 'Draw your signature here'),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isDark ? Colors.grey.shade600 : Colors.grey.shade400,
                                ),
                              ),
                            ),
                          // Çizim Dinleyicisi
                          GestureDetector(
                            onPanStart: (details) {
                              setState(() {
                                _currentLine = [details.localPosition];
                              });
                            },
                            onPanUpdate: (details) {
                              if (_currentLine == null) return;
                              final pt = details.localPosition;
                              final clampedPt = Offset(
                                pt.dx.clamp(0.0, canvasWidth),
                                pt.dy.clamp(0.0, canvasHeight),
                              );
                              setState(() {
                                _currentLine!.add(clampedPt);
                              });
                            },
                            onPanEnd: (details) {
                              if (_currentLine != null && _currentLine!.isNotEmpty) {
                                setState(() {
                                  _lines.add(List.from(_currentLine!));
                                  _currentLine = null;
                                });
                              }
                            },
                            child: CustomPaint(
                              size: canvasSize,
                              painter: _SignaturePadPainter(
                                lines: _lines,
                                currentLine: _currentLine,
                                color: _selectedColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 14),

              // Mürekkep Rengi ve Cihazda Sakla Ayarı
              Row(
                children: [
                  Text(
                    S.t('Mürekkep:', 'Ink:'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ..._availableColors.map((color) {
                    final isSelected = _selectedColor == color;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedColor = color),
                      child: Container(
                        width: 24,
                        height: 24,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected
                                ? (isDark ? Colors.white : Colors.black)
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    );
                  }),
                  const Spacer(),
                  // İmzayı Sakla Checkbox
                  GestureDetector(
                    onTap: () => setState(() => _saveForFutureUse = !_saveForFutureUse),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: Checkbox(
                            value: _saveForFutureUse,
                            onChanged: (val) => setState(() => _saveForFutureUse = val ?? true),
                            activeColor: const Color(0xFF7C3AED),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          S.t('Cihazda sakla', 'Save on device'),
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Alt Butonlar: İptal & İmzayı Ekle
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(S.t('İptal', 'Cancel')),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _lines.isNotEmpty
                        ? () => _confirmSignature(const Size(400, 180))
                        : null,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(S.t('İmzayı Ekle', 'Add Signature')),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF7C3AED),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SignaturePadPainter extends CustomPainter {
  final List<List<Offset>> lines;
  final List<Offset>? currentLine;
  final Color color;

  _SignaturePadPainter({
    required this.lines,
    required this.currentLine,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    void drawSinglePath(List<Offset> pts) {
      if (pts.isEmpty) return;
      if (pts.length == 1) {
        canvas.drawCircle(pts[0], 2.0, paint..style = PaintingStyle.fill);
        paint.style = PaintingStyle.stroke;
        return;
      }
      final path = Path();
      path.moveTo(pts[0].dx, pts[0].dy);
      for (int i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      canvas.drawPath(path, paint);
    }

    for (final line in lines) {
      drawSinglePath(line);
    }
    if (currentLine != null) {
      drawSinglePath(currentLine!);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePadPainter oldDelegate) => true;
}

/// 3. PDF Üzerinde Serbest Taşınabilir ve Ölçeklenebilir İmza Damgası
class MovableSignatureOverlay extends StatefulWidget {
  final List<DrawingStroke> strokes;
  final Size pageSize;
  final VoidCallback onCancel;
  final void Function(Offset position, Size size) onConfirm;

  const MovableSignatureOverlay({
    super.key,
    required this.strokes,
    required this.pageSize,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  State<MovableSignatureOverlay> createState() => _MovableSignatureOverlayState();
}

class _MovableSignatureOverlayState extends State<MovableSignatureOverlay> {
  late double _left;
  late double _top;
  double _width = 150.0;
  double _height = 65.0;

  @override
  void initState() {
    super.initState();
    // Varsayılan olarak sayfanın sağ alt bölümüne yerleştir (imza alanları genellikle oradadır)
    final maxLeft = (widget.pageSize.width - 160.0) > 0 ? widget.pageSize.width - 160.0 : 0.0;
    _left = (widget.pageSize.width * 0.55).clamp(0.0, maxLeft);
    final maxTop = (widget.pageSize.height - 80.0) > 0 ? widget.pageSize.height - 80.0 : 0.0;
    _top = (widget.pageSize.height * 0.75).clamp(0.0, maxTop);
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: _left,
      top: _top,
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            final maxLeft = (widget.pageSize.width - _width) > 0 ? widget.pageSize.width - _width : 0.0;
            final maxTop = (widget.pageSize.height - (_height + 28)) > 0 ? widget.pageSize.height - (_height + 28) : 0.0;
            _left = (_left + details.delta.dx).clamp(0.0, maxLeft);
            _top = (_top + details.delta.dy).clamp(0.0, maxTop);
          });
        },
        child: Container(
          width: _width,
          height: _height + 28,
          decoration: BoxDecoration(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: const Color(0xFF7C3AED),
              width: 1.5,
            ),
          ),
          child: Column(
            children: [
              // Üst Eylem Çubuğu
              Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: const BoxDecoration(
                  color: Color(0xFF7C3AED),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onCancel,
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(
                          color: Colors.redAccent,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close_rounded, size: 13, color: Colors.white),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        S.t('İmzayı Konumlandır', 'Position Signature'),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onConfirm(Offset(_left, _top + 28), Size(_width, _height)),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: const BoxDecoration(
                          color: Color(0xFF10B981),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check_rounded, size: 13, color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
              // İmza Çizim Alanı & Boyutlandırma Tutamacı
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: CustomPaint(
                          painter: _NormalizedSignaturePainter(
                            strokes: widget.strokes,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (details) {
                          setState(() {
                            final newWidth = (_width + details.delta.dx).clamp(80.0, 320.0);
                            _width = newWidth;
                            _height = newWidth / 2.3;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF7C3AED).withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Icon(
                            Icons.aspect_ratio_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NormalizedSignaturePainter extends CustomPainter {
  final List<DrawingStroke> strokes;

  _NormalizedSignaturePainter({required this.strokes});

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;

      final paint = Paint()
        ..color = stroke.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      if (stroke.points.length == 1) {
        final pt = Offset(
          stroke.points[0].x * size.width,
          stroke.points[0].y * size.height,
        );
        canvas.drawCircle(pt, 1.2, paint..style = PaintingStyle.fill);
        continue;
      }

      final path = Path();
      for (int i = 0; i < stroke.points.length; i++) {
        final pt = Offset(
          stroke.points[i].x * size.width,
          stroke.points[i].y * size.height,
        );
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _NormalizedSignaturePainter oldDelegate) => true;
}

import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'annotations.dart';
import 'app_localizations.dart';
import 'pdf_export_service.dart';
import 'pdf_tools_service.dart';
import 'recent_documents.dart';
import 'recent_documents_view.dart';
import 'settings_service.dart';
import 'signature_service.dart';

void main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await pdfrxFlutterInitialize();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
    );
  } catch (_) {}

  final List<String> initialFiles = [];
  for (final arg in args) {
    final candidate = arg.replaceAll('"', '').trim();
    if (candidate.isNotEmpty && File(candidate).existsSync()) {
      initialFiles.add(candidate);
    }
  }

  runApp(PdfReaderApp(
    initialFilePath: initialFiles.isNotEmpty ? initialFiles.first : null,
    initialFilePaths: initialFiles,
  ));
}

class PdfReaderApp extends StatefulWidget {
  final String? initialFilePath;
  final List<String>? initialFilePaths;

  const PdfReaderApp({
    super.key,
    this.initialFilePath,
    this.initialFilePaths,
  });

  @override
  State<PdfReaderApp> createState() => _PdfReaderAppState();
}

class _PdfReaderAppState extends State<PdfReaderApp> {
  AppSettings _appSettings = const AppSettings();

  @override
  void initState() {
    super.initState();
    _loadPersistedSettings();
  }

  Future<void> _loadPersistedSettings() async {
    final loaded = await SettingsStorageService.loadSettings();
    S.setLanguage(loaded.language);
    if (mounted) {
      setState(() {
        _appSettings = loaded;
      });
    }
  }

  void _updateAppSettings(AppSettings updated) {
    S.setLanguage(updated.language);
    setState(() {
      _appSettings = updated;
    });
  }

  void _toggleTheme() {
    final systemDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark;
    ThemeMode nextMode;
    if (_appSettings.themeMode == ThemeMode.system) {
      nextMode = systemDark ? ThemeMode.light : ThemeMode.dark;
    } else if (_appSettings.themeMode == ThemeMode.dark) {
      nextMode = ThemeMode.light;
    } else {
      nextMode = ThemeMode.dark;
    }
    final updated = _appSettings.copyWith(themeMode: nextMode);
    setState(() {
      _appSettings = updated;
    });
    SettingsStorageService.saveSettings(updated);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Folio - Modern PDF Reader',
      debugShowCheckedModeBanner: false,
      themeMode: _appSettings.themeMode,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2563EB),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF3F4F6),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFFFFFFF),
          elevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Color(0xFF1E293B),
          contentTextStyle: TextStyle(color: Colors.white, fontSize: 14),
          actionTextColor: Color(0xFF60A5FA),
          behavior: SnackBarBehavior.floating,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3B82F6),
          brightness: Brightness.dark,
          surface: const Color(0xFF1E2024),
        ),
        scaffoldBackgroundColor: const Color(0xFF121417),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF181A1F),
          elevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
        snackBarTheme: const SnackBarThemeData(
          backgroundColor: Color(0xFFF1F5F9),
          contentTextStyle: TextStyle(color: Color(0xFF0F172A), fontSize: 14),
          actionTextColor: Color(0xFF1D4ED8),
          behavior: SnackBarBehavior.floating,
        ),
      ),
      home: PdfViewerHomeScreen(
        initialFilePath: widget.initialFilePath,
        initialFilePaths: widget.initialFilePaths,
        onToggleTheme: _toggleTheme,
        appSettings: _appSettings,
        onSettingsChanged: _updateAppSettings,
      ),
    );
  }
}

class PdfTab {
  final String id;
  String filePath;
  String fileName;
  final PdfViewerController controller;
  PdfDocumentRef? documentRef;
  PdfTextSearcher? textSearcher;
  PdfDocument? document;
  int currentPage;
  int totalPages;
  double zoomRatio;
  int rotationDegrees;
  bool isScanned;
  Map<int, int> pageRotations;
  Map<int, List<DrawingStroke>> annotations;
  List<Map<String, dynamic>> undoHistory;

  bool get hasRotationChanges =>
      rotationDegrees != 0 ||
      pageRotations.values.any((deg) => deg % 360 != 0);

  PdfTab({
    required this.id,
    required this.filePath,
    required this.fileName,
    required this.controller,
    this.documentRef,
    this.textSearcher,
    this.document,
    this.currentPage = 1,
    this.totalPages = 0,
    this.zoomRatio = 1.0,
    this.rotationDegrees = 0,
    this.isScanned = false,
    Map<int, int>? pageRotations,
    Map<int, List<DrawingStroke>>? annotations,
    List<Map<String, dynamic>>? undoHistory,
  })  : pageRotations = pageRotations ?? {},
        annotations = annotations ?? {},
        undoHistory = undoHistory ?? [];
}

class PdfViewerHomeScreen extends StatefulWidget {
  final String? initialFilePath;
  final List<String>? initialFilePaths;
  final VoidCallback onToggleTheme;
  final AppSettings appSettings;
  final ValueChanged<AppSettings> onSettingsChanged;

  const PdfViewerHomeScreen({
    super.key,
    this.initialFilePath,
    this.initialFilePaths,
    required this.onToggleTheme,
    this.appSettings = const AppSettings(),
    this.onSettingsChanged = _noopSettingsChanged,
  });

  static void _noopSettingsChanged(AppSettings _) {}

  @override
  State<PdfViewerHomeScreen> createState() => _PdfViewerHomeScreenState();
}

class _PdfViewerHomeScreenState extends State<PdfViewerHomeScreen> {
  final List<PdfTab> _tabs = [];
  int _activeTabIndex = -1;

  PdfTab? get _activeTab =>
      (_tabs.isNotEmpty && _activeTabIndex >= 0 && _activeTabIndex < _tabs.length)
          ? _tabs[_activeTabIndex]
          : null;

  PdfViewerController? get _pdfController => _activeTab?.controller;
  PdfDocument? get _document => _activeTab?.document;
  int get _currentPage => _activeTab?.currentPage ?? 1;
  int get _totalPages => _activeTab?.totalPages ?? 0;
  double get _zoomRatio => _activeTab?.zoomRatio ?? 1.0;

  late bool _isSidebarVisible;
  bool _isLoading = false;
  bool _isSearchVisible = false;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  final ScrollController _thumbnailScrollController = ScrollController();
  static const MethodChannel _openFileChannel = MethodChannel('folio/open_file');

  bool get _isMobile => Platform.isAndroid || Platform.isIOS;
  String get _modKey => Platform.isMacOS ? '⌘' : 'Ctrl';

  List<RecentDocument> _recentDocuments = [];
  AnnotationTool _activeAnnotationTool = AnnotationTool.none;
  Color _selectedPenColor = const Color(0xFF2563EB);
  Color _selectedHighlighterColor = const Color(0xFFFACC15);
  double _penWidth = 3.0;
  double _highlighterWidth = 24.0;
  bool _nightMode = false;
  Brightness? _lastBrightness;
  int _passwordAttemptCount = 0;
  List<DrawingStroke>? _pendingSignatureStrokes;
  int? _signatureTargetPage;

  void _toggleNightMode() {
    setState(() {
      _nightMode = !_nightMode;
    });
    _showSnackBar(
      _nightMode
          ? S.t('Gece Okuma Modu açıldı', 'Night Reading Mode enabled')
          : S.t('Gece Okuma Modu kapatıldı', 'Night Reading Mode disabled'),
    );
  }

  Future<String?> _promptDocumentPassword(PdfTab tab) async {
    _passwordAttemptCount++;
    final isRetry = _passwordAttemptCount > 1;

    final passwordController = TextEditingController();
    bool obscurePassword = true;

    final password = await showDialog<String?>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.lock_rounded,
                      color: Theme.of(context).colorScheme.primary,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Şifreli Belge',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '"${tab.fileName}" belgesi şifre ile korunmaktadır. Açmak için lütfen şifreyi girin.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                      height: 1.4,
                    ),
                  ),
                  if (isRetry) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.redAccent.withValues(alpha: 0.4),
                        ),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.error_outline_rounded,
                            color: Colors.redAccent,
                            size: 18,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Hatalı şifre. Lütfen tekrar deneyin.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.redAccent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextField(
                    controller: passwordController,
                    autofocus: true,
                    obscureText: obscurePassword,
                    decoration: InputDecoration(
                      labelText: 'Belge Şifresi',
                      hintText: 'Şifreyi buraya yazın',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(
                          obscurePassword
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded,
                          size: 20,
                        ),
                        onPressed: () {
                          setDialogState(() {
                            obscurePassword = !obscurePassword;
                          });
                        },
                      ),
                    ),
                    onSubmitted: (val) => Navigator.pop(ctx, val),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, null),
                  child: const Text('İptal'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, passwordController.text),
                  child: const Text('Belgeyi Aç'),
                ),
              ],
            );
          },
        );
      },
    );

    if (password == null) {
      _passwordAttemptCount = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final tabIndex = _tabs.indexOf(tab);
        if (tabIndex != -1) {
          _closeTab(tabIndex);
          _showSnackBar('Şifre girilmediği için belge açılamadı.');
        }
      });
      return null;
    }

    return password;
  }

  @override
  void initState() {
    super.initState();
    _isSidebarVisible = !_isMobile;

    _initOpenFileChannel();
    _loadRecentDocuments();

    if (widget.initialFilePaths != null && widget.initialFilePaths!.isNotEmpty) {
      for (final p in widget.initialFilePaths!) {
        _checkAndOpenFile(p);
      }
    } else if (widget.initialFilePath != null) {
      _checkAndOpenFile(widget.initialFilePath!);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (_lastBrightness != brightness) {
      _lastBrightness = brightness;
      _nightMode = brightness == Brightness.dark &&
          widget.appSettings.defaultNightReadingMode;
    }
  }

  @override
  void didUpdateWidget(covariant PdfViewerHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appSettings.defaultNightReadingMode !=
            widget.appSettings.defaultNightReadingMode ||
        oldWidget.appSettings.themeMode != widget.appSettings.themeMode) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      _nightMode = isDark && widget.appSettings.defaultNightReadingMode;
    }
  }

  void _openSettingsScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => FolioSettingsScreen(
          currentSettings: widget.appSettings,
          onSettingsChanged: (updated) {
            widget.onSettingsChanged(updated);
            final effectiveDark = updated.themeMode == ThemeMode.dark ||
                (updated.themeMode == ThemeMode.system &&
                    WidgetsBinding
                            .instance.platformDispatcher.platformBrightness ==
                        Brightness.dark);
            setState(() {
              _nightMode = effectiveDark && updated.defaultNightReadingMode;
            });
          },
          recentDocumentsCount: _recentDocuments.length,
          onRecentsCleared: _loadRecentDocuments,
        ),
      ),
    );
  }

  Future<void> _loadRecentDocuments() async {
    final docs = await RecentDocumentsService.getRecentDocuments();
    if (mounted) {
      setState(() {
        _recentDocuments = docs;
      });
    }
  }

  void _logDebug(String msg) {
    try {
      final logDir = Directory.systemTemp.path;
      final f = File('$logDir/folio_debug.log');
      f.writeAsStringSync('${DateTime.now()} [Dart]: $msg\n', mode: FileMode.append);
    } catch (_) {}
  }

  void _initOpenFileChannel() {
    _logDebug('_initOpenFileChannel registered');
    _openFileChannel.setMethodCallHandler((call) async {
      _logDebug('_openFileChannel method: ${call.method}, args: ${call.arguments}');
      if (call.method == 'onOpenFiles') {
        final args = call.arguments;
        if (args is List) {
          for (final item in args) {
            if (item != null && item.toString().trim().isNotEmpty) {
              _checkAndOpenFile(item.toString());
            }
          }
        } else if (args != null && args.toString().trim().isNotEmpty) {
          _checkAndOpenFile(args.toString());
        }
      }
    });

    _checkInitialFilesFromChannel();
  }

  Future<void> _checkInitialFilesFromChannel() async {
    try {
      _logDebug('Calling getInitialFiles...');
      final result = await _openFileChannel.invokeMethod<dynamic>('getInitialFiles');
      _logDebug('getInitialFiles returned: $result');
      if (result is List && result.isNotEmpty) {
        for (final item in result) {
          if (item != null && item.toString().trim().isNotEmpty) {
            _checkAndOpenFile(item.toString());
          }
        }
      }
    } catch (e) {
      _logDebug('Initial files error: $e');
      debugPrint('Initial files error: $e');
    }
  }

  @override
  void dispose() {
    for (final tab in _tabs) {
      tab.textSearcher?.dispose();
    }
    _searchController.dispose();
    _searchFocusNode.dispose();
    _thumbnailScrollController.dispose();
    super.dispose();
  }

  void _onTabControllerUpdate(PdfTab tab) {
    if (!mounted) return;

    final newZoom = tab.controller.currentZoom;
    final newPage = tab.controller.pageNumber;
    bool needsState = false;

    if ((newZoom - tab.zoomRatio).abs() > 0.005) {
      tab.zoomRatio = newZoom;
      needsState = true;
    }

    if (newPage != null && newPage != tab.currentPage) {
      tab.currentPage = newPage;
      needsState = true;
      if (tab == _activeTab) {
        _scrollToThumbnail(newPage);
      }
    }

    if (needsState && tab == _activeTab) {
      setState(() {});
    }
  }

  void _scrollToThumbnail(int page) {
    if (!_thumbnailScrollController.hasClients || !_isSidebarVisible) return;
    const itemHeight = 180.0;
    final targetOffset = (page - 1) * itemHeight;
    _thumbnailScrollController.animateTo(
      targetOffset.clamp(
        0.0,
        _thumbnailScrollController.position.maxScrollExtent,
      ),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _pickAndOpenFile() async {
    try {
      setState(() => _isLoading = true);
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        dialogTitle: S.t(
          'Bir veya Birden Fazla PDF Dosyası Seçin',
          'Select One or More PDF Files',
        ),
      );

      if (files.isNotEmpty) {
        // Dosya seçici aktivitesinin kapanıp ekran boyutunun oturması için kısa gecikme
        await Future.delayed(const Duration(milliseconds: 100));
        for (final file in files) {
          if (file.path != null) {
            _checkAndOpenFile(file.path!);
          }
        }
      }
    } catch (e, stack) {
      _logDebug('Error in _pickAndOpenFile: $e\n$stack');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Dosya seçilirken bir hata oluştu: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  bool _isScannedFileName(String name) {
    return name.startsWith('Tarama_') ||
        name.startsWith('Gorsel_') ||
        name.startsWith('Scan_') ||
        name.startsWith('Image_');
  }

  Future<void> _handleToolScan(BuildContext ctx) async {
    final file = await PdfToolsService.scanDocument(ctx);
    if (file != null && mounted) {
      if (_nightMode) {
        setState(() => _nightMode = false);
      }
      _checkAndOpenFile(file.path, isScanned: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(S.t(
              'Tarama hazırlandı. Cihaza kaydetmek için dokunun.',
              'Scan ready. Tap to save to device.',
            )),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: S.t('Kaydet', 'Save'),
              onPressed: _saveActiveDocumentAs,
            ),
          ),
        );
      }
    }
  }

  Future<void> _handleToolImageToPdf(BuildContext ctx) async {
    final file = await PdfToolsService.convertImagesToPdf(ctx);
    if (file != null && mounted) {
      if (_nightMode) {
        setState(() => _nightMode = false);
      }
      _checkAndOpenFile(file.path, isScanned: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(S.t(
              'PDF oluşturuldu. Cihaza kaydetmek için dokunun.',
              'PDF created. Tap to save to device.',
            )),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: S.t('Kaydet', 'Save'),
              onPressed: _saveActiveDocumentAs,
            ),
          ),
        );
      }
    }
  }

  Future<void> _handleToolMergePdf(BuildContext ctx) async {
    final file = await PdfToolsService.mergePdfFiles(ctx);
    if (file != null && mounted) {
      _checkAndOpenFile(file.path);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(S.t(
              'PDF\'ler birleştirildi. Cihaza kaydetmek için dokunun.',
              'PDFs merged. Tap to save to device.',
            )),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: S.t('Kaydet', 'Save'),
              onPressed: _saveActiveDocumentAs,
            ),
          ),
        );
      }
    }
  }

  Future<void> _handleToolSignPdf(BuildContext ctx) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      dialogTitle: S.t(
        'İmzalanacak PDF Belgesini Seçin',
        'Select PDF Document to Sign',
      ),
    );
    if (files.isNotEmpty && files.first.path != null && mounted) {
      _checkAndOpenFile(files.first.path!);
      Future.delayed(const Duration(milliseconds: 650), () {
        if (mounted && _activeTab != null) {
          _startSignatureFlow();
        }
      });
    }
  }

  Future<void> _startSignatureFlow() async {
    final activeTab = _activeTab;
    if (activeTab == null) return;

    final strokes = await showDialog<List<DrawingStroke>>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => const SignatureDialog(),
    );

    if (strokes != null && strokes.isNotEmpty && mounted) {
      setState(() {
        _pendingSignatureStrokes = strokes;
        _signatureTargetPage = _currentPage;
      });
      _showSnackBar(
        S.t(
          'İmzanızı istediğiniz konuma sürükleyip yeşil onay butonuna dokunun.',
          'Drag your signature into position and tap the green confirm button.',
        ),
      );
    }
  }

  void _applySignatureToPage(
    PdfTab tab,
    int pageNumber,
    Offset position,
    Size signatureSize,
    Size pageSize,
  ) {
    if (_pendingSignatureStrokes == null) return;

    final List<DrawingStroke> placedStrokes = [];

    for (final stroke in _pendingSignatureStrokes!) {
      final List<DrawingPoint> translatedPoints = [];
      for (final pt in stroke.points) {
        final pageX = (position.dx + pt.x * signatureSize.width) / pageSize.width;
        final pageY = (position.dy + pt.y * signatureSize.height) / pageSize.height;
        translatedPoints.add(DrawingPoint(pageX.clamp(0.0, 1.0), pageY.clamp(0.0, 1.0)));
      }

      placedStrokes.add(
        DrawingStroke(
          id: 'sig_${DateTime.now().microsecondsSinceEpoch}_${placedStrokes.length}',
          points: translatedPoints,
          color: stroke.color,
          strokeWidth: stroke.strokeWidth,
          isHighlighter: false,
        ),
      );
    }

    setState(() {
      tab.annotations.putIfAbsent(pageNumber, () => []);
      tab.annotations[pageNumber]!.addAll(placedStrokes);
      _pendingSignatureStrokes = null;
      _signatureTargetPage = null;
    });

    AnnotationStorageService.saveAnnotations(tab.filePath, tab.annotations);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(S.t(
          'İmza belgeye eklendi. Değişiklikleri kaydetmek için dokunun.',
          'Signature added. Tap to save changes.',
        )),
        behavior: SnackBarBehavior.floating,
        action: SnackBarAction(
          label: S.t('Kaydet', 'Save'),
          onPressed: _saveActiveDocument,
        ),
      ),
    );
  }

  void _showPdfToolsSheet(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? const Color(0xFF1E2024) : Colors.white;

    Widget buildToolTile({
      required IconData icon,
      required Color iconColor,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) {
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: iconColor, size: 24),
        ),
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
          ),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, size: 20),
        onTap: onTap,
      );
    }

    final sheetContent = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.auto_awesome_rounded, color: Color(0xFF3B82F6), size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    S.t('PDF Araçları', 'PDF Tools'),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    S.t(
                      '%100 Cihazınızda, Güvenli ve İnternetsiz',
                      '100% On-Device, Private & Offline',
                    ),
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Divider(height: 1),
        const SizedBox(height: 8),
        buildToolTile(
          icon: Icons.document_scanner_rounded,
          iconColor: const Color(0xFF4F46E5),
          title: S.t('Belge Tara', 'Scan Document'),
          subtitle: S.t(
            'Kamera ile otomatik kenar kırpmalı akıllı tarama',
            'Smart camera scan with automatic edge cropping',
          ),
          onTap: () {
            Navigator.pop(context);
            _handleToolScan(context);
          },
        ),
        buildToolTile(
          icon: Icons.photo_library_rounded,
          iconColor: const Color(0xFF0D9488),
          title: S.t('Fotoğraflardan PDF Yap', 'Photos to PDF'),
          subtitle: S.t(
            'Galeriden fotoğrafları seçip tek bir PDF\'e dönüştürün',
            'Select photos from gallery and convert into one PDF',
          ),
          onTap: () {
            Navigator.pop(context);
            _handleToolImageToPdf(context);
          },
        ),
        buildToolTile(
          icon: Icons.call_merge_rounded,
          iconColor: const Color(0xFFEA580C),
          title: S.t('PDF\'leri Birleştir', 'Merge PDFs'),
          subtitle: S.t(
            'Birden fazla PDF belgesini tek bir dosyada birleştirin',
            'Combine multiple PDF documents into a single file',
          ),
          onTap: () {
            Navigator.pop(context);
            _handleToolMergePdf(context);
          },
        ),
        buildToolTile(
          icon: Icons.draw_rounded,
          iconColor: const Color(0xFF7C3AED),
          title: S.t('Belge İmzala', 'Sign Document'),
          subtitle: S.t(
            'Belgenize parmağınızla veya kayıtlı imzanızla imza ekleyin',
            'Add your drawn or saved signature onto a document',
          ),
          onTap: () {
            Navigator.pop(context);
            if (_activeTab != null) {
              _startSignatureFlow();
            } else {
              _handleToolSignPdf(context);
            }
          },
        ),
        const SizedBox(height: 12),
      ],
    );

    if (_isMobile) {
      showModalBottomSheet(
        context: context,
        backgroundColor: surfaceColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (ctx) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: sheetContent,
        ),
      );
    } else {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: surfaceColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          contentPadding: const EdgeInsets.all(24),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: sheetContent,
          ),
        ),
      );
    }
  }

  void _checkAndOpenFile(String rawPath, {bool isScanned = false}) {
    var path = rawPath.trim();
    if (path.startsWith('file://')) {
      final uri = Uri.tryParse(path);
      if (uri != null) {
        try {
          path = uri.toFilePath();
        } catch (_) {
          path = uri.path;
        }
      }
    }
    if (path.isEmpty) return;
    _logDebug('_checkAndOpenFile called for: $path');

    try {
      final f = File(path);
      if (f.existsSync() && f.lengthSync() > 5) {
        final raf = f.openSync(mode: FileMode.read);
        try {
          final header = String.fromCharCodes(raf.readSync(5));
          if (!header.startsWith('%PDF-')) {
            _showInvalidFormatDialog(path);
            return;
          }
        } finally {
          raf.closeSync();
        }
      }
    } catch (_) {}
    _openFile(path, isScanned: isScanned);
  }

  void _showInvalidFormatDialog(String path) {
    final fileName = _getFileName(path);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orangeAccent),
            SizedBox(width: 10),
            Text('Geçersiz PDF Formatı'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '"$fileName" dosyası .pdf uzantısına sahip ancak standart bir PDF dosyası değil.',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            Text(
              'Bu dosya muhtemelen bir web sitesi (örn. banka dekontu veya e-devlet) tarafından PDF olarak adlandırılmış bir HTML web sayfasıdır.',
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                height: 1.4,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tamam'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _pickAndOpenFile();
            },
            icon: const Icon(Icons.file_open_rounded, size: 18),
            label: const Text('Farklı Dosya Seç'),
          ),
        ],
      ),
    );
  }

  void _openFile(String path, {bool isScanned = false}) {
    final existingIndex = _tabs.indexWhere((t) => t.filePath == path);
    if (existingIndex != -1) {
      setState(() {
        if (isScanned) {
          _tabs[existingIndex].isScanned = true;
        }
        _activeTabIndex = existingIndex;
      });
      return;
    }

    final fileName = _getFileName(path);
    final scanned = isScanned || _isScannedFileName(fileName);
    final controller = PdfViewerController();
    final tab = PdfTab(
      id: '${DateTime.now().microsecondsSinceEpoch}_${path.hashCode}',
      filePath: path,
      fileName: fileName,
      controller: controller,
      isScanned: scanned,
    );

    tab.documentRef = PdfDocumentRefFile(
      path,
      passwordProvider: () => _promptDocumentPassword(tab),
      firstAttemptByEmptyPassword: true,
      useProgressiveLoading: true,
    );

    controller.addListener(() => _onTabControllerUpdate(tab));

    setState(() {
      if (_nightMode && scanned) {
        _nightMode = false;
      }
      _tabs.add(tab);
      _activeTabIndex = _tabs.length - 1;
    });

    AnnotationStorageService.loadAnnotations(path).then((saved) {
      if (saved.isNotEmpty && mounted) {
        setState(() {
          tab.annotations = saved;
        });
      }
    });
  }

  void _closeTab(int index) {
    if (index < 0 || index >= _tabs.length) return;
    final tab = _tabs[index];
    tab.textSearcher?.dispose();

    setState(() {
      _tabs.removeAt(index);
      if (_tabs.isEmpty) {
        _activeTabIndex = -1;
        _activeAnnotationTool = AnnotationTool.none;
      } else if (_activeTabIndex >= _tabs.length) {
        _activeTabIndex = _tabs.length - 1;
      } else if (_activeTabIndex > index) {
        _activeTabIndex--;
      }
    });

    if (_tabs.isEmpty) {
      _loadRecentDocuments();
    }
  }

  void _onStrokeAdded(PdfTab tab, int pageNumber, DrawingStroke stroke) {
    setState(() {
      tab.annotations.putIfAbsent(pageNumber, () => []).add(stroke);
      tab.undoHistory.add({
        'type': 'add',
        'page': pageNumber,
        'stroke': stroke,
      });
    });
    AnnotationStorageService.saveAnnotations(tab.filePath, tab.annotations);
  }

  void _onEraseAtPoint(
      PdfTab tab, int pageNumber, Offset localPoint, Size pageSize) {
    final strokes = tab.annotations[pageNumber];
    if (strokes == null || strokes.isEmpty) return;

    final toRemove = <DrawingStroke>[];
    for (final stroke in strokes) {
      for (final pt in stroke.points) {
        final screenX = pt.x * pageSize.width;
        final screenY = pt.y * pageSize.height;
        final dist = math.sqrt(math.pow(screenX - localPoint.dx, 2) +
            math.pow(screenY - localPoint.dy, 2));
        if (dist < 20.0) {
          toRemove.add(stroke);
          break;
        }
      }
    }

    if (toRemove.isNotEmpty) {
      setState(() {
        for (final s in toRemove) {
          strokes.remove(s);
          tab.undoHistory.add({
            'type': 'remove',
            'page': pageNumber,
            'stroke': s,
          });
        }
      });
      AnnotationStorageService.saveAnnotations(tab.filePath, tab.annotations);
    }
  }

  void _undoAnnotation(PdfTab tab) {
    if (tab.undoHistory.isEmpty) return;
    final lastAction = tab.undoHistory.removeLast();
    final page = lastAction['page'] as int;
    final stroke = lastAction['stroke'] as DrawingStroke;
    final type = lastAction['type'] as String;

    setState(() {
      if (type == 'add') {
        tab.annotations[page]?.removeWhere((s) => s.id == stroke.id);
      } else if (type == 'remove') {
        tab.annotations.putIfAbsent(page, () => []).add(stroke);
      }
    });
    AnnotationStorageService.saveAnnotations(tab.filePath, tab.annotations);
  }

  void _clearPageAnnotations(PdfTab tab, int pageNumber) {
    final pageStrokes = tab.annotations[pageNumber];
    if (pageStrokes == null || pageStrokes.isEmpty) return;

    setState(() {
      for (final s in pageStrokes) {
        tab.undoHistory.add({
          'type': 'remove',
          'page': pageNumber,
          'stroke': s,
        });
      }
      tab.annotations.remove(pageNumber);
    });
    AnnotationStorageService.saveAnnotations(tab.filePath, tab.annotations);
  }

  void _confirmClearPageAnnotations(PdfTab tab, int pageNumber) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
            SizedBox(width: 8),
            Text('Çizimleri Temizle'),
          ],
        ),
        content: Text(
          'Sayfa $pageNumber üzerindeki tüm kalem ve vurgulayıcı çizimlerini silmek istiyor musunuz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('İptal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              Navigator.pop(ctx);
              _clearPageAnnotations(tab, pageNumber);
            },
            child: const Text('Temizle'),
          ),
        ],
      ),
    );
  }

  void _closeDocument() {
    if (_activeTabIndex >= 0 && _activeTabIndex < _tabs.length) {
      _closeTab(_activeTabIndex);
    }
  }

  void _nextTab() {
    if (_tabs.length > 1) {
      setState(() {
        _activeTabIndex = (_activeTabIndex + 1) % _tabs.length;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activeTab != null) {
          _scrollToThumbnail(_activeTab!.currentPage);
        }
      });
    }
  }

  void _prevTab() {
    if (_tabs.length > 1) {
      setState(() {
        _activeTabIndex = (_activeTabIndex - 1 + _tabs.length) % _tabs.length;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _activeTab != null) {
          _scrollToThumbnail(_activeTab!.currentPage);
        }
      });
    }
  }

  static const List<double> _zoomLevels = [
    0.25, 0.35, 0.50, 0.65, 0.75, 0.85, 1.00, 1.15, 1.25, 1.50, 1.75, 2.00, 2.50, 3.00, 4.00, 5.00
  ];

  void _zoomIn() {
    final controller = _pdfController;
    if (controller == null || !controller.isReady) return;
    final current = controller.currentZoom;
    double next = current * 1.2;
    for (final level in _zoomLevels) {
      if (level > current + 0.04) {
        next = level;
        break;
      }
    }
    next = next.clamp(0.2, 5.0);
    final center = controller.viewSize.center(Offset.zero);
    controller.setZoom(center, next);
  }

  void _zoomOut() {
    final controller = _pdfController;
    if (controller == null || !controller.isReady) return;
    final current = controller.currentZoom;
    double prev = current / 1.2;
    for (int i = _zoomLevels.length - 1; i >= 0; i--) {
      if (_zoomLevels[i] < current - 0.04) {
        prev = _zoomLevels[i];
        break;
      }
    }
    prev = prev.clamp(0.2, 5.0);
    final center = controller.viewSize.center(Offset.zero);
    controller.setZoom(center, prev);
  }

  void _fitWidth() {
    final controller = _pdfController;
    if (controller == null || !controller.isReady) return;
    int targetPage = _currentPage;
    if (_document != null && _document!.pages.isNotEmpty) {
      double maxWidth = 0;
      int widestPage = 1;
      for (final p in _document!.pages) {
        if (p.width > maxWidth) {
          maxWidth = p.width;
          widestPage = p.pageNumber;
        }
      }
      targetPage = widestPage;
    }
    final matrix = controller.calcMatrixFitWidthForPage(pageNumber: targetPage);
    if (matrix != null) {
      controller.value = matrix;
      if (_activeTab != null) {
        setState(() {
          _activeTab!.zoomRatio = controller.currentZoom;
        });
      }
    }
  }

  void _fitPage() {
    final controller = _pdfController;
    if (controller == null || !controller.isReady) return;
    final matrix = controller.calcMatrixForFit(pageNumber: _currentPage);
    if (matrix != null) {
      controller.value = matrix;
      if (_activeTab != null) {
        setState(() {
          _activeTab!.zoomRatio = controller.currentZoom;
        });
      }
    }
  }

  void _rotateActiveDocumentCW() {
    _rotateActiveDocument(90);
  }

  void _rotateActiveDocumentCCW() {
    _rotateActiveDocument(-90);
  }

  void _rotateSinglePage(int pageNumber, int deltaDegrees) {
    final activeTab = _activeTab;
    if (activeTab == null) return;
    final doc = activeTab.document ??
        (activeTab.controller.isReady ? activeTab.controller.document : null);
    if (doc == null || doc.pages.isEmpty) {
      _showSnackBar('Döndürülecek sayfa bulunamadı', isError: true);
      return;
    }

    final pageIndex = pageNumber - 1;
    if (pageIndex < 0 || pageIndex >= doc.pages.length) {
      _showSnackBar('Geçersiz sayfa numarası', isError: true);
      return;
    }

    final isClockwise = deltaDegrees > 0;
    final currentDeg = activeTab.pageRotations[pageNumber] ?? 0;
    final newDeg = (currentDeg + deltaDegrees) % 360;
    activeTab.pageRotations[pageNumber] = newDeg < 0 ? newDeg + 360 : newDeg;

    final updatedPages = List<PdfPage>.from(doc.pages);
    updatedPages[pageIndex] = isClockwise
        ? updatedPages[pageIndex].rotatedCW90()
        : updatedPages[pageIndex].rotatedCCW90();
    doc.pages = updatedPages;

    _rotateAnnotations(activeTab, isClockwise, pageNumber: pageNumber);

    setState(() {});

    _showSnackBar(
      S.t(
        'Sayfa $pageNumber 90° ${isClockwise ? 'sağa' : 'sola'} döndürüldü',
        'Page $pageNumber rotated 90° ${isClockwise ? 'right' : 'left'}',
      ),
    );
  }

  void _rotateActiveDocument(int deltaDegrees) {
    final activeTab = _activeTab;
    if (activeTab == null) return;
    final doc = activeTab.document ?? (activeTab.controller.isReady ? activeTab.controller.document : null);
    if (doc == null || doc.pages.isEmpty) {
      _showSnackBar('Döndürülecek sayfa bulunamadı', isError: true);
      return;
    }

    final isClockwise = deltaDegrees > 0;
    final newDegrees = (activeTab.rotationDegrees + deltaDegrees) % 360;
    activeTab.rotationDegrees = newDegrees < 0 ? newDegrees + 360 : newDegrees;

    // Rotate pages natively in pdfrx
    doc.pages = doc.pages.map((p) => isClockwise ? p.rotatedCW90() : p.rotatedCCW90()).toList();

    // Rotate existing hand-drawn annotations to match the new page orientation
    _rotateAnnotations(activeTab, isClockwise);

    setState(() {});

    _showSnackBar(S.t(
      'Tüm belge 90° döndürüldü (${activeTab.rotationDegrees}°)',
      'Entire document rotated 90° (${activeTab.rotationDegrees}°)',
    ));

    // Automatically re-fit width to guarantee zero overflow in the new orientation
    Future.delayed(const Duration(milliseconds: 150), () {
      if (mounted) _fitWidth();
    });
  }

  void _rotateAnnotations(PdfTab tab, bool clockwise, {int? pageNumber}) {
    if (tab.annotations.isEmpty) return;
    final newAnnotations = <int, List<DrawingStroke>>{};
    for (final entry in tab.annotations.entries) {
      if (pageNumber != null && entry.key != pageNumber) {
        newAnnotations[entry.key] = entry.value;
        continue;
      }
      final rotatedStrokes = <DrawingStroke>[];
      for (final stroke in entry.value) {
        final rotatedPoints = stroke.points.map((pt) {
          if (clockwise) {
            return DrawingPoint((1.0 - pt.y).clamp(0.0, 1.0), pt.x.clamp(0.0, 1.0));
          } else {
            return DrawingPoint(pt.y.clamp(0.0, 1.0), (1.0 - pt.x).clamp(0.0, 1.0));
          }
        }).toList();
        rotatedStrokes.add(DrawingStroke(
          id: stroke.id,
          points: rotatedPoints,
          color: stroke.color,
          strokeWidth: stroke.strokeWidth,
          isHighlighter: stroke.isHighlighter,
        ));
      }
      newAnnotations[entry.key] = rotatedStrokes;
    }
    tab.annotations = newAnnotations;
  }

  void _toggleSearch() {
    setState(() {
      _isSearchVisible = !_isSearchVisible;
      if (_isSearchVisible) {
        _searchFocusNode.requestFocus();
        final query = _searchController.text.trim();
        if (query.isNotEmpty) {
          _activeTab?.textSearcher?.startTextSearch(query);
        }
      } else {
        _activeTab?.textSearcher?.resetTextSearch();
      }
    });
  }

  void _closeSearch() {
    if (!_isSearchVisible) return;
    setState(() {
      _isSearchVisible = false;
      _activeTab?.textSearcher?.resetTextSearch();
    });
  }

  void _onSearchChanged(String query) {
    final searcher = _activeTab?.textSearcher;
    if (searcher == null) return;
    final q = query.trim();
    if (q.isEmpty) {
      searcher.resetTextSearch();
    } else {
      searcher.startTextSearch(q);
    }
  }

  void _searchNext() {
    _activeTab?.textSearcher?.goToNextMatch();
  }

  void _searchPrev() {
    _activeTab?.textSearcher?.goToPrevMatch();
  }

  void _resetZoom() {
    _fitWidth();
  }

  void _goToPreviousPage() {
    if (_currentPage > 1) {
      _pdfController?.goToPage(pageNumber: _currentPage - 1);
    }
  }

  void _goToNextPage() {
    if (_currentPage < _totalPages) {
      _pdfController?.goToPage(pageNumber: _currentPage + 1);
    }
  }

  Future<void> _showPageJumpDialog() async {
    if (_totalPages <= 1) return;
    final textController = TextEditingController(text: '$_currentPage');
    String? errorText;

    final target = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: const Row(
              children: [
                Icon(Icons.directions_rounded, size: 22),
                SizedBox(width: 8),
                Text('Sayfaya Git'),
              ],
            ),
            content: TextField(
              controller: textController,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Sayfa Numarası (1 - $_totalPages)',
                errorText: errorText,
                border: const OutlineInputBorder(),
              ),
              onChanged: (val) {
                if (errorText != null) {
                  setDialogState(() => errorText = null);
                }
              },
              onSubmitted: (value) {
                final page = int.tryParse(value);
                if (page == null || page < 1 || page > _totalPages) {
                  setDialogState(() {
                    errorText = 'Geçerli bir sayfa girin (1 - $_totalPages)';
                  });
                } else {
                  Navigator.pop(ctx, page);
                }
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('İptal'),
              ),
              FilledButton(
                onPressed: () {
                  final page = int.tryParse(textController.text);
                  if (page == null || page < 1 || page > _totalPages) {
                    setDialogState(() {
                      errorText = 'Geçerli bir sayfa girin (1 - $_totalPages)';
                    });
                  } else {
                    Navigator.pop(ctx, page);
                  }
                },
                child: const Text('Git'),
              ),
            ],
          );
        },
      ),
    );

    if (target != null && target >= 1 && target <= _totalPages) {
      _pdfController?.goToPage(pageNumber: target);
    }
  }

  Future<bool?> _promptExportMode() async {
    return await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Row(
          children: [
            const Icon(Icons.edit_note_rounded, size: 24, color: Color(0xFF2563EB)),
            const SizedBox(width: 10),
            Text(S.t('Açıklamalı Belge', 'Annotated Document')),
          ],
        ),
        content: Text(
          S.t(
            'Bu belgede çizimleriniz bulunmaktadır. Belgeyi nasıl dışa aktarmak istersiniz?',
            'This document contains annotations. How would you like to export it?',
          ),
          style: const TextStyle(fontSize: 14, height: 1.4),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.t('Orijinal (Çizimsiz)', 'Original (No Drawings)')),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.draw_rounded, size: 18),
            label: Text(S.t('Çizimlerle Birlikte', 'With Drawings')),
          ),
        ],
      ),
    );
  }

  Future<Uint8List?> _renderAnnotatedBytes(PdfTab activeTab) async {
    if (activeTab.document == null) return null;
    int curPage = 1;
    int totalP = activeTab.totalPages;
    StateSetter? dialogSetState;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            dialogSetState = setStateDialog;
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 8),
                  const CircularProgressIndicator(),
                  const SizedBox(height: 18),
                  Text(
                    S.t('Çizimler PDF\'e İşleniyor...', 'Applying Drawings to PDF...'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    S.t('Sayfa $curPage / $totalP işleniyor', 'Processing page $curPage / $totalP'),
                    style: const TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    try {
      final bytes = await PdfExportService.exportAnnotatedPdf(
        document: activeTab.document!,
        annotations: activeTab.annotations,
        onProgress: (cur, tot) {
          curPage = cur;
          totalP = tot;
          if (dialogSetState != null) {
            dialogSetState!(() {});
          }
        },
      );
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      return bytes;
    } catch (e) {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      _showSnackBar('Çizimler işlenirken hata oluştu: $e', isError: true);
      return null;
    }
  }

  String _getFileName(String path) {
    return path.split(Platform.pathSeparator).last;
  }

  void _showSnackBar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(color: Colors.white),
        ),
        backgroundColor: isError ? Colors.redAccent : const Color(0xFF0F766E),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Future<void> _shareActiveDocument() async {
    final activeTab = _activeTab;
    if (activeTab == null) return;
    try {
      final file = File(activeTab.filePath);
      if (!file.existsSync()) {
        _showSnackBar(
          'Paylaşılacak dosya bulunamadı: ${activeTab.filePath}',
          isError: true,
        );
        return;
      }

      String sharePath = activeTab.filePath;
      final hasAnnotations = activeTab.annotations.values.any((list) => list.isNotEmpty);
      final isRotated = activeTab.hasRotationChanges;

      if (hasAnnotations && activeTab.document != null) {
        final withDrawings = await _promptExportMode();
        if (withDrawings == null) return;
        if (withDrawings) {
          final rendered = await _renderAnnotatedBytes(activeTab);
          if (rendered != null) {
            final tempDir = Directory.systemTemp;
            final targetDir = Directory('${tempDir.path}/shares');
            if (!targetDir.existsSync()) {
              targetDir.createSync(recursive: true);
            }
            final annotatedFile = File('${targetDir.path}/${activeTab.fileName}');
            await annotatedFile.writeAsBytes(rendered);
            sharePath = annotatedFile.path;
          }
        } else if (isRotated) {
          final rotatedBytes = await activeTab.document!.encodePdf();
          final tempDir = Directory.systemTemp;
          final targetDir = Directory('${tempDir.path}/shares');
          if (!targetDir.existsSync()) {
            targetDir.createSync(recursive: true);
          }
          final shareFile = File('${targetDir.path}/${activeTab.fileName}');
          await shareFile.writeAsBytes(rotatedBytes);
          sharePath = shareFile.path;
        }
      } else if (isRotated && activeTab.document != null) {
        final rotatedBytes = await activeTab.document!.encodePdf();
        final tempDir = Directory.systemTemp;
        final targetDir = Directory('${tempDir.path}/shares');
        if (!targetDir.existsSync()) {
          targetDir.createSync(recursive: true);
        }
        final shareFile = File('${targetDir.path}/${activeTab.fileName}');
        await shareFile.writeAsBytes(rotatedBytes);
        sharePath = shareFile.path;
      }

      await _openFileChannel.invokeMethod('shareFile', {
        'path': sharePath,
        'title': activeTab.fileName,
      });
    } catch (e) {
      _showSnackBar('Paylaşım başlatılamadı: $e', isError: true);
    }
  }

  Future<void> _saveActiveDocument() async {
    final activeTab = _activeTab;
    if (activeTab == null) return;
    try {
      final file = File(activeTab.filePath);
      if (!file.existsSync()) {
        _showSnackBar(
          S.t(
            'Kaynak dosya bulunamadı: ${activeTab.filePath}',
            'Source file not found: ${activeTab.filePath}',
          ),
          isError: true,
        );
        return;
      }

      Uint8List bytes;
      final hasAnnotations =
          activeTab.annotations.values.any((list) => list.isNotEmpty);
      final isRotated = activeTab.hasRotationChanges;

      if (hasAnnotations && activeTab.document != null) {
        final rendered = await _renderAnnotatedBytes(activeTab);
        if (rendered == null) return;
        bytes = rendered;
      } else if (isRotated && activeTab.document != null) {
        bytes = await activeTab.document!.encodePdf();
      } else {
        bytes = await file.readAsBytes();
      }

      final isInternalTemp = activeTab.filePath.contains('/app_flutter/') ||
          activeTab.filePath.contains('/cache/') ||
          activeTab.filePath.contains('Tarama_') ||
          activeTab.filePath.contains('Gorseller_') ||
          activeTab.filePath.contains('Birlesmis_') ||
          activeTab.filePath.contains('Birlestirilmis_');

      if (isInternalTemp) {
        // Already rendered once above; pass directly so we don't prompt or render twice
        await _saveActiveDocumentAs(preRenderedBytes: bytes);
      } else {
        await file.writeAsBytes(bytes);
        _showSnackBar(S.t(
          'Değişiklikler başarıyla kaydedildi.',
          'Changes saved successfully.',
        ));
      }
    } catch (e) {
      _showSnackBar(
        S.t('Dosya kaydedilemedi: $e', 'Could not save file: $e'),
        isError: true,
      );
    }
  }

  Future<void> _saveActiveDocumentAs({Uint8List? preRenderedBytes}) async {
    final activeTab = _activeTab;
    if (activeTab == null) return;
    try {
      final file = File(activeTab.filePath);
      if (preRenderedBytes == null && !file.existsSync()) {
        _showSnackBar(
          S.t(
            'Kaynak dosya bulunamadı: ${activeTab.filePath}',
            'Source file not found: ${activeTab.filePath}',
          ),
          isError: true,
        );
        return;
      }

      Uint8List bytes;
      if (preRenderedBytes != null) {
        bytes = preRenderedBytes;
      } else {
        final hasAnnotations =
            activeTab.annotations.values.any((list) => list.isNotEmpty);
        final isRotated = activeTab.hasRotationChanges;

        if (hasAnnotations && activeTab.document != null) {
          final withDrawings = await _promptExportMode();
          if (withDrawings == null) return;
          if (withDrawings) {
            final rendered = await _renderAnnotatedBytes(activeTab);
            if (rendered == null) return;
            bytes = rendered;
          } else if (isRotated) {
            bytes = await activeTab.document!.encodePdf();
          } else {
            bytes = await file.readAsBytes();
          }
        } else if (isRotated && activeTab.document != null) {
          bytes = await activeTab.document!.encodePdf();
        } else {
          bytes = await file.readAsBytes();
        }
      }

      final resultUri = await FilePicker.saveFile(
        fileName: activeTab.fileName,
        bytes: bytes,
        mimeType: 'application/pdf',
        dialogTitle: S.t('PDF Dosyasını Kaydet', 'Save PDF File'),
      );

      if (resultUri != null) {
        final rawSegment = resultUri.pathSegments.isNotEmpty
            ? Uri.decodeComponent(resultUri.pathSegments.last)
            : '';
        // On Android SAF, content:// URIs end with a numeric document ID (e.g. 4449)
        final isNumericOnly = RegExp(r'^\d+(\.pdf)?$', caseSensitive: false)
            .hasMatch(rawSegment.trim());
        final isReadableFileName = resultUri.scheme != 'content' &&
            rawSegment.toLowerCase().endsWith('.pdf') &&
            !isNumericOnly;
        if (isReadableFileName) {
          _showSnackBar(S.t(
            'Dosya başarıyla kaydedildi: $rawSegment',
            'File saved successfully: $rawSegment',
          ));
        } else {
          _showSnackBar(S.t(
            'Dosya cihaza başarıyla kaydedildi.',
            'File saved to device successfully.',
          ));
        }
      }
    } catch (e) {
      _showSnackBar(
        S.t('Dosya kaydedilemedi: $e', 'Could not save file: $e'),
        isError: true,
      );
    }
  }

  Future<void> _moveActiveDocument() async {
    final activeTab = _activeTab;
    if (activeTab == null) return;
    try {
      final file = File(activeTab.filePath);
      if (!file.existsSync()) {
        _showSnackBar('Kaynak dosya bulunamadı: ${activeTab.filePath}', isError: true);
        return;
      }

      final targetDir = await FilePicker.getDirectoryPath(
        dialogTitle: 'Taşınacak Hedef Klasörü Seçin',
      );
      if (targetDir == null || targetDir.isEmpty) return;

      final targetFile = File('$targetDir${Platform.pathSeparator}${activeTab.fileName}');
      if (targetFile.path == file.path) {
        _showSnackBar('Dosya zaten bu klasörde bulunuyor.');
        return;
      }

      final bytes = await file.readAsBytes();
      await targetFile.writeAsBytes(bytes);

      try {
        await file.delete();
      } catch (_) {}

      setState(() {
        activeTab.filePath = targetFile.path;
      });

      _showSnackBar('Dosya başarıyla taşındı:\n${targetFile.path}');
    } catch (e) {
      _showSnackBar('Dosya taşınamadı: $e', isError: true);
    }
  }

  Future<void> _renameActiveDocument() async {
    final activeTab = _activeTab;
    if (activeTab == null) return;

    final file = File(activeTab.filePath);
    if (!file.existsSync()) {
      _showSnackBar('Kaynak dosya bulunamadı', isError: true);
      return;
    }

    final currentBaseName = activeTab.fileName.toLowerCase().endsWith('.pdf')
        ? activeTab.fileName.substring(0, activeTab.fileName.length - 4)
        : activeTab.fileName;

    final textController = TextEditingController(text: currentBaseName);

    final newBaseName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Row(
          children: [
            Icon(Icons.edit_rounded, size: 20),
            SizedBox(width: 8),
            Text('Yeniden Adlandır'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: textController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Yeni Dosya Adı',
                suffixText: '.pdf',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (val) => Navigator.pop(ctx, val.trim()),
            ),
            const SizedBox(height: 10),
            Text(
              'Not: Dosya adı Folio içinde güncellenir. Asıl dosyayı yeni bir isimle cihazınıza kaydetmek için "Farklı Kaydet" seçeneğini kullanabilirsiniz.',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).brightness == Brightness.dark
                    ? Colors.grey.shade400
                    : Colors.grey.shade600,
                height: 1.3,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('İptal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, textController.text.trim()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );

    if (newBaseName == null || newBaseName.isEmpty || newBaseName == currentBaseName) {
      return;
    }

    final oldPath = activeTab.filePath;
    final sanitized = newBaseName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final newFileName = '$sanitized.pdf';
    final newPath = '${file.parent.path}${Platform.pathSeparator}$newFileName';
    final savedPage = activeTab.currentPage;

    String finalPath = oldPath;
    try {
      final renamedFile = await file.rename(newPath);
      finalPath = renamedFile.path;
    } catch (_) {
      try {
        final newFile = File(newPath);
        await newFile.writeAsBytes(await file.readAsBytes());
        try {
          await file.delete();
        } catch (_) {}
        finalPath = newFile.path;
      } catch (err) {
        _showSnackBar('Yeniden adlandırılamadı: $err', isError: true);
        return;
      }
    }

    await AnnotationStorageService.migrateAnnotations(oldPath, finalPath);
    await RecentDocumentsService.renameDocument(oldPath, finalPath, newFileName);
    _loadRecentDocuments();

    setState(() {
      activeTab.fileName = newFileName;
      activeTab.filePath = finalPath;
      activeTab.currentPage = savedPage;
      activeTab.documentRef = PdfDocumentRefFile(
        finalPath,
        passwordProvider: () => _promptDocumentPassword(activeTab),
        firstAttemptByEmptyPassword: true,
        useProgressiveLoading: true,
      );
    });

    _showSnackBar('Dosya yeniden adlandırıldı: $newFileName');
  }

  Future<void> _showDocumentInfo() async {
    final activeTab = _activeTab;
    if (activeTab == null) return;

    int fileSize = 0;
    DateTime? lastModified;
    try {
      final f = File(activeTab.filePath);
      if (f.existsSync()) {
        fileSize = f.lengthSync();
        lastModified = f.lastModifiedSync();
      }
    } catch (_) {}

    String formatBytes(int bytes) {
      if (bytes < 1024) return '$bytes B';
      if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }

    String formatDate(DateTime dt) {
      return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.info_outline_rounded, color: Colors.blueAccent),
            SizedBox(width: 8),
            Text('Belge Bilgileri'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildInfoRow('Dosya Adı', activeTab.fileName, isDark),
            const SizedBox(height: 10),
            _buildInfoRow('Sayfa Sayısı', '${_totalPages > 0 ? _totalPages : activeTab.totalPages} sayfa', isDark),
            const SizedBox(height: 10),
            if (fileSize > 0) ...[
              _buildInfoRow('Dosya Boyutu', formatBytes(fileSize), isDark),
              const SizedBox(height: 10),
            ],
            if (lastModified != null) ...[
              _buildInfoRow('Son Düzenleme', formatDate(lastModified), isDark),
              const SizedBox(height: 10),
            ],
            _buildInfoRow('Konum', activeTab.filePath, isDark, isPath: true),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, bool isDark, {bool isPath = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: isPath ? 11 : 13,
            fontWeight: isPath ? FontWeight.normal : FontWeight.w600,
            color: isPath && isDark ? Colors.grey.shade300 : null,
          ),
          maxLines: isPath ? 3 : 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  void _showThumbnailsBottomSheet(BuildContext context) {
    if (_document == null || _totalPages == 0) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? const Color(0xFF181A1F) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return DraggableScrollableSheet(
              initialChildSize: 0.6,
              minChildSize: 0.35,
              maxChildSize: 0.9,
              expand: false,
              builder: (context, scrollController) {
                return Column(
                  children: [
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(top: 10, bottom: 8),
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: Row(
                        children: [
                          const Icon(Icons.grid_view_rounded, size: 18),
                          const SizedBox(width: 8),
                          const Text(
                            'Sayfalar',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF262930)
                                  : const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$_currentPage / $_totalPages',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: isDark
                          ? const Color(0xFF2C2F36)
                          : const Color(0xFFE5E7EB),
                    ),
                    Expanded(
                      child: GridView.builder(
                        controller: scrollController,
                        padding: const EdgeInsets.all(16),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          childAspectRatio: 0.68,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                        ),
                        itemCount: _totalPages,
                        itemBuilder: (context, index) {
                          final pageNumber = index + 1;
                          final isSelected = pageNumber == _currentPage;
                          final pageRot =
                              _activeTab?.pageRotations[pageNumber] ?? 0;
                          final docRot = _activeTab?.rotationDegrees ?? 0;

                          return InkWell(
                            onTap: () {
                              Navigator.pop(ctx);
                              _pdfController?.goToPage(pageNumber: pageNumber);
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSelected
                                      ? Theme.of(context).colorScheme.primary
                                      : (isDark
                                          ? const Color(0xFF2E323B)
                                          : const Color(0xFFE2E8F0)),
                                  width: isSelected ? 2.5 : 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: const BorderRadius.vertical(
                                        top: Radius.circular(8),
                                      ),
                                      child: Container(
                                        color: Colors.white,
                                        width: double.infinity,
                                        child: PdfPageView(
                                          key: ValueKey(
                                            'sheet_thumb_${pageNumber}_${pageRot}_$docRot',
                                          ),
                                          document: _document,
                                          pageNumber: pageNumber,
                                          maximumDpi: 80,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: 0.15)
                                          : Colors.transparent,
                                      borderRadius: const BorderRadius.vertical(
                                        bottom: Radius.circular(8),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        const SizedBox(width: 22),
                                        Text(
                                          '$pageNumber',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: isSelected
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                            color: isSelected
                                                ? Theme.of(context)
                                                    .colorScheme
                                                    .primary
                                                : null,
                                          ),
                                        ),
                                        InkWell(
                                          onTap: () {
                                            _rotateSinglePage(pageNumber, 90);
                                            setSheetState(() {});
                                          },
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: Padding(
                                            padding: const EdgeInsets.all(3),
                                            child: Icon(
                                              Icons.rotate_right_rounded,
                                              size: 16,
                                              color: isDark
                                                  ? Colors.grey.shade300
                                                  : Colors.grey.shade700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  void _showMobileAnnotationBottomSheet(
      BuildContext context, PdfTab? activeTab) {
    if (activeTab == null) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final highlighterColors = [
      const Color(0xFFFACC15),
      const Color(0xFF4ADE80),
      const Color(0xFF60A5FA),
      const Color(0xFFF472B6),
      const Color(0xFFFB923C),
    ];

    final penColors = [
      const Color(0xFF2563EB),
      const Color(0xFFDC2626),
      const Color(0xFF1E293B),
      const Color(0xFF16A34A),
      const Color(0xFF9333EA),
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF181A1F) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final isHighlighter =
                _activeAnnotationTool == AnnotationTool.highlighter;
            final isPen = _activeAnnotationTool == AnnotationTool.pen;
            final isEraser = _activeAnnotationTool == AnnotationTool.eraser;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.grey.shade700
                              : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Icon(Icons.edit_note_rounded,
                            size: 22, color: Color(0xFF3B82F6)),
                        const SizedBox(width: 8),
                        const Text(
                          'Vurgulayıcı & Kalem Araçları',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        if (activeTab.undoHistory.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.undo_rounded),
                            tooltip: S.t('Geri Al', 'Undo'),
                            onPressed: () {
                              _undoAnnotation(activeTab);
                              setModalState(() {});
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: ChoiceChip(
                            label: Center(child: Text(S.t('Gezinme', 'Browse'))),
                            selected:
                                _activeAnnotationTool == AnnotationTool.none,
                            avatar: const Icon(Icons.near_me_rounded, size: 16),
                            onSelected: (_) {
                              setState(() =>
                                  _activeAnnotationTool = AnnotationTool.none);
                              setModalState(() {});
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ChoiceChip(
                            label: Center(child: Text(S.t('Vurgula', 'Highlight'))),
                            selected: isHighlighter,
                            avatar:
                                const Icon(Icons.border_color_rounded, size: 16),
                            onSelected: (_) {
                              setState(() => _activeAnnotationTool =
                                  AnnotationTool.highlighter);
                              setModalState(() {});
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ChoiceChip(
                            label: Center(child: Text(S.t('Kalem', 'Pen'))),
                            selected: isPen,
                            avatar: const Icon(Icons.edit_rounded, size: 16),
                            onSelected: (_) {
                              setState(() =>
                                  _activeAnnotationTool = AnnotationTool.pen);
                              setModalState(() {});
                            },
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ChoiceChip(
                            label: Center(child: Text(S.t('Silgi', 'Eraser'))),
                            selected: isEraser,
                            avatar: const Icon(Icons.auto_fix_normal_rounded,
                                size: 16),
                            onSelected: (_) {
                              setState(() => _activeAnnotationTool =
                                  AnnotationTool.eraser);
                              setModalState(() {});
                            },
                          ),
                        ),
                      ],
                    ),
                    if (isHighlighter || isPen) ...[
                      const SizedBox(height: 18),
                      Text(
                        S.t('Renk Seçin:', 'Select Color:'),
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: (isHighlighter ? highlighterColors : penColors)
                            .map((color) {
                          final isSelected = isHighlighter
                              ? _selectedHighlighterColor.toARGB32() ==
                                  color.toARGB32()
                              : _selectedPenColor.toARGB32() == color.toARGB32();
                          return GestureDetector(
                            onTap: () {
                              setState(() {
                                if (isHighlighter) {
                                  _selectedHighlighterColor = color;
                                } else {
                                  _selectedPenColor = color;
                                }
                              });
                              setModalState(() {});
                            },
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isSelected
                                      ? (isDark ? Colors.white : Colors.black)
                                      : (isDark
                                          ? Colors.white24
                                          : Colors.black12),
                                  width: isSelected ? 3 : 1,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        if (activeTab.annotations.containsKey(_currentPage) &&
                            (activeTab.annotations[_currentPage]?.isNotEmpty ??
                                false))
                          TextButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _confirmClearPageAnnotations(
                                  activeTab, _currentPage);
                            },
                            icon: const Icon(Icons.delete_sweep_rounded,
                                color: Colors.redAccent, size: 18),
                            label: Text(
                              S.t('Bu Sayfayı Temizle', 'Clear This Page'),
                              style: const TextStyle(color: Colors.redAccent),
                            ),
                          ),
                        const Spacer(),
                        FilledButton.tonalIcon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _startSignatureFlow();
                          },
                          icon: const Icon(Icons.draw_rounded, size: 18, color: Color(0xFF7C3AED)),
                          label: Text(S.t('İmza Ekle', 'Add Signature')),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(S.t('Tamam', 'Done')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor =
        isDark ? const Color(0xFF1E2024) : const Color(0xFFFFFFFF);
    final borderColor =
        isDark ? const Color(0xFF2C2F36) : const Color(0xFFE5E7EB);

    return CallbackShortcuts(
      bindings: {
        // Ctrl shortcuts (Windows, Linux, Android)
        const SingleActivator(LogicalKeyboardKey.keyO, control: true):
            _pickAndOpenFile,
        const SingleActivator(LogicalKeyboardKey.equal, control: true):
            _zoomIn,
        const SingleActivator(LogicalKeyboardKey.minus, control: true):
            _zoomOut,
        const SingleActivator(LogicalKeyboardKey.digit0, control: true):
            _resetZoom,
        const SingleActivator(LogicalKeyboardKey.keyW, control: true):
            _closeDocument,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _toggleSearch,
        const SingleActivator(LogicalKeyboardKey.keyR, control: true):
            _rotateActiveDocumentCW,
        const SingleActivator(LogicalKeyboardKey.keyR, control: true, shift: true):
            _rotateActiveDocumentCCW,
        const SingleActivator(LogicalKeyboardKey.tab, control: true):
            _nextTab,
        const SingleActivator(LogicalKeyboardKey.tab, control: true, shift: true):
            _prevTab,
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () {
          if (!_isMobile) {
            setState(() => _isSidebarVisible = !_isSidebarVisible);
          }
        },
        // Cmd shortcuts (macOS)
        const SingleActivator(LogicalKeyboardKey.keyO, meta: true):
            _pickAndOpenFile,
        const SingleActivator(LogicalKeyboardKey.equal, meta: true):
            _zoomIn,
        const SingleActivator(LogicalKeyboardKey.minus, meta: true):
            _zoomOut,
        const SingleActivator(LogicalKeyboardKey.digit0, meta: true):
            _resetZoom,
        const SingleActivator(LogicalKeyboardKey.keyW, meta: true):
            _closeDocument,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            _toggleSearch,
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true):
            _rotateActiveDocumentCW,
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true, shift: true):
            _rotateActiveDocumentCCW,
        const SingleActivator(LogicalKeyboardKey.tab, meta: true):
            _nextTab,
        const SingleActivator(LogicalKeyboardKey.tab, meta: true, shift: true):
            _prevTab,
        const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () {
          if (!_isMobile) {
            setState(() => _isSidebarVisible = !_isSidebarVisible);
          }
        },
        // Navigation shortcuts
        const SingleActivator(LogicalKeyboardKey.arrowLeft): _goToPreviousPage,
        const SingleActivator(LogicalKeyboardKey.arrowRight): _goToNextPage,
        const SingleActivator(LogicalKeyboardKey.escape): _closeSearch,
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: _tabs.isEmpty && _activeAnnotationTool == AnnotationTool.none,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            if (_activeAnnotationTool != AnnotationTool.none) {
              setState(() => _activeAnnotationTool = AnnotationTool.none);
              return;
            }
            if (_tabs.isNotEmpty) {
              _closeDocument();
            }
          },
          child: Scaffold(
            appBar: _buildAppBar(context, isDark, surfaceColor, borderColor),
            body: _tabs.isEmpty
                ? _buildEmptyView(isDark)
                : _buildPdfView(isDark),
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, bool isDark,
      Color surfaceColor, Color borderColor) {
    final isCompact = _isMobile || MediaQuery.of(context).size.width < 720;
    if (isCompact) {
      return _buildMobileAppBar(context, isDark, surfaceColor, borderColor);
    }
    return _buildDesktopAppBar(context, isDark, surfaceColor, borderColor);
  }

  Widget _buildTabItem(int index, PdfTab tab, bool isActive, bool isDark, Color borderColor) {
    final activeBg = isDark ? const Color(0xFF23262D) : const Color(0xFFFFFFFF);
    final inactiveBg = isDark ? const Color(0xFF16181C) : const Color(0xFFE9EEF4);
    final primaryColor = Theme.of(context).colorScheme.primary;

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            setState(() {
              _activeTabIndex = index;
            });
            final currentTab = _tabs[index];
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _scrollToThumbnail(currentTab.currentPage);
              }
            });
          },
          borderRadius: BorderRadius.circular(8),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 220, minWidth: 110),
            padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
            decoration: BoxDecoration(
              color: isActive ? activeBg : inactiveBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isActive ? primaryColor.withValues(alpha: 0.6) : borderColor,
                width: isActive ? 1.4 : 1,
              ),
              boxShadow: isActive
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.08),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.picture_as_pdf_rounded,
                  size: 16,
                  color: Colors.redAccent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    tab.fileName,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                      color: isActive
                          ? (isDark ? Colors.white : Colors.black87)
                          : (isDark ? Colors.grey.shade400 : Colors.grey.shade600),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  onTap: () => _closeTab(index),
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabBar(bool isDark, Color surfaceColor, Color borderColor) {
    return Container(
      height: 44,
      color: isDark ? const Color(0xFF141619) : const Color(0xFFF1F5F9),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(
        children: [
          // Folio Branding
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  'assets/icons/folio_icon_128.png',
                  width: 22,
                  height: 22,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'Folio',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(width: 12),
              Container(height: 18, width: 1, color: borderColor),
              const SizedBox(width: 8),
            ],
          ),

          // Scrollable Tabs
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _tabs.length + 1,
              itemBuilder: (context, index) {
                if (index == _tabs.length) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: IconButton(
                      icon: const Icon(Icons.add_rounded, size: 18),
                      tooltip: 'Yeni Belge Aç ($_modKey + O)',
                      onPressed: _isLoading ? null : _pickAndOpenFile,
                      style: IconButton.styleFrom(
                        padding: const EdgeInsets.all(8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  );
                }

                final tab = _tabs[index];
                final isActive = index == _activeTabIndex;
                return _buildTabItem(index, tab, isActive, isDark, borderColor);
              },
            ),
          ),

          // Actions on right
          const SizedBox(width: 8),
          Container(height: 18, width: 1, color: borderColor),
          const SizedBox(width: 4),
          IconButton(
            icon: Icon(
              isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              size: 20,
            ),
            tooltip: isDark ? 'Açık Mod' : 'Karanlık Mod',
            onPressed: widget.onToggleTheme,
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopToolbar(bool isDark, Color surfaceColor, Color borderColor) {
    final activeTab = _activeTab;
    if (activeTab == null) return const SizedBox.shrink();

    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: surfaceColor,
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          // Sidebar Toggle
          IconButton(
            icon: Icon(
              _isSidebarVisible
                  ? Icons.view_sidebar_rounded
                  : Icons.view_sidebar_outlined,
              color: _isSidebarVisible
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
            tooltip: _isSidebarVisible
                ? 'Sayfa Önizlemeyi Gizle ($_modKey+B)'
                : 'Sayfa Önizlemeyi Göster ($_modKey+B)',
            onPressed: () {
              setState(() => _isSidebarVisible = !_isSidebarVisible);
            },
          ),
          const SizedBox(width: 4),
          Container(height: 18, width: 1, color: borderColor),
          const SizedBox(width: 8),

          // Page Navigation
          if (_totalPages > 0) ...[
            IconButton(
              icon: const Icon(Icons.chevron_left_rounded, size: 20),
              tooltip: 'Önceki Sayfa (Sol Ok)',
              onPressed: _currentPage > 1 ? _goToPreviousPage : null,
            ),
            InkWell(
              onTap: _showPageJumpDialog,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF262930) : const Color(0xFFF1F3F5),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: borderColor),
                ),
                child: Text(
                  '$_currentPage / $_totalPages',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right_rounded, size: 20),
              tooltip: 'Sonraki Sayfa (Sağ Ok)',
              onPressed: _currentPage < _totalPages ? _goToNextPage : null,
            ),
            const SizedBox(width: 8),
            Container(height: 18, width: 1, color: borderColor),
            const SizedBox(width: 8),
          ],

          // Zoom Controls
          IconButton(
            icon: const Icon(Icons.remove_rounded, size: 18),
            tooltip: 'Uzaklaştır ($_modKey + -)',
            onPressed: _zoomOut,
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              '${(_zoomRatio * 100).round()}%',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add_rounded, size: 18),
            tooltip: 'Yakınlaştır ($_modKey + +)',
            onPressed: _zoomIn,
          ),
          const SizedBox(width: 4),

          // Fit Width
          IconButton(
            icon: const Icon(Icons.fit_screen_rounded, size: 18),
            tooltip: 'Genişliğe Sığdır ($_modKey + 0)',
            onPressed: _fitWidth,
          ),

          // Fit Page
          IconButton(
            icon: const Icon(Icons.fullscreen_rounded, size: 20),
            tooltip: 'Sayfaya Sığdır',
            onPressed: _fitPage,
          ),
          const SizedBox(width: 4),

          // Rotate Clockwise
          IconButton(
            icon: const Icon(Icons.rotate_right_rounded, size: 19),
            tooltip: '90° Sağa Döndür ($_modKey + R)',
            onPressed: _rotateActiveDocumentCW,
          ),
          const SizedBox(width: 4),

          IconButton(
            icon: const Icon(Icons.search_rounded, size: 19),
            tooltip: 'Belgede Ara ($_modKey + F)',
            onPressed: _toggleSearch,
          ),
          const SizedBox(width: 4),

          // PDF Tools
          IconButton(
            icon: const Icon(Icons.auto_awesome_rounded, size: 19),
            tooltip: 'PDF Araçları (Tarama, Görselden PDF, Birleştir)',
            onPressed: () => _showPdfToolsSheet(context),
          ),

          const SizedBox(width: 4),
          Container(height: 18, width: 1, color: borderColor),
          const SizedBox(width: 6),
          _buildDesktopAnnotationTools(isDark, borderColor),

          const Spacer(),

          // Active Document Name tooltip
          Tooltip(
            message: activeTab.filePath,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.picture_as_pdf_rounded, size: 16, color: Colors.redAccent),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 240),
                  child: Text(
                    activeTab.fileName,
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.save_rounded, size: 18),
            tooltip: 'Kaydet ($_modKey + S)',
            onPressed: _saveActiveDocument,
          ),
          IconButton(
            icon: const Icon(Icons.save_alt_rounded, size: 18),
            tooltip: 'Farklı Kaydet',
            onPressed: _saveActiveDocumentAs,
          ),
          IconButton(
            icon: const Icon(Icons.share_rounded, size: 18),
            tooltip: 'Paylaş',
            onPressed: _shareActiveDocument,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz_rounded, size: 18),
            tooltip: 'Diğer İşlemler',
            onSelected: (value) {
              switch (value) {
                case 'rotate_page_cw':
                  _rotateSinglePage(_currentPage, 90);
                  break;
                case 'rotate_page_ccw':
                  _rotateSinglePage(_currentPage, -90);
                  break;
                case 'rotate_cw':
                  _rotateActiveDocumentCW();
                  break;
                case 'rotate_ccw':
                  _rotateActiveDocumentCCW();
                  break;
                case 'move':
                  _moveActiveDocument();
                  break;
                case 'rename':
                  _renameActiveDocument();
                  break;
                case 'info':
                  _showDocumentInfo();
                  break;
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'rotate_page_cw',
                child: Row(
                  children: [
                    const Icon(Icons.rotate_90_degrees_cw_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(S.t('Bu Sayfayı 90° Sağa Döndür', 'Rotate This Page 90° Right')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'rotate_page_ccw',
                child: Row(
                  children: [
                    const Icon(Icons.rotate_90_degrees_ccw_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(S.t('Bu Sayfayı 90° Sola Döndür', 'Rotate This Page 90° Left')),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'rotate_cw',
                child: Row(
                  children: [
                    const Icon(Icons.rotate_right_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(S.t('Tüm Belgeyi 90° Sağa Döndür', 'Rotate All Pages 90° Right')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'rotate_ccw',
                child: Row(
                  children: [
                    const Icon(Icons.rotate_left_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(S.t('Tüm Belgeyi 90° Sola Döndür', 'Rotate All Pages 90° Left')),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'move',
                child: Row(
                  children: [
                    Icon(Icons.drive_file_move_rounded, size: 18),
                    SizedBox(width: 8),
                    Text('Dosyayı Taşı...'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'rename',
                child: Row(
                  children: [
                    Icon(Icons.edit_rounded, size: 18),
                    SizedBox(width: 8),
                    Text('Yeniden Adlandır...'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'info',
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded, size: 18),
                    SizedBox(width: 8),
                    Text('Belge Bilgileri'),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 6),
          Container(height: 18, width: 1, color: borderColor),
          const SizedBox(width: 6),

          // Close active tab
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 18),
            tooltip: 'Aktif Belgeyi Kapat ($_modKey + W)',
            onPressed: _closeDocument,
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopAnnotationTools(bool isDark, Color borderColor) {
    final activeTab = _activeTab;
    if (activeTab == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final primaryColor = theme.colorScheme.primary;

    Widget buildToolBtn({
      required IconData icon,
      required String tooltip,
      required bool isSelected,
      required VoidCallback onTap,
      Color? activeColor,
    }) {
      final color = activeColor ?? primaryColor;
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: isDark ? 0.25 : 0.15)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: isSelected
              ? Border.all(
                  color: color.withValues(alpha: 0.6),
                  width: 1.2,
                )
              : null,
        ),
        child: IconButton(
          icon: Icon(
            icon,
            size: 18,
            color: isSelected
                ? color
                : (isDark ? Colors.grey.shade400 : Colors.grey.shade600),
          ),
          tooltip: tooltip,
          onPressed: onTap,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.all(6),
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        ),
      );
    }

    final isHighlighter = _activeAnnotationTool == AnnotationTool.highlighter;
    final isPen = _activeAnnotationTool == AnnotationTool.pen;
    final isEraser = _activeAnnotationTool == AnnotationTool.eraser;

    final highlighterColors = [
      const Color(0xFFFACC15), // Neon Yellow
      const Color(0xFF4ADE80), // Pastel Green
      const Color(0xFF60A5FA), // Soft Blue
      const Color(0xFFF472B6), // Bright Pink
      const Color(0xFFFB923C), // Orange
    ];

    final penColors = [
      const Color(0xFF2563EB), // Blue
      const Color(0xFFDC2626), // Red
      const Color(0xFF1E293B), // Dark Slate / Black
      const Color(0xFF16A34A), // Green
      const Color(0xFF9333EA), // Purple
    ];

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Navigation / Browse tool
        buildToolBtn(
          icon: Icons.near_me_rounded,
          tooltip: 'Gezinme / Seçim Modu',
          isSelected: _activeAnnotationTool == AnnotationTool.none,
          onTap: () => setState(() => _activeAnnotationTool = AnnotationTool.none),
        ),
        // Highlighter tool
        buildToolBtn(
          icon: Icons.border_color_rounded,
          tooltip: 'Vurgulayıcı Kalem',
          isSelected: isHighlighter,
          activeColor: const Color(0xFFEAB308),
          onTap: () {
            setState(() {
              _activeAnnotationTool = isHighlighter
                  ? AnnotationTool.none
                  : AnnotationTool.highlighter;
            });
          },
        ),
        // Pen tool
        buildToolBtn(
          icon: Icons.edit_rounded,
          tooltip: 'Kalemle Not Al / Çiz',
          isSelected: isPen,
          activeColor: const Color(0xFF2563EB),
          onTap: () {
            setState(() {
              _activeAnnotationTool =
                  isPen ? AnnotationTool.none : AnnotationTool.pen;
            });
          },
        ),
        // Eraser tool
        buildToolBtn(
          icon: Icons.auto_fix_normal_rounded,
          tooltip: 'Silgi (Çizime dokunarak sil)',
          isSelected: isEraser,
          activeColor: Colors.deepOrangeAccent,
          onTap: () {
            setState(() {
              _activeAnnotationTool =
                  isEraser ? AnnotationTool.none : AnnotationTool.eraser;
            });
          },
        ),
        // Signature tool
        buildToolBtn(
          icon: Icons.draw_rounded,
          tooltip: 'Belgeyi İmzala',
          isSelected: _pendingSignatureStrokes != null,
          activeColor: const Color(0xFF7C3AED),
          onTap: _startSignatureFlow,
        ),

        // Color picker chips when Highlighter or Pen is active
        if (isHighlighter || isPen) ...[
          const SizedBox(width: 4),
          Container(height: 16, width: 1, color: borderColor),
          const SizedBox(width: 6),
          ...((isHighlighter ? highlighterColors : penColors).map((color) {
            final isColorSelected = isHighlighter
                ? _selectedHighlighterColor.toARGB32() == color.toARGB32()
                : _selectedPenColor.toARGB32() == color.toARGB32();
            return InkWell(
              onTap: () {
                setState(() {
                  if (isHighlighter) {
                    _selectedHighlighterColor = color;
                  } else {
                    _selectedPenColor = color;
                  }
                });
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: 16,
                height: 16,
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isColorSelected
                        ? (isDark ? Colors.white : Colors.black)
                        : (isDark ? Colors.white24 : Colors.black12),
                    width: isColorSelected ? 2.2 : 1,
                  ),
                ),
              ),
            );
          })),
          const SizedBox(width: 4),
          // Stroke Width selection
          PopupMenuButton<double>(
            tooltip: 'Kalem Kalınlığı',
            icon: const Icon(Icons.line_weight_rounded, size: 17),
            padding: EdgeInsets.zero,
            splashRadius: 16,
            itemBuilder: (context) => isHighlighter
                ? [
                    const PopupMenuItem(
                        value: 16.0, child: Text('İnce Vurgu (16px)')),
                    const PopupMenuItem(
                        value: 24.0, child: Text('Normal Vurgu (24px)')),
                    const PopupMenuItem(
                        value: 36.0, child: Text('Geniş Vurgu (36px)')),
                  ]
                : [
                    const PopupMenuItem(
                        value: 1.5, child: Text('İnce Kalem (1.5px)')),
                    const PopupMenuItem(
                        value: 3.0, child: Text('Normal Kalem (3px)')),
                    const PopupMenuItem(
                        value: 5.5, child: Text('Kalın Kalem (5.5px)')),
                  ],
            onSelected: (width) {
              setState(() {
                if (isHighlighter) {
                  _highlighterWidth = width;
                } else {
                  _penWidth = width;
                }
              });
            },
          ),
        ],

        // Undo button
        if (activeTab.undoHistory.isNotEmpty) ...[
          const SizedBox(width: 2),
          IconButton(
            icon: const Icon(Icons.undo_rounded, size: 17),
            tooltip: 'Son Çizimi Geri Al',
            onPressed: () => _undoAnnotation(activeTab),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(4),
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
        ],

        // Clear Page button
        if (activeTab.annotations.containsKey(_currentPage) &&
            (activeTab.annotations[_currentPage]?.isNotEmpty ?? false)) ...[
          IconButton(
            icon: const Icon(Icons.delete_sweep_rounded, size: 17),
            tooltip: 'Bu Sayfadaki Çizimleri Temizle',
            onPressed: () =>
                _confirmClearPageAnnotations(activeTab, _currentPage),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(4),
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            color: Colors.redAccent,
          ),
        ],
      ],
    );
  }

  PreferredSizeWidget _buildDesktopAppBar(
    BuildContext context,
    bool isDark,
    Color surfaceColor,
    Color borderColor,
  ) {
    if (_tabs.isEmpty) {
      return AppBar(
        toolbarHeight: 56,
        backgroundColor: surfaceColor,
        shape: Border(bottom: BorderSide(color: borderColor, width: 1)),
        titleSpacing: 16,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.asset(
                'assets/icons/folio_icon_128.png',
                width: 24,
                height: 24,
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(width: 8),
            const Text(
              'Folio',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ],
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () => _showPdfToolsSheet(context),
            icon: const Icon(Icons.auto_awesome_rounded, size: 17),
            label: Text(S.t('PDF Araçları', 'PDF Tools')),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonalIcon(
            onPressed: _isLoading ? null : _pickAndOpenFile,
            icon: const Icon(Icons.file_open_rounded, size: 18),
            label: Text(S.t('Dosya Aç', 'Open File')),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: S.t('Ayarlar ve Hakkında', 'Settings & About'),
            onPressed: _openSettingsScreen,
          ),
          const SizedBox(width: 10),
        ],
      );
    }

    return PreferredSize(
      preferredSize: const Size.fromHeight(90),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildTabBar(isDark, surfaceColor, borderColor),
          _buildDesktopToolbar(isDark, surfaceColor, borderColor),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildMobileAppBar(
    BuildContext context,
    bool isDark,
    Color surfaceColor,
    Color borderColor,
  ) {
    if (_tabs.isEmpty) {
      return AppBar(
        toolbarHeight: 56,
        backgroundColor: surfaceColor,
        elevation: 0,
        shape: Border(bottom: BorderSide(color: borderColor, width: 1)),
        titleSpacing: 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.asset(
                'assets/icons/folio_icon_128.png',
                width: 24,
                height: 24,
                fit: BoxFit.contain,
              ),
            ),
            const SizedBox(width: 8),
            const Text(
              'Folio',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.auto_awesome_rounded, size: 22),
            tooltip: S.t('PDF Araçları', 'PDF Tools'),
            onPressed: () => _showPdfToolsSheet(context),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined, size: 22),
            tooltip: S.t('Ayarlar ve Hakkında', 'Settings & About'),
            onPressed: _openSettingsScreen,
          ),
          const SizedBox(width: 6),
        ],
      );
    }

    final activeTab = _activeTab;
    return AppBar(
      toolbarHeight: 56,
      backgroundColor: surfaceColor,
      elevation: 0,
      shape: Border(bottom: BorderSide(color: borderColor, width: 1)),
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded),
        tooltip: 'Belgeyi Kapat',
        onPressed: _closeDocument,
      ),
      titleSpacing: 0,
      title: Text(
        activeTab?.fileName ?? '',
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        overflow: TextOverflow.ellipsis,
      ),
      bottom: _tabs.length > 1
          ? PreferredSize(
              preferredSize: const Size.fromHeight(36),
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: _tabs.length,
                  itemBuilder: (context, index) {
                    final tab = _tabs[index];
                    final isActive = index == _activeTabIndex;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          tab.fileName,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                        selected: isActive,
                        onSelected: (_) => setState(() => _activeTabIndex = index),
                      ),
                    );
                  },
                ),
              ),
            )
          : null,
      actions: [
        IconButton(
          icon: const Icon(Icons.search_rounded, size: 21),
          tooltip: 'Belgede Ara',
          onPressed: _toggleSearch,
        ),
        IconButton(
          icon: Icon(
            _activeAnnotationTool == AnnotationTool.none
                ? Icons.edit_note_rounded
                : (_activeAnnotationTool == AnnotationTool.highlighter
                    ? Icons.border_color_rounded
                    : Icons.edit_rounded),
            size: 21,
            color: _activeAnnotationTool != AnnotationTool.none
                ? Theme.of(context).colorScheme.primary
                : null,
          ),
          tooltip: 'Vurgulayıcı & Kalem',
          onPressed: () => _showMobileAnnotationBottomSheet(context, activeTab),
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert_rounded),
          onSelected: (value) {
            switch (value) {
              case 'save':
                _saveActiveDocument();
                break;
              case 'save_as':
                _saveActiveDocumentAs();
                break;
              case 'share':
                _shareActiveDocument();
                break;
              case 'page_jump':
                _showPageJumpDialog();
                break;
              case 'thumbnails':
                _showThumbnailsBottomSheet(context);
                break;
              case 'rotate_page_cw':
                _rotateSinglePage(_currentPage, 90);
                break;
              case 'rotate_cw':
                _rotateActiveDocumentCW();
                break;
              case 'night_mode':
                _toggleNightMode();
                break;
              case 'sign':
                _startSignatureFlow();
                break;
              case 'pdf_tools':
                _showPdfToolsSheet(context);
                break;
              case 'rename':
                _renameActiveDocument();
                break;
              case 'info':
                _showDocumentInfo();
                break;
              case 'close':
                _closeDocument();
                break;
            }
          },
          itemBuilder: (context) => [
            // GRUP 1: Dosya ve Dışa Aktarma
            PopupMenuItem(
              value: 'save',
              child: Row(
                children: [
                  const Icon(Icons.save_rounded, size: 18, color: Color(0xFF2563EB)),
                  const SizedBox(width: 10),
                  Text(S.t('Kaydet', 'Save')),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'save_as',
              child: Row(
                children: [
                  const Icon(Icons.save_alt_rounded, size: 18),
                  const SizedBox(width: 10),
                  Text(S.t('Farklı Kaydet...', 'Save As...')),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'share',
              child: Row(
                children: [
                  const Icon(Icons.share_rounded, size: 18),
                  const SizedBox(width: 10),
                  Text(S.t('Paylaş...', 'Share...')),
                ],
              ),
            ),
            const PopupMenuDivider(),

            // GRUP 2: Okuma ve Görünüm
            if (_totalPages > 0) ...[
              PopupMenuItem(
                value: 'page_jump',
                child: Row(
                  children: [
                    const Icon(Icons.directions_rounded, size: 18),
                    const SizedBox(width: 10),
                    Text(S.t(
                      'Sayfaya Git ($_currentPage / $_totalPages)',
                      'Go to Page ($_currentPage / $_totalPages)',
                    )),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'thumbnails',
                child: Row(
                  children: [
                    const Icon(Icons.grid_view_rounded, size: 18),
                    const SizedBox(width: 10),
                    Text(S.t('Sayfa Önizlemeleri', 'Page Thumbnails')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'rotate_page_cw',
                child: Row(
                  children: [
                    const Icon(Icons.rotate_90_degrees_cw_rounded, size: 18),
                    const SizedBox(width: 10),
                    Text(S.t('Bu Sayfayı 90° Döndür', 'Rotate This Page 90°')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'rotate_cw',
                child: Row(
                  children: [
                    const Icon(Icons.rotate_right_rounded, size: 18),
                    const SizedBox(width: 10),
                    Text(S.t('Tüm Belgeyi 90° Döndür', 'Rotate All Pages 90°')),
                  ],
                ),
              ),
            ],
            PopupMenuItem(
              value: 'night_mode',
              child: Row(
                children: [
                  Icon(
                    _nightMode ? Icons.wb_sunny_rounded : Icons.nightlight_round,
                    size: 18,
                    color: _nightMode ? Colors.amber : null,
                  ),
                  const SizedBox(width: 10),
                  Text(_nightMode
                      ? S.t('Gece Modunu Kapat', 'Disable Night Mode')
                      : S.t('Gece Okuma Modu', 'Night Reading Mode')),
                ],
              ),
            ),
            const PopupMenuDivider(),

            // GRUP 3: Araçlar ve İşlemler
            PopupMenuItem(
              value: 'sign',
              child: Row(
                children: [
                  const Icon(
                    Icons.draw_rounded,
                    size: 18,
                    color: Color(0xFF7C3AED),
                  ),
                  const SizedBox(width: 10),
                  Text(S.t('Belgeyi İmzala...', 'Sign Document...')),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'pdf_tools',
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Text(S.t('PDF Araçları...', 'PDF Tools...')),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'rename',
              child: Row(
                children: [
                  const Icon(Icons.edit_rounded, size: 18),
                  const SizedBox(width: 10),
                  Text(S.t('Yeniden Adlandır...', 'Rename...')),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'info',
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 18),
                  const SizedBox(width: 10),
                  Text(S.t('Belge Bilgileri', 'Document Info')),
                ],
              ),
            ),
            const PopupMenuDivider(),

            PopupMenuItem(
              value: 'close',
              child: Row(
                children: [
                  const Icon(Icons.close_rounded, size: 18, color: Colors.redAccent),
                  const SizedBox(width: 10),
                  Text(
                    S.t('Belgeyi Kapat', 'Close Document'),
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildEmptyView(bool isDark) {
    final cardColor = isDark
        ? const Color(0xFF1B1D22)
        : const Color(0xFFFFFFFF);
    final borderColor = isDark
        ? const Color(0xFF2E323B)
        : const Color(0xFFE2E8F0);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: borderColor, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.05),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF2563EB)
                              .withValues(alpha: isDark ? 0.35 : 0.2),
                          blurRadius: 28,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Image.asset(
                        'assets/icons/folio_icon_256.png',
                        width: 92,
                        height: 92,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Folio',
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF3B82F6).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: const Color(0xFF3B82F6)
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Text(
                          'PDF',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF3B82F6),
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _isMobile
                        ? S.t(
                            'Minimalist ve akıcı PDF okuyucu.\nGörüntülemek için bir PDF belgesi seçin.',
                            'Minimalist and fast PDF reader.\nSelect a PDF document to view.',
                          )
                        : S.t(
                            'Minimalist, akıcı ve yüksek performanslı belge okuyucu.\nGörüntülemek için bir PDF belgesi seçin veya doğrudan açın.',
                            'Minimalist, fast, and high-performance PDF reader.\nSelect a PDF document or open one directly.',
                          ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color:
                          isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 28),
                  FilledButton.icon(
                    onPressed: _pickAndOpenFile,
                    icon: const Icon(Icons.file_open_rounded, size: 20),
                    label: Text(
                      S.t('PDF Dosyası Seç', 'Select PDF File'),
                      style:
                          const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 16,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(child: Divider(color: borderColor)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          S.t('veya PDF Araçları', 'or PDF Tools'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                          ),
                        ),
                      ),
                      Expanded(child: Divider(color: borderColor)),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _buildHomeToolCard(
                          icon: Icons.document_scanner_rounded,
                          iconColor: const Color(0xFF4F46E5),
                          title: S.t('Tara', 'Scan'),
                          isDark: isDark,
                          borderColor: borderColor,
                          onTap: () => _handleToolScan(context),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildHomeToolCard(
                          icon: Icons.photo_library_rounded,
                          iconColor: const Color(0xFF0D9488),
                          title: S.t('Foto → PDF', 'Photo → PDF'),
                          isDark: isDark,
                          borderColor: borderColor,
                          onTap: () => _handleToolImageToPdf(context),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildHomeToolCard(
                          icon: Icons.call_merge_rounded,
                          iconColor: const Color(0xFFEA580C),
                          title: S.t('Birleştir', 'Merge'),
                          isDark: isDark,
                          borderColor: borderColor,
                          onTap: () => _handleToolMergePdf(context),
                        ),
                      ),
                    ],
                  ),
                  if (!_isMobile) ...[
                    const SizedBox(height: 28),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF14161A)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: borderColor),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _buildShortcutHint('$_modKey + O', S.t('Dosya Aç', 'Open File'), isDark),
                          _buildShortcutHint('$_modKey + B', S.t('Önizleme', 'Thumbnails'), isDark),
                          _buildShortcutHint(
                              '$_modKey + +/-', S.t('Yakınlaştır', 'Zoom'), isDark),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_recentDocuments.isNotEmpty)
            RecentDocumentsView(
              recentDocuments: _recentDocuments,
              onOpenFile: (path) => _checkAndOpenFile(path),
              onRemoveFile: (path) async {
                await RecentDocumentsService.removeDocument(path);
                _loadRecentDocuments();
              },
              onClearAll: () async {
                await RecentDocumentsService.clearAll();
                _loadRecentDocuments();
              },
              isDark: isDark,
            ),
        ],
      ),
    ),
  );
}

  Widget _buildHomeToolCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required bool isDark,
    required Color borderColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: isDark ? const Color(0xFF1E2024) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: iconColor.withValues(alpha: isDark ? 0.22 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 20, color: iconColor),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.white : const Color(0xFF1E293B),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildShortcutHint(String keys, String label, bool isDark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF282B32) : const Color(0xFFE2E8F0),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            keys,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
          ),
        ),
      ],
    );
  }

  Widget _buildPdfView(bool isDark) {
    final sidebarBg = isDark
        ? const Color(0xFF16181C)
        : const Color(0xFFF9FAFB);
    final borderColor = isDark
        ? const Color(0xFF272A32)
        : const Color(0xFFE5E7EB);

    return Row(
      children: [
        // Collapsible Thumbnail Sidebar (only embedded on desktop)
        if (!_isMobile)
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            width: _isSidebarVisible ? 220 : 0,
            child: ClipRect(
              child: OverflowBox(
                minWidth: 220,
                maxWidth: 220,
                alignment: Alignment.topLeft,
                child: Container(
                  width: 220,
                  decoration: BoxDecoration(
                    color: sidebarBg,
                    border: Border(right: BorderSide(color: borderColor)),
                  ),
                  child: _buildThumbnailPanel(isDark, borderColor),
                ),
              ),
            ),
          ),

        // Main PDF Canvas with Multi-Document Tabs
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Container(
                width: double.infinity,
                height: double.infinity,
                color: isDark
                    ? const Color(0xFF0F1012)
                    : const Color(0xFFE5E7EB),
                child: IndexedStack(
                  index: _activeTabIndex >= 0 ? _activeTabIndex : 0,
                  children: _tabs
                      .map((tab) => _buildPdfViewerForTab(tab, isDark))
                      .toList(),
                ),
              ),
              if (_isSearchVisible)
                Positioned(
                  top: 12,
                  right: _isMobile ? 12 : 24,
                  left: _isMobile ? 12 : null,
                  child: _buildSearchBar(isDark, borderColor),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSearchBar(bool isDark, Color borderColor) {
    final searcher = _activeTab?.textSearcher;
    final matchCount = searcher?.matches.length ?? 0;
    final currentIndex = searcher?.currentIndex;
    final isSearching = searcher?.isSearching ?? false;

    String matchText = '';
    if (_searchController.text.trim().isNotEmpty) {
      if (isSearching) {
        matchText = 'Aranıyor...';
      } else if (matchCount == 0) {
        matchText = '0 sonuç';
      } else {
        matchText = '${(currentIndex ?? 0) + 1} / $matchCount';
      }
    }

    final cardBg = isDark ? const Color(0xFF1E2128) : Colors.white;

    return Material(
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: isDark ? 0.6 : 0.25),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: BoxConstraints(
          maxWidth: _isMobile ? double.infinity : 380,
          minWidth: 260,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_rounded, size: 20, color: Colors.blueAccent),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _searchController,
                focusNode: _searchFocusNode,
                autofocus: true,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'Belgede ara...',
                  hintStyle: TextStyle(fontSize: 13),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 8),
                  border: InputBorder.none,
                ),
                onChanged: _onSearchChanged,
                onSubmitted: (_) {
                  if (HardwareKeyboard.instance.isShiftPressed) {
                    _searchPrev();
                  } else {
                    _searchNext();
                  }
                },
              ),
            ),
            if (matchText.isNotEmpty) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF2C3038) : const Color(0xFFF1F3F5),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  matchText,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: matchCount > 0
                        ? (isDark ? Colors.lightBlueAccent : Colors.blue.shade700)
                        : Colors.grey,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
              tooltip: 'Önceki (Shift+Enter)',
              onPressed: matchCount > 0 ? _searchPrev : null,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            ),
            IconButton(
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
              tooltip: 'Sonraki (Enter)',
              onPressed: matchCount > 0 ? _searchNext : null,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 18),
              tooltip: 'Kapat (Esc)',
              onPressed: _closeSearch,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPdfViewerForTab(PdfTab tab, bool isDark) {
    tab.documentRef ??= PdfDocumentRefFile(
      tab.filePath,
      passwordProvider: () => _promptDocumentPassword(tab),
      firstAttemptByEmptyPassword: true,
      useProgressiveLoading: true,
    );

    return PdfViewer(
      tab.documentRef!,
      key: ValueKey(tab.id),
      controller: tab.controller,
      initialPageNumber: tab.currentPage > 0 ? tab.currentPage : 1,
      params: PdfViewerParams(
        panEnabled: _activeAnnotationTool == AnnotationTool.none,
        scrollPhysics: _activeAnnotationTool == AnnotationTool.none
            ? null
            : const NeverScrollableScrollPhysics(),
        pagePaintCallbacks: [
          (canvas, pageRect, page) {
            if (_nightMode && !tab.isScanned) {
              canvas.drawRect(
                pageRect,
                Paint()
                  ..blendMode = BlendMode.difference
                  ..color = const Color(0xFFE2E2E2),
              );
            }
            tab.textSearcher?.pageTextMatchPaintCallback(canvas, pageRect, page);
          },
        ],
        pageOverlaysBuilder: (context, rectExternal, page) => [
          PdfPageAnnotationOverlay(
            pageNumber: page.pageNumber,
            pageSize: Size(rectExternal.width, rectExternal.height),
            strokes: tab.annotations[page.pageNumber] ?? [],
            activeTool: _activeAnnotationTool,
            selectedColor: _activeAnnotationTool == AnnotationTool.highlighter
                ? _selectedHighlighterColor
                : _selectedPenColor,
            strokeWidth: _activeAnnotationTool == AnnotationTool.highlighter
                ? _highlighterWidth
                : _penWidth,
            onStrokeAdded: (stroke) =>
                _onStrokeAdded(tab, page.pageNumber, stroke),
            onErase: (localPos) => _onEraseAtPoint(
              tab,
              page.pageNumber,
              localPos,
              Size(rectExternal.width, rectExternal.height),
            ),
          ),
          if (_pendingSignatureStrokes != null &&
              (_signatureTargetPage == page.pageNumber || _signatureTargetPage == null))
            MovableSignatureOverlay(
              strokes: _pendingSignatureStrokes!,
              pageSize: Size(rectExternal.width, rectExternal.height),
              onCancel: () {
                setState(() {
                  _pendingSignatureStrokes = null;
                  _signatureTargetPage = null;
                });
              },
              onConfirm: (pos, size) => _applySignatureToPage(
                tab,
                page.pageNumber,
                pos,
                size,
                Size(rectExternal.width, rectExternal.height),
              ),
            ),
        ],
        backgroundColor: isDark
            ? const Color(0xFF0F1012)
            : const Color(0xFFE5E7EB),
        pageDropShadow: BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.6 : 0.2),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
        margin: 16,
        viewerOverlayBuilder: (context, size, handleLinkTap) => [
          PdfViewerScrollThumb(
            controller: tab.controller,
            orientation: ScrollbarOrientation.right,
            thumbSize: const Size(32, 48),
            margin: 6,
            thumbBuilder: (context, thumbSize, pageNumber, controller) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              return Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF2E333D).withValues(alpha: 0.92)
                      : const Color(0xFF1E293B).withValues(alpha: 0.88),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.3),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Center(
                  child: Text(
                    '${pageNumber ?? 1}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              );
            },
          ),
          PdfViewerScrollThumb(
            controller: tab.controller,
            orientation: ScrollbarOrientation.bottom,
            thumbSize: const Size(48, 8),
            margin: 4,
            thumbBuilder: (context, thumbSize, pageNumber, controller) {
              final isDark = Theme.of(context).brightness == Brightness.dark;
              return Container(
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF3B404D).withValues(alpha: 0.6)
                      : const Color(0xFF64748B).withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(4),
                ),
              );
            },
          ),
        ],
        errorBannerBuilder: (context, error, stackTrace, documentRef) {
          String errorTitle = S.t('PDF Açılamadı', 'Could Not Open PDF');
          String errorMessage = S.t(
            'Belge açılırken bir sorun oluştu.\nLütfen dosyanın bozuk olmadığından emin olun.',
            'An error occurred while opening the document.\nPlease make sure the file is not corrupted.',
          );
          IconData errorIcon = Icons.error_outline_rounded;

          if (error is PdfPasswordException) {
            errorTitle = S.t('Şifre Gerekli', 'Password Required');
            errorMessage = S.t(
              'Bu belge şifre korumalıdır.\nBelgeyi görüntülemek için geçerli şifreyi girmeniz gerekir.',
              'This document is password protected.\nEnter the valid password to view it.',
            );
            errorIcon = Icons.lock_outline_rounded;
          } else if (error is PathNotFoundException ||
              error is FileSystemException ||
              !File(tab.filePath).existsSync()) {
            errorTitle = S.t('Dosya Bulunamadı', 'File Not Found');
            errorMessage = S.t(
              'Seçilen dosya bulunamadı veya taşınmış olabilir.\nLütfen dosyanın cihazınızda var olduğunu kontrol edin.',
              'The selected file could not be found or may have been moved.\nPlease check that the file exists on your device.',
            );
            errorIcon = Icons.folder_off_outlined;
          }

          return Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 460),
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E2024) : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: Colors.redAccent.withValues(alpha: 0.3),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    errorIcon,
                    color: Colors.redAccent,
                    size: 52,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    errorTitle,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    errorMessage,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton(
                        onPressed: () => _closeTab(_tabs.indexOf(tab)),
                        child: const Text('Kapat'),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: _pickAndOpenFile,
                        icon: const Icon(Icons.file_open_rounded, size: 18),
                        label: const Text('Başka Dosya Seç'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
        loadingBannerBuilder: (context, bytesDownloaded, totalBytes) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 32,
                  height: 32,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(height: 12),
                Text(
                  'Belge yükleniyor...',
                  style: TextStyle(
                    fontSize: 13,
                    color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 14),
                TextButton.icon(
                  onPressed: () => _closeTab(_tabs.indexOf(tab)),
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('İptal'),
                ),
              ],
            ),
          );
        },
        onViewerReady: (document, controller) {
          _passwordAttemptCount = 0;
          tab.document = document;
          tab.totalPages = document.pages.length;

          // Add to recent documents only when document is confirmed valid and open
          RecentDocumentsService.addDocument(tab.filePath).then((_) {
            if (mounted) _loadRecentDocuments();
          });

          if (tab.textSearcher == null) {
            tab.textSearcher = PdfTextSearcher(controller);
            tab.textSearcher!.addListener(() {
              if (mounted && _activeTab == tab) {
                setState(() {});
              }
            });
            if (_isSearchVisible && _searchController.text.trim().isNotEmpty) {
              tab.textSearcher!.startTextSearch(_searchController.text.trim());
            }
          }
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !controller.isReady) return;
            try {
              if (controller.viewSize.width > 50 && controller.viewSize.height > 50) {
                int widestPage = 1;
                double maxWidth = 0;
                for (final p in document.pages) {
                  if (p.width > maxWidth) {
                    maxWidth = p.width;
                    widestPage = p.pageNumber;
                  }
                }
                final matrix = controller.calcMatrixFitWidthForPage(pageNumber: widestPage);
                if (matrix != null) {
                  controller.value = matrix;
                  if (tab.currentPage != widestPage && tab.currentPage > 1) {
                    controller.goToPage(pageNumber: tab.currentPage);
                  }
                }
              }
            } catch (_) {}
            setState(() {
              tab.zoomRatio = controller.currentZoom;
            });
          });
        },
        onPageChanged: (pageNumber) {
          if (pageNumber != null && pageNumber != tab.currentPage) {
            setState(() {
              tab.currentPage = pageNumber;
            });
            if (tab == _activeTab) {
              _scrollToThumbnail(pageNumber);
            }
          }
        },
      ),
    );
  }

  Widget _buildThumbnailPanel(bool isDark, Color borderColor) {
    if (_document == null || _totalPages == 0) {
      return const Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );
    }

    return Column(
      children: [
        // Sidebar Header
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
          child: Row(
            children: [
              const Icon(Icons.grid_view_rounded, size: 16),
              const SizedBox(width: 8),
              const Text(
                'Sayfalar',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF262930)
                      : const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$_totalPages',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: borderColor),

        // Thumbnail List
        Expanded(
          child: ListView.builder(
            controller: _thumbnailScrollController,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            itemCount: _totalPages,
            itemBuilder: (context, index) {
              final pageNumber = index + 1;
              final isSelected = pageNumber == _currentPage;

              return InkWell(
                onTap: () {
                  _pdfController?.goToPage(pageNumber: pageNumber);
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? (isDark
                            ? const Color(0xFF1E3A8A).withValues(alpha: 0.3)
                            : const Color(0xFFDBEAFE))
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isSelected
                          ? Theme.of(context).colorScheme.primary
                          : borderColor,
                      width: isSelected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          color: Colors.white,
                          child: SizedBox(
                            height: 140,
                            child: PdfPageView(
                              key: ValueKey(
                                'sidebar_thumb_${pageNumber}_${_activeTab?.pageRotations[pageNumber] ?? 0}_${_activeTab?.rotationDegrees ?? 0}',
                              ),
                              document: _document,
                              pageNumber: pageNumber,
                              maximumDpi: 100,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const SizedBox(width: 22),
                          Text(
                            '$pageNumber',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: isSelected
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                            ),
                          ),
                          Tooltip(
                            message: 'Sayfayı 90° Sağa Döndür',
                            child: InkWell(
                              onTap: () => _rotateSinglePage(pageNumber, 90),
                              borderRadius: BorderRadius.circular(4),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.rotate_right_rounded,
                                  size: 16,
                                  color: isDark
                                      ? Colors.grey.shade400
                                      : Colors.grey.shade700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

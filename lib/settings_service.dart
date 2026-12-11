import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_localizations.dart';
import 'recent_documents.dart';
import 'signature_service.dart';

class AppMetadata {
  static const String appName = 'Folio';
  static const String appVersion = '1.2.0';
  static const String appBuildNumber = '8';
  static String get fullVersion => S.t(
        '$appVersion (Yapı $appBuildNumber)',
        '$appVersion (Build $appBuildNumber)',
      );
  static const String developerName = 'MozDev';
  static const String contactEmail = 'foliopdfreader@gmail.com';
  static const String privacyPolicyUrl =
      'https://mozdemir90.github.io/folio/privacy.html';
  static const String termsOfServiceUrl =
      'https://mozdemir90.github.io/folio/terms.html';
  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.mozdev.folio';
  static const String githubUrl = 'https://github.com/mozdemir90/folio';
}

class AppSettings {
  final ThemeMode themeMode;
  final bool defaultNightReadingMode;
  final AppLanguage language;

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.defaultNightReadingMode = false,
    this.language = AppLanguage.system,
  });

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? defaultNightReadingMode,
    AppLanguage? language,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      defaultNightReadingMode:
          defaultNightReadingMode ?? this.defaultNightReadingMode,
      language: language ?? this.language,
    );
  }

  Map<String, dynamic> toJson() => {
        'themeMode': themeMode.name,
        'defaultNightReadingMode': defaultNightReadingMode,
        'language': language.name,
      };

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final modeStr = json['themeMode'] as String? ?? 'system';
    final mode = ThemeMode.values.firstWhere(
      (m) => m.name == modeStr,
      orElse: () => ThemeMode.system,
    );
    final langStr = json['language'] as String? ?? 'system';
    final lang = AppLanguage.values.firstWhere(
      (l) => l.name == langStr,
      orElse: () => AppLanguage.system,
    );
    return AppSettings(
      themeMode: mode,
      defaultNightReadingMode:
          json['defaultNightReadingMode'] as bool? ?? false,
      language: lang,
    );
  }
}

class SettingsStorageService {
  static Future<File> _getSettingsFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final targetDir = Directory('${dir.path}/Folio');
      if (!await targetDir.exists()) {
        await targetDir.create(recursive: true);
      }
      return File('${targetDir.path}/app_settings.json');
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
      return File('${baseDir.path}/app_settings.json');
    }
  }

  static Future<AppSettings> loadSettings() async {
    try {
      final file = await _getSettingsFile();
      if (!await file.exists()) return const AppSettings();
      final content = await file.readAsString();
      if (content.trim().isEmpty) return const AppSettings();
      final decoded = jsonDecode(content) as Map<String, dynamic>;
      return AppSettings.fromJson(decoded);
    } catch (_) {
      return const AppSettings();
    }
  }

  static Future<void> saveSettings(AppSettings settings) async {
    try {
      final file = await _getSettingsFile();
      await file.writeAsString(jsonEncode(settings.toJson()));
    } catch (_) {}
  }
}

class FolioSettingsScreen extends StatefulWidget {
  final AppSettings currentSettings;
  final ValueChanged<AppSettings> onSettingsChanged;
  final int recentDocumentsCount;
  final VoidCallback onRecentsCleared;

  const FolioSettingsScreen({
    super.key,
    required this.currentSettings,
    required this.onSettingsChanged,
    required this.recentDocumentsCount,
    required this.onRecentsCleared,
  });

  @override
  State<FolioSettingsScreen> createState() => _FolioSettingsScreenState();
}

class _FolioSettingsScreenState extends State<FolioSettingsScreen> {
  late AppSettings _settings;
  bool _hasSavedSignature = false;
  late int _recentCount;

  @override
  void initState() {
    super.initState();
    _settings = widget.currentSettings;
    _recentCount = widget.recentDocumentsCount;
    _checkSignatureStatus();
  }

  Future<void> _checkSignatureStatus() async {
    final exists = await SignatureStorageService.hasSavedSignature();
    if (mounted) {
      setState(() => _hasSavedSignature = exists);
    }
  }

  void _updateSettings(AppSettings updated) {
    S.setLanguage(updated.language);
    setState(() => _settings = updated);
    widget.onSettingsChanged(updated);
    SettingsStorageService.saveSettings(updated);
  }

  void _showSnack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Future<void> _openExternalUrl(String url) async {
    try {
      final uri = Uri.parse(url);
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await Clipboard.setData(ClipboardData(text: url));
        _showSnack(S.t(
          'Bağlantı panoya kopyalandı: $url',
          'Link copied to clipboard: $url',
        ));
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url));
      _showSnack(S.t(
        'Bağlantı panoya kopyalandı: $url',
        'Link copied to clipboard: $url',
      ));
    }
  }

  Future<void> _sendFeedbackEmail() async {
    final platformName = Platform.operatingSystem;
    final subject = Uri.encodeComponent(
      'Folio Feedback (v${AppMetadata.appVersion}+${AppMetadata.appBuildNumber} - $platformName)',
    );
    final mailUri = Uri.parse(
      'mailto:${AppMetadata.contactEmail}?subject=$subject',
    );
    try {
      final launched = await launchUrl(mailUri);
      if (!launched) {
        await Clipboard.setData(
          const ClipboardData(text: AppMetadata.contactEmail),
        );
        _showSnack(S.t(
          'E-posta uygulaması bulunamadı. Adres panoya kopyalandı: ${AppMetadata.contactEmail}',
          'No email app found. Address copied to clipboard: ${AppMetadata.contactEmail}',
        ));
      }
    } catch (_) {
      await Clipboard.setData(
        const ClipboardData(text: AppMetadata.contactEmail),
      );
      _showSnack(S.t(
        'E-posta adresi panoya kopyalandı: ${AppMetadata.contactEmail}',
        'Email address copied to clipboard: ${AppMetadata.contactEmail}',
      ));
    }
  }

  Future<void> _confirmClearSignature() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(S.t('Kayıtlı İmzayı Sil', 'Delete Saved Signature')),
        content: Text(S.t(
          'Cihazınızda kayıtlı olan imzanız kalıcı olarak silinecek. Devam etmek istiyor musunuz?',
          'Your saved signature on this device will be permanently deleted. Do you want to continue?',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.t('Vazgeç', 'Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.t('Sil', 'Delete')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await SignatureStorageService.clearSavedSignature();
      if (mounted) {
        setState(() => _hasSavedSignature = false);
        _showSnack(S.t(
          'Kayıtlı imza cihazdan silindi.',
          'Saved signature deleted from device.',
        ));
      }
    }
  }

  Future<void> _confirmClearRecents() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(S.t('Son Açılanları Temizle', 'Clear Recent Documents')),
        content: Text(S.t(
          'Son açılan belgeler geçmişi temizlenecek (cihazınızdaki gerçek PDF dosyaları silinmez). Onaylıyor musunuz?',
          'The recent documents history will be cleared (your actual PDF files will not be deleted). Continue?',
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(S.t('Vazgeç', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(S.t('Temizle', 'Clear')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await RecentDocumentsService.clearAll();
      widget.onRecentsCleared();
      if (mounted) {
        setState(() => _recentCount = 0);
        _showSnack(S.t(
          'Son açılan belgeler geçmişi temizlendi.',
          'Recent documents history cleared.',
        ));
      }
    }
  }

  void _showLegalSummaryDialog({
    required String title,
    required String summary,
    required String webUrl,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(title),
        content: SingleChildScrollView(
          child: Text(
            summary,
            style: const TextStyle(fontSize: 13.5, height: 1.55),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(S.t('Kapat', 'Close')),
          ),
          FilledButton.tonalIcon(
            onPressed: () {
              Navigator.pop(ctx);
              _openExternalUrl(webUrl);
            },
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: Text(S.t('Web\'de Tam Metni Aç', 'Open Full Page')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF1B1D22) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF2E323B) : const Color(0xFFE2E8F0);
    final mutedColor = isDark ? Colors.grey.shade400 : Colors.grey.shade600;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          S.t('Ayarlar ve Hakkında', 'Settings & About'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        shape: Border(bottom: BorderSide(color: borderColor, width: 1)),
      ),
      body: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
            children: [
              // Gizlilik Güvencesi Kartı
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981)
                      .withValues(alpha: isDark ? 0.14 : 0.09),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFF10B981).withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.verified_user_rounded,
                      color: Color(0xFF10B981),
                      size: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            S.t(
                              '%100 Çevrimdışı ve Gizlilik Öncelikli',
                              '100% Offline & Privacy-First',
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            S.t(
                              'Açtığınız, taradığınız veya imzaladığınız hiçbir PDF belgesi sunuculara yüklenmez. Tüm işlemler yalnızca kendi cihazınızda gerçekleşir.',
                              'None of the PDF documents you open, scan, or sign are ever uploaded to a server. Everything stays strictly on your device.',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: mutedColor,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // BÖLÜM 1: GÖRÜNÜM, DİL VE OKUMA
              _buildSectionTitle(
                S.t('GÖRÜNÜM, DİL VE OKUMA', 'APPEARANCE, LANGUAGE & READING'),
                mutedColor,
              ),
              _buildSectionCard(
                cardColor: cardColor,
                borderColor: borderColor,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.language_rounded, size: 20),
                              const SizedBox(width: 10),
                              Text(
                                S.t('Uygulama Dili', 'App Language'),
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<AppLanguage>(
                              segments: [
                                ButtonSegment(
                                  value: AppLanguage.system,
                                  label: Text(S.t('Sistem', 'System')),
                                ),
                                const ButtonSegment(
                                  value: AppLanguage.tr,
                                  label: Text('Türkçe'),
                                ),
                                const ButtonSegment(
                                  value: AppLanguage.en,
                                  label: Text('English'),
                                ),
                              ],
                              selected: {_settings.language},
                              onSelectionChanged: (selection) {
                                _updateSettings(
                                  _settings.copyWith(language: selection.first),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: borderColor),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.palette_outlined, size: 20),
                              const SizedBox(width: 10),
                              Text(
                                S.t('Uygulama Teması', 'App Theme'),
                                style: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<ThemeMode>(
                              segments: [
                                ButtonSegment(
                                  value: ThemeMode.system,
                                  icon: const Icon(Icons.brightness_auto_rounded,
                                      size: 17),
                                  label: Text(S.t('Sistem', 'System')),
                                ),
                                ButtonSegment(
                                  value: ThemeMode.light,
                                  icon: const Icon(Icons.light_mode_rounded,
                                      size: 17),
                                  label: Text(S.t('Açık', 'Light')),
                                ),
                                ButtonSegment(
                                  value: ThemeMode.dark,
                                  icon: const Icon(Icons.dark_mode_rounded,
                                      size: 17),
                                  label: Text(S.t('Koyu', 'Dark')),
                                ),
                              ],
                              selected: {_settings.themeMode},
                              onSelectionChanged: (selection) {
                                _updateSettings(
                                  _settings.copyWith(
                                      themeMode: selection.first),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: borderColor),
                    SwitchListTile(
                      secondary: const Icon(Icons.nightlight_round, size: 20),
                      title: Text(
                        S.t(
                          'Varsayılan Gece Okuma Modu',
                          'Default Night Reading Mode',
                        ),
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w500),
                      ),
                      subtitle: Text(
                        S.t(
                          'Koyu temada belgeleri açarken göz yormayan koyu kağıt modunu etkinleştir',
                          'Automatically enable dark paper mode when opening documents in dark theme',
                        ),
                        style: TextStyle(fontSize: 12.5, color: mutedColor),
                      ),
                      value: _settings.defaultNightReadingMode,
                      onChanged: (val) {
                        _updateSettings(
                          _settings.copyWith(defaultNightReadingMode: val),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // BÖLÜM 2: YEREL VERİ YÖNETİMİ
              _buildSectionTitle(
                S.t('YEREL VERİ YÖNETİMİ', 'LOCAL DATA MANAGEMENT'),
                mutedColor,
              ),
              _buildSectionCard(
                cardColor: cardColor,
                borderColor: borderColor,
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.draw_rounded,
                          color: Color(0xFF7C3AED), size: 21),
                      title: Text(
                        S.t('Kayıtlı İmza', 'Saved Signature'),
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w500),
                      ),
                      subtitle: Text(
                        _hasSavedSignature
                            ? S.t(
                                'Cihazınızda hızlı kullanım için kayıtlı bir imza var',
                                'You have a signature saved on this device',
                              )
                            : S.t(
                                'Kayıtlı imza bulunmuyor',
                                'No saved signature',
                              ),
                        style: TextStyle(fontSize: 12.5, color: mutedColor),
                      ),
                      trailing: _hasSavedSignature
                          ? TextButton.icon(
                              onPressed: _confirmClearSignature,
                              icon: const Icon(Icons.delete_outline_rounded,
                                  size: 18, color: Colors.redAccent),
                              label: Text(
                                S.t('Sil', 'Delete'),
                                style: const TextStyle(color: Colors.redAccent),
                              ),
                            )
                          : null,
                    ),
                    Divider(height: 1, color: borderColor),
                    ListTile(
                      leading: const Icon(Icons.history_rounded, size: 21),
                      title: Text(
                        S.t(
                          'Son Açılan Belgeler Geçmişi',
                          'Recent Documents History',
                        ),
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w500),
                      ),
                      subtitle: Text(
                        _recentCount > 0
                            ? S.t(
                                '$_recentCount belge listeleniyor',
                                '$_recentCount documents listed',
                              )
                            : S.t('Geçmiş listesi boş', 'History is empty'),
                        style: TextStyle(fontSize: 12.5, color: mutedColor),
                      ),
                      trailing: _recentCount > 0
                          ? TextButton(
                              onPressed: _confirmClearRecents,
                              child: Text(S.t('Temizle', 'Clear')),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // BÖLÜM 3: İLETİŞİM VE DESTEK
              _buildSectionTitle(
                S.t('İLETİŞİM VE DESTEK', 'CONTACT & SUPPORT'),
                mutedColor,
              ),
              _buildSectionCard(
                cardColor: cardColor,
                borderColor: borderColor,
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.mail_outline_rounded,
                          color: Color(0xFF2563EB), size: 21),
                      title: Text(
                        S.t('Bize Ulaşın / Geri Bildirim', 'Contact & Feedback'),
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w500),
                      ),
                      subtitle: Text(
                        AppMetadata.contactEmail,
                        style: TextStyle(fontSize: 12.5, color: mutedColor),
                      ),
                      onTap: _sendFeedbackEmail,
                      trailing: IconButton(
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        tooltip: S.t(
                          'E-posta Adresini Kopyala',
                          'Copy Email Address',
                        ),
                        onPressed: () async {
                          await Clipboard.setData(
                            const ClipboardData(text: AppMetadata.contactEmail),
                          );
                          _showSnack(S.t(
                            'E-posta kopyalandı: ${AppMetadata.contactEmail}',
                            'Email copied: ${AppMetadata.contactEmail}',
                          ));
                        },
                      ),
                    ),
                    Divider(height: 1, color: borderColor),
                    ListTile(
                      leading: const Icon(Icons.star_outline_rounded,
                          color: Color(0xFFF59E0B), size: 22),
                      title: Text(
                        S.t('Uygulamayı Değerlendir', 'Rate the App'),
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w500),
                      ),
                      subtitle: Text(
                        S.t(
                          'Google Play üzerinden görüşlerinizi paylaşın',
                          'Share your review on Google Play',
                        ),
                        style: TextStyle(fontSize: 12.5, color: mutedColor),
                      ),
                      trailing:
                          const Icon(Icons.chevron_right_rounded, size: 20),
                      onTap: () => _openExternalUrl(AppMetadata.playStoreUrl),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // BÖLÜM 4: YASAL BİLGİLER VE HAKKINDA
              _buildSectionTitle(
                S.t('YASAL BİLGİLER VE HAKKINDA', 'LEGAL & ABOUT'),
                mutedColor,
              ),
              _buildSectionCard(
                cardColor: cardColor,
                borderColor: borderColor,
                child: Column(
                  children: [
                    ListTile(
                      leading:
                          const Icon(Icons.privacy_tip_outlined, size: 21),
                      title: Text(
                        S.t(
                          'Gizlilik Politikası ve KVKK',
                          'Privacy Policy',
                        ),
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w500),
                      ),
                      trailing:
                          const Icon(Icons.chevron_right_rounded, size: 20),
                      onTap: () => _showLegalSummaryDialog(
                        title: S.t(
                          'Gizlilik Politikası Özeti',
                          'Privacy Policy Summary',
                        ),
                        summary: S.t(
                          '• Veri Toplanmaması: Folio hiçbir kişisel bilginizi, e-postanızı, konumunuzu veya cihaz kimliğinizi toplamaz.\n\n'
                              '• Yerel İşleme: Açtığınız, taradığınız, birleştirdiğiniz veya imzaladığınız PDF dosyaları yalnızca cihazınızın belleğinde işlenir; hiçbir sunucuya gönderilmez.\n\n'
                              '• Reklam ve Takip Yok: Uygulamada üçüncü taraf reklam veya kullanıcı analiz/takip modülü bulunmamaktadır.\n\n'
                              '• Veri Sorumlusu ve İletişim: ${AppMetadata.developerName} (${AppMetadata.contactEmail})',
                          '• Zero Data Collection: Folio does not collect any personal information, email, location, or device identifiers.\n\n'
                              '• Local Processing: All PDF documents you open, scan, merge, or sign are processed strictly in your device memory and are never uploaded to any server.\n\n'
                              '• No Ads or Tracking: The app contains no third-party advertising or analytics/tracking SDKs.\n\n'
                              '• Developer & Contact: ${AppMetadata.developerName} (${AppMetadata.contactEmail})',
                        ),
                        webUrl: AppMetadata.privacyPolicyUrl,
                      ),
                    ),
                    Divider(height: 1, color: borderColor),
                    ListTile(
                      leading:
                          const Icon(Icons.description_outlined, size: 21),
                      title: Text(
                        S.t('Kullanım Koşulları', 'Terms of Service'),
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w500),
                      ),
                      trailing:
                          const Icon(Icons.chevron_right_rounded, size: 20),
                      onTap: () => _showLegalSummaryDialog(
                        title: S.t(
                          'Kullanım Koşulları Özeti',
                          'Terms of Service Summary',
                        ),
                        summary: S.t(
                          '• Lisans: Folio kişisel ve iş amaçlı PDF görüntüleme/düzenleme için kullanıma sunulmuştur.\n\n'
                              '• Belge Sorumluluğu: Uygulamada açılan veya düzenlenen tüm belgelerin mülkiyeti ve hukuki sorumluluğu tamamen kullanıcıya aittir.\n\n'
                              '• Garanti Reddi: Uygulama "olduğu gibi" sunulmaktadır; önemli belgelerinizin yedeğini saklamanız önerilir.\n\n'
                              '• İletişim: ${AppMetadata.contactEmail}',
                          '• License: Folio is provided for personal and professional offline PDF viewing and editing.\n\n'
                              '• Document Ownership: You retain full ownership and legal responsibility for all documents opened or edited in the app.\n\n'
                              '• Disclaimer: The app is provided "AS IS"; keeping backups of important documents is recommended.\n\n'
                              '• Contact: ${AppMetadata.contactEmail}',
                        ),
                        webUrl: AppMetadata.termsOfServiceUrl,
                      ),
                    ),
                    Divider(height: 1, color: borderColor),
                    ListTile(
                      leading: const Icon(Icons.code_rounded, size: 21),
                      title: Text(
                        S.t('Açık Kaynak Lisansları', 'Open Source Licenses'),
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w500),
                      ),
                      trailing:
                          const Icon(Icons.chevron_right_rounded, size: 20),
                      onTap: () {
                        showLicensePage(
                          context: context,
                          applicationName: AppMetadata.appName,
                          applicationVersion: 'v${AppMetadata.fullVersion}',
                          applicationLegalese:
                              '© 2026 ${AppMetadata.developerName}',
                          applicationIcon: Padding(
                            padding: const EdgeInsets.all(8.0),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.asset(
                                'assets/icons/folio_icon_128.png',
                                width: 48,
                                height: 48,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),

              // UYGULAMA KÜNYESİ (ALT BİLGİ)
              Center(
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset(
                        'assets/icons/folio_icon_128.png',
                        width: 48,
                        height: 48,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Folio PDF Reader',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      S.t(
                        'Sürüm ${AppMetadata.fullVersion}',
                        'Version ${AppMetadata.fullVersion}',
                      ),
                      style: TextStyle(fontSize: 12.5, color: mutedColor),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      S.t(
                        'Geliştirici: ${AppMetadata.developerName} • ${AppMetadata.contactEmail}',
                        'Developer: ${AppMetadata.developerName} • ${AppMetadata.contactEmail}',
                      ),
                      style: TextStyle(fontSize: 12, color: mutedColor),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 48),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildSectionTitle(String title, Color color) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: color,
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required Color cardColor,
    required Color borderColor,
    required Widget child,
  }) {
    return Material(
      color: cardColor,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor),
      ),
      child: child,
    );
  }
}

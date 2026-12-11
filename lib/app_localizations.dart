import 'dart:ui';

enum AppLanguage {
  system,
  tr,
  en,
}

/// Lightweight reactive localization helper for Turkish (TR) and English (EN).
class S {
  static AppLanguage _language = AppLanguage.system;

  static AppLanguage get language => _language;

  static void setLanguage(AppLanguage lang) {
    _language = lang;
  }

  /// Returns true when the active effective language is English.
  static bool get isEn {
    if (_language == AppLanguage.en) return true;
    if (_language == AppLanguage.tr) return false;
    final systemLang =
        PlatformDispatcher.instance.locale.languageCode.toLowerCase();
    return systemLang != 'tr';
  }

  /// Convenience translator: returns [en] when English is active, otherwise [tr].
  static String t(String tr, String en) => isEn ? en : tr;
}

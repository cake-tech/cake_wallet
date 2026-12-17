import "package:cake_wallet/generated/locales.dart";
import "package:devicelocale/devicelocale.dart";
import "package:flutter/widgets.dart";
import "package:intl/intl.dart";

// Flutter's Material delegates match on the language subtag, so codes like "pt_BR" must be
// split into language + country. GlobalMaterialLocalizations rejects the underscored form as
// an invalid ISO 639-1 code and crashes the app on locale switch. Empty parts (`pt_`, `_BR`)
// also fail the same check, so both parts must be non-empty before we hand back a country.
Locale localeFromLanguageCode(String code) {
  final parts = code.split("_");
  if (parts.length == 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
    return Locale(parts[0], parts[1]);
  }
  return Locale(code);
}

class LanguageService {
  static const Map<String, String> supportedLocales = {
    'en': 'English',
    'de': 'Deutsch (German)',
    'es': 'Español (Spanish)',
    'fa': 'فارسی (Persian)',
    'fr': 'Français (French)',
    // 'gn': 'Guarani (Guarani)',
    'hi': 'हिंदी (Hindi)',
    'bn': 'বাংলা (Bengali)',
    'mr': 'मराठी (Marathi)',
    'ta': 'தமிழ் (Tamil)',
    'te': 'తెలుగు (Telugu)',
    'ja': '日本 (Japanese)',
    'ko': '한국어 (Korean)',
    'nl': 'Nederlands (Dutch)',
    'pl': 'Polski (Polish)',
    'pt': 'Português (Portuguese)',
    'pt_BR': 'Português Brasileiro (Brazilian Portuguese)',
    'ru': 'Русский (Russian)',
    'uk': 'Українська (Ukrainian)',
    'zh': '简体中文 (Chinese Simplified)',
    'hr': 'Hrvatski (Croatian)',
    'it': 'Italiano (Italian)',
    'th': 'ภาษาไทย (Thai)',
    'ar': 'العربية (Arabic)',
    'tr': 'Türkçe (Turkish)',
    'my': 'မြန်မာ (Burmese)',
    'bg': 'Български (Bulgarian)',
    'cs': 'čeština (Czech)',
    'ur': 'اردو (Urdu)',
    'id': 'Bahasa Indonesia (Indonesian)',
    'yo': 'Yorùbá (Yoruba)',
    'ha': 'Hausa Najeriya (Nigeria)',
    'tl': 'Filipino (Tagalog)',
    'hy': 'Հայերեն (Armenian)',
    'vi': 'Tiếng Việt (Vietnamese)',
  };

  static const Map<String, String> localeCountryCode = {
    'en': 'usa',
    'de': 'deu',
    'es': 'esp',
    'fa': 'irn',
    'fr': 'fra',
    'gn': 'grn',
    'hi': 'ind',
    'bn': 'bgd',
    'mr': 'ind',
    'ta': 'ind',
    'te': 'ind',
    'ja': 'jpn',
    'ko': 'kor',
    'nl': 'nld',
    'pl': 'pol',
    'pt': 'prt',
    'pt_BR': 'bra',
    'ru': 'rus',
    'uk': 'ukr',
    'zh': 'chn',
    'hr': 'hrv',
    'it': 'ita',
    'th': 'tha',
    'ar': 'sau',
    'tr': 'tur',
    'my': 'mmr',
    'bg': 'bgr',
    'cs': 'czk',
    'ur': 'pak',
    'id': 'idn',
    'yo': 'nga',
    'ha': 'hau',
    'tl': 'phl',
    'hy': 'arm',
    'vi': 'vnm',
  };

  static final list = <String, String>{};

  static const defaultLocale = 'en';

  static void loadLocaleList() {
    supportedLocales.forEach((key, value) {
      if (locales.contains(key)) {
        list[key] = value;
      }
    });
  }

  static Future<String> localeDetection() async {
    try {
      final locale = Intl.canonicalizedLocale(await Devicelocale.currentLocale ?? "");
      if (list.keys.contains(locale)) {
        return locale;
      }

      final language = Intl.shortLocale(locale);
      if (list.keys.contains(language)) {
        return language;
      }

      return LanguageService.defaultLocale;
    } catch (_) {
      return LanguageService.defaultLocale;
    }
  }
}

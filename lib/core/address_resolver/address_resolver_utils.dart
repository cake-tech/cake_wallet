import 'package:cake_wallet/core/address_resolver/unstoppable/unstoppable_address_provider.dart';
import 'package:cake_wallet/core/address_validator.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/utils/print_verbose.dart';

class AddressResolverUtils {
  static Future<Map<CryptoCurrency, String>> resolveUnstoppableDomainFromText({
    required String raw,
    required List<CryptoCurrency> currencies,
  }) async {
    final domain = extractUnstoppableDomain(raw);
    if (domain.isEmpty) return {};

    final result = <CryptoCurrency, String>{};

    for (final currency in currencies) {
      final address =
          await UnstoppableAddressProvider.fetchUnstoppableDomainAddress(domain, currency.title);
      if (address.isNotEmpty) {
        result[currency] = address;
      }
    }

    return result;
  }

  static String extractUnstoppableDomain(String raw) {
// sort by length to avoid matching shorter tld instead of longer
    final domains = List<String>.from(UnstoppableAddressProvider.unstoppableDomains)
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final tld in domains) {
      final pattern = RegExp(r'([A-Za-z0-9-]+)\.' + RegExp.escape(tld), caseSensitive: false);
      for (final match in pattern.allMatches(raw)) {
        final before = match.start == 0 ? '' : raw[match.start - 1];
        final after = match.end >= raw.length ? '' : raw[match.end];
        final afterNext = match.end + 1 >= raw.length ? '' : raw[match.end + 1];
        final badBefore = before.isNotEmpty &&
            (_isNonAsciiLabelChar(before) || RegExp(r'[A-Za-z0-9_@.\-]').hasMatch(before));
        // A trailing '.' only counts as part of a longer domain when a
        // label character follows it (name.town.evil, name.town._x,
        // name.town.-x, name.town.ñ), so a sentence-ending period still
        // extracts (pay name.town. / pay name.town. Thanks).
        final badAfter = after.isNotEmpty &&
            (_isNonAsciiLabelChar(after) ||
                RegExp(r'[A-Za-z0-9_@\-]').hasMatch(after) ||
                (after == '.' &&
                    afterNext.isNotEmpty &&
                    (_isNonAsciiLabelChar(afterNext) ||
                        RegExp(r'[A-Za-z0-9_\-]').hasMatch(afterNext))));
        if (!badBefore && !badAfter) {
          return match.group(0)!.toLowerCase();
        }
      }
    }
    return '';
  }

  /// Whether [char] is a non-ASCII character that could continue a domain
  /// label, and therefore must not be treated as a boundary next to an
  /// extracted domain.
  ///
  /// Letters and digits outside ASCII can be part of an IDN label
  /// (ñame.town, name.townñ, a CJK label glued to the match), and emoji
  /// can be part of an emoji domain, so all of those stay rejected:
  /// extracting name.town from them could pay someone else. Only the
  /// concrete punctuation and spaces in [_unicodeSeparators] are allowed
  /// as boundaries, because none of them can occur inside a domain label.
  static bool _isNonAsciiLabelChar(String char) =>
      char.codeUnitAt(0) > 127 && !_unicodeSeparators.contains(char.codeUnitAt(0));

  /// Unicode punctuation/spaces that unambiguously separate a domain from
  /// surrounding text: curly quotes and guillemets, CJK sentence
  /// punctuation and brackets, dashes, ellipsis, bullet and Unicode
  /// spaces. Deliberately excluded: U+3002 and U+FF0E (IDNA treats them
  /// as '.'), U+2010 (mapped to '-'), the middle dot, zero-width
  /// characters, emoji and every non-ASCII letter or digit.
  static const Set<int> _unicodeSeparators = {
    0x00A0, // no-break space
    0x00A1, // ¡
    0x00AB, // «
    0x00BB, // »
    0x00BF, // ¿
    0x1680, // ogham space mark
    0x2000, 0x2001, 0x2002, 0x2003, 0x2004, 0x2005, 0x2006, 0x2007, 0x2008,
    0x2009, 0x200A, // en/em/thin/hair spaces
    0x2013, // – en dash
    0x2014, // — em dash
    0x2018, 0x2019, // ‘ ’
    0x201C, 0x201D, // “ ”
    0x2022, // • bullet
    0x2026, // … ellipsis
    0x202F, // narrow no-break space
    0x2039, 0x203A, // ‹ ›
    0x205F, // medium mathematical space
    0x3000, // ideographic space
    0x3001, // 、
    0x3008, 0x3009, // 〈 〉
    0x300A, 0x300B, // 《 》
    0x300C, 0x300D, // 「 」
    0x300E, 0x300F, // 『 』
    0x3010, 0x3011, // 【 】
    0xFF08, 0xFF09, // （ ）
    0xFF0C, // ，
    0xFF1A, // ：
    0xFF1B, // ；
    0xFF1F, // ？
    0xFF01, // ！
  };

  static Map<CryptoCurrency, String> extractAddressesFromText({
    required String raw,
    required List<CryptoCurrency> currencies,
    bool requireSurroundingWhitespaces = true,
  }) {
    final result = <CryptoCurrency, String>{};
    var text = raw;

    for (final currency in currencies) {
      final address = extractAddressByType(
        raw: text,
        type: currency,
        requireSurroundingWhitespaces: requireSurroundingWhitespaces,
      );

      if (address != null && address.isNotEmpty) {
        result[currency] = address;
        text = text.replaceFirst(address, '');
      }
    }

    return result;
  }

  static String? extractAddressByType({
    required String raw,
    required CryptoCurrency type,
    bool requireSurroundingWhitespaces = true,
  }) {
    var addressPattern = AddressValidator.getAddressFromStringPattern(type);
    if (addressPattern == null) {
      printV('Unknown pattern for $type');
      return null;
    }
    if (requireSurroundingWhitespaces) addressPattern = "$BEFORE_REGEX$addressPattern$AFTER_REGEX";
    final text = stripHtmlTags(raw);
    final match = RegExp(addressPattern, multiLine: true, caseSensitive: false).firstMatch(text);
    if (match == null) return null;
    return match.group(0)?.replaceAllMapped(RegExp('[^0-9a-zA-Z]|bitcoincash:|nano_|ban_'),
        (Match match) {
      String group = match.group(0)!;
      if (group.startsWith('bitcoincash:') ||
          group.startsWith('nano_') ||
          group.startsWith('ban_')) {
        return group;
      }
      return '';
    });
  }

  static bool isEmailFormat(String address) {
    final RegExp emailRegex = RegExp(
      r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
      caseSensitive: false,
    );
    return emailRegex.hasMatch(address);
  }

  static String stripHtmlTags(String value) {
    return value
        .replaceAll(RegExp(r'[\u2028\u2029]'), '\n')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .trim();
  }
}

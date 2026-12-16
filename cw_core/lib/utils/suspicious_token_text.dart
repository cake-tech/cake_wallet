import "package:cw_core/utils/homoglyph_normalizer.dart";

const _suspiciousMarkers = [
  "t.me",
  ".me",
  "telegram",
  "http",
  "https",
  ".com",
  ".org",
  ".top",
  ".live",
  ".xyz",
  "www",
  "🎁",
  "airdrop",
  "distribution",
];

final _suspiciousWordPattern = RegExp(r"\b(bot|claim|reward)\b", caseSensitive: false);

bool hasSuspiciousTokenText(String text) {
  final normalized = normalizeHomoglyphs(text.trim().toUpperCase()).toLowerCase();

  return _suspiciousMarkers.any(normalized.contains) || _suspiciousWordPattern.hasMatch(normalized);
}

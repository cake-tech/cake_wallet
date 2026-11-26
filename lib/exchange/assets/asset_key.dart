/// Canonical asset keys, shared by every provider so their listings of the same asset dedupe:
/// `ETH/native`, `ETH/0xdac1…` for a contract and `ETH/symbol:USDT` when no contract is known.
abstract final class AssetKeys {
  static const _symbolMarker = "/symbol:";

  static final _evmAddress = RegExp(r"^0x[0-9a-fA-F]{40}$");

  static String native(String tag) => "$tag/native";

  static String token(String tag, String contract) => "$tag/${normalizeContract(contract)}";

  static String symbol(String tag, String ticker) => "$tag$_symbolMarker${ticker.trim().toUpperCase()}";

  static bool isSymbol(String key) => key.contains(_symbolMarker);

  /// EVM addresses are case-insensitive and providers mix checksummed and lowercase ones, the
  /// other chains' addresses are case-sensitive
  static String normalizeContract(String contract) {
    final trimmed = contract.trim();
    return _evmAddress.hasMatch(trimmed) ? trimmed.toLowerCase() : trimmed;
  }

  /// Joins a network tag and a title for looking assets up by name
  static String titleKey(String tag, String title) => "$tag|${title.trim().toUpperCase()}";
}

import "dart:convert";

import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:flutter/foundation.dart";

class CoinGeckoNativeCoin {
  const CoinGeckoNativeCoin({required this.name, required this.imageUrl});

  final String name;
  final String imageUrl;
}

class CoinGecko {
  const CoinGecko();

  static List<Map<String, dynamic>>? _platforms;

  static Future<Map<String, dynamic>?> platformFor(int chainId) async {
    final platforms = _platforms ??=
        (await getJson(Uri.https("api.coingecko.com", "/api/v3/asset_platforms")) as List)
            .whereType<Map<String, dynamic>>()
            .toList();

    return platforms.where((platform) => platform["chain_identifier"] == chainId).firstOrNull;
  }

  Future<CoinGeckoNativeCoin?> nativeCoinFor(int chainId) async {
    try {
      final coinId = (await platformFor(chainId))?["native_coin_id"];
      if (coinId is! String || coinId.isEmpty) {
        return null;
      }

      final coin =
          await getJson(
                Uri.https("api.coingecko.com", "/api/v3/coins/$coinId", {
                  "localization": "false",
                  "tickers": "false",
                  "market_data": "false",
                  "community_data": "false",
                  "developer_data": "false",
                  "sparkline": "false",
                }),
              )
              as Map<String, dynamic>;

      final name = coin["name"];
      final image = coin["image"];
      final imageUrl = image is Map<String, dynamic> ? image["large"] : null;
      if (name is! String || imageUrl is! String || imageUrl.isEmpty) {
        return null;
      }

      return CoinGeckoNativeCoin(name: name, imageUrl: imageUrl);
    } catch (e) {
      printV("Fetching the CoinGecko native coin for chain $chainId failed: $e");
      return null;
    }
  }

  static Future<Object> getJson(Uri uri) async {
    final response = await ProxyWrapper()
        .get(clearnetUri: uri)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw Exception("${uri.host} answered ${response.statusCode}");
    }

    return await compute(jsonDecode, response.body) as Object;
  }
}

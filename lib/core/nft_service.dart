import "dart:convert";

import "package:cake_wallet/.secrets.g.dart" as secrets;
import "package:cake_wallet/entities/solana_nft_asset_model.dart";
import "package:cake_wallet/entities/wallet_nft_response.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/utils/proxy_wrapper.dart";

class NFTResponseException extends ServerResponseException with ResponseCodeException {
  const NFTResponseException(super.message, this.code);

  @override
  final int code;
}

class NFTService {
  static const _requestTimeout = Duration(seconds: 20);

  static const _domainContracts = {
    "eth": {
      "0x57f1887a8bf19b14fc0df6fd9b2acc9af147ea85", // ENS
      "0xd4416b13d2b3a9abae7acd5d6c2bbdbe25686401", // ENS Name Wrapper
      "0xd1e5b0ff1287aa9f9a268759062e4ab08b9dacbe", // Unstoppable Domains (CNS)
      "0x049aba7510f45ba5b64ea9e658e342f904db358d", // Unstoppable Domains (UNS)
    },
    "polygon": {"0xa9a6a3626993d487d2dbda3173cf58ca1a9d9e9f"}, // Unstoppable Domains
    "base": {"0xf6c1b83977de3deffc476f5048a0a84d3375d498"}, // Unstoppable Domains
  };

  Map<String, String> get _moralisHeaders => {
    "Accept": "application/json",
    "X-API-Key": secrets.moralisApiKey,
  };

  Future<WalletNFTsResponseModel> fetchEvmAssetsByPage(
    String walletAddress,
    String chainName, {
    String? cursor,
  }) async {
    final uri = Uri.https("deep-index.moralis.io", "/api/v2.2/$walletAddress/nft", {
      "chain": chainName,
      "format": "decimal",
      "media_items": "true",
      "normalizeMetadata": "true",
      "cursor": ?cursor,
    });
    final json = await _getFromMoralis(uri) as Map<String, dynamic>;

    return WalletNFTsResponseModel.fromJson(json);
  }

  Future<NFTAssetModel> fetchEvmAsset(String address, String? tokenId, String chainName) async {
    final uri = Uri.https("deep-index.moralis.io", "/api/v2.2/nft/$address/$tokenId", {
      "chain": chainName,
      "format": "decimal",
      "media_items": "true",
      "normalizeMetadata": "true",
    });
    final json = await _getFromMoralis(uri) as Map<String, dynamic>;

    return NFTAssetModel.fromJson(json);
  }

  Future<List<SolanaNFTAssetModel>> fetchSolanaAssets(
    String walletAddress,
    String chainName,
  ) async {
    final uri = Uri.https("solana-gateway.moralis.io", "/account/$chainName/$walletAddress/nft", {
      "nftMetadata": "true",
      "mediaItems": "true",
    });
    final json = await _getFromMoralis(uri) as List<dynamic>;

    return json
        .cast<Map<String, dynamic>>()
        // the list also returns fungible tokens
        .where((item) => item["decimals"] == 0)
        .map(SolanaNFTAssetModel.fromJson)
        .toList();
  }

  Future<SolanaNFTAssetModel> fetchSolanaAsset(String address, String chainName) async {
    final uri = Uri.https("solana-gateway.moralis.io", "/nft/$chainName/$address/metadata");
    final json = await _getFromMoralis(uri) as Map<String, dynamic>;

    return SolanaNFTAssetModel.fromJson(json);
  }

  bool shouldFlag(NFTAssetModel nft, String chainName) {
    // OpenSea (source of verified_collection) dropped BSC in 2023
    if (chainName == "bsc") {
      return nft.possibleSpam;
    }

    return !nft.verifiedCollection &&
        !(_domainContracts[chainName]?.contains(nft.tokenAddress?.toLowerCase()) ?? false);
  }

  Future<Object> _getFromMoralis(Uri uri) async {
    final response = await ProxyWrapper()
        .get(clearnetUri: uri, headers: _moralisHeaders)
        .timeout(_requestTimeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw NFTResponseException(
        "Moralis request failed (${response.statusCode})",
        response.statusCode,
      );
    }

    return jsonDecode(response.body) as Object;
  }
}

import "package:cake_wallet/entities/nft_asset.dart";
import "package:cw_core/utils/ipfs_url.dart";
import "package:cw_core/utils/nft_text.dart";

class WalletNFTsResponseModel {
  final int? page;
  final int? pageSize;
  final String? cursor;

  final List<NFTAssetModel>? result;
  final String? status;

  WalletNFTsResponseModel({this.page, this.pageSize, this.cursor, this.result, this.status});

  factory WalletNFTsResponseModel.fromJson(Map<String, dynamic> json) {
    return WalletNFTsResponseModel(
      page: json['page'] as int?,
      pageSize: json['page_size'] as int?,
      cursor: json["cursor"] as String?,
      result: (json['result'] as List?)
          ?.map((x) => NFTAssetModel.fromJson(x as Map<String, dynamic>))
          .toList(),
      status: json['status'] as String?,
    );
  }
}

class NFTAssetModel implements NFTAsset {
  final String? tokenAddress;
  final String? tokenId;
  final String? contractType;
  final String? name;
  final String? symbol;
  final bool verifiedCollection;
  final bool possibleSpam;
  final String? previewImageUrl;
  NormalizedMetadata? normalizedMetadata;

  NFTAssetModel(
      {this.tokenAddress,
      this.tokenId,
      this.contractType,
      this.name,
      this.symbol,
      this.verifiedCollection = false,
      this.possibleSpam = false,
      this.previewImageUrl,
      this.normalizedMetadata});

  factory NFTAssetModel.fromJson(Map<String, dynamic> json) {
    return NFTAssetModel(
      tokenAddress: json['token_address'] as String?,
      tokenId: json['token_id'] as String?,
      contractType: json['contract_type'] as String?,
      name: sanitizeNFTText(json["name"] as String?),
      symbol: sanitizeNFTText(json["symbol"] as String?),
      verifiedCollection: json["verified_collection"]?.toString() == "true",
      possibleSpam: json["possible_spam"]?.toString() == "true",
      previewImageUrl: NFTAsset.previewUrlFromMedia(json["media"] as Map<String, dynamic>?),
      normalizedMetadata: json['normalized_metadata'] != null
          ? new NormalizedMetadata.fromJson(json['normalized_metadata'] as Map<String, dynamic>)
          : null,
    );
  }

  @override
  String? get identifier {
    final address = tokenAddress;

    if (address == null || address.isEmpty) {
      return null;
    }

    return "$address:${tokenId ?? ""}";
  }

  @override
  String? get displayName => normalizedMetadata?.name ?? name;

  @override
  String? get imageUrl => previewImageUrl ?? normalizedMetadata?.imageUrl;

  @override
  String? get description => normalizedMetadata?.description;

  @override
  String? get collectionName => name;

  @override
  List<NFTTrait> get traits => normalizedMetadata?.traits ?? const [];
}

class NormalizedMetadata {
  final String? name;
  final String? description;
  final String? image;
  final List<NFTTrait> traits;
  NormalizedMetadata({
    this.name,
    this.description,
    this.image,
    this.traits = const [],
  });

  factory NormalizedMetadata.fromJson(Map<String, dynamic> json) {
    return NormalizedMetadata(
      name: sanitizeNFTText(json["name"] as String?),
      description: sanitizeNFTText(json["description"] as String?),
      image: json["image"] as String?,
      traits: NFTTrait.listFromJson(json["attributes"] as List<dynamic>?, typeKey: "trait_type"),
    );
  }

  String? get imageUrl => tryNormalizeIpfsUrl(image);
}

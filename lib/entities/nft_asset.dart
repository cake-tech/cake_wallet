import "package:cw_core/utils/nft_text.dart";

abstract class NFTAsset {
  String? get identifier;

  String? get displayName;

  String? get imageUrl;

  String? get description;

  String? get collectionName;

  List<NFTTrait> get traits;

  static String? previewUrlFromMedia(Map<String, dynamic>? media) {
    if (media == null || media["status"] != "success") {
      return null;
    }

    final previews =
        (media["media_collection"] ?? media["mediaCollection"]) as Map<String, dynamic>?;
    final high = previews?["high"] as Map<String, dynamic>?;

    return high?["url"] as String?;
  }
}

class NFTTrait {
  const NFTTrait({required this.type, required this.value});

  final String type;
  final String value;

  static List<NFTTrait> listFromJson(Object? attributes, {required String typeKey}) {
    final traits = <NFTTrait>[];

    for (final json
        in (attributes is List ? attributes : const []).whereType<Map<String, dynamic>>()) {
      final type = sanitizeNFTText(json[typeKey]?.toString());
      final value = sanitizeNFTText(json["value"]?.toString());

      if (type == null || type.isEmpty || value == null || value.isEmpty) {
        continue;
      }

      traits.add(NFTTrait(type: type, value: value));
    }

    return traits;
  }
}

import "package:cw_core/utils/nft_text.dart";

abstract class NFTAsset {
  String? get identifier;

  String? get displayName;

  String? get imageUrl;

  String? get description;

  String? get collectionName;

  List<NFTTrait> get traits;
}

class NFTTrait {
  const NFTTrait({required this.type, required this.value});

  final String type;
  final String value;

  // Creator-written: skip non-trait entries; a value can be a string, number or bool.
  static List<NFTTrait> listFromJson(List<dynamic>? attributes, {required String typeKey}) {
    final traits = <NFTTrait>[];

    for (final json in (attributes ?? const <dynamic>[]).whereType<Map<String, dynamic>>()) {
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

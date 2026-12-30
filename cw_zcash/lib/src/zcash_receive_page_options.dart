import 'package:cw_core/receive_page_option.dart';
import 'package:cw_core/utils/print_verbose.dart';

enum ZcashAddressType {
  transparent,
  transparentRotated,
  shieldedSapling,
  shieldedOrchard,
  unifiedType,
  bonsai,
}

class ZcashReceivePageOption implements ReceivePageOption {
  factory ZcashReceivePageOption.fromType(final ZcashAddressType type) {
    switch (type) {
      case ZcashAddressType.transparent:
        return transparent;
      case ZcashAddressType.transparentRotated:
        return transparentRotated;
      case ZcashAddressType.shieldedSapling:
        return shieldedSapling;
      case ZcashAddressType.shieldedOrchard:
        return shieldedOrchard();
      case ZcashAddressType.unifiedType:
        return unified;
      case ZcashAddressType.bonsai:
        return bonsai;
    }
  }
  const ZcashReceivePageOption._(
    this.type,
    this.value, {
    this.iconPath,
    this.description,
    this.isCommon = false,
  });

  final String value;
  final String? iconPath;
  final String? description;
  final bool isCommon;
  final bool addAddressWord = false;

  static const transparent = ZcashReceivePageOption._(
    ZcashAddressType.transparent,
    "Public",
    description: "Static & Transparent",
    iconPath: "assets/new-ui/address-type-picker-icons/zec/public.svg",
  );
  static const transparentRotated = ZcashReceivePageOption._(
    ZcashAddressType.transparentRotated,
    "Transparent",
    description: "Disposable",
    iconPath: "assets/new-ui/address-type-picker-icons/zec/transparent.svg",
    isCommon: true,
  );
  static const shieldedSapling = ZcashReceivePageOption._(
    ZcashAddressType.shieldedSapling,
    "Legacy Shielded",
    description: "Sapling",
    iconPath: "assets/new-ui/address-type-picker-icons/zec/sapling.svg",
  );
  static const _shieldedOrchardIcon =
      "assets/new-ui/address-type-picker-icons/zec/shielded.svg";

  static ZcashReceivePageOption shieldedOrchard({final bool ironwood = false}) {
    return ZcashReceivePageOption._(
      ZcashAddressType.shieldedOrchard,
      "Shielded",
      description: ironwood ? "Default (Ironwood)" : "Default (Orchard)",
      iconPath: _shieldedOrchardIcon,
      isCommon: true,
    );
  }
  static const unified = ZcashReceivePageOption._(
    ZcashAddressType.unifiedType,
    "Unified",
    description: "Compatible Shielded",
    iconPath: "assets/new-ui/address-type-picker-icons/zec/unified.svg",
    isCommon: true,
  );
  static const bonsai = ZcashReceivePageOption._(
    ZcashAddressType.bonsai,
    "Bonsai",
    description: "Post-quantum transparent address",
    iconPath: "assets/new-ui/address-type-picker-icons/zec/public.svg",
  );

  final ZcashAddressType type;

  String toString() {
    return value;
  }

  static List<ZcashReceivePageOption> allOptionsFor({final bool ironwood = false}) => [
        shieldedOrchard(ironwood: ironwood),
        shieldedSapling,
        unified,
        transparentRotated,
        transparent,
        bonsai,
      ];

  static List<ZcashReceivePageOption> get allOptions => allOptionsFor();

  ZcashAddressType toType() {
    return type;
  }

  static ZcashAddressType typeFromString(final String str) {
    for (int i = 0; i < ZcashAddressType.values.length; i++) {
      if (str == ZcashAddressType.values[i].toString()) {
        return ZcashAddressType.values[i];
      }
    }
    printV("Not found for: $str");
    return ZcashAddressType.shieldedOrchard;
  }
}

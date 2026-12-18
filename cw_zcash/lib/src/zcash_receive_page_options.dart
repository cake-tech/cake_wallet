import 'package:cw_core/receive_page_option.dart';

enum ZcashAddressType {
  transparent,
  transparentRotated,
  shieldedSapling,
  shieldedOrchard,
  unifiedType,
}

class ZcashReceivePageOption implements ReceivePageOption {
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
  @override
  bool get canRotateAddress => type == ZcashAddressType.transparentRotated;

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

  static const _orchard = ZcashReceivePageOption._(
    ZcashAddressType.shieldedOrchard,
    "Shielded",
    description: "Default (Orchard)",
    iconPath: _shieldedOrchardIcon,
    isCommon: true,
  );
  static const _ironwood = ZcashReceivePageOption._(
    ZcashAddressType.shieldedOrchard,
    "Shielded",
    description: "Default (Ironwood)",
    iconPath: _shieldedOrchardIcon,
    isCommon: true,
  );

  static ZcashReceivePageOption shieldedOrchard({final bool ironwood = false}) =>
      ironwood ? _ironwood : _orchard;
  static const unified = ZcashReceivePageOption._(
    ZcashAddressType.unifiedType,
    "Unified",
    description: "Compatible Shielded",
    iconPath: "assets/new-ui/address-type-picker-icons/zec/unified.svg",
    isCommon: true,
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
      ];

  static List<ZcashReceivePageOption> get allOptions => allOptionsFor();

  ZcashAddressType toType() {
    return type;
  }
}

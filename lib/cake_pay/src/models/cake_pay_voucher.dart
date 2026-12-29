import "package:json_annotation/json_annotation.dart";

part "cake_pay_voucher.g.dart";

enum CakePayVoucherValueKind { cardNumber, code, redemptionLink }

@JsonSerializable(createToJson: false)
class CakePayVoucher {
  const CakePayVoucher({
    required this.cardId,
    this.code,
    this.url,
    this.pin,
    this.cardNumber,
    this.cvv,
    this.redemptionInstructions,
    this.expirationDate,
    this.validityDate,
  });

  factory CakePayVoucher.fromJson(Map<String, dynamic> json) => _$CakePayVoucherFromJson(json);

  @JsonKey(name: "card_id")
  final int? cardId;
  @JsonKey(name: "code")
  final String? code;
  @JsonKey(name: "url")
  final String? url;
  @JsonKey(name: "pin")
  final String? pin;
  @JsonKey(name: "cardNumber")
  final String? cardNumber;
  @JsonKey(name: "cvv")
  final String? cvv;
  @JsonKey(name: "redemption_instructions")
  final String? redemptionInstructions;
  @JsonKey(name: "expirationDate")
  final String? expirationDate;
  @JsonKey(name: "validityDate")
  final String? validityDate;

  /// The main value to present to the user: card number, falling back to the gift code, then to
  /// the redemption URL.
  String? get primaryValue => _firstNonEmpty([cardNumber, code, url]);

  /// What [primaryValue] holds, so the UI can label it.
  CakePayVoucherValueKind get primaryValueKind {
    if (_firstNonEmpty([cardNumber]) != null) {
      return CakePayVoucherValueKind.cardNumber;
    }

    if (_firstNonEmpty([code]) != null) {
      return CakePayVoucherValueKind.code;
    }

    return CakePayVoucherValueKind.redemptionLink;
  }

  String? get secondaryCode =>
      primaryValueKind == CakePayVoucherValueKind.code ? null : _firstNonEmpty([code]);

  String? get secondaryUrl =>
      primaryValueKind == CakePayVoucherValueKind.redemptionLink ? null : _firstNonEmpty([url]);

  static String? _firstNonEmpty(List<String?> values) {
    for (final value in values) {
      if (value != null && value.isNotEmpty) {
        return value;
      }
    }
    return null;
  }
}

enum CakePayRedemptionBlockReason {
  @JsonValue("VPN_OR_PROXY_BLOCKED")
  vpnOrProxy,
  @JsonValue("BANNED_LOCATION")
  bannedLocation,
}

/// Result of `GET /api/orders/redemption/<token>/`.
///
/// [allowed] is false when the security check failed (403) or the codes are not ready yet (200);
/// [message] is meant to be shown to the user as is.
@JsonSerializable(createToJson: false)
class CakePayRedemption {
  const CakePayRedemption({
    required this.allowed,
    required this.vouchers,
    this.message,
    this.blockReason,
  });

  factory CakePayRedemption.fromJson(Map<String, dynamic> json) =>
      _$CakePayRedemptionFromJson(json);

  @JsonKey(name: "allowed", defaultValue: false)
  final bool allowed;
  @JsonKey(name: "vouchers_list", defaultValue: <CakePayVoucher>[])
  final List<CakePayVoucher> vouchers;
  @JsonKey(name: "message")
  final String? message;
  @JsonKey(name: "error_code", unknownEnumValue: JsonKey.nullForUndefinedEnumValue)
  final CakePayRedemptionBlockReason? blockReason;
}

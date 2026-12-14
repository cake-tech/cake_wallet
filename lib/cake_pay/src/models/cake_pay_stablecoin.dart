import "package:cake_wallet/cake_pay/src/models/cake_pay_payment_method.dart";
import "package:collection/collection.dart";
import "package:cw_core/crypto_currency.dart";
import "package:json_annotation/json_annotation.dart";

part "cake_pay_stablecoin.g.dart";

class StablecoinPaymentOption {
  const StablecoinPaymentOption({required this.method, required this.networks});

  final CakePayPaymentMethod method;
  final List<StablecoinNetwork> networks;

  StablecoinNetwork? findNetwork(CryptoCurrency nativeCurrency) =>
      networks.firstWhereOrNull((network) => network.nativeCurrency == nativeCurrency);

  static List<StablecoinPaymentOption> listFromMap(Map<String, dynamic> paymentData) => [
        for (final method in [CakePayPaymentMethod.USDC, CakePayPaymentMethod.USDT])
          if (paymentData[method.name]
              case {"requires_quote": true, "networks": final List<dynamic> networks}
              when networks.isNotEmpty)
            StablecoinPaymentOption(
              method: method,
              networks: networks
                  .map((network) => StablecoinNetwork.fromMap(network as Map<String, dynamic>))
                  .toList(),
            ),
      ];
}

class StablecoinNetwork {
  const StablecoinNetwork({required this.id});

  factory StablecoinNetwork.fromMap(Map<String, dynamic> map) =>
      StablecoinNetwork(id: map["chain"] as String);

  final String id;

  static const _nativeCurrencies = {
    "ethereum": CryptoCurrency.eth,
    "base": CryptoCurrency.baseEth,
    "arbitrum": CryptoCurrency.arbEth,
    "polygon": CryptoCurrency.maticpoly,
    "bsc": CryptoCurrency.bnb,
    "tron": CryptoCurrency.trx,
    "solana": CryptoCurrency.sol,
  };

  static bool supportsNetwork(CryptoCurrency nativeCurrency) =>
      _nativeCurrencies.containsValue(nativeCurrency);

  CryptoCurrency? get nativeCurrency => _nativeCurrencies[id];
}

@JsonSerializable(createToJson: false)
class CakePayStablecoinQuote {
  const CakePayStablecoinQuote({
    required this.address,
    required this.amount,
    this.contract,
    this.offeredUntil,
  });

  factory CakePayStablecoinQuote.fromJson(Map<String, dynamic> json) =>
      _$CakePayStablecoinQuoteFromJson(json);

  final String address;
  final String amount;
  final String? contract;

  @JsonKey(name: "offered_until", fromJson: _parseOfferedUntil)
  final DateTime? offeredUntil;

  static DateTime? _parseOfferedUntil(Object value) {
    final milliseconds = value as int;
    return milliseconds > 0 ? DateTime.fromMillisecondsSinceEpoch(milliseconds) : null;
  }
}

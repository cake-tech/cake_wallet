// spec reference: https://gitlab.com/thorchain/client/aggregator/-/blob/master/README.md

import "package:cake_wallet/exchange/trade_state.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:json_annotation/json_annotation.dart";

part "thorchain_api_schema.g.dart";

enum ThorChainProvider {
  @JsonValue("THORCHAIN")
  thorchain,
  @JsonValue("THORCHAIN_STREAMING")
  thorchainStreaming,
  @JsonValue("MAYACHAIN")
  mayachain,
  @JsonValue("MAYACHAIN_STREAMING")
  mayachainStreaming,
  unknown,
}

extension ThorChainProviderId on ThorChainProvider {
  String get id => _$ThorChainProviderEnumMap[this]!;

  String get title => switch (this) {
        .mayachain || .mayachainStreaming => "MAYAChain",
    _ => "THORChain",
  };

  static ThorChainProvider fromId(String? id) => ThorChainProvider.values.firstWhere(
        (provider) => provider.id == id,
    orElse: () => .thorchain,
  );
}

enum ThorChainFeeType {
  @JsonValue("liquidity")
  liquidity,
  @JsonValue("network")
  network,
  @JsonValue("inbound")
  inbound,
  @JsonValue("outbound")
  outbound,
  @JsonValue("affiliate")
  affiliate,
  @JsonValue("tax")
  tax,
  @JsonValue("priority")
  priority,
  @JsonValue("service")
  service,
  unknown,
}

enum ThorChainStatus {
  @JsonValue("not_started")
  notStarted,
  @JsonValue("pending")
  pending,
  @JsonValue("swapping")
  swapping,
  @JsonValue("completed")
  completed,
  @JsonValue("refunded")
  refunded,
  @JsonValue("failed")
  failed,
  @JsonValue("unknown")
  unknown,
}

extension StatusToState on ThorChainStatus {
  TradeState get toState => switch (this) {
        .notStarted || .pending || .unknown => .pending,
        .swapping => .processing,
        .completed => .success,
        .refunded => .refunded,
        .failed => .failed,
  };
}

class ThorChainExpirationConverter implements JsonConverter<DateTime?, Object?> {
  const ThorChainExpirationConverter();

  @override
  DateTime? fromJson(Object? json) => switch (int.tryParse(json.toString())) {
    final seconds? => DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
    _ => null,
  };

  @override
  Object? toJson(DateTime? value) =>
      value == null ? null : (value.millisecondsSinceEpoch ~/ 1000).toString();
}

@JsonSerializable(createToJson: false)
class ThorChainProviderError {
  const ThorChainProviderError({this.provider, this.message, this.error});

  factory ThorChainProviderError.fromJson(Map<String, dynamic> json) =>
      _$ThorChainProviderErrorFromJson(json);

  @JsonKey(name: "provider")
  final String? provider;
  @JsonKey(name: "message")
  final String? message;
  @JsonKey(name: "error")
  final String? error;
}

@JsonSerializable(createToJson: false)
class ThorChainErrorResponse {
  const ThorChainErrorResponse({this.error, this.message, this.providerErrors = const []});

  factory ThorChainErrorResponse.fromJson(Map<String, dynamic> json) =>
      _$ThorChainErrorResponseFromJson(json);

  @JsonKey(name: "error")
  final String? error;
  @JsonKey(name: "message")
  final String? message;
  @JsonKey(name: "providerErrors")
  final List<ThorChainProviderError> providerErrors;

  static String? messageOf(Map<String, dynamic> json) {
    final response = ThorChainErrorResponse.fromJson(json);
    final providerError = response.providerErrors.firstOrNull;

    return providerError?.message ?? providerError?.error ?? response.message ?? response.error;
  }
}

class ThorChainProvidersRequest extends ApiRequest<List<ThorChainProviderInfo>> {
  const ThorChainProvidersRequest();

  @override
  String path() => "/v1/providers";

  @override
  Map<String, dynamic> toJson() => const {};

  @override
  List<ThorChainProviderInfo> decode(Object json) => (json as List<dynamic>)
      .map((item) => ThorChainProviderInfo.fromJson(item as Map<String, dynamic>))
      .toList();
}

@JsonSerializable(createToJson: false)
class ThorChainProviderInfo {
  const ThorChainProviderInfo({
    required this.provider,
    this.name,
    this.supportedChainIds = const [],
  });

  factory ThorChainProviderInfo.fromJson(Map<String, dynamic> json) =>
      _$ThorChainProviderInfoFromJson(json);

  @JsonKey(name: "provider", unknownEnumValue: ThorChainProvider.unknown)
  final ThorChainProvider provider;
  @JsonKey(name: "name")
  final String? name;
  @JsonKey(name: "supportedChainIds")
  final List<String> supportedChainIds;
}

@JsonSerializable(createFactory: false)
class ThorChainTokensRequest extends ApiRequest<ThorChainTokensResponse> {
  const ThorChainTokensRequest({required this.provider});

  @JsonKey(name: "provider")
  final ThorChainProvider provider;

  @override
  String path() => "/v1/tokens";

  @override
  Map<String, dynamic> toJson() => _$ThorChainTokensRequestToJson(this);

  @override
  ThorChainTokensResponse decode(Object json) =>
      ThorChainTokensResponse.fromJson(json as Map<String, dynamic>);
}

@JsonSerializable(createToJson: false)
class ThorChainTokensResponse {
  const ThorChainTokensResponse({required this.tokens});

  factory ThorChainTokensResponse.fromJson(Map<String, dynamic> json) =>
      _$ThorChainTokensResponseFromJson(json);

  @JsonKey(name: "tokens")
  final List<ThorChainToken> tokens;
}

@JsonSerializable(createToJson: false)
class ThorChainToken {
  const ThorChainToken({
    required this.identifier,
    required this.ticker,
    required this.chainId,
    this.chain,
    this.address,
  });

  factory ThorChainToken.fromJson(Map<String, dynamic> json) => _$ThorChainTokenFromJson(json);

  @JsonKey(name: "identifier")
  final String identifier;
  @JsonKey(name: "ticker")
  final String ticker;
  @JsonKey(name: "chainId")
  final String chainId;
  @JsonKey(name: "chain")
  final String? chain;
  @JsonKey(name: "address")
  final String? address;
}

@JsonSerializable(createFactory: false)
class ThorChainQuoteRequest extends ApiRequest<ThorChainQuoteResponse> {
  const ThorChainQuoteRequest({
    required this.sellAsset,
    required this.buyAsset,
    required this.sellAmount,
    required this.slippage,
    required this.dry,
    this.providers = const [ThorChainProvider.thorchain],
    this.sourceAddress,
    this.destinationAddress,
    this.refundAddress,
    this.affiliate,
    this.affiliateFee,
  }) : super.post();

  @JsonKey(name: "sellAsset")
  final String sellAsset;
  @JsonKey(name: "buyAsset")
  final String buyAsset;
  @JsonKey(name: "sellAmount")
  final String sellAmount;
  @JsonKey(name: "slippage")
  final double slippage;
  @JsonKey(name: "dry")
  final bool dry;
  @JsonKey(name: "providers")
  final List<ThorChainProvider> providers;

  @JsonKey(name: "sourceAddress", includeIfNull: false)
  final String? sourceAddress;
  @JsonKey(name: "destinationAddress", includeIfNull: false)
  final String? destinationAddress;
  @JsonKey(name: "refundAddress", includeIfNull: false)
  final String? refundAddress;

  @JsonKey(name: "affiliate", includeIfNull: false)
  final String? affiliate;
  @JsonKey(name: "affiliateFee", includeIfNull: false)
  final int? affiliateFee;

  @override
  String path() => "/v1/quote";

  @override
  Map<String, dynamic> toJson() => _$ThorChainQuoteRequestToJson(this);

  @override
  ThorChainQuoteResponse decode(Object json) =>
      ThorChainQuoteResponse.fromJson(json as Map<String, dynamic>);
}

@JsonSerializable(createToJson: false)
class ThorChainFee {
  const ThorChainFee({required this.type, required this.amount, required this.asset, this.chain});

  factory ThorChainFee.fromJson(Map<String, dynamic> json) => _$ThorChainFeeFromJson(json);

  @JsonKey(name: "type", unknownEnumValue: ThorChainFeeType.unknown)
  final ThorChainFeeType type;
  @JsonKey(name: "amount")
  final String amount;
  @JsonKey(name: "asset")
  final String asset;
  @JsonKey(name: "chain")
  final String? chain;
}

@JsonSerializable(createToJson: false)
class ThorChainEstimatedTime {
  const ThorChainEstimatedTime({this.inbound, this.swap, this.outbound, this.total});

  factory ThorChainEstimatedTime.fromJson(Map<String, dynamic> json) =>
      _$ThorChainEstimatedTimeFromJson(json);

  @JsonKey(name: "inbound")
  final double? inbound;
  @JsonKey(name: "swap")
  final double? swap;
  @JsonKey(name: "outbound")
  final double? outbound;
  @JsonKey(name: "total")
  final double? total;
}

@JsonSerializable(createToJson: false)
@ThorChainExpirationConverter()
class ThorChainRoute {
  const ThorChainRoute({
    required this.providers,
    required this.sellAsset,
    required this.buyAsset,
    required this.sellAmount,
    required this.expectedBuyAmount,
    this.expectedBuyAmountMaxSlippage,
    this.sourceAddress,
    this.destinationAddress,
    this.inboundAddress,
    this.targetAddress,
    this.memo,
    this.expiration,
    this.estimatedTime,
    this.fees = const [],
  });

  factory ThorChainRoute.fromJson(Map<String, dynamic> json) => _$ThorChainRouteFromJson(json);

  @JsonKey(name: "providers", unknownEnumValue: ThorChainProvider.unknown)
  final List<ThorChainProvider> providers;

  @JsonKey(name: "sellAsset")
  final String sellAsset;
  @JsonKey(name: "buyAsset")
  final String buyAsset;
  @JsonKey(name: "sellAmount")
  final String sellAmount;
  @JsonKey(name: "expectedBuyAmount")
  final String expectedBuyAmount;
  @JsonKey(name: "expectedBuyAmountMaxSlippage")
  final String? expectedBuyAmountMaxSlippage;

  @JsonKey(name: "sourceAddress")
  final String? sourceAddress;
  @JsonKey(name: "destinationAddress")
  final String? destinationAddress;
  @JsonKey(name: "inboundAddress")
  final String? inboundAddress;
  @JsonKey(name: "targetAddress")
  final String? targetAddress;
  @JsonKey(name: "memo")
  final String? memo;

  @JsonKey(name: "expiration")
  final DateTime? expiration;
  @JsonKey(name: "estimatedTime")
  final ThorChainEstimatedTime? estimatedTime;
  @JsonKey(name: "fees")
  final List<ThorChainFee> fees;
}

@JsonSerializable(createToJson: false)
class ThorChainQuoteResponse {
  const ThorChainQuoteResponse({
    this.routes = const [],
    this.providerErrors = const [],
    this.error,
  });

  factory ThorChainQuoteResponse.fromJson(Map<String, dynamic> json) =>
      _$ThorChainQuoteResponseFromJson(json);

  @JsonKey(name: "routes")
  final List<ThorChainRoute> routes;
  @JsonKey(name: "providerErrors")
  final List<ThorChainProviderError> providerErrors;
  @JsonKey(name: "error")
  final String? error;
}

@JsonSerializable(createFactory: false)
class ThorChainTrackRequest extends ApiRequest<ThorChainTrackResponse> {
  const ThorChainTrackRequest({
    required this.chainId,
    required this.fromAsset,
    required this.fromAmount,
    required this.toAsset,
    required this.toAmount,
    required this.toAddress,
    this.provider = ThorChainProvider.thorchain,
    this.hash,
    this.fromAddress,
    this.depositAddress,
  }) : super.post();

  @JsonKey(name: "hash", includeIfNull: false)
  final String? hash;
  @JsonKey(name: "chainId")
  final String chainId;
  @JsonKey(name: "provider")
  final ThorChainProvider provider;

  @JsonKey(name: "fromAsset")
  final String fromAsset;
  @JsonKey(name: "fromAddress", includeIfNull: false)
  final String? fromAddress;
  @JsonKey(name: "fromAmount")
  final String fromAmount;
  @JsonKey(name: "toAsset")
  final String toAsset;
  @JsonKey(name: "toAddress")
  final String toAddress;
  @JsonKey(name: "toAmount")
  final String toAmount;
  @JsonKey(name: "depositAddress", includeIfNull: false)
  final String? depositAddress;

  @override
  String path() => "/v1/track";

  @override
  Map<String, dynamic> toJson() => _$ThorChainTrackRequestToJson(this);

  @override
  ThorChainTrackResponse decode(Object json) =>
      ThorChainTrackResponse.fromJson(json as Map<String, dynamic>);
}

@JsonSerializable(createToJson: false)
class ThorChainTrackLeg {
  const ThorChainTrackLeg({
    required this.status,
    this.chainId,
    this.hash,
    this.fromAsset,
    this.fromAddress,
    this.fromAmount,
    this.toAsset,
    this.toAddress,
    this.toAmount,
  });

  factory ThorChainTrackLeg.fromJson(Map<String, dynamic> json) =>
      _$ThorChainTrackLegFromJson(json);

  @JsonKey(name: "status", unknownEnumValue: ThorChainStatus.unknown)
  final ThorChainStatus status;
  @JsonKey(name: "chainId")
  final String? chainId;
  @JsonKey(name: "hash")
  final String? hash;

  @JsonKey(name: "fromAsset")
  final String? fromAsset;
  @JsonKey(name: "fromAddress")
  final String? fromAddress;
  @JsonKey(name: "fromAmount")
  final String? fromAmount;
  @JsonKey(name: "toAsset")
  final String? toAsset;
  @JsonKey(name: "toAddress")
  final String? toAddress;
  @JsonKey(name: "toAmount")
  final String? toAmount;
}

@JsonSerializable(createToJson: false)
class ThorChainTrackResponse extends ThorChainTrackLeg {
  const ThorChainTrackResponse({
    required super.status,
    super.chainId,
    super.hash,
    super.fromAsset,
    super.fromAddress,
    super.fromAmount,
    super.toAsset,
    super.toAddress,
    super.toAmount,
    this.legs = const [],
  });

  factory ThorChainTrackResponse.fromJson(Map<String, dynamic> json) =>
      _$ThorChainTrackResponseFromJson(json);

  @JsonKey(name: "legs")
  final List<ThorChainTrackLeg> legs;
}

class ThorNodeTxStatusRequest extends ApiRequest<ThorNodeTxStatus> {
  const ThorNodeTxStatusRequest({required this.hash});

  final String hash;

  @override
  String path() => "/chain/thorchain_api/thorchain/tx/status/$hash";

  @override
  Map<String, dynamic> toJson() => const {};

  @override
  ThorNodeTxStatus decode(Object json) =>
      ThorNodeTxStatus.fromJson(json as Map<String, dynamic>);
}

@JsonSerializable(createToJson: false)
class ThorNodeTxStatus {
  const ThorNodeTxStatus({this.outTxs = const []});

  factory ThorNodeTxStatus.fromJson(Map<String, dynamic> json) =>
      _$ThorNodeTxStatusFromJson(json);

  @JsonKey(name: "out_txs")
  final List<ThorNodeTx> outTxs;
}

@JsonSerializable(createToJson: false)
class ThorNodeTx {
  const ThorNodeTx({this.id, this.toAddress, this.memo, this.coins = const []});

  factory ThorNodeTx.fromJson(Map<String, dynamic> json) => _$ThorNodeTxFromJson(json);

  @JsonKey(name: "id")
  final String? id;
  @JsonKey(name: "to_address")
  final String? toAddress;
  @JsonKey(name: "memo")
  final String? memo;
  @JsonKey(name: "coins")
  final List<ThorNodeCoin> coins;
}

@JsonSerializable(createToJson: false)
class ThorNodeCoin {
  const ThorNodeCoin({required this.amount});

  factory ThorNodeCoin.fromJson(Map<String, dynamic> json) => _$ThorNodeCoinFromJson(json);

  @JsonKey(name: "amount")
  final String amount;
}
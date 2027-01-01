import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:json_annotation/json_annotation.dart";

part "pegaroute_api_schema.g.dart";

class PegarouteBaseUnitsConverter implements JsonConverter<BigInt, Object> {
  const PegarouteBaseUnitsConverter();

  @override
  BigInt fromJson(Object json) {
    if (json is! String || !RegExp(r"^\d+$").hasMatch(json)) {
      throw FormatException("Invalid Pegaroute baseUnits: $json");
    }
    return BigInt.parse(json);
  }

  @override
  String toJson(BigInt value) => value.toString();
}

class PegarouteStringOrNumberConverter implements JsonConverter<String?, Object?> {
  const PegarouteStringOrNumberConverter();

  @override
  String? fromJson(Object? json) => json?.toString();

  @override
  Object? toJson(String? value) => value;
}

class PegarouteErrorStringConverter implements JsonConverter<String?, Object?> {
  const PegarouteErrorStringConverter();

  @override
  String? fromJson(Object? json) => json is String ? json : null;

  @override
  Object? toJson(String? value) => value;
}

class PegarouteErrorDetailsConverter implements JsonConverter<PegarouteWarningDetails?, Object?> {
  const PegarouteErrorDetailsConverter();

  @override
  PegarouteWarningDetails? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final minAmount = json["minAmount"];
    final maxAmount = json["maxAmount"];
    final token = json["token"];
    return PegarouteWarningDetails(
      minAmount: minAmount is String ? minAmount : null,
      maxAmount: maxAmount is String ? maxAmount : null,
      token: token is String ? token : null,
    );
  }

  @override
  Object? toJson(PegarouteWarningDetails? value) => null;
}

@JsonSerializable(createToJson: false)
class PegarouteError {
  const PegarouteError({
    required this.code,
    required this.message,
    required this.userMessage,
    this.retryable = false,
    this.retryAfterSeconds,
    this.provider,
    this.details,
  });

  factory PegarouteError.fromJson(Map<String, dynamic> json) => _$PegarouteErrorFromJson(json);

  @JsonKey(name: "code")
  final String code;
  @JsonKey(name: "message")
  final String message;
  @JsonKey(name: "userMessage")
  final String userMessage;
  @JsonKey(name: "retryable")
  final bool retryable;
  @JsonKey(name: "retryAfterSeconds")
  final int? retryAfterSeconds;
  @JsonKey(name: "provider")
  @PegarouteErrorStringConverter()
  final String? provider;
  @JsonKey(name: "details")
  @PegarouteErrorDetailsConverter()
  final PegarouteWarningDetails? details;
}

@JsonSerializable(createToJson: false)
class PegarouteErrorResponse {
  const PegarouteErrorResponse({required this.error});

  factory PegarouteErrorResponse.fromJson(Map<String, dynamic> json) =>
      _$PegarouteErrorResponseFromJson(json);

  static String? messageOf(Map<String, dynamic> json) {
    final raw = json["error"];
    if (raw is! Map<String, dynamic>) {
      return null;
    }
    // runs while another error is handled, so an unexpected shape must not throw
    for (final message in [raw["userMessage"], raw["message"]]) {
      if (message is String && message.trim().isNotEmpty) {
        return message;
      }
    }
    return null;
  }

  @JsonKey(name: "error")
  final PegarouteError error;
}

@JsonSerializable(createToJson: false)
class PegarouteChain {
  const PegarouteChain({required this.id, required this.name, this.chainId});

  factory PegarouteChain.fromJson(Map<String, dynamic> json) => _$PegarouteChainFromJson(json);

  @JsonKey(name: "id")
  final String id;
  @JsonKey(name: "name")
  final String name;
  @JsonKey(name: "chainId")
  final int? chainId;
}

@JsonSerializable(createToJson: false)
class PegarouteChainsResponse {
  const PegarouteChainsResponse({required this.chains});

  factory PegarouteChainsResponse.fromJson(Map<String, dynamic> json) =>
      _$PegarouteChainsResponseFromJson(json);

  @JsonKey(name: "chains")
  final List<PegarouteChain> chains;
}

class PegarouteChainsRequest extends ApiRequest<PegarouteChainsResponse> {
  const PegarouteChainsRequest();

  @override
  String path() => "/chains";

  @override
  Map<String, dynamic> toJson() => const {};

  @override
  PegarouteChainsResponse decode(Object json) =>
      PegarouteChainsResponse.fromJson(json as Map<String, dynamic>);
}

@JsonSerializable(createToJson: false)
class PegarouteToken {
  const PegarouteToken({required this.id, required this.symbol});

  factory PegarouteToken.fromJson(Map<String, dynamic> json) => _$PegarouteTokenFromJson(json);

  @JsonKey(name: "id")
  final String id;
  @JsonKey(name: "symbol")
  final String symbol;
}

@JsonSerializable(createToJson: false)
class PegarouteTokensResponse {
  const PegarouteTokensResponse({required this.chain, required this.tokens});

  factory PegarouteTokensResponse.fromJson(Map<String, dynamic> json) =>
      _$PegarouteTokensResponseFromJson(json);

  @JsonKey(name: "chain")
  final String chain;
  @JsonKey(name: "tokens")
  final List<PegarouteToken> tokens;
}

@JsonSerializable(createFactory: false)
class PegarouteTokensRequest extends ApiRequest<PegarouteTokensResponse> {
  const PegarouteTokensRequest({required this.chain});

  @JsonKey(name: "chain")
  final String chain;

  @override
  String path() => "/tokens";

  @override
  Map<String, dynamic> toJson() => _$PegarouteTokensRequestToJson(this);

  @override
  PegarouteTokensResponse decode(Object json) =>
      PegarouteTokensResponse.fromJson(json as Map<String, dynamic>);
}

class PegarouteQuoteRequest extends ApiRequest<PegarouteQuoteResponse> {
  const PegarouteQuoteRequest({
    required this.fromChain,
    required this.fromToken,
    required this.toChain,
    required this.toToken,
    required this.amount,
    this.destinationAddress,
    this.senderAddress,
    this.refundAddress,
    this.destinationMemo,
    this.privateMode,
    this.providers,
    this.fundingType = "WALLET",
    this.precisionHandling = "FLOOR",
    this.swapDirection,
    this.userIp,
    this.quoteTimeout = 5,
  });

  final String fromChain;
  final String fromToken;
  final String toChain;
  final String toToken;
  final String amount;
  final String? destinationAddress;
  final String? senderAddress;
  final String? refundAddress;
  final String? destinationMemo;
  final String? privateMode;
  final List<String>? providers;
  final String fundingType;
  final String precisionHandling;
  final String? swapDirection;
  final String? userIp;
  final int quoteTimeout;

  @override
  String path() => "/quote";

  String? get _providersQuery {
    final values = providers;
    if (values == null) {
      return null;
    }
    final normalized = values
        .map((provider) => provider.trim().toLowerCase())
        .where((provider) => provider.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    return normalized.isEmpty ? null : normalized.join(",");
  }

  @override
  Map<String, dynamic> toJson() => {
    "fromChain": fromChain,
    "fromToken": fromToken,
    "toChain": toChain,
    "toToken": toToken,
    "amount": amount,
    "destinationAddress": ?destinationAddress,
    "senderAddress": ?senderAddress,
    "refundAddress": ?refundAddress,
    "destinationMemo": ?destinationMemo,
    "private": ?privateMode,
    "providers": ?_providersQuery,
    "fundingType": fundingType,
    "precisionHandling": precisionHandling,
    "swapDirection": ?swapDirection,
    "userIp": ?userIp,
    "quoteTimeout": quoteTimeout.toString(),
  };

  @override
  PegarouteQuoteResponse decode(Object json) =>
      PegarouteQuoteResponse.fromJson(json as Map<String, dynamic>);
}

@JsonSerializable(createToJson: false)
class PegarouteWarningDetails {
  const PegarouteWarningDetails({
    this.minAmount,
    this.maxAmount,
    this.token,
  });

  factory PegarouteWarningDetails.fromJson(Map<String, dynamic> json) =>
      _$PegarouteWarningDetailsFromJson(json);

  @JsonKey(name: "minAmount")
  final String? minAmount;
  @JsonKey(name: "maxAmount")
  final String? maxAmount;
  @JsonKey(name: "token")
  final String? token;
}

@JsonSerializable(createToJson: false)
class PegarouteRouteWarning {
  const PegarouteRouteWarning({
    required this.provider,
    required this.code,
    required this.message,
    required this.userMessage,
    this.retryable,
    this.retryAfterSeconds,
    this.details,
  });

  factory PegarouteRouteWarning.fromJson(Map<String, dynamic> json) =>
      _$PegarouteRouteWarningFromJson(json);

  @JsonKey(name: "provider")
  final String provider;
  @JsonKey(name: "code")
  final String code;
  @JsonKey(name: "message")
  final String message;
  @JsonKey(name: "userMessage")
  final String userMessage;
  @JsonKey(name: "retryable")
  final bool? retryable;
  @JsonKey(name: "retryAfterSeconds")
  final int? retryAfterSeconds;
  @JsonKey(name: "details")
  final PegarouteWarningDetails? details;
}

@JsonSerializable(createToJson: false)
class PegarouteQuoteRoute {
  const PegarouteQuoteRoute({
    required this.provider,
    required this.expectedOutput,
    required this.estimatedTimeSeconds,
    required this.inputAmount,
    this.minAmount,
    this.memo,
    this.router,
    this.expiry,
  });

  factory PegarouteQuoteRoute.fromJson(Map<String, dynamic> json) =>
      _$PegarouteQuoteRouteFromJson(json);

  @JsonKey(name: "provider")
  final String provider;
  @JsonKey(name: "expectedOutput")
  final String expectedOutput;
  @JsonKey(name: "estimatedTimeSeconds")
  final int estimatedTimeSeconds;
  @JsonKey(name: "inputAmount")
  final String inputAmount;
  @JsonKey(name: "minAmount")
  final String? minAmount;
  @JsonKey(name: "memo")
  final String? memo;
  @JsonKey(name: "router")
  final String? router;
  @JsonKey(name: "expiry")
  @PegarouteStringOrNumberConverter()
  final String? expiry;
}

@JsonSerializable(createToJson: false)
class PegarouteQuoteResponse {
  const PegarouteQuoteResponse({
    required this.quoteId,
    required this.expiresAt,
    required this.routes,
    required this.warnings,
  });

  factory PegarouteQuoteResponse.fromJson(Map<String, dynamic> json) =>
      _$PegarouteQuoteResponseFromJson(json);

  @JsonKey(name: "quoteId")
  final String quoteId;
  @JsonKey(name: "expiresAt")
  final DateTime expiresAt;
  @JsonKey(name: "routes")
  final List<PegarouteQuoteRoute> routes;
  @JsonKey(name: "warnings")
  final List<PegarouteRouteWarning> warnings;
}

@JsonSerializable(createToJson: false)
class PegarouteTokenAmount {
  const PegarouteTokenAmount({required this.display, required this.baseUnits});

  factory PegarouteTokenAmount.fromJson(Map<String, dynamic> json) =>
      _$PegarouteTokenAmountFromJson(json);

  @JsonKey(name: "display")
  final String display;
  @JsonKey(name: "baseUnits")
  @PegarouteBaseUnitsConverter()
  final BigInt baseUnits;
}

@JsonSerializable(createToJson: false)
class PegarouteEvmApproval {
  const PegarouteEvmApproval({
    required this.spender,
    required this.tokenAddress,
    required this.amount,
  });

  factory PegarouteEvmApproval.fromJson(Map<String, dynamic> json) =>
      _$PegarouteEvmApprovalFromJson(json);

  @JsonKey(name: "spender")
  final String spender;
  @JsonKey(name: "tokenAddress")
  final String tokenAddress;
  @JsonKey(name: "amount")
  final PegarouteTokenAmount amount;
}

@JsonSerializable(createToJson: false)
class PegarouteEvmSignature {
  const PegarouteEvmSignature({required this.method, required this.message});

  factory PegarouteEvmSignature.fromJson(Map<String, dynamic> json) =>
      _$PegarouteEvmSignatureFromJson(json);

  @JsonKey(name: "method")
  final String method;
  @JsonKey(name: "message")
  final String message;
}

@JsonSerializable(createToJson: false)
class PegarouteSwapExecution {
  const PegarouteSwapExecution({
    required this.family,
    required this.mode,
    this.signature,
    this.chainId,
    this.to,
    this.data,
    this.value,
    this.gasLimit,
    this.memo,
    this.approval,
    this.transferAmount,
    this.amount,
    this.asset,
    this.serializedTransaction,
    this.chain,
  });

  factory PegarouteSwapExecution.fromJson(Map<String, dynamic> json) =>
      _$PegarouteSwapExecutionFromJson(json);

  @JsonKey(name: "family")
  final String family;
  @JsonKey(name: "mode")
  final String mode;
  @JsonKey(name: "signature")
  final PegarouteEvmSignature? signature;
  @JsonKey(name: "chainId")
  final int? chainId;
  @JsonKey(name: "to")
  final String? to;
  @JsonKey(name: "data")
  final String? data;
  @JsonKey(name: "value")
  final PegarouteTokenAmount? value;
  @JsonKey(name: "gasLimit")
  final String? gasLimit;
  @JsonKey(name: "memo")
  final String? memo;
  @JsonKey(name: "approval")
  final PegarouteEvmApproval? approval;
  @JsonKey(name: "transferAmount")
  final PegarouteTokenAmount? transferAmount;
  @JsonKey(name: "amount")
  final PegarouteTokenAmount? amount;
  @JsonKey(name: "asset")
  final String? asset;
  @JsonKey(name: "serializedTransaction")
  final String? serializedTransaction;
  @JsonKey(name: "chain")
  final String? chain;
}

@JsonSerializable(createToJson: false)
class PegarouteRouteInfo {
  const PegarouteRouteInfo({
    required this.provider,
    required this.expectedOutput,
    required this.estimatedTimeSeconds,
  });

  factory PegarouteRouteInfo.fromJson(Map<String, dynamic> json) =>
      _$PegarouteRouteInfoFromJson(json);

  @JsonKey(name: "provider")
  final String provider;
  @JsonKey(name: "expectedOutput")
  final String expectedOutput;
  @JsonKey(name: "estimatedTimeSeconds")
  final int estimatedTimeSeconds;
}

@JsonSerializable(createToJson: false)
class PegarouteSwapProviderInfo {
  const PegarouteSwapProviderInfo({required this.name, this.referenceId, this.details});

  factory PegarouteSwapProviderInfo.fromJson(Map<String, dynamic> json) =>
      _$PegarouteSwapProviderInfoFromJson(json);

  @JsonKey(name: "name")
  final String name;
  @JsonKey(name: "referenceId")
  final String? referenceId;
  @JsonKey(name: "details")
  final Object? details;
}

@JsonSerializable(createToJson: false)
class PegarouteSwapResponse {
  const PegarouteSwapResponse({
    required this.transactionId,
    required this.status,
    required this.route,
    required this.execution,
    required this.provider,
  });

  factory PegarouteSwapResponse.fromJson(Map<String, dynamic> json) =>
      _$PegarouteSwapResponseFromJson(json);

  @JsonKey(name: "transactionId")
  final String transactionId;
  @JsonKey(name: "status")
  final String status;
  @JsonKey(name: "route")
  final PegarouteRouteInfo route;
  @JsonKey(name: "execution")
  final PegarouteSwapExecution execution;
  @JsonKey(name: "provider")
  final PegarouteSwapProviderInfo provider;
}

@JsonSerializable(createFactory: false)
class PegarouteSwapRequest extends ApiRequest<PegarouteSwapResponse> {
  PegarouteSwapRequest({
    required this.fromChain,
    required this.fromToken,
    required this.toChain,
    required this.toToken,
    required this.amount,
    required this.destinationAddress,
    required this.quoteId,
    required this.routeProvider,
    this.senderAddress,
    this.refundAddress,
    this.destinationMemo,
    this.privateMode,
    this.fundingType = "WALLET",
    this.swapDirection,
    this.userIp,
  }) : super.post(queryParameters: {
          "fundingType": fundingType,
          "precisionHandling": "FLOOR",
          "swapDirection": ?swapDirection,
          "private": ?privateMode,
        });

  @JsonKey(name: "fromChain")
  final String fromChain;
  @JsonKey(name: "fromToken")
  final String fromToken;
  @JsonKey(name: "toChain")
  final String toChain;
  @JsonKey(name: "toToken")
  final String toToken;
  @JsonKey(name: "amount")
  final String amount;
  @JsonKey(name: "destinationAddress")
  final String destinationAddress;
  @JsonKey(name: "senderAddress", includeIfNull: false)
  final String? senderAddress;
  @JsonKey(name: "refundAddress", includeIfNull: false)
  final String? refundAddress;
  @JsonKey(name: "quoteId")
  final String quoteId;
  @JsonKey(name: "routeProvider")
  final String routeProvider;
  @JsonKey(name: "destinationMemo", includeIfNull: false)
  final String? destinationMemo;
  @JsonKey(name: "userIp", includeIfNull: false)
  final String? userIp;
  @JsonKey(includeToJson: false)
  final String? privateMode;
  @JsonKey(includeToJson: false)
  final String fundingType;
  @JsonKey(includeToJson: false)
  final String? swapDirection;

  @override
  String path() => "/swap";

  @override
  Map<String, dynamic> toJson() => _$PegarouteSwapRequestToJson(this);

  @override
  PegarouteSwapResponse decode(Object json) =>
      PegarouteSwapResponse.fromJson(json as Map<String, dynamic>);
}

@JsonSerializable(createToJson: false)
class PegarouteStatusError {
  const PegarouteStatusError({this.code, this.message, this.userMessage, this.provider});

  factory PegarouteStatusError.fromJson(Map<String, dynamic> json) =>
      _$PegarouteStatusErrorFromJson(json);

  @JsonKey(name: "code")
  final String? code;
  @JsonKey(name: "message")
  final String? message;
  @JsonKey(name: "userMessage")
  final String? userMessage;
  @JsonKey(name: "provider")
  final String? provider;
}

@JsonSerializable(createToJson: false)
class PegarouteRefundInfo {
  const PegarouteRefundInfo({this.status, this.txHash, this.chain, this.amount});

  factory PegarouteRefundInfo.fromJson(Map<String, dynamic> json) =>
      _$PegarouteRefundInfoFromJson(json);

  @JsonKey(name: "status")
  final String? status;
  @JsonKey(name: "txHash")
  final String? txHash;
  @JsonKey(name: "chain")
  final String? chain;
  @JsonKey(name: "amount")
  final String? amount;
}

@JsonSerializable(createToJson: false)
class PegarouteStatusInput {
  const PegarouteStatusInput({this.chain, this.token, this.amount, this.txHash});

  factory PegarouteStatusInput.fromJson(Map<String, dynamic> json) =>
      _$PegarouteStatusInputFromJson(json);

  @JsonKey(name: "chain")
  final String? chain;
  @JsonKey(name: "token")
  final String? token;
  @JsonKey(name: "amount")
  final String? amount;
  @JsonKey(name: "txHash")
  final String? txHash;
}

@JsonSerializable(createToJson: false)
class PegarouteStatusOutput {
  const PegarouteStatusOutput({this.chain, this.token, this.address, this.amount, this.txHash});

  factory PegarouteStatusOutput.fromJson(Map<String, dynamic> json) =>
      _$PegarouteStatusOutputFromJson(json);

  @JsonKey(name: "chain")
  final String? chain;
  @JsonKey(name: "token")
  final String? token;
  @JsonKey(name: "address")
  final String? address;
  @JsonKey(name: "amount")
  final String? amount;
  @JsonKey(name: "txHash")
  final String? txHash;
}

@JsonSerializable(createToJson: false)
class PegarouteSwapStatusResponse {
  const PegarouteSwapStatusResponse({
    required this.transactionId,
    required this.status,
    required this.internalStatus,
    this.input,
    this.output,
    this.error,
    this.refund,
  });

  factory PegarouteSwapStatusResponse.fromJson(Map<String, dynamic> json) =>
      _$PegarouteSwapStatusResponseFromJson(json);

  @JsonKey(name: "transactionId")
  final String transactionId;
  @JsonKey(name: "status")
  final String status;
  @JsonKey(name: "internalStatus")
  final String internalStatus;
  @JsonKey(name: "input")
  final PegarouteStatusInput? input;
  @JsonKey(name: "output")
  final PegarouteStatusOutput? output;
  @JsonKey(name: "error")
  final PegarouteStatusError? error;
  @JsonKey(name: "refund")
  final PegarouteRefundInfo? refund;
}

class PegarouteSwapStatusRequest extends ApiRequest<PegarouteSwapStatusResponse> {
  const PegarouteSwapStatusRequest({required this.id});

  final String id;

  @override
  String path() => "/swap/$id";

  @override
  Map<String, dynamic> toJson() => const {};

  @override
  PegarouteSwapStatusResponse decode(Object json) =>
      PegarouteSwapStatusResponse.fromJson(json as Map<String, dynamic>);
}

class PegarouteTxHashRequest extends ApiRequest<PegarouteTxHashResponse> {
  const PegarouteTxHashRequest({required this.id, required this.txHash, this.signature})
      : super.post();

  final String id;
  final String txHash;
  final String? signature;

  @override
  String path() => "/swap/$id/txhash";

  @override
  Map<String, dynamic> toJson() => {
        "txHash": txHash,
        "signature": ?signature,
      };

  @override
  PegarouteTxHashResponse decode(Object json) =>
      PegarouteTxHashResponse.fromJson(json as Map<String, dynamic>);
}

@JsonSerializable(createToJson: false)
class PegarouteTxHashResponse {
  const PegarouteTxHashResponse({
    required this.transactionId,
    required this.status,
    required this.txHash,
    required this.recorded,
  });

  factory PegarouteTxHashResponse.fromJson(Map<String, dynamic> json) =>
      _$PegarouteTxHashResponseFromJson(json);

  @JsonKey(name: "transactionId")
  final String transactionId;
  @JsonKey(name: "status")
  final String status;
  @JsonKey(name: "txHash")
  final String txHash;
  // a server without this field stores every hash that it answers with a success
  @JsonKey(name: "recorded", defaultValue: true)
  final bool recorded;
}

// spec reference: https://business.1inch.com/portal/documentation/apis/swap/classic-swap/introduction

import "package:cake_wallet/exchange/utils/json_converters.dart";
import "package:cake_wallet/exchange/utils/provider_api.dart";
import "package:json_annotation/json_annotation.dart";

part "oneinch_api_schema.g.dart";

@JsonSerializable()
class OneInchQuoteRequest extends ApiRequest<OneInchQuoteResponse> {
  const OneInchQuoteRequest({
    required this.src,
    required this.dst,
    required this.amount,
    required this.chainId,
  });

  @JsonKey(name: "src")
  final String src;
  @JsonKey(name: "dst")
  final String dst;
  @JsonKey(name: "amount")
  final BigInt amount;
  @JsonKey(name: "chainId", includeToJson: false)
  final int chainId;

  @override
  OneInchQuoteResponse decode(Object json) =>
      OneInchQuoteResponse.fromJson(json as Map<String, dynamic>);

  @override
  String path() => "/swap/v6.1/$chainId/quote";

  @override
  Map<String, dynamic> toJson() => _$OneInchQuoteRequestToJson(this);
}

@JsonSerializable(createToJson: false)
class OneInchQuoteResponse {
  const OneInchQuoteResponse({required this.dstAmount});

  factory OneInchQuoteResponse.fromJson(Map<String, dynamic> json) =>
      _$OneInchQuoteResponseFromJson(json);

  @JsonKey(name: "dstAmount")
  final BigInt dstAmount;
}

@JsonSerializable()
@StringBoolConverter()
class OneInchSwapRequest extends ApiRequest<OneInchSwapResponse> {
  const OneInchSwapRequest({
    required this.src,
    required this.dst,
    required this.amount,
    required this.from,
    required this.origin,
    required this.receiver,
    required this.chainId,
    required this.slippage,
    required this.disableEstimate,
  });

  @JsonKey(name: "src")
  final String src;
  @JsonKey(name: "dst")
  final String dst;
  @JsonKey(name: "amount")
  final BigInt amount;
  @JsonKey(name: "from")
  final String from;
  @JsonKey(name: "origin")
  final String origin;
  @JsonKey(name: "receiver")
  final String receiver;
  @JsonKey(name: "chainId", includeToJson: false)
  final int chainId;
  @JsonKey(name: "slippage")
  final String slippage;
  @JsonKey(name: "disableEstimate")
  final bool disableEstimate;

  @override
  OneInchSwapResponse decode(Object json) =>
      OneInchSwapResponse.fromJson(json as Map<String, dynamic>);

  @override
  String path() => "/swap/v6.1/$chainId/swap";

  @override
  Map<String, dynamic> toJson() => _$OneInchSwapRequestToJson(this);
}

@JsonSerializable(createToJson: false)
class OneInchSwapResponse {
  const OneInchSwapResponse({required this.dstAmount, required this.tx});

  factory OneInchSwapResponse.fromJson(Map<String, dynamic> json) =>
      _$OneInchSwapResponseFromJson(json);

  @JsonKey(name: "dstAmount")
  final BigInt dstAmount;
  @JsonKey(name: "tx")
  final OneInchSwapTransaction tx;
}

@JsonSerializable(createToJson: false)
class OneInchSwapTransaction {
  const OneInchSwapTransaction({required this.to, required this.data, required this.value});

  factory OneInchSwapTransaction.fromJson(Map<String, dynamic> json) =>
      _$OneInchSwapTransactionFromJson(json);

  @JsonKey(name: "to")
  final String to;
  @JsonKey(name: "data")
  final String data;
  @JsonKey(name: "value")
  final BigInt value;
}

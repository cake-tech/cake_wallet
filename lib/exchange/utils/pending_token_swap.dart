import "package:cw_core/amount/money.dart";
import "package:cw_core/pending_transaction.dart";

class PendingTokenSwap with PendingTransaction {
  PendingTokenSwap({
    required PendingTransaction approval,
    required Money estimatedFee,
    required Future<PendingTransaction> Function() send,
    required this.amount,
  }) : _approval = approval,
        _estimatedFee = estimatedFee,
        _send = send;

  final PendingTransaction _approval;
  final Money _estimatedFee;
  final Future<PendingTransaction> Function() _send;
  PendingTransaction? _sent;

  PendingTransaction get _current => _sent ?? _approval;

  @override
  final Money amount;

  @override
  Money get fee => _sent?.fee ?? _estimatedFee;

  @override
  String get id => _current.id;

  @override
  String get amountFormatted => amount.toString();

  @override
  String get hex => _current.hex;

  @override
  String? get evmTxHashFromRawHex => _current.evmTxHashFromRawHex;

  @override
  Future<void> commit() async => _sent = await _send();

  @override
  Future<Map<String, String>> commitUR() => throw UnimplementedError();
}
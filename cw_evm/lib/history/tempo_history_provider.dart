import "dart:convert";

import "package:cw_core/exceptions/cake_exception.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/utils/proxy_wrapper.dart";
import "package:cw_evm/evm_chain_transaction_model.dart";
import "package:cw_evm/history/evm_history_provider.dart";

class TempoHistoryProvider implements EvmHistoryProvider {
  static const _chainId = 4217;
  static const _feeManagerAddress = "0xfeec000000000000000000000000000000000000";
  static const _pageSize = 50;

  static const _maxPages = 10;

  late final client = ProxyWrapper().getHttpIOClient();

  @override
  String get name => "Tempo";

  @override
  bool covers(int chainId) => chainId == _chainId;

  @override
  Future<List<EVMChainTransactionModel>> transactions(int chainId, String address) async => [];

  @override
  Future<List<EVMChainTransactionModel>> internalTransactions(int chainId, String address) async =>
      [];

  @override
  Future<List<EVMChainTransactionModel>> tokenTransfers(
    int chainId,
    String address,
    String contractAddress,
  ) =>
      tokenTransfersForContracts(chainId, address, [contractAddress]);

  @override
  Future<List<EVMChainTransactionModel>> tokenTransfersForContracts(
    int chainId,
    String address,
    List<String> contractAddresses,
  ) async {
    if (contractAddresses.isEmpty) {
      return [];
    }

    final contracts = contractAddresses.map((contract) => contract.toLowerCase()).toSet();
    final rows = await _fetchTransfers(address);

    final feesByHash = {
      for (final row in rows)
        if (_isTo(_feeManagerAddress, row)) row["transactionHash"]: _feeInDollars(row),
    };

    return rows
        .where((row) => !_isTo(_feeManagerAddress, row))
        .map((row) => _tryParse(row, feesByHash[row["transactionHash"]] ?? BigInt.zero))
        .nonNulls
        .where((transfer) => contracts.contains(transfer.contractAddress))
        .toList();
  }

  bool _isTo(String address, Map<String, dynamic> row) =>
      (row["recipient"] as String?)?.toLowerCase() == address;

  BigInt _feeInDollars(Map<String, dynamic> row) {
    final amount = row["sourceAmount"] as Map<String, dynamic>?;
    final baseUnits = BigInt.tryParse(amount?["baseUnits"] as String? ?? "") ?? BigInt.zero;

    return baseUnits * BigInt.from(10).pow(12);
  }

  Future<List<Map<String, dynamic>>> _fetchTransfers(String address) async {
    final rows = <Map<String, dynamic>>[];
    String? cursor;

    for (int page = 0; page < _maxPages; page++) {
      final answer = await _fetchPage({
        "chainId": "$_chainId",
        "address": address,
        "limit": "$_pageSize",
        if (cursor != null) "cursor": cursor,
      });

      rows.addAll(answer.rows);
      cursor = answer.nextCursor;

      if (cursor == null) {
        break;
      }
    }

    return rows;
  }

  Future<({List<Map<String, dynamic>> rows, String? nextCursor})> _fetchPage(
    Map<String, String> params,
  ) async {
    final int statusCode;
    final dynamic decoded;

    try {
      final response = await client
          .get(Uri.https("api.tempo.xyz", "/v1/transfers", params))
          .timeout(const Duration(seconds: 30));

      statusCode = response.statusCode;
      decoded = jsonDecode(response.body);
    } catch (e) {
      throw ServerResponseException("$name transfers request failed: ${e.runtimeType}");
    }

    final rows = decoded is Map<String, dynamic> ? decoded["data"] : null;
    if (statusCode < 200 || statusCode >= 300 || rows is! List) {
      throw ServerResponseException("$name transfers failed: $statusCode");
    }

    return (
      rows: rows.whereType<Map<String, dynamic>>().toList(),
      nextCursor: (decoded as Map<String, dynamic>)["nextCursor"] as String?,
    );
  }

  EVMChainTransactionModel? _tryParse(Map<String, dynamic> row, BigInt fee) {
    try {
      final token = row["sourceToken"] as Map<String, dynamic>;
      final amount = row["sourceAmount"] as Map<String, dynamic>;

      return EVMChainTransactionModel(
        date: DateTime.parse(row["timestamp"] as String).toLocal(),
        hash: row["transactionHash"] as String,
        from: (row["sender"] as String).toLowerCase(),
        to: (row["recipient"] as String).toLowerCase(),
        amount: BigInt.parse(amount["baseUnits"] as String),
        gasUsed: 1,
        gasPrice: fee,
        contractAddress: (token["address"] as String).toLowerCase(),
        confirmations: 1,
        blockNumber: row["blockNumber"] as int,
        tokenSymbol: token["symbol"] as String,
        tokenDecimal: token["decimals"] as int,
        isError: false,
        input: "",
        chainId: _chainId,
      );
    } catch (e) {
      printV("$name skipped transfer ${row["transactionHash"] ?? ""}: $e");
      return null;
    }
  }
}

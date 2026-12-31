import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/erc20_token.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/node.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/utils/proxy_wrapper.dart';
import "package:cw_evm/contract/multicall3.dart";
import 'package:cw_evm/evm_chain_transaction_model.dart';
import 'package:cw_evm/evm_chain_transaction_priority.dart';
import 'package:cw_evm/evm_erc20_balance.dart';
import 'package:cw_evm/pending_evm_chain_transaction.dart';
import 'package:cw_evm/.secrets.g.dart' as secrets;
import 'package:cw_evm/utils/evm_chain_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:hex/hex.dart' as hex;
import "package:web3dart/json_rpc.dart" show RPCError;
import 'package:web3dart/web3dart.dart';

import '../contract/erc20.dart';

class EVMChainClient {
  late final client = ProxyWrapper().getHttpIOClient();
  Web3Client? _client;
  final int _chainId;
  bool? _isMulticallDeployed;

  EVMChainClient({required int chainId}) : _chainId = chainId;

  static const _maxEtherscanRows = 10000;

  //! Can be overridden by child classes

  int get chainId => _chainId;

  Future<List<EVMChainTransactionModel>> fetchTransactions(String address,
      {String? contractAddress}) async {
    final rows = await _fetchAccountRows(
      address,
      action: contractAddress != null ? "tokentx" : "txlist",
      contractAddress: contractAddress,
    );

    return _parseAccountRows(rows, address, isNativeTransfers: contractAddress == null);
  }

  Future<List<EVMChainTransactionModel>> fetchTokenTransactions(
    String address,
    List<String> contractAddresses,
  ) async {
    if (contractAddresses.isEmpty) {
      return [];
    }

    final rows = await _fetchAccountRows(address, action: "tokentx");

    if (rows.length >= _maxEtherscanRows) {
      final transactions = <EVMChainTransactionModel>[];
      for (final contractAddress in contractAddresses) {
        transactions.addAll(await fetchTransactions(address, contractAddress: contractAddress));
      }

      return transactions;
    }

    return [
      for (final contractAddress in contractAddresses)
        ..._parseAccountRows(
          rows
              .where(
                (row) =>
                    (row["contractAddress"] as String?)?.toLowerCase() ==
                    contractAddress.toLowerCase(),
              )
              .toList(),
          address,
          isNativeTransfers: false,
        ),
    ];
  }

  Future<List<dynamic>> _fetchAccountRows(
    String address, {
    required String action,
    String? contractAddress,
  }) async {
    if (secrets.etherScanApiKey.isEmpty) {
      printV("Etherscan API key is empty, cannot fetch transactions");
      return [];
    }

    final int statusCode;
    final dynamic result;

    try {
      /// when adding new chains, make sure they are supported by the same api through https://docs.etherscan.io/supported-chains
      final response = await client.get(Uri.https("api.etherscan.io", "/v2/api", {
        "chainid": "$chainId",
        "module": "account",
        "action": action,
        if (contractAddress != null) "contractaddress": contractAddress,
        "address": address,
        "apikey": secrets.etherScanApiKey,
      }));

      statusCode = response.statusCode;
      result = (json.decode(response.body) as Map<String, dynamic>)["result"];
    } catch (e) {
      throw ServerResponseException("Etherscan $action request failed: ${e.runtimeType}");
    }

    if (statusCode < 200 || statusCode >= 300 || result is! List) {
      throw ServerResponseException(
        "Etherscan $action failed: ${result is String ? result : statusCode}",
      );
    }

    return result;
  }

  List<EVMChainTransactionModel> _parseAccountRows(
    List<dynamic> rows,
    String address, {
    required bool isNativeTransfers,
  }) {
    rows.removeWhere((e) => e["value"] == "0");

    // Filter out spam native transactions below 0.00001 ETH (10000000000000 wei)
    if (isNativeTransfers) {
      final spamThresholdWei = BigInt.from(10000000000000);
      rows.removeWhere((e) {
        try {
          final value = BigInt.parse(e["value"] as String? ?? "0");
          final isIncoming = e["to"]?.toLowerCase() == address.toLowerCase() &&
              e["from"]?.toLowerCase() != address.toLowerCase();
          return isIncoming && value < spamThresholdWei;
        } catch (_) {
          return false;
        }
      });
    }

    // Merge split transfers (same hash + same token)
    final Map<String, Map<String, dynamic>> mergedMap = {};
    for (final tx in rows) {
      final hash = tx["hash"];
      final key = "${hash}_${tx["contractAddress"] ?? ""}";

      if (mergedMap.containsKey(key)) {
        try {
          final currentNet = getNetFlow(mergedMap[key]!, address);
          final newNet = getNetFlow(tx as Map<String, dynamic>, address);
          final totalNet = currentNet + newNet;

          mergedMap[key]!["value"] = totalNet.abs().toString();
          if (totalNet < BigInt.zero) {
            mergedMap[key]!["from"] = address;
          } else {
            mergedMap[key]!["to"] = address;
            mergedMap[key]!["from"] = "";
          }
        } catch (e) {
          printV("Error merging transaction values: $e");
        }
      } else {
        mergedMap[key] = Map<String, dynamic>.from(tx as Map<dynamic, dynamic>);
      }
    }

    final mergedList = mergedMap.values.toList();

    final symbol = EVMChainUtils.getFeeCurrency(chainId);

    return mergedList.map((e) => EVMChainTransactionModel.fromJson(e, symbol, chainId)).toList();
  }

  BigInt getNetFlow(Map<String, dynamic> txData, String address) {
    final val = BigInt.parse(txData['value'] as String? ?? '0');
    final isIncoming = txData['to']?.toLowerCase() == address.toLowerCase();
    final isOutgoing = txData['from']?.toLowerCase() == address.toLowerCase();

    if (isIncoming && !isOutgoing) return val;
    if (isOutgoing && !isIncoming) return -val;
    return BigInt.zero;
  }

  Future<List<EVMChainTransactionModel>> fetchInternalTransactions(String address) async {
    final rows = await _fetchAccountRows(address, action: "txlistinternal");
    final symbol = EVMChainUtils.getFeeCurrency(chainId);

    return rows
        .map((e) => EVMChainTransactionModel.fromJson(e as Map<String, dynamic>, symbol, chainId))
        .toList();
  }

  Uint8List prepareSignedTransactionForSending(Uint8List signedTransaction) => signedTransaction;

  //! Common methods across all child classes

  bool connect(Node node) {
    try {
      Uri? rpcUri;
      bool isModifiedNodeUri = false;
      final nodeHost = Uri.parse("https://${node.uriRaw}").host;
      final pathSegments =
          (node.path ?? "").split("/").where((segment) => segment.isNotEmpty).toList();

      if (nodeHost.endsWith(".nownodes.io") && pathSegments.isEmpty) {
        isModifiedNodeUri = true;
        String nowNodeApiKey = secrets.nowNodesApiKey;

        if (nowNodeApiKey.isEmpty) {
          printV("NowNodes API key is empty, cannot connect to ${node.uriRaw}");
          return false;
        }

        rpcUri = Uri.https(node.uriRaw, '/$nowNodeApiKey');
      } else if (nodeHost.endsWith(".g.alchemy.com") &&
          (pathSegments.isEmpty || (pathSegments.length == 1 && pathSegments.first == "v2"))) {
        isModifiedNodeUri = true;
        String alchemyApiKey = "";

        if (alchemyApiKey.isEmpty) {
          printV("Alchemy API key is empty, cannot connect to ${node.uriRaw}");
          return false;
        }

        rpcUri = Uri.https(node.uriRaw, "/v2/$alchemyApiKey");
      }

      _client = Web3Client(isModifiedNodeUri ? rpcUri!.toString() : node.uri.toString(), client);

      return true;
    } catch (e) {
      printV('Error connecting to node ${node.uriRaw}: ${e.toString()}');
      return false;
    }
  }

  void setListeners(EthereumAddress userAddress, Function() onNewTransaction) async {
    // _client?.pendingTransactions().listen((transactionHash) async {
    //   final transaction = await _client!.getTransactionByHash(transactionHash);
    //
    //   if (transaction.from.hex == userAddress || transaction.to?.hex == userAddress) {
    //     onNewTransaction();
    //   }
    // });
  }

  Future<EtherAmount> getBalance(EthereumAddress address) async {
    try {
      return await _client!.getBalance(address);
    } catch (_) {
      rethrow;
    }
  }

  Future<int> getGasUnitPrice() async {
    try {
      final gasPrice = await _client!.getGasPrice();

      return gasPrice.getInWei.toInt();
    } catch (e) {
      printV('Error getting gas unit price: ${e.toString()}');
      rethrow;
    }
  }

  Future<int?> getGasBaseFee() async {
    try {
      final blockInfo = await _client!.getBlockInformation(isContainFullObj: false);
      final baseFee = blockInfo.baseFeePerGas;

      return baseFee?.getInWei.toInt();
    } catch (e) {
      printV('Error getting gas base fee: ${e.toString()}');
      return null;
    }
  }

  Future<int> getEstimatedGasUnitsForTransaction({
    required EthereumAddress toAddress,
    required EthereumAddress senderAddress,
    required EtherAmount value,
    String? contractAddress,
    EtherAmount? gasPrice,
    EtherAmount? maxFeePerGas,
    Uint8List? data,
  }) async {
    try {
      if (contractAddress == null) {
        final estimatedGas = await _client!.estimateGas(
          sender: senderAddress,
          to: toAddress,
          value: value,
          data: data,
        );

        return estimatedGas.toInt();
      } else {
        final contract = DeployedContract(
          ethereumContractAbi,
          EthereumAddress.fromHex(contractAddress),
        );

        final transfer = contract.function('transfer');

        // Estimate gas units
        final gasEstimate = await _client!.estimateGas(
          sender: senderAddress,
          to: EthereumAddress.fromHex(contractAddress),
          data: data ??
              transfer.encodeCall([
                toAddress,
                value.getInWei,
              ]),
        );

        return gasEstimate.toInt();
      }
    } catch (_) {
      return 0;
    }
  }

  Uint8List getEncodedDataForApprovalTransaction({
    required EthereumAddress toAddress,
    required EtherAmount value,
    required EthereumAddress contractAddress,
  }) {
    final contract = DeployedContract(ethereumContractAbi, contractAddress);

    final approve = contract.function('approve');

    return approve.encodeCall([
      toAddress,
      value.getInWei,
    ]);
  }

  Future<PendingEVMChainTransaction> signTransaction({
    required Credentials privateKey,
    required String toAddress,
    required Money amount,
    required Money gasFee,
    required int estimatedGasUnits,
    required int maxFeePerGas,
    required EVMChainTransactionPriority? priority,
    required CryptoCurrency currency,
    required String feeCurrency,
    String? contractAddress,
    String? data,
    int? gasPrice,
    bool useBlinkProtection = true,
  }) async {
    assert(currency == CryptoCurrency.eth ||
        currency == CryptoCurrency.maticpoly ||
        currency == CryptoCurrency.baseEth ||
        currency == CryptoCurrency.arbEth ||
        currency == CryptoCurrency.bnb ||
        currency == CryptoCurrency.robEth ||
        contractAddress != null);

    final isNativeToken = [
      CryptoCurrency.eth,
      CryptoCurrency.maticpoly,
      CryptoCurrency.baseEth,
      CryptoCurrency.arbEth,
      CryptoCurrency.bnb,
      CryptoCurrency.robEth
    ].contains(currency);

    // Get nonce with "pending" block tag to include pending transactions
    // This prevents "Nonce too low" errors when sending multiple transactions quickly
    final nonce = await _client!.getTransactionCount(
      privateKey.address,
      atBlock: const BlockNum.pending(),
    );

    final Transaction transaction = createTransaction(
      from: privateKey.address,
      to: EthereumAddress.fromHex(toAddress),
      maxPriorityFeePerGas:
          priority != null ? EtherAmount.fromInt(EtherUnit.gwei, priority.tip) : null,
      amount: isNativeToken ? EtherAmount.inWei(amount.amount) : EtherAmount.zero(),
      data: data != null ? hexToBytes(data) : null,
      maxGas: estimatedGasUnits,
      maxFeePerGas: EtherAmount.fromInt(EtherUnit.wei, maxFeePerGas),
      gasPrice: gasPrice != null ? EtherAmount.fromInt(EtherUnit.wei, gasPrice) : null,
      nonce: nonce,
    );

    Uint8List signedTransaction;

    final Function _sendTransaction;

    if (isNativeToken) {
      signedTransaction = await _client!.signTransaction(privateKey, transaction, chainId: chainId);
    } else {
      final erc20 = ERC20(
        client: _client!,
        address: EthereumAddress.fromHex(contractAddress!),
        chainId: chainId,
      );

      signedTransaction = await erc20.transfer(
        EthereumAddress.fromHex(toAddress),
        amount.amount,
        credentials: privateKey,
        transaction: transaction,
      );
    }

    _sendTransaction = () async =>
        await sendTransaction(signedTransaction, useBlinkProtection: useBlinkProtection);

    return PendingEVMChainTransaction(
      signedTransaction: prepareSignedTransactionForSending(signedTransaction),
      amount: amount,
      fee: gasFee,
      sendTransaction: _sendTransaction,
    );
  }

  Future<PendingEVMChainTransaction> signApprovalTransaction({
    required Credentials privateKey,
    required String spender,
    required Money amount,
    required Money gasFee,
    required int estimatedGasUnits,
    required int maxFeePerGas,
    required EVMChainTransactionPriority? priority,
    required String contractAddress,
    int? gasPrice,
    bool useBlinkProtection = true,
  }) async {
    final nonce = await _client!.getTransactionCount(
      privateKey.address,
      atBlock: const BlockNum.pending(),
    );

    final Transaction transaction = createTransaction(
      from: privateKey.address,
      to: EthereumAddress.fromHex(contractAddress),
      maxPriorityFeePerGas:
          priority != null ? EtherAmount.fromInt(EtherUnit.gwei, priority.tip) : null,
      amount: EtherAmount.zero(),
      maxGas: estimatedGasUnits,
      maxFeePerGas: EtherAmount.fromInt(EtherUnit.wei, maxFeePerGas),
      gasPrice: gasPrice != null ? EtherAmount.fromInt(EtherUnit.wei, gasPrice) : null,
      nonce: nonce,
    );

    final erc20 = ERC20(
      client: _client!,
      address: EthereumAddress.fromHex(contractAddress),
      chainId: chainId,
    );

    final signedTransaction = await erc20.approve(
      EthereumAddress.fromHex(spender),
      amount.amount,
      credentials: privateKey,
      transaction: transaction,
    );

    return PendingEVMChainTransaction(
      signedTransaction: prepareSignedTransactionForSending(signedTransaction),
      amount: amount,
      fee: gasFee,
      sendTransaction: () =>
          sendTransaction(signedTransaction, useBlinkProtection: useBlinkProtection),
      isInfiniteApproval: amount.amount.toRadixString(16) ==
          'ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff',
    );
  }

  Transaction createTransaction({
    required EthereumAddress from,
    required EthereumAddress to,
    required EtherAmount amount,
    EtherAmount? maxPriorityFeePerGas,
    EtherAmount? gasPrice,
    EtherAmount? maxFeePerGas,
    Uint8List? data,
    int? maxGas,
    int? nonce,
  }) {
    return Transaction(
      from: from,
      to: to,
      maxPriorityFeePerGas: maxPriorityFeePerGas,
      value: amount,
      data: data,
      maxGas: maxGas,
      gasPrice: gasPrice,
      maxFeePerGas: maxFeePerGas,
      nonce: nonce,
    );
  }

  String _blinkUrl(String apiKey) => 'https://eth.blinklabs.xyz/v1/$apiKey';

  Future<String> sendTransaction(
    Uint8List signedTransaction, {
    bool useBlinkProtection = false,
  }) async {
    final prepared = prepareSignedTransactionForSending(signedTransaction);

    if (useBlinkProtection && secrets.blinkApiKey.isNotEmpty) {
      final blinkClient = Web3Client(_blinkUrl(secrets.blinkApiKey), client);
      try {
        return await blinkClient.sendRawTransaction(prepared);
      } catch (e) {
        printV('Blink failed, retrying without Blink: $e');
        return await _client!.sendRawTransaction(prepared);
      } finally {
        await blinkClient.dispose();
      }
    }

    return await _client!.sendRawTransaction(prepared);
  }

  Future getTransactionDetails(String transactionHash) async {
    // Wait for the transaction receipt to become available
    TransactionReceipt? receipt;
    while (receipt == null) {
      receipt = await _client!.getTransactionReceipt(transactionHash);
      await Future.delayed(const Duration(seconds: 1));
    }

    // Print the receipt information
    log('Transaction Hash: ${receipt.transactionHash}');
    log('Block Hash: ${receipt.blockHash}');
    log('Block Number: ${receipt.blockNumber}');
    log('Gas Used: ${receipt.gasUsed}');

    /*
      Transaction Hash: [112, 244, 4, 238, 89, 199, 171, 191, 210, 236, 110, 42, 185, 202, 220, 21, 27, 132, 123, 221, 137, 90, 77, 13, 23, 43, 12, 230, 93, 63, 221, 116]
      I/flutter ( 4474): Block Hash: [149, 44, 250, 119, 111, 104, 82, 98, 17, 89, 30, 190, 25, 44, 218, 118, 127, 189, 241, 35, 213, 106, 25, 95, 195, 37, 55, 131, 185, 180, 246, 200]
      I/flutter ( 4474): Block Number: 17120242
      I/flutter ( 4474): Gas Used: 21000
    */

    // Wait for the transaction receipt to become available
    TransactionInformation? transactionInformation;
    while (transactionInformation == null) {
      log("********************************");
      transactionInformation = await _client!.getTransactionByHash(transactionHash);
      await Future.delayed(const Duration(seconds: 1));
    }
    // Print the receipt information
    log('Transaction Hash: ${transactionInformation.hash}');
    log('Block Hash: ${transactionInformation.blockHash}');
    log('Block Number: ${transactionInformation.blockNumber}');
    log('Gas Used: ${transactionInformation.gas}');

    /*
      Transaction Hash: 0x70f404ee59c7abbfd2ec6e2ab9cadc151b847bdd895a4d0d172b0ce65d3fdd74
      I/flutter ( 4474): Block Hash: 0x952cfa776f68526211591ebe192cda767fbdf123d56a195fc3253783b9b4f6c8
      I/flutter ( 4474): Block Number: 17120242
      I/flutter ( 4474): Gas Used: 53000
    */
  }

  Future<Map<CryptoCurrency, EVMChainERC20Balance>> fetchBalances(
    EthereumAddress address, {
    required CryptoCurrency nativeCurrency,
    required List<Erc20Token> tokens,
  }) async {
    final multicall = Multicall3(client: _client!);

    try {
      if (_isMulticallDeployed ??= await multicall.isDeployed()) {
        return await _fetchBalancesInOneCall(
          multicall,
          address,
          nativeCurrency: nativeCurrency,
          tokens: tokens,
        );
      }
    } on RPCError catch (e) {
      // either of thing means the node is rate limiting us
      if (e.errorCode == 429 || e.errorCode == -32005) {
        rethrow;
      }

      printV("Could not read the balances in one call: $e");
    }

    return _fetchBalancesOneByOne(address, nativeCurrency: nativeCurrency, tokens: tokens);
  }

  Future<Map<CryptoCurrency, EVMChainERC20Balance>> _fetchBalancesInOneCall(
    Multicall3 multicall,
    EthereumAddress address, {
    required CryptoCurrency nativeCurrency,
    required List<Erc20Token> tokens,
  }) async {
    final balanceOfCall = ethereumContractAbi.functions
        .firstWhere((function) => function.name == "balanceOf")
        .encodeCall([address]);

    final calls = {nativeCurrency: multicall.nativeBalanceCall(address)};

    for (final token in tokens) {
      try {
        calls[token] = (EthereumAddress.fromHex(token.contractAddress), balanceOfCall);
      } catch (e) {
        printV("Skipping ${token.title}, invalid contract address: $e");
      }
    }

    final amounts = await multicall.readAmounts(calls.values.toList());

    final balances = <CryptoCurrency, EVMChainERC20Balance>{};
    for (final (index, currency) in calls.keys.indexed) {
      final amount = amounts[index];

      if (amount != null) {
        balances[currency] = EVMChainERC20Balance(Money(amount, currency));
      }
    }

    return balances;
  }

  Future<Map<CryptoCurrency, EVMChainERC20Balance>> _fetchBalancesOneByOne(
    EthereumAddress address, {
    required CryptoCurrency nativeCurrency,
    required List<Erc20Token> tokens,
  }) async {
    final balances = <CryptoCurrency, EVMChainERC20Balance>{};

    try {
      final nativeBalance = await getBalance(address);
      balances[nativeCurrency] =
          EVMChainERC20Balance(Money(nativeBalance.getInWei, nativeCurrency));
    } catch (e) {
      printV("Error fetching ${nativeCurrency.title} balance: ${e.runtimeType}");
    }

    for (final token in tokens) {
      try {
        balances[token] = await fetchERC20Balances(address, token);
      } catch (e) {
        printV("Error fetching ${token.title} balance: ${e.runtimeType}");
      }
    }

    return balances;
  }

  Future<EVMChainERC20Balance> fetchERC20Balances(
    EthereumAddress userAddress,
    Erc20Token token, {
    bool throwOnHostUnreachable = false,
  }) async {
    try {
      final erc20 =
          ERC20(address: EthereumAddress.fromHex(token.contractAddress), client: _client!);
      final balance = await erc20.balanceOf(userAddress);

      return EVMChainERC20Balance(Money(balance, token));
    } on RangeError catch (_) {
      throw BadCurrencyException('Invalid token contract for this network.', token);
    } catch (e) {
      if (!throwOnHostUnreachable && e.toString().contains("hostUnreachable")) {
        return EVMChainERC20Balance(Money.zero(token));
      }
      throw ServerResponseException('Could not fetch balances: ${e.toString()}');
    }
  }

  Future<Erc20Token?> getErc20Token(String contractAddress, String? chainName) async {
    try {
      if (chainName != null) {
        final token = await getErc20TokenFromMoralis(contractAddress, chainName);

        if (token != null && token.name.isNotEmpty && token.symbol.isNotEmpty) {
          return token;
        }
      }

      return await getErcTokenInfoFromNode(contractAddress);
    } catch (e) {
      try {
        return await getErcTokenInfoFromNode(contractAddress);
      } catch (e) {
        return null;
      }
    }
  }

  Future<Erc20Token?> getErc20TokenFromMoralis(String contractAddress, String chainName) async {
    if (secrets.moralisApiKey.isEmpty) {
      printV('Moralis API key is empty, cannot fetch token info');
      return null;
    }
    final uri = Uri.https(
      'deep-index.moralis.io',
      '/api/v2.2/erc20/metadata',
      {
        "chain": chainName,
        "addresses": contractAddress,
      },
    );

    final response = await client.get(
      uri,
      headers: {
        "Accept": "application/json",
        "X-API-Key": secrets.moralisApiKey,
      },
    );

    final decodedResponse = jsonDecode(response.body)[0] as Map<String, dynamic>;

    final symbol = (decodedResponse['symbol'] ?? '') as String;
    String filteredSymbol = symbol.replaceFirst(RegExp('^\\\$'), '');

    final name = (decodedResponse['name'] ?? '').toString();
    final decimal = (decodedResponse['decimals'] ?? '0') as String;
    final iconPath = (decodedResponse['logo'] ?? '') as String;

    return Erc20Token(
      name: name,
      symbol: filteredSymbol,
      contractAddress: contractAddress,
      decimal: int.tryParse(decimal) ?? 0,
      iconPath: iconPath,
    );
  }

  Future<Erc20Token?> getErcTokenInfoFromNode(String contractAddress) async {
    final erc20 = ERC20(address: EthereumAddress.fromHex(contractAddress), client: _client!);
    final name = await erc20.name();
    final symbol = await erc20.symbol();
    final decimal = await erc20.decimals();

    return Erc20Token(
      name: name,
      symbol: symbol,
      contractAddress: contractAddress,
      decimal: decimal.toInt(),
    );
  }

  Future<List<MoralisWalletTokenBalance>> fetchWalletTokensFromMoralis(
    String address,
    String chainName,
  ) async {
    try {
      if (secrets.moralisApiKey.isEmpty) {
        printV('Moralis API key is empty, cannot fetch wallet tokens');
        return [];
      }

      const maxPages = 3;
      String? cursor;
      int pageCount = 0;
      final List<MoralisWalletTokenBalance> tokens = [];

      do {
        final params = <String, String>{
          "chain": chainName,
          if (cursor != null && cursor.isNotEmpty) "cursor": cursor,
        };

        final uri = Uri.https(
          'deep-index.moralis.io',
          '/api/v2.2/wallets/$address/tokens',
          params,
        );

        final response = await client.get(
          uri,
          headers: {
            "Accept": "application/json",
            "X-API-Key": secrets.moralisApiKey,
          },
        );

        if (response.statusCode < 200 || response.statusCode >= 300) {
          printV('Moralis API returned invalid status code: ${response.statusCode}');
          return tokens;
        }

        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) return tokens;

        final result = decoded['result'];
        if (result is! List) return tokens;

        for (final item in result) {
          if (item is! Map<String, dynamic>) continue;
          final tokenData = item;

          final nativeRaw = tokenData['native_token'];
          final nativeToken =
              nativeRaw is bool ? nativeRaw : (nativeRaw?.toString().toLowerCase() == 'true');
          if (nativeToken) continue;

          final balanceStr = tokenData['balance'] as String? ?? '0';
          final balanceWei = BigInt.tryParse(balanceStr) ?? BigInt.zero;
          if (balanceWei == BigInt.zero) continue;

          final contractAddress = (tokenData['token_address'] as String? ?? '').toLowerCase();
          final name = (tokenData['name'] as String? ?? '').toString();
          final symbol = (tokenData['symbol'] as String? ?? '').toString();
          final symbolFiltered = symbol.replaceFirst(RegExp('^\\\$'), '');

          final decimalsRaw = tokenData['decimals'];
          final decimals =
              decimalsRaw is int ? decimalsRaw : int.tryParse(decimalsRaw.toString()) ?? 18;

          final logo = tokenData['logo'] as String?;
          final thumbnail = tokenData['thumbnail'] as String?;
          final iconUrl = logo ?? thumbnail;

          final possibleSpamRaw = tokenData['possible_spam'];
          final possibleSpam = possibleSpamRaw is bool
              ? possibleSpamRaw
              : (possibleSpamRaw?.toString().toLowerCase() == 'true');

          final verifiedContractRaw = tokenData['verified_contract'];
          final verifiedContract = verifiedContractRaw is bool
              ? verifiedContractRaw
              : (verifiedContractRaw?.toString().toLowerCase() == 'true');

          final usdPriceRaw = tokenData['usd_price'];
          final double? usdPrice = usdPriceRaw is num
              ? usdPriceRaw.toDouble()
              : (usdPriceRaw is String ? double.tryParse(usdPriceRaw) : null);

          final usdValueRaw = tokenData['usd_value'];
          final double? usdValue = usdValueRaw is num
              ? usdValueRaw.toDouble()
              : (usdValueRaw is String ? double.tryParse(usdValueRaw) : null);

          final securityRaw = tokenData['security_score'];
          final int? securityScore = securityRaw is int
              ? securityRaw
              : (securityRaw is num
                  ? securityRaw.toInt()
                  : (securityRaw is String ? int.tryParse(securityRaw) : null));

          tokens.add(
            MoralisWalletTokenBalance(
              contractAddress: contractAddress,
              name: name,
              symbol: symbolFiltered,
              decimals: decimals,
              iconUrl: iconUrl,
              balanceWei: balanceWei,
              possibleSpam: possibleSpam,
              verifiedContract: verifiedContract,
              usdPrice: usdPrice,
              usdValue: usdValue,
              securityScore: securityScore,
            ),
          );
        }

        final nextCursor = decoded['cursor'];
        cursor = nextCursor is String && nextCursor.isNotEmpty ? nextCursor : null;
        pageCount++;
      } while (cursor != null && pageCount < maxPages);

      return tokens;
    } catch (e, stackTrace) {
      printV('Error fetching wallet tokens from Moralis: ${e.toString()}');
      printV('Stack trace: ${stackTrace.toString()}');
      return [];
    }
  }

  Uint8List hexToBytes(String hexString) {
    return Uint8List.fromList(
        hex.HEX.decode(hexString.startsWith('0x') ? hexString.substring(2) : hexString));
  }

  void stop() {
    _client?.dispose();
  }

  Web3Client? getWeb3Client() {
    return _client;
  }

// Future<int> _getDecimalPlacesForContract(DeployedContract contract) async {
//     final String abi = await rootBundle.loadString("assets/abi_json/erc20_abi.json");
//     final contractAbi = ContractAbi.fromJson(abi, "ERC20");
//
//     final contract = DeployedContract(
//       contractAbi,
//       EthereumAddress.fromHex(_erc20Currencies[erc20Currency]!),
//     );
//     final decimalsFunction = contract.function('decimals');
//     final decimals = await _client!.call(
//       contract: contract,
//       function: decimalsFunction,
//       params: [],
//     );
//
//     int exponent = int.parse(decimals.first.toString());
//     return exponent;
//   }
}

class MoralisWalletTokenBalance {
  final String contractAddress;
  final String name;
  final String symbol;
  final int decimals;
  final String? iconUrl;
  final BigInt balanceWei;
  final bool possibleSpam;
  final bool verifiedContract;
  final double? usdPrice;
  final double? usdValue;
  final int? securityScore;

  MoralisWalletTokenBalance({
    required this.contractAddress,
    required this.name,
    required this.symbol,
    required this.decimals,
    this.iconUrl,
    required this.balanceWei,
    required this.possibleSpam,
    required this.verifiedContract,
    this.usdPrice,
    this.usdValue,
    this.securityScore,
  });
}

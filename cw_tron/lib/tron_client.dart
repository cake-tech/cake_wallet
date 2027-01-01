import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/currency.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/node.dart';
import 'package:cw_core/utils/proxy_wrapper.dart';
import 'package:cw_tron/default_tron_tokens.dart';
import 'package:cw_tron/pending_tron_transaction.dart';
import 'package:cw_tron/tron_abi.dart';
import 'package:cw_tron/tron_balance.dart';
import "package:cw_tron/tron_fee_estimate.dart";
import 'package:cw_tron/tron_http_provider.dart';
import 'package:cw_core/tron_token.dart';
import 'package:cw_tron/tron_transaction_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '.secrets.g.dart' as secrets;
import 'package:on_chain/on_chain.dart';

class TronClient {
  late final client = ProxyWrapper().getHttpIOClient();

  TronProvider? _provider;

  static const _historyRequestTimeout = Duration(seconds: 30);

  Future<List<TronTransactionModel>> fetchTransactions(String address) async {
    final rows = await _fetchHistoryRows("/v1/accounts/$address/transactions");

    return rows.map(TronTransactionModel.fromJson).toList();
  }

  Future<List<TronTRC20TransactionModel>> fetchTrc20ExcludedTransactions(String address) async {
    final rows = await _fetchHistoryRows("/v1/accounts/$address/transactions/trc20");

    return rows
        .where((row) => row["type"] == "Transfer")
        .map(TronTRC20TransactionModel.fromJson)
        .toList();
  }

  Future<List<Map<String, dynamic>>> _fetchHistoryRows(String path) async {
    final response = await client.get(
      Uri.https(
        "api.trongrid.io",
        path,
        {
          "only_confirmed": "true",
          "limit": "200",
        },
      ),
      headers: {
        "Content-Type": "application/json",
        "TRON-PRO-API-KEY": secrets.tronGridApiKey,
      },
    ).timeout(_historyRequestTimeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ServerResponseException("TronGrid history failed: ${response.statusCode}");
    }

    final jsonResponse = json.decode(response.body) as Map<String, dynamic>;

    if (jsonResponse["status"] == false) {
      throw const ServerResponseException("TronGrid history failed");
    }

    return (jsonResponse["data"] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  bool connect(Node node) {
    try {
      final formattedUrl = '${node.isSSL ? 'https' : 'http'}://${node.uriRaw}';
      _provider = TronProvider(TronHTTPProvider(url: formattedUrl));

      return true;
    } catch (e) {
      return false;
    }
  }

  Future<BigInt> getBalance(TronAddress address) async {
    final accountDetails = await _provider!.request(TronRequestGetAccount(address: address));

    return accountDetails?.balance ?? BigInt.zero;
  }

  Future<TronFeeEstimate> getFeeEstimate(
    TransactionRaw rawTransaction,
    TronAddress address,
    TronAddress receiverAddress, {
    int energyUsed = 0,
    bool isEstimatedFeeFlow = false,
    bool isActivation = false,
    bool throwOnError = false,
  }) async {
    try {
      // Get the tron chain parameters.
      final chainParams = await _provider!.request(TronRequestGetChainParameters());

      final bandWidthInSun = chainParams.getTransactionFee!;
      log('BandWidth In Sun: $bandWidthInSun');

      final energyInSun = chainParams.getEnergyFee!;
      log('Energy In Sun: $energyInSun');

      final fakeTransaction = Transaction(
        rawData: rawTransaction,
        signature: [Uint8List(65)],
      );

      // Calculate the total size of the fake transaction, considering the required network overhead.
      final transactionSize = fakeTransaction.length + 64;

      // Assign the calculated size to the variable representing the required bandwidth.
      final neededBandWidth = transactionSize;
      log('Initial Needed Bandwidth: $neededBandWidth');
      log("Initial Needed Energy: $energyUsed");

      // Fetch account resources to assess the available bandwidth and energy
      final accountResource =
          await _provider!.request(TronRequestGetAccountResource(address: address));

      final availableEnergy = accountResource.howManyEnergy.toInt();
      log("Account resource energy: $availableEnergy");

      // The network takes the bandwidth from one pool that covers the whole transaction.
      // It does not add staked and free bandwidth together.
      final stakedBandwidth = (accountResource.netLimit - accountResource.netUsed).toInt();
      final freeBandwidth = (accountResource.freeNetLimit - accountResource.freeNetUsed).toInt();
      log("Account resource bandwidth: staked $stakedBandwidth, free $freeBandwidth");

      final isCoveredByStake = stakedBandwidth >= neededBandWidth;
      final isBandwidthCovered = isCoveredByStake || freeBandwidth >= neededBandWidth;

      // Creating the receiver's account has its own bandwidth fee, and free bandwidth cannot pay it.
      final activationFee = isActivation
          ? chainParams.getCreateNewAccountFeeInSystemContract! +
              (isCoveredByStake ? 0 : chainParams.getCreateAccountFee!)
          : 0;

      final feeEstimate = TronFeeEstimate.calculate(
        energyUsed: energyUsed,
        availableEnergy: availableEnergy,
        energyPrice: energyInSun.toInt(),
        bandwidthUsed: neededBandWidth,
        isBandwidthBurned: !isActivation && (isEstimatedFeeFlow || !isBandwidthCovered),
        bandwidthPrice: bandWidthInSun,
        activationFee: activationFee,
        memoFee: rawTransaction.data != null ? chainParams.getMemoFee! : 0,
      );

      log("Fee limit: ${feeEstimate.feeLimit}");
      log("Estimated burn: ${feeEstimate.estimatedBurn}");

      return feeEstimate;
    } catch (e) {
      log("Tron fee estimate failed: $e");
      if (throwOnError) {
        rethrow;
      }
      return const TronFeeEstimate.zero();
    }
  }

  /// The node answers `{}` for an address that never received TRX. Sending TRX creates the account.
  Future<bool> _isAccountActive(TronAddress address) async {
    // TronAccountModel cannot parse the account of a contract, so this reads the plain answer.
    final account = await _provider!.rpc.post(TronRequestGetAccount(address: address).toRequest(0));

    // An error body also arrives as JSON, and must not pass for an existing account.
    if (account.isNotEmpty && account["address"] == null) {
      throw const ServerResponseException("Tron account lookup failed");
    }

    return account.isNotEmpty;
  }

  Future<int> getEstimatedFee(TronAddress ownerAddress) async {
    const constantAmount = '1000';
    // Fetch the latest Tron block
    final block = await _provider!.request(TronRequestGetNowBlock());

    // Create the transfer contract
    final contract = TransferContract(
      amount: TronHelper.toSun(constantAmount),
      ownerAddress: ownerAddress,
      toAddress: ownerAddress,
    );

    // Prepare the contract parameter for the transaction.
    final parameter = Any(typeUrl: contract.typeURL, value: contract);

    // Create a TransactionContract object with the contract type and parameter.
    final transactionContract =
        TransactionContract(type: contract.contractType, parameter: parameter);

    // Set the transaction expiration time (maximum 24 hours)
    final expireTime = DateTime.now().add(const Duration(minutes: 30));

    // Create a raw transaction
    TransactionRaw rawTransaction = TransactionRaw(
      refBlockBytes: block.blockHeader.rawData.refBlockBytes,
      refBlockHash: block.blockHeader.rawData.refBlockHash,
      expiration: BigInt.from(expireTime.millisecondsSinceEpoch),
      contract: [transactionContract],
      timestamp: block.blockHeader.rawData.timestamp,
    );

    final feeEstimate = await getFeeEstimate(
      rawTransaction,
      ownerAddress,
      ownerAddress,
      isEstimatedFeeFlow: true,
    );
    final estimatedFee = feeEstimate.estimatedBurn;

    return estimatedFee;
  }

  Future<int> getTRCEstimatedFee(TronAddress ownerAddress) async {
    final usdtContractAddress = DefaultTronTokens().usdt.contractAddress;
    final contract = ContractABI.fromJson(trc20Abi, isTron: true);
    final function = contract.functionFromName("transfer");

    // We're using 0 as the base amount here as we get an error when balance is zero i.e for new wallets.
    final transferParams = [ownerAddress, BigInt.zero];

    final request = await _provider!.request(
      TronRequestTriggerConstantContract(
        ownerAddress: ownerAddress,
        contractAddress: TronAddress(usdtContractAddress),
        data: function.encodeHex(transferParams),
      ),
    );

    if (!request.isSuccess) {
      log("Tron TRC20 error: ${request.error} \n ${request.respose}");
    }

    final feeEstimate = await getFeeEstimate(
      request.transactionRaw!,
      ownerAddress,
      ownerAddress,
      energyUsed: request.energyUsed ?? 0,
      isEstimatedFeeFlow: true,
    );

    return feeEstimate.estimatedBurn;
  }

  Future<PendingTronTransaction> signTransaction({
    required TronPrivateKey ownerPrivKey,
    required String toAddress,
    required Money amount,
    required BigInt tronBalance,
    required bool sendAll,
  }) async {
    // Get the owner tron address from the key
    final ownerAddress = ownerPrivKey.publicKey().toAddress();

    // Define the receiving Tron address for the transaction.
    final receiverAddress = TronAddress(toAddress);

    final isNativeTransaction = amount.currency == CryptoCurrency.trx;

    Money totalAmount;
    _PreparedTronTransaction preparedTransaction;
    if (isNativeTransaction) {
      preparedTransaction = await _signNativeTransaction(
        ownerAddress,
        receiverAddress,
        amount,
        tronBalance,
        sendAll,
      );
      totalAmount = amount.copyWith(amount: preparedTransaction.amount);
    } else {
      final tokenAddress = (amount.currency as TronToken).contractAddress;
      totalAmount = amount;
      preparedTransaction = await _signTrcTokenTransaction(
        ownerAddress,
        receiverAddress,
        totalAmount,
        tokenAddress,
        tronBalance,
      );
    }

    final rawTransaction = preparedTransaction.rawTransaction;
    final signature = ownerPrivKey.sign(rawTransaction.toBuffer());

    sendTx() async => await sendTransaction(
          rawTransaction: rawTransaction,
          signature: signature,
        );

    return PendingTronTransaction(
        signedTransaction: signature,
        amount: totalAmount,
        fee: Money(BigInt.from(preparedTransaction.estimatedFee), CryptoCurrency.trx),
        sendTransaction: sendTx,
        id: rawTransaction.txID);
  }

  Future<_PreparedTronTransaction> _signNativeTransaction(
    TronAddress ownerAddress,
    TronAddress receiverAddress,
    Money amount,
    BigInt tronBalance,
    bool sendAll,
  ) async {
    // This is introduce to server as a limit in cases where feeLimit is 0
    // The transaction signing will fail if the feeLimit is explicitly 0.
    int defaultFeeLimit = 269000;

    final block = await _provider!.request(TronRequestGetNowBlock());
    // Set the transaction expiration time (maximum 24 hours)
    final expireTime = DateTime.now().add(const Duration(minutes: 30));

    TransactionRaw buildRawTransaction(BigInt amountInSun, int feeLimit) {
      // Create the transfer contract
      final contract = TransferContract(
        amount: amountInSun,
        ownerAddress: ownerAddress,
        toAddress: receiverAddress,
      );

      // Prepare the contract parameter for the transaction.
      final parameter = Any(typeUrl: contract.typeURL, value: contract);

      // Create a TransactionContract object with the contract type and parameter.
      final transactionContract =
          TransactionContract(type: contract.contractType, parameter: parameter);

      return TransactionRaw(
        refBlockBytes: block.blockHeader.rawData.refBlockBytes,
        refBlockHash: block.blockHeader.rawData.refBlockHash,
        expiration: BigInt.from(expireTime.millisecondsSinceEpoch),
        contract: [transactionContract],
        timestamp: block.blockHeader.rawData.timestamp,
        feeLimit: BigInt.from(feeLimit),
      );
    }

    final isActivation = !await _isAccountActive(receiverAddress);
    final feeEstimate = await getFeeEstimate(
      buildRawTransaction(amount.amount, defaultFeeLimit),
      ownerAddress,
      receiverAddress,
      isActivation: isActivation,
      // Without the estimate the confirm screen would show 0.269 TRX for a fee of 1.1.
      throwOnError: sendAll || isActivation,
    );
    final feeLimit = feeEstimate.estimatedBurn;
    final feeLimitToUse = feeLimit != 0 ? feeLimit : defaultFeeLimit;
    final amountToSend = sendAll ? tronBalance - BigInt.from(feeLimit) : amount.amount;

    if (amountToSend <= BigInt.zero || amountToSend + BigInt.from(feeLimit) > tronBalance) {
      final feeInTrx = TronHelper.fromSun(BigInt.parse(feeLimit.toString()));
      throw TransactionGenerationException(
        'You don\'t have enough TRX to cover the transaction fee for this transaction. Please top up.\nTransaction fee: $feeInTrx TRX',
      );
    }

    return _PreparedTronTransaction(
      rawTransaction: buildRawTransaction(amountToSend, feeLimitToUse),
      estimatedFee: feeLimitToUse,
      amount: amountToSend,
    );
  }

  Future<_PreparedTronTransaction> _signTrcTokenTransaction(
    TronAddress ownerAddress,
    TronAddress receiverAddress,
    Money amount,
    String contractAddress,
    BigInt tronBalance,
  ) async {
    final contract = ContractABI.fromJson(trc20Abi, isTron: true);

    final function = contract.functionFromName("transfer");
    final transferParams = [receiverAddress, amount.amount];
    final request = await _provider!.request(
      TronRequestTriggerConstantContract(
        ownerAddress: ownerAddress,
        contractAddress: TronAddress(contractAddress),
        data: function.encodeHex(transferParams),
      ),
    );

    if (!request.isSuccess) {
      log("Tron TRC20 error: ${request.error} \n ${request.respose}");
      throw TransactionGenerationException('An error occurred while creating the transfer request. Please try again.');
    }

    // A zero fee limit gives the call no energy at all, so a missing estimate stops the send.
    final energyUsed = request.energyUsed;
    if (energyUsed == null) {
      throw TransactionGenerationException(
        "Could not estimate the energy for this transfer. Please try again.",
      );
    }

    final feeEstimate = await getFeeEstimate(
      request.transactionRaw!,
      ownerAddress,
      receiverAddress,
      energyUsed: energyUsed,
      throwOnError: true,
    );

    if (feeEstimate.estimatedBurn > tronBalance.toInt()) {
      final feeInTrx = TronHelper.fromSun(BigInt.from(feeEstimate.estimatedBurn));
      throw TransactionGenerationException(
        'You don\'t have enough TRX to cover the transaction fee for this transaction. Please top up. Transaction fee: $feeInTrx TRX',
      );
    }

    return _PreparedTronTransaction(
      rawTransaction: request.transactionRaw!.copyWith(feeLimit: BigInt.from(feeEstimate.feeLimit)),
      estimatedFee: feeEstimate.estimatedBurn,
    );
  }

  Future<String> sendTransaction({
    required TransactionRaw rawTransaction,
    required List<int> signature,
  }) async {
    try {
      final transaction = Transaction(rawData: rawTransaction, signature: [signature]);

      final raw = BytesUtils.toHexString(transaction.toBuffer());

      final txBroadcastResult = await _provider!.request(TronRequestBroadcastHex(transaction: raw));

      if (txBroadcastResult.isSuccess) {
        return txBroadcastResult.txId!;
      } else {
        throw TransactionSendingException(txBroadcastResult.error??"");
      }
    } catch (e) {
      log('Send block Exception: ${e.toString()}');
      throw TransactionSendingException(e.toString());
    }
  }

  Future<TronBalance> fetchTronTokenBalances(String userAddress, String contractAddress,
      {bool throwOnError = false, required Currency currency}) async {
    try {
      final ownerAddress = TronAddress(userAddress);

      final contract = ContractABI.fromJson(trc20Abi, isTron: true);
      final function = contract.functionFromName("balanceOf");

      final request = await _provider!.request(
        TronRequestTriggerConstantContract.fromMethod(
          ownerAddress: ownerAddress,
          contractAddress: TronAddress(contractAddress),
          function: function,
          params: [ownerAddress],
        ),
      );

      if (!request.isSuccess) {
        throw ServerResponseException("Tron balance request failed: ${request.respose}");
      }

      final outputResult = request.outputResult?.first as BigInt? ?? BigInt.zero;

      return TronBalance(Money(outputResult, currency));
    } catch (_) {
      if (throwOnError) {
        rethrow;
      }
      return TronBalance(Money.zero(currency));
    }
  }

  Future<TronToken?> getTronToken(String contractAddress, String userAddress) async {
    try {
      final tokenAddress = TronAddress(contractAddress);

      final ownerAddress = TronAddress(userAddress);

      final contract = ContractABI.fromJson(trc20Abi, isTron: true);

      final name =
          (await getTokenDetail(contract, "name", ownerAddress, tokenAddress) as String?) ?? '';

      final symbol =
          (await getTokenDetail(contract, "symbol", ownerAddress, tokenAddress) as String?) ?? '';

      final decimal =
          (await getTokenDetail(contract, "decimals", ownerAddress, tokenAddress) as BigInt?) ??
              BigInt.zero;

      return TronToken(
        name: name,
        symbol: symbol,
        contractAddress: contractAddress,
        decimal: decimal.toInt(),
      );
    } catch (e) {
      return null;
    }
  }

  Future<dynamic> getTokenDetail(
    ContractABI contract,
    String functionName,
    TronAddress ownerAddress,
    TronAddress tokenAddress,
  ) async {
    final function = contract.functionFromName(functionName);

    try {
      final request = await _provider!.request(
        TronRequestTriggerConstantContract.fromMethod(
          ownerAddress: ownerAddress,
          contractAddress: tokenAddress,
          function: function,
          params: [],
        ),
      );

      final outputResult = request.outputResult?.first;

      return outputResult;
    } catch (_) {
      log('Erorr fetching detail: ${_.toString()}');

      return null;
    }
  }
}

class _PreparedTronTransaction {
  const _PreparedTronTransaction({
    required this.rawTransaction,
    required this.estimatedFee,
    this.amount,
  });

  final TransactionRaw rawTransaction;
  final int estimatedFee;
  final BigInt? amount;
}

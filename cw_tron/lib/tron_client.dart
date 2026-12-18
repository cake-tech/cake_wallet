import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import "dart:math" show max;

import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/currency.dart';
import "package:cw_core/exceptions.dart";
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/node.dart';
import "package:cw_core/tron_energy_shortage.dart";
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
  // This is an internal tracker, so we don't have to "refetch".
  int _nativeTxEstimatedFee = 0;

  static const _historyRequestTimeout = Duration(seconds: 30);
  static final _placeholderFeeLimit = TronHelper.toSun("100");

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

  Future<int> getAvailableEnergy(TronAddress address) async {
    final accountResource =
        await _provider!.request(TronRequestGetAccountResource(address: address));

    return accountResource.howManyEnergy.toInt();
  }

  Future<bool> hasTransaction(String txId) async {
    final transaction = await _provider!.request(TronRequestGetTransactionById(value: txId));

    return transaction["txID"] == txId;
  }

  Future<TronFeeEstimate> getFeeEstimate(
    TransactionRaw rawTransaction,
    TronAddress address,
    TronAddress receiverAddress, {
    int energyUsed = 0,
    bool isEstimatedFeeFlow = false,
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

      final neededBandWidth = transactionSize;
      log('Initial Needed Bandwidth: $neededBandWidth');
      log("Initial Needed Energy: $energyUsed");

      final accountResource =
          await _provider!.request(TronRequestGetAccountResource(address: address));

      final availableEnergy = accountResource.howManyEnergy.toInt();
      log("Account resource energy: $availableEnergy");

      final stakedBandwidth = accountResource.netLimit - accountResource.netUsed;
      final freeBandwidth = accountResource.freeNetLimit - accountResource.freeNetUsed;
      final availableBandwidth = max(stakedBandwidth.toInt(), freeBandwidth.toInt());
      log("Account resource bandwidth: $availableBandwidth");

      final feeEstimate = TronFeeEstimate.calculate(
        energyUsed: energyUsed,
        availableEnergy: availableEnergy,
        energyPrice: energyInSun.toInt(),
        bandwidthUsed: neededBandWidth,
        isBandwidthBurned: isEstimatedFeeFlow || availableBandwidth < neededBandWidth,
        bandwidthPrice: bandWidthInSun,
        availableBandwidth: availableBandwidth,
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

    _nativeTxEstimatedFee = estimatedFee;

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
      if (sendAll) {
        final accountResource =
            await _provider!.request(TronRequestGetAccountResource(address: ownerAddress));

        final availableBandWidth = accountResource.howManyBandwIth.toInt();

        // 269 is the current middle ground for bandwidth per transaction
        if (availableBandWidth >= 269) {
          totalAmount = amount;
        } else {
          // 5000 added here is a buffer since we're working with "estimated" value of the fee.
          final result = amount.amount - BigInt.from(_nativeTxEstimatedFee + 5000);

          totalAmount = amount.copyWith(amount: result);
        }
      } else {
        totalAmount = amount;
      }
      preparedTransaction = await _signNativeTransaction(
        ownerAddress,
        receiverAddress,
        totalAmount,
        tronBalance,
        sendAll,
      );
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
        id: rawTransaction.txID,
        tronEnergyShortage: preparedTransaction.energyShortage);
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
    // Create the transfer contract
    final contract = TransferContract(
      amount: amount.amount,
      ownerAddress: ownerAddress,
      toAddress: receiverAddress,
    );

    // Prepare the contract parameter for the transaction.
    final parameter = Any(typeUrl: contract.typeURL, value: contract);

    // Create a TransactionContract object with the contract type and parameter.
    final transactionContract =
        TransactionContract(type: contract.contractType, parameter: parameter);

    // Set the transaction expiration time (maximum 24 hours)
    final expireTime = DateTime.now().add(const Duration(minutes: 30));

    final rawTransaction = TransactionRaw(
      refBlockBytes: block.blockHeader.rawData.refBlockBytes,
      refBlockHash: block.blockHeader.rawData.refBlockHash,
      expiration: BigInt.from(expireTime.millisecondsSinceEpoch),
      contract: [transactionContract],
      timestamp: block.blockHeader.rawData.timestamp,
    );

    int? estimatedBurn;
    try {
      final feeEstimate = await getFeeEstimate(
        rawTransaction.copyWith(feeLimit: BigInt.from(defaultFeeLimit)),
        ownerAddress,
        receiverAddress,
        throwOnError: true,
      );
      estimatedBurn = feeEstimate.estimatedBurn;
    } catch (e) {
      log("Could not estimate the fee, showing the default fee limit instead: $e");
    }

    if (estimatedBurn != null && estimatedBurn > tronBalance.toInt()) {
      final feeInTrx = TronHelper.fromSun(BigInt.from(estimatedBurn));
      throw TransactionGenerationException(
        'You don\'t have enough TRX to cover the transaction fee for this transaction. Please top up.\nTransaction fee: $feeInTrx TRX',
      );
    }

    final estimatedFee = estimatedBurn ?? defaultFeeLimit;
    final feeLimitToUse = estimatedFee != 0 ? estimatedFee : defaultFeeLimit;

    return _PreparedTronTransaction(
      rawTransaction: rawTransaction.copyWith(feeLimit: BigInt.from(feeLimitToUse)),
      estimatedFee: estimatedFee,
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
      request.transactionRaw!.copyWith(feeLimit: _placeholderFeeLimit),
      ownerAddress,
      receiverAddress,
      energyUsed: energyUsed,
      throwOnError: true,
    );

    final energyShortage = feeEstimate.energyToBurn == 0
        ? null
        : TronEnergyShortage(
            requiredEnergy: energyUsed,
            missingEnergy: feeEstimate.energyToBurn,
            normalFee: Money.fromInt(feeEstimate.estimatedBurn, CryptoCurrency.trx),
            networkFeeWhenRenting:
                Money.fromInt(feeEstimate.burnWhenRenting, CryptoCurrency.trx),
          );

    if (feeEstimate.estimatedBurn > tronBalance.toInt()) {
      if (energyShortage != null) {
        throw InsufficientTronFeeException(energyShortage);
      }

      final feeInTrx = TronHelper.fromSun(BigInt.from(feeEstimate.estimatedBurn));
      throw TransactionGenerationException(
        'You don\'t have enough TRX to cover the transaction fee for this transaction. Please top up. Transaction fee: $feeInTrx TRX',
      );
    }

    final expiration =
        request.transactionRaw!.timestamp + BigInt.from(const Duration(minutes: 30).inMilliseconds);

    return _PreparedTronTransaction(
      rawTransaction: request.transactionRaw!.copyWith(
        feeLimit: BigInt.from(feeEstimate.feeLimit),
        expiration: expiration,
      ),
      estimatedFee: feeEstimate.estimatedBurn,
      energyShortage: energyShortage,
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
    this.energyShortage,
  });

  final TransactionRaw rawTransaction;
  final int estimatedFee;
  final TronEnergyShortage? energyShortage;
}

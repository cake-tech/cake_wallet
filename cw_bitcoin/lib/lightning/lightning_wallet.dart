import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:breez_sdk_spark_flutter/breez_sdk_spark.dart';
import 'package:cw_bitcoin/bitcoin_transaction_priority.dart';
import 'package:cw_bitcoin/electrum_transaction_info.dart';
import "package:cw_bitcoin/exceptions.dart";
import 'package:cw_bitcoin/lightning/pending_lightning_transaction.dart';
import "package:cw_bitcoin/lightning/utils.dart";
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/currency.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_type.dart';

bool _breezSdkSparkLibUninitialized = true;
Stream<LogEntry>? _logStream;

class LightningReconnectException extends CakeException {
  const LightningReconnectException() : super("Could not reconnect to Spark");
}

class LightningWallet {
  LightningWallet({
    required this.mnemonic,
    required this.apiKey,
    required this.lnurlDomain,
    this.network = Network.mainnet,
    this.passphrase,
    this.seedBytes,
    this.cachedAddress,
  });

  final String mnemonic;
  final String? passphrase;
  final Uint8List? seedBytes;
  final String apiKey;
  final String lnurlDomain;
  final Network network;
  BreezSdk? _sdk;

  String? cachedAddress;

  String? _appPath;

  /// How many copies of each leaf size the SDK keeps.
  /// 1 keeps payments fast; 0 merges into the fewest, largest leaves, which makes it cheaper
  /// to unilaterally exit.
  int _leafMultiplicity = 1;

  /// Re-attaches the wallet's event handlers after a reconnect.
  void Function()? _listenToEvents;

  static int maxRetries = 10;

  static const _operatorsReachTimeout = Duration(seconds: 30);

  static bool get isAvailable => Platform.isIOS || Platform.isAndroid || Platform.isMacOS;

  Currency get currency => CryptoCurrency.btcln;

  BreezSdk get sdk => _sdk!;

  StreamSubscription<SdkEvent>? _eventSubscription;
  Stream<SdkEvent>? _eventStream;

  StreamSubscription<LogEntry>? _logSubscription;

  bool get isInitialized => _eventStream != null;

  void _subscribeToLogStream(File logFile) {
    _logSubscription = _logStream?.listen((logEntry) {
      try {
        // Check if file exists before writing (optional, but safer)
        if (!logFile.existsSync()) {
          logFile.createSync(recursive: true);
        }
        final line = redactPaymentComments(logEntry.line);
        logFile.writeAsStringSync(
          "${DateTime.now().toUtc().toIso8601String()} [${logEntry.level}] $line\n",
          mode: FileMode.append,
        );
      } catch (e) {
        // Silently fail or use printV(e) so it doesn't crash the app
        printV("Failed to write to log: $e");
      }
    }, onError: (e) {
      try {
        if (!logFile.existsSync()) {
          logFile.createSync(recursive: true);
        }
        logFile.writeAsStringSync(
          "${DateTime.now().toUtc().toIso8601String()} [ERROR] $e\n",
          mode: FileMode.append,
        );
      } catch (err) {
        printV("Failed to write error to log: $err");
      }
    });
  }

  Future<bool> init(String appPath) async {
    _appPath = appPath;

    try {
      if (_breezSdkSparkLibUninitialized) {
        await BreezSdkSparkLib.init();
        _breezSdkSparkLibUninitialized = false;
      }

      final seed = seedBytes != null
          ? Seed.entropy(seedBytes!)
          : Seed.mnemonic(mnemonic: mnemonic, passphrase: passphrase);
      final config = defaultConfig(network: Network.mainnet).copyWith(
        lnurlDomain: lnurlDomain,
        apiKey: apiKey,
        privateEnabledDefault: true,
        maxDepositClaimFee: MaxFee(onchain: MaxOnchainFee.rate(satPerVbyte: BigInt.from(5))),
        leafOptimizationConfig: LeafOptimizationConfig(
          autoEnabled: true,
          multiplicity: _leafMultiplicity,
        ),
      );

      final connectRequest = ConnectRequest(
        config: config,
        seed: seed,
        storageDir: "$appPath/.breez/",
      );

      _sdk = await connect(request: connectRequest);

      _eventStream ??= sdk.addEventListener().asBroadcastStream();
      _logStream ??= initLogging().asBroadcastStream();

      try {
        final logFile = File("$appPath/lightning.log")..createSync();
        _subscribeToLogStream(logFile);
      } catch (e) {
        printV(e);
      }

      await sdk.syncWallet(request: const SyncWalletRequest());

      return true;
    } catch (e) {
      printV(e);
      return false;
    }
  }

  /// Merges the balance into the fewest, largest leaves, so as much of it as possible is
  /// worth exiting unilaterally. Leaf sizes are a connect-time setting, so this reconnects
  /// with multiplicity 0 and then back. The merge swaps leaves with Spark's operators, so it
  /// only works while they are reachable.
  Future<void> consolidateLeavesForExit() async {
    final previousMultiplicity = _leafMultiplicity;

    if (previousMultiplicity != 0) {
      await _reconnectWithMultiplicity(0);
    }

    try {
      final response = await sdk.optimizeLeaves(
        request: const OptimizeLeavesRequest(mode: OptimizationMode.full),
      );

      printV("Spark leaves merged for exit: ${response.outcome}");
    } finally {
      if (previousMultiplicity != 0) {
        // Puts the wallet back on its normal leaf size, whether or not the merge worked.
        await _reconnectWithMultiplicity(previousMultiplicity);
      }
    }
  }

  Future<bool> canReachSparkOperators() async {
    final response =
        await sdk.syncWallet(request: const SyncWalletRequest()).timeout(_operatorsReachTimeout);

    return response.lastSyncError == null;
  }

  Future<void> _reconnectWithMultiplicity(int multiplicity) async {
    final previousMultiplicity = _leafMultiplicity;
    _leafMultiplicity = multiplicity;

    try {
      await _reconnect();
    } catch (_) {
      // A failed reconnect leaves no SDK, so bring the wallet back at its previous leaf
      // size before reporting the failure. Later calls need a live SDK.
      _leafMultiplicity = previousMultiplicity;
      try {
        await _reconnect();
      } catch (_) {}

      rethrow;
    }
  }

  Future<void> _reconnect() async {
    await _eventSubscription?.cancel();
    await _logSubscription?.cancel();

    try {
      await _sdk?.disconnect();
    } catch (_) {}

    _sdk = null;
    _eventStream = null;

    if (!await init(_appPath!)) {
      throw const LightningReconnectException();
    }

    _listenToEvents?.call();
  }

  Future<void> close() async {
    unawaited(_eventSubscription?.cancel());
    try {
      await _sdk?.disconnect();
    } catch (_) {}
    unawaited(_logSubscription?.cancel());
  }

  Future<String?> getAddress() async {
    var retries = 0;
    while (retries < maxRetries) {
      try {
        final address = (await sdk.getLightningAddress())?.lightningAddress;

        if (address != null) {
          cachedAddress = address;
          return address;
        }
      } catch (_) {} // No need to log here since it should be in the lightning log
      retries++;
      await Future.delayed(const Duration(milliseconds: 500));
    }

    return cachedAddress;
  }

  Future<String> getDepositAddress() async => (await sdk.receivePayment(
        request: const ReceivePaymentRequest(
          paymentMethod: ReceivePaymentMethod.bitcoinAddress(newAddress: true),
        ),
      ))
          .paymentRequest;

  Future<Money> getBalance() async {
    try {
      return Money(
        (await sdk.getInfo(request: const GetInfoRequest(ensureSynced: true))).balanceSats,
        CryptoCurrency.btcln,
      );
    } on SdkError_Generic catch (_) {
    } on SdkError_NetworkError catch (_) {}

    return Money.zero(CryptoCurrency.btcln);
  }

  Future<String> registerAddress(String username) async => (await sdk.registerLightningAddress(
        request: RegisterLightningAddressRequest(username: username),
      ))
          .lightningAddress;

  Future<String?> getBolt11Invoice(BigInt? amount, String description) async {
    try {
      final response = await sdk.receivePayment(
        request: ReceivePaymentRequest(
          paymentMethod: ReceivePaymentMethod.bolt11Invoice(
            description: description,
            amountSats: amount,
          ),
        ),
      );

      return response.paymentRequest;
    } on SdkError_NetworkError catch (_) {
      return null;
    } on SdkError_SparkError catch (e) {
      if (!e.field0.contains("dns") && !e.field0.contains("TimedOut")) {
        rethrow;
      }
      return null;
    }
  }

  Future<bool> isCompatible(String input) async {
    try {
      final inputType = await sdk.parse(input: input);
      return (inputType is InputType_Bolt11Invoice) ||
          (inputType is InputType_LightningAddress) ||
          (inputType is InputType_LnurlPay);
    } catch (_) {
      return false;
    }
  }

  Future<PendingLightningTransaction> createTransaction(
    String address,
    BigInt? amountSats,
    BitcoinTransactionPriority? priority,
    bool feesIncluded, {
    String? comment,
  }) async {
    final inputType = await sdk.parse(input: address);

    final feePolicy = feesIncluded ? FeePolicy.feesIncluded : FeePolicy.feesExcluded;

    if (inputType is InputType_Bolt11Invoice) {
      final request = PrepareSendPaymentRequest(
        paymentRequest: PaymentRequest.input(input: inputType.field0.invoice.bolt11),
        amount: amountSats,
        feePolicy: feePolicy,
      );
      final prepareResponse = await sdk.prepareSendPayment(request: request);

      final paymentMethod = prepareResponse.paymentMethod;
      if (paymentMethod is SendPaymentMethod_Bolt11Invoice) {
        final lightningFeeSats = paymentMethod.lightningFeeSats;
        final sparkTransferFeeSats = paymentMethod.sparkTransferFeeSats;

        final requiredAmount =
            prepareResponse.amount + (feesIncluded ? BigInt.zero : lightningFeeSats);
        final balance = await sdk.getInfo(request: const GetInfoRequest(ensureSynced: true));
        if (balance.balanceSats < requiredAmount) {
          throw BitcoinTransactionWrongBalanceException();
        }

        final baseAmount = request.amount ?? amountSats;
        final amount = baseAmount != null
            ? Money(baseAmount, currency)
            : Money(paymentMethod.invoiceDetails.amountMsat ?? BigInt.zero, currency) /
                BigInt.from(1000);

        return PendingLightningTransaction(
          id: paymentMethod.invoiceDetails.paymentHash,
          amount: amount,
          fee: Money(lightningFeeSats + (sparkTransferFeeSats ?? BigInt.zero), currency),
          commitOverride: () async {
            try {
              final res = await sdk.sendPayment(
                request: SendPaymentRequest(prepareResponse: prepareResponse),
              );
              printV(res.payment.status.name);
              return res.payment.id;
            } on SdkError_SparkError catch (e) {
              if (e.field0.contains("AlreadyExists")) {
                throw const TransactionSendingException("Invoice already paid");
              }
              rethrow;
            }
          },
        );
      }
    } else if (inputType is InputType_LightningAddress || inputType is InputType_LnurlPay) {
      const optionalValidateSuccessActionUrl = true;

      final payRequest = inputType is InputType_LightningAddress
          ? inputType.field0.payRequest
          : (inputType as InputType_LnurlPay).field0;

      ensureCommentAccepted(comment, payRequest.commentAllowed);

      final request = PrepareLnurlPayRequest(
        amount: amountSats!,
        payRequest: payRequest,
        comment: comment,
        validateSuccessActionUrl: optionalValidateSuccessActionUrl,
        feePolicy: feePolicy,
      );

      final prepareResponse = await sdk.prepareLnurlPay(request: request);

      return PendingLightningTransaction(
        id: prepareResponse.invoiceDetails.paymentHash,
        amount: Money(prepareResponse.amountSats, currency),
        fee: Money(prepareResponse.feeSats, currency),
        commitOverride: () async {
          final res =
              await sdk.lnurlPay(request: LnurlPayRequest(prepareResponse: prepareResponse));
          printV(res.payment.status.name);
          return res.payment.id;
        },
      );
    } else if (inputType is InputType_BitcoinAddress) {
      final request = PrepareSendPaymentRequest(
        paymentRequest: PaymentRequest.input(input: inputType.field0.address),
        amount: amountSats,
        feePolicy: feePolicy,
      );
      final prepareResponse = await sdk.prepareSendPayment(request: request);

      final paymentMethod = prepareResponse.paymentMethod;
      if (paymentMethod is SendPaymentMethod_BitcoinAddress) {
        final feeQuote = paymentMethod.feeQuote;

        OnchainConfirmationSpeed onchainConfirmationSpeed;
        BigInt fee;
        switch (priority) {
          case BitcoinTransactionPriority.fast:
            fee = feeQuote.speedFast.userFeeSat + feeQuote.speedFast.l1BroadcastFeeSat;
            onchainConfirmationSpeed = OnchainConfirmationSpeed.fast;
            break;
          case BitcoinTransactionPriority.medium:
            fee = feeQuote.speedMedium.userFeeSat + feeQuote.speedMedium.l1BroadcastFeeSat;
            onchainConfirmationSpeed = OnchainConfirmationSpeed.medium;
            break;
          case BitcoinTransactionPriority.slow:
          default:
            fee = feeQuote.speedSlow.userFeeSat + feeQuote.speedSlow.l1BroadcastFeeSat;
            onchainConfirmationSpeed = OnchainConfirmationSpeed.slow;
        }

        return PendingLightningTransaction(
          id: "",
          amount: Money(prepareResponse.amount, currency),
          fee: Money(fee, currency),
          commitOverride: () async {
            final options =
                SendPaymentOptions.bitcoinAddress(confirmationSpeed: onchainConfirmationSpeed);
            final res = await sdk.sendPayment(
              request: SendPaymentRequest(prepareResponse: prepareResponse, options: options),
            );
            return res.payment.id;
          },
        );
      }
    }

    // If not returned earlier
    throw UnimplementedError();
  }

  Future<Map<String, ElectrumTransactionInfo>> getTransactionHistory({DateTime? fromDate}) async {
    final request = ListPaymentsRequest(
      typeFilter: [PaymentType.send, PaymentType.receive],
      // statusFilter: [PaymentStatus.completed],
      fromTimestamp:
          fromDate != null ? BigInt.from((fromDate.millisecondsSinceEpoch / 1000).round()) : null,
      assetFilter: const AssetFilter.bitcoin(),
      offset: 0,
      limit: 50,
      sortAscending: false, // Sort order (true = oldest first, false = newest first)
    );
    final response = await sdk.listPayments(request: request);
    final payments = response.payments;

    final txHistory = <String, ElectrumTransactionInfo>{};
    for (final payment in payments) {
      txHistory[payment.id] = _getElectrumTransactionInfoFromPayment(payment);
    }

    return txHistory;
  }

  /// Return a list of UnclaimedDeposits including a possible reason why they where not auto-claimed
  /// A unclaimed deposit is a [Map] consisting of the following datatypes
  ///
  /// | ----------------- | --------- |--------------------------------------------------- |
  /// | key-name          | data-type | description                                        |
  /// | ----------------- | --------- |--------------------------------------------------- |
  /// | txId              | String    | The txId of the deposit transaction                |
  /// | vout              | int       | The output index of the deposit                    |
  /// | amount            | BigInt    | Amount of the deposit in sats.                     |
  /// | claimError        | String?   | The type of Claim error                            |
  /// | actualFee         | BigInt?   | The actualFee in case of a DepositClaimFeeExceeded |
  /// | claimErrorMessage | String?   | The claimErrorMessage in case of a Generic Error   |
  ///
  Future<List<Map<String, dynamic>>> getUnclaimedDeposits() async {
    final unclaimedDeposits = <Map<String, dynamic>>[];
    final response = await sdk.listUnclaimedDeposits(request: const ListUnclaimedDepositsRequest());
    for (final deposit in response.deposits) {
      final unclaimedDeposit = {
        "txId": deposit.txid,
        "vout": deposit.vout,
        "amount": deposit.amountSats,
      };

      final claimError = deposit.claimError;
      if (claimError is DepositClaimError_MaxDepositClaimFeeExceeded) {
        unclaimedDeposit["claimError"] = "DepositClaimError_MaxDepositClaimFeeExceeded";
        unclaimedDeposit["actualFee"] = claimError.requiredFeeSats;
      } else if (claimError is DepositClaimError_MissingUtxo) {
        unclaimedDeposit["claimError"] = "MissingUtxo";
      } else if (claimError is DepositClaimError_Generic) {
        unclaimedDeposit["claimError"] = "Generic";
        unclaimedDeposit["claimErrorMessage"] = claimError.message;
      }
    }

    return unclaimedDeposits;
  }

  Future<ElectrumTransactionInfo?> claimDeposit(String txId, int vout, BigInt newFee) async {
    final response = await sdk.claimDeposit(
      request: ClaimDepositRequest(
        txid: txId,
        vout: vout,
        maxFee: MaxFee(onchain: MaxOnchainFee.fixed(amount: newFee)),
      ),
    );

    final outcome = response.outcome;
    if (outcome is! ClaimDepositOutcome_Settled) {
      return null;
    }
    return _getElectrumTransactionInfoFromPayment(outcome.payment);
  }

  Future<String> refundDeposit(
    String txId,
    int vout,
    String destinationAddress,
    BigInt feeRate,
  ) async {
    final response = await sdk.refundDeposit(
      request: RefundDepositRequest(
        txid: txId,
        vout: vout,
        destinationAddress: destinationAddress,
        fee: Fee.rate(satPerVbyte: feeRate),
      ),
    );

    return response.txHex;
  }

  /// Quotes [leafIds], or every leaf worth more than its exit cost when null;
  /// CPFP fees come from P2WPKH.
  Future<PrepareRecoverFundsResponse> prepareUnilateralExit({
    required int feeRate,
    required String destination,
    List<String>? leafIds,
  }) =>
      sdk.prepareRecoverFunds(
        request: PrepareRecoverFundsRequest(
          feeRateSatPerVbyte: BigInt.from(feeRate),
          fundingKind: const CpfpFundingKind.p2Wpkh(),
          destination: destination,
          selection: leafIds == null
              ? const ExitLeafSelection.all()
              : ExitLeafSelection.specific(leafIds: leafIds),
        ),
      );

  /// Builds and signs the full recovery transaction set. Nothing is broadcast.
  Future<RecoverFundsResponse> unilateralExitWithSigner({
    required PrepareRecoverFundsResponse quote,
    required List<CpfpInput> fundingInputs,
    required Future<Uint8List> Function(Uint8List) signPsbt,
  }) =>
      sdk.recoverFundsWithSigner(
        request: RecoverFundsRequest(prepared: quote, fundingInputs: fundingInputs),
        signPsbt: signPsbt,
      );

  /// Brings a kept recovery's transaction statuses up to date from the chain, and says
  /// whether it is on track, done, or has to be built again.
  Future<CheckRecoverFundsResponse> checkUnilateralExit(RecoverFundsResponse recovery) =>
      sdk.checkRecoverFunds(request: CheckRecoverFundsRequest(recovery: recovery));

  void setEventListener({
    required Function(ElectrumTransactionInfo) onTransactionEvent,
    required Function onBalanceChangedEvent,
    required Function(Map<String, ElectrumTransactionInfo>) onCreateDepositTransactionEvent,
    required Function(List<ElectrumTransactionInfo>) onUpdateDepositTransactionEvent,
  }) {
    _listenToEvents = () => _eventSubscription = _eventStream?.listen((sdkEvent) {
          if (sdkEvent is SdkEvent_PaymentSucceeded) {
            onTransactionEvent(_getElectrumTransactionInfoFromPayment(sdkEvent.payment));
          } else if (sdkEvent is SdkEvent_PaymentPending) {
            onTransactionEvent(_getElectrumTransactionInfoFromPayment(sdkEvent.payment));
          } else if (sdkEvent is SdkEvent_ClaimedDeposits) {
            onBalanceChangedEvent();
            onUpdateDepositTransactionEvent(
              sdkEvent.claimedDeposits.map(_getElectrumTransactionInfoFromDepositInfo).toList(),
            );
          } else if (sdkEvent is SdkEvent_UnclaimedDeposits) {
            final unclaimedDeposits = <String, ElectrumTransactionInfo>{};

            for (final deposit in sdkEvent.unclaimedDeposits) {
              unclaimedDeposits[deposit.txid] = _getElectrumTransactionInfoFromDepositInfo(deposit);
            }

            onCreateDepositTransactionEvent(unclaimedDeposits);
          }
        });
    _listenToEvents!();
  }

  ElectrumTransactionInfo _getElectrumTransactionInfoFromPayment(Payment payment) {
    var direction = TransactionDirection.outgoing;

    if (payment.paymentType == PaymentType.receive) {
      direction = TransactionDirection.incoming;
    }
    if (payment.method == PaymentMethod.deposit) {
      direction = TransactionDirection.incoming;
    }

    String? preimage;
    if (payment.details case final PaymentDetails_Lightning details) {
      preimage = details.htlcDetails.preimage;
    }

    final memo = lightningPaymentMemo(payment);

    return ElectrumTransactionInfo(
      WalletType.bitcoin,
      id: payment.id,
      amount: Money(payment.amount, currency),
      direction: direction,
      isPending: payment.status == PaymentStatus.pending,
      fee: Money(payment.fees, currency),
      date: DateTime.fromMillisecondsSinceEpoch(payment.timestamp.toInt() * 1000),
      confirmations: payment.status == PaymentStatus.pending ? 0 : 10,
      additionalInfo: {
        "isLightning": true,
        if (preimage != null) "preimage": preimage,
        if (memo != null && memo.isNotEmpty) "memo": memo,
      },
    );
  }

  ElectrumTransactionInfo _getElectrumTransactionInfoFromDepositInfo(DepositInfo deposit) =>
      ElectrumTransactionInfo(
        WalletType.bitcoin,
        id: deposit.txid,
        amount: Money(deposit.amountSats, currency),
        direction: TransactionDirection.incoming,
        isPending: true,
        fee: Money.zero(currency),
        date: DateTime.now(),
        confirmations: 0,
        additionalInfo: {"isLightning": true, "isSparkDeposit": true},
      );
}

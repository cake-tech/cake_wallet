import 'dart:convert';

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:cw_bitcoin/address_from_output.dart';
import 'package:cw_bitcoin/bitcoin_address_record.dart';
import 'package:cw_bitcoin/bitcoin_amount_format.dart';
import 'package:cw_bitcoin/bitcoin_unspent.dart';
import 'package:cw_bitcoin/input_ownership.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/currency_for_wallet_type.dart';
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/transaction_info.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:hex/hex.dart';

bool isCoinbaseTxId(String txId) =>
    txId == "0000000000000000000000000000000000000000000000000000000000000000";

class ElectrumTransactionBundle {
  ElectrumTransactionBundle(this.originalTransaction,
      {required this.ins, required this.confirmations, this.time, this.hex, this.insHex});

  final BtcTransaction originalTransaction;
  final List<BtcTransaction?> ins;
  final int? time;
  final int confirmations;
  final String? hex;
  final List<String?>? insHex;
}

class ElectrumTransactionInfo extends TransactionInfo {
  /// Cheap, parent-free MWEB HogEx shape check: first input spends output 0
  /// and the first output is a 34-byte witness-v8 program (OP_8 PUSH32).
  /// A real HogEx has this shape and so does its first parent, so the first
  /// pass only needs to fetch that one parent when this holds.
  static bool isHogExCandidate(BtcTransaction tx) {
    if (tx.inputs.isEmpty || tx.inputs.first.txIndex > 0 || tx.outputs.isEmpty) {
      return false;
    }

    final b = tx.outputs.first.scriptPubKey.toBytes();

    return b.length == 34 && b[0] == 88 && b[1] == 32;
  }

  /// Used instead of bitcoin_base's `getVSize`, which rebuilds its witness
  /// byte list on every witness.
  static int virtualSize(BtcTransaction tx) {
    final strippedSize = tx.toBytes(segwit: false).length;
    if (!tx.hasSegwit) {
      return strippedSize;
    }

    final fullSize = tx.toBytes(segwit: true).length;
    return (strippedSize * 3 + fullSize + 3) ~/ 4;
  }

  int? accountIndex;
  List<BitcoinSilentPaymentsUnspent>? unspents;
  bool isReceivedSilentPayment;
  bool isHogEx;

  /// Whether every input's ownership has been settled, so ownership,
  /// direction and amount need no further resolution.
  @override
  bool get inputsOwnershipFullyResolved => isLightning || _inputsOwnershipFullyResolved;

  final bool _inputsOwnershipFullyResolved;

  bool get isLightning => additionalInfo["isLightning"] == true;

  ElectrumTransactionInfo(
    this.type, {
    required String id,
    int? height,
    required Money amount,
    Money? fee,
    List<String>? inputAddresses,
    List<String>? outputAddresses,
    required TransactionDirection direction,
    required bool isPending,
    bool isReplaced = false,
    required DateTime date,
    required int confirmations,
    this.accountIndex,
    String? to,
    this.unspents,
    this.isReceivedSilentPayment = false,
    this.isHogEx = false,
    bool inputsOwnershipFullyResolved = true,
    Map<String, dynamic>? additionalInfo,
  }) : _inputsOwnershipFullyResolved = inputsOwnershipFullyResolved {
    this.id = id;
    this.height = height;
    this.amount = amount;
    this.inputAddresses = inputAddresses;
    this.outputAddresses = outputAddresses;
    this.fee = fee;
    this.direction = direction;
    this.date = date;
    this.isPending = isPending;
    this.isReplaced = isReplaced;
    this.confirmations = confirmations;
    this.to = to;
    this.additionalInfo = additionalInfo ?? {};
  }

  factory ElectrumTransactionInfo.fromElectrumVerbose(Map<String, Object> obj, WalletType type,
      {required List<BitcoinAddressRecord> addresses, required int height}) {
    final addressesSet = addresses.map((addr) => addr.address).toSet();
    final id = obj['txid'] as String;
    final vins = obj['vin'] as List<Object>? ?? [];
    final vout = (obj['vout'] as List<Object>? ?? []);
    final date = obj['time'] is int
        ? DateTime.fromMillisecondsSinceEpoch((obj['time'] as int) * 1000)
        : DateTime.now();
    final confirmations = obj['confirmations'] as int? ?? 0;
    var direction = TransactionDirection.incoming;
    var inputsAmount = 0;
    var amount = 0;
    var totalOutAmount = 0;

    var walletInputCount = 0;
    for (dynamic vin in vins) {
      final vout = vin['vout'] as int;
      final out = vin['tx']['vout'][vout] as Map;
      final outAddresses = (out['scriptPubKey']['addresses'] as List<Object>?)?.toSet();
      inputsAmount += stringDoubleToBitcoinAmount((out['value'] as double? ?? 0).toString());

      if (outAddresses?.intersection(addressesSet).isNotEmpty ?? false) {
        direction = TransactionDirection.outgoing;
        walletInputCount++;
      }
    }

    final isPayjoin = walletInputCount > 0 && walletInputCount < vins.length;

    for (dynamic out in vout) {
      final outAddresses = out['scriptPubKey']['addresses'] as List<Object>? ?? [];
      final ntrs = outAddresses.toSet().intersection(addressesSet);
      final value = stringDoubleToBitcoinAmount((out['value'] as double? ?? 0.0).toString());
      totalOutAmount += value;

      if ((direction == TransactionDirection.incoming && ntrs.isNotEmpty) ||
          (direction == TransactionDirection.outgoing && ntrs.isEmpty)) {
        amount += value;
      }
    }

    final fee = inputsAmount - totalOutAmount;

    return ElectrumTransactionInfo(type,
        id: id,
        height: height,
        isPending: false,
        isReplaced: false,
        fee: Money.fromInt(fee, walletTypeToCryptoCurrency(type)),
        direction: direction,
        amount: Money.fromInt(amount, walletTypeToCryptoCurrency(type)),
        date: date,
        confirmations: confirmations,
        additionalInfo: {
          if (isPayjoin) 'isPayjoin': true,
          if (isPayjoin) 'payjoinDirection': direction.name,
        });
  }

  factory ElectrumTransactionInfo.fromElectrumBundle(
      ElectrumTransactionBundle bundle, WalletType type, BasedUtxoNetwork network,
      {required Set<String> addresses, int? height, DerivedTransactionAddresses? derived}) {
    // Pass [derived] when rebuilding the same tx repeatedly (e.g. as its
    // parents resolve) to skip re-deriving every input's pubkey addresses.
    derived ??= DerivedTransactionAddresses.derive(bundle.originalTransaction, addresses, network);

    final date = bundle.time != null
        ? DateTime.fromMillisecondsSinceEpoch(bundle.time! * 1000)
        : DateTime.now();
    var direction = TransactionDirection.incoming;
    // How much is displayed as the amount of the transaction, either as
    // X sent or Y received. For sends, fees and change are deducted from
    // the display amount
    var walletDisplayAmount = 0;
    var inputAmount = 0;
    var totalOutAmount = 0;
    final inputAddresses = <String>[];
    final outputAddresses = <String>[];

    var ownedInputCount = 0;
    var ownedInputTotal = 0;
    var alreadyFetchedInputCount = 0;
    var txHasAnyUnknownInput = false;
    final totalInputCount = bundle.originalTransaction.inputs.length;
    final unresolvedInputTxids = <String>[];
    final ownedInputs = <Map<String, dynamic>>[];
    final ownedOutputs = <Map<String, dynamic>>[];

    for (var i = 0; i < totalInputCount; i++) {
      final input = bundle.originalTransaction.inputs[i];
      if (isCoinbaseTxId(input.txId)) {
        continue;
      }

      final spentOutput = spentOutputAt(bundle.originalTransaction, bundle.ins, i);

      // Ownership is derivable directly from the input's own scriptSig/witness
      // data (no prevout needed), so it's known even when the parent tx is
      // unresolved. `null` means genuinely unknown (e.g. P2TR key-path) - as
      // opposed to `false`, which means every input shape was parseable and
      // confirmed not ours.
      final inputOwnership = derived.inputOwnership[i];
      final ownershipFromInputData = inputOwnership.isOwnedBy(addresses);
      final inputConfirmedOwnedByInputData = ownershipFromInputData ?? false;

      // Input tx not yet fetched to check the spent output against - fall back to
      // whatever the local scriptSig/witness check above could tell us.
      if (spentOutput == null) {
        unresolvedInputTxids.add(input.txId);

        // Only still ambiguous while the prevout is missing; once fetched,
        // the spent output's address settles ownership.
        if (ownershipFromInputData == null) {
          txHasAnyUnknownInput = true;
        }

        if (inputConfirmedOwnedByInputData) {
          ownedInputCount++;
          direction = TransactionDirection.outgoing;
          // The address is known from the input data; its amount isn't until
          // the parent is fetched, so it isn't in ownedInputs yet.
          inputAddresses.add(inputOwnership.address!);
        }
        continue;
      }

      // Input tx was fetched: look up the actual output this input spends
      // to get its real amount/address.
      alreadyFetchedInputCount++;

      inputAmount += spentOutput.amount.toInt();

      final outAddress = addressFromOutputScript(spentOutput.scriptPubKey, network);
      final addressExistsInOurAddresses = addresses.contains(outAddress);

      if (addressExistsInOurAddresses || inputConfirmedOwnedByInputData) {
        ownedInputCount++;

        direction = TransactionDirection.outgoing;
        inputAddresses.add(outAddress);
        ownedInputTotal += spentOutput.amount.toInt();

        if (outAddress.isNotEmpty) {
          ownedInputs.add({'address': outAddress, 'amount': spentOutput.amount.toInt()});
        }
      }
    }

    // Payjoin detection requires full input data: with a missing input transaction,
    // ownedInputTotal is undercounted and ownedInputCount no longer reflects the
    // wallet's true input contribution, so a normal send with change can look like a
    // payjoin (spurious isPayjoin / pjNetFlow flip the tx direction in the UI).
    final hasMissingInputTx = unresolvedInputTxids.isNotEmpty;
    final isPayjoin = !hasMissingInputTx &&
        ownedInputCount > 0 &&
        ownedInputCount < bundle.originalTransaction.inputs.length;

    final receivedAmounts = <int>[];
    for (var voutIndex = 0; voutIndex < bundle.originalTransaction.outputs.length; voutIndex++) {
      final out = bundle.originalTransaction.outputs[voutIndex];
      totalOutAmount += out.amount.toInt();

      final outputAddress = derived.outputAddresses[voutIndex];
      final addressExistsInOurAddresses = addresses.contains(outputAddress);

      if (outputAddress.isNotEmpty) {
        outputAddresses.add(outputAddress);
      }

      // Check if the script contains OP_RETURN
      final script = out.scriptPubKey.script;
      if (script.contains('OP_RETURN')) {
        final index = script.indexOf('OP_RETURN');
        if (index + 1 <= script.length) {
          try {
            final opReturnData = script[index + 1].toString();
            final decodedString = utf8.decode(HEX.decode(opReturnData));
            outputAddresses.add('OP_RETURN:$decodedString');
          } catch (_) {
            outputAddresses.add('OP_RETURN:');
          }
        }
      }

      if (addressExistsInOurAddresses) {
        receivedAmounts.add(out.amount.toInt());
        ownedOutputs
            .add({'address': outputAddress, 'amount': out.amount.toInt(), 'vout': voutIndex});
      }

      // TransactionDirection.incoming (default) means the above inputs loop
      // did not swap direction to outgoing yet, no sends so we only receive from this tx
      // and this cannot be a change
      final isOnlyReceive =
          direction == TransactionDirection.incoming && addressExistsInOurAddresses;

      // The above inputs loop found an input that we did send, and we did not receive from
      // this output, so it cannot be change and this can only have been sent externally to
      // someone else.
      final isExternalSend =
          direction == TransactionDirection.outgoing && !addressExistsInOurAddresses;

      // Only count outputs that represent real wallet-facing movement:
      // received funds on a receive, or funds sent away (not change) on a send.
      //
      // Not counted: on a receive, outputs that aren't ours (other recipients,
      // irrelevant to us); on a send, an output that is ours (change coming
      // back - not money we sent away).
      if (isOnlyReceive || isExternalSend) {
        walletDisplayAmount += out.amount.toInt();
      }
    }

    final receivedAllOutputs = receivedAmounts.length == bundle.originalTransaction.outputs.length;
    final sentPartOfInputs = direction == TransactionDirection.outgoing &&
        ownedInputCount > 0 &&
        ownedInputCount < totalInputCount;

    final receivedTheTotalAmounts = receivedAllOutputs && !sentPartOfInputs;

    if (receivedTheTotalAmounts) {
      direction = TransactionDirection.incoming;
      walletDisplayAmount = receivedAmounts.reduce((a, b) => a + b);
    } else if (sentPartOfInputs) {
      // Reliable pre-fetch since ownership comes from scriptSig/witness alone.
      // Uses ownedInputTotal (sums only resolved inputs so far) rather than
      // waiting for full resolution, so it can transiently undercount but
      // never overcount.
      final ownedOutputsTotal = ownedOutputs.fold<int>(0, (sum, o) => sum + (o['amount'] as int));
      final rawDisplayAmount = ownedInputTotal - ownedOutputsTotal;

      // Every owned input's value is known (not just its ownership), so
      // ownedInputTotal can no longer be an undercount.
      final ownedInputsFullyResolved = ownedInputs.length == ownedInputCount;

      if (rawDisplayAmount < 0 && ownedInputsFullyResolved) {
        direction = TransactionDirection.incoming;
        walletDisplayAmount = -rawDisplayAmount;
      } else {
        // Otherwise this is a genuine send; clamp at 0 only while
        // ownedInputTotal may still be an undercount (see above).
        walletDisplayAmount = rawDisplayAmount < 0 ? 0 : rawDisplayAmount;
      }
    }

    final receivedSum = receivedAmounts.isEmpty ? 0 : receivedAmounts.reduce((a, b) => a + b);
    final netFlow = receivedSum - ownedInputTotal;

    if (!hasMissingInputTx &&
        direction == TransactionDirection.outgoing &&
        ownedInputTotal > 0 &&
        netFlow > 0) {
      // Payjoin receive: wallet contributes input but receives net positive.
      // Only trustworthy when all input transactions resolved; otherwise
      // ownedInputTotal is undercounted and netFlow is meaningless.
      direction = TransactionDirection.incoming;
      walletDisplayAmount = netFlow;
    } else if (isPayjoin && direction == TransactionDirection.outgoing) {
      // Payjoin send: net debit minus fee = intended amount. Skipped when the
      // data is inconsistent (negative fee, or a result that isn't positive
      // because the counterparty's input doesn't cover the fee).
      final txFee = inputAmount - totalOutAmount;
      final intendedAmount = ownedInputTotal - receivedSum - txFee;
      if (txFee >= 0 && intendedAmount > 0) {
        walletDisplayAmount = intendedAmount;
      }
    }

    // MWEB HogEx. Needs only the first parent, which the first-pass sync
    // fetches for HogEx candidates (see ElectrumTransactionInfo.isHogExCandidate).
    final firstInput = bundle.ins.isNotEmpty ? bundle.ins.first : null;
    final isHogEx = firstInput != null &&
        isHogExCandidate(bundle.originalTransaction) &&
        isHogExCandidate(firstInput);

    // The network fee is a property of the whole transaction (sum of inputs
    // minus sum of outputs) regardless of which inputs are ours, so it's
    // computable once every input is resolved.
    final isFeeExact = totalInputCount > 0 && alreadyFetchedInputCount == totalInputCount;
    final fee = isFeeExact ? inputAmount - totalOutAmount : null;

    // Ownership/direction/amount need no further resolution once either
    // every input is locally confirmed not ours, or every input has actually
    // been resolved. This is independent of the fee: a settled
    // receive can still be missing its fee (see isFeeExact above), which is
    // what ElectrumTransactionResolver's shared resolution loop
    // (_buildPendingQueue/_runResolutionLoop in electrum_transaction_resolver.dart)
    // fills in afterward, at lower priority than resolving owned inputs.
    final needsResolution = ownedInputCount > 0 || txHasAnyUnknownInput;
    final inputsOwnershipFullyResolved =
        !needsResolution || alreadyFetchedInputCount == totalInputCount;

    // Pure receive, confirmed purely from local input data with nothing
    // ambiguous - no input amounts are needed for the display amount here.
    final allInputsConfirmedNotOurs = ownedInputCount == 0 && !txHasAnyUnknownInput;

    // Full self-ownership send (no foreign inputs at all) - the co-spend
    // formula's dependency on "this wallet's own inputs" covers every input.
    final allInputsOwned = ownedInputCount == totalInputCount;

    // Partial-ownership send, but every owned input has already been
    // resolved - the formula's dependency on this wallet's own inputs is
    // fully satisfied regardless of any still-unresolved foreign inputs.
    // Inputs whose ownership can't be derived locally (e.g. P2TR key-path)
    // may still turn out to be ours, so they must be resolved too.
    final hasOwnedInputs = ownedInputCount > 0;
    final everyOwnedInputResolved = ownedInputs.length == ownedInputCount;
    final noUnknownInputsPending = !txHasAnyUnknownInput;
    final allOwnedInputsResolved =
        hasOwnedInputs && everyOwnedInputResolved && noUnknownInputsPending;

    // Unlike inputsOwnershipFullyResolved, the display amount can be exact
    // without every foreign input resolving - each case above depends only
    // on this wallet's own inputs. Lets isAmountPending
    // (transaction_details_view_model.dart, transaction_list_item.dart) show
    // the final amount without waiting on unrelated foreign inputs.
    final isWalletDisplayAmountExact = receivedTheTotalAmounts ||
        allInputsConfirmedNotOurs ||
        allInputsOwned ||
        allOwnedInputsResolved;

    final walletCurrency = walletTypeToCryptoCurrency(type);
    final feeMoney = fee != null ? Money.fromInt(fee, walletCurrency) : null;
    final txSize = virtualSize(bundle.originalTransaction);
    return ElectrumTransactionInfo(
      type,
      id: bundle.originalTransaction.txId(),
      height: height,
      isPending: bundle.confirmations == 0,
      isReplaced: false,
      inputAddresses: inputAddresses,
      outputAddresses: outputAddresses,
      fee: feeMoney,
      direction: direction,
      amount: Money.fromInt(walletDisplayAmount, walletCurrency),
      date: date,
      isHogEx: isHogEx,
      inputsOwnershipFullyResolved: inputsOwnershipFullyResolved,
      additionalInfo: {
        'unresolvedInputTxids': unresolvedInputTxids,
        'txSize': txSize,
        'ownedInputs': ownedInputs,
        'ownedOutputs': ownedOutputs,
        'isWalletDisplayAmountExact': isWalletDisplayAmountExact,
        'totalInputCount': totalInputCount,
        // A coinbase tx has no fee to resolve; see needsResolution.
        'isCoinbase': bundle.originalTransaction.inputs.any((i) => isCoinbaseTxId(i.txId)),
        // Size of the address set this was classified against; see
        // ElectrumTransactionResolver.needsAddressRecheck.
        'addressSetSizeKey': addresses.length,
        if (isPayjoin) 'isPayjoin': true,
        if (isPayjoin) 'payjoinDirection': direction.name,
        if (isPayjoin) 'pjWalletInput': ownedInputTotal,
        if (isPayjoin) 'pjReceived': receivedSum,
        if (isPayjoin) 'pjNetFlow': netFlow,
      },
      confirmations: bundle.confirmations,
    );
  }

  factory ElectrumTransactionInfo.fromJson(Map<String, dynamic> data, WalletType type) {
    final inputAddresses = data['inputAddresses'] as List<dynamic>? ?? [];
    final outputAddresses = data['outputAddresses'] as List<dynamic>? ?? [];
    final unspents = data['unspents'] as List<dynamic>? ?? [];
    final additionalInfo = data['additionalInfo'] as Map<String, dynamic>?;
    final isLightning = (additionalInfo?['isLightning'] as bool?) == true;

    final currency = isLightning ? CryptoCurrency.btcln : walletTypeToCryptoCurrency(type);

    return ElectrumTransactionInfo(
      type,
      id: data['id'] as String,
      height: data['height'] as int?,
      amount: Money.fromInt(data['amount'] as int, currency),
      fee: data['fee'] != null ? Money.fromInt(data['fee'] as int, currency) : null,
      direction: parseTransactionDirectionFromInt(data['direction'] as int),
      date: DateTime.fromMillisecondsSinceEpoch(data['date'] as int),
      isPending: data['isPending'] as bool,
      isReplaced: data['isReplaced'] as bool? ?? false,
      confirmations: data['confirmations'] as int,
      accountIndex: data['accountIndex'] as int?,
      inputAddresses:
          inputAddresses.isEmpty ? [] : inputAddresses.map((e) => e.toString()).toList(),
      outputAddresses:
          outputAddresses.isEmpty ? [] : outputAddresses.map((e) => e.toString()).toList(),
      to: data['to'] as String?,
      unspents: unspents
          .map((unspent) =>
              BitcoinSilentPaymentsUnspent.fromJSON(null, unspent as Map<String, dynamic>))
          .toList(),
      isReceivedSilentPayment: data['isReceivedSilentPayment'] as bool? ?? false,
      // Records written before this field existed have no ownership flag. On
      // the old model a missing input tx was stored as fee == null, so that
      // is the legacy "missing data" marker: only those re-queue for resolution.
      // Avoids all txs showing up as "Loading..." on app update
      inputsOwnershipFullyResolved:
          data['inputsOwnershipFullyResolved'] as bool? ?? (data['fee'] != null),
      additionalInfo: additionalInfo,
    );
  }

  final WalletType type;

  bool get needsResolution => resolutionState != TransactionResolutionState.settled;

  @override
  TransactionResolutionState get resolutionState {
    if (super.resolutionState == TransactionResolutionState.pending) {
      return TransactionResolutionState.pending;
    }

    // A coinbase has no fee to fetch, so a missing fee alone doesn't hold it up.
    final needsFee = fee == null && !isCoinbase;
    final hasWorkLeft = !inputsOwnershipFullyResolved || needsFee;

    if (hasWorkLeft) {
      return TransactionResolutionState.amountFinal;
    }

    return TransactionResolutionState.settled;
  }

  bool get isCoinbase => additionalInfo["isCoinbase"] == true;

  ElectrumTransactionInfo updated(ElectrumTransactionInfo info) {
    return ElectrumTransactionInfo(info.type,
        id: id,
        height: info.height,
        amount: info.amount,
        fee: info.fee,
        direction: direction,
        date: date,
        isPending: isPending,
        isReplaced: isReplaced ?? false,
        inputsOwnershipFullyResolved: inputsOwnershipFullyResolved,
        inputAddresses: inputAddresses,
        outputAddresses: outputAddresses,
        confirmations: info.confirmations,
        accountIndex: accountIndex,
        additionalInfo: additionalInfo);
  }

  Map<String, dynamic> toJson() {
    final m = <String, dynamic>{};
    m['id'] = id;
    m['height'] = height;
    m['amount'] = amount.amount.toInt();
    m['direction'] = direction.index;
    m['date'] = date.millisecondsSinceEpoch;
    m['isPending'] = isPending;
    m['isReplaced'] = isReplaced;
    m['confirmations'] = confirmations;
    m['accountIndex'] = accountIndex;
    m['fee'] = fee?.amount.toInt();
    m['to'] = to;
    m['unspents'] = unspents?.map((e) => e.toJson()).toList() ?? [];
    m['inputAddresses'] = inputAddresses;
    m['outputAddresses'] = outputAddresses;
    m['isReceivedSilentPayment'] = isReceivedSilentPayment;
    m['inputsOwnershipFullyResolved'] = inputsOwnershipFullyResolved;
    m['additionalInfo'] = additionalInfo;
    return m;
  }

  String toString() {
    return 'ElectrumTransactionInfo(id: $id, height: $height, amount: $amount, fee: $fee, direction: $direction, date: $date, isPending: $isPending, isReplaced: $isReplaced, confirmations: $confirmations, accountIndex: $accountIndex, to: $to, unspent: $unspents, inputAddresses: $inputAddresses, outputAddresses: $outputAddresses, additionalInfo: $additionalInfo)';
  }
}

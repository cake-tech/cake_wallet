import 'dart:convert';

import 'package:bitcoin_base/bitcoin_base.dart';
import "package:collection/collection.dart";
import 'package:cw_bitcoin/address_from_output.dart';
import 'package:cw_bitcoin/bitcoin_address_record.dart';
import 'package:cw_bitcoin/bitcoin_amount_format.dart';
import 'package:cw_bitcoin/bitcoin_unspent.dart';
import 'package:cw_core/amount/money.dart';
import "package:cw_core/bitcoin_cash_token.dart";
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/currency_for_wallet_type.dart';
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/transaction_info.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:hex/hex.dart';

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
  int? accountIndex;
  List<BitcoinSilentPaymentsUnspent>? unspents;
  bool isReceivedSilentPayment;
  bool isHogEx;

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
    Map<String, dynamic>? additionalInfo,
  }) {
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
      {required Set<String> addresses, int? height, List<BitcoinCashToken> tokens = const []}) {
    final date = bundle.time != null
        ? DateTime.fromMillisecondsSinceEpoch(bundle.time! * 1000)
        : DateTime.now();
    var direction = TransactionDirection.incoming;
    var amount = 0;
    var inputAmount = 0;
    var walletInputCount = 0;
    var walletInputAmount = 0;
    var totalOutAmount = 0;
    List<String> inputAddresses = [];
    List<String> outputAddresses = [];

    var hasMissingInputTx = false;
    for (var i = 0; i < bundle.originalTransaction.inputs.length; i++) {
      final input = bundle.originalTransaction.inputs[i];
      final inputTransaction = i < bundle.ins.length ? bundle.ins[i] : null;
      if (inputTransaction == null || input.txIndex >= inputTransaction.outputs.length) {
        hasMissingInputTx = true;
        continue;
      }
      final outTransaction = inputTransaction.outputs[input.txIndex];
      inputAmount += outTransaction.amount.toInt();
      if (addresses.contains(addressFromOutputScript(outTransaction.scriptPubKey, network))) {
        direction = TransactionDirection.outgoing;
        inputAddresses.add(addressFromOutputScript(outTransaction.scriptPubKey, network));
        walletInputAmount += outTransaction.amount.toInt();
        walletInputCount++;
      }
    }

    // Payjoin detection requires full input data: with a missing input transaction,
    // walletInputAmount is undercounted and walletInputCount no longer reflects the
    // wallet's true input contribution, so a normal send with change can look like a
    // payjoin (spurious isPayjoin / pjNetFlow flip the tx direction in the UI).
    final isPayjoin = !hasMissingInputTx &&
        walletInputCount > 0 &&
        walletInputCount < bundle.originalTransaction.inputs.length;

    final receivedAmounts = <int>[];
    int spendableOutputCount = 0;

    for (final out in bundle.originalTransaction.outputs) {
      totalOutAmount += out.amount.toInt();
      final addressExists = addresses.contains(addressFromOutputScript(out.scriptPubKey, network));
      final address = addressFromOutputScript(out.scriptPubKey, network);

      if (address.isNotEmpty) outputAddresses.add(address);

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
      } else {
        spendableOutputCount++;
      }

      if (addressExists) {
        receivedAmounts.add(out.amount.toInt());
      }

      if ((direction == TransactionDirection.incoming && addressExists) ||
          (direction == TransactionDirection.outgoing && !addressExists)) {
        amount += out.amount.toInt();
      }
    }

    final allOutputsOwn =
        receivedAmounts.isNotEmpty && receivedAmounts.length == spendableOutputCount;

    final isSelfSend = !hasMissingInputTx &&
        allOutputsOwn &&
        walletInputCount == bundle.originalTransaction.inputs.length;

    if (isSelfSend) {
      direction = TransactionDirection.outgoing;
      amount = inputAmount - totalOutAmount;
    }

    final receivedSum = receivedAmounts.isEmpty ? 0 : receivedAmounts.reduce((a, b) => a + b);
    final netFlow = receivedSum - walletInputAmount;

    if (!hasMissingInputTx &&
        direction == TransactionDirection.outgoing &&
        walletInputAmount > 0 &&
        netFlow > 0) {
      // Payjoin receive: wallet contributes input but receives net positive.
      // Only trustworthy when all input transactions resolved; otherwise
      // walletInputAmount is undercounted and netFlow is meaningless.
      direction = TransactionDirection.incoming;
      amount = netFlow;
    } else if (isPayjoin && direction == TransactionDirection.outgoing) {
      // Payjoin send: net debit minus fee = intended amount
      amount = walletInputAmount - receivedSum - (inputAmount - totalOutAmount);
    }

    // MWEB HogEx
    final isHogExTx = (BtcTransaction tx) {
      if (tx.inputs.isEmpty || tx.inputs.first.txIndex > 0 || tx.outputs.isEmpty) return false;
      final b = tx.outputs.first.scriptPubKey.toBytes();
      return b.length == 34 && b[0] == 88 && b[1] == 32;
    };
    final firstInput = bundle.ins.isNotEmpty ? bundle.ins.first : null;
    final isHogEx =
        firstInput != null && isHogExTx(bundle.originalTransaction) && isHogExTx(firstInput);

    final fee = hasMissingInputTx ? null : inputAmount - totalOutAmount;
    final walletCurrency = walletTypeToCryptoCurrency(type);
    final feeMoney = fee != null ? Money.fromInt(fee, walletCurrency) : null;

    // A token output only holds a few satoshis, what matters to the user is the token amount
    final tokenFlows = hasMissingInputTx || tokens.isEmpty
        ? const <String, BigInt>{}
        : _tokenNetFlows(bundle, network, addresses);
    final token = tokens.firstWhereOrNull((token) => tokenFlows.containsKey(token.category));
    final tokenFlow = token != null ? Money(tokenFlows[token.category]!, token) : null;
    final hiddenTokens = {
      for (final category in tokenFlows.keys)
        if (!tokens.any((token) => token.category == category)) category,
      // Without all inputs the token amount is unknown until the payment is loaded again
      if (hasMissingInputTx && tokens.isNotEmpty)
        for (final output in bundle.originalTransaction.outputs)
          if (output.cashToken case final token? when token.hasAmount) token.category,
    };
    if (tokenFlow != null) {
      direction =
          tokenFlow.isNegative ? TransactionDirection.outgoing : TransactionDirection.incoming;
    }

    return ElectrumTransactionInfo(type,
        id: bundle.originalTransaction.txId(),
        height: height,
        isPending: bundle.confirmations == 0,
        isReplaced: false,
        inputAddresses: inputAddresses,
        outputAddresses: outputAddresses,
        fee: feeMoney,
        direction: direction,
        amount: tokenFlow?.abs() ?? Money.fromInt(amount, walletCurrency),
        date: date,
        isHogEx: isHogEx,
        additionalInfo: {
          'hasMissingInputTx': hasMissingInputTx,
          // A swap of tokens has inputs of others too, but its amount is not in satoshis
          if (isPayjoin && tokenFlow == null) ...{
            'isPayjoin': true,
            'payjoinDirection': direction.name,
            'pjWalletInput': walletInputAmount,
            'pjReceived': receivedSum,
            'pjNetFlow': netFlow,
          },
          if (isSelfSend) "isSelfSend": true,
          if (hiddenTokens.isNotEmpty) "hiddenTokens": hiddenTokens.toList(),
        },
        confirmations: bundle.confirmations);
  }

  /// What the transaction adds to or takes from the wallet, by the category of the token
  static Map<String, BigInt> _tokenNetFlows(
      ElectrumTransactionBundle bundle, BasedUtxoNetwork network, Set<String> addresses) {
    final netFlow = <String, BigInt>{};

    void count(TxOutput output, {required bool isSpent}) {
      final token = output.cashToken;
      // The balance leaves out coins that hold an NFT too
      if (token == null || !token.hasAmount || token.hasNFT) return;
      if (!addresses.contains(addressFromOutputScript(output.scriptPubKey, network))) return;

      final amount = isSpent ? -token.amount : token.amount;
      netFlow[token.category] = (netFlow[token.category] ?? BigInt.zero) + amount;
    }

    for (var i = 0; i < bundle.originalTransaction.inputs.length; i++) {
      final input = bundle.originalTransaction.inputs[i];
      count(bundle.ins[i]!.outputs[input.txIndex], isSpent: true);
    }

    for (final output in bundle.originalTransaction.outputs) {
      count(output, isSpent: false);
    }

    return netFlow..removeWhere((_, amount) => amount == BigInt.zero);
  }

  factory ElectrumTransactionInfo.fromJson(Map<String, dynamic> data, WalletType type) {
    final inputAddresses = data['inputAddresses'] as List<dynamic>? ?? [];
    final outputAddresses = data['outputAddresses'] as List<dynamic>? ?? [];
    final unspents = data['unspents'] as List<dynamic>? ?? [];
    final additionalInfo = data['additionalInfo'] as Map<String, dynamic>?;
    final isLightning = (additionalInfo?['isLightning'] as bool?) == true;

    final currency = isLightning ? CryptoCurrency.btcln : walletTypeToCryptoCurrency(type);
    final token = data['cashToken'] as Map<String, dynamic>?;

    return ElectrumTransactionInfo(
      type,
      id: data['id'] as String,
      height: data['height'] as int?,
      amount: Money.fromInt(
          data['amount'] as int, token != null ? BitcoinCashToken.fromMap(token) : currency),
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
      additionalInfo: additionalInfo,
    );
  }

  final WalletType type;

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
    m['additionalInfo'] = additionalInfo;
    if (amount.currency case final BitcoinCashToken token) m['cashToken'] = token.toMap();
    return m;
  }

  String toString() {
    return 'ElectrumTransactionInfo(id: $id, height: $height, amount: $amount, fee: $fee, direction: $direction, date: $date, isPending: $isPending, isReplaced: $isReplaced, confirmations: $confirmations, accountIndex: $accountIndex, to: $to, unspent: $unspents, inputAddresses: $inputAddresses, outputAddresses: $outputAddresses, additionalInfo: $additionalInfo)';
  }
}

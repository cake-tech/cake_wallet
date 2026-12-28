import 'package:bbqrdart/bbqrdart.dart';
import 'package:cw_bitcoin/address_from_output.dart';
import 'package:cw_bitcoin/electrum_wallet.dart';
import 'package:cw_bitcoin/input_ownership.dart';
import 'package:cw_core/amount/money.dart';
import 'package:flutter/foundation.dart';
import 'package:grpc/grpc.dart';
import 'package:cw_bitcoin/exceptions.dart';
import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_core/pending_transaction.dart';
import 'package:cw_bitcoin/electrum.dart';
import 'package:cw_bitcoin/electrum_transaction_info.dart';
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:cw_mweb/cw_mweb.dart';
import 'package:cw_mweb/mwebd.pb.dart';
import 'package:ur/cbor_lite.dart';
import 'package:ur/ur.dart';
import 'package:ur/ur_encoder.dart';

class PendingBitcoinTransaction with PendingTransaction {
  PendingBitcoinTransaction(
    this._tx,
    this.type, {
    required this.accountIndex,
    required this.electrumClient,
    required this.amount,
    required this.fee,
    required this.feeRate,
    this.network,
    required this.hasChange,
    this.isSendAll = false,
    this.hasTaprootInputs = false,
    this.isMweb = false,
    this.utxos = const [],
    this.ownAddresses,
    this.derivedOutputs = const [],
    this.publicKeys,
    this.commitOverride,
    this.unsignedPsbt,
    required this.isViewOnly,
  }) : _listeners = <void Function(ElectrumTransactionInfo transaction)>[];

  final WalletType type;
  final BtcTransaction _tx;
  final int? accountIndex;
  final ElectrumClient electrumClient;
  final String feeRate;
  final BasedUtxoNetwork? network;
  final bool isSendAll;
  final bool hasChange;
  final bool hasTaprootInputs;
  final bool isViewOnly;
  List<UtxoWithAddress> utxos;
  final Set<String> Function(int? accountIndex)? ownAddresses;

  final List<BitcoinOutput> derivedOutputs;

  bool isMweb;
  String? changeAddressOverride;
  String? idOverride;
  String? hexOverride;
  List<String>? outputAddresses;
  final Map<String, PublicKeyWithDerivationPath>? publicKeys;
  Future<void> Function()? commitOverride;

  Uint8List? unsignedPsbt;

  @override
  final Money amount;

  @override
  final Money fee;

  @override
  String get id => idOverride ?? _tx.txId();

  @override
  String get hex => hexOverride ?? _tx.serialize();

  @override
  String get amountFormatted => amount.toString();

  @override
  int? get outputCount => _tx.outputs.length;

  List<TxOutput> get outputs => _tx.outputs;

  bool get hasSilentPayment => _tx.hasSilentPayment;

  List<String?> get stealthAddresses => derivedOutputs
      .where((out) => !out.isChange)
      .map((out) =>
          out.isSilentPayment ? out.address.toAddress(network ?? BitcoinNetwork.mainnet) : null)
      .toList();

  PendingChange? get change {
    try {
      final change = _tx.outputs.firstWhere((out) => out.isChange);
      if (changeAddressOverride != null) {
        return PendingChange(changeAddressOverride!, change.amount);
      }
      return PendingChange(change.scriptPubKey.toAddress(network: network), change.amount);
    } catch (_) {
      return null;
    }
  }

  final List<void Function(ElectrumTransactionInfo transaction)> _listeners;

  Future<void> _commit() async {
    int? callId;

    final result = await electrumClient.broadcastTransaction(
        transactionRaw: hex, network: network, idCallback: (id) => callId = id);

    if (result.isEmpty) {
      if (callId != null) {
        final error = electrumClient.getErrorMessage(callId!);

        if (error.contains("dust")) {
          if (hasChange) {
            throw BitcoinTransactionCommitFailedDustChange();
          } else if (!isSendAll) {
            throw BitcoinTransactionCommitFailedDustOutput();
          } else {
            throw BitcoinTransactionCommitFailedDustOutputSendAll();
          }
        }

        if (error.contains("bad-txns-vout-negative")) {
          throw BitcoinTransactionCommitFailedVoutNegative();
        }

        if (error.contains("non-BIP68-final")) {
          throw BitcoinTransactionCommitFailedBIP68Final();
        }

        if (error.contains("min fee not met")) {
          throw BitcoinTransactionCommitFailedLessThanMin();
        }

        throw BitcoinTransactionCommitFailed(errorMessage: error);
      }

      throw BitcoinTransactionCommitFailed();
    }
  }

  Future<void> _ltcCommit() async {
    try {
      final resp = await CwMweb.broadcast(BroadcastRequest(rawTx: BytesUtils.fromHexString(hex)));
      idOverride = resp.txid;
    } on GrpcError catch (e) {
      throw BitcoinTransactionCommitFailed(errorMessage: e.message);
    } catch (e) {
      throw BitcoinTransactionCommitFailed(errorMessage: "Unknown error: ${e.toString()}");
    }
  }

  @override
  Future<void> commit() async {
    if (commitOverride != null) {
      return commitOverride?.call();
    }

    if (isMweb) {
      await _ltcCommit();
    } else {
      await _commit();
    }

    _listeners.forEach((listener) => listener(transactionInfo()));
  }

  void addListener(void Function(ElectrumTransactionInfo transaction) listener) =>
      _listeners.add(listener);

  ElectrumTransactionInfo transactionInfo() => _infoFromSpentCoins() ?? _infoWithoutCoins();

  ElectrumTransactionInfo _infoWithoutCoins() => ElectrumTransactionInfo(
        type,
        id: id,
        height: 0,
        amount: amount,
        direction: TransactionDirection.outgoing,
        date: DateTime.now(),
        isPending: true,
        isReplaced: false,
        confirmations: 0,
        accountIndex: accountIndex,
        inputAddresses: _tx.inputs.map((input) => input.txId).toList(),
        outputAddresses: outputAddresses,
        fee: fee,
        // The coins aren't known here, so the background pass still has to add them.
        inputsOwnershipFullyResolved: false,
        additionalInfo: {"isWalletDisplayAmountExact": true},
      );

  // The same record a later refetch would build, without waiting for the node.
  ElectrumTransactionInfo? _infoFromSpentCoins() {
    final addresses = ownAddresses?.call(accountIndex);
    final network = this.network;
    if (isMweb || addresses == null || network == null) {
      return null;
    }

    final coinsByOutpoint = {
      for (final coin in utxos) "${coin.utxo.txHash}:${coin.utxo.vout}": coin,
    };
    final coins =
        _tx.inputs.map((input) => coinsByOutpoint["${input.txId}:${input.txIndex}"]).nonNulls;
    if (coins.length != _tx.inputs.length) {
      return null;
    }

    final spentOutputs = [
      for (final coin in coins)
        TxOutput(amount: coin.utxo.value, scriptPubKey: coin.ownerDetails.address.toScriptPubKey()),
    ];

    return ElectrumTransactionInfo.fromElectrumBundle(
      ElectrumTransactionBundle(_tx, ins: const [], confirmations: 0),
      type,
      network,
      addresses: addresses,
      height: 0,
      spentOutputs: spentOutputs,
      derived: DerivedTransactionAddresses(
        inputOwnership: [
          for (final output in spentOutputs)
            InputOwnership.owned(addressFromOutputScript(output.scriptPubKey, network)),
        ],
        outputAddresses: [
          for (final output in _tx.outputs) addressFromOutputScript(output.scriptPubKey, network),
        ],
      ),
    )..accountIndex = accountIndex;
  }

  @override
  bool shouldCommitUR() => isViewOnly;

  @override
  Future<Map<String, String>> commitUR() {
    var sourceBytes = unsignedPsbt!;
    var cborEncoder = CBOREncoder();
    cborEncoder.encodeBytes(sourceBytes);
    var ur = UR("psbt", cborEncoder.getBytes());
    var urLegacy = UR("crypto-psbt", cborEncoder.getBytes());
    // var ur = UR("psbt", Uint8List.fromList(List.generate(64*1024, (int x) => x % 256)));
    var encoded = UREncoder(ur, 120);
    var encodedLegacy = UREncoder(urLegacy, 120);
    List<String> values = [];
    List<String> valuesLegacy = [];
    while (!encoded.isComplete) {
      values.add(encoded.nextPart());
      valuesLegacy.add(encodedLegacy.nextPart());
    }

    final bbqrObj = BBQRPsbt.fromUint8List(sourceBytes);
    List<String> bbqr = [
      bbqrObj.asString(),
    ];
    while (!bbqrObj.isDone) {
      bbqrObj.next();
      bbqr.add(bbqrObj.asString());
    }

    return Future.value({
      "Cupcake bcur": values.join("\n"),
      "ColdCard bbqr": bbqr.join("\n"),
      if (kDebugMode) "SeedSigner bcur legacy": valuesLegacy.join("\n"),
    });
  }
}

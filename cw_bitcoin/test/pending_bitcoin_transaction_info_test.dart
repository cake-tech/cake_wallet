import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/electrum.dart";
import "package:cw_bitcoin/electrum_transaction_info.dart";
import "package:cw_bitcoin/electrum_transaction_resolver.dart";
import "package:cw_bitcoin/pending_bitcoin_transaction.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/transaction_direction.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter_test/flutter_test.dart";

const _network = BitcoinNetwork.mainnet;

final _keys = [for (var i = 1; i <= 5; i++) ECPrivate.fromHex("$i".padLeft(64, "0"))];

// One coin of each address type the wallet can spend from.
final List<BitcoinBaseAddress> _ownCoins = [
  _keys[0].getPublic().toP2wpkhAddress(),
  _keys[1].getPublic().toP2pkhAddress(),
  _keys[2].getPublic().toP2wpkhInP2sh(),
  _keys[3].getPublic().toTaprootAddress(),
];
final _change = _keys[4].getPublic().toP2wpkhAddress();
final _recipient = ECPrivate.fromHex("9".padLeft(64, "0")).getPublic().toP2wpkhAddress();
final _ownAddresses = {
  for (final address in [..._ownCoins, _change]) address.toAddress(_network),
};

TxOutput _output(int amount, BitcoinBaseAddress address) =>
    TxOutput(amount: BigInt.from(amount), scriptPubKey: address.toScriptPubKey());

// Each parent keeps our coin at output 1, so mixing up outputs would show.
final _parents = [
  for (final address in _ownCoins)
    BtcTransaction(
      inputs: [TxInput(txId: "ee" * 32, txIndex: 0)],
      outputs: [_output(7, _recipient), _output(1000, address)],
    ),
];

BtcTransaction _payment(List<TxOutput> outputs) => BtcTransaction(
      inputs: [for (final parent in _parents) TxInput(txId: parent.txId(), txIndex: 1)],
      outputs: outputs,
    );

List<UtxoWithAddress> _utxos() => [
      for (final (index, address) in _ownCoins.indexed)
        UtxoWithAddress(
          utxo: BitcoinUtxo(
            txHash: _parents[index].txId(),
            value: BigInt.from(1000),
            vout: 1,
            scriptType: address.type,
          ),
          ownerDetails: UtxoAddressDetails(
            publicKey: _keys[index].getPublic().toHex(),
            address: address,
          ),
        ),
    ].reversed.toList();

ElectrumTransactionInfo _sent(
  BtcTransaction transaction, {
  required List<UtxoWithAddress> utxos,
  bool isMweb = false,
}) =>
    PendingBitcoinTransaction(
      transaction,
      WalletType.bitcoin,
      accountIndex: 2,
      electrumClient: ElectrumClient(),
      amount: Money.fromInt(3000, CryptoCurrency.btc),
      fee: Money.fromInt(200, CryptoCurrency.btc),
      feeRate: "1",
      network: _network,
      hasChange: true,
      isViewOnly: false,
      isMweb: isMweb,
      utxos: utxos,
      ownAddresses: (_) => _ownAddresses,
    ).transactionInfo();

Map<String, dynamic> _comparable(ElectrumTransactionInfo info) => info.toJson()
  ..remove("date")
  ..remove("accountIndex");

void main() {
  for (final (name, outputs) in [
    ("a payment with change", [_output(3000, _recipient), _output(800, _change)]),
    ("a payment to ourselves", [_output(3000, _ownCoins.first), _output(800, _change)]),
  ]) {
    test("$name is saved complete, exactly as a later refetch would build it", () {
      final transaction = _payment(outputs);
      final info = _sent(transaction, utxos: _utxos());
      final refetched = ElectrumTransactionInfo.fromElectrumBundle(
        ElectrumTransactionBundle(transaction, ins: _parents, confirmations: 0),
        WalletType.bitcoin,
        _network,
        addresses: _ownAddresses,
        height: 0,
      );

      expect(_comparable(info), _comparable(refetched));
      expect(info.needsResolution, isFalse);
      expect(info.accountIndex, 2);
      expect(info.isPending, isTrue);
      expect(info.fee, Money.fromInt(200, CryptoCurrency.btc));
      expect(info.additionalInfo["ownedInputs"], hasLength(_ownCoins.length));
    });
  }

  test("a payment with change shows as sent, without the change", () {
    final info = _sent(
      _payment([_output(3000, _recipient), _output(800, _change)]),
      utxos: _utxos(),
    );

    expect(info.direction, TransactionDirection.outgoing);
    expect(info.amount, Money.fromInt(3000, CryptoCurrency.btc));
  });

  test("without every spent coin it shows its final amount but stays queued", () {
    final transaction = _payment([_output(3000, _recipient), _output(800, _change)]);

    for (final info in [
      _sent(transaction, utxos: const []),
      _sent(transaction, utxos: _utxos().skip(1).toList()),
      _sent(transaction, utxos: _utxos(), isMweb: true),
    ]) {
      expect(info.isAmountPending, isFalse);
      expect(ElectrumTransactionResolver.buildPendingQueue([info]), [info.id]);
    }
  });
}

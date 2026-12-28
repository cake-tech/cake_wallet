import "dart:convert";

import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:flutter_test/flutter_test.dart";

const _memo = "=:ETH.ETH:0x1111111111111111111111111111111111111111:0/1/0";
const _hexLookingMemo = "12345678";

final _inputKey = ECPrivate.fromBytes(List<int>.generate(32, (i) => i + 1));
final _vaultKey = ECPrivate.fromBytes(List<int>.generate(32, (i) => i + 2));
final _changeKey = ECPrivate.fromBytes(List<int>.generate(32, (i) => i + 3));

class _Coin {
  const _Coin({
    required this.name,
    required this.network,
    required this.inputAddress,
    required this.vaultAddress,
    required this.changeAddress,
    required this.inputType,
  });

  final String name;
  final BasedUtxoNetwork network;
  final BitcoinBaseAddress inputAddress;
  final BitcoinBaseAddress vaultAddress;
  final BitcoinBaseAddress changeAddress;
  final BitcoinAddressType inputType;
}

BitcoinBaseAddress _addressFor(_CoinConfig config, ECPrivate key) {
  final pub = key.getPublic();
  if (config.legacy) {
    return P2pkhAddress.fromHash160(h160: pub.toHash160(), network: config.network);
  }
  return P2wpkhAddress.fromProgram(program: pub.toHash160(), network: config.network);
}

class _CoinConfig {
  const _CoinConfig({
    required this.name,
    required this.network,
    required this.legacy,
    required this.inputType,
  });

  final String name;
  final BasedUtxoNetwork network;
  final bool legacy;
  final BitcoinAddressType inputType;
}

_Coin _coin(_CoinConfig config) => _Coin(
  name: config.name,
  network: config.network,
  inputAddress: _addressFor(config, _inputKey),
  vaultAddress: _addressFor(config, _vaultKey),
  changeAddress: _addressFor(config, _changeKey),
  inputType: config.inputType,
);

final _coins = [
  _coin(
    const _CoinConfig(
      name: "BTC",
      network: BitcoinNetwork.mainnet,
      legacy: false,
      inputType: SegwitAddresType.p2wpkh,
    ),
  ),
  _coin(
    const _CoinConfig(
      name: "LTC",
      network: LitecoinNetwork.mainnet,
      legacy: false,
      inputType: SegwitAddresType.p2wpkh,
    ),
  ),
  _coin(
    const _CoinConfig(
      name: "BCH",
      network: BitcoinCashNetwork.mainnet,
      legacy: true,
      inputType: P2pkhAddressType.p2pkh,
    ),
  ),
  _coin(
    const _CoinConfig(
      name: "DOGE",
      network: DogecoinNetwork.mainnet,
      legacy: true,
      inputType: P2pkhAddressType.p2pkh,
    ),
  ),
];

BtcTransaction _build(
  _Coin coin, {
  required String memo,
  int vaultAmount = 40000,
  int changeAmount = 59000,
  int fee = 1000,
}) {
  final inputValue = vaultAmount + changeAmount + fee;
  final utxo = UtxoWithAddress(
    utxo: BitcoinUtxo(
      txHash: "aa" * 32,
      value: BigInt.from(inputValue),
      vout: 0,
      scriptType: coin.inputType,
    ),
    ownerDetails: UtxoAddressDetails(
      publicKey: _inputKey.getPublic().toHex(),
      address: coin.inputAddress,
    ),
  );
  final outputs = <BitcoinBaseOutput>[
    BitcoinOutput(address: coin.vaultAddress, value: BigInt.from(vaultAmount)),
    BitcoinOutput(address: coin.changeAddress, value: BigInt.from(changeAmount), isChange: true),
  ];
  final BasedBitcoinTransacationBuilder builder = coin.network is BitcoinCashNetwork
      ? ForkedTransactionBuilder(
          utxos: [utxo],
          outputs: outputs,
          fee: BigInt.from(fee),
          network: coin.network,
          memo: memo,
          outputOrdering: BitcoinOrdering.none,
        )
      : BitcoinTransactionBuilder(
          utxos: [utxo],
          outputs: outputs,
          fee: BigInt.from(fee),
          network: coin.network,
          memo: memo,
          outputOrdering: BitcoinOrdering.none,
        );
  final transaction = builder.buildTransaction(
    (digest, utxo, publicKey, sighash) => _inputKey.signInput(digest, sigHash: sighash),
  );
  return BtcTransaction.fromRaw(transaction.toHex());
}

void _expectExactTransaction(
  _Coin coin,
  BtcTransaction tx, {
  required List<int> memoBytes,
  int vaultAmount = 40000,
  int changeAmount = 59000,
  int fee = 1000,
}) {
  expect(tx.inputs, hasLength(1));
  expect(tx.outputs, hasLength(3));

  final opReturns = tx.outputs
      .where(
        (output) =>
            output.scriptPubKey.script.isNotEmpty &&
            output.scriptPubKey.script.first == BitcoinOpCodeConst.OP_RETURN,
      )
      .toList();
  expect(opReturns, hasLength(1), reason: "${coin.name} must have one OP_RETURN");
  final opReturn = opReturns.single;
  expect(opReturn.amount, BigInt.zero);
  expect(opReturn.scriptPubKey.script, hasLength(2));
  final dataHex = opReturn.scriptPubKey.script[1] as String;
  expect(BytesUtils.fromHexString(dataHex), memoBytes);

  final vaultScript = coin.vaultAddress.toScriptPubKey().toHex();
  final changeScript = coin.changeAddress.toScriptPubKey().toHex();
  final vault = tx.outputs.where(
    (output) =>
        output.scriptPubKey.toHex() == vaultScript && output.amount == BigInt.from(vaultAmount),
  );
  expect(vault, hasLength(1), reason: "${coin.name} vault output amount/script");
  final change = tx.outputs.where(
    (output) =>
        output.scriptPubKey.toHex() == changeScript && output.amount == BigInt.from(changeAmount),
  );
  expect(change, hasLength(1), reason: "${coin.name} change output amount/script");

  final outSum = tx.outputs.fold<BigInt>(BigInt.zero, (sum, out) => sum + out.amount);
  expect(outSum + BigInt.from(fee), BigInt.from(40000 + 59000 + 1000));
}

void main() {
  for (final coin in _coins) {
    group("${coin.name} memo transaction", () {
      test("builds one OP_RETURN with exact UTF-8 memo, vault amount and change", () {
        final tx = _build(coin, memo: _memo);
        _expectExactTransaction(coin, tx, memoBytes: utf8.encode(_memo));
      });

      test("preserves a hex-looking memo when passed as hex-encoded UTF-8", () {
        final encoded = BytesUtils.toHexString(utf8.encode(_hexLookingMemo));
        final tx = _build(coin, memo: encoded);
        _expectExactTransaction(coin, tx, memoBytes: utf8.encode(_hexLookingMemo));
      });
    });
  }
}

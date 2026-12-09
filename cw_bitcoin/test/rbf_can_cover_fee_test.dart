import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:cw_bitcoin/bitcoin_address_record.dart';
import 'package:cw_bitcoin/bitcoin_unspent.dart';
import 'package:cw_bitcoin/electrum_wallet.dart';
import 'package:test/test.dart';

const _network = BitcoinNetwork.mainnet;
const _dust = 546;
const _changeAddress = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4';
const _receiverAddress = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';

TxOutput _output(String address, int amount) => TxOutput(
      amount: BigInt.from(amount),
      scriptPubKey: P2wpkhAddress.fromAddress(address: address, network: _network).toScriptPubKey(),
    );

BitcoinUnspent _coin(int value) {
  final record = BitcoinAddressRecord(
    _receiverAddress,
    index: 0,
    type: SegwitAddresType.p2wpkh,
    network: _network,
  );
  return BitcoinUnspent(record, 'bb', value, 0)..confirmations = 3;
}

bool _canCover(
  int fee, {
  List<TxOutput>? outputs,
  Set<String> change = const {_changeAddress},
  List<BitcoinUnspent> coins = const [],
}) =>
    rbfCanCoverFee(
      remainingFee: fee,
      outputs: outputs ?? [_output(_receiverAddress, 10000), _output(_changeAddress, 989859)],
      changeAddresses: change,
      extraCoins: coins,
      dust: _dust,
      network: _network,
    );

void main() {
  group('rbfCanCoverFee', () {
    test('pays from change even when the payment is larger than the remaining balance', () {
      expect(
        _canCover(400, outputs: [_output(_receiverAddress, 999859), _output(_changeAddress, 1000)]),
        isTrue,
      );
    });

    test('change above dust covers the fee', () {
      expect(_canCover(5000), isTrue);
    });

    test('change is kept above dust', () {
      final outputs = [_output(_receiverAddress, 10000), _output(_changeAddress, 1000)];
      expect(_canCover(454, outputs: outputs), isTrue);
      expect(_canCover(455, outputs: outputs), isFalse);
    });

    test('confirmed coins make up the shortfall', () {
      final outputs = [_output(_receiverAddress, 10000), _output(_changeAddress, 600)];
      expect(_canCover(1000, outputs: outputs), isFalse);
      expect(_canCover(1000, outputs: outputs, coins: [_coin(1000)]), isTrue);
    });

    test('a send-all has no change, so the recipient would be cut', () {
      expect(_canCover(100, outputs: [_output(_receiverAddress, 10000)]), isFalse);
    });

    test('an output not in the change set counts as payment', () {
      expect(_canCover(100, change: const {}), isFalse);
    });

    test('a fee that is already covered needs nothing', () {
      expect(_canCover(0, outputs: [_output(_receiverAddress, 10000)]), isTrue);
    });
  });
}

import 'package:bitcoin_base/bitcoin_base.dart';
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_bitcoin/bitcoin_address_record.dart';
import 'package:cw_bitcoin/electrum_wallet.dart';
import 'package:cw_bitcoin/electrum_wallet_exceptions.dart';
import 'package:cw_bitcoin/utils.dart';
import 'package:test/test.dart';

const _network = BitcoinNetwork.mainnet;
final _wallet = Bip32Slip10Secp256k1.fromSeed(List<int>.generate(64, (i) => i));
final _otherWallet = Bip32Slip10Secp256k1.fromSeed(List<int>.generate(64, (i) => i + 100));

BitcoinAddressRecord _walletAddress({required int account, required bool isChange, int index = 0}) {
  final hd = _wallet.derivePath("m/84'/0'/$account'/${isChange ? 1 : 0}") as Bip32Slip10Secp256k1;
  return BitcoinAddressRecord(
    generateP2WPKHAddress(hd: hd, network: _network, index: index),
    index: index,
    accountIndex: account,
    isHidden: isChange,
    type: SegwitAddresType.p2wpkh,
    network: _network,
  );
}

TxOutput _output(String address, int amount) => TxOutput(
      amount: BigInt.from(amount),
      scriptPubKey: P2wpkhAddress.fromAddress(address: address, network: _network).toScriptPubKey(),
    );

void main() {
  final account0Change = _walletAddress(account: 0, isChange: true);
  final account1Receive = _walletAddress(account: 1, isChange: false);
  final account1Change = _walletAddress(account: 1, isChange: true);
  final changeAddresses = [account0Change, account1Change];

  final externalAddress = generateP2WPKHAddress(
    hd: _otherWallet.derivePath("m/84'/0'/0'/0") as Bip32Slip10Secp256k1,
    network: _network,
    index: 0,
  );

  group('rbfReceiverAmount', () {
    test('counts a send to an address of another wallet and ignores the change', () {
      final amount = rbfReceiverAmount(
        outputs: [_output(externalAddress, 8000), _output(account0Change.address, 5000)],
        changeAddresses: changeAddresses,
        network: _network,
      );

      expect(amount, 8000);
    });

    test('counts a send-all to an address of another wallet, with no change output', () {
      final amount = rbfReceiverAmount(
        outputs: [_output(externalAddress, 13000)],
        changeAddresses: changeAddresses,
        network: _network,
      );

      expect(amount, 13000);
    });

    test('counts a send from account 0 to account 1 of the same wallet and ignores the change', () {
      final amount = rbfReceiverAmount(
        outputs: [_output(account1Receive.address, 8288), _output(account0Change.address, 5000)],
        changeAddresses: changeAddresses,
        network: _network,
      );

      expect(amount, 8288);
    });

    test('counts a send-all from account 0 to account 1 of the same wallet, with no change output',
        () {
      final amount = rbfReceiverAmount(
        outputs: [_output(account1Receive.address, 13288)],
        changeAddresses: changeAddresses,
        network: _network,
      );

      expect(amount, 13288);
    });

    test('throws when a receive address is passed as a change address', () {
      expect(
        () => rbfReceiverAmount(
          outputs: [_output(account1Receive.address, 8288)],
          changeAddresses: [account0Change, account1Receive],
          network: _network,
        ),
        throwsA(isA<RbfException>()),
      );
    });
  });
}

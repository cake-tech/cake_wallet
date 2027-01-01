import 'dart:typed_data';

import 'package:bip32/bip32.dart' as bip32;
import 'package:bip39/bip39.dart' as bip39;
import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:cw_core/utils/bip39_seed.dart';
import 'package:cw_core/wallet_info.dart';
import 'package:polyseed/polyseed.dart';

/// BIP32 on secp256k1, the derivation of Cake Wallet and Exodus
const moneroBip39DerivationPath = "m/44'/128'/0'/0/0";

/// SLIP-0010 on ed25519, the derivation of Trezor
const moneroSlip10DerivationPath = "m/44'/128'/0'";

bool isBip39Seed(String mnemonic) => bip39.validateMnemonic(mnemonic);

String getBip39Seed() => bip39.generateMnemonic();

String getLegacySeedFromBip39(String mnemonic, {int accountIndex = 0, String passphrase = ""}) =>
    _toLegacySeed(_getSpendKey(mnemonic, accountIndex: accountIndex, passphrase: passphrase));

String getLegacySeedFromBip39Slip10(String mnemonic,
        {int accountIndex = 0, String passphrase = ""}) =>
    _toLegacySeed(_getSlip10SpendKey(mnemonic, accountIndex: accountIndex, passphrase: passphrase));

/// The wallets a bip39 seed can stand for. The primary address tells them apart, as there is no
/// way to look up which of them has been used.
List<DerivationInfo> getBip39Derivations(String mnemonic, {String passphrase = ""}) => [
      DerivationInfo(
        derivationType: DerivationType.bip39,
        derivationPath: moneroBip39DerivationPath,
        description: "Cake Wallet, Exodus",
        address: _getPrimaryAddress(_getSpendKey(mnemonic, passphrase: passphrase)),
      ),
      DerivationInfo(
        derivationType: DerivationType.bip39,
        derivationPath: moneroSlip10DerivationPath,
        description: "Trezor (SLIP-0010)",
        address: _getPrimaryAddress(_getSlip10SpendKey(mnemonic, passphrase: passphrase)),
      ),
    ];

Uint8List _getSpendKey(String mnemonic, {int accountIndex = 0, String passphrase = ""}) {
  final seed = bip39MnemonicToSeed(mnemonic, passphrase: passphrase);

  final bip32KeyPair = bip32.BIP32.fromSeed(seed).derivePath("m/44'/128'/$accountIndex'/0/0");

  return _reduceECKey(bip32KeyPair.privateKey!);
}

Uint8List _getSlip10SpendKey(String mnemonic, {int accountIndex = 0, String passphrase = ""}) {
  final seed = bip39MnemonicToSeed(mnemonic, passphrase: passphrase);

  final slip10KeyPair = Bip32Slip10Ed25519.fromSeed(seed).derivePath("m/44'/128'/$accountIndex'");

  return _reduceECKey(Uint8List.fromList(slip10KeyPair.privateKey.raw));
}

String _toLegacySeed(Uint8List spendKey) =>
    LegacySeedLang.getByEnglishName("English").encodePhrase(spendKey.toHexString());

String _getPrimaryAddress(Uint8List spendKey) =>
    Monero.fromPrivateSpendKey(spendKey).primaryAddress;

const _ed25519CurveOrder = "1000000000000000000000000000000014DEF9DEA2F79CD65812631A5CF5D3ED";

Uint8List _reduceECKey(Uint8List buffer) {
  final curveOrder = BigInt.parse(_ed25519CurveOrder, radix: 16);
  final bigNumber = _readBytes(buffer);

  var result = bigNumber % curveOrder;

  final resultBuffer = Uint8List(32);
  for (var i = 0; i < 32; i++) {
    resultBuffer[i] = (result & BigInt.from(0xff)).toInt();
    result = result >> 8;
  }

  return resultBuffer;
}

/// Read BigInt from a little-endian Uint8List
/// From https://github.com/dart-lang/sdk/issues/32803#issuecomment-387405784
BigInt _readBytes(Uint8List bytes) {
  BigInt read(int start, int end) {
    if (end - start <= 4) {
      var result = 0;
      for (int i = end - 1; i >= start; i--) {
        result = result * 256 + bytes[i];
      }
      return BigInt.from(result);
    }
    final mid = start + ((end - start) >> 1);
    return read(start, mid) + read(mid, end) * (BigInt.one << ((mid - start) * 8));
  }

  return read(0, bytes.length);
}

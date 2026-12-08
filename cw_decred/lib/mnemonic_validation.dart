import "package:bip39/bip39.dart" as bip39;
import "package:crypto/crypto.dart";
import "package:cw_decred/mnemonic.dart";

class DecredMnemonicIsIncorrectException implements Exception {
  @override
  String toString() =>
      "Decred mnemonic has incorrect format. Mnemonic should be a valid BIP39 seed (12 or 24 words) or a native Decred seed (15 words).";
}

bool isValidDecredMnemonic(String mnemonic, {bool allowNativeSeed = true}) {
  if (bip39.validateMnemonic(mnemonic)) {
    return true;
  }
  if (!allowNativeSeed) {
    return false;
  }
  final words = mnemonic.trim().split(RegExp(r"\s+")).where((word) => word.isNotEmpty).toList();
  return words.length == 15 && _isValidNativeDecredMnemonic(words);
}

// Mirrors dcrdex client/mnemonic DecodeMnemonic, which libdcrwallet uses for
// 15-word seeds: 15 BIP39 words * 11 bits = 144 bits of entropy + 16 bits of
// birthday + a 5-bit checksum (top 5 bits of sha256 over the first 20 bytes).
bool _isValidNativeDecredMnemonic(List<String> words) {
  var bits = BigInt.zero;
  for (final word in words) {
    final index = wordlist.indexOf(word);
    if (index == -1) return false;
    bits = (bits << 11) | BigInt.from(index);
  }
  final checksum = (bits & BigInt.from(0x1f)).toInt();
  final data = bits >> 5;
  final bytes = List<int>.generate(
      20, (i) => ((data >> (8 * (19 - i))) & BigInt.from(0xff)).toInt());
  return sha256.convert(bytes).bytes[0] >> 3 == checksum;
}

void validateDecredMnemonic(String mnemonic, {bool allowNativeSeed = true}) {
  if (!isValidDecredMnemonic(mnemonic, allowNativeSeed: allowNativeSeed)) {
    throw DecredMnemonicIsIncorrectException();
  }
}

import 'package:bitbox/bitbox.dart' as bitbox;
import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin_cash/src/exceptions/exceptions.dart";

class AddressUtils {
  static String getCashAddrFormat(String address) => bitbox.Address.toCashAddress(address);
  static String toLegacyAddress(String address) => bitbox.Address.toLegacyAddress(address);

  static const _tokenAddressTypes = [
    P2pkhAddressType.p2pkhwt,
    P2shAddressType.p2pkhInP2shwt,
    P2shAddressType.p2pkhInP2sh32wt,
  ];

  /// The same P2PKH address in the form that tells other wallets that it can receive tokens
  static String toTokenAddress(String address) => P2pkhAddress.fromHash160(
        h160: BitcoinCashAddress(address).baseAddress.addressProgram,
        type: P2pkhAddressType.p2pkhwt,
      ).toAddress(BitcoinCashNetwork.mainnet);

  /// Throws unless the owner of [address] declares that the address can receive tokens
  static BitcoinBaseAddress parseTokenAddress(String address) {
    final BitcoinBaseAddress recipient;

    try {
      recipient = BitcoinCashAddress(
        address.contains(":") ? address : "${BitcoinCashNetwork.mainnet.networkHRP}:$address",
        validateNetworkPrefix: true,
      ).baseAddress;
    } catch (_) {
      throw const BitcoinCashTokenAddressException();
    }

    if (!_tokenAddressTypes.contains(recipient.type)) {
      throw const BitcoinCashTokenAddressException();
    }

    return recipient;
  }
}

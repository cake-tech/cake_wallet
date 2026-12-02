import "package:bitcoin_base/bitcoin_base.dart";
import "package:blockchain_utils/blockchain_utils.dart";
import "package:cw_bitcoin/bitcoin_receive_page_option.dart";
import "package:cw_bitcoin/bitcoin_wallet_addresses.dart";
import "package:cw_bitcoin/multisig/multisig_address_derivation.dart";
import "package:cw_core/receive_page_option.dart";
import "package:cw_core/unspent_coin_type.dart";

class BitcoinMultisigWalletAddresses extends BitcoinWalletAddresses {
  BitcoinMultisigWalletAddresses(
    super.walletInfo, {
    required this.multisigDerivation,
    required super.mainHdByTypeAndAccount,
    required super.sideHdByTypeAndAccount,
    required super.accountIndexes,
    required super.legacySideHd,
    required super.legacyMainHd,
    required super.network,
    required super.isHardwareWallet,
    required super.payjoinManager,
    required super.currentAccountIndex,
    super.initialAddresses,
    super.initialRegularAddressIndex,
    super.initialChangeAddressIndex,
  });

  final MultisigAddressDerivation multisigDerivation;

  @override
  String getAddress({
    required int index,
    required Bip32Slip10Secp256k1 hd,
    BitcoinAddressType? addressType,
    UnspentCoinType coinTypeToSpendFrom = UnspentCoinType.any,
  }) =>
      multisigDerivation.addressAt(hd.index.index, index);

  @override
  Future<String> getAddressAsync({
    required int index,
    required Bip32Slip10Secp256k1 hd,
    BitcoinAddressType? addressType,
  }) async =>
      getAddress(index: index, hd: hd, addressType: addressType);

  @override
  List<ReceivePageOption> get receivePageOptions => [
        BitcoinReceivePageOption.p2wsh,
        ...ReceivePageOptions.where((element) => element != ReceivePageOption.mainnet),
      ];
}

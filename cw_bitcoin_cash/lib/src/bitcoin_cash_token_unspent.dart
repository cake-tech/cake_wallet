import "package:bitcoin_base/bitcoin_base.dart";
import "package:cw_bitcoin/bitcoin_address_record.dart";
import "package:cw_bitcoin/bitcoin_unspent.dart";

/// A coin that carries a CashToken next to its satoshis
class BitcoinCashTokenUnspent extends BitcoinUnspent {
  BitcoinCashTokenUnspent(
    super.addressRecord,
    super.hash,
    super.value,
    super.vout, {
    required this.token,
    required this.isConfirmed,
  });

  /// [json] is an item of `blockchain.scripthash.listunspent` with a token filter
  factory BitcoinCashTokenUnspent.fromJSON(
          BaseBitcoinAddressRecord address, Map<String, dynamic> json) =>
      BitcoinCashTokenUnspent(
        address,
        json["tx_hash"] as String,
        json["value"] as int,
        json["tx_pos"] as int,
        token: CashToken.fromJson(json["token_data"] as Map<String, dynamic>),
        isConfirmed: (json["height"] as int? ?? 0) > 0,
      );

  final CashToken token;
  final bool isConfirmed;

  /// Coins that also hold an NFT are left alone, so that a payment never spends the NFT
  bool get isFungibleOnly => token.hasAmount && !token.hasNFT;
}

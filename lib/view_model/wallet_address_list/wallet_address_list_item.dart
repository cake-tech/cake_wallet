import "package:cake_wallet/utils/list_item.dart";
import "package:cw_core/amount/money.dart";

class WalletAddressListItem extends ListItem {
  WalletAddressListItem(
      {required this.address,
      required this.isPrimary,
      this.id,
      this.name,
      this.txCount,
      this.balance,
      this.isChange = false,
      // Address that is only ever used once, shouldn't be used to receive funds, copy and paste, share etc
      this.isOneTimeReceiveAddress = false,
      this.isHidden = false,
      this.isManual = false,
      this.isLegacyDerivation = false,
      this.derivationPath})
      : super();

  final int? id;
  final bool isPrimary;
  final String address;
  final String? name;
  final int? txCount;
  final Money? balance;
  final bool isChange;
  bool isHidden;
  bool isManual;
  bool isLegacyDerivation;
  String? derivationPath;
  final bool? isOneTimeReceiveAddress;

  @override
  String toString() => name ?? address;
}

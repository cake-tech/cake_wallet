import "package:cake_wallet/generated/i18n.dart";
import "package:cw_core/wallet_account.dart";

extension WalletAccountLabel on WalletAccount {
  String get displayLabel =>
  String get displayLabel {
      final label = this.label?.trim();
      if (label != null && label.isNotEmpty) return label;
      return index == 0 ? "Primary account" : "${S.current.account} $index";
    }
}
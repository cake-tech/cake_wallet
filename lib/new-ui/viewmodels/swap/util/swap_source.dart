import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/wallet_display_name.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cw_core/wallet_info.dart";

sealed class SwapSource {
  const SwapSource();

  String get displayName;

  String? get refundAddress;

  SwapSource withAddress(String refundAddress);
}

final class ExternalSwapSource extends SwapSource {
  const ExternalSwapSource(this.refundAddress);

  @override
  final String refundAddress;

  @override
  String get displayName => S.current.external;

  @override
  ExternalSwapSource withAddress(String refundAddress) => ExternalSwapSource(refundAddress);
}

final class InternalSwapSource extends SwapSource {
  const InternalSwapSource(this.sourceWallet, {this.refundAddress});

  final WalletInfo sourceWallet;
  @override
  final String? refundAddress;

  @override
  String get displayName => getIt.get<WalletDisplayNames>().groupName(sourceWallet);

  @override
  InternalSwapSource withAddress(String? refundAddress) =>
      InternalSwapSource(sourceWallet, refundAddress: refundAddress);
}

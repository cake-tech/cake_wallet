import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";

sealed class OmniChainWalletManagingEvent {}

class OmniChainWalletManagingLoaded extends OmniChainWalletManagingEvent {}

class OmniChainWalletManagingCreationProgressed extends OmniChainWalletManagingEvent {}

class OmniChainWalletManagingSearchChanged extends OmniChainWalletManagingEvent {
  OmniChainWalletManagingSearchChanged(this.query);

  final String query;
}

class OmniChainWalletManagingCurrentWalletSelected extends OmniChainWalletManagingEvent {}

class OmniChainWalletManagingWalletOpened extends OmniChainWalletManagingEvent {
  OmniChainWalletManagingWalletOpened(this.walletInfo);

  final WalletInfo walletInfo;
}

class OmniChainWalletManagingWalletSelected extends OmniChainWalletManagingEvent {
  OmniChainWalletManagingWalletSelected(this.walletInfo);

  final WalletInfo walletInfo;
}

class OmniChainWalletManagingNetworkAdded extends OmniChainWalletManagingEvent {
  OmniChainWalletManagingNetworkAdded(this.type);

  final WalletType type;
}
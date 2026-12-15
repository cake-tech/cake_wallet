import "package:cake_wallet/new-ui/entries/omnichain_wallet/omnichain_network_status.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";

const Object _noChange = Object();

class OmniChainWalletManagingState {
  OmniChainWalletManagingState({
    this.currentNetwork,
    this.wallets = const [],
    this.filteredWallets = const [],
    this.availableNetworks = const [],
    this.networkStatuses = const {},
    this.selectedWallet,
    this.searchQuery = "",
    this.isLoading = false,
    this.error,
    this.closeRequested = false,
    this.canManageNetworks = false,
  });

  final WalletType? currentNetwork;
  final List<WalletInfo> wallets;
  final List<WalletInfo> filteredWallets;
  final List<WalletType> availableNetworks;
  final Map<WalletType, OmniChainNetworkStatus> networkStatuses;
  final WalletInfo? selectedWallet;
  final String searchQuery;
  final bool isLoading;
  final String? error;
  final bool closeRequested;

  /// false until loaded, so "Manage" stays disabled while the group is checked.
  final bool canManageNetworks;

  List<WalletType> get pendingNetworks => [
    for (final MapEntry(key: type, value: status) in networkStatuses.entries)
      if (status.isPending) type,
  ];

  OmniChainWalletManagingState copyWith({
    WalletType? currentNetwork,
    List<WalletInfo>? wallets,
    List<WalletInfo>? filteredWallets,
    List<WalletType>? availableNetworks,
    Map<WalletType, OmniChainNetworkStatus>? networkStatuses,
    Object? selectedWallet = _noChange,
    String? searchQuery,
    bool? isLoading,
    String? error,
    bool? closeRequested,
    bool? canManageNetworks,
  }) =>
      OmniChainWalletManagingState(
        currentNetwork: currentNetwork ?? this.currentNetwork,
        wallets: wallets ?? this.wallets,
        filteredWallets: filteredWallets ?? this.filteredWallets,
        availableNetworks: availableNetworks ?? this.availableNetworks,
        networkStatuses: networkStatuses ?? this.networkStatuses,
        selectedWallet:
        selectedWallet == _noChange ? this.selectedWallet : selectedWallet as WalletInfo?,
        searchQuery: searchQuery ?? this.searchQuery,
        isLoading: isLoading ?? this.isLoading,
        error: error,
        closeRequested: closeRequested ?? this.closeRequested,
        canManageNetworks: canManageNetworks ?? this.canManageNetworks,
      );
}
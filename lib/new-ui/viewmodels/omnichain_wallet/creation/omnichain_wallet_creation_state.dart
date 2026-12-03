import "package:cake_wallet/new-ui/entries/omnichain_wallet/wallet_icon.dart";
import "package:cake_wallet/zcash/zcash_network_type.dart";
import "package:cw_core/enumerable_item.dart";
import "package:cw_core/wallet_type.dart";

const Object _noChange = Object();

/// States of the omnichain wallet creation flow, one class per step:
///
/// [WalletCreationChainSelection] -> [WalletCreationCustomization] -> [WalletCreationSummary]
/// -> [WalletCreationOpeningNetwork] -> [WalletCreationCreating] -> [WalletCreated]
///

sealed class WalletCreationState {
  const WalletCreationState();
}

/// Step 1 — the user picks which networks the wallet group will enable.
class WalletCreationChainSelection extends WalletCreationState {
  WalletCreationChainSelection({
    required this.allWalletTypes,
    Set<WalletType>? selectedTypes,
    this.searchQuery = "",
  }) : selectedTypes = selectedTypes ?? <WalletType>{};

  final Set<WalletType> allWalletTypes;
  final Set<WalletType> selectedTypes;
  final String searchQuery;

  bool get hasAnySelected => selectedTypes.isNotEmpty;

  bool isSelected(WalletType type) => selectedTypes.contains(type);

  late final List<WalletType> visibleTypes = _filter(allWalletTypes, searchQuery);

  WalletCreationChainSelection copyWith({Set<WalletType>? selectedTypes, String? searchQuery}) =>
      WalletCreationChainSelection(
        allWalletTypes: allWalletTypes,
        selectedTypes: selectedTypes ?? this.selectedTypes,
        searchQuery: searchQuery ?? this.searchQuery,
      );

  static List<WalletType> _filter(Iterable<WalletType> types, String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return List.unmodifiable(types);

    return List.unmodifiable(types.where(
      (type) =>
          walletTypeToString(type).toLowerCase().contains(normalized) ||
          walletTypeToDescription(type).toLowerCase().contains(normalized),
    ));
  }
}

/// Step 2 — the user names the wallet group.
class WalletCreationCustomization extends WalletCreationState {
  const WalletCreationCustomization({
    required this.selectedTypes,
    this.groupName = "",
    this.walletIcon,
    this.groupNameError,
    this.providedPassphrase,
    this.useTestnet = false,
    this.zcashNetwork = ZcashNetworkType.mainnet,
    this.seedType,
  });

  final Set<WalletType> selectedTypes;
  final String groupName;
  final WalletIcon? walletIcon;
  final String? groupNameError;
  final String? providedPassphrase;
  final bool useTestnet;
  final int zcashNetwork;
  final EnumerableItem<int>? seedType;

  bool get canContinue => groupName.trim().isNotEmpty && groupNameError == null;

  bool get isSingleNetwork => selectedTypes.length == 1;

  WalletCreationCustomization copyWith({
    String? groupName,
    Object? walletIcon = _noChange,
    Object? groupNameError = _noChange,
    Object? providedPassphrase = _noChange,
    bool? useTestnet,
    int? zcashNetwork,
    Object? seedType = _noChange,
  }) => WalletCreationCustomization(
    selectedTypes: selectedTypes,
    groupName: groupName ?? this.groupName,
    walletIcon: walletIcon == _noChange ? this.walletIcon : walletIcon as WalletIcon?,
    groupNameError:
    groupNameError == _noChange ? this.groupNameError : groupNameError as String?,
    providedPassphrase:
    providedPassphrase == _noChange ? this.providedPassphrase : providedPassphrase as String?,
    useTestnet: useTestnet ?? this.useTestnet,
    zcashNetwork: zcashNetwork ?? this.zcashNetwork,
    seedType: seedType == _noChange ? this.seedType : seedType as EnumerableItem<int>?,
  );
}

/// Step 3 — read-only recap of the collected input before creation.
class WalletCreationSummary extends WalletCreationState {
  const WalletCreationSummary({
    required this.selectedTypes,
    required this.groupName,
    this.walletIcon,
    this.providedPassphrase,
    this.useTestnet = false,
    this.zcashNetwork = ZcashNetworkType.mainnet,
    this.seedType,
  });

  final Set<WalletType> selectedTypes;
  final String groupName;
  final WalletIcon? walletIcon;
  final String? providedPassphrase;
  final bool useTestnet;
  final int zcashNetwork;
  final EnumerableItem<int>? seedType;
}

/// Step 4 — the user picks the initial network to open.
class WalletCreationOpeningNetwork extends WalletCreationState {
  const WalletCreationOpeningNetwork({
    required this.selectedTypes,
    required this.groupName,
    this.walletIcon,
    this.primaryType,
    this.creationError,
    this.providedPassphrase,
    this.useTestnet = false,
    this.zcashNetwork = ZcashNetworkType.mainnet,
    this.seedType,
  });

  final Set<WalletType> selectedTypes;
  final String groupName;
  final WalletIcon? walletIcon;
  final WalletType? primaryType;
  final String? creationError;
  final String? providedPassphrase;
  final bool useTestnet;
  final int zcashNetwork;
  final EnumerableItem<int>? seedType;

  bool get canCreate => primaryType != null;

  WalletCreationOpeningNetwork copyWith({
    Object? primaryType = _noChange,
    Object? creationError = _noChange,
  }) => WalletCreationOpeningNetwork(
    selectedTypes: selectedTypes,
    groupName: groupName,
    walletIcon: walletIcon,
    primaryType: primaryType == _noChange ? this.primaryType : primaryType as WalletType?,
    creationError: creationError == _noChange ? this.creationError : creationError as String?,
    providedPassphrase: providedPassphrase,
    useTestnet: useTestnet,
    zcashNetwork: zcashNetwork,
    seedType: seedType,
  );
}

/// Step 5 — the group is being created; the UI shows a loading indicator.

class WalletCreationCreating extends WalletCreationState {
  const WalletCreationCreating({required this.request});

  final WalletCreationOpeningNetwork request;
}

/// Step 6 — the group exists and its primary is the current wallet, but the
/// dashboard is still gated behind seed backup + verification.
class WalletCreationSeedBackup extends WalletCreationState {
  const WalletCreationSeedBackup({
    required this.groupName,
    required this.selectedTypes,
    required this.primaryType,
    this.walletIcon,
  });

  final String groupName;
  final Set<WalletType> selectedTypes;
  final WalletType primaryType;
  final WalletIcon? walletIcon;
}

/// Terminal step — the group exists; the app navigates to the dashboard.
class WalletCreated extends WalletCreationState {
  const WalletCreated({required this.groupName});

  final String groupName;
}
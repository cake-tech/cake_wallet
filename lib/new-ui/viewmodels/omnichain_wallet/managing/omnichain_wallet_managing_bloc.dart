import "dart:async";

import "package:bloc/bloc.dart";
import "package:cake_wallet/new-ui/entries/omnichain_wallet/omnichain_network_status.dart";
import "package:cake_wallet/new-ui/services/omnichain_wallet/omnichain_wallet_service.dart";
import "package:cake_wallet/new-ui/utils/omnichain_compatibility.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/managing/omnichain_wallet_managing_event.dart";
import "package:cake_wallet/new-ui/viewmodels/omnichain_wallet/managing/omnichain_wallet_managing_state.dart";
import "package:cw_core/wallet_info.dart";
import "package:cw_core/wallet_type.dart";

class OmniChainWalletManagingBloc
    extends Bloc<OmniChainWalletManagingEvent, OmniChainWalletManagingState> {
  OmniChainWalletManagingBloc({
    required this.omniChainWalletCreationService,
  }) : super(OmniChainWalletManagingState()) {
    on<OmniChainWalletManagingLoaded>(_onLoaded);
    on<OmniChainWalletManagingCreationProgressed>(_onCreationProgressed);
    on<OmniChainWalletManagingSearchChanged>(_onSearchChanged);
    on<OmniChainWalletManagingCurrentWalletSelected>(_onCurrentWalletSelected);
    on<OmniChainWalletManagingWalletSelected>(_onWalletSelected);
    on<OmniChainWalletManagingWalletOpened>(_onWalletOpened);
    on<OmniChainWalletManagingNetworkAdded>(_onNetworkAdded);

    _changesSubscription = omniChainWalletCreationService.changes
        .listen((_) => add(OmniChainWalletManagingCreationProgressed()));
  }

  final OmniChainWalletCreationService omniChainWalletCreationService;

  late final StreamSubscription<void> _changesSubscription;

  String? get _groupId => omniChainWalletCreationService.appStore.wallet?.walletInfo.groupId;

  Future<void> _onLoaded(
      OmniChainWalletManagingLoaded event,
      Emitter<OmniChainWalletManagingState> emit,
      ) async {
    emit(state.copyWith(isLoading: true));
    await _refresh(emit, finishLoading: true);
  }

  Future<void> _onCreationProgressed(
      OmniChainWalletManagingCreationProgressed event,
      Emitter<OmniChainWalletManagingState> emit,
      ) =>
      _refresh(emit);

  Future<void> _refresh(
      Emitter<OmniChainWalletManagingState> emit, {
        bool finishLoading = false,
      }) async {
    try {
      final currentNetwork = omniChainWalletCreationService.appStore.wallet?.type;
      final wallets = await omniChainWalletCreationService.getCurrentWalletGroupWallets();
      final otherWallets =
      wallets.where((walletInfo) => walletInfo.type != currentNetwork).toList();

      final groupId = _groupId;
      final statuses = groupId == null
          ? <WalletType, OmniChainNetworkStatus>{}
          : omniChainWalletCreationService.statusesFor(groupId);
      final failures = groupId == null
          ? <OmniChainNetworkFailure>[]
          : omniChainWalletCreationService.takeFailures(groupId);

      emit(state.copyWith(
        currentNetwork: currentNetwork,
        wallets: otherWallets,
        filteredWallets: _filterWallets(otherWallets, state.searchQuery),
        networkStatuses: statuses,
        availableNetworks: omniChainWalletCreationService.networksAvailableToAdd({
          if (currentNetwork != null) currentNetwork,
          ...wallets.map((walletInfo) => walletInfo.type),
          ...statuses.keys,
        }),
        isLoading: finishLoading ? false : null,
        error: failures.isEmpty ? null : _failureMessage(failures),
        canManageNetworks: omniChainWalletCreationService.currentGroupCanManageNetworks(),
      ));
    } catch (e) {
      emit(state.copyWith(
        isLoading: finishLoading ? false : null,
        error: e.toString(),
      ));
    }
  }

  void _onSearchChanged(
      OmniChainWalletManagingSearchChanged event,
      Emitter<OmniChainWalletManagingState> emit,
      ) {
    emit(state.copyWith(
      searchQuery: event.query,
      filteredWallets: _filterWallets(state.wallets, event.query),
    ));
  }

  void _onCurrentWalletSelected(
      OmniChainWalletManagingCurrentWalletSelected event,
      Emitter<OmniChainWalletManagingState> emit,
      ) {
    emit(state.copyWith(selectedWallet: null));
  }

  void _onWalletSelected(
      OmniChainWalletManagingWalletSelected event,
      Emitter<OmniChainWalletManagingState> emit,
      ) {
    emit(state.copyWith(selectedWallet: event.walletInfo));
  }

  Future<void> _onWalletOpened(
      OmniChainWalletManagingWalletOpened event,
      Emitter<OmniChainWalletManagingState> emit,
      ) async {
    if (event.walletInfo.type == state.currentNetwork || state.isLoading) return;

    emit(state.copyWith(selectedWallet: event.walletInfo, isLoading: true));

    try {
      await omniChainWalletCreationService.openWallet(event.walletInfo);
      emit(state.copyWith(isLoading: false, closeRequested: true));
    } catch (e) {
      emit(state.copyWith(isLoading: false, error: e.toString()));
    }
  }

  Future<void> _onNetworkAdded(
      OmniChainWalletManagingNetworkAdded event,
      Emitter<OmniChainWalletManagingState> emit,
      ) async {
    final type = event.type;
    if (!state.availableNetworks.contains(type)) return;

    emit(state.copyWith(
      networkStatuses: {...state.networkStatuses, type: .queued},
      availableNetworks: [
        for (final available in state.availableNetworks)
          if (available != type) available,
      ],
    ));

    try {
      await omniChainWalletCreationService.addNetworkToCurrentGroup(type);
    } on GroupNotOmnichainCompatibleException catch (e) {
      emit(_reverted(type).copyWith(error: e.message, canManageNetworks: false));
    } catch (e) {
      emit(_reverted(type).copyWith(error: e.toString()));
    }
  }

  OmniChainWalletManagingState _reverted(WalletType type) => state.copyWith(
    networkStatuses: {...state.networkStatuses}..remove(type),
    availableNetworks: [...state.availableNetworks, type],
  );

  String _failureMessage(List<OmniChainNetworkFailure> failures) => failures
      .map((failure) => "${walletTypeToDisplayName(failure.type)}: ${failure.message}")
      .join("\n");

  List<WalletInfo> _filterWallets(List<WalletInfo> wallets, String query) {
    final normalizedQuery = query.trim().toLowerCase();
    if (normalizedQuery.isEmpty) return wallets;

    return wallets
        .where((walletInfo) =>
        walletTypeToDisplayName(walletInfo.type).toLowerCase().contains(normalizedQuery))
        .toList();
  }

  @override
  Future<void> close() async {
    await _changesSubscription.cancel();
    return super.close();
  }
}
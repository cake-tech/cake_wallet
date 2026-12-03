import "package:bloc/bloc.dart";
import "package:cake_wallet/core/key_service.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/wallet_display_name.dart";
import "package:cake_wallet/entities/wallet_group.dart";
import "package:cake_wallet/core/services/wallet_group_service.dart";
import "package:cake_wallet/view_model/wallet_list/wallet_group_edit/wallet_group_edit_event.dart";
import "package:cake_wallet/view_model/wallet_list/wallet_group_edit/wallet_group_edit_state.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_service.dart";
import "package:cw_core/wallet_type.dart";


class WalletEditBloc extends Bloc<WalletEditEvent, WalletEditState> {
  WalletEditBloc({
    required this.groupService,
    required this.walletServiceFactory,
    required this.keyService,
    required this.currentWalletId,
  }) : super(WalletEditState()) {
    on<WalletEditStarted>(_onStarted);
    on<WalletEditNameChanged>(_onNameChanged);
    on<WalletEditRenameSubmitted>(_onRenameSubmitted);
    on<WalletEditIconChanged>(_onIconChanged);
    on<WalletEditDeleteRequested>(_onDeleteRequested);
    on<WalletEditDeleteConfirmed>(_onDeleteConfirmed);
  }

  final WalletGroupService groupService;
  final WalletService Function(WalletType type) walletServiceFactory;
  final KeyService keyService;
  final String? Function() currentWalletId;

  WalletDisplayNames get _displayNames => getIt.get<WalletDisplayNames>();

  String _displayNameOf(WalletGroup? group) {
    if (group == null || group.wallets.isEmpty) return group?.groupName ?? "";
    return _displayNames.groupName(group.wallets.first);
  }

  Future<void> _onStarted(
      WalletEditStarted event,
      Emitter<WalletEditState> emit,
      ) async {
    final initial = _findGroup(groupService.groups, event.groupKey);
    emit(state.copyWith(
      groupKey: event.groupKey,
      group: initial,
      name: initial?.groupName ?? "",
      displayName: _displayNameOf(initial),
      currentWalletId: currentWalletId(),
      error: null,
    ));

    await emit.forEach<List<WalletGroup>>(
      groupService.watch(),
      onData: (groups) {
        final group = _findGroup(groups, event.groupKey);
        return state.copyWith(
          group: group,
          displayName: group == null ? state.displayName : _displayNameOf(group),
          currentWalletId: currentWalletId(),
        );
      },
    );
  }

  void _onDeleteRequested(
      WalletEditDeleteRequested event,
      Emitter<WalletEditState> emit,
      ) {
    if (!state.canDelete || state.isDeleting) return;
    emit(state.copyWith(deleteConfirmationRequests: state.deleteConfirmationRequests + 1));
  }

  Future<void> _onDeleteConfirmed(
      WalletEditDeleteConfirmed event,
      Emitter<WalletEditState> emit,
      ) async {
    final group = state.group;
    if (group == null || state.isDeleting) return;
    if (group.wallets.any((w) => w.id == currentWalletId())) return;

    emit(state.copyWith(
      isDeleting: true,
      deleteResult: null,
      deleteErrorMessage: null,
      error: null,
    ));

    try {
      for (final info in group.wallets) {
        await walletServiceFactory(info.type).remove(info);
        await keyService.deleteWalletPasswordForWallet(info);
      }
      await groupService.deleteGroupIfEmpty(group.groupKey);
      await _refreshAfterDelete();
      emit(state.copyWith(isDeleting: false, deleteResult: WalletEditDeleteResult.success));
    } catch (e, s) {
      printV("Delete failed for group ${group.groupKey}: $e\n$s");
      await _refreshAfterDelete();
      emit(state.copyWith(
        isDeleting: false,
        error: WalletEditError.deleteFailed,
        deleteResult: WalletEditDeleteResult.failure,
        deleteErrorMessage: e.toString(),
      ));
    }
  }

  Future<void> _refreshAfterDelete() async {
    try {
      await groupService.updateWalletGroups();
      await _displayNames.refresh();
    } catch (e) {
      printV("Refresh after delete failed: $e");
    }
  }

  void _onNameChanged(
      WalletEditNameChanged event,
      Emitter<WalletEditState> emit,
      ) {
    emit(state.copyWith(name: event.name, error: null));
  }

  Future<void> _onRenameSubmitted(
      WalletEditRenameSubmitted event,
      Emitter<WalletEditState> emit,
      ) async {
    final name = state.name.trim();
    if (name.isEmpty) {
      emit(state.copyWith(error: WalletEditError.nameEmpty));
      return;
    }

    try {
      if (await getIt
          .get<WalletDisplayNames>()
          .isNameTaken(name, exceptGroupId: state.groupKey)) {
        emit(state.copyWith(error: WalletEditError.nameTaken));
        return;
      }

      await groupService.setGroupName(state.groupKey, name);
      emit(state.copyWith(error: null, closeRequested: true));
    } catch (e, s) {
      printV("Rename failed for group ${state.groupKey}: $e\n$s");
      emit(state.copyWith(error: WalletEditError.renameFailed));
    }
  }

  Future<void> _onIconChanged(
      WalletEditIconChanged event,
      Emitter<WalletEditState> emit,
      ) async {
    if (!state.canEditIcon) return;

    try {
      await groupService.setGroupIcon(state.groupKey, event.icon); // one UPDATE
      emit(state.copyWith(error: null));
    } catch (e, s) {
      printV("Icon change failed for group ${state.groupKey}: $e\n$s");
      emit(state.copyWith(error: WalletEditError.iconFailed));
    }
  }


  WalletGroup? _findGroup(List<WalletGroup> groups, String groupKey) {
    for (final g in groups) {
      if (g.groupKey == groupKey) return g;
    }
    return null;
  }
}
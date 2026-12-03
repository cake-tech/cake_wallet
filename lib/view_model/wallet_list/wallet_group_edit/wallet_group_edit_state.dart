import "package:cake_wallet/entities/wallet_group.dart";

const Object _noChange = Object();

enum WalletEditError { nameEmpty, nameTaken, renameFailed, iconFailed, deleteFailed }

enum WalletEditDeleteResult { success, failure }

class WalletEditState {
  WalletEditState({
    this.groupKey = "",
    this.group,
    this.name = "",
    this.displayName = "",
    this.currentWalletId,
    this.error,
    this.closeRequested = false,
    this.isDeleting = false,
    this.deleteConfirmationRequests = 0,
    this.deleteResult,
    this.deleteErrorMessage,
  });

  final String groupKey;


  final WalletGroup? group;

  final String name;

  final String displayName;

  final String? currentWalletId;

  final WalletEditError? error;

  final bool closeRequested;

  final bool isDeleting;

  final int deleteConfirmationRequests;

  final WalletEditDeleteResult? deleteResult;

  final String? deleteErrorMessage;

  bool get canEditIcon => group != null && !group!.isSingleNetwork;

  bool get canDelete => group != null && !group!.wallets.any((w) => w.id == currentWalletId);

  bool get canSubmitRename =>
      name.trim().isNotEmpty && name.trim() != (group?.groupName ?? "").trim();

  WalletEditState copyWith({
    String? groupKey,
    Object? group = _noChange,
    String? name,
    String? displayName,
    Object? currentWalletId = _noChange,
    bool? isDeleting,
    Object? error = _noChange,
    bool? closeRequested,
    int? deleteConfirmationRequests,
    Object? deleteResult = _noChange,
    Object? deleteErrorMessage = _noChange,
  }) =>
      WalletEditState(
        groupKey: groupKey ?? this.groupKey,
        group: group == _noChange ? this.group : group as WalletGroup?,
        name: name ?? this.name,
        displayName: displayName ?? this.displayName,
        currentWalletId:
            currentWalletId == _noChange ? this.currentWalletId : currentWalletId as String?,
        error: error == _noChange ? this.error : error as WalletEditError?,
        closeRequested: closeRequested ?? this.closeRequested,
        isDeleting: isDeleting ?? this.isDeleting,
        deleteConfirmationRequests: deleteConfirmationRequests ?? this.deleteConfirmationRequests,
        deleteResult:
            deleteResult == _noChange ? this.deleteResult : deleteResult as WalletEditDeleteResult?,
        deleteErrorMessage: deleteErrorMessage == _noChange
            ? this.deleteErrorMessage
            : deleteErrorMessage as String?,
      );
}
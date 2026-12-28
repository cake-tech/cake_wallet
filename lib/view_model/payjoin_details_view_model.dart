import "dart:async";

import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/di.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/src/screens/trade_details/trade_details_list_card.dart";
import "package:cake_wallet/src/screens/trade_details/trade_details_status_item.dart";
import "package:cake_wallet/src/screens/transaction_details/address_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/blockexplorer_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/standart_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/transaction_details_list_item.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/themes/core/theme_store.dart";
import "package:cake_wallet/utils/date_formatter.dart";
import "package:cake_wallet/view_model/transaction_details_view_model.dart";
import "package:cw_core/payjoin_session.dart";
import "package:cw_core/transaction_info.dart";
import "package:flutter/widgets.dart";
import "package:mobx/mobx.dart";
import "package:url_launcher/url_launcher.dart";

part "payjoin_details_view_model.g.dart";

class PayjoinDetailsViewModel = PayjoinDetailsViewModelBase with _$PayjoinDetailsViewModel;

abstract class PayjoinDetailsViewModelBase with Store {
  PayjoinDetailsViewModelBase(
    this.payjoinSessionId,
    this.transactionInfo, {
    required this.themeStore,
  }) : items = ObservableList<TransactionDetailsListItem>() {
    _loadSession();
    listener = bitcoin!.getPayjoinSessionChanges().listen((_) => _loadSession());
  }

  final ThemeStore themeStore;
  final String payjoinSessionId;
  final TransactionInfo? transactionInfo;

  TransactionDetailsViewModel? _transactionDetailsViewModel;
  TransactionDetailsViewModel? get transactionDetailsViewModel => _transactionDetailsViewModel;

  @observable
  PayjoinSession? payjoinSession;

  final ObservableList<TransactionDetailsListItem> items;

  late final StreamSubscription<void> listener;

  Timer? timer;

  /// Loads (or reloads, on storage changes) the session and rebuilds the
  /// detail items. No-ops once the session row disappears.
  @action
  Future<void> _loadSession() async {
    final session = await bitcoin!.getPayjoinSessionByKey(payjoinSessionId);
    if (session == null) return;
    payjoinSession = session;

    if (transactionInfo != null && _transactionDetailsViewModel == null) {
      _transactionDetailsViewModel =
          getIt.get<TransactionDetailsViewModel>(param1: [transactionInfo, false]);
    }

    _updateItems();
  }

  @action
  void _updateItems() {
    final session = payjoinSession;
    if (session == null) return;
    final dateFormat = DateFormatter.withCurrentLocal();
    items.clear();
    items.addAll([
      DetailsListStatusItem(
        title: S.current.status,
        value: _getStatusString(),
        status: session.status,
      ),
      TradeDetailsListCardItem(
        id: session.isSenderSession ? S.current.sending : S.current.receiving,
        createdAt: dateFormat.format(session.inProgressSince!).toString(),
        pair: session.amount.toStringWithSymbol(),
        onTap: (_) {},
      ),
      if (session.error?.isNotEmpty == true)
        StandartListItem(
          title: S.current.error,
          value: session.error!,
        ),
    ]);

    if (_transactionDetailsViewModel != null) {
      items.addAll(_transactionItems(_transactionDetailsViewModel!, session));
    }

    if (session.txId?.isNotEmpty == true) {
      items.add(BlockExplorerListItem(
        title: "${S.current.view_transaction_on}mempool.cakewallet.com",
        value: "${S.current.view_transaction_on}mempool.space",
        onTap: () async {
          try {
            final uri = Uri.parse("https://mempool.cakewallet.com/tx/${session.txId!}");
            if (await canLaunchUrl(uri)) await launchUrl(uri, mode: LaunchMode.externalApplication);
          } catch (e) {}
        },
        key: ValueKey("block_explorer_list_item_wallet_type_key"),
      ));
    }
  }

  // This sheet has no Advanced Info button, so it shows those rows too.
  List<TransactionDetailsListItem> _transactionItems(
    TransactionDetailsViewModel viewModel,
    PayjoinSession session,
  ) {
    const feeKey = ValueKey("standard_list_item_transaction_details_fee_key");
    const advancedFeeKey = ValueKey("standard_list_item_transaction_details_advanced_fee_key");
    final mainItems = viewModel.items;
    final hasFeeRow = mainItems.any((item) => item.key == feeKey);
    final transactionItems = [
      ...mainItems,
      ...viewModel.advancedItems.where((item) => !hasFeeRow || item.key != advancedFeeKey),
    ];

    final hasRecipient = transactionItems.any((item) => item is AddressListItem);
    if (!hasRecipient && session.recipientAddress != null) {
      transactionItems.insert(
        _recipientInsertIndex(transactionItems),
        AddressListItem(
          title: S.current.transaction_details_recipient_address,
          value: session.recipientAddress!,
          key: const ValueKey("standard_list_item_transaction_details_recipient_address_key"),
        ),
      );
    }

    return transactionItems;
  }

  void dispose() {
    listener.cancel();
    _transactionDetailsViewModel?.dispose();
  }

  @action
  void cancel() {
    final wallet = getIt.get<AppStore>().wallet;
    if (wallet == null) return;
    bitcoin!.cancelPayjoinSession(wallet, payjoinSessionId);
  }

  @action
  Future<void> fallbackBroadcast() async {
    if (payjoinSession?.originalPsbt == null) return;
    final wallet = getIt.get<AppStore>().wallet;
    if (wallet == null) return;
    await bitcoin!.fallbackBroadcastPayjoin(wallet, payjoinSessionId);
  }

  bool get canCancel =>
      payjoinSession?.status == PayjoinSessionStatus.inProgress.name ||
      payjoinSession?.status == PayjoinSessionStatus.waiting.name ||
      payjoinSession?.status == PayjoinSessionStatus.created.name;

  bool get canFallback =>
      payjoinSession?.originalPsbt?.isNotEmpty == true &&
      payjoinSession!.usedFallback == false &&
      !isTxBroadcastSeen &&
      (payjoinSession!.status == PayjoinSessionStatus.inProgress.name ||
          payjoinSession!.status == PayjoinSessionStatus.unrecoverable.name ||
          payjoinSession!.status == PayjoinSessionStatus.cancelled.name ||
          // Receiver-only: `success` means the proposal was posted, not that
          // a transaction was broadcast. The sender broadcasts, so sender
          // `success` is final — no fallback.
          (payjoinSession!.status == PayjoinSessionStatus.success.name &&
              !payjoinSession!.isSenderSession));

  /// True once the wallet has observed the payjoin transaction — in the
  /// mempool (sender broadcast / receiver found it) or already confirmed.
  /// From that point on, a fallback broadcast is pointless (the payment
  /// already settled) and is disabled for both sender and receiver.
  bool get isTxBroadcastSeen => transactionInfo != null;

  int _recipientInsertIndex(List<TransactionDetailsListItem> items) {
    final session = payjoinSession;
    if (session == null || session.isSenderSession) {
      return items.length;
    }
    const txIdKey = "standard_list_item_transaction_details_id_key";
    final txIdIdx = items.indexWhere(
      (i) => (i.key as ValueKey?)?.value == txIdKey,
    );
    return txIdIdx == -1 ? items.length : txIdIdx;
  }

  String _getStatusString() {
    final session = payjoinSession;
    if (session == null) return "";
    switch (session.status) {
      case "success":
        if (transactionInfo?.isPending == false) return S.current.successful;
        return S.current.payjoin_request_awaiting_tx;
      case "inProgress":
        return S.current.payjoin_request_in_progress;
      case "waiting":
        return S.current.payjoin_request_awaiting_tx;
      case "cancelled":
        return S.current.cancelled;
      case "unrecoverable":
        // Legacy sessions persisted before the explicit `cancelled` status
        // stored the cancel as unrecoverable + error 'Cancelled'.
        if (session.error == "Cancelled") return S.current.cancelled;
        return S.current.error;
      default:
        return session.status;
    }
  }
}

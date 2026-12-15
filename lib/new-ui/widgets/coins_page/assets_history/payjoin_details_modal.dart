import "dart:async";

import "package:cake_wallet/entities/new_ui_entities/list_item/list_item.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/copy_wrapper.dart";
import "package:cake_wallet/new-ui/widgets/money/money_text.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/screens/trade_details/trade_details_list_card.dart";
import "package:cake_wallet/src/screens/trade_details/trade_details_status_item.dart";
import "package:cake_wallet/src/screens/transaction_details/address_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/blockexplorer_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/confirmations_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/transaction_details_list_item.dart";
import "package:cake_wallet/src/widgets/alert_with_two_actions.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import "package:cake_wallet/utils/address_formatter.dart";
import "package:cake_wallet/utils/show_bar.dart";
import "package:cake_wallet/view_model/payjoin_details_view_model.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class PayjoinDetailsModal extends StatefulWidget {
  const PayjoinDetailsModal({required this.payjoinDetailsViewModel, super.key});

  final PayjoinDetailsViewModel payjoinDetailsViewModel;

  @override
  State<PayjoinDetailsModal> createState() => _PayjoinDetailsModalState();
}

class _PayjoinDetailsModalState extends State<PayjoinDetailsModal> {
  final TextEditingController noteController = TextEditingController();
  final FocusNode noteFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    noteController.text = widget.payjoinDetailsViewModel.transactionDetailsViewModel?.note ?? "";
    noteFocusNode.addListener(() {
      if (!noteFocusNode.hasFocus) {
        widget.payjoinDetailsViewModel.transactionDetailsViewModel?.updateNote(noteController.text);
      }
    });
  }

  @override
  void dispose() {
    noteController.dispose();
    noteFocusNode.dispose();
    widget.payjoinDetailsViewModel.listener.cancel();
    super.dispose();
  }

  Future<bool> _confirmCancel(BuildContext context) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertWithTwoActions(
          alertTitle: S.of(ctx).cancel_payjoin,
          alertContent: S.of(ctx).cancel_payjoin_content,
          leftButtonText: S.of(ctx).close,
          rightButtonText: S.of(ctx).cancel,
          actionLeftButton: () => Navigator.of(ctx).pop(false),
          actionRightButton: () => Navigator.of(ctx).pop(true),
        ),
      ) ??
      false;

  Future<bool> _confirmFallback(BuildContext context) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertWithTwoActions(
          alertTitle: S.of(ctx).fallback_broadcast,
          alertContent: S.of(ctx).fallback_broadcast_content,
          leftButtonText: S.of(ctx).cancel,
          rightButtonText: S.of(ctx).ok,
          actionLeftButton: () => Navigator.of(ctx).pop(false),
          actionRightButton: () => Navigator.of(ctx).pop(true),
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final vm = widget.payjoinDetailsViewModel;
    final session = vm.payjoinSession;
    final isOutgoing = session?.isSenderSession ?? false;
    final amountDisplay = session?.amount ?? Money.zero(CryptoCurrency.btc);

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: GestureDetector(
          onTap: FocusScope.of(context).unfocus,
          child: Container(
            decoration: RoundedDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
            ),
            child: Column(
              children: [
                ModalTopBar(
                  title: S.current.transaction,
                  leadingIcon: const Icon(Icons.close),
                  leadingSemanticLabel: S.current.close,
                  onLeadingPressed: Navigator.of(context).pop,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: ModalScrollController.of(context),
                    child: Column(
                      children: [
                        Image.asset(
                          "assets/images/payjoin.png",
                          width: 64,
                          height: 64,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          "${isOutgoing ? S.of(context).sent : S.of(context).received}${S.of(context).pending}",
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
                        ),
                        CopyWrapper(
                          requireLongPress: true,
                          data: ClipboardData(text: amountDisplay.toStringWithSymbol()),
                          builder: (context, copied) => AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            child: copied
                                ? Text(
                                    S.of(context).copied,
                                    key: ValueKey(copied),
                                    style: TextStyle(
                                      fontSize: 28,
                                      color: Theme.of(context).colorScheme.primary,
                                    ),
                                  )
                                : MoneyText(
                                    amountDisplay,
                                    key: ValueKey(copied),
                                    style: TextStyle(
                                      fontSize: 28,
                                      color: Theme.of(context).colorScheme.onSurface,
                                    ),
                                  ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Observer(
                            builder: (_) {
                              final items = vm.items
                                  .where(
                                    (i) =>
                                        i is! DetailsListStatusItem &&
                                        i is! TradeDetailsListCardItem &&
                                        i is! BlockExplorerListItem,
                                  )
                                  .whereType<TransactionDetailsListItem>()
                                  .toList();
                              final explorerItem =
                                  vm.items.whereType<BlockExplorerListItem>().firstOrNull;
                              return Column(
                                spacing: 12,
                                children: [
                                  NewListSections(
                                    sections: {
                                      "": items
                                          .map((item) {
                                            final shouldBuildBottomWidget = item.value.length > 25;
                                            return ListItemRegularRow(
                                              copyableText: item.value,
                                              showArrow: false,
                                              keyValue:
                                                  ((item.key as ValueKey?)?.value as String?) ??
                                                      item.title,
                                              label: item.title,
                                              trailingWidget: shouldBuildBottomWidget
                                                  ? null
                                                  : _buildTrailingWidget(item),
                                              bottomWidget: shouldBuildBottomWidget
                                                  ? _buildBottomWidget(item)
                                                  : null,
                                            );
                                          })
                                          .whereType<ListItem>()
                                          .toList(),
                                    },
                                  ),
                                  if (vm.transactionDetailsViewModel != null)
                                    Container(
                                      decoration: RoundedDecoration(
                                        borderRadius: BorderRadius.circular(20),
                                        color: Theme.of(context).colorScheme.surfaceContainer,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(12),
                                        child: Column(
                                          spacing: 8,
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(S.of(context).note),
                                            TextField(
                                              focusNode: noteFocusNode,
                                              controller: noteController,
                                              decoration: InputDecoration(
                                                hintText: S.of(context).add_a_note,
                                                border: InputBorder.none,
                                                focusedBorder: InputBorder.none,
                                                enabledBorder: InputBorder.none,
                                                contentPadding: EdgeInsets.zero,
                                                isDense: true,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  if (explorerItem != null)
                                    NewListSections(
                                      sections: {
                                        "view tx": [
                                          ListItemRegularRow(
                                            keyValue: "view tx on",
                                            label: explorerItem.title,
                                            onTap: explorerItem.onTap,
                                            foregroundColor: Theme.of(context).colorScheme.primary,
                                            trailingIconPath: "assets/new-ui/link_arrow.svg",
                                            trailingIconSize: 8,
                                          ),
                                        ],
                                      },
                                    ),
                                  if (vm.canCancel || vm.canFallback) ...[
                                    if (vm.canCancel)
                                      _actionButton(
                                        context: context,
                                        label: S.of(context).cancel,
                                        outlined: true,
                                        onPressed: () async {
                                          if (await _confirmCancel(context)) {
                                            vm.cancel();
                                            if (context.mounted) {
                                              Navigator.of(context).pop();
                                            }
                                          }
                                        },
                                      ),
                                    if (vm.canFallback)
                                      _actionButton(
                                        context: context,
                                        label: S.of(context).fallback_broadcast,
                                        outlined: false,
                                        onPressed: () async {
                                          if (await _confirmFallback(context)) {
                                            try {
                                              await vm.fallbackBroadcast();
                                            } catch (e) {
                                              if (context.mounted) {
                                                unawaited(
                                                  showBar<void>(
                                                    context,
                                                    S.of(context).fallback_failed(e.toString()),
                                                  ),
                                                );
                                              }
                                              return;
                                            }
                                            if (context.mounted) {
                                              Navigator.of(context).pop();
                                            }
                                          }
                                        },
                                      ),
                                  ],
                                ],
                              );
                            },
                          ),
                        ),
                        SizedBox(height: MediaQuery.of(context).viewPadding.bottom),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionButton({
    required BuildContext context,
    required String label,
    required bool outlined,
    required Future<void> Function() onPressed,
  }) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: SizedBox(
          width: double.infinity,
          child: outlined
              ? OutlinedButton(onPressed: onPressed, child: Text(label))
              : ElevatedButton(onPressed: onPressed, child: Text(label)),
        ),
      );

  Widget _buildTrailingWidget(TransactionDetailsListItem item) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: switch (item.runtimeType) {
          ConfirmationsListItem => Row(
              children: [
                Text(
                  (item as ConfirmationsListItem).current.toString(),
                  style: TextStyle(color: Theme.of(context).colorScheme.primary),
                ),
                if (item.needed > 0)
                  Text(
                    "/${item.needed}",
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
          _ => Text(
              item.value,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            )
        },
      );

  Widget _buildBottomWidget(TransactionDetailsListItem item) => switch (item.runtimeType) {
        AddressListItem => _segmentedAddressList(item.value),
        _ => Text(
            item.value,
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
          )
      };

  Widget _segmentedAddressList(String value) {
    final style = TextStyle(
      fontSize: 12,
      fontFamily: "IBM Plex Mono",
      color: Theme.of(context).colorScheme.onSurface,
    );
    final lines = value
        .split(RegExp(r"[,\n]"))
        .map((final line) => line.trim())
        .where((final line) => line.isNotEmpty)
        .toList();
    if (lines.length <= 1) {
      return AddressFormatter.buildSegmentedAddress(
        address: lines.isNotEmpty ? lines.first : value.trim(),
        evenTextStyle: style,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          AddressFormatter.buildSegmentedAddress(address: line, evenTextStyle: style),
      ],
    );
  }
}

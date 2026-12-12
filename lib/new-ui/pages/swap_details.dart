import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/exchange/trade_display_status.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/transaction_details_modal.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/swap_modal_header.dart";
import "package:cake_wallet/new-ui/widgets/swap_page/trade_status_bar.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/view_model/trade_details_view_model.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class TradeDetailsModal extends StatefulWidget {
  const TradeDetailsModal({required this.tradeDetailsViewModel, super.key});

  final TradeDetailsViewModel tradeDetailsViewModel;

  @override
  State<TradeDetailsModal> createState() => _TradeDetailsModalState();
}

class _TradeDetailsModalState extends State<TradeDetailsModal> {
  final TextEditingController noteController = TextEditingController();
  final FocusNode noteFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    noteController.text = widget.tradeDetailsViewModel.trade.note ?? "";

    noteFocusNode.addListener(() {
      if (!noteFocusNode.hasFocus) {
        widget.tradeDetailsViewModel.updateNote(noteController.text);
      }
    });
  }

  @override
  void dispose() {
    widget.tradeDetailsViewModel.timer?.cancel();
    if (noteController.text != (widget.tradeDetailsViewModel.trade.note ?? "")) {
      widget.tradeDetailsViewModel.updateNote(noteController.text);
    }
    noteController.dispose();
    noteFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: GestureDetector(
        onTap: FocusScope.of(context).unfocus,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                ModalTopBar(
                  title: S.of(context).transaction,
                  leadingIcon: const Icon(Icons.close),
                  onLeadingPressed: Navigator.of(context).maybePop,
                  leadingSemanticLabel: S.of(context).close,
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: ModalScrollController.of(context),
                    child: Observer(
                      builder: (_) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Column(
                          spacing: 24,
                          children: [
                            Column(
                              spacing: 10,
                              children: [
                                SwapCoinIcons(
                                  fromIconPath:
                                      widget.tradeDetailsViewModel.trade.depositCurrency.iconPath ??
                                      "",
                                  toIconPath:
                                      widget.tradeDetailsViewModel.trade.payoutCurrency.iconPath ??
                                      "",
                                  size: 75,
                                ),
                                Column(
                                  spacing: 8,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      spacing: 5,
                                      children: [
                                        Text(
                                          switch (widget.tradeDetailsViewModel.status) {
                                            TradeDisplayStatus.done => S.of(context).swapped,
                                            TradeDisplayStatus.failed => S.of(context).swap_failed,
                                            _ => "${S.of(context).swapping}...",
                                          },
                                          style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.w500,
                                            color: widget.tradeDetailsViewModel.status.stepColor(
                                              context,
                                            ),
                                          ),
                                        ),
                                        CakeImageWidget(
                                          imageUrl: widget.tradeDetailsViewModel.status.iconPath,
                                          width: 24,
                                          height: 24,
                                          colorFilter: ColorFilter.mode(
                                            widget.tradeDetailsViewModel.status.stepColor(context),
                                            BlendMode.srcIn,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      "-${widget.tradeDetailsViewModel.trade.depositAmount.toStringWithSymbol(fractionalDigits: 8)}",
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 28,
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                    Text(
                                      "+${widget.tradeDetailsViewModel.trade.payoutAmount.toStringWithSymbol(fractionalDigits: 8)}",
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 28,
                                        color: Theme.of(context).colorScheme.onSurface,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            if (widget.tradeDetailsViewModel.status.showOnBar &&
                                widget.tradeDetailsViewModel.status != TradeDisplayStatus.done)
                              TradeStatusBar(status: widget.tradeDetailsViewModel.status),
                            Column(
                              spacing: 24,
                              children: [
                                NewListSections(
                                  sections: {
                                    "deposit": [
                                      ListItemRegularRow(
                                        keyValue: "trade_details_date",
                                        label: S.of(context).transaction_details_date,
                                        trailingText: widget.tradeDetailsViewModel.formattedDate,
                                        showArrow: false,
                                      ),
                                      if (widget.tradeDetailsViewModel.depositTransaction != null)
                                        ListItemRegularRow(
                                          keyValue: "trade_details_deposit_transaction",
                                          label: S.of(context).linked_deposit_transaction,
                                          onTap: () => Navigator.of(context).push(
                                            CupertinoPageRoute<void>(
                                              builder: (_) => Material(
                                                child: getIt.get<TransactionDetailsModal>(
                                                  param1: widget
                                                      .tradeDetailsViewModel
                                                      .depositTransaction,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  },
                                ),
                                if (widget.tradeDetailsViewModel.trade.isExternal)
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(16),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context).colorScheme.surfaceContainer,
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                    child: Column(
                                      spacing: 10,
                                      children: [
                                        Text(
                                          S.of(context).external_transaction,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Theme.of(context).colorScheme.onSurface,
                                          ),
                                        ),
                                        Text(
                                          S.of(context).external_transaction_description,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                            NewListSections(
                              sections: {
                                "provider": [
                                  ListItemRegularRow(
                                    keyValue: "trade_details_provider",
                                    label: S.of(context).trade_details_provider,
                                    showArrow: false,
                                    trailingWidget: Row(
                                      spacing: 8,
                                      children: [
                                        if (widget
                                            .tradeDetailsViewModel
                                            .trade
                                            .provider
                                            .image
                                            .isNotEmpty)
                                          CakeImageWidget(
                                            imageUrl:
                                                widget.tradeDetailsViewModel.trade.provider.image,
                                            width: 16,
                                            height: 16,
                                          ),
                                        Text(
                                          widget.tradeDetailsViewModel.providerLabel,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (widget.tradeDetailsViewModel.trackUrl != null)
                                    ListItemRegularRow(
                                      keyValue: "trade_details_track",
                                      label: S.of(context).track_transaction,
                                      onTap: widget.tradeDetailsViewModel.launchTrackUrl,
                                      showArrow: false,
                                      trailingWidget: Row(
                                        spacing: 8,
                                        children: [
                                          Text(
                                            widget.tradeDetailsViewModel.trade.provider.title,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Theme.of(context).colorScheme.primary,
                                            ),
                                          ),
                                          CakeImageWidget(
                                            imageUrl: "assets/new-ui/external_link.svg",
                                            width: 16,
                                            height: 16,
                                            colorFilter: ColorFilter.mode(
                                              Theme.of(context).colorScheme.primary,
                                              BlendMode.srcIn,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ListItemRegularRow(
                                    keyValue: "trade_details_id",
                                    label:
                                        "${widget.tradeDetailsViewModel.trade.provider.title} ID",
                                    copyableText: widget.tradeDetailsViewModel.trade.id,
                                    showArrow: false,
                                    trailingWidget: Row(
                                      spacing: 12,
                                      children: [
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(maxWidth: 160),
                                          child: Text(
                                            widget.tradeDetailsViewModel.trade.id,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontFamily: "IBM Plex Mono",
                                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                        CakeImageWidget(
                                          imageUrl: "assets/new-ui/copy.svg",
                                          width: 16,
                                          height: 16,
                                          colorFilter: ColorFilter.mode(
                                            Theme.of(context).colorScheme.onSurfaceVariant,
                                            BlendMode.srcIn,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              },
                            ),
                            Container(
                              decoration: BoxDecoration(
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
                            const SizedBox(height: 76),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

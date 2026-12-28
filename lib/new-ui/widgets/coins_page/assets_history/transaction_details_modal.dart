import "package:cake_wallet/entities/fiat_value_mode.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/token_image_widget.dart";
import "package:cake_wallet/new-ui/widgets/copy_wrapper.dart";
import "package:cake_wallet/new-ui/widgets/fiat_value_info_sheet.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/send_page/floating_icon_button.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/screens/transaction_details/address_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/confirmations_list_item.dart";
import "package:cake_wallet/src/screens/transaction_details/transaction_details_list_item.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/themes/core/theme_extension.dart";
import "package:cake_wallet/utils/address_formatter.dart";
import "package:cake_wallet/utils/test_id.dart";
import "package:cake_wallet/view_model/transaction_details_view_model.dart";
import "package:cw_core/transaction_direction.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class TransactionDetailsModal extends StatefulWidget {
  const TransactionDetailsModal({
    required this.transactionDetailsViewModel,
    this.highlightNoteField = false,
    super.key,
  });

  final TransactionDetailsViewModel transactionDetailsViewModel;
  final bool highlightNoteField;

  @override
  State<TransactionDetailsModal> createState() => _TransactionDetailsModalState();
}

class _TransactionDetailsModalState extends State<TransactionDetailsModal> {
  final TextEditingController noteController = TextEditingController();
  final FocusNode noteFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    noteController.text = widget.transactionDetailsViewModel.note;

    noteFocusNode.addListener(() {
      if (!noteFocusNode.hasFocus) {
        widget.transactionDetailsViewModel.updateNote(noteController.text);
      }
    });

    if (widget.highlightNoteField) {
      noteFocusNode.requestFocus();
    }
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
              child: Column(
                children: [
                  ModalTopBar(
                    testId: "transaction_details_modal_top_bar",
                    title: widget.transactionDetailsViewModel.formattedTitle +
                        widget.transactionDetailsViewModel.formattedStatus,
                    leadingIcon: const Icon(Icons.close),
                    leadingSemanticLabel: S.of(context).close,
                    onLeadingPressed: Navigator.of(context).pop,
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: ModalScrollController.of(context),
                      child: Column(
                        children: [
                          SizedBox(
                            width: 92,
                            height: 48,
                            child: Stack(
                              children: [
                                Positioned(
                                  left: 0,
                                  child: CakeImageWidget(
                                    imageUrl: _directionIconPath,
                                    width: 48,
                                    height: 48,
                                    colorFilter: ColorFilter.mode(_directionColor, BlendMode.srcIn),
                                  ),
                                ),
                                Positioned(
                                  right: 0,
                                  child: TokenImageWidget(
                                    imageUrl: widget.transactionDetailsViewModel.transactionAsset
                                            .iconPath ??
                                        "",
                                    size: 48,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Observer(
                            builder: (_) => CopyWrapper(
                              requireLongPress: true,
                              data: ClipboardData(
                                text: widget.transactionDetailsViewModel.transactionCopyAmount,
                              ),
                              builder: (context, copied) => AnimatedSwitcher(
                                duration: const Duration(milliseconds: 300),
                                child: Text(
                                  key: ValueKey(copied),
                                  copied
                                      ? S.of(context).copied
                                      : widget.transactionDetailsViewModel.transactionAmount,
                                  style: TextStyle(
                                    fontSize: 28,
                                    color: copied
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(context).colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Observer(
                            builder: (_) {
                              final mode = widget.transactionDetailsViewModel.fiatValueMode;
                              final fiatAmount =
                                  widget.transactionDetailsViewModel.fiatAmount(mode);
                              if (fiatAmount == null) {
                                return const SizedBox.shrink();
                              }

                              return Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                spacing: 4,
                                children: [
                                  Text(
                                    fiatAmount,
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w500,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  FloatingIconButton(
                                    iconPath: "assets/new-ui/info.svg",
                                    semanticLabel: S.of(context).info,
                                    onPressed: () =>
                                        FiatValueInfoSheet.show(context, transactionMode: mode),
                                  ),
                                ],
                              );
                            },
                          ),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              spacing: 12,
                              children: [
                                NewListSections(
                                  sections: {
                                    "": [
                                      for (final item in _items)
                                        if (_isAboveNote(item)) _buildRow(item),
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
                                Observer(
                                  builder: (_) => NewListSections(
                                    sections: {
                                      "details": [
                                        for (final item in _items)
                                          if (!_isAboveNote(item)) _buildRow(item),
                                        ListItemRegularRow(
                                          keyValue: "view tx on",
                                          label: widget
                                              .transactionDetailsViewModel.explorerDescription,
                                          onTap:
                                              widget.transactionDetailsViewModel.launchExplorer,
                                          foregroundColor: Theme.of(context).colorScheme.primary,
                                          trailingIconPath: "assets/new-ui/link_arrow.svg",
                                          trailingIconSize: 8,
                                        ),
                                      ],
                                      if (widget.transactionDetailsViewModel.canReplaceByFee)
                                        "rbf": [
                                          ListItemRegularRow(
                                            keyValue: "replace by fee",
                                            label: S.of(context).bump_fee,
                                            onTap: () {
                                              Navigator.of(context).pushNamed(
                                                Routes.bumpFeePage,
                                                arguments: [
                                                  widget.transactionDetailsViewModel
                                                      .transactionInfo,
                                                  widget
                                                      .transactionDetailsViewModel.rawTransaction,
                                                ],
                                              );
                                            },
                                          ),
                                        ],
                                    },
                                  ),
                                ),
                                Observer(
                                  builder: (_) {
                                    final showsHistorical =
                                        widget.transactionDetailsViewModel.fiatValueMode ==
                                            FiatValueMode.historical;
                                    final otherFiatAmount =
                                        widget.transactionDetailsViewModel.fiatAmount(
                                      showsHistorical
                                          ? FiatValueMode.current
                                          : FiatValueMode.historical,
                                    );

                                    if (otherFiatAmount == null) {
                                      return const SizedBox.shrink();
                                    }

                                    return NewListSections(
                                      sections: {
                                        "fiat value": [
                                          ListItemRegularRow(
                                            keyValue: "fiat value",
                                            label: showsHistorical
                                                ? S.of(context).current_fiat_value
                                                : S.of(context).historical_value,
                                            subtitle: showsHistorical
                                                ? widget.transactionDetailsViewModel
                                                    .currentPriceDescription
                                                : S.of(context).historical_value_description,
                                            trailingWidget: Text(
                                              otherFiatAmount,
                                              style: TextStyle(
                                                color: Theme.of(context)
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                            ),
                                            showArrow: false,
                                          ),
                                        ],
                                      },
                                    );
                                  },
                                ),
                              ],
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

  Iterable<TransactionDetailsListItem> get _items =>
      widget.transactionDetailsViewModel.items.where((item) => item.value.isNotEmpty);

  bool _isAboveNote(TransactionDetailsListItem item) =>
      item is AddressListItem || item.key == const ValueKey(TxDetailRowDefinition.dateKey);

  ListItemRegularRow _buildRow(TransactionDetailsListItem item) {
    final feeFiatAmount = item.key == const ValueKey(TxDetailRowDefinition.feeKey)
        ? widget.transactionDetailsViewModel.feeFiatAmount
        : null;
    final value = feeFiatAmount == null ? item.value : "${item.value} ($feeFiatAmount)";
    final shouldBuildBottomWidget = value.length > 25;

    return ListItemRegularRow(
      testId: TestId.fromKey(item.key),
      copyableText: item.value,
      showArrow: false,
      keyValue: ((item.key as ValueKey?)?.value as String?) ?? item.title,
      label: item.title,
      trailingWidget: shouldBuildBottomWidget ? null : _buildTrailingWidget(item, value),
      bottomWidget: shouldBuildBottomWidget ? _buildBottomWidget(item, value) : null,
    );
  }

  String get _directionIconPath {
    final isIncoming =
        widget.transactionDetailsViewModel.transactionDirection == TransactionDirection.incoming;
    if (widget.transactionDetailsViewModel.transactionInfo.isPending) {
      return isIncoming
          ? "assets/new-ui/history-receiving.svg"
          : "assets/new-ui/history-sending.svg";
    }

    return isIncoming ? "assets/new-ui/history-received.svg" : "assets/new-ui/history-sent.svg";
  }

  Color get _directionColor =>
      widget.transactionDetailsViewModel.transactionDirection == TransactionDirection.outgoing
          ? Theme.of(context).colorScheme.inverseSurface.withAlpha(175)
          : context.customColors.receivedIconColor;

  Widget _buildTrailingWidget(TransactionDetailsListItem item, String value) => Padding(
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
              value,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
            )
        },
      );

  Widget _buildBottomWidget(TransactionDetailsListItem item, String value) {
    return switch (item.runtimeType) {
      AddressListItem => _segmentedAddressList(item.value),
      _ => Text(
          value,
          style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
        )
    };
  }

  Widget _segmentedAddressList(String value) {
    final style = TextStyle(
      fontSize: 12,
      fontFamily: "IBM Plex Mono",
      color: Theme.of(context).colorScheme.onSurface,
    );
    final lines = value
        .split(RegExp(r'[,\n]'))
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

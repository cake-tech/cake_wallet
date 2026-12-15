import "package:cake_wallet/entities/priority_for_wallet_type.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/modal_navigator.dart";
import "package:cake_wallet/new-ui/widgets/picker.dart";
import "package:cake_wallet/view_model/send/fees_view_model.dart";
import "package:cw_core/transaction_priority.dart";
import "package:cw_core/wallet_type.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class TransactionPriorityPickerSheet extends StatefulWidget {
  const TransactionPriorityPickerSheet({
    required this.feesViewModel,
    required this.walletType,
    required this.onPrioritySelected,
    super.key,
  });

  final FeesViewModel feesViewModel;
  final WalletType walletType;

  final Future<void> Function() onPrioritySelected;

  static Future<void> show(
    BuildContext context, {
    required FeesViewModel feesViewModel,
    required WalletType walletType,
    required Future<void> Function() onPrioritySelected,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();

    return showCupertinoModalBottomSheet<void>(
      context: context,
      expand: false,
      builder: (modalContext) => IntrinsicHeight(
        child: ModalNavigator(
          parentContext: modalContext,
          heightMode: ModalHeightModes.natural,
          rootPage: Material(
            child: TransactionPriorityPickerSheet(
              feesViewModel: feesViewModel,
              walletType: walletType,
              onPrioritySelected: onPrioritySelected,
            ),
          ),
        ),
      ),
    );
  }

  @override
  State<TransactionPriorityPickerSheet> createState() => _TransactionPriorityPickerSheetState();
}

class _TransactionPriorityPickerSheetState extends State<TransactionPriorityPickerSheet> {
  late final List<TransactionPriority> _items = priorityForWalletType(widget.walletType);
  late int _selectedIndex = _items.indexOf(widget.feesViewModel.transactionPriority);

  @override
  Widget build(BuildContext context) {
    final customItemIndex = widget.feesViewModel.getCustomPriorityIndex(_items);
    final isBitcoinWallet = widget.walletType == WalletType.bitcoin;

    return Observer(
      builder: (context) => NewPicker(
        title: S.of(context).set_fees,
        description: S.of(context).set_fees_desc,
        sliderPageTitle: S.of(context).custom_fee,
        sliderInitialValue: isBitcoinWallet
            ? widget.feesViewModel.customBitcoinFeeRate.toDouble()
            : null,
        sliderMaxValue: widget.feesViewModel.maxCustomFeeRate?.toDouble(),
        sliderValueDescription: "sat/byte",
        items: _items
            .map(
              (item) => PickerItem<TransactionPriority>(
                title: item.title,
                subtitle: item.description,
                hint: item.hint,
                value: item,
                isSliderItem: _items.indexOf(item) == customItemIndex,
              ),
            )
            .toList(),
        onItemSelected: (priority) async {
          widget.feesViewModel.setTransactionPriority(priority);
          setState(() => _selectedIndex = _items.indexOf(priority));
          await widget.onPrioritySelected();
        },
        onSliderChanged: (value) => widget.feesViewModel.customBitcoinFeeRate = value.round(),
        selectedIndex: _selectedIndex,
      ),
    );
  }
}

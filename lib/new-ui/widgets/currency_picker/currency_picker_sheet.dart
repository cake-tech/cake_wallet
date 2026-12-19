import 'package:cake_wallet/generated/i18n.dart';
import "package:cake_wallet/new-ui/modal_navigator.dart";
import 'package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/multi_network_currency_picker.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/single_network_currency_picker.dart';
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import "package:flutter/cupertino.dart";
import 'package:flutter/material.dart';

class CurrencyPickerSheet extends StatelessWidget {
  const CurrencyPickerSheet({super.key, required this.args}) : _isOtherAssetsPage = false;

  const CurrencyPickerSheet._otherAssetsPage({required this.args}) : _isOtherAssetsPage = true;

  final CurrencyPickerArgs args;
  final bool _isOtherAssetsPage;

  static Future<void> show({
    required BuildContext context,
    required CurrencyPickerArgs args,
  }) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      backgroundColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => ModalNavigator(
        parentContext: sheetContext,
        rootPage: CurrencyPickerSheet(args: args),
      ),
    );

  void _showOtherAssets(BuildContext context, CurrencyPickerArgs otherAssets) {
    FocusManager.instance.primaryFocus?.unfocus();
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (_) => CurrencyPickerSheet._otherAssetsPage(args: otherAssets),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final otherAssets = args.otherAssets;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: RoundedDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          color: colors.surface,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.max,
            children: [
              ModalTopBar(
                testId: "currency_picker_sheet_top_bar",
                title: S.of(context).select_asset,
                leadingIcon: Icon(_isOtherAssetsPage ? Icons.arrow_back_ios_new : Icons.close),
                leadingSemanticLabel:
                    _isOtherAssetsPage ? S.of(context).seed_alert_back : S.of(context).close,
                onLeadingPressed: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: args.useSingleNetworkLayout
                    ? SingleNetworkCurrencyPicker(
                        args: args,
                        onSendAnotherAsset: otherAssets == null
                            ? null
                            : () => _showOtherAssets(context, otherAssets),
                      )
                    : MultiNetworkCurrencyPicker(args: args),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

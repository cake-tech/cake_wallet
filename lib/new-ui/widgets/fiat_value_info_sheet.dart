import "package:cake_wallet/entities/fiat_value_mode.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";

class FiatValueInfoSheet extends StatelessWidget {
  const FiatValueInfoSheet({this.transactionMode, super.key});

  final FiatValueMode? transactionMode;

  static Future<void> show(BuildContext context, {FiatValueMode? transactionMode}) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useRootNavigator: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => FiatValueInfoSheet(transactionMode: transactionMode),
      );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final textStyle = theme.textTheme.bodySmall?.copyWith(letterSpacing: -0.06);
    final iconColorFilter = ColorFilter.mode(theme.colorScheme.onSurfaceVariant, BlendMode.srcIn);
    final (headline, description, notes) = switch (transactionMode) {
      null => (
        s.fiat_value_info,
        s.fiat_value_info_changes,
        [s.fiat_value_info_default, s.fiat_value_info_non_default],
      ),
      FiatValueMode.historical => (
        s.fiat_value_info_historical,
        s.fiat_value_info_historical_other,
        <String>[],
      ),
      FiatValueMode.current => (
        s.fiat_value_info_current,
        s.fiat_value_info_current_other,
        [s.fiat_value_info_revert],
      ),
    };

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: SafeArea(
        minimum: const EdgeInsets.only(bottom: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ModalTopBar(
              testId: "fiat_value_info_sheet_top_bar",
              title: "",
              leadingWidget: Semantics(
                header: true,
                headingLevel: 1,
                child: Text(
                  s.fiat_value,
                  style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 20),
                ),
              ),
              trailingIcon: const Icon(Icons.close),
              trailingSemanticLabel: s.close,
              onTrailingPressed: Navigator.of(context).pop,
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                child: Column(
                  spacing: 24,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 8,
                      children: [
                        if (transactionMode != FiatValueMode.current)
                          CakeImageWidget(
                            imageUrl: "assets/new-ui/calendar.svg",
                            width: 50,
                            height: 50,
                            colorFilter: iconColorFilter,
                          ),
                        CakeImageWidget(
                          imageUrl: "assets/new-ui/currency_exchange.svg",
                          width: 50,
                          height: 50,
                          colorFilter: iconColorFilter,
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Column(
                        spacing: 24,
                        children: [
                          Text(headline, textAlign: TextAlign.center, style: textStyle),
                          Text(
                            description,
                            textAlign: TextAlign.center,
                            style: textStyle?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    if (notes.isNotEmpty)
                      Column(
                        spacing: 12,
                        children: [
                          for (final note in notes)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainer,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Text(
                                note,
                                textAlign: TextAlign.center,
                                style: textStyle?.copyWith(color: theme.colorScheme.primary),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            if (transactionMode != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
                child: NewPrimaryButton(
                  onPressed: Navigator.of(context).pop,
                  text: s.understood,
                  color: theme.colorScheme.primary,
                  textColor: theme.colorScheme.onPrimary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

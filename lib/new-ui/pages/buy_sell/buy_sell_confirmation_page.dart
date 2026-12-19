import "package:cake_wallet/buy/payment_method.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/buy_sell/buy_sell_redirecting_page.dart";
import "package:cake_wallet/new-ui/pages/onramper_headless_checkout.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/view_model/buy/buy_sell_view_model.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:onramper_flutter/onramper_flutter.dart";

class BuySellConfirmationPage extends StatelessWidget {
  const BuySellConfirmationPage({required this.buySellViewModel, super.key});

  final BuySellViewModel buySellViewModel;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Container(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            gradient: LinearGradient(
              colors: [
                Theme.of(context).colorScheme.surface,
                Theme.of(context).colorScheme.surfaceDim,
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                ModalTopBar(
                  testId: "buy_sell_confirmation_page_top_bar",
                  title: _pageTitle,
                  leadingIcon: const Icon(Icons.arrow_back_ios_new),
                  onLeadingPressed: Navigator.of(context).pop,
                  leadingSemanticLabel: S.of(context).seed_alert_back,
                ),
                Expanded(
                  child: Observer(
                    builder: (_) => Column(
                      spacing: 24,
                      children: [
                        Column(
                          spacing: 4,
                          children: [
                            Text(
                              "${buySellViewModel.fiatAmount} ${buySellViewModel.fiatCurrency}",
                              style: const TextStyle(fontSize: 32),
                            ),
                            if (buySellViewModel.amountForQuote(buySellViewModel.selectedQuote!) !=
                                null)
                              Text(
                                "≈ ${buySellViewModel.amountForQuote(buySellViewModel.selectedQuote!)?.toStringWithSymbol(fractionalDigits: 8)}",
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          child: NewListSections(
                            sections: {
                              "": [
                                ListItemRegularRow(
                                  keyValue: "provider",
                                  label: S.of(context).provider,
                                  trailingWidget: Row(
                                    spacing: 8,
                                    children: [
                                      CakeImageWidget(
                                        imageUrl: Theme.of(context).brightness == Brightness.light
                                            ? buySellViewModel.selectedQuote!.lightIconPath
                                            : buySellViewModel.selectedQuote!.darkIconPath,
                                        width: 24,
                                        height: 24,
                                      ),
                                      Text(
                                        buySellViewModel.selectedQuote!.rampName ??
                                            buySellViewModel.selectedQuote!.provider.title,
                                        style: TextStyle(
                                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      const SizedBox.shrink(),
                                    ],
                                  ),
                                ),
                                if (buySellViewModel.selectedQuote!.paymentType.title?.isNotEmpty
                                    ?? buySellViewModel.selectedQuote!.customPaymentMethodType?.isNotEmpty
                                    ?? false)
                                  ListItemRegularRow(
                                    showArrow: false,
                                    keyValue: "payment method",
                                    label: S.of(context).payment_method,
                                    trailingText: buySellViewModel.selectedQuote!.paymentType.title
                                        ?? buySellViewModel.selectedQuote!.customPaymentMethodType,
                                  ),
                                ListItemRegularRow(
                                  showArrow: false,
                                  keyValue: "rate",
                                  label: S.of(context).rate,
                                  trailingText: buySellViewModel.selectedQuote!.topLeftSubTitle,
                                ),
                                if (_limitsText != null)
                                  ListItemRegularRow(
                                    showArrow: false,
                                    keyValue: "limits",
                                    label: "Limits",
                                    trailingText: _limitsText,
                                  ),
                              ],
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: NewPrimaryButton(
                    onPressed: () => confirm(context),
                    text: S.of(context).proceed,
                    color: Theme.of(context).colorScheme.primary,
                    textColor: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
  );

  String? get _limitsText {
    final limits = buySellViewModel.selectedQuote?.limits;
    final max = limits?.max;
    if (limits == null || max == null || max == double.infinity) return null;

    return "${limits.min ?? 0} - $max";
  }

  String get _pageTitle =>
      "${buySellViewModel.mode == BuySellPageMode.buy ? S.current.buy : S.current.sell} ${buySellViewModel.cryptoCurrency.fullName ?? ""}";

  Future<void> confirm(BuildContext context) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final headlessCheckoutArgs = buySellViewModel.headlessCheckoutArgs(
      buttonStyle: CheckoutButtonStyle(
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: Theme.of(context).colorScheme.onPrimary,
        borderRadius: 16,
      ),
    );

    navigator.pop();

    if (headlessCheckoutArgs != null) {
      final exit = await navigator.pushNamed<OnramperHeadlessCheckoutExit>(
        Routes.onramperHeadlessCheckout,
        arguments: headlessCheckoutArgs,
      );
      if (exit != OnramperHeadlessCheckoutExit.webCheckoutRequested) {
        return;
      }
    }

    final page = BuySellRedirectingPage(buySellViewModel: buySellViewModel);
    await navigator.push(
      CupertinoPageRoute<void>(
        builder: (context) => Material(
          child: page,
        ),
      ),
    );
  }
}

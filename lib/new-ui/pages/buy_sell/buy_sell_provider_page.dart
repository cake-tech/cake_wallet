import "package:cake_wallet/buy/buy_quote.dart";
import "package:cake_wallet/buy/sell_buy_states.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_dropdown.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/pages/buy_sell/buy_sell_confirmation_page.dart";
import "package:cake_wallet/new-ui/pages/buy_sell/buy_sell_payment_method_page.dart";
import "package:cake_wallet/new-ui/widgets/money/money_text.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/view_model/buy/buy_sell_view_model.dart";
import "package:flutter/cupertino.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";

class BuySellProviderPage extends StatefulWidget {
  const BuySellProviderPage({required this.buySellViewModel, super.key});

  final BuySellViewModel buySellViewModel;

  @override
  State<BuySellProviderPage> createState() => _BuySellProviderPageState();
}

class _BuySellProviderPageState extends State<BuySellProviderPage> {
  bool _allProvidersExpanded = false;

  @override
  Widget build(BuildContext context) => SafeArea(bottom:false,child:Container(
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
        child: SafeArea(top:false,
          child: Column(
            children: [
              ModalTopBar(
                testId: "buy_sell_provider_page_top_bar",
                title: _pageTitle,
                leadingIcon: const Icon(Icons.arrow_back_ios_new),
                onLeadingPressed: Navigator.of(context).pop,
                leadingSemanticLabel: S.of(context).seed_alert_back,
              ),
              Expanded(
                child: Observer(
                  builder: (_) {
                    if (widget.buySellViewModel.buySellQuotState is BuySellQuotLoading ||
                        widget.buySellViewModel.buySellQuotState is InitialBuySellQuotState) {
                      return Center(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 8,
                          children: [
                            const CupertinoActivityIndicator(),
                            Text(
                              S.of(context).loading_rates,
                              style:
                                  TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      );
                    }

                    if (widget.buySellViewModel.buySellQuotState is BuySellQuotFailed) {
                      final recommendedFiat = widget.buySellViewModel.recommendedFiat;

                      return Column(
                        children: [
                          if (widget.buySellViewModel.paymentMethodState is PaymentMethodLoaded)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 18),
                              child: NewListSections(
                                sections: {
                                  "": [paymentMethodListItem()],
                                },
                              ),
                            ),
                          Expanded(
                            child: BuySellQuoteFailure(
                              state: widget.buySellViewModel.buySellQuotState as BuySellQuotFailed,
                              recommendedFiat:
                                  recommendedFiat == widget.buySellViewModel.fiatCurrency
                                      ? null
                                      : recommendedFiat,
                              onRetryPressed: widget.buySellViewModel.retryWithRecommendedFiat,
                            ),
                          ),
                        ],
                      );
                    }

                    return SingleChildScrollView(
                      controller: ModalScrollController.of(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: NewListSections(
                          showHeader: true,
                          sections: {
                            "": [paymentMethodListItem()],
                            S.of(context).available_providers: [
                              ...widget.buySellViewModel.sortedRecommendedQuotes.map(quoteListItem),
                              if (widget.buySellViewModel.sortedQuotes.isNotEmpty)
                                ListItemDropdown(
                                  keyValue: "more options",
                                  label: S.of(context).more_options,
                                  onTap: () {
                                    setState(() {
                                      _allProvidersExpanded = !_allProvidersExpanded;
                                    });
                                  },
                                ),
                              if (_allProvidersExpanded)
                                ...widget.buySellViewModel.sortedQuotes.map(quoteListItem),
                            ],
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ));

  String get _pageTitle =>
      "${widget.buySellViewModel.mode == BuySellPageMode.buy ? S.current.buy : S.current.sell} ${widget.buySellViewModel.cryptoCurrency.fullName ?? ""}";

  ListItem paymentMethodListItem() => ListItemRegularRow(
        keyValue: "payment method",
        label: S.of(context).payment_method,
        showArrow: true,
        onTap: () {
          final page = BuySellPaymentMethodPage(
            buySellViewModel: widget.buySellViewModel,
          );
          Navigator.of(context).push(
            CupertinoPageRoute(
              builder: (context) => Material(
                color: Colors.transparent,
                child: page,
              ),
            ),
          );
        },
        trailingText: widget.buySellViewModel.selectedPaymentMethod?.title,
      );

  ListItem quoteListItem(Quote quote) {
    final fiatAmount = widget.buySellViewModel.fiatAmountForQuote(quote);
    return ListItemRegularRow(
      keyValue: [quote.provider.title, quote.rampId ?? "", quote.paymentType.name].join("|"),
      label: quote.rampName ?? quote.provider.title,
      secondaryLabel: quote.rampName != null ? quote.provider.title : null,
      subtitle: quote.badges.isEmpty ? null : quote.badges.join(" - "),
      subtitleColor: Theme.of(context).colorScheme.primary,
      iconPath: Theme.of(context).brightness == Brightness.light
          ? quote.lightIconPath
          : quote.darkIconPath,
      onTap: () {
        widget.buySellViewModel.changeOption(quote);
        navigateToConfirmation(context);
      },
      leadingIconSize: 32,
      trailingWidget: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 4,
        children: [
          MoneyText.optional(widget.buySellViewModel.amountForQuote(quote)),
          if (fiatAmount != null)
            Text(
              widget.buySellViewModel.fiatCurrency.formatFor(
                "= ${fiatAmount.toStringWithPrecision(fractionalDigits: 2, trimZeros: false)}",
                isoCode: BaseUnit.settingsFor(
                  context,
                  widget.buySellViewModel.fiatCurrency,
                ).showFiatIsoCode,
              ),
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }

  void navigateToConfirmation(BuildContext context) {
    final page = BuySellConfirmationPage(buySellViewModel: widget.buySellViewModel);
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (context) => Material(
          color: Colors.transparent,
          child: page,
        ),
      ),
    );
  }
}

class BuySellQuoteFailure extends StatelessWidget {
  const BuySellQuoteFailure({
    required this.state,
    required this.onRetryPressed,
    super.key,
    this.recommendedFiat,
  });

  final BuySellQuotFailed state;
  final FiatCurrency? recommendedFiat;
  final VoidCallback onRetryPressed;

  @override
  Widget build(BuildContext context) {
    final recommendedFiat = this.recommendedFiat;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 24,
        children: [
          const Icon(Icons.warning_amber_outlined, size: 48),
          Column(
            spacing: 10,
            children: [
              Text(
                S.of(context).could_not_load_quotes,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
              ),
              Text(
                recommendedFiat == null
                    ? state.errorMessage
                    : S.of(context).providers_in_region_use_fiat(recommendedFiat.label),
                textAlign: TextAlign.center,
              ),
            ],
          ),
          if (recommendedFiat != null)
            NewPrimaryButton(
              onPressed: onRetryPressed,
              text: S.of(context).switch_to_fiat(recommendedFiat.label),
              color: Theme.of(context).colorScheme.primary,
              textColor: Theme.of(context).colorScheme.onPrimary,
            ),
        ],
      ),
    );
  }
}

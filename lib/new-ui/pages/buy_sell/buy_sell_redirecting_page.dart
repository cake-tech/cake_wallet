import "package:cake_wallet/buy/sell_buy_states.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/view_model/buy/buy_sell_view_model.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";

class BuySellRedirectingPage extends StatefulWidget {
  const BuySellRedirectingPage({required this.buySellViewModel, super.key});

  final BuySellViewModel buySellViewModel;

  @override
  State<BuySellRedirectingPage> createState() => _BuySellRedirectingPageState();
}

class _BuySellRedirectingPageState extends State<BuySellRedirectingPage> {
  bool _hasRedirected = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(seconds: 2)).then((_) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => widget.buySellViewModel.launchTrade(context));
      setState(() {
        _hasRedirected = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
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
          child: Observer(
            builder: (_) {
              final showExitButton =
                  _hasRedirected || widget.buySellViewModel.buySellQuotState is BuySellQuotFailed;

              return SafeArea(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const SizedBox.shrink(),
                    Observer(
                      builder: (_) {
                        if (widget.buySellViewModel.buySellQuotState is BuySellQuotFailed) {
                          return Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 24,
                            children: [
                              const Icon(Icons.warning_amber_outlined, size: 48),
                              Column(
                                spacing: 10,
                                children: [
                                  Text(
                                    S.of(context).could_not_proceed_with_trade,
                                    style:
                                        const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
                                  ),
                                  Text(
                                    (widget.buySellViewModel.buySellQuotState as BuySellQuotFailed)
                                            .errorMessage ??
                                        S.of(context).please_try_again_later,
                                  ),
                                ],
                              ),
                            ],
                          );
                        }
                        final fiat = widget.buySellViewModel.fiatCurrency;
                        final fiatAmount = fiat.formatFor(
                          widget.buySellViewModel.fiatAmount,
                          isoCode: BaseUnit.settingsFor(context, fiat).showFiatIsoCode,
                        );

                        return Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 24,
                          children: [
                            CakeImageWidget(
                              imageUrl: Theme.of(context).brightness == Brightness.light
                                  ? widget.buySellViewModel.selectedQuote!.lightIconPath
                                  : widget.buySellViewModel.selectedQuote!.darkIconPath,
                              width: 64,
                              height: 64,
                            ),
                            Column(
                              spacing: 10,
                              children: [
                                Text(
                                  "${S.of(context).connecting_you_to} ${widget.buySellViewModel.selectedQuote!.provider.title}...",
                                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
                                ),
                                Text(
                                  "$fiatAmount → ${widget.buySellViewModel.amountForQuote(widget.buySellViewModel.selectedQuote!)?.toStringWithSymbol(fractionalDigits: 8)}",
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                    showExitButton
                        ? Padding(
                            padding: const EdgeInsets.all(18),
                            child: NewPrimaryButton(
                              onPressed: Navigator.of(context).pop,
                              text: S.of(context).close,
                              color: Theme.of(context).colorScheme.primary,
                              textColor: Theme.of(context).colorScheme.onPrimary,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ],
                ),
              );
            },
          ),
        ),
      );
}

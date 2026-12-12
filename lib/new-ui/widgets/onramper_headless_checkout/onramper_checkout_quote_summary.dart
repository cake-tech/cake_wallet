import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/onramper_headless_checkout/onramper_headless_checkout_args.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cw_core/crypto_amount_format.dart";
import "package:flutter/material.dart";
import "package:onramper_flutter/onramper_flutter.dart";

class OnramperCheckoutQuoteSummary extends StatelessWidget {
  const OnramperCheckoutQuoteSummary({required this.args, required this.quote, super.key});

  final OnramperHeadlessCheckoutArgs args;
  final QuoteResponse quote;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 24,
    children: [
      Column(
        spacing: 4,
        children: [
          Text(
            "${args.fiatAmount} ${args.fiat.title}",
            key: const ValueKey("onramper_checkout_fiat_amount"),
            style: const TextStyle(fontSize: 32),
          ),
          Text(
            "~ ${quote.payout.toString().withMaxDecimals(args.curr.decimals)} ${args.curr.title}",
            key: const ValueKey("onramper_checkout_payout"),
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
                showArrow: false,
                keyValue: "onramper_checkout_provider",
                label: S.of(context).provider,
                trailingText: quote.ramp,
              ),
              ListItemRegularRow(
                showArrow: false,
                keyValue: "onramper_checkout_rate",
                label: S.of(context).rate,
                trailingText: "1 ${args.curr.title} ≈ ${quote.rate} ${args.fiat.title}",
              ),
              ListItemRegularRow(
                showArrow: false,
                keyValue: "onramper_checkout_fees",
                label: S.of(context).fees,
                trailingText: "${quote.networkFee + quote.transactionFee} ${args.fiat.title}",
              ),
            ],
          },
        ),
      ),
    ],
  );
}

import "package:cake_wallet/core/tron_energy/now_nodes_energy_api.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/energy_rental/energy_rental_bloc.dart";
import "package:cake_wallet/new-ui/widgets/confirm_swiper.dart";
import "package:cake_wallet/new-ui/widgets/send_page/energy_rental/energy_rental_step_header.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_confirm_bottom_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/utils/address_formatter.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:flutter/material.dart";
import "package:intl/intl.dart";

class EnergyRentalPayment extends StatelessWidget {
  const EnergyRentalPayment({
    required this.bloc,
    required this.state,
    required this.sendViewModel,
    super.key,
  });

  final EnergyRentalBloc bloc;
  final EnergyRentalAwaitingPayment state;
  final SendViewModel sendViewModel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final amountParsingProxy = sendViewModel.amountParsingProxy;
    final fiatPrice = sendViewModel.feeFiatAmountFormatted(state.order.price);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 24,
      children: [
        EnergyRentalStepHeader(step: 1, label: S.of(context).energy_step_pay),
        MergeSemantics(
          child: Center(
            child: Column(
              children: [
                Text(
                  amountParsingProxy.asDisplayStringWithSymbol(state.order.price),
                  style: textTheme.displaySmall?.copyWith(color: colors.onSurface),
                ),
                if (fiatPrice.isNotEmpty)
                  Text(
                    fiatPrice,
                    style: textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              S.of(context).pay_to_provider(NowNodesEnergyApi.providerName),
              style: textTheme.titleMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: AddressFormatter.buildSegmentedAddress(
                address: state.order.paymentAddress,
                evenTextStyle: TextStyle(color: colors.onSurface),
              ),
            ),
          ],
        ),
        NewListSections(
          sections: {
            "": [
              ListItemRegularRow(
                testId: "energy_rental_payment_energy_row_key",
                keyValue: "energy",
                label: S.of(context).energy,
                trailingText: NumberFormat.decimalPattern(locale).format(state.energy),
                showArrow: false,
              ),
              ListItemRegularRow(
                testId: "energy_rental_payment_duration_row_key",
                keyValue: "duration",
                label: S.of(context).energy_lasts_for,
                trailingText: S.of(context).energy_one_hour,
                showArrow: false,
              ),
              ListItemRegularRow(
                testId: "energy_rental_payment_fee_row_key",
                keyValue: "fee",
                label: S.of(context).fee,
                trailingText: amountParsingProxy.asDisplayStringWithSymbol(state.networkFee),
                showArrow: false,
              ),
              ListItemRegularRow(
                testId: "energy_rental_payment_pay_before_row_key",
                keyValue: "pay_before",
                label: S.of(context).pay_before,
                trailingText: DateFormat.Hm(locale).format(state.order.payBefore),
                showArrow: false,
              ),
            ],
          },
        ),
        if (state.isPaying || state.isCreatingOrder)
          SizedBox(
            height: 56,
            child: LoadingBottomWidget(
              text: "${state.isPaying ? S.of(context).sending : S.of(context).preparing}...",
            ),
          )
        else
          ConfirmSwiper(
            key: const ValueKey("energy_rental_payment_swiper_key"),
            onConfirmed: () => bloc.add(const RentPaymentConfirmed()),
            swiperText: S.of(context).swipe_to_pay,
          ),
      ],
    );
  }
}

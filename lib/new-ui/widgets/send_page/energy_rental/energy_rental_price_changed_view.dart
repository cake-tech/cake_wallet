import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/energy_rental/energy_rental_bloc.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/send_page/energy_rental/energy_rental_notice.dart";
import "package:cake_wallet/new-ui/widgets/send_page/send_confirm_bottom_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:flutter/material.dart";

class EnergyRentalPriceChangedView extends StatelessWidget {
  const EnergyRentalPriceChangedView({
    required this.bloc,
    required this.state,
    required this.sendViewModel,
    super.key,
  });

  final EnergyRentalBloc bloc;
  final EnergyRentalPriceChanged state;
  final SendViewModel sendViewModel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final amountParsingProxy = sendViewModel.amountParsingProxy;

    return Column(
      spacing: 24,
      children: [
        EnergyRentalNotice(
          title: S.of(context).energy_price_changed,
          description: S.of(context).energy_price_changed_description,
        ),
        NewListSections(
          sections: {
            "": [
              ListItemRegularRow(
                testId: "energy_rental_price_old_row_key",
                keyValue: "old_price",
                label: S.of(context).old_price,
                trailingText: amountParsingProxy.asDisplayStringWithSymbol(state.oldPrice),
                showArrow: false,
              ),
              ListItemRegularRow(
                testId: "energy_rental_price_new_row_key",
                keyValue: "new_price",
                label: S.of(context).new_price,
                trailingText: amountParsingProxy.asDisplayStringWithSymbol(state.newPrice),
                showArrow: false,
              ),
              ListItemRegularRow(
                testId: "energy_rental_price_normal_fee_row_key",
                keyValue: "normal_fee",
                label: S.of(context).normal_fee,
                trailingText: amountParsingProxy.asDisplayStringWithSymbol(state.normalFee),
                showArrow: false,
              ),
            ],
          },
        ),
        Column(
          spacing: 12,
          children: [
            if (state.isCreatingOrder)
              SizedBox(
                height: 52,
                child: LoadingBottomWidget(text: "${S.of(context).preparing}..."),
              )
            else
              NewPrimaryButton(
                key: const ValueKey("energy_rental_use_new_price_button_key"),
                onPressed: () => bloc.add(const RentRequested()),
                text: S.of(context).use_new_price,
                color: colors.primary,
                textColor: colors.onPrimary,
              ),
            NewPrimaryButton(
              key: const ValueKey("energy_rental_price_cancel_button_key"),
              onPressed: Navigator.of(context).maybePop,
              text: S.of(context).cancel,
              color: colors.surfaceContainer,
              textColor: colors.primary,
            ),
          ],
        ),
      ],
    );
  }
}

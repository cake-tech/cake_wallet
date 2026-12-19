import "package:cake_wallet/core/tron_energy/now_nodes_energy_api.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/energy_rental/energy_rental_bloc.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/send_page/energy_rental/energy_rental_notice.dart";
import "package:cake_wallet/new-ui/widgets/send_page/energy_rental/energy_rental_step_header.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:flutter/material.dart";

class EnergyRentalWaitingView extends StatelessWidget {
  const EnergyRentalWaitingView({
    required this.bloc,
    required this.state,
    required this.sendViewModel,
    super.key,
  });

  final EnergyRentalBloc bloc;
  final EnergyRentalWaiting state;
  final SendViewModel sendViewModel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokenSymbol = sendViewModel.selectedCryptoCurrencySymbol;

    return Column(
      spacing: 24,
      children: [
        EnergyRentalStepHeader(step: 1, label: S.of(context).energy_step_pay),
        if (state.isLate)
          EnergyRentalNotice(
            title: S.of(context).energy_is_late,
            description: S.of(context).energy_is_late_description(tokenSymbol),
          )
        else
          EnergyRentalNotice(
            icon: const _WaitingIcon(),
            title: S.of(context).waiting_for_energy,
            description: S.of(context).waiting_for_energy_description(tokenSymbol),
          ),
        NewListSections(
          sections: {
            "": [
              ListItemRegularRow(
                testId: "energy_rental_waiting_paid_row_key",
                keyValue: "paid",
                label: S.of(context).paid_to_provider(NowNodesEnergyApi.providerName),
                trailingText: sendViewModel.amountParsingProxy.asDisplayStringWithSymbol(
                  state.rental.price,
                ),
                showArrow: false,
              ),
              if (state.isLate)
                ListItemRegularRow(
                  testId: "energy_rental_waiting_order_id_row_key",
                  keyValue: "order_id",
                  label: S.of(context).order_id,
                  trailingText: state.rental.orderId,
                  truncateTrailingText: true,
                  trailingIconPath: "assets/new-ui/copy.svg",
                  copyableText: state.rental.orderId,
                  showArrow: false,
                )
              else
                ListItemRegularRow(
                  testId: "energy_rental_waiting_next_row_key",
                  keyValue: "sending_next",
                  label: S.of(context).sending_next,
                  trailingText: "${state.rental.amount} $tokenSymbol",
                  showArrow: false,
                ),
            ],
          },
        ),
        Text(
          S.of(context).energy_finish_later,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
        ),
        Column(
          spacing: 12,
          children: [
            if (state.isLate)
              NewPrimaryButton(
                key: const ValueKey("energy_rental_waiting_support_button_key"),
                onPressed: () =>
                    Navigator.of(context, rootNavigator: true).pushNamed(Routes.support),
                text: S.of(context).contact_support,
                color: colors.primary,
                textColor: colors.onPrimary,
              ),
            if (state.isLate && sendViewModel.pendingTransaction != null)
              NewPrimaryButton(
                key: const ValueKey("energy_rental_waiting_normal_fee_button_key"),
                onPressed: () => bloc.add(const NormalFeeRequested()),
                text: S.of(context).send_with_normal_fee,
                color: colors.surfaceContainer,
                textColor: colors.primary,
              ),
            NewPrimaryButton(
              key: const ValueKey("energy_rental_waiting_close_button_key"),
              onPressed: Navigator.of(context).maybePop,
              text: S.of(context).close,
              color: colors.surfaceContainer,
              textColor: colors.primary,
            ),
          ],
        ),
      ],
    );
  }
}

class _WaitingIcon extends StatelessWidget {
  const _WaitingIcon();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 120,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: CircularProgressIndicator(
                strokeWidth: 8,
                color: colors.primary,
                backgroundColor: colors.surfaceContainerLowest,
              ),
            ),
            CakeImageWidget(
              imageUrl: "assets/new-ui/lightning.svg",
              width: 44,
              height: 44,
              colorFilter: ColorFilter.mode(colors.primary, BlendMode.srcIn),
            ),
          ],
        ),
      ),
    );
  }
}

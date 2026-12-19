import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/viewmodels/energy_rental/energy_rental_bloc.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/send_page/energy_rental/energy_rental_payment.dart";
import "package:cake_wallet/new-ui/widgets/send_page/energy_rental/energy_rental_price_changed_view.dart";
import "package:cake_wallet/new-ui/widgets/send_page/energy_rental/energy_rental_waiting_view.dart";
import "package:cake_wallet/view_model/send/send_view_model.dart";
import "package:flutter/material.dart";

class EnergyRentalSheet extends StatelessWidget {
  const EnergyRentalSheet({
    required this.bloc,
    required this.step,
    required this.sendViewModel,
    super.key,
  });

  final EnergyRentalBloc bloc;
  final EnergyRentalStep step;
  final SendViewModel sendViewModel;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      ModalTopBar(
        testId: "energy_rental_sheet_top_bar",
        title: S.of(context).rent_energy,
        trailingIcon: const Icon(Icons.close),
        trailingSemanticLabel: S.of(context).close,
        onTrailingPressed: Navigator.of(context).maybePop,
      ),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: switch (step) {
            final EnergyRentalPriceChanged state => EnergyRentalPriceChangedView(
              bloc: bloc,
              state: state,
              sendViewModel: sendViewModel,
            ),
            final EnergyRentalAwaitingPayment state => EnergyRentalPayment(
              bloc: bloc,
              state: state,
              sendViewModel: sendViewModel,
            ),
            final EnergyRentalWaiting state => EnergyRentalWaitingView(
              bloc: bloc,
              state: state,
              sendViewModel: sendViewModel,
            ),
          },
        ),
      ),
    ],
  );
}

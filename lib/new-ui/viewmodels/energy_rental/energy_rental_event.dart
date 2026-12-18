part of "energy_rental_bloc.dart";

@immutable
sealed class EnergyRentalEvent {
  const EnergyRentalEvent();
}

final class EnergyShortageFound extends EnergyRentalEvent {
  const EnergyShortageFound({
    required this.shortage,
    required this.recipient,
    required this.amount,
    required this.tokenContract,
  });

  final TronEnergyShortage shortage;
  final String recipient;
  final String amount;
  final String tokenContract;
}

final class EnergyCovered extends EnergyRentalEvent {
  const EnergyCovered();
}

final class FeeOptionSelected extends EnergyRentalEvent {
  const FeeOptionSelected({required this.isRentSelected});

  final bool isRentSelected;
}

final class RentRequested extends EnergyRentalEvent {
  const RentRequested();
}

final class RentPaymentConfirmed extends EnergyRentalEvent {
  const RentPaymentConfirmed();
}

final class NormalFeeRequested extends EnergyRentalEvent {
  const NormalFeeRequested();
}

final class SendSheetClosed extends EnergyRentalEvent {
  const SendSheetClosed({required this.isTokenSent});

  final bool isTokenSent;
}

final class _PaymentTimeEnded extends EnergyRentalEvent {
  const _PaymentTimeEnded();
}

final class _ProgressChecked extends EnergyRentalEvent {
  const _ProgressChecked();
}

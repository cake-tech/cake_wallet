part of "energy_rental_bloc.dart";

@immutable
sealed class EnergyRentalPresentationEvent {
  const EnergyRentalPresentationEvent();
}

final class EnergyOrderFailed extends EnergyRentalPresentationEvent {
  const EnergyOrderFailed();
}

final class EnergyPaymentNotConfirmed extends EnergyRentalPresentationEvent {
  const EnergyPaymentNotConfirmed();
}

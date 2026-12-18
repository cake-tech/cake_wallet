part of "energy_rental_bloc.dart";

@immutable
sealed class EnergyRentalState {
  const EnergyRentalState();
}

final class EnergyRentalInactive extends EnergyRentalState {
  const EnergyRentalInactive();
}

final class EnergyRentalCheckingPrice extends EnergyRentalState {
  const EnergyRentalCheckingPrice();
}

final class EnergyRentalOffered extends EnergyRentalState {
  const EnergyRentalOffered({
    required this.rentFee,
    required this.normalFee,
    required this.canPayNormalFee,
    required this.isRentSelected,
    this.isCreatingOrder = false,
  });

  final Money rentFee;
  final Money normalFee;
  final bool canPayNormalFee;
  final bool isRentSelected;
  final bool isCreatingOrder;

  EnergyRentalOffered copyWith({bool? isRentSelected, bool? isCreatingOrder}) =>
      EnergyRentalOffered(
        rentFee: rentFee,
        normalFee: normalFee,
        canPayNormalFee: canPayNormalFee,
        isRentSelected: isRentSelected ?? this.isRentSelected,
        isCreatingOrder: isCreatingOrder ?? this.isCreatingOrder,
      );
}

sealed class EnergyRentalStep extends EnergyRentalState {
  const EnergyRentalStep();
}

final class EnergyRentalPriceChanged extends EnergyRentalStep {
  const EnergyRentalPriceChanged({
    required this.oldPrice,
    required this.newPrice,
    required this.normalFee,
    this.isCreatingOrder = false,
  });

  final Money oldPrice;
  final Money newPrice;
  final Money normalFee;
  final bool isCreatingOrder;

  EnergyRentalPriceChanged copyWith({bool? isCreatingOrder}) => EnergyRentalPriceChanged(
    oldPrice: oldPrice,
    newPrice: newPrice,
    normalFee: normalFee,
    isCreatingOrder: isCreatingOrder ?? this.isCreatingOrder,
  );
}

final class EnergyRentalAwaitingPayment extends EnergyRentalStep {
  const EnergyRentalAwaitingPayment({
    required this.order,
    required this.energy,
    required this.networkFee,
    this.isPaying = false,
    this.isCreatingOrder = false,
  });

  final EnergyOrder order;
  final int energy;
  final Money networkFee;
  final bool isPaying;
  final bool isCreatingOrder;

  EnergyRentalAwaitingPayment copyWith({bool? isPaying, bool? isCreatingOrder}) =>
      EnergyRentalAwaitingPayment(
        order: order,
        energy: energy,
        networkFee: networkFee,
        isPaying: isPaying ?? this.isPaying,
        isCreatingOrder: isCreatingOrder ?? this.isCreatingOrder,
      );
}

final class EnergyRentalWaiting extends EnergyRentalStep {
  const EnergyRentalWaiting(this.rental, {this.isLate = false});

  final EnergyRental rental;
  final bool isLate;
}

final class EnergyRentalReady extends EnergyRentalState {
  const EnergyRentalReady(this.rental);

  final EnergyRental rental;
}

final class EnergyRentalEnded extends EnergyRentalState {
  const EnergyRentalEnded();
}

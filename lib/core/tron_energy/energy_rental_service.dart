import "dart:async";
import "dart:convert";
import "dart:math";

import "package:cake_wallet/core/address_validator.dart";
import "package:cake_wallet/core/tron_energy/energy_order.dart";
import "package:cake_wallet/core/tron_energy/energy_rental.dart";
import "package:cake_wallet/core/tron_energy/now_nodes_energy_api.dart";
import "package:cake_wallet/entities/preferences_key.dart";
import "package:cake_wallet/tron/tron.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:shared_preferences/shared_preferences.dart";

enum EnergyRentalProgress { waiting, needsSupport, ready, ended }

class EnergyRentalService {
  EnergyRentalService({required NowNodesEnergyApi api, required SharedPreferences preferences})
    : _api = api,
      _preferences = preferences;

  final NowNodesEnergyApi _api;
  final SharedPreferences _preferences;
  final _rentalChanges = StreamController<void>.broadcast();

  Stream<void> get rentalChanges => _rentalChanges.stream;

  Future<Money?> getPrice(int missingEnergy) async {
    final energy = energyToRent(missingEnergy);
    return energy > NowNodesEnergyApi.maxEnergy ? null : _api.getPrice(energy);
  }

  Future<EnergyOrder> createOrder(WalletBase wallet, int missingEnergy) async {
    final order = await _api.createOrder(
      walletAddress: tron!.getAddress(wallet),
      energy: energyToRent(missingEnergy),
    );

    if (!AddressValidator(type: CryptoCurrency.trx).isValid(order.paymentAddress)) {
      throw const EnergyApiException("The energy order has an invalid payment address");
    }
    if (!order.canStillBePaid) {
      throw const EnergyApiException("The energy order leaves no time to pay");
    }
    return order;
  }

  int energyToRent(int missingEnergy) =>
      max((missingEnergy / 1000).ceil() * 1000, NowNodesEnergyApi.minEnergy);

  Future<bool> hasEnergyFor(WalletBase wallet, EnergyRental rental) async =>
      await tron!.getAvailableEnergy(wallet) >= rental.requiredEnergy;

  Future<EnergyRentalProgress> getProgress(WalletBase wallet, EnergyRental rental) async {
    if (rental.hasEnded) {
      return EnergyRentalProgress.ended;
    }

    if (await hasEnergyFor(wallet, rental)) {
      return EnergyRentalProgress.ready;
    }

    final status = await _api.getOrderStatus(rental.orderId);
    if (status == EnergyOrderStatus.completed) {
      return rental.isLate ? EnergyRentalProgress.ended : EnergyRentalProgress.waiting;
    }

    if (status.isUnpaid && !await tron!.hasTransactionOnChain(wallet, rental.paymentId)) {
      return rental.canPaymentStillConfirm
          ? EnergyRentalProgress.waiting
          : EnergyRentalProgress.ended;
    }
    return status.needsSupport ? EnergyRentalProgress.needsSupport : EnergyRentalProgress.waiting;
  }

  EnergyRental? getRental(WalletBase wallet) {
    final saved = _preferences.getString(_key(wallet));
    if (saved == null) {
      return null;
    }

    try {
      return EnergyRental.fromJson(json.decode(saved) as Map<String, dynamic>);
    } catch (e) {
      printV("Failed to read the saved energy rental: $e");
      return null;
    }
  }

  Future<void> saveRental(WalletBase wallet, EnergyRental rental) async {
    await _preferences.setString(_key(wallet), json.encode(rental.toJson()));
    _rentalChanges.add(null);
  }

  Future<void> removeRental(WalletBase wallet) async {
    if (await _preferences.remove(_key(wallet))) {
      _rentalChanges.add(null);
    }
  }

  String _key(WalletBase wallet) => PreferencesKey.tronEnergyRental(tron!.getAddress(wallet));
}

import "dart:async";

import "package:bloc/bloc.dart";
import "package:cake_wallet/core/tron_energy/energy_rental.dart";
import "package:cake_wallet/core/tron_energy/energy_rental_service.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_type.dart";
import "package:meta/meta.dart";

@immutable
sealed class EnergyRentalCardState {
  const EnergyRentalCardState();
}

final class EnergyRentalCardHidden extends EnergyRentalCardState {
  const EnergyRentalCardHidden();
}

final class EnergyRentalCardShown extends EnergyRentalCardState {
  const EnergyRentalCardShown(this.rental, {required this.isEnergyReady});

  final EnergyRental rental;
  final bool isEnergyReady;
}

class EnergyRentalCardCubit extends Cubit<EnergyRentalCardState> {
  EnergyRentalCardCubit({required EnergyRentalService rentalService, required AppStore appStore})
    : _rentalService = rentalService,
      _appStore = appStore,
      super(const EnergyRentalCardHidden());

  static const _refreshInterval = Duration(seconds: 15);
  static const _slowRefreshInterval = Duration(minutes: 1);

  final EnergyRentalService _rentalService;
  final AppStore _appStore;
  StreamSubscription<void>? _rentalChanges;
  Timer? _refreshTimer;

  int _refreshId = 0;

  Future<void> start() {
    _rentalChanges = _rentalService.rentalChanges.listen((_) => refresh());
    return refresh();
  }

  Future<void> refresh() async {
    final refreshId = ++_refreshId;
    _refreshTimer?.cancel();

    final wallet = _appStore.wallet;
    final rental = wallet?.type == WalletType.tron ? _rentalService.getRental(wallet!) : null;
    if (wallet == null || rental == null) {
      emit(const EnergyRentalCardHidden());
      return;
    }

    EnergyRentalProgress progress;
    try {
      progress = await _rentalService.getProgress(wallet, rental);
    } catch (e) {
      printV("Failed to check the energy rental: $e");
      progress = EnergyRentalProgress.waiting;
    }
    if (isClosed || refreshId != _refreshId) {
      return;
    }

    if (progress == EnergyRentalProgress.ended) {
      await _rentalService.removeRental(wallet);
      return;
    }

    final isEnergyReady = progress == EnergyRentalProgress.ready;
    emit(EnergyRentalCardShown(rental, isEnergyReady: isEnergyReady));
    _refreshTimer = Timer(
      isEnergyReady || rental.isLate ? _slowRefreshInterval : _refreshInterval,
      refresh,
    );
  }

  @override
  Future<void> close() {
    _refreshTimer?.cancel();
    unawaited(_rentalChanges?.cancel());
    return super.close();
  }
}

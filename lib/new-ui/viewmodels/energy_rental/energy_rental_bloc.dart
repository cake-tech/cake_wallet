import "dart:async";

import "package:bloc/bloc.dart";
import "package:bloc_concurrency/bloc_concurrency.dart";
import "package:bloc_presentation/bloc_presentation.dart";
import "package:cake_wallet/core/tron_energy/energy_order.dart";
import "package:cake_wallet/core/tron_energy/energy_rental.dart";
import "package:cake_wallet/core/tron_energy/energy_rental_service.dart";
import "package:cake_wallet/core/tron_energy/now_nodes_energy_api.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/services/transaction_service.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/store/dashboard/transaction_notes_store.dart";
import "package:cake_wallet/view_model/send/output.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/pending_transaction.dart";
import "package:cw_core/tron_energy_shortage.dart";
import "package:cw_core/unspent_coin_type.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:meta/meta.dart";

part "energy_rental_event.dart";

part "energy_rental_presentation_event.dart";

part "energy_rental_state.dart";

class EnergyRentalBloc extends Bloc<EnergyRentalEvent, EnergyRentalState>
    with BlocPresentationMixin<EnergyRentalState, EnergyRentalPresentationEvent> {
  EnergyRentalBloc({
    required EnergyRentalService rentalService,
    required TransactionService transactionService,
    required FiatConversionStore fiatConversionStore,
    required TransactionNotesStore transactionNotesStore,
    required AppStore appStore,
  }) : _rentalService = rentalService,
       _transactionService = transactionService,
       _fiatConversionStore = fiatConversionStore,
       _transactionNotesStore = transactionNotesStore,
       _appStore = appStore,
       super(const EnergyRentalInactive()) {
    on<EnergyShortageFound>(_onEnergyShortageFound, transformer: restartable());
    on<EnergyCovered>(_onEnergyCovered);
    on<FeeOptionSelected>(_onFeeOptionSelected);
    on<RentRequested>(_onRentRequested);
    on<RentPaymentConfirmed>(_onRentPaymentConfirmed, transformer: droppable());
    on<NormalFeeRequested>(_onNormalFeeRequested);
    on<SendSheetClosed>(_onSendSheetClosed);
    on<_PaymentTimeEnded>(_onPaymentTimeEnded);
    on<_ProgressChecked>(_onProgressChecked, transformer: droppable());
  }

  static const _progressInterval = Duration(seconds: 5);
  static const _lateProgressInterval = Duration(seconds: 20);

  final EnergyRentalService _rentalService;
  final TransactionService _transactionService;
  final FiatConversionStore _fiatConversionStore;
  final TransactionNotesStore _transactionNotesStore;
  final AppStore _appStore;
  late WalletBase _wallet;

  EnergyShortageFound? _send;
  Money? _acceptedPrice;
  PendingTransaction? _payment;
  bool _isNormalFeeChosen = false;
  Timer? _paymentTimer;
  Timer? _progressTimer;

  Future<void> _onEnergyShortageFound(
    EnergyShortageFound event,
    Emitter<EnergyRentalState> emit,
  ) async {
    _send = event;
    _wallet = _appStore.wallet!;
    _stopTimers();

    if (_isNormalFeeChosen) {
      emit(const EnergyRentalInactive());
      return;
    }

    final canPayNormalFee = event.shortage.normalFee <= _trxBalance;
    if (!canPayNormalFee || _rentalService.getRental(_wallet) != null) {
      emit(const EnergyRentalCheckingPrice());
    }

    final paidRental = await _findPendingRental(event);
    if (!_isCurrent(event)) {
      return;
    }

    if (paidRental != null) {
      emit(EnergyRentalWaiting(paidRental, isLate: paidRental.isLate));
      _startProgressTimer(isLate: paidRental.isLate);
      return;
    }

    Money? price;
    try {
      price = await _rentalService.getPrice(event.shortage.missingEnergy);
    } catch (e) {
      printV("Failed to get the energy price: $e");
    }
    if (!_isCurrent(event)) {
      return;
    }

    final rentFee = price == null ? null : _rentFee(price, event.shortage);
    if (price == null || rentFee == null) {
      emit(const EnergyRentalInactive());
      return;
    }

    _acceptedPrice = price;
    emit(
      EnergyRentalOffered(
        rentFee: rentFee,
        normalFee: event.shortage.normalFee,
        canPayNormalFee: canPayNormalFee,
        isRentSelected: !canPayNormalFee,
      ),
    );
  }

  void _onEnergyCovered(EnergyCovered event, Emitter<EnergyRentalState> emit) {
    if (state is! EnergyRentalInactive) {
      return;
    }

    _wallet = _appStore.wallet!;
    final rental = _rentalService.getRental(_wallet);
    if (rental == null || rental.hasEnded) {
      return;
    }

    emit(EnergyRentalReady(rental));
    _startProgressTimer();
  }

  void _onFeeOptionSelected(FeeOptionSelected event, Emitter<EnergyRentalState> emit) {
    final current = state;
    if (current is! EnergyRentalOffered || current.isCreatingOrder) {
      return;
    }

    emit(current.copyWith(isRentSelected: event.isRentSelected));
  }

  Future<void> _onRentRequested(RentRequested event, Emitter<EnergyRentalState> emit) async {
    final send = _send;
    final current = state;
    if (send == null) {
      return;
    }

    if (current is EnergyRentalOffered && !current.isCreatingOrder) {
      emit(current.copyWith(isCreatingOrder: true));
    } else if (current is EnergyRentalPriceChanged && !current.isCreatingOrder) {
      emit(current.copyWith(isCreatingOrder: true));
    } else {
      return;
    }

    await _createOrder(send, emit);
  }

  Future<void> _createOrder(EnergyShortageFound send, Emitter<EnergyRentalState> emit) async {
    try {
      final order = await _rentalService.createOrder(_wallet, send.shortage.missingEnergy);
      if (!_isCurrent(send)) {
        return;
      }

      if (order.price > _acceptedPrice!) {
        _showNewPrice(send, order.price, emit);
        return;
      }

      final payment = await _createPayment(order);
      if (!_isCurrent(send)) {
        return;
      }

      _payment = payment;
      _paymentTimer = Timer.periodic(_progressInterval, (timer) {
        if (!order.canStillBePaid) {
          timer.cancel();
          add(const _PaymentTimeEnded());
        }
      });
      emit(
        EnergyRentalAwaitingPayment(
          order: order,
          energy: _rentalService.energyToRent(send.shortage.missingEnergy),
          networkFee: payment.fee,
        ),
      );
    } catch (e) {
      printV("Failed to create the energy order: $e");
      if (!_isCurrent(send)) {
        return;
      }
      emitPresentation(const EnergyOrderFailed());
      add(send);
    }
  }

  Future<void> _onPaymentTimeEnded(_PaymentTimeEnded event, Emitter<EnergyRentalState> emit) async {
    final send = _send;
    final current = state;
    if (send == null ||
        current is! EnergyRentalAwaitingPayment ||
        current.isPaying ||
        current.isCreatingOrder) {
      return;
    }

    _paymentTimer?.cancel();
    _payment = null;
    emit(current.copyWith(isCreatingOrder: true));
    await _createOrder(send, emit);
  }

  Future<void> _onRentPaymentConfirmed(
    RentPaymentConfirmed event,
    Emitter<EnergyRentalState> emit,
  ) async {
    final send = _send;
    final payment = _payment;
    final current = state;
    if (send == null ||
        payment == null ||
        !_isCurrent(send) ||
        current is! EnergyRentalAwaitingPayment) {
      return;
    }

    if (!current.order.canStillBePaid) {
      add(const _PaymentTimeEnded());
      return;
    }

    _paymentTimer?.cancel();
    _payment = null;
    emit(current.copyWith(isPaying: true));

    final rental = EnergyRental(
      orderId: current.order.id,
      paymentId: payment.id,
      price: current.order.price,
      requiredEnergy: send.shortage.requiredEnergy,
      paidAt: DateTime.now(),
      recipient: send.recipient,
      amount: send.amount,
      tokenContract: send.tokenContract,
    );

    final wallet = _wallet;
    await _rentalService.saveRental(wallet, rental);

    try {
      await _transactionService.commitTransaction(payment);
    } catch (e) {
      printV("Failed to pay for the energy: $e");
      if (_isCurrent(send)) {
        emitPresentation(const EnergyPaymentNotConfirmed());
      }
    }

    if (_isCurrent(send)) {
      emit(EnergyRentalWaiting(rental));
      _startProgressTimer();
    }

    await _addPaymentNote(rental, wallet);
  }

  Future<void> _onProgressChecked(_ProgressChecked event, Emitter<EnergyRentalState> emit) async {
    final current = state;

    if (current is EnergyRentalReady) {
      final hasEnergy = await _hasEnergyFor(current.rental);
      if (state == current && !hasEnergy) {
        _stopTimers();
        emit(const EnergyRentalEnded());
      }
      return;
    }

    if (current is! EnergyRentalWaiting) {
      return;
    }

    final progress = await _getProgress(current.rental);
    if (state != current) {
      return;
    }

    switch (progress) {
      case EnergyRentalProgress.ready:
        emit(EnergyRentalReady(current.rental));
      case EnergyRentalProgress.ended:
        _stopTimers();
        await _rentalService.removeRental(_wallet);
        emit(const EnergyRentalEnded());
      case EnergyRentalProgress.needsSupport:
      case EnergyRentalProgress.waiting:
        final isLate = progress == EnergyRentalProgress.needsSupport || current.rental.isLate;
        if (isLate != current.isLate) {
          emit(EnergyRentalWaiting(current.rental, isLate: isLate));
          _startProgressTimer(isLate: isLate);
        }
    }
  }

  void _onNormalFeeRequested(NormalFeeRequested event, Emitter<EnergyRentalState> emit) {
    if (state is! EnergyRentalWaiting) {
      return;
    }

    _stopTimers();
    _isNormalFeeChosen = true;
    emit(const EnergyRentalEnded());
  }

  Future<void> _onSendSheetClosed(SendSheetClosed event, Emitter<EnergyRentalState> emit) async {
    _send = null;
    _payment = null;
    _acceptedPrice = null;
    _isNormalFeeChosen = false;
    _stopTimers();
    emit(const EnergyRentalInactive());

    if (event.isTokenSent) {
      await _rentalService.removeRental(_appStore.wallet!);
    }
  }

  Future<void> _addPaymentNote(EnergyRental rental, WalletBase wallet) async {
    try {
      await _transactionNotesStore.addNote(
        rental.paymentId,
        wallet.walletAddresses.primaryAddress,
        S.current.energy_rental_note(NowNodesEnergyApi.providerName, rental.orderId),
      );
    } catch (e) {
      printV("Failed to label the energy payment: $e");
    }
  }

  void _showNewPrice(EnergyShortageFound send, Money price, Emitter<EnergyRentalState> emit) {
    final oldPrice = _acceptedPrice!;
    if (_rentFee(price, send.shortage) == null) {
      emitPresentation(const EnergyOrderFailed());
      add(send);
      return;
    }

    _acceptedPrice = price;
    emit(
      EnergyRentalPriceChanged(
        oldPrice: oldPrice,
        newPrice: price,
        normalFee: send.shortage.normalFee,
      ),
    );
  }

  Money? _rentFee(Money price, TronEnergyShortage shortage) {
    final rentFee = price + shortage.networkFeeWhenRenting;
    return rentFee < shortage.normalFee && rentFee <= _trxBalance ? rentFee : null;
  }

  Money get _trxBalance =>
      _wallet.balance[CryptoCurrency.trx]?.available ?? Money.zero(CryptoCurrency.trx);

  Future<EnergyRental?> _findPendingRental(EnergyShortageFound send) async {
    final rental = _rentalService.getRental(_wallet);
    if (rental == null) {
      return null;
    }

    final updatedRental = rental.copyWith(
      requiredEnergy: send.shortage.requiredEnergy,
      recipient: send.recipient,
      amount: send.amount,
      tokenContract: send.tokenContract,
    );
    if (await _getProgress(updatedRental) == EnergyRentalProgress.ended) {
      await _rentalService.removeRental(_wallet);
      return null;
    }

    await _rentalService.saveRental(_wallet, updatedRental);
    return updatedRental;
  }

  Future<EnergyRentalProgress> _getProgress(EnergyRental rental) async {
    try {
      return await _rentalService.getProgress(_wallet, rental);
    } catch (e) {
      printV("Failed to check the energy rental: $e");
      return EnergyRentalProgress.waiting;
    }
  }

  Future<bool> _hasEnergyFor(EnergyRental rental) async {
    try {
      return await _rentalService.hasEnergyFor(_wallet, rental);
    } catch (e) {
      printV("Failed to check the rented energy: $e");
      return true;
    }
  }

  Future<PendingTransaction> _createPayment(EnergyOrder order) {
    final output = Output(_wallet, _appStore, _fiatConversionStore, () => CryptoCurrency.trx)
      ..setCryptoAmount(order.price.toString())
      ..address = order.paymentAddress;

    return _transactionService.createTransaction([
      output,
    ], coinTypeToSpendFrom: UnspentCoinType.any);
  }

  bool _isCurrent(EnergyShortageFound send) =>
      !isClosed && identical(_send, send) && identical(_wallet, _appStore.wallet);

  void _startProgressTimer({bool isLate = false}) {
    _progressTimer?.cancel();
    _progressTimer = Timer.periodic(
      isLate ? _lateProgressInterval : _progressInterval,
      (_) => add(const _ProgressChecked()),
    );
  }

  void _stopTimers() {
    _paymentTimer?.cancel();
    _progressTimer?.cancel();
  }

  @override
  Future<void> close() {
    _stopTimers();
    return super.close();
  }
}

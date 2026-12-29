import 'dart:async';

import 'package:cake_wallet/cake_pay/src/cake_pay_exceptions.dart';
import 'package:cake_wallet/order/order_provider_description.dart';
import 'package:cake_wallet/order/order.dart';
import 'package:cake_wallet/order/order_source_description.dart';
import 'package:cake_wallet/cake_pay/src/models/cake_pay_card.dart';
import 'package:cake_wallet/cake_pay/src/models/cake_pay_order.dart';
import 'package:cake_wallet/cake_pay/src/models/cake_pay_vendor.dart';
import 'package:cake_wallet/cake_pay/src/services/cake_pay_service.dart';
import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/exchange/trade_state.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/utils/feature_flag.dart';
import "package:cake_wallet/cake_pay/src/services/cake_pay_api.dart";
import 'package:cake_wallet/view_model/send/send_view_model.dart';
import 'package:cake_wallet/view_model/send/send_view_model_state.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:hive/hive.dart';
import 'package:mobx/mobx.dart';

part 'cake_pay_buy_card_view_model.g.dart';

class CakePayBuyCardViewModel = CakePayBuyCardViewModelBase with _$CakePayBuyCardViewModel;

abstract class CakePayBuyCardViewModelBase with Store {
  CakePayBuyCardViewModelBase(
      {required this.vendor,
      required CakePayService cakePayService,
      required this.sendViewModel,
      required this.orders})
      : _cakePayService = cakePayService,
        walletType = sendViewModel.walletType,
        amount = vendor.card!.denominationItems.isNotEmpty
            ? vendor.card!.denominationItems.first.value
            : 0,
        quantity = 1,
        card = vendor.card!,
        min = vendor.card!.prepaidRange.isNotEmpty
            ? vendor.card!.prepaidRange.first.minValue
            : _toDouble(vendor.card!.minValue) ?? 0,
        max = vendor.card!.prepaidRange.isNotEmpty
            ? vendor.card!.prepaidRange.first.maxValue
            : _toDouble(vendor.card!.maxValue) ?? 0 {
    selectedPaymentMethod = availableMethods.isNotEmpty ? availableMethods.first : null;
  }

  static double? _toDouble(String? value) {
    if (value == null || value.isEmpty) return null;
    return double.tryParse(value.replaceAll(',', '.'));
  }

  final CakePayVendor vendor;
  final SendViewModel sendViewModel;
  final CakePayService _cakePayService;
  final CakePayCard card;
  final WalletType walletType;
  final Box<Order> orders;

  CakePayOrder? order;
  Timer? _timer;
  DateTime? expirationTime;
  Duration? remainingTime;
  bool confirmsNoVpn = false;
  bool confirmsVoidedRefund = false;
  bool confirmsTermsAgreed = false;
  double max;
  double min;
  (String, int?) selectedDenomination = ('', null);

  String simulatedResponse = '';

  bool get isDenominationSelected =>
      card.denominationItems.isNotEmpty &&
      card.denominationItems.any((item) => item.value == amount);

  Future<bool> get isUserLogged async => await _cakePayService.isLogged();

  @observable
  double amount;

  @observable
  int quantity;

  @observable
  bool isPurchasing = false;

  @observable
  bool isSimulatingFlow = false;

  @observable
  bool isOrderExpired = false;

  @observable
  String formattedRemainingTime = '';

  @computed
  bool get isAmountSufficient =>
      (amount >= min && amount <= max) || (isDenominationSelected && quantity > 0);

  String? get amountError {
    if (isAmountSufficient) return null;
    if (amount < min) return S.current.error_text_input_below_minimum_limit;
    if (amount > max) return S.current.error_text_input_above_maximum_limit;
    return null;
  }

  @observable
  CakePayPaymentMethod? selectedPaymentMethod;

  @computed
  double get totalAmount => amount * quantity;

  @computed
  bool get isSimulating =>
      isSimulatingFlow &&
      CakePayApi.isATestServer &&
      FeatureFlag.isCakePayPurchaseSimulationEnabled;

  @computed
  List<CakePayPaymentMethod> get availableMethods {
    switch (walletType) {
      case WalletType.bitcoin:
        return [
          CakePayPaymentMethod.BTC,
          if (sendViewModel.wallet.isSoftwareWallet) CakePayPaymentMethod.BTC_LN
        ];
      case WalletType.litecoin:
        return [
          CakePayPaymentMethod.LTC,
          if (sendViewModel.isMwebEnabled) CakePayPaymentMethod.LTC_MWEB
        ];
      case WalletType.monero:
        return [CakePayPaymentMethod.XMR];
      case WalletType.zcash:
        return [CakePayPaymentMethod.ZEC];
      default:
        return const [];
    }
  }

  @action
  void chooseMethod(CakePayPaymentMethod method) {
    selectedPaymentMethod = method;
    if (walletType == WalletType.litecoin) {
      sendViewModel.setAllowMwebCoins(method == CakePayPaymentMethod.LTC_MWEB);
    }
  }

  @action
  void onQuantityChanged(int? input) => quantity = input ?? 1;

  void onPrepaidRangeChanged(PrepaidRange range) {
    min = range.minValue;
    max = range.maxValue;
    selectedDenomination = (range.minValue.toString(), int.tryParse(range.rangeId));

    if (amount < min || amount > max) {
      amount = min;
    }
  }

  @action
  void onAmountChanged(String input) {
    amount = input.isEmpty ? 0 : double.parse(input.replaceAll(',', '.'));

    if (card.prepaidRange.isNotEmpty) {
      selectedDenomination = (input.replaceAll(',', '.'), selectedDenomination.$2);
    }
  }

  @action
  Future<void> createOrder() async {
    // Test-server orders are never funded on-chain: those backends can't redeem real payments.
    if (CakePayApi.isATestServer && !isSimulating) {
      sendViewModel.state =
          FailureState("Real purchases are disabled on test servers, use the simulate button.");
      return;
    }

    if (![
      WalletType.bitcoin,
      WalletType.monero,
      WalletType.litecoin,
      WalletType.zcash,
    ].contains(walletType)) {
      sendViewModel.state =
          FailureState('Unsupported wallet type, please use Bitcoin, Monero, Litecoin or Zcash.');
    }

    final isPrepaidRangeSelected = card.prepaidRange.isNotEmpty;

    int selectedCardId = card.id;
    String selectedPrice = amount.toString();

    if (isPrepaidRangeSelected) {
      selectedCardId = selectedDenomination.$2 ?? card.id;
      selectedPrice =
          selectedDenomination.$1.isNotEmpty ? selectedDenomination.$1 : amount.toString();
    } else if (isDenominationSelected) {
      selectedCardId = selectedDenomination.$2 ?? card.id;
      selectedPrice = selectedDenomination.$1;
    }

    try {
      order = await _cakePayService.createOrder(
        cardId: selectedCardId,
        price: selectedPrice,
        quantity: quantity,
        confirmsNoVpn: confirmsNoVpn,
        confirmsVoidedRefund: confirmsVoidedRefund,
        confirmsTermsAgreed: confirmsTermsAgreed,
      );
      final paymentData = CakePayOrder.getPaymentDataFor(
          method: selectedPaymentMethod,
          order: order); // TODO should hande other currencies if added
      if (paymentData == null || order == null)
        throw CakePayNoDataException('Payment data or order is not available.');

      // A simulated payment must not build a real transaction, so it works with an empty wallet.
      if (!isSimulating) {
        await confirmSending(paymentData);
      }

      expirationTime = order!.paymentData.expirationTime;

      final orderRecord = Order(
          id: order!.orderId,
          state: TradeState.deserialize(raw: order!.status),
          transferId: order!.externalId ?? '',
          from: CakePayOrder.getCurrencyCodeFromPaymentMethod(selectedPaymentMethod!),
          to: order!.fiatCurrencyCode,
          createdAt: DateTime.now(),
          amount: paymentData.amount,
          receiveAmount: order!.totalReceiveAmount,
          quantity: order!.quantity.toString(),
          receiveAddress: paymentData.address,
          source: OrderSourceDescription.order,
          giftCardProvider: OrderProviderDescription.cakePay,
          walletId: sendViewModel.wallet.id,
          accountIndex: sendViewModel.wallet.currentAccountIndex,
      );
      orders.add(orderRecord);

      if (isSimulating) {
        sendViewModel.state = IsExecutingState();
        await simulatePayment();
        return;
      }

      updateRemainingTime();
      _startExpirationTimer();
    } on CakePayUnauthorizedException {
      rethrow;
    } catch (e) {
      sendViewModel.state = FailureState(
          sendViewModel.translateErrorMessage(e, walletType, sendViewModel.wallet.currency));
    }
  }

  @action
  Future<void> confirmSending(CryptoPaymentData paymentData) async {
    try {
      sendViewModel.clearOutputs();
      final output = sendViewModel.outputs.first;
      output.address = paymentData.address;
      output.setCryptoAmount(paymentData.price);

      await sendViewModel.createTransaction();
    } catch (e) {
      throw e;
    }
  }

  @action
  Future<void> simulatePayment() async {
    if (order == null) {
      throw CakePayNoDataException('Order is not created yet.');
    }

    try {
      simulatedResponse = await _cakePayService.simulatePayment(orderId: order!.orderId);
      sendViewModel.state = TransactionCommitted();
    } catch (e) {
      isSimulatingFlow = false;
      sendViewModel.state = FailureState(
          sendViewModel.translateErrorMessage(e, walletType, sendViewModel.wallet.currency));
    }
  }

  @action
  void updateRemainingTime() {
    if (expirationTime == null) {
      formattedRemainingTime = '';
      return;
    }

    remainingTime = expirationTime!.difference(DateTime.now());

    isOrderExpired = remainingTime!.isNegative;

    if (isOrderExpired) {
      disposeExpirationTimer();
      sendViewModel.state = FailureState('Order has expired.');
    } else {
      formattedRemainingTime = formatDuration(remainingTime!);
    }
  }

  void _startExpirationTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(seconds: 1), (_) {
      updateRemainingTime();
    });
  }

  String formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  void disposeExpirationTimer() {
    _timer?.cancel();
    remainingTime = null;
    formattedRemainingTime = '';
    expirationTime = null;
  }

  void dispose() {
    disposeExpirationTimer();
  }
}

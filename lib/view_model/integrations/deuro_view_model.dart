import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/core/utilities.dart';
import 'package:cake_wallet/entities/calculate_fiat_amount.dart';
import 'package:cake_wallet/entities/fiat_currency.dart';
import 'package:cake_wallet/evm/evm.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/store/dashboard/fiat_conversion_store.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cake_wallet/view_model/dashboard/balance_view_model.dart';
import 'package:cake_wallet/view_model/hardware_wallet/hardware_wallet_view_model.dart';
import 'package:cake_wallet/view_model/send/send_view_model_state.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/parse_fixed.dart';
import 'package:cw_core/pending_transaction.dart';
import 'package:cw_core/wallet_base.dart';
import 'package:mobx/mobx.dart';

part 'deuro_view_model.g.dart';

class DeuroException extends CakeException {
  const DeuroException(super.message);
}

class DEuroViewModel = DEuroViewModelBase with _$DEuroViewModel;

abstract class DEuroViewModelBase with Store {
  final AppStore _appStore;

  static Money get MIN_ACCRUED_INTEREST =>
      Money(BigInt.parse("1000000000000"), CryptoCurrency.deuro);

  static Money get ZERO => Money.zero(CryptoCurrency.deuro);

  DEuroViewModelBase(
      this._appStore, this.balanceViewModel, this._settingsStore, this._fiatConversationStore,
      [this.hardwareWalletViewModel]) {
    reloadInterestRate();
    reloadSavingsUserData();
  }

  final BalanceViewModel balanceViewModel;
  final HardwareWalletViewModel? hardwareWalletViewModel;
  final SettingsStore _settingsStore;
  final FiatConversionStore _fiatConversationStore;

  WalletBase get wallet => this._appStore.wallet!;

  @computed
  bool get isFiatDisabled => balanceViewModel.isFiatDisabled;

  @computed
  bool get isFistTime => _settingsStore.shouldShowDEuroDisclaimer;

  @action
  void acceptDisclaimer() => _settingsStore.shouldShowDEuroDisclaimer = false;

  FiatCurrency get fiat => _settingsStore.fiatCurrency;

  @computed
  String get pendingTransactionFiatAmountFormatted {
    final amount = transaction == null ? "0.00" : _getDEuroFiatAmount(transaction!.amount);
    return isFiatDisabled ? "" : fiat.formatFor(amount, isoCode: _settingsStore.showFiatIsoCode);
  }

  @computed
  String get pendingTransactionFeeFiatAmountFormatted {
    var amount = "0.00";
    try {
      if (transaction != null) {
        final feeCurrency = CryptoCurrency.eth;
        amount = calculateFiatAmount(
          price: _fiatConversationStore.prices[feeCurrency]!,
          cryptoAmount: transaction!.feeFormattedValue,
        );
      }
    } catch (_) {}
    return isFiatDisabled ? "" : fiat.formatFor(amount, isoCode: _settingsStore.showFiatIsoCode);
  }

  @computed
  Money get accountBalance {
    final dEuroKey = balanceViewModel.balances.keys
        .firstWhereOrNull((e) => e.title == CryptoCurrency.deuro.title);
    if (dEuroKey == null) return ZERO;
    return wallet.balance[dEuroKey]?.available ?? ZERO;
  }

  @observable
  Money savingsBalance = ZERO;

  @computed
  String get fiatSavingsBalanceFormated => _getDEuroFiatAmount(savingsBalance);

  @observable
  Money? savingsBalanceV1 = null;

  @computed
  String get fiatSavingsBalanceV1Formated => _getDEuroFiatAmount(savingsBalanceV1);

  @observable
  ExecutionState state = InitialExecutionState();

  @observable
  String interestRateFormated = "0";

  @observable
  Money accruedInterest = ZERO;

  @computed
  String get accruedInterestFormated => accruedInterest.toStringWithPrecision(fractionalDigits: 6);

  @computed
  String get fiatAccruedInterestFormated => _getDEuroFiatAmount(accruedInterest);

  @computed
  String get accruedInterestFiatAmountFormatted => isFiatDisabled
      ? ""
      : fiat.formatFor(fiatAccruedInterestFormated, isoCode: _settingsStore.showFiatIsoCode);

  @observable
  BigInt approvedTokens = BigInt.zero;

  @computed
  bool get isEnabled => approvedTokens > BigInt.zero;

  @computed
  bool get isSavingsActionsEnabled => isEnabled && accruedInterest >= MIN_ACCRUED_INTEREST;

  @observable
  bool isLoading = true;

  @observable
  DEuroActionType actionType = DEuroActionType.none;

  @observable
  PendingTransaction? transaction = null;

  @observable
  PendingTransaction? approvalTransaction = null;

  @action
  Future<void> reloadSavingsUserData() async {
    approvedTokens = await evm!.getDEuroSavingsApproved(_appStore.wallet!) ?? BigInt.zero;
    savingsBalance = await evm!.getDEuroSavingsBalance(_appStore.wallet!) ?? ZERO;
    accruedInterest = await evm!.getDEuroAccruedInterest(_appStore.wallet!) ?? ZERO;

    final v1Balance = await evm!.getDEuroSavingsV1Balance(_appStore.wallet!) ?? ZERO;
    savingsBalanceV1 = v1Balance.isZero ? null : v1Balance;

    isLoading = false;
  }

  @action
  Future<void> reloadInterestRate() async {
    final interestRateRaw = await evm!.getDEuroInterestRate(_appStore.wallet!) ?? BigInt.zero;

    interestRateFormated = (interestRateRaw / BigInt.from(10000)).toString();
  }

  @action
  Future<void> prepareApproval() async {
    final ethBalance = balanceViewModel.balances[CryptoCurrency.eth]?.availableBalance ?? "0";
    if ((double.tryParse(ethBalance) ?? 0) == 0) {
      state = NoEtherState();
      return;
    }
    try {
      state = TransactionCommitting();
      final priority = _appStore.settingsStore.getPriority(wallet.type, chainId: wallet.chainId)!;
      final approval = await evm!.enableDEuroSaving(_appStore.wallet!, priority);
      if (approval == null) throw DeuroException("DEuro saving not available");

      approvalTransaction = approval;
      state = InitialExecutionState();
    } catch (e) {
      state = FailureState(e.toString());
    }
  }

  @action
  Future<void> prepareSavingsEdit(String amountRaw, bool isAdding) async {
    try {
      state = TransactionCommitting();

      if (amountRaw.isEmpty || amountRaw.trim().isEmpty) {
        throw ArgumentError("Invalid amount: amount cannot be empty");
      }

      final amount = tryParseFixed(amountRaw, 18);

      if (amount == BigInt.zero || amount == null) {
        throw ArgumentError("Invalid amount: amount cannot be zero");
      }

      final priority = _appStore.settingsStore.getPriority(wallet.type, chainId: wallet.chainId)!;
      actionType = isAdding ? DEuroActionType.deposit : DEuroActionType.withdraw;
      final tx = await (isAdding
          ? evm!.addDEuroSaving(_appStore.wallet!, amount, priority)
          : evm!.removeDEuroSaving(_appStore.wallet!, amount, priority));
      if (tx == null) throw DeuroException("DEuro saving not available");

      transaction = tx;
      state = InitialExecutionState();
    } catch (e) {
      state = FailureState(e.toString());
    }
  }

  @action
  Future<void> prepareSavingsV1Withdraw() async {
    try {
      state = TransactionCommitting();
      actionType = DEuroActionType.withdraw;
      final priority = _appStore.settingsStore.getPriority(wallet.type, chainId: wallet.chainId)!;
      final tx = await evm!.withdrawDEuroSavingV1(_appStore.wallet!, priority);
      if (tx == null) throw DeuroException("DEuro saving not available");

      transaction = tx;
      state = InitialExecutionState();
    } catch (e) {
      state = FailureState(e.toString());
    }
  }

  Future<void> prepareCollectInterest() async {
    if (accruedInterest < MIN_ACCRUED_INTEREST) {
      state = FailureState("Accrued interest is below minimum threshold");
      return;
    }

    final formatted = accruedInterestFormated;
    if (formatted.isEmpty || formatted == "0.000000") {
      state = FailureState("Invalid accrued interest amount");
      return;
    }

    await prepareSavingsEdit(formatted, false);
  }

  Future<void> prepareReinvestInterest() async {
    try {
      state = TransactionCommitting();
      actionType = DEuroActionType.reinvest;
      final priority = _appStore.settingsStore.getPriority(wallet.type, chainId: wallet.chainId)!;
      final tx = await evm!.reinvestDEuroInterest(_appStore.wallet!, priority);
      if (tx == null) throw DeuroException("DEuro saving not available");

      transaction = tx;
      state = InitialExecutionState();
    } catch (e) {
      state = FailureState(e.toString());
    }
  }

  @action
  Future<void> commitTransaction() async {
    if (transaction != null) {
      try {
        state = TransactionCommitting();
        await transaction!.commit();
        transaction = null;
        actionType = DEuroActionType.none;
        reloadSavingsUserData();
        state = TransactionCommitted();
      } catch (e) {
        state = FailureState(e.toString());
      }
    }
  }

  @action
  Future<void> commitApprovalTransaction() async {
    if (approvalTransaction != null) {
      try {
        state = TransactionCommitting();
        await approvalTransaction!.commit();
        approvalTransaction = null;
        reloadSavingsUserData();
        state = TransactionCommitted();
      } catch (e) {
        state = FailureState(e.toString());
      }
    }
  }

  @action
  void dismissTransaction() {
    transaction = null;
    approvalTransaction = null;
    actionType = DEuroActionType.none;
    state = InitialExecutionState();
  }

  String _getDEuroFiatAmount(Money? amount) {
    if (amount == null) return "0.00";

    try {
      var dEuro = CryptoCurrency.deuro;
      final keys = _fiatConversationStore.prices.keys.toList();
      for (final key in keys) {
        if (key.title == "DEURO") dEuro = key;
      }
      return calculateFiatAmount(
        price: _fiatConversationStore.prices[dEuro]!,
        cryptoAmount: amount.toStringWithPrecision(fractionalDigits: 6),
      );
    } catch (_) {
      return "0.00";
    }
  }
}

class NoEtherState extends ExecutionState {}

enum DEuroActionType { deposit, withdraw, reinvest, none }

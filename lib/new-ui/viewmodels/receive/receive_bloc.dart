import "dart:async";

import "package:bloc/bloc.dart";
import "package:bloc_concurrency/bloc_concurrency.dart";
import "package:bloc_presentation/bloc_presentation.dart";
import "package:cake_wallet/core/address_service.dart";
import "package:cake_wallet/core/fiat_rate_service.dart";
import "package:cake_wallet/entities/auto_generate_subaddress_status.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/reactions/wallet_utils.dart" as wallet_utils;
import "package:cake_wallet/utils/qr_util.dart";
import "package:cw_core/address_entry.dart";
import "package:cw_core/address_generation_wallet.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency.dart";
import "package:cw_core/payment_uris.dart";
import "package:cw_core/receive_page_option.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:cw_core/wallet_base.dart";
import "package:cw_core/wallet_type.dart";
import "package:equatable/equatable.dart";
import "package:flutter/foundation.dart";

part "receive_event.dart";
part "receive_presentation.dart";
part "receive_state.dart";

class ReceiveBloc extends Bloc<ReceiveEvent, ReceiveState>
    with BlocPresentationMixin<ReceiveState, ReceivePresentation> {
  ReceiveBloc({
    required this.wallet,
    required this.addressService,
    required this.fiatRateService,
    CryptoCurrency? initialToken,
    ReceivePageOption? initialAddressType,
  }) : _initialToken = initialToken,
       _initialAddressType = initialAddressType,
       super(const ReceiveLoading()) {
    on<Init>(_init, transformer: restartable());
    on<AmountChanged>(_onAmountChanged, transformer: restartable());
    on<InputCurrencySelected>(_onInputCurrencySelected, transformer: restartable());
    on<TokenSelected>(_onTokenSelected, transformer: sequential());
    on<AddressTypeSelected>(_onAddressTypeSelected, transformer: sequential());
    on<AddressRotated>(_onAddressRotated, transformer: droppable());
    on<LabelSubmitted>(_onLabelSubmitted, transformer: sequential());
    on<InfoboxDismissed>(_onInfoboxDismissed, transformer: droppable());
    on<AddressesPageClosed>(_onAddressesPageClosed, transformer: sequential());
    on<_FiatRateChanged>(_onFiatRateChanged, transformer: sequential());
    on<_PayjoinEndpointChanged>(_onPayjoinEndpointChanged, transformer: sequential());
    on<_AddressChanged>(_onAddressChanged, transformer: sequential());
  }

  final WalletBase wallet;
  final AddressService addressService;
  final FiatRateService fiatRateService;
  final CryptoCurrency? _initialToken;
  final ReceivePageOption? _initialAddressType;

  static const _invoiceTimeout = Duration(seconds: 30);

  StreamSubscription<FiatCurrency>? _rateSub;
  StreamSubscription<void>? _payjoinSub;
  StreamSubscription<void>? _addressSub;

  AutoGenerateSubaddressStatus get autoGenerateSubaddressStatus =>
      addressService.autoGenerateSubaddressStatus;

  List<ReceivePageOption> get addressTypeOptions => wallet.addressTypeOptions;

  List<CryptoCurrency> get receivableTokens =>
      wallet.balance.keys.whereType<CryptoCurrency>().toList();

  bool get hasTokens => wallet_utils.hasTokens(wallet.type);

  bool get canGenerateAddresses => wallet is AddressGenerationWallet;

  bool autoGeneratesAddresses(ReceivePageOption type) =>
      wallet.walletAddresses.autoGeneratesAddresses(type);

  bool isNextAddressPastGap(ReceivePageOption type) =>
      (wallet as AddressGenerationWallet).isNextAddressPastGap(type);

  WalletType get walletType => wallet.type;

  CryptoCurrency get walletCurrency => wallet.currency;

  CryptoCurrency? selectedToken(ReceiveLoaded state) =>
      state.cryptoCurrency == walletCurrency ? null : state.cryptoCurrency;

  String qrEmbeddedIcon(ReceiveLoaded state) {
    final token = selectedToken(state);
    if (token != null && token != CryptoCurrency.btcln) {
      return token.iconPath ?? getQrImage(walletType);
    }
    if (state.isLightning) {
      return "assets/images/btc_chain_qr_lightning.svg";
    }
    return getQrImage(walletType);
  }

  @override
  Future<void> close() async {
    await _rateSub?.cancel();
    await _payjoinSub?.cancel();
    await _addressSub?.cancel();
    return super.close();
  }

  void _init(Init event, Emitter<ReceiveState> emit) {
    emit(const ReceiveLoading());

    try {
      if (wallet.isEnabledAutoGenerateSubaddress) {
        final latestAddress = wallet.walletAddresses.latestAddress;
        if (latestAddress.isNotEmpty) {
          wallet.walletAddresses.address = latestAddress;
        }
      }

      final requested = _initialAddressType;
      final isRequestedOffered = requested != null && addressTypeOptions.contains(requested);
      final type = isRequestedOffered ? requested : wallet.walletAddresses.defaultAddressType;
      final groups = wallet.walletAddresses.addressListFor(type);
      final uri = wallet.walletAddresses.paymentUriFor(type, "", token: _initialToken);

      emit(
        ReceiveLoaded(
          addressType: type,
          addressEntry: _currentAddressEntry(type, groups),
          hasAddressList: groups.isNotEmpty,
          hasAddressRotation: _hasAddressRotation(type, groups),
          cryptoCurrency: _currencyFor(uri, _initialToken ?? walletCurrency),
          fiatCurrency: null,
          requestedAmount: null,
          requestedFiat: null,
          fiatEquivalent: null,
          lightningMemo: "",
          isInfoboxDismissed: wallet.walletInfo.receiveInfoboxDismissed,
          isFetchingInvoice: false,
          isSwitchingCurrency: false,
          isRotatingAddress: false,
          paymentUri: uri,
        ),
      );

      _rateSub ??= fiatRateService.rateChanges.listen((fiat) => add(_FiatRateChanged(fiat)));
      _payjoinSub ??= addressService
          .payjoinEndpointChanges(wallet)
          .listen((_) => add(const _PayjoinEndpointChanged()));
      _watchAddress(type);
      unawaited(addressService.ensurePayjoinSession(wallet, type));

      if (requested != null && !isRequestedOffered) {
        emitPresentation(ReceiveAddressTypeUnavailable(requested: requested, shown: type));
      }
    } catch (e) {
      printV("ReceiveBloc _init failed: $e");
      emit(const ReceiveFailure());
    }
  }

  Future<void> _onAmountChanged(AmountChanged event, Emitter<ReceiveState> emit) async {
    final initial = state;
    if (initial is! ReceiveLoaded) {
      return;
    }

    final amount = event.amount;
    Money? requestedAmount = amount;
    Money? requestedFiat;
    Money? fiatEquivalent;

    if (amount case Money(currency: final FiatCurrency fiat)) {
      if (amount == initial.fiatEquivalent && initial.requestedAmount != null) {
        requestedAmount = initial.requestedAmount;
        requestedFiat = initial.requestedFiat;
      } else {
        await fiatRateService.ensureRateFor(initial.cryptoCurrency, fiat);
        final current = state;
        if (emit.isDone ||
            current is! ReceiveLoaded ||
            current.cryptoCurrency != initial.cryptoCurrency) {
          return;
        }
        requestedAmount = fiatRateService.convert(amount, initial.cryptoCurrency);
        requestedFiat = amount;
      }
      if (requestedAmount == null) {
        if (state case final ReceiveLoaded loaded) {
          emit(
            _withCurrentAddress(
              loaded.copyWith(
                requestedAmount: () => null,
                requestedFiat: () => null,
                fiatEquivalent: () => null,
                isFetchingInvoice: false,
              ),
            ),
          );
          emitPresentation(const ReceiveFiatRateUnavailable());
        }
        return;
      }
      fiatEquivalent = amount;
    } else if (amount != null) {
      fiatEquivalent = fiatRateService.convert(amount, fiatRateService.currentFiat);
    }

    if (state case final ReceiveLoaded loaded when loaded.isLightning) {
      emit(
        loaded.copyWith(
          requestedAmount: () => requestedAmount,
          requestedFiat: () => requestedFiat,
          fiatEquivalent: () => fiatEquivalent,
          lightningMemo: event.memo.trim(),
          isFetchingInvoice: true,
        ),
      );

      await _fetchLightningInvoice(emit, amount: requestedAmount);
    } else if (state case final ReceiveLoaded loaded) {
      emit(
        _withCurrentAddress(
          loaded.copyWith(
            requestedAmount: () => requestedAmount,
            requestedFiat: () => requestedFiat,
            fiatEquivalent: () => fiatEquivalent,
          ),
        ),
      );
    }
  }

  Future<void> _onInputCurrencySelected(
    InputCurrencySelected event,
    Emitter<ReceiveState> emit,
  ) async {
    final initial = state;
    if (initial is! ReceiveLoaded) {
      return;
    }

    final fiat = switch (event.currency) {
      final FiatCurrency selected => selected,
      _ => null,
    };
    final displayFiat = fiat ?? fiatRateService.currentFiat;

    if (fiat != null &&
        initial.requestedAmount != null &&
        initial.requestedFiat?.currency != fiat) {
      emit(initial.copyWith(isSwitchingCurrency: true));
      await fiatRateService.ensureRateFor(initial.cryptoCurrency, fiat);
      if (emit.isDone) {
        return;
      }
    }

    if (state case final ReceiveLoaded loaded) {
      final requestedAmount = loaded.requestedAmount;
      final requestedFiat = loaded.requestedFiat;
      final fiatEquivalent = requestedFiat?.currency == displayFiat
          ? requestedFiat
          : requestedAmount == null
          ? null
          : fiatRateService.convert(requestedAmount, displayFiat);
      if (fiat != null && requestedAmount != null && fiatEquivalent == null) {
        emit(loaded.copyWith(isSwitchingCurrency: false));
        emitPresentation(const ReceiveFiatRateUnavailable());
        return;
      }

      emit(
        loaded.copyWith(
          fiatCurrency: () => fiat,
          fiatEquivalent: () => fiatEquivalent,
          isSwitchingCurrency: false,
        ),
      );
    }
  }

  void _onTokenSelected(TokenSelected event, Emitter<ReceiveState> emit) {
    final loaded = state;
    if (loaded is! ReceiveLoaded) {
      return;
    }

    final crypto = event.token ?? walletCurrency;
    if (crypto != walletCurrency && !receivableTokens.contains(crypto)) {
      return;
    }

    emit(
      _withCurrentAddress(
        loaded.copyWith(
          cryptoCurrency: crypto,
          requestedAmount: () => null,
          requestedFiat: () => null,
          fiatEquivalent: () => null,
        ),
      ),
    );

    if (loaded.fiatCurrency != null) {
      unawaited(fiatRateService.ensureRateFor(crypto, loaded.fiatCurrency!));
    }
  }

  Future<void> _onAddressTypeSelected(AddressTypeSelected event, Emitter<ReceiveState> emit) async {
    final loaded = state;
    if (loaded is! ReceiveLoaded) {
      return;
    }

    final type = event.option;
    Money? invoiceAmountToFetch;
    try {
      final groups = wallet.walletAddresses.addressListFor(type);
      final newUri = wallet.walletAddresses.paymentUriFor(
        type,
        _rawAmount(loaded.requestedAmount),
        token: selectedToken(loaded),
      );
      final isLightningNow = newUri is LightningPaymentRequest;
      final nextCrypto = _currencyFor(newUri, loaded.cryptoCurrency);

      final requestedAmount = loaded.requestedAmount;
      final amountInNextCrypto = requestedAmount != null && nextCrypto != loaded.cryptoCurrency
          ? Money(requestedAmount.amount, nextCrypto)
          : requestedAmount;

      if (isLightningNow && amountInNextCrypto != null) {
        invoiceAmountToFetch = amountInNextCrypto;
      }

      emit(
        loaded.copyWith(
          addressType: type,
          addressEntry: _currentAddressEntry(type, groups),
          hasAddressList: groups.isNotEmpty,
          hasAddressRotation: _hasAddressRotation(type, groups),
          paymentUri: newUri,
          cryptoCurrency: nextCrypto,
          requestedAmount: () => amountInNextCrypto,
          isFetchingInvoice: invoiceAmountToFetch != null,
        ),
      );
      _watchAddress(type);
    } catch (e) {
      printV("ReceiveBloc address type change failed: $e");
      emitPresentation(const ReceiveAddressTypeChangeFailed());
      return;
    }

    unawaited(addressService.ensurePayjoinSession(wallet, type));

    if (invoiceAmountToFetch != null) {
      await _fetchLightningInvoice(emit, amount: invoiceAmountToFetch);
    }
  }

  Future<void> _onAddressRotated(AddressRotated event, Emitter<ReceiveState> emit) async {
    final initial = state;
    if (initial is! ReceiveLoaded) {
      return;
    }

    emit(initial.copyWith(isRotatingAddress: true));

    try {
      await (wallet as AddressGenerationWallet).generateNewAddress(
        initial.addressType,
        setAsActive: true,
      );
    } catch (e) {
      printV("ReceiveBloc rotate failed: $e");
      if (emit.isDone) {
        return;
      }
      if (state case final ReceiveLoaded loaded) {
        emit(loaded.copyWith(isRotatingAddress: false));
        emitPresentation(const ReceiveAddressRotationFailed());
      }
      return;
    }

    if (emit.isDone) {
      return;
    }
    if (state case final ReceiveLoaded loaded) {
      emit(_withCurrentAddress(loaded).copyWith(isRotatingAddress: false));
    }
  }

  Future<void> _onLabelSubmitted(LabelSubmitted event, Emitter<ReceiveState> emit) async {
    final initial = state;
    if (initial is! ReceiveLoaded) {
      return;
    }

    try {
      await (wallet as AddressGenerationWallet).setAddressLabel(event.entry, event.label);
    } catch (e) {
      printV("ReceiveBloc setLabel failed: $e");
      if (!emit.isDone) {
        emitPresentation(const ReceiveLabelUpdateFailed());
      }
      return;
    }
    if (emit.isDone) {
      return;
    }
    if (state case final ReceiveLoaded loaded) {
      emit(_withCurrentAddress(loaded));
    }
  }

  Future<void> _onInfoboxDismissed(InfoboxDismissed event, Emitter<ReceiveState> emit) async {
    final initial = state;
    if (initial is! ReceiveLoaded || initial.isInfoboxDismissed) {
      return;
    }

    final walletInfo = wallet.walletInfo;
    walletInfo.receiveInfoboxDismissed = true;
    try {
      await walletInfo.save();
    } catch (e) {
      printV("ReceiveBloc failed to save receiveInfoboxDismissed: $e");
    }
    if (emit.isDone) {
      return;
    }
    if (state case final ReceiveLoaded loaded) {
      emit(loaded.copyWith(isInfoboxDismissed: true));
    }
  }

  void _onAddressesPageClosed(AddressesPageClosed event, Emitter<ReceiveState> emit) {
    if (state case final ReceiveLoaded loaded) {
      emit(_withCurrentAddress(loaded));
    }
  }

  Future<void> _onFiatRateChanged(_FiatRateChanged event, Emitter<ReceiveState> emit) async {
    final initial = state;
    if (initial is! ReceiveLoaded) {
      return;
    }

    final requestedAmount = initial.requestedAmount;
    if (requestedAmount == null) {
      return;
    }

    final requestedFiat = initial.requestedFiat;
    final pinnedFiat = requestedFiat?.currency;
    if (requestedFiat == null || pinnedFiat is! FiatCurrency) {
      final displayFiat = initial.fiatCurrency;
      if (displayFiat != null) {
        unawaited(fiatRateService.ensureRateFor(initial.cryptoCurrency, displayFiat));
      }
      final fiatEquivalent = fiatRateService.convert(requestedAmount, displayFiat ?? event.fiat);
      if (fiatEquivalent != null) {
        emit(initial.copyWith(fiatEquivalent: () => fiatEquivalent));
      }
      return;
    }

    if (initial.isLightning) {
      return;
    }

    await fiatRateService.ensureRateFor(initial.cryptoCurrency, pinnedFiat);
    if (emit.isDone) {
      return;
    }

    if (state case final ReceiveLoaded loaded
        when loaded.requestedFiat == requestedFiat &&
            loaded.cryptoCurrency == initial.cryptoCurrency &&
            !loaded.isLightning) {
      final newCrypto = fiatRateService.convert(requestedFiat, loaded.cryptoCurrency);
      if (newCrypto == null) {
        return;
      }

      final displayFiat = loaded.fiatCurrency ?? fiatRateService.currentFiat;
      final fiatEquivalent = displayFiat == pinnedFiat
          ? requestedFiat
          : fiatRateService.convert(newCrypto, displayFiat);
      emit(
        _withCurrentAddress(
          loaded.copyWith(
            requestedAmount: () => newCrypto,
            fiatEquivalent: () => fiatEquivalent,
          ),
        ),
      );
    }
  }

  void _onPayjoinEndpointChanged(_PayjoinEndpointChanged event, Emitter<ReceiveState> emit) {
    if (state case final ReceiveLoaded loaded) {
      emit(_withCurrentAddress(loaded));
    }
  }

  void _onAddressChanged(_AddressChanged event, Emitter<ReceiveState> emit) {
    if (state case final ReceiveLoaded loaded) {
      final moved = _withCurrentAddress(loaded);
      emit(moved);
      if (moved.hasAddressRotation &&
          moved.addressEntry.address != loaded.addressEntry.address) {
        wallet.walletAddresses.address = moved.addressEntry.address;
      }
      unawaited(addressService.ensurePayjoinSession(wallet, loaded.addressType));
    }
  }

  void _watchAddress(ReceivePageOption type) {
    unawaited(_addressSub?.cancel());
    _addressSub = addressService
        .addressChanges(wallet, type)
        .listen((_) => add(const _AddressChanged()));
  }

  Future<void> _fetchLightningInvoice(Emitter<ReceiveState> emit, {Money? amount}) async {
    final initial = state;
    if (initial is! ReceiveLoaded) {
      return;
    }

    bool matchesRequest(ReceiveLoaded loaded) =>
        loaded.isLightning &&
        loaded.requestedAmount == amount &&
        loaded.lightningMemo == initial.lightningMemo;

    PaymentURI? uri;
    try {
      uri = await wallet.walletAddresses
          .paymentRequestUriFor(
            initial.addressType,
            _rawAmount(amount),
            description: initial.lightningMemo,
          )
          .timeout(_invoiceTimeout);
    } catch (e) {
      printV("ReceiveBloc lightning invoice fetch failed: $e");
    }
    if (emit.isDone) {
      return;
    }

    final loaded = state;
    if (loaded is! ReceiveLoaded || !matchesRequest(loaded)) {
      return;
    }

    final hasInvoice =
        uri is LightningPaymentRequest && (amount == null || uri.bolt11Invoice != null);
    if (hasInvoice) {
      emit(loaded.copyWith(paymentUri: uri, isFetchingInvoice: false));
      return;
    }

    PaymentURI? plainUri;
    try {
      plainUri = wallet.walletAddresses.paymentUriFor(loaded.addressType, "");
    } catch (e) {
      printV("ReceiveBloc plain lightning uri rebuild failed: $e");
    }

    emit(
      loaded.copyWith(
        isFetchingInvoice: false,
        requestedAmount: () => null,
        requestedFiat: () => null,
        fiatEquivalent: () => null,
        paymentUri: plainUri,
      ),
    );
    emitPresentation(const ReceiveInvoiceFetchFailed());
  }

  String _rawAmount(Money? amount) => amount?.toStringWithPrecision() ?? "";

  ReceiveLoaded _withCurrentAddress(ReceiveLoaded loaded) => loaded.copyWith(
    addressEntry: _currentAddressEntry(
      loaded.addressType,
      wallet.walletAddresses.addressListFor(loaded.addressType),
    ),
    paymentUri: loaded.isLightning && loaded.requestedAmount != null
        ? loaded.paymentUri
        : wallet.walletAddresses.paymentUriFor(
            loaded.addressType,
            _rawAmount(loaded.requestedAmount),
            token: selectedToken(loaded),
          ),
  );

  CryptoCurrency _currencyFor(PaymentURI uri, CryptoCurrency current) {
    if (uri is LightningPaymentRequest) {
      return CryptoCurrency.btcln;
    }

    return current == CryptoCurrency.btcln ? walletCurrency : current;
  }

  bool _hasAddressRotation(ReceivePageOption type, List<AddressGroup> groups) =>
      groups.isNotEmpty && canGenerateAddresses && type.canRotateAddress;

  AddressEntry _currentAddressEntry(ReceivePageOption type, List<AddressGroup> groups) {
    final current = wallet.walletAddresses.addressFor(type);
    return groups
        .expand((group) => group.entries)
        .firstWhere(
          (entry) => entry.address == current,
          orElse: () => AddressEntry(address: current),
        );
  }
}

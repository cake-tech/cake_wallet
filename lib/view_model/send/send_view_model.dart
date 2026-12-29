import 'dart:async';

import 'package:cake_wallet/bitcoin/bitcoin.dart';
import 'package:cake_wallet/core/address_resolver/parsed_address.dart';
import 'package:cake_wallet/core/address_resolver/address_resolver_service.dart';
import "package:cake_wallet/core/address_resolver/lnurl_pay/lnurlpay_record.dart";
import 'package:cake_wallet/core/address_validator.dart';
import 'package:cake_wallet/core/amount_parsing_proxy.dart';
import 'package:cake_wallet/core/amount_validator.dart';
import 'package:cake_wallet/core/execution_state.dart';
import 'package:cake_wallet/core/open_crypto_pay/exceptions.dart';
import 'package:cake_wallet/core/open_crypto_pay/models.dart';
import 'package:cake_wallet/core/open_crypto_pay/open_cryptopay_service.dart';
import 'package:cake_wallet/core/utilities.dart';
import 'package:cake_wallet/core/validator.dart';
import 'package:cake_wallet/core/wallet_change_listener_view_model.dart';
import 'package:cake_wallet/decred/decred.dart';
import 'package:cake_wallet/entities/calculate_fiat_amount.dart';
import 'package:cake_wallet/entities/contact.dart';
import 'package:cake_wallet/entities/contact_record.dart';
import 'package:cake_wallet/entities/evm_transaction_error_fees_handler.dart';
import 'package:cake_wallet/entities/fiat_currency.dart';
import 'package:cake_wallet/entities/preferences_key.dart';
import 'package:cake_wallet/entities/template.dart';
import 'package:cake_wallet/entities/transaction_description.dart';
import 'package:cake_wallet/entities/wallet_contact.dart';
import 'package:cake_wallet/evm/evm.dart';
import 'package:cake_wallet/exchange/exchange_provider_description.dart';
import 'package:cake_wallet/exchange/provider/exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/jupiter/jupiter_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/near_intents/near_intents_exchange_provider.dart';
import 'package:cake_wallet/solana/solana.dart';
import 'package:cake_wallet/exchange/provider/swapsxyz/swapsxyz_exchange_provider.dart';
import 'package:cake_wallet/exchange/trade.dart';
import 'package:cake_wallet/exchange/trade_state.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/monero/monero.dart';
import 'package:cake_wallet/nano/nano.dart';
import 'package:cake_wallet/reactions/wallet_connect.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/store/dashboard/fiat_conversion_store.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cake_wallet/tron/tron.dart';
import 'package:cake_wallet/utils/payment_request.dart';
import 'package:cake_wallet/view_model/contact_list/contact_list_view_model.dart';
import 'package:cake_wallet/view_model/dashboard/balance_view_model.dart';
import 'package:cake_wallet/view_model/hardware_wallet/hardware_wallet_view_model.dart';
import 'package:cake_wallet/view_model/send/fees_view_model.dart';
import 'package:cake_wallet/view_model/send/output.dart';
import 'package:cake_wallet/view_model/send/send_view_model_state.dart';
import 'package:cake_wallet/wownero/wownero.dart';
import 'package:cake_wallet/zano/zano.dart';
import 'package:cake_wallet/zcash/zcash.dart';
import 'package:cw_core/amount/amount_sanitizer.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/currency_for_wallet_type.dart';
import 'package:cw_core/erc20_token.dart';
import 'package:cw_core/exceptions.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/lnurl.dart';
import 'package:cw_core/payjoin_session.dart';
import 'package:cw_core/pending_transaction.dart';
import 'package:cw_core/sync_status.dart';
import 'package:cw_core/transaction_direction.dart';
import 'package:cw_core/transaction_info.dart';
import 'package:cw_core/transaction_priority.dart';
import 'package:cw_core/coin_control/coin_control_wallet.dart';
import 'package:cw_core/coin_control/coin_selection.dart';
import 'package:cw_core/unspent_coin_type.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:cake_wallet/pivx/pivx.dart';
import 'package:mobx/mobx.dart';
import 'package:cake_wallet/utils/token_utilities.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'send_view_model.g.dart';

class SendViewModel = SendViewModelBase with _$SendViewModel;

abstract class SendViewModelBase extends WalletChangeListenerViewModel with Store {
  @override
  void onWalletChange(wallet) {
    currencies = wallet.balance.keys.toList();
    selectedCryptoCurrency =
        coinTypeToSpendFrom == UnspentCoinType.lightning ? CryptoCurrency.btcln : wallet.currency;
    hasMultipleTokens =
        isEVMWallet || [WalletType.solana, WalletType.tron, WalletType.zano].contains(wallet.type);

    for (final output in outputs) {
      output.updateWallet(wallet);
    }

    coinSelection = const AllCoinSelection();
    _normalizePivxSource();
  }

  @observable
  CoinSelection coinSelection = const AllCoinSelection();

  // PIVX sources are transparent, sapling or any. The dashboard opens Send with
  // nonMweb and a switch can carry mweb or lightning over, neither of which the
  // PIVX wallet routes. Switching away resets the PIVX-only sources to the
  // constructor default: sapling matches no Litecoin coin. Runs at
  // construction and on a switch.
  void _normalizePivxSource() {
    if (wallet.type == WalletType.pivx) {
      if (![UnspentCoinType.transparent, UnspentCoinType.sapling, UnspentCoinType.any]
          .contains(coinTypeToSpendFrom)) {
        coinTypeToSpendFrom = UnspentCoinType.transparent;
      }
    } else if (coinTypeToSpendFrom == UnspentCoinType.transparent ||
        coinTypeToSpendFrom == UnspentCoinType.sapling) {
      coinTypeToSpendFrom = UnspentCoinType.nonMweb;
    }
  }

  SendViewModelBase(
    this._appStore,
    this._fiatConversationStore,
    this._adrResService,
    this.balanceViewModel,
    this.contactListViewModel,
    this.transactionDescriptionBox,
    this.hardwareWalletViewModel,
    this.feesViewModel, {
    this.coinTypeToSpendFrom = UnspentCoinType.nonMweb,
  })  : state = InitialExecutionState(),
        currencies = _appStore.wallet!.balance.keys.toList(),
        selectedCryptoCurrency = coinTypeToSpendFrom == UnspentCoinType.lightning
            ? CryptoCurrency.btcln
            : _appStore.wallet!.currency,
        hasMultipleTokens = isEVMCompatibleChain(_appStore.wallet!.type) ||
            [WalletType.solana, WalletType.tron, WalletType.zano].contains(_appStore.wallet!.type),
        selectedChainId = _appStore.wallet!.chainId,
        outputs = ObservableList<Output>(),
        fiatFromSettings = _appStore.settingsStore.fiatCurrency,
        fiatCurrencies = FiatCurrency.all,
        super(appStore: _appStore) {
    _normalizePivxSource();

    outputs.add(Output(wallet, _appStore, _fiatConversationStore, _outputCryptoCurrencyHandler,
        coinTypeToSpendFrom: () => coinTypeToSpendFrom, coinSelection: () => coinSelection));

    // The wallet decides the pool; re-ask when the wallet, source, recipient or
    // balance moves. Registered for every wallet so a switch into PIVX is seen.
    reaction(
        (_) => [
              wallet.type,
              coinTypeToSpendFrom,
              coinSelection,
              _pivxRecipient,
              balanceViewModel.balances[CryptoCurrency.pivx]?.availableBalance,
              balanceViewModel.balances[CryptoCurrency.pivx]?.secondAvailableBalance,
              // "any" stays on coins until the shielded pass ends.
              wallet.syncStatus is SyncedSyncStatus,
            ], (_) async {
      if (wallet.type != WalletType.pivx) return;
      // A slower earlier lookup must not overwrite a newer one.
      final generation = ++_pivxSpendableGeneration;
      try {
        final value = walletTypeToCryptoCurrency(walletType).formatAmount(
            BigInt.from(await pivx!.spendableAmount(wallet, coinTypeToSpendFrom, _pivxRecipient,
                selection: coinSelection)));
        if (generation == _pivxSpendableGeneration) _pivxSpendable.value = value;
      } catch (_) {}
    }, fireImmediately: true);


    reaction((_) {
      if (isEVMCompatibleChain(wallet.type)) {
        // Access currency which depends on selectedChainId, so MobX tracks the change
        return wallet.currency;
      }
      return null;
    }, (_) async {
      // When chain changes, update currencies and selected currency
      final selectionAtChainChange = selectedCryptoCurrency;
      await Future.delayed(const Duration(milliseconds: 100));
      currencies = wallet.balance.keys.toList();
      if (selectedCryptoCurrency == selectionAtChainChange) {
        selectedCryptoCurrency = wallet.currency;
      }
    });
  }

  @observable
  ExecutionState state;

  ObservableList<Output> outputs;

  @observable
  UnspentCoinType coinTypeToSpendFrom;

  bool get showAddressBookPopup => _settingsStore.showAddressBookPopupEnabled;

  bool get isMwebEnabled => balanceViewModel.mwebEnabled;

  bool get isMwebAvailable => wallet.currency == CryptoCurrency.ltc && balanceViewModel.mwebEnabled;

  bool get isEVMWallet => isEVMCompatibleChain(walletType);

  CryptoCurrency _outputCryptoCurrencyHandler([CryptoCurrency? override]) {
    if (override != null && override != selectedCryptoCurrency) {
      runInAction(() => selectedCryptoCurrency = override);
    }

    return selectedCryptoCurrency;
  }

  @action
  void setShowAddressBookPopup(bool value) => _settingsStore.showAddressBookPopupEnabled = value;

  @action
  void addOutput() =>
      outputs.add(Output(wallet, _appStore, _fiatConversationStore, _outputCryptoCurrencyHandler,
        coinTypeToSpendFrom: () => coinTypeToSpendFrom, coinSelection: () => coinSelection));

  @action
  void removeOutput(Output output) {
    if (isBatchSending) outputs.remove(output);
  }

  Future<ParsedAddress?> resolveAddressForOutput(Output output) async {
    final query = output.address.trim();
    if (query.isEmpty) return null;

    // Check if the address is valid for the current currency (except for Zano, which can use handles as addresses)
    if (selectedCryptoCurrency != CryptoCurrency.zano) {
      final isValidAddress = AddressValidator(
        type: selectedCryptoCurrency,
        network: wallet.walletInfo.network,
      ).isValid(query);
      if (isValidAddress) return null;
    }

    final results = await _adrResService.resolve(
      query: query,
      wallet: wallet,
      currency: selectedCryptoCurrency,
    );

    return results.isEmpty ? null : results.first;
  }

  @action
  void clearOutputs() {
    outputs.clear();
    addOutput();
    payjoinUri = null;
    reusedPayjoinEndpoint = null;
  }

  @action
  void setAllowMwebCoins(bool allow) {
    if (wallet.type == WalletType.litecoin) {
      coinTypeToSpendFrom = allow ? UnspentCoinType.any : UnspentCoinType.nonMweb;
    }
  }

  @action
  void setPivxShielded(bool shielded) {
    if (wallet.type == WalletType.pivx) {
      coinTypeToSpendFrom = shielded ? UnspentCoinType.sapling : UnspentCoinType.transparent;
    }
  }

  @computed
  bool get isBatchSending => outputs.length > 1;

  bool get shouldDisplaySendALL {
    if (walletType == WalletType.solana) return false;

    // if (walletType == WalletType.ethereum && selectedCryptoCurrency == CryptoCurrency.eth)
    // return false;

    // if (walletType == WalletType.polygon && selectedCryptoCurrency == CryptoCurrency.maticpoly)
    // return false;

    return true;
  }

  @computed
  String get pendingTransactionFiatAmount {
    if (pendingTransaction == null) return '0.00';

    try {
      final selectedCurrency = selectedCryptoCurrency == CryptoCurrency.btcln
          ? CryptoCurrency.btc
          : selectedCryptoCurrency;
      var currency = _fiatConversationStore.prices.keys
          .firstWhere((k) => k.titleAndTagEqual(selectedCurrency));

      final fiat = calculateFiatAmount(
          price: _fiatConversationStore.prices[currency],
          cryptoAmount: pendingTransaction!.amountFormatted);
      return fiat;
    } catch (_) {
      return '0.00';
    }
  }

  String calculateTransactionFiatAmount(String amountValue) {
    try {
      final fiat = calculateFiatAmount(
          price: _fiatConversationStore.prices[_fiatConversationStore.prices.keys
              .firstWhere((k) => k.titleAndTagEqual(selectedCryptoCurrency))],
          cryptoAmount: amountValue);
      return fiat;
    } catch (_) {
      return '0.00';
    }
  }

  @computed
  String get pendingTransactionFeeFiatAmount {
    try {
      if (pendingTransaction != null) {
        final currency = pendingTransactionFeeCurrency(walletType);
        final fiat = calculateFiatAmount(
          price: _fiatConversationStore.prices[currency]!,
          cryptoAmount: pendingTransaction!.feeFormattedValue,
        );
        return fiat;
      } else {
        return '0.00';
      }
    } catch (_) {
      return '0.00';
    }
  }

  CryptoCurrency pendingTransactionFeeCurrency(WalletType type) {
    switch (type) {
      case WalletType.ethereum:
      case WalletType.polygon:
      case WalletType.base:
      case WalletType.arbitrum:
      case WalletType.bsc:
      case WalletType.robinhood:
      case WalletType.tron:
      case WalletType.solana:
      case WalletType.bitcoin:
        return wallet.currency;
      default:
        return selectedCryptoCurrency;
    }
  }

  FiatCurrency get fiat => _settingsStore.fiatCurrency;

  CryptoCurrency get currency =>
      selectedCryptoCurrency == CryptoCurrency.btcln ? CryptoCurrency.btcln : wallet.currency;

  String get currencySymbol => _appStore.amountParsingProxy.getCryptoSymbol(currency);

  Validator<String> amountValidator(Output output) => AmountValidator(
        currency: wallet.currency,
        amountParsingProxy: _appStore.amountParsingProxy,
        minValue: isSendToSilentPayments(output)
            ?
            //  TODO: get from server
            // bitcoin!.silentPaymentsMinAmount
            '0.00001'
            : null,
      );

  Validator<String> get allAmountValidator => AllAmountValidator();

  Validator<String> get addressValidator => AddressValidator(
        type: selectedCryptoCurrency,
        isTestnet: wallet.isTestnet,
        network: wallet.walletInfo.network,
      );

  Validator<String> get textValidator => TextValidator();

  final FiatCurrency fiatFromSettings;

  @observable
  PendingTransaction? pendingTransaction;

  // Bumped when a preparation is dismissed or replaced.
  //
  // Finished call sets pendingTransaction only if it matches this value to
  // its own value.
  int _sendPreparationId = 0;

  String? get pendingTransactionAdditionalCostNotice {
    final additionalCost = pendingTransaction?.additionalCost;

    if (additionalCost == null) {
      return null;
    }

    return S.current.recipient_account_creation_fee(
      _appStore.amountParsingProxy.asDisplayStringWithSymbol(additionalCost),
    );
  }

  final _pivxSpendable = Observable<String>('0');
  int _pivxSpendableGeneration = 0;

  String get _pivxRecipient {
    if (outputs.isEmpty) return '';
    final o = outputs.first;
    return o.isParsedAddress ? o.extractedAddress : o.address;
  }

  @computed
  String get balance {
    if (walletType == WalletType.litecoin && coinTypeToSpendFrom == UnspentCoinType.mweb) {
      return balanceViewModel.balances.values.first.secondAvailableBalance;
    } else if (walletType == WalletType.litecoin &&
        coinTypeToSpendFrom == UnspentCoinType.nonMweb) {
      return balanceViewModel.balances.values.first.availableBalance;
    } else if (isMwebAvailable && coinTypeToSpendFrom == UnspentCoinType.any) {
      return balanceViewModel.balances.values.first.combinedAvailableBalance.toStringWithPrecision(
        fractionalDigits: 8,
      );
    } else if (walletType == WalletType.pivx) {
      return _pivxSpendable.value;
    }

    // Handle case where balance might not be available yet (e.g., during chain switch)
    final balanceForCurrency = wallet.balance[selectedCryptoCurrency];
    if (balanceForCurrency == null) {
      return _appStore.amountParsingProxy.asDisplayString(Money.zero(selectedCryptoCurrency));
    }
    return _appStore.amountParsingProxy
        .asDisplayString(wallet.balance[selectedCryptoCurrency]!.available);
  }

  @computed
  Money get availableBalance {
    if (walletType == WalletType.litecoin && coinTypeToSpendFrom == UnspentCoinType.mweb) {
      final balance = wallet.balance.values.first;
      return balance.secondAvailable ?? Money.zero(balance.available.currency);
    } else if (walletType == WalletType.litecoin &&
        coinTypeToSpendFrom == UnspentCoinType.nonMweb) {
      return wallet.balance.values.first.available;
    } else if (walletType == WalletType.pivx) {
      // Same pool as `balance`: available is transparent only.
      return Money.parse(_pivxSpendable.value, CryptoCurrency.pivx);
    }

    return wallet.balance[selectedCryptoCurrency]?.available ?? Money.zero(selectedCryptoCurrency);
  }

  @action
  Future<void> applyCoinSelection(CoinSelection selection) async {
    coinSelection = selection;
    if(outputs.first.sendAll) {
      outputs.first.setSendAll(await sendingBalance);
    }
  }

  @observable
  Money? sendAllAmount;

  int _sendAllAmountRequest = 0;

  ReactionDisposer trackSendAllAmount() => reaction(
        (_) => (
          wallet,
          wallet.balance[selectedCryptoCurrency],
          selectedCryptoCurrency,
          coinTypeToSpendFrom,
          coinSelection,
          wallet.type == WalletType.pivx ? _pivxRecipient : null,
          _settingsStore.getPriority(wallet.type, chainId: wallet.chainId),
          feesViewModel.customBitcoinFeeRate,
        ),
        (_) => updateSendAllAmount(),
        fireImmediately: true,
        delay: 250,
      );

  @action
  Future<Money> updateSendAllAmount() async {
    final request = ++_sendAllAmountRequest;
    final amount = await _estimateSendAllAmount();
    if (request == _sendAllAmountRequest) {
      sendAllAmount = amount;
    }
    return amount;
  }

  Future<Money> _estimateSendAllAmount() async =>
      // pivx: the recipient picks the pool and its fee (EXM forces coins, a
      // shielded recipient spends confirmed coins only); the dummy cannot.
      wallet.type == WalletType.pivx
          ? Money.fromInt(
              await pivx!.sendAllAmount(
                  wallet, feesViewModel.transactionPriority, coinTypeToSpendFrom, _pivxRecipient,
                  selection: coinSelection, customFeeRate: feesViewModel.customBitcoinFeeRate),
              CryptoCurrency.pivx)
          : wallet is! CoinControlWallet || selectedCryptoCurrency == CryptoCurrency.btcln
          ? availableBalance
          : (wallet as CoinControlWallet).estimateSendAllAmount(
              priority: feesViewModel.transactionPriority,
              selection: coinSelection,
              coinType: coinTypeToSpendFrom,
              customFeeRate: feesViewModel.customBitcoinFeeRate,
            );

  Future<String> get sendingBalance async =>
      _appStore.amountParsingProxy.asDisplayString(await updateSendAllAmount());

  @computed
  bool get isFiatDisabled => balanceViewModel.isFiatDisabled;

  @computed
  String get pendingTransactionFiatAmountFormatted => isFiatDisabled
      ? ''
      : fiat.formatFor(pendingTransactionFiatAmount, isoCode: _settingsStore.showFiatIsoCode);

  @computed
  String get pendingTransactionFeeFiatAmountFormatted => isFiatDisabled
      ? ''
      : fiat.formatFor(pendingTransactionFeeFiatAmount, isoCode: _settingsStore.showFiatIsoCode);

  @computed
  bool get canSendWithoutSync => [...electrumWalletTypes, ...evmWalletTypes, WalletType.solana, WalletType.tron].contains(wallet.type);

  @computed
  bool get isReadyForSend =>
      // canSendWithoutSync covers PIVX transparent and "any" (routed to
      // transparent until the pass ends). An explicit shielded spend waits:
      // mid catch-up it can pick a note already spent on chain.
      !(wallet.type == WalletType.pivx &&
          coinTypeToSpendFrom == UnspentCoinType.sapling &&
          wallet.syncStatus is! SyncedSyncStatus) &&
      ((canSendWithoutSync && wallet.syncStatus is! NotConnectedSyncStatus) ||
          wallet.syncStatus is SyncedSyncStatus ||
      // If silent payments scanning, can still send payments
      (wallet.type == WalletType.bitcoin && wallet.syncStatus is SyncingSyncStatus));

  bool isSendToSilentPayments(Output output) {
    if (wallet.type != WalletType.bitcoin) return false;

    final sp = RegExp(AddressValidator.silentPaymentAddressPatternMainnet);

    final address = output.extractedAddress.isNotEmpty ? output.extractedAddress : output.address;

    return sp.hasMatch(address);
  }

  static const _lnurlCommentLimitWhenUnknown = 255;

  final _lnurlCommentLimits = ObservableMap<String, int>();

  bool get _hasLightning =>
      wallet.type == WalletType.bitcoin && wallet.isSoftwareWallet && bitcoin!.useLightning(wallet);

  String lnurlRecipient(Output output) {
    if (!_hasLightning || output != outputs.first) {
      return "";
    }

    final address = _recipientAddress(output);
    if (isLnurlInvoice(address)) {
      return address;
    }

    return output.extractedAddress.isNotEmpty ? _lnurlOfLightningAddress(address) : "";
  }

  static final _lightningAddressPattern = RegExp(r"^[a-zA-Z0-9._-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$");

  String _lnurlOfLightningAddress(String address) {
    if (!_lightningAddressPattern.hasMatch(address)) {
      return "";
    }

    try {
      return LNURL.encode(LNUrlPayRecord.wellKnownUrl(address));
    } catch (_) {
      return "";
    }
  }

  int lnurlCommentLimit(Output output) => _lnurlCommentLimits[lnurlRecipient(output)] ?? 0;

  Future<void> loadLnurlCommentLimit(String lnurl) async {
    final url = LNURL.payRequestUrl(lnurl);
    if (url == null || _lnurlCommentLimits.containsKey(lnurl)) {
      return;
    }

    _lnurlCommentLimits[lnurl] =
        await LNURL.getPayRequestCommentAllowed(url) ?? _lnurlCommentLimitWhenUnknown;
  }

  String lightningInvoiceMemo(Output output) {
    if (!_hasLightning) {
      return "";
    }

    final address = _recipientAddress(output);
    return isLightningInvoice(address) ? getBolt11Description(address) ?? "" : "";
  }

  String confirmationMemo(Output output) =>
      hasMemoFor(output) ? output.memo : lightningInvoiceMemo(output);

  String _recipientAddress(Output output) =>
      (output.extractedAddress.isNotEmpty ? output.extractedAddress : output.address).trim();

  @computed
  bool get hasCoinControl =>
      wallet is CoinControlWallet &&
      coinTypeToSpendFrom != UnspentCoinType.lightning &&
      // Coin control lists transparent UTXOs; a shielded spend uses notes.
      coinTypeToSpendFrom != UnspentCoinType.sapling;

  @computed
  bool get hasFees => feesViewModel.hasFees && coinTypeToSpendFrom != UnspentCoinType.lightning;

  @computed
  bool get isElectrumWallet => [
        WalletType.bitcoin,
        WalletType.litecoin,
        WalletType.bitcoinCash,
        WalletType.dogecoin,
        WalletType.pivx
      ].contains(wallet.type);

  @observable
  CryptoCurrency selectedCryptoCurrency;

  @computed
  String get selectedCryptoCurrencySymbol =>
      amountParsingProxy.getCryptoSymbol(selectedCryptoCurrency);

  @computed
  bool get useBaseUnits => amountParsingProxy.useSatoshi(selectedCryptoCurrency);

  List<CryptoCurrency> currencies;

  WalletType get walletType => wallet.type;

  String? get walletCurrencyName => wallet.currency.fullName?.toLowerCase() ?? wallet.currency.name;

  @computed
  FiatCurrency get fiatCurrency => _settingsStore.fiatCurrency;

  set fiatCurrency(FiatCurrency value) {
    _settingsStore.fiatCurrency = value;
  }

  List<FiatCurrency> fiatCurrencies;

  final AppStore _appStore;
  SettingsStore get _settingsStore => _appStore.settingsStore;
  final BalanceViewModel balanceViewModel;
  final ContactListViewModel contactListViewModel;
  final HardwareWalletViewModel? hardwareWalletViewModel;
  final FeesViewModel feesViewModel;
  final FiatConversionStore _fiatConversationStore;
  final AddressResolverService _adrResService;
  final Box<TransactionDescription> transactionDescriptionBox;

  @computed
  AmountParsingProxy get amountParsingProxy => _appStore.amountParsingProxy;

  bool get hasMultiRecipient =>
      wallet.type != WalletType.haven &&
      wallet.type != WalletType.solana &&
      wallet.type != WalletType.tron &&
      !isEVMCompatibleChain(wallet.type) &&
      coinTypeToSpendFrom != UnspentCoinType.lightning &&
      // Shielded builds take one recipient, and a batch can turn shielded
      // after receivers are added.
      wallet.type != WalletType.pivx;

  @computed
  String get languageCode => _appStore.settingsStore.languageCode;

  @observable
  bool hasMultipleTokens;

  @observable
  int? selectedChainId;

  @computed
  List<ContactRecord> get contactsToShow => contactListViewModel.contacts
      .where((element) => element.type == selectedCryptoCurrency)
      .toList();

  @computed
  List<WalletContact> get walletContactsToShow => contactListViewModel.walletContacts
      .where((element) => element.type == selectedCryptoCurrency)
      .toList();

  @action
  bool checkIfAddressIsAContact(String address) =>
      contactsToShow.where((element) => element.address == address).toList().isNotEmpty;

  @action
  bool checkIfWalletIsAnInternalWallet(String address) =>
      walletContactsToShow.where((element) => element.address == address).toList().isNotEmpty;

  @computed
  bool get shouldDisplayTOTP2FAForContact => _settingsStore.shouldRequireTOTP2FAForSendsToContact;

  @computed
  bool get shouldDisplayTOTP2FAForNonContact =>
      _settingsStore.shouldRequireTOTP2FAForSendsToNonContact;

  @computed
  bool get shouldDisplayTOTP2FAForSendsToInternalWallet =>
      _settingsStore.shouldRequireTOTP2FAForSendsToInternalWallets;

  @computed
  TransactionInfo? get transactionInfo {
    if (isEVMCompatibleChain(walletType)) {
      return wallet.transactionHistory.transactions[pendingTransaction?.evmTxHashFromRawHex];
    }
    if (walletType == WalletType.monero) {
      // monero tx history keys are in format txhash_amount_accountindex_addressindex
      return wallet.transactionHistory.transactions[wallet.transactionHistory.transactions.keys
          .firstWhereOrNull((item) => item.split("_").first == pendingTransaction?.id)];
    }
    if (walletType == WalletType.zcash) {
      // zcash has a txHash getter, but the pendingTransaction id contains quotation marks for whatever reason?
      final txIdNoQuotes = pendingTransaction?.id.replaceAll("\"", "");
      return wallet.transactionHistory.transactions.values
          .firstWhereOrNull((item) => item.txHash == txIdNoQuotes);
    }
    final matches = wallet.transactionHistory.transactions.values
        .where((tx) => tx.id == pendingTransaction?.id);
    return matches.firstWhereOrNull((tx) => tx.direction == TransactionDirection.outgoing) ??
        matches.firstOrNull;
  }

  //* Still open to further optimize these checks
  //* It works but can be made better
  @action
  bool checkThroughChecksToDisplayTOTP(String address) {
    final isContact = checkIfAddressIsAContact(address);
    final isInternalWallet = checkIfWalletIsAnInternalWallet(address);

    if (isContact) {
      return shouldDisplayTOTP2FAForContact;
    } else if (isInternalWallet) {
      return shouldDisplayTOTP2FAForSendsToInternalWallet;
    } else {
      return shouldDisplayTOTP2FAForNonContact;
    }
  }

  bool shouldDisplayTotp() {
    List<bool> conditionsList = [];

    for (var output in outputs) {
      final show = checkThroughChecksToDisplayTOTP(output.extractedAddress);
      conditionsList.add(show);
    }

    return conditionsList.contains(true);
  }

  final _ocpService = OpenCryptoPayService();

  @observable
  OpenCryptoPayRequest? ocpRequest;

  @action
  Future<void> dismissTransaction() async {
    _sendPreparationId++;
    _ledgerTxStateTimer?.cancel();
    _ledgerTxStateTimer = null;
    state = InitialExecutionState();
    if (ocpRequest != null) {
      clearOutputs();
      _ocpService.cancelOpenCryptoPayRequest(ocpRequest!);
      ocpRequest = null;
    }
  }

  @action
  Future<PaymentRequest?> getOpenCryptoPayRequest(String uri) async {
    try {
      final originalOCPRequest = await _ocpService.getOpenCryptoPayInvoice(uri.toString());
      final paymentUri = await _ocpService.getOpenCryptoPayAddress(
        originalOCPRequest,
        selectedCryptoCurrency,
      );

      ocpRequest = originalOCPRequest;

      clearOutputs();
      return PaymentRequest.fromUri(paymentUri);
    } on OpenCryptoPayNotSupportedException catch (e) {
      printV(e.message);
      if (walletType == WalletType.bitcoin) {
        state = InitialExecutionState();
      } else {
        state = FailureState(translateErrorMessage(e, walletType, currency));
      }
    } catch (e) {
      printV(e);
      state = FailureState(translateErrorMessage(e, walletType, currency));
    }
    return null;
  }

  @action
  Future<PendingTransaction?> createOpenCryptoPayTransaction(String uri) async {
    state = IsExecutingState();

    try {
      final originalOCPRequest = await _ocpService.getOpenCryptoPayInvoice(uri.toString());
      final paymentUri = await _ocpService.getOpenCryptoPayAddress(
        originalOCPRequest,
        selectedCryptoCurrency,
      );

      ocpRequest = originalOCPRequest;

      final paymentRequest = PaymentRequest.fromUri(paymentUri);
      clearOutputs();

      outputs.first.address = paymentRequest.address;
      outputs.first.parsedAddress = ParsedAddress(
          parsedAddressByCurrencyMap: {currency: paymentRequest.address},
          handle: ocpRequest!.receiverName);
      outputs.first.setCryptoAmount(paymentRequest.amount);
      outputs.first.note = ocpRequest!.receiverName;

      return createTransaction();
    } on OpenCryptoPayNotSupportedException catch (e) {
      printV(e.message);
      if (walletType == WalletType.bitcoin) {
        state = InitialExecutionState();
      } else {
        state = FailureState(translateErrorMessage(e, walletType, currency));
      }
    } catch (e) {
      printV(e);
      state = FailureState(translateErrorMessage(e, walletType, currency));
    }
    return null;
  }

  static bool isLightningInvoice(String txt) {
    return RegExp(AddressValidator.bolt11InvoiceMatcher, caseSensitive: false).hasMatch(txt);
  }

  static bool isNonZeroAmountLightningInvoice(String txt) {
    return RegExp(AddressValidator.bolt11InvoiceMatcher, caseSensitive: false).hasMatch(txt) &&
        !isBolt11ZeroInvoice(txt);
  }

  static bool isLnurlInvoice(String txt) {
    return RegExp(AddressValidator.lnurlMatcher, caseSensitive: false).hasMatch(txt);
  }

  Timer? _ledgerTxStateTimer;

  @action
  Future<PendingTransaction?> createTransaction() async {
    final preparationId = ++_sendPreparationId;
    _ledgerTxStateTimer?.cancel();
    _ledgerTxStateTimer = null;
    pendingTransaction = null;
    Timer? preparationTimer;

    bool replaced() {
      if (preparationId == _sendPreparationId) {
        return false;
      }
      preparationTimer?.cancel();
      return true;
    }

    try {
      if (!(state is IsExecutingState)) state = IsExecutingState();

      if (wallet.isHardwareWallet) {
        if (walletType == WalletType.monero) {
          preparationTimer = Timer.periodic(Duration(seconds: 1), (timer) {
            if (preparationId != _sendPreparationId) {
              timer.cancel();
              return;
            }
            if (monero!.getLastLedgerCommand() == "INS_CLSAG") {
              timer.cancel();
              state = IsDeviceSigningResponseState();
            }
          });
          _ledgerTxStateTimer = preparationTimer;
        } else {
          state = IsAwaitingDeviceResponseState();
        }
      }


      // Regular flow

      final isSendAll = outputs.any((output) => output.sendAll);

      if (!isSendAll) {
        final estimateTxAmount = outputs.fold<BigInt>(
            BigInt.zero, (acc, output) => acc + output.cryptoAmountMoney.amount);
        if (estimateTxAmount <= BigInt.zero) {
          throw TransactionGenerationException('Amount must be greater than 0');
        }
      }

      final prepared = await wallet.createTransaction(_credentials());
      if (replaced()) {
        return null;
      }
      pendingTransaction = prepared;




      if (wallet.type == WalletType.bitcoin) {
        final updatedOutputs = bitcoin!.updateOutputs(pendingTransaction!, outputs);

        if (outputs.length == updatedOutputs.length) {
          outputs.replaceRange(0, outputs.length, updatedOutputs);
        }
      }

      state = ExecutedSuccessfullyState();
      return pendingTransaction;
    } catch (e) {
      if (replaced()) {
        return null;
      }
      _ledgerTxStateTimer?.cancel();
      // if (e is LedgerException) {
      //   final errorCode = e.errorCode.toRadixString(16);
      //   final fallbackMsg =
      //       e.message.isNotEmpty ? e.message : "Unexpected Ledger Error Code: $errorCode";
      //   final errorMsg = ledgerViewModel!.interpretErrorCode(errorCode) ?? fallbackMsg;
      //
      //   state = FailureState(errorMsg);
      // } else {
      state = FailureState(translateErrorMessage(e, wallet.type, wallet.currency));
      // }
    }
    return null;
  }

  @action
  Future<void> replaceByFee(TransactionInfo tx, String newFee) async {
    state = IsExecutingState();

    try {
      final isSufficient = await bitcoin!.isChangeSufficientForFee(wallet, tx.id, newFee);

      if (!isSufficient) {
        state = AwaitingConfirmationState(
            title: S.current.confirm_fee_deduction,
            message: S.current.confirm_fee_deduction_content,
            onConfirm: () async => await _executeReplaceByFee(tx, newFee),
            onCancel: () => state = FailureState('Insufficient change for fee'));
      } else {
        await _executeReplaceByFee(tx, newFee);
      }
    } catch (e) {
      state = FailureState(e.toString());
    }
  }

  Future<void> _executeReplaceByFee(TransactionInfo tx, String newFee) async {
    clearOutputs();
    final output = outputs.first;
    output.address = tx.outputAddresses?.first ?? '';

    try {
      pendingTransaction = await bitcoin!.replaceByFee(wallet, tx.id, newFee);
      state = ExecutedSuccessfullyState();
    } catch (e) {
      state = FailureState(e.toString());
    }
  }

  Future<void> _handleOcpRequest() async {
    if (OpenCryptoPayService.requiresClientCommit(selectedCryptoCurrency)) {
      await pendingTransaction!.commit();
    }

    await _ocpService.commitOpenCryptoPayRequest(
      pendingTransaction!.hex,
      txId: pendingTransaction!.id,
      request: ocpRequest!,
      asset: selectedCryptoCurrency,
    );
  }

  Future<void> _commitUR(BuildContext context) async {
    final urstr = await pendingTransaction!.commitUR();
    final result = await Navigator.of(context).pushNamed(Routes.urqrAnimatedPage, arguments: urstr);
    if (result == null) {
      throw "Canceled by user";
    }
  }

  @action
  Future<void> commitTransaction(BuildContext context) async {
    if (pendingTransaction == null) {
      throw TransactionGenerationException("Pending transaction doesn't exist. It should not be happened.");
    }

    try {
      state = wallet.isHardwareWallet && walletType == WalletType.monero
          ? IsAwaitingDeviceResponseState()
          : TransactionCommitting();

      if (ocpRequest != null) {
        await _handleOcpRequest();
      } else if (pendingTransaction!.shouldCommitUR()) {
        await _commitUR(context);
      } else {
        await pendingTransaction!.commit();
      }

      state = TransactionCommitted();



      if (walletType == WalletType.solana) {
        Future.delayed(Duration(seconds: 1), () async {
          try {
            await solana!.pollForTransaction(
              wallet,
              pendingTransaction!.id,
              initialDelay: const Duration(seconds: 1),
              maxRetries: 5,
            );
          } catch (e) {
            printV('Failed to poll for transaction: $e');
          }
        });

      }

      // Immediate transaction update for EVM chains, Tron, and Nano
      if (isEVMWallet ||
          [WalletType.bitcoin, WalletType.solana, WalletType.tron, WalletType.nano]
              .contains(walletType)) {
        Future.delayed(Duration(seconds: 4), () async {
          try {
            await Future.wait([
              wallet.updateTransactionsHistory(),
              wallet.updateBalance() as Future<void>,
            ]);
          } catch (e) {
            printV('Failed to update transactions after send: $e');
          }
        });
      }

      // FIXME(malik) ideally, this should be done wallet-side.
      // it is required because evm, solana and tron don't actually save the transaction info when you send something.
      // instead, they rely on the tx to eventually get fetched at sync time, which can take a while
      if (isEVMWallet) {
        final selectedToken =
            evm!.getERC20Currencies(wallet).firstWhereOrNull(selectedCryptoCurrency.isSameAsset);
        wallet.transactionHistory.addOne(evm!.getTransactionInfo(
          id: pendingTransaction!.evmTxHashFromRawHex!,
          height: 0,
          amount: outputs.first.cryptoAmountMoney,
          fee: pendingTransaction!.fee,
          tokenSymbol: selectedCryptoCurrency.title,
          direction: TransactionDirection.outgoing,
          isPending: true,
          date: DateTime.now(),
          confirmations: 0,
          chainId: wallet.chainId ?? 0,
          contractAddress: selectedToken?.contractAddress,
        ));
      }

      if (walletType == WalletType.solana) {
        wallet.transactionHistory.addOne(solana!.getTransactionInfo(
          id: pendingTransaction!.id,
          blockTime: DateTime.now(),
          to: "",
          from: "",
          direction: TransactionDirection.outgoing,
          amount: pendingTransaction!.amount,
          isPending: true,
          fee: pendingTransaction!.fee,
        ));
      }

      if (walletType == WalletType.tron) {
        wallet.transactionHistory.addOne(tron!.getTransactionInfo(
          id: pendingTransaction!.id,
          blockTime: DateTime.now(),
          direction: TransactionDirection.outgoing,
          amount: outputs.first.cryptoAmountMoney,
          isPending: true,
          fee: outputs.first.estimatedFee,
        ));
      }

      // These wallets only save when their balance changes, so save the pending transaction here,
      // otherwise it's lost if the app is closed before that.
      if (isEVMWallet || [WalletType.solana, WalletType.tron].contains(walletType)) {
        unawaited(wallet.transactionHistory.save());
      }

      if (pendingTransaction!.id.isNotEmpty) {
        _addTransactionDescription();
      }
      final sharedPreferences = await SharedPreferences.getInstance();
      await sharedPreferences.setString(PreferencesKey.backgroundSyncLastTrigger(wallet.name),
          DateTime.now().add(Duration(minutes: 1)).toIso8601String());
    } catch (e) {
      state = FailureState(translateErrorMessage(e, wallet.type, wallet.currency));

      final failedSignature = e is JupiterSwapFailedException ? e.signature : "";
    }
  }


  @action
  Future<void> updateWalletBalance() async => await wallet.updateBalance();

  Future<void> _addTransactionDescription() async {
    String address = outputs.fold('', (acc, value) {
      final canonical = value.extractedAddress.trim().isNotEmpty
          ? value.extractedAddress.trim()
          : value.address.trim();
      if (canonical.isEmpty) {
        return acc;
      }
      return '$acc$canonical\n\n';
    });

    address = address.trim();

    String note = outputs.fold('', (acc, value) => '$acc${value.note}\n');

    note = note.trim();

    TransactionInfo? tx;
    if (walletType == WalletType.monero) {
      await Future.delayed(Duration(milliseconds: 450));
      await wallet.fetchTransactions();
      final txhistory = monero!.getTransactionHistory(wallet);
      tx = txhistory.transactions.values.last;
    }
    final descriptionKey = '${pendingTransaction!.id}_${wallet.walletAddresses.primaryAddress}';
    _settingsStore.shouldSaveRecipientAddress
        ? await transactionDescriptionBox.add(TransactionDescription(
            id: descriptionKey,
            recipientAddress: address,
            transactionNote: note,
            transactionKey: tx?.additionalInfo["key"] as String?,
          ))
        : await transactionDescriptionBox.add(TransactionDescription(
            id: descriptionKey,
            transactionNote: note,
            transactionKey: tx?.additionalInfo["key"] as String?,
          ));
  }

  Object _credentials() {
    final priority = _settingsStore.getPriority(wallet.type, chainId: wallet.chainId);

    if (priority == null &&
        ![
          WalletType.nano,
          WalletType.banano,
          WalletType.solana,
          WalletType.tron,
          WalletType.arbitrum,
          WalletType.robinhood,
          WalletType.zcash,
        ].contains(wallet.type)) {
      throw BadWalletTypeException('Priority is null for wallet type: ${wallet.type}', wallet.type);
    }

    switch (wallet.type) {
      case WalletType.bitcoin:
      case WalletType.bitcoinCash:
      case WalletType.dogecoin:
      case WalletType.pivx:
        return bitcoin!.createBitcoinTransactionCredentials(
          outputs,
          priority: priority!,
          feeRate: feesViewModel.customBitcoinFeeRate,
          coinTypeToSpendFrom: coinTypeToSpendFrom,
          coinSelection: coinSelection,
          payjoinUri: hasActivePayjoin ? payjoinUri : null,
          shouldSaveRecipientAddress: _settingsStore.shouldSaveRecipientAddress,
        );
      case WalletType.litecoin:
        return bitcoin!.createBitcoinTransactionCredentials(
          outputs,
          priority: priority!,
          feeRate: feesViewModel.customBitcoinFeeRate,
          // if it's an exchange flow then disable sending from mweb coins
          coinTypeToSpendFrom: coinTypeToSpendFrom,
          coinSelection: coinSelection,
        );

      case WalletType.monero:
        return monero!.createMoneroTransactionCreationCredentials(
            outputs: outputs, priority: priority!, coinSelection: coinSelection);

      case WalletType.wownero:
        return wownero!
            .createWowneroTransactionCreationCredentials(outputs: outputs, priority: priority!);

      case WalletType.ethereum:
      case WalletType.polygon:
      case WalletType.base:
      case WalletType.arbitrum:
      case WalletType.bsc:
      case WalletType.robinhood:
        return evm!.createEVMTransactionCredentials(
          outputs,
          priority: priority,
          currency: selectedCryptoCurrency,
          useBlinkProtection: canSupportBlinkProtection(selectedChainId)
              ? _settingsStore.useBlinkProtection
              : false,
        );
      case WalletType.nano:
        return nano!.createNanoTransactionCredentials(outputs);
      case WalletType.solana:
        return solana!
            .createSolanaTransactionCredentials(outputs, currency: selectedCryptoCurrency);
      case WalletType.tron:
        return tron!.createTronTransactionCredentials(outputs, currency: selectedCryptoCurrency);
      case WalletType.zano:
        return zano!.createZanoTransactionCredentials(
            outputs: outputs, priority: priority!, currency: selectedCryptoCurrency);
      case WalletType.decred:
        this.coinTypeToSpendFrom = UnspentCoinType.any;
        return decred!
            .createDecredTransactionCredentials(outputs, priority!, coinSelection: coinSelection);
      case WalletType.zcash:
        return zcash!.createZcashTransactionCredentials(
          outputs,
          currency: selectedCryptoCurrency,
          // priority: priority,
        );
      default:
        throw BadWalletTypeException('Unexpected wallet type: ${wallet.type} for send', wallet.type);
    }
  }

  bool _isEqualCurrency(String currency) =>
      wallet.balance.keys.any((e) => currency.toLowerCase() == e.title.toLowerCase());

  void onClose() => _settingsStore.fiatCurrency = fiatFromSettings;

  @action
  FiatCurrency setFiatCurrency(FiatCurrency fiat) {
    _settingsStore.fiatCurrency = fiat;
    return fiat;
  }

  @action
  void setSelectedCryptoCurrency(String cryptoCurrency) {
    try {
      selectedCryptoCurrency = wallet.balance.keys
          .firstWhere((e) => cryptoCurrency.toLowerCase() == e.title.toLowerCase());
    } catch (e) {
      selectedCryptoCurrency = wallet.currency;
    }
  }

  @computed
  bool get hasMemos => [WalletType.zcash, WalletType.pivx].contains(wallet.type);

  bool hasMemoFor(Output output) => hasMemos || lnurlCommentLimit(output) > 0;

  int maxMemoLengthFor(Output output) => hasMemos ? maxMemoLength : lnurlCommentLimit(output);

  final Map<WalletType, int> _maxMemoLengths = {
    WalletType.zcash: 512,
    WalletType.pivx: 512,
  };

  @computed
  int get maxMemoLength => _maxMemoLengths[wallet.type] ?? 9999999;

  ContactRecord? newContactAddress() {
    final Set<String> contactAddresses =
        Set.from(contactListViewModel.contacts.map((contact) => contact.address))
          ..addAll(contactListViewModel.walletContacts.map((contact) => contact.address));

    for (final output in outputs) {
      final address = output.isParsedAddress
          ? output.parsedAddress.parsedAddressByCurrencyMap[selectedCryptoCurrency] ?? ''
          : output.address;

      if (address.isNotEmpty &&
          !contactAddresses.contains(address) &&
          selectedCryptoCurrency.raw != -1) {
        return ContactRecord(
          contactListViewModel.contactSource,
          Contact(
            name: '',
            address: address,
            type: selectedCryptoCurrency,
          ),
        );
      }
    }
    return null;
  }

  // Helper functions for EVM transaction monitoring and approval flow

  // Polls the token contract directly to see if allowance is updated.
  // Builds a token approval transaction


  // End EVM helper functions

  String translateErrorMessage(
    Object error,
    WalletType walletType,
    CryptoCurrency currency,
  ) {
    String errorMessage = error.toString();

    if (walletType == WalletType.solana) {
      if (errorMessage.contains('insufficient lamports')) {
        double solValueNeeded = 0.0;

        // Regular expression to match the number after "need". This shows the exact lamports the user needs to perform the transaction.
        RegExp regExp = RegExp(r'need (\d+)');

        // Find the match
        Match? match = regExp.firstMatch(errorMessage);

        if (match != null) {
          String neededAmount = match.group(1)!;
          final lamportsNeeded = int.tryParse(neededAmount);

          // 5000 lamport used here is the constant for sending a transaction on solana
          int lamportsPerSol = 1000000000;

          solValueNeeded =
              lamportsNeeded != null ? ((lamportsNeeded + 5000) / lamportsPerSol) : 0.0;
          return S.current.insufficient_lamports(solValueNeeded.toString());
        } else {
          return S.current.insufficient_lamport_for_tx;
        }
      }

      if (error is SignNativeTokenTransactionRentException) {
        return S.current.solana_sign_native_transaction_rent_exception;
      }

      if (error is CreateAssociatedTokenAccountException) {
        return "${S.current.solana_create_associated_token_account_exception} ${S.current.added_message_for_ata_error}";
      }

      if (error is SignSPLTokenTransactionRentException) {
        return S.current.solana_sign_spl_token_transaction_rent_exception;
      }

      if (error is NoAssociatedTokenAccountException) {
        return S.current.solana_no_associated_token_account_exception;
      }

      if (error is AmbiguousTokenSymbolException) {
        return S.current.ambiguous_token_symbol_exception(error.symbol);
      }

      if (error is UnrecognizedTokenProgramException) {
        return S.current.solana_unrecognized_token_program_exception;
      }

      if (errorMessage.contains('found no record of a prior credit')) {
        return S.current.insufficient_funds_for_tx;
      }

      if (errorMessage.contains('insufficient funds for rent') &&
          errorMessage.contains('Transaction simulation failed') &&
          errorMessage.contains('account_index')) {
        final accountIndexMatch = RegExp(r'account_index: (\d+)').firstMatch(errorMessage);
        if (accountIndexMatch != null) {
          return int.parse(accountIndexMatch.group(1)!) == 0
              ? S.current.insufficientFundsForRentError
              : S.current.insufficientFundsForRentErrorReceiver;
        }
      }

      if (errorMessage.contains('invalid account data')) {
        return S.current.solana_invalid_data_message;
      }

      if (errorMessage.contains('Blockhash not found') ||
          errorMessage.contains('BlockhashNotFound') ||
          errorMessage.contains('BlockhashMNotFound')) {
        return 'Transaction failed because its recent blockhash expired. '
            'Please retry your send; if this keeps happening, try again in '
            'a few seconds or switch to a different Solana node.';
      }

      return errorMessage;
    }
    if (isEVMWallet || walletType == WalletType.haven) {
      if (errorMessage.contains('gas required exceeds allowance')) {
        return S.current.gas_exceeds_allowance;
      }

      if (errorMessage.contains('insufficient funds')) {
        final feeCurrency = switch (walletType) {
          WalletType.bsc => "BNB",
          WalletType.polygon => "POL",
          _ => "ETH",
        };

        final parsedErrorMessageResult =
            EVMTransactionErrorFeesHandler.parseEthereumFeesErrorMessage(
          errorMessage,
          _fiatConversationStore.prices[currency] ?? 0.0,
        );

        // Handle generic insufficient funds error (no specific values available)
        if (parsedErrorMessageResult.error == 'generic_insufficient_funds') {
          return S.current.insufficient_funds_for_tx;
        }

        // Handle parsing errors (couldn't parse the error message)
        if (parsedErrorMessageResult.error != null) {
          return S.current.insufficient_funds_for_tx;
        }

        // Handle successfully parsed errors with specific values
        final isoCode = _settingsStore.showFiatIsoCode;
        return '''${S.current.insufficient_funds_for_tx} \n\n'''
            '''${S.current.balance}: ${parsedErrorMessageResult.balanceEth} ${feeCurrency} (${fiatFromSettings.formatFor(parsedErrorMessageResult.balanceUsd ?? "0", isoCode: isoCode)})\n\n'''
            '''${S.current.transaction_cost}: ${parsedErrorMessageResult.txCostEth} ${feeCurrency} (${fiatFromSettings.formatFor(parsedErrorMessageResult.txCostUsd ?? "0", isoCode: isoCode)})\n\n'''
            '''${S.current.overshot}: ${parsedErrorMessageResult.overshotEth} ${feeCurrency} (${fiatFromSettings.formatFor(parsedErrorMessageResult.overshotUsd ?? "0", isoCode: isoCode)})''';
      }

      if (errorMessage.contains('max fee per gas less than block base fee')) {
        return S.current.tx_retry_message;
      }

      return errorMessage;
    }

    if (walletType == WalletType.tron) {
      if (errorMessage.contains('balance is not sufficient')) {
        return S.current.do_not_have_enough_gas_asset(currency.toString());
      }

      if (errorMessage.contains('Transaction expired')) {
        return S.current.tx_retry_message;
      }
    }

    if (error is TransactionWrongBalanceException) {
      if (error.amount != null)
        return S.current
            .tx_wrong_balance_with_amount_exception(currency.toString(), error.amount.toString());

      return S.current.tx_wrong_balance_exception(currency.toString());
    }
    if (error is TransactionNoInputsException) {
      return S.current.tx_not_enough_inputs_exception;
    }
    if (error is TransactionNoFeeException) {
      return S.current.tx_zero_fee_exception;
    }
    if (error is TransactionNoDustException) {
      return S.current.tx_no_dust_exception;
    }
    if (error is TransactionCommitFailedBIP68Final) {
      return S.current.trying_to_spend_locked_funds;
    }
    if (error is TransactionCommitFailed) {
      if (error.errorMessage != null && error.errorMessage!.contains("no peers replied")) {
        return S.current.tx_commit_failed_no_peers;
      }
      return "${S.current.tx_commit_failed}\nsupport@cakewallet.com${error.errorMessage != null ? "\n\n${error.errorMessage}" : ""}";
    }
    if (error is TransactionCommitFailedDustChange) {
      return S.current.tx_rejected_dust_change;
    }
    if (error is TransactionCommitFailedDustOutput) {
      return S.current.tx_rejected_dust_output;
    }
    if (error is TransactionCommitFailedDustOutputSendAll) {
      return S.current.tx_rejected_dust_output_send_all;
    }
    if (error is TransactionCommitFailedVoutNegative) {
      return S.current.tx_rejected_vout_negative;
    }
    if (error is TransactionCommitFailedBIP68Final) {
      return S.current.tx_rejected_bip68_final;
    }
    if (error is TransactionCommitFailedLessThanMin) {
      return S.current.fee_less_than_min;
    }
    if (error is TransactionNoDustOnChangeException) {
      return S.current.tx_commit_exception_no_dust_on_change(error.min, error.max);
    }
    if (error is TransactionInputNotSupported) {
      return S.current.tx_invalid_input;
    }
    if (error is TransactionMemoNotAcceptedException) {
      return error.maxLength == 0
          ? S.current.lightning_memo_not_accepted
          : S.current.lightning_memo_too_long(error.maxLength.toString());
    }

    if (wallet.type == WalletType.bitcoin) {
      final lnError = getLightningErrorMessage(error);
      if (lnError != null) return lnError;
    }

    return errorMessage;
  }

  String? getLightningErrorMessage(Object error) {
    // TODO add more patterns
    Map<String, String> errorPatterns = {"insufficient funds": S.current.insufficient_funds_for_tx};

    for (final pattern in errorPatterns.keys) {
      if (error.toString().contains(pattern)) return errorPatterns[pattern]!;
    }

    return null;
  }



  @computed
  bool get usePayjoin => _settingsStore.usePayjoin;

  /// True when the current form has a non-empty `pj=` endpoint that will be
  /// used at commit time. Drives the "Use Payjoin for this transaction"
  /// switch value on the send form. False for non-Bitcoin wallets or when
  /// the user toggled the switch off.
  @computed
  bool get hasActivePayjoin => hasPayjoinOption && isPayjoinEnabled;

  /// True when the send form should show the payjoin row at all: a Bitcoin
  /// wallet that can sign payjoins (not a hardware or watch-only one), with
  /// payjoin enabled in settings and a `pj=` endpoint on the current form.
  /// Keeps the row visible after the user turns the switch off so it can be
  /// turned back on.
  @computed
  bool get hasPayjoinOption =>
      wallet.type == WalletType.bitcoin &&
      usePayjoin &&
      wallet.hasPayjoinSupport &&
      _formMatchesPayjoinUri;

  /// Whether the form still pays the request [payjoinUri] came from: one
  /// output, to the request's address, for its `amount=` when it set one.
  /// The sender session is built against that request (BIP78 requires the
  /// payee output to match it exactly), so payjoin is dropped once the user
  /// edits the recipient or the requested amount, or adds a recipient.
  bool get _formMatchesPayjoinUri {
    final uri = payjoinUri;
    if (uri == null || uri.isEmpty || outputs.length != 1) return false;
    final Uri parsed;
    try {
      parsed = Uri.parse(uri);
    } catch (_) {
      return false;
    }
    final params = {
      for (final entry in parsed.queryParameters.entries) entry.key.toLowerCase(): entry.value,
    };

    final output = outputs.first;
    final requestAddress = params['address'] ?? parsed.path;
    final formAddress = output.isParsedAddress ? output.extractedAddress : output.address;
    // Bech32 addresses are case-insensitive and QR codes often uppercase them.
    if (formAddress.trim().toLowerCase() != requestAddress.trim().toLowerCase()) return false;

    final requestAmount = params['amount'];
    if (requestAmount == null || requestAmount.isEmpty) return true;
    if (output.sendAll) return false;
    try {
      final currency = output.cryptoCurrencyHandler();
      return output.cryptoAmountMoney.amount == currency.parseAmount(requestAmount).amount;
    } catch (_) {
      return false;
    }
  }

  /// Toggle handler for the send form's "Use Payjoin" switch. [payjoinUri]
  /// itself is never mutated by the toggle — the flag only gates whether it
  /// is used at commit time.
  @action
  void setPayjoinEnabled(bool enabled) => isPayjoinEnabled = enabled;

  @observable
  String? payjoinUri;

  /// Whether the send form's payjoin switch is on. Pure UI state: a fresh
  /// BIP21 URI resets it to true via [setPayjoinUri].
  @observable
  bool isPayjoinEnabled = true;

  /// Set when the last scanned/pasted payment request's `pj=` endpoint was
  /// already used by an earlier send. The request is then paid as a regular
  /// transaction and the send form explains why.
  @observable
  PayjoinEndpointUse? reusedPayjoinEndpoint;

  /// Sets [payjoinUri] from a scanned/pasted BIP21 URI, stripping the `pj=`
  /// parameter when:
  /// - it resolves to a receiver endpoint owned by the current wallet. A
  ///   self-addressed payjoin would be rejected by BIP78's
  ///   `checkInputsNotOwned` anyway, so we silently downgrade to a regular
  ///   self-send.
  /// - an earlier send already used the endpoint (see
  ///   [reusedPayjoinEndpoint]). It is a single-use mailbox, and another
  ///   payjoin to it would replay the earlier session.
  /// The send form's label and the eventual commit path then both treat it
  /// as a normal tx.
  @action
  Future<void> setPayjoinUri(String? uri) async {
    isPayjoinEnabled = true;
    reusedPayjoinEndpoint = null;
    if (uri != null && uri.isNotEmpty && wallet.type == WalletType.bitcoin) {
      if (await bitcoin!.isSelfSendPayjoinUri(wallet, uri)) {
        printV('Stripping self-addressed payjoin URI: $uri');
        payjoinUri = null;
        return;
      }
      final endpointUse = await bitcoin!.getPayjoinEndpointUse(wallet, uri);
      if (endpointUse != null) {
        printV('Stripping already used payjoin URI (${endpointUse.name}): $uri');
        payjoinUri = null;
        reusedPayjoinEndpoint = endpointUse;
        return;
      }
    }
    payjoinUri = uri;
  }

  @action
  Future<void> fetchTokenForContractAddress(String contractAddress,
      {WalletType? walletType}) async {
    final token = await TokenUtilities.findTokenByAddress(
      walletType: walletType ?? wallet.type,
      address: contractAddress,
    );

    if (token != null) {
      selectedCryptoCurrency = token;
    }
  }

  @action
  void applyAnyPayCurrency(CryptoCurrency currency) {
    selectedCryptoCurrency = currency;
  }
}

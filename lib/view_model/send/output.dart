import 'package:cake_wallet/bitcoin/bitcoin.dart';
import "package:cake_wallet/bitcoin_cash/bitcoin_cash.dart";
import 'package:cake_wallet/core/address_resolver/address_sources.dart';
import 'package:cake_wallet/core/address_resolver/parsed_address.dart';
import 'package:cake_wallet/entities/contact_base.dart';
import "package:cake_wallet/entities/fiat_exchange_rate.dart";
import 'package:cake_wallet/evm/evm.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/reactions/wallet_connect.dart';
import 'package:cake_wallet/solana/solana.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/store/dashboard/fiat_conversion_store.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cake_wallet/tron/tron.dart';
import 'package:cw_core/amount/amount_sanitizer.dart';
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/balance.dart';
import "package:cw_core/bitcoin_cash_token.dart";
import 'package:cw_core/crypto_amount_format.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/currency_for_wallet_type.dart';
import 'package:cw_core/sync_status.dart';
import 'package:cw_core/transaction_history.dart';
import 'package:cw_core/transaction_info.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/wallet_base.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter/material.dart';
import 'package:mobx/mobx.dart';

part 'output.g.dart';

class Output = OutputBase with _$Output;

abstract class OutputBase with Store {
  OutputBase(this._wallet, this._appStore, this._fiatConversationStore, this.cryptoCurrencyHandler)
      : key = UniqueKey(),
        sendAll = false,
        address = "",
        note = "",
        memo = "",
        extractedAddress = "",
        estimatedFee = Money.zero(cryptoCurrencyHandler()),
        parsedAddress = const ParsedAddress(parsedAddressByCurrencyMap: {}) {
    autorun((_) {
      final status = _wallet.syncStatus;
      if (status is! SyncedSyncStatus) {
        return;
      }
      calculateEstimatedFee();
    });
  }

  Key key;

  @observable
  bool isFiatEntry = false;

  @observable
  Money? fiatAmount;

  @observable
  Money? cryptoAmount;

  @observable
  String? displayName;

  @computed
  String get displayCryptoAmount => _appStore.amountParsingProxy.asDisplayString(cryptoAmountMoney);

  @computed
  String get displayFiatAmount =>
      fiatAmount?.toStringWithPrecision(fractionalDigits: fiatAmount?.currency.decimals ?? 2) ?? "";

  @observable
  Money? _cryptoFullBalance;

  @observable
  String address;

  @observable
  String note;

  @observable
  String memo;

  @observable
  bool sendAll;

  @observable
  ParsedAddress parsedAddress;

  @observable
  String extractedAddress;

  @computed
  bool get isParsedAddress =>
      parsedAddress.addressSource != AddressSource.notParsed && parsedAddress.handle.isNotEmpty;

  String roundedCryptoAmount(int digits) => displayCryptoAmount.withMaxDecimals(digits);

  @observable
  String? stealthAddress;

  @computed
  Money get cryptoAmountMoney {
    final currentCurrency = cryptoCurrencyHandler();
    if (sendAll && _cryptoFullBalance != null && _cryptoFullBalance!.currency == currentCurrency) {
      return _cryptoFullBalance!;
    }
    return cryptoAmount != null && cryptoAmount!.currency == currentCurrency
        ? cryptoAmount!
        : Money.zero(currentCurrency);
  }

  @observable
  Money estimatedFee;

  @action
  Future<void> calculateEstimatedFee() async {
    try {
      final priority = _settingsStore.getPriority(_wallet.type, chainId: _wallet.chainId);
      if (isEVMCompatibleChain(_wallet.type)) {
        await _wallet.updateEstimatedFeesParams(priority);
      }

      int fee = 0;
      if (_settingsStore.getPriority(_wallet.type, chainId: _wallet.chainId) != null) {
        fee = await _wallet.calculateEstimatedFee(
          _settingsStore.getPriority(_wallet.type, chainId: _wallet.chainId)!,
          cryptoAmountMoney.amount.toInt(),
        );
      }

      switch (_wallet.type) {
        case WalletType.monero:
        case WalletType.wownero:
        case WalletType.litecoin:
        case WalletType.dogecoin:
        case WalletType.decred:
        case WalletType.zano:
          estimatedFee = Money.fromInt(fee, walletTypeToCryptoCurrency(_wallet.type));
          break;
        case WalletType.bitcoinCash:
          estimatedFee = cryptoCurrencyHandler() is BitcoinCashToken
              ? bitcoinCash!.getTokenEstimatedFee(_wallet, priority!)
              : Money.fromInt(fee, CryptoCurrency.bch);
          break;
        case WalletType.bitcoin:
          if (cryptoCurrencyHandler() == CryptoCurrency.btcln) {
            estimatedFee = Money.fromInt(10, cryptoCurrencyHandler());
            break;
          }
          if (_settingsStore.getPriority(_wallet.type) ==
              bitcoin!.getBitcoinTransactionPriorityCustom()) {
            fee = await bitcoin!.getEstimatedFeeWithFeeRate(
                _wallet, _settingsStore.customBitcoinFeeRate, cryptoAmountMoney.amount.toInt());
          }

          estimatedFee = Money.fromInt(fee, cryptoCurrencyHandler());
          break;
        case WalletType.solana:
          estimatedFee = solana!.getEstimateFees(_wallet) ?? Money.zero(CryptoCurrency.sol);
          break;
        case WalletType.tron:
          if (cryptoCurrencyHandler() == CryptoCurrency.trx) {
            estimatedFee =
                tron!.getTronNativeEstimatedFee(_wallet) ?? Money.zero(CryptoCurrency.trx);
          } else {
            estimatedFee =
                tron!.getTronTRC20EstimatedFee(_wallet) ?? Money.zero(CryptoCurrency.trx);
          }
          break;

        case WalletType.zcash:
          estimatedFee = Money.fromInt(fee, cryptoCurrencyHandler());
          break;

        /// EVMs
        case WalletType.ethereum:
        case WalletType.polygon:
        case WalletType.base:
        case WalletType.arbitrum:
        case WalletType.bsc:
        case WalletType.robinhood:
          final isNative = [
            CryptoCurrency.eth,
            CryptoCurrency.maticpoly,
            CryptoCurrency.baseEth,
            CryptoCurrency.arbEth,
            CryptoCurrency.bnb,
            CryptoCurrency.robEth
          ].contains(cryptoCurrencyHandler());

          final fee = isNative
              ? evm!.getEVMNativeEstimatedFee(_wallet)
              : evm!.getEVMERC20EstimatedFee(_wallet);

          estimatedFee =
              Money(BigInt.parse(fee ?? "0"), walletTypeToCryptoCurrency(_wallet.type));
          break;

        /// end EVMs

        case WalletType.haven:
        case WalletType.nano:
        case WalletType.banano:
        case WalletType.none:
          // will not reach here as it doesn't have priority and this function is triggered only when priority changes
          break;
      }
    } catch (e) {
      printV(e.toString());
    }
  }

  @computed
  Money? get estimatedFeeFiatMoney {
    // forces observers to rebuild with the sync status
    final _ = _wallet.syncStatus;

    final currency = (isEVMCompatibleChain(_wallet.type) ||
                [WalletType.solana, WalletType.tron, WalletType.bitcoinCash]
                    .contains(_wallet.type)) ||
            cryptoCurrencyHandler() == CryptoCurrency.btcln
        ? _wallet.currency
        : cryptoCurrencyHandler();
    final price = _fiatConversationStore.prices[currency];
    if (price == null) {
      return null;
    }

    try {
      return fiatExchangeRate(estimatedFee.currency, price, _settingsStore.fiatCurrency)
          .convert(estimatedFee);
    } catch (_) {
      return null;
    }
  }

  @observable
  WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> _wallet;

  WalletType get walletType => _wallet.type;

  final CryptoCurrency Function() cryptoCurrencyHandler;
  final FiatConversionStore _fiatConversationStore;
  final AppStore _appStore;

  SettingsStore get _settingsStore => _appStore.settingsStore;

  @action
  void setSendAll(Money fullBalance) {
    _cryptoFullBalance = fullBalance;
    sendAll = true;
    _updateFiatAmount();
  }

  @action
  void updateWallet(
      WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> newWallet) {
    _wallet = newWallet;
    estimatedFee = Money.zero(cryptoCurrencyHandler());
  }

  @action
  void reset() {
    sendAll = false;
    _cryptoFullBalance = null;
    cryptoAmount = null;
    fiatAmount = null;
    address = '';
    note = '';
    memo = "";
    resetParsedAddress();
  }

  @action
  void resetParsedAddress() {
    displayName = null;
    extractedAddress = '';
    note = '';
    parsedAddress = ParsedAddress(parsedAddressByCurrencyMap: {});
  }

  @action
  void applyAddressLookupResult(ParsedAddress result) {
    final currency = cryptoCurrencyHandler();

    parsedAddress = result;
    extractedAddress = result.parsedAddressByCurrencyMap[currency] ?? '';
    note = result.description;
    displayName = result.profileName.isNotEmpty ? result.profileName : result.handle;
  }


  /// Sets [cryptoAmount] from a canonical currency string (BTC instead of sats) ,
  @action
  void setCanonicalCryptoAmount(String amount) {
    if (amount.toUpperCase() != S.current.all) {
      sendAll = false;
      _cryptoFullBalance = null;
    }

    final newAmount = cryptoCurrencyHandler().tryParseAmount(amount);

    if (cryptoAmount != newAmount) {
      cryptoAmount = newAmount;
    }
    _updateFiatAmount();
  }

  /// Sets [cryptoAmount] from a user-entered string,
  /// parsed with the [AmountParsingProxy] and the [SettingsStore.displayAmountsInSatoshi] setting
  @action
  void setCryptoAmount(String amount) {
    if (amount.toUpperCase() != S.current.all) {
      sendAll = false;
      _cryptoFullBalance = null;
    }

    final newAmount = _appStore.amountParsingProxy.tryParseCryptoString(
      amount,
      cryptoCurrencyHandler(),
    );

    if (cryptoAmount != newAmount) {
      cryptoAmount = newAmount;
      _updateFiatAmount();
    }
  }

  @action
  void setFiatAmount(String amount) {
    fiatAmount = Money.tryParse(amount.sanitized(), _settingsStore.fiatCurrency);
    _updateCryptoAmount();
  }

  @action
  void _updateFiatAmount() {
    try {
      final cryptoCurrency = cryptoCurrencyHandler() == CryptoCurrency.btcln
          ? CryptoCurrency.btc
          : cryptoCurrencyHandler();

      final fiat = fiatExchangeRate(
        cryptoCurrencyHandler(),
        _fiatConversationStore.prices[cryptoCurrency]!,
        _settingsStore.fiatCurrency,
      ).convert(cryptoAmountMoney);

      if (fiatAmount != fiat) {
        fiatAmount = fiat;
      }
    } catch (_) {
      fiatAmount = null;
    }
  }

  @action
  void _updateCryptoAmount() {
    try {
      final cryptoCurrency = cryptoCurrencyHandler() == CryptoCurrency.btcln
          ? CryptoCurrency.btc
          : cryptoCurrencyHandler();

      final price = _fiatConversationStore.prices[cryptoCurrency];
      if (price == null || !price.isFinite || price <= 0 || fiatAmount == null) {
        printV("_updateCryptoAmount: invalid fiat rate $price for $cryptoCurrency");
        cryptoAmount = null;
        return;
      }

      final rawCrypto = fiatExchangeRate(
        cryptoCurrencyHandler(),
        price,
        _settingsStore.fiatCurrency,
      ).convert(fiatAmount!);

      if (cryptoAmount != rawCrypto) {
        cryptoAmount = rawCrypto;
      }
    } catch (e) {
      printV(e);
      cryptoAmount = null;
    }
  }

  Map<String, dynamic> get extra {
    final fields = <String, dynamic>{};
    if (parsedAddress.addressSource == AddressSource.bip353) {
      fields['bip353_name'] = parsedAddress.handle;
      fields['bip353_proof'] = parsedAddress.bip353DnsProof;
    }
    return fields;
  }

  @action
  void loadContact(ContactBase contact) {
    final currency = cryptoCurrencyHandler();

    address = contact.address;
    applyAddressLookupResult(
      ParsedAddress(
        parsedAddressByCurrencyMap: {currency: contact.address},
        addressSource: AddressSource.contact,
        handle: contact.name,
        profileName: contact.name,
      ),
    );
  }
}

extension OutputCopyWith on Output {
  Output OutputCopyWithParsedAddress({
    ParsedAddress? parsedAddress,
    Money? fiatAmount,
  }) {
    final clone = Output(
      _wallet,
      _appStore,
      _fiatConversationStore,
      cryptoCurrencyHandler,
    );

    clone
      ..cryptoAmount = cryptoAmount
      .._cryptoFullBalance = _cryptoFullBalance
      ..note = note
      ..sendAll = sendAll
      ..memo = memo
      ..stealthAddress = stealthAddress
      ..parsedAddress = parsedAddress ?? this.parsedAddress
      ..fiatAmount = fiatAmount ?? this.fiatAmount;

    return clone;
  }
}

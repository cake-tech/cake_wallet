import 'package:cake_wallet/bitcoin/bitcoin.dart';
import 'package:cake_wallet/core/utilities.dart';
import 'package:cake_wallet/entities/balance_display_mode.dart';
import 'package:cake_wallet/entities/calculate_fiat_amount.dart';
import 'package:cake_wallet/entities/fiat_api_mode.dart';
import 'package:cake_wallet/entities/fiat_currency.dart';
import 'package:cake_wallet/entities/sort_balance_types.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/reactions/wallet_connect.dart';
import 'package:cake_wallet/evm/evm.dart';
import 'package:cake_wallet/solana/solana.dart';
import 'package:cake_wallet/tron/tron.dart';
import 'package:cake_wallet/zano/zano.dart';
import 'package:cake_wallet/view_model/wallet_account_list/account_list_item.dart';
import "package:cw_core/account_wallet.dart";
import "package:cw_core/amount/exchange_rate.dart";
import 'package:cw_core/amount/money.dart';
import 'package:cw_core/crypto_amount_format.dart';
import 'package:cw_core/currency.dart';
import "package:cw_core/exceptions/cake_exception.dart";
import 'package:cw_core/transaction_history.dart';
import 'package:cw_core/wallet_base.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/store/dashboard/fiat_conversion_store.dart';
import 'package:cake_wallet/store/settings_store.dart';
import 'package:cw_core/balance.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:cw_core/erc20_token.dart';
import 'package:cw_core/spl_token.dart';
import 'package:cw_core/transaction_info.dart';
import "package:cw_core/tron_token.dart";
import 'package:cw_core/wallet_type.dart';
import "package:cw_core/zano_asset.dart";
import 'package:mobx/mobx.dart';

part 'balance_view_model.g.dart';

class BalanceRecord {
  const BalanceRecord({
    required this.raw,
    required this.availableBalance,
    required this.secondAvailableBalance,
    required this.asset,
    required this.secondAsset,
    required this.fiatCurrency,
    required this.showFiatIsoCode,
    required this.formattedAssetTitle,
    this.languageCode,
    this.exchangeRate,
  });

  final Balance raw;
  final ExchangeRate? exchangeRate;

  final String availableBalance;
  final String secondAvailableBalance;
  final CryptoCurrency asset;
  final CryptoCurrency secondAsset;
  final FiatCurrency? fiatCurrency;
  final bool showFiatIsoCode;
  final String formattedAssetTitle;
  final String? languageCode;

  Money get combinedAvailableBalance =>
      raw.available + (raw.secondAvailable ?? Money.zero(raw.available.currency));

  String get fiatAvailableBalance => _asBalanceString(fiatAvailableBalanceRaw);

  String get fiatSecondAvailableBalance => _asBalanceString(fiatSecondAvailableBalanceRaw);

  Money? get fiatAvailableBalanceRaw => exchangeRate?.convert(raw.available);

  Money? get fiatAdditionalBalanceRaw => exchangeRate?.convert(raw.unavailable);

  Money? get fiatFrozenBalanceRaw => raw.frozen != null ? exchangeRate?.convert(raw.frozen!) : null;

  Money? get fiatSecondAvailableBalanceRaw =>
      raw.secondAvailable != null ? exchangeRate?.convert(raw.secondAvailable!) : null;

  Money? get fiatSecondAdditionalBalanceRaw =>
      raw.secondUnavailable != null ? exchangeRate?.convert(raw.secondUnavailable!) : null;

  Money? get combinedFiatAvailableBalance => fiatCurrency != null
      ? (fiatAvailableBalanceRaw ?? Money.zero(fiatCurrency!)) +
            (fiatSecondAvailableBalanceRaw ?? Money.zero(fiatCurrency!))
      : null;

  String _asBalanceString(Money? amount) {
    final currency = fiatCurrency;
    if (amount == null || currency == null) return "";

    final doubleAmount = double.tryParse(amount.toString()) ?? 0;
    final number = doubleAmount > 0 && doubleAmount < 0.01
        ? "< ${"0.01".withLocalSeperator(languageCode)}"
        : amount.toLocalStringWithPrecision(trimZeros: false, locale: languageCode);
    return currency.formatFor(number, isoCode: showFiatIsoCode);
  }
}

class BalanceViewModel = BalanceViewModelBase with _$BalanceViewModel;

abstract class BalanceViewModelBase with Store {
  BalanceViewModelBase(
      {required this.appStore, required this.settingsStore, required this.fiatConversionStore})
      : isReversing = false,
        isShowCard = appStore.wallet?.walletInfo.isShowIntroCakePayCard ?? false,
        wallet = appStore.wallet! {
    reaction((_) => appStore.wallet, (wallet) {
      _onWalletChange(wallet);
      _checkMweb();
    });

    _checkMweb();

    reaction((_) => settingsStore.mwebAlwaysScan, (_) => _checkMweb());
  }

  void _checkMweb() {
    if (wallet.type == WalletType.litecoin) {
      mwebEnabled = bitcoin!.getMwebEnabled(wallet);
    }
  }

  final AppStore appStore;
  final SettingsStore settingsStore;
  final FiatConversionStore fiatConversionStore;

  @observable
  bool isReversing;

  @observable
  WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo> wallet;

  @computed
  double get price {
    final price = fiatConversionStore.prices[appStore.wallet!.currency];

    // price should update on next fetch:
    if (price == null) return 0;

    return price;
  }

  @computed
  BalanceDisplayMode get savedDisplayMode => settingsStore.balanceDisplayMode;

  @computed
  bool get isFiatDisabled => settingsStore.fiatApiMode == FiatApiMode.disabled;

  @computed
  bool get isHomeScreenSettingsEnabled =>
      isEVMCompatibleChain(wallet.type) ||
      [WalletType.solana, WalletType.tron, WalletType.zano].contains(wallet.type);

  @computed
  bool get isEVMCompatible => isEVMCompatibleChain(wallet.type);

  @computed
  bool get hasAccounts => wallet is AccountWallet && wallet.hasAccountsSupport;

  @computed
  SortBalanceBy get sortBalanceBy => settingsStore.sortBalanceBy;

  @computed
  bool get pinNativeToken => settingsStore.pinNativeTokenAtTop;

  @computed
  String get asset {
    if (isEVMCompatibleChain(wallet.type)) {
      final currentChain = evm!.getCurrentChain(wallet);
      if (currentChain != null) {
        return currentChain.name;
      }

      return walletTypeToString(wallet.type);
    }

    final typeFormatted = walletTypeToString(wallet.type);

    switch (wallet.type) {
      case WalletType.haven:
        return '$typeFormatted Assets';
      default:
        return typeFormatted;
    }
  }

  @computed
  BalanceDisplayMode get displayMode {
    if (isReversing) {
      if (savedDisplayMode == BalanceDisplayMode.hiddenBalance) {
        return BalanceDisplayMode.displayableBalance;
      } else {
        return BalanceDisplayMode.hiddenBalance;
      }
    }

    return savedDisplayMode;
  }

  @computed
  String get availableBalanceLabel {
    if (displayMode == BalanceDisplayMode.hiddenBalance) {
      return S.current.show_balance;
    } else {
      return S.current.xmr_available_balance;
    }
  }

  @computed
  String get additionalBalanceLabel {
    switch (wallet.type) {
      case WalletType.haven:
      case WalletType.ethereum:
      case WalletType.polygon:
      case WalletType.base:
      case WalletType.arbitrum:
      case WalletType.bsc:
      case WalletType.robinhood:
      case WalletType.solana:
      case WalletType.tron:
        return S.current.xmr_full_balance;
      case WalletType.nano:
      case WalletType.banano:
        return S.current.receivable_balance;
      default:
        return S.current.unconfirmed;
    }
  }

  @computed
  String get secondAvailableBalanceLabel {
    switch (wallet.type) {
      case WalletType.litecoin:
        return S.current.mweb_confirmed;
      case WalletType.pivx:
        return S.current.shielded;
      default:
        return S.current.confirmed;
    }
  }

  @computed
  String get secondAdditionalBalanceLabel {
    switch (wallet.type) {
      case WalletType.litecoin:
        return S.current.mweb_unconfirmed;
      case WalletType.pivx:
        return S.current.shielded_unconfirmed;
      default:
        return S.current.unconfirmed;
    }
  }

  Money additionalBalance(CryptoCurrency cryptoCurrency) {
    final balance = _currencyBalance(cryptoCurrency);

    if (displayMode == BalanceDisplayMode.hiddenBalance || balance.unavailable.isZero)
      return Money.zero(cryptoCurrency);

    return balance.unavailable;
  }

  @computed
  Map<CryptoCurrency, BalanceRecord> get balances {
    return wallet.balance.map((key, value) {
      var secondAsset = key == CryptoCurrency.ltc ? CryptoCurrency.ltcmweb : key;

      final price = key.isPotentialScam
          ? 0.0
          : fiatConversionStore.prices[key == CryptoCurrency.btcln ? CryptoCurrency.btc : key] ?? 0;

      // if (price == null) {
      //   throw Exception('Price is null for: $key');
      // }

      final exchangeRate = isFiatDisabled ? null : _fiatExchangeRate(key, price);

      return MapEntry(
        key,
        BalanceRecord(
          raw: value,
          exchangeRate: exchangeRate,
          availableBalance: _getFormattedCryptoAmount(value.available),
          secondAvailableBalance: _getFormattedCryptoAmount(value.secondAvailable),
          asset: key,
          secondAsset: secondAsset,
          fiatCurrency: isFiatDisabled ? null : settingsStore.fiatCurrency,
          showFiatIsoCode: settingsStore.showFiatIsoCode,
          formattedAssetTitle: _formatterAsset(key),
          languageCode: settingsStore.languageCode,
        ),
      );
    });
  }

  @observable
  bool mwebEnabled = false;

  bool hasAdditionalBalance(CryptoCurrency currency) {
    final isWalletTypeActivated = _hasAdditionalBalanceForWalletType(wallet.type);
    final isNotZeroAmount = !additionalBalance(currency).isZero;

    return isWalletTypeActivated && isNotZeroAmount;
  }

  @computed
  bool get hasSecondAdditionalBalance {
    if (wallet.type == WalletType.litecoin && mwebEnabled) {
      return (wallet.balance[CryptoCurrency.ltc]?.secondUnavailable ?? 0) != 0;
    } else if (wallet.type == WalletType.bitcoin) {
      return (wallet.balance[CryptoCurrency.btc]?.secondUnavailable ?? 0) != 0;
    } else if (wallet.type == WalletType.pivx) {
      return (wallet.balance[CryptoCurrency.pivx]?.secondUnavailable ?? 0) != 0;
    }
    return false;
  }

  @computed
  bool get hasSecondAvailableBalance {
    switch (wallet.type) {
      case WalletType.bitcoin:
        return true;
      case WalletType.litecoin:
        return mwebEnabled;
      case WalletType.pivx:
        return true;
      default:
        return false;
    }
  }

  bool _hasAdditionalBalanceForWalletType(WalletType type) => [
        WalletType.monero,
        WalletType.wownero,
        WalletType.zano,
        WalletType.decred,
        WalletType.zcash
      ].contains(type);

  String _getFormattedCryptoAmount(Money? amount) {
    if (amount == null) return "";

    return appStore.amountParsingProxy
        .asDisplayString(amount)
        .withLocalSeperator(settingsStore.languageCode);
  }

  @computed
  List<BalanceRecord> get formattedBalances {
    final balance = balances.values.toList();

    balance.sort((BalanceRecord a, BalanceRecord b) {
      if (wallet.currency == CryptoCurrency.xhv) {
        if (b.asset == CryptoCurrency.xhv) return 1;

        if (b.asset == CryptoCurrency.xusd) {
          if (a.asset == CryptoCurrency.xhv) return -1;
          return 1;
        }

        if (b.asset == CryptoCurrency.xbtc) return 1;
        if (b.asset == CryptoCurrency.xeur) return 1;

        return 0;
      }

      if (pinNativeToken) {
        if (b.asset == wallet.currency) return 1;
        if (a.asset == wallet.currency) return -1;
      }

      final isTokenWallet = isEVMCompatibleChain(wallet.type) || wallet.type == WalletType.solana;

      if (isTokenWallet) {
        final aIsToken = a.asset is Erc20Token || a.asset is SPLToken;
        final bIsToken = b.asset is Erc20Token || b.asset is SPLToken;

        final aHasBalance = !a.raw.available.isZero;
        final bHasBalance = !b.raw.available.isZero;

        // Adding this so tokens with balance come before tokens without balance
        if (aIsToken && bIsToken) {
          if (aHasBalance && !bHasBalance) return -1;
          if (!aHasBalance && bHasBalance) return 1;
        }
      }

      switch (sortBalanceBy) {
        case SortBalanceBy.FiatBalance:
          final zero = Money.zero(settingsStore.fiatCurrency);

          return (b.fiatAvailableBalanceRaw ?? zero).compareTo(a.fiatAvailableBalanceRaw ?? zero);
        case SortBalanceBy.GrossBalance:
          return double.parse(b.raw.available.toString())
              .compareTo(double.parse(a.raw.available.toString()));
        case SortBalanceBy.Alphabetical:
          return a.asset.title.compareTo(b.asset.title);
      }
    });

    return balance;
  }

  BalanceRecord? getMainBalanceRecord(bool lightningMode) {
    if (lightningMode) {
      return formattedBalances.where((item) => item.asset == CryptoCurrency.btcln).firstOrNull;
    }

    if (wallet.walletInfo.favoriteTokenAddress != null) {
      return formattedBalances.firstWhereOrNull((item) =>
              (getTokenAddressBasedOnWallet(item.asset) ==
                  wallet.walletInfo.favoriteTokenAddress)) ??
          formattedBalances.elementAtOrNull(0);
    }

    return formattedBalances.elementAtOrNull(0);
  }

  String? getTokenAddressBasedOnWallet(CryptoCurrency asset) {
    if (wallet.type == WalletType.tron && asset is TronToken) {
      return tron!.getTokenAddress(asset);
    }

    if (wallet.type == WalletType.solana && asset is SPLToken) {
      return solana!.getTokenAddress(asset);
    }

    if (isEVMCompatibleChain(wallet.type) && asset is Erc20Token) {
      return evm!.getTokenAddress(asset);
    }

    if (wallet.type == WalletType.zano && asset is ZanoAsset) {
      return zano!.getZanoAssetAddress(asset);
    }

    return null;
  }

  @computed
  bool get showCombinedBalance {
    if (wallet.type == WalletType.bitcoin) return false;
    if (balances.values.length == 1) return false;

    return wallet.walletInfo.showCombinedBalance;
  }

  @computed
  Money get combinedFiatBalance {
    double ret = 0.0;
    for (final curr in wallet.balance.keys) {
      final record = wallet.balance[curr]!;
      final available = record.available - (record.secondAvailable ?? Money.zero(curr));
      final price = fiatConversionStore.prices[curr] ?? 0;
      ret += double.tryParse(calculateFiatAmount(price: price, cryptoAmount: available.toString())
              .replaceAll(",", "")) ??
          0;
    }
    return Money.parse(ret.toStringAsFixed(2), settingsStore.fiatCurrency);
  }

  Balance _currencyBalance(CryptoCurrency cryptoCurrency) {
    final balance = wallet.balance[cryptoCurrency];

    if (balance == null) throw BadCurrencyException('No balance for ${wallet.currency}', wallet.currency);

    return balance;
  }

  @observable
  bool isShowCard;

  ReactionDisposer? _onCurrentWalletChangeReaction;

  @action
  void _onWalletChange(
      WalletBase<Balance, TransactionHistoryBase<TransactionInfo>, TransactionInfo>? wallet) {
    if (wallet == null) return;

    this.wallet = wallet;
    _onCurrentWalletChangeReaction?.reaction.dispose();
    isShowCard = wallet.walletInfo.isShowIntroCakePayCard;
  }

  @action
  Future<void> disableIntroCakePayCard() async {
    const cardDisplayStatus = false;
    wallet.walletInfo.showIntroCakePayCard = cardDisplayStatus;
    await wallet.walletInfo.save();
    isShowCard = cardDisplayStatus;
  }

  @action
  void switchBalanceValue() {
    if (settingsStore.balanceDisplayMode == BalanceDisplayMode.displayableBalance) {
      settingsStore.balanceDisplayMode = BalanceDisplayMode.hiddenBalance;
      settingsStore.balanceHideCounter++;
    } else {
      settingsStore.balanceDisplayMode = BalanceDisplayMode.displayableBalance;
    }
  }

  Money? accountFiatBalance(AccountListItem account) {
    if (isFiatDisabled) {
      return null;
    }

    return _fiatExchangeRate(account.balance.currency, price).convert(account.balance);
  }

  ExchangeRate _fiatExchangeRate(Currency base, double price) {
    final fiatCurrency = settingsStore.fiatCurrency;
    final safePrice = price.isFinite && price > 0 ? price : 0.0;
    final priceString = safePrice.toString().contains("e")
        ? safePrice.toStringAsFixed(20)
        : safePrice.toString();

    return ExchangeRate.fromAmounts(
      Money.parse("1", base),
      Money.parse(priceString, fiatCurrency, strictParsing: false),
    );
  }

  String _formatterAsset(CryptoCurrency asset) {
    final assetString = asset.toString();
    if (wallet.type == WalletType.haven &&
        asset != CryptoCurrency.xhv &&
        assetString[0].toUpperCase() == 'X') {
      return assetString.replaceFirst('X', 'x');
    }

    return appStore.amountParsingProxy.getCryptoSymbol(asset);
  }
}

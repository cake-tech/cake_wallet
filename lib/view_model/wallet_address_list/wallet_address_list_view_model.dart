import "dart:core";
import "dart:developer" as dev;

import "package:cake_wallet/bitcoin/bitcoin.dart";
import "package:cake_wallet/core/amount_parsing_proxy.dart";
import "package:cake_wallet/core/fiat_conversion_service.dart";
import "package:cake_wallet/core/wallet_change_listener_view_model.dart";
import "package:cake_wallet/decred/decred.dart";
import "package:cake_wallet/entities/auto_generate_subaddress_status.dart";
import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/evm/evm.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/monero/monero.dart";
import "package:cake_wallet/reactions/wallet_connect.dart";
import "package:cake_wallet/reactions/wallet_utils.dart";
import "package:cake_wallet/solana/solana.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/store/dashboard/fiat_conversion_store.dart";
import "package:cake_wallet/tron/tron.dart";
import "package:cake_wallet/utils/list_item.dart";
import "package:cake_wallet/utils/qr_util.dart";
import "package:cake_wallet/view_model/wallet_address_list/wallet_account_list_header.dart";
import "package:cake_wallet/view_model/wallet_address_list/wallet_address_hidden_list_header.dart";
import "package:cake_wallet/view_model/wallet_address_list/wallet_address_list_header.dart";
import "package:cake_wallet/view_model/wallet_address_list/wallet_address_list_item.dart";
import "package:cake_wallet/view_model/wallet_address_list/wallet_address_util.dart";
import "package:cake_wallet/wownero/wownero.dart";
import "package:cake_wallet/zano/zano.dart";
import "package:cake_wallet/zcash/zcash.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/amount/money_double.dart";
import "package:cw_core/crypto_currency.dart";
import "package:cw_core/currency.dart";
import "package:cw_core/currency_for_wallet_type.dart";
import "package:cw_core/erc20_token.dart";
import "package:cw_core/payment_uris.dart";
import "package:cw_core/spl_token.dart";
import "package:cw_core/tron_token.dart";
import "package:cw_core/wallet_type.dart";
import "package:mobx/mobx.dart";

part "wallet_address_list_view_model.g.dart";

class WalletAddressListViewModel = WalletAddressListViewModelBase with _$WalletAddressListViewModel;

abstract class WalletAddressListViewModelBase extends WalletChangeListenerViewModel with Store {
  WalletAddressListViewModelBase({
    required super.appStore,
    required this.fiatConversionStore,
  })  : _baseItems = <ListItem>[],
        selectedCurrency = appStore.wallet!.currency,
        hasAccounts = [WalletType.monero, WalletType.wownero].contains(appStore.wallet!.type),
        _appStore = appStore,
        receivePageOption = appStore.wallet!.walletAddresses.walletInfo.addressPageType ?? "" {
    _init();
  }

  @computed
  int? get selectedChainId => wallet.chainId;

  @override
  void onWalletChange(wallet) {
    _init();

    selectedCurrency = wallet.currency;
    hasAccounts = [WalletType.monero, WalletType.wownero, WalletType.haven].contains(wallet.type);
  }

  final FiatConversionStore fiatConversionStore;
  final AppStore _appStore;

  double? _fiatRate;

  List<Currency> get currencies => [cryptoCurrency, ...FiatCurrency.all];

  List<Currency> get tokenCurrencies => wallet.balance.keys.toList();

  @observable
  CryptoCurrency? tokenCurrency;

  @computed
  CryptoCurrency get cryptoCurrency =>
      tokenCurrency ??
      (selectedCurrency is CryptoCurrency
          ? selectedCurrency as CryptoCurrency
          : type == WalletType.bitcoin && bitcoin!.hasSelectedLightning(wallet)
            ? CryptoCurrency.btcln
            : wallet.currency);

  @action
  void setTokenCurrency(Currency curr) {
    if (curr == CryptoCurrency.btcln) {
      tokenCurrency = null;
      selectedCurrency = CryptoCurrency.btcln;
      return;
    }
    if (curr == wallet.currency) {
      tokenCurrency = null;
      selectedCurrency = wallet.currency;
      return;
    }

    tokenCurrency = curr as CryptoCurrency;
    if (selectedCurrency is CryptoCurrency) {
      selectedCurrency = curr;
    }
  }

  String get buttonTitle {
    if (isElectrumWallet) {
      return S.current.addresses;
    }

    return hasAccounts ? S.current.accounts_subaddresses : S.current.addresses;
  }

  @observable
  Currency selectedCurrency;

  @observable
  String searchText = "";

  @computed
  int get selectedCurrencyIndex => currencies.indexOf(selectedCurrency);

  @computed
  int get tokenCurrencyIndex => tokenCurrency == null ? 0 : tokenCurrencies.indexOf(tokenCurrency!);

  @observable
  Money? _amount;

  @computed
  Money? get amount => _amount;

  // NOT PRECISE! just for display purposes.
  @computed
  Money? get fiatAmount {
    if (_amount == null) {
      return null;
    }

    if (selectedCurrency is FiatCurrency && selectedCurrency != fiatCurrency && _fiatRate != null) {
      return selectedCurrencyFiatAmount;
    }

    var _cryptoCurrency = cryptoCurrency;
    if (_cryptoCurrency == CryptoCurrency.btcln) {
      _cryptoCurrency = CryptoCurrency.btc;
    }

    if (!fiatConversionStore.prices.containsKey(_cryptoCurrency)) {
      return null;
    }
    final amount = double.tryParse(_amount.toString()) ?? 0;
    return (amount * fiatConversionStore.prices[_cryptoCurrency]!).toMoney(fiatCurrency);
  }

  @computed
  Money? get selectedCurrencyFiatAmount {
    if (_fiatRate == null) {
      return null;
    }
    final amount = double.tryParse(_amount.toString()) ?? 0;
    return (amount * _fiatRate!).toMoney(selectedCurrency);
  }

  @action
  Future<void> dismissInfobox() async {
    wallet.walletInfo.receiveInfoboxDismissed = true;
    await wallet.walletInfo.save();
  }

  bool get hasPayjoin =>
      wallet.type == WalletType.bitcoin &&
      !isLightning &&
      !isSilentPayments &&
      _appStore.settingsStore.usePayjoin &&
      payjoinEndpoint.isNotEmpty;

  AmountParsingProxy get amountParsingProxy => _appStore.amountParsingProxy;

  @computed
  FiatCurrency get fiatCurrency => _appStore.settingsStore.fiatCurrency;

  @computed
  bool get isFiatDisabled => _appStore.settingsStore.fiatApiMode == FiatApiMode.disabled;

  @computed
  WalletType get type => wallet.type;

  @computed
  WalletAddressListItem get address =>
      WalletAddressListItem(address: wallet.walletAddresses.address, isPrimary: false);

  final _hasSpendableCoins = Observable(false);

  @computed
  String get payjoinEndpoint => wallet.type == WalletType.bitcoin && _hasSpendableCoins.value
      ? bitcoin!.getPayjoinEndpoint(wallet)
      : "";

  @computed
  bool get isPayjoinUnavailable => payjoinEndpoint.isEmpty;

  @observable
  PaymentURI? _lnPaymentRequest;

  @computed
  PaymentURI get uri {
    final amount = _amount?.toStringWithPrecision() ?? "";
    if (tokenCurrency != null && isEVMCompatibleChain(wallet.type)) {
      final erc20Token = tokenCurrency! as Erc20Token;
      return ERC681URI(
        chainId: wallet.chainId ?? 1,
        address: wallet.walletAddresses.address,
        amount: amount,
        contractAddress: erc20Token.contractAddress,
        tokenDecimals: erc20Token.decimal,
      );
    }
    if (tokenCurrency is TronToken && wallet.type == WalletType.tron) {
      return TronURI(
        amount: amount,
        address: wallet.walletAddresses.address,
        contractAddress: (tokenCurrency! as TronToken).contractAddress,
      );
    }
    if (tokenCurrency is SPLToken && wallet.type == WalletType.solana) {
      return SolanaURI(
        amount: amount,
        address: wallet.walletAddresses.address,
        contractAddress: (tokenCurrency! as SPLToken).mintAddress,
      );
    }
    if (isLightning && _lnPaymentRequest != null) {
      return _lnPaymentRequest!;
    }
    return wallet.walletAddresses.getPaymentUri(amount);
  }

  bool get isPayjoinAvailable => _appStore.settingsStore.usePayjoin && !isPayjoinUnavailable && !isSilentPayments && !isLightning;

  @computed
  ObservableList<ListItem> get items => ObservableList<ListItem>()
    ..addAll(_baseItems)
    ..addAll(addressList);

  ObservableList<ListItem> _computeAddressList() {
    final addressList = ObservableList<ListItem>();

    if (wallet.type == WalletType.monero) {
      final primaryAddress = monero!.getSubaddressList(wallet).subaddresses.firstOrNull;
      final addressItems = monero!.getSubaddressList(wallet).subaddresses.map((subaddress) {
        final isPrimary = subaddress == primaryAddress;

        return WalletAddressListItem(
          id: subaddress.id,
          isPrimary: isPrimary,
          name: subaddress.label,
          address: subaddress.address,
          balance: Money.tryParse(subaddress.received ?? "", wallet.currency),
          txCount: subaddress.txCount,
        );
      });
      addressList.addAll(addressItems);
    }

    if (wallet.type == WalletType.wownero) {
      final primaryAddress = wownero!.getSubaddressList(wallet).subaddresses.first;
      final addressItems = wownero!.getSubaddressList(wallet).subaddresses.map((subaddress) {
        final isPrimary = subaddress == primaryAddress;

        return WalletAddressListItem(
          id: subaddress.id,
          isPrimary: isPrimary,
          name: subaddress.label,
          address: subaddress.address,
        );
      });
      addressList.addAll(addressItems);
    }

    if (isElectrumWallet) {
      if (bitcoin!.hasSelectedSilentPayments(wallet)) {
        final addressItems = bitcoin!.getSilentPaymentAddresses(wallet).map((address) {
          final isPrimary = address.id == 0;

          return WalletAddressListItem(
            id: address.id,
            isPrimary: isPrimary,
            name: address.name,
            address: address.address,
            txCount: address.txCount,
            balance: Money.fromInt(address.balance, walletTypeToCryptoCurrency(type)),
            isChange: address.isChange,
            derivationPath: address.derivationPath,
          );
        });
        addressList.addAll(addressItems);
        addressList.add(WalletAddressListHeader(title: S.current.received));

        final receivedAddressItems = bitcoin!.getSilentPaymentReceivedAddresses(wallet).map(
              (address) => WalletAddressListItem(
                id: address.id,
                isPrimary: false,
                name: address.name,
                address: address.address,
                txCount: address.txCount,
                balance: Money.fromInt(address.balance, walletTypeToCryptoCurrency(type)),
                isChange: address.isChange,
                isOneTimeReceiveAddress: true,
                derivationPath: address.derivationPath,
              ),
            );
        addressList.addAll(receivedAddressItems);
      } else {
        var addressItems = bitcoin!.getSubAddresses(wallet).map((subaddress) {
          final isPrimary = subaddress.id == 0;

          return WalletAddressListItem(
            id: subaddress.id,
            isPrimary: isPrimary,
            name: subaddress.name,
            address: subaddress.address,
            txCount: subaddress.txCount,
            balance: Money.fromInt(subaddress.balance, walletTypeToCryptoCurrency(type)),
            isChange: subaddress.isChange,
            isLegacyDerivation: subaddress.isLegacyDerivation,
            derivationPath: subaddress.derivationPath,
          );
        });

        // don't show all 1000+ mweb addresses:
        if (wallet.type == WalletType.litecoin && addressItems.length >= 1000) {
          // find the index of the last item with a txCount > 0
          final addressItemsList = addressItems.toList();
          int index = addressItemsList.lastIndexWhere((item) => (item.txCount ?? 0) > 0);
          if (index == -1) {
            index = 0;
          }
          // show only up to that index + 20:
          addressItems = addressItemsList.sublist(0, index + 20);
        }
        addressList.addAll(addressItems);
      }
    }

    if (isEVMCompatibleChain(wallet.type)) {
      final primaryAddress = evm!.getAddress(wallet);

      addressList.add(WalletAddressListItem(isPrimary: true, name: null, address: primaryAddress));
    }

    if (wallet.type == WalletType.solana) {
      final primaryAddress = solana!.getAddress(wallet);

      addressList.add(WalletAddressListItem(isPrimary: true, name: null, address: primaryAddress));
    }

    if (wallet.type == WalletType.nano) {
      addressList.add(
        WalletAddressListItem(
          isPrimary: true,
          name: null,
          address: wallet.walletAddresses.address,
        ),
      );
    }

    if (wallet.type == WalletType.tron) {
      final primaryAddress = tron!.getAddress(wallet);

      addressList.add(WalletAddressListItem(isPrimary: true, name: null, address: primaryAddress));
    }

    if (wallet.type == WalletType.decred) {
      final addrInfos = decred!.getAddressInfos(wallet);
      for (final info in addrInfos) {
        addressList.add(
          WalletAddressListItem(isPrimary: false, address: info.address, name: info.label),
        );
      }
    }

    if (wallet.type == WalletType.zcash) {
      final addrInfos = zcash!.getAddressInfos(wallet);
      for (final info in addrInfos) {
        addressList.add(
          WalletAddressListItem(isPrimary: false, address: info.address, name: info.label),
        );
      }
    }

    for (var i = 0; i < addressList.length; i++) {
      if (addressList[i] is! WalletAddressListItem) {
        continue;
      }
      final item = addressList[i] as WalletAddressListItem;
      item.isHidden = wallet.walletAddresses.hiddenAddresses.contains(item.address) ||
          (isElectrumWallet && item.isLegacyDerivation);
    }

    for (var i = 0; i < addressList.length; i++) {
      if (addressList[i] is! WalletAddressListItem) {
        continue;
      }
      (addressList[i] as WalletAddressListItem).isManual = wallet.walletAddresses.manualAddresses
          .contains((addressList[i] as WalletAddressListItem).address);
    }

    if (wallet.type == WalletType.zano) {
      final primaryAddress = zano!.getAddress(wallet);

      addressList.add(WalletAddressListItem(isPrimary: true, name: null, address: primaryAddress));
    }

    if (searchText.isNotEmpty) {
      return ObservableList.of(
        addressList.where((item) {
          if (item is WalletAddressListItem) {
            return item.address.toLowerCase().contains(searchText.toLowerCase());
          }
          return false;
        }),
      );
    }

    return addressList;
  }

  @computed
  ObservableList<ListItem> get addressList => _computeAddressList();

  List<ListItem> get forceRecomputeItems {
    // necessary because the addressList contains non-observable items
    final recomputed = <ListItem>[];
    recomputed.addAll(_baseItems);
    recomputed.addAll(_computeAddressList());
    return recomputed;
  }

  Future<void> toggleHideAddress(WalletAddressListItem item) async {
    if (item.isHidden) {
      item.isHidden = false;
      wallet.walletAddresses.hiddenAddresses.removeWhere((element) => element == item.address);
    } else {
      item.isHidden = true;
      wallet.walletAddresses.hiddenAddresses.add(item.address);
    }
    // update the address list:
    await wallet.walletAddresses.saveAddressesInBox();
    if (wallet.type == WalletType.monero) {
      await monero!
          .getSubaddressList(wallet)
          .update(wallet, accountIndex: wallet.currentAccountIndex);
    } else if (wallet.type == WalletType.wownero) {
      wownero!
          .getSubaddressList(wallet)
          .update(wallet, accountIndex: wallet.currentAccountIndex);
    }
  }

  @observable
  bool hasAccounts;


  @computed
  bool get hasTokensList => hasTokens(type);

  @computed
  String get walletTypeName => walletTypeToString(type);

  @computed
  bool get hasAddressList =>
      [
        WalletType.monero,
        WalletType.wownero,
        WalletType.haven,
        WalletType.bitcoinCash,
        WalletType.bitcoin,
        WalletType.litecoin,
        WalletType.decred,
        WalletType.dogecoin,
        WalletType.zcash,
      ].contains(wallet.type) &&
      !isLightning &&
      isZCashTransparent;

  @computed
  bool get hasAddressRotation => hasAddressList && wallet.type != WalletType.zcash;

  @computed
  bool get isElectrumWallet => [
        WalletType.bitcoin,
        WalletType.litecoin,
        WalletType.bitcoinCash,
        WalletType.dogecoin,
      ].contains(wallet.type);

  List<String> getWalletImages(int? chainId) {
    if (chainId != null) {
      switch (chainId) {
        case 1:
          return [
            "assets/new-ui/crypto_full_icons/ethereum.svg",
            "assets/images/usdc_icon.svg",
            "assets/images/usdt_wallet_icon.svg",
            "assets/images/deuro_icon.svg",
            "assets/images/more_tokens.svg",
          ];
        case 137:
          return [
            "assets/new-ui/crypto_full_icons/polygon.svg",
            "assets/images/eth_pol_icon.svg",
            "assets/images/usdc_icon.svg",
            "assets/images/usdt_wallet_icon.svg",
            "assets/images/more_tokens.svg",
          ];
        case 8453:
          return [
            "assets/new-ui/crypto_full_icons/ethereum.svg",
            "assets/images/usdc_icon.svg",
            "assets/images/more_tokens.svg",
          ];
        case 42161:
          return [
            "assets/new-ui/crypto_full_icons/arbitrum.svg",
            "assets/images/usdc_icon.svg",
            "assets/images/more_tokens.svg",
          ];
        case 56:
          return [
            "assets/new-ui/crypto_full_icons/bnb.svg",
            "assets/images/usdc_icon.svg",
            "assets/images/usdt_wallet_icon.svg",
            "assets/images/more_tokens.svg",
          ];
        case 4663:
          return [
            "assets/new-ui/crypto_full_icons/robinhood.svg",
            "assets/images/usdg_icon.png",
            "assets/images/more_tokens.svg",
          ];
        default:
          return [
            "assets/new-ui/crypto_full_icons/ethereum.svg",
            "assets/images/usdc_icon.svg",
            "assets/images/usdt_wallet_icon.svg",
          ];
      }
    }

    switch (wallet.type) {
      case WalletType.solana:
        return [
          "assets/images/sol_icon.svg",
          "assets/images/usdc_icon.svg",
          "assets/images/usdt_wallet_icon.svg",
          "assets/images/more_tokens.svg",
        ];
      case WalletType.tron:
        return [
          "assets/images/trx_icon.svg",
          "assets/images/usdc_icon.svg",
          "assets/images/usdt_wallet_icon.svg",
          "assets/images/more_tokens.svg",
        ];
      case WalletType.zano:
        return [
          "assets/images/zano_icon.svg",
          "assets/images/more_tokens.svg",
        ];
      default:
        return [];
    }
  }

  @computed
  String get qrImage {
    if (isLightning) {
      return "assets/images/btc_chain_qr_lightning.svg";
    }
    return getQrImage(type);
  }

  @computed
  String get monoImage => getChainMonoImage(type);

  @computed
  bool get isBalanceAvailable => isElectrumWallet;

  @computed
  bool get isReceivedAvailable => [WalletType.monero, WalletType.wownero].contains(wallet.type);

  @computed
  bool get isSilentPayments =>
      wallet.type == WalletType.bitcoin && bitcoin!.hasSelectedSilentPayments(wallet);

  @computed
  bool get isLightning =>
      wallet.type == WalletType.bitcoin &&
      (selectedCurrency == CryptoCurrency.btcln || bitcoin!.hasSelectedLightning(wallet));

  @computed
  bool get isZCashTransparent {
    if (wallet.type != WalletType.zcash) {
      return true;
    }
    receivePageOption;
    return wallet.type == WalletType.zcash && zcash!.hasSelectedTransparentAddress(wallet);
  }

  @observable
  String receivePageOption;

  @computed
  bool get isBitcoinViewOnly =>
      wallet.type == WalletType.bitcoin &&
      (bitcoin!.getWalletKeys(wallet)["privateKey"] ?? "").isEmpty;

  @computed
  bool get isAutoGenerateSubaddressEnabled =>
      _appStore.settingsStore.autoGenerateSubaddressStatus !=
          AutoGenerateSubaddressStatus.disabled &&
      !isSilentPayments;

  @computed
  bool get showAddManualAddresses =>
      !isAutoGenerateSubaddressEnabled ||
      [WalletType.monero, WalletType.wownero].contains(wallet.type);

  List<ListItem> _baseItems;


  @action
  void setAddress(WalletAddressListItem address) =>
      wallet.walletAddresses.address = address.address;

  @observable
  bool isRotatingAddress = false;

  @action
  Future<void> rotateAddress() async {
    if (isRotatingAddress) {
      return;
    }
    try {
      isRotatingAddress = true;
      await createNewAddress(wallet, "");
      wallet.walletAddresses.address = addressList.whereType<WalletAddressListItem>().last.address;
    } finally {
      isRotatingAddress = false;
    }
  }

  @action
  Future<void> setAddressType(dynamic option) async {
    receivePageOption = option.toString();
    if ([WalletType.bitcoin, WalletType.litecoin].contains(wallet.type)) {
      await bitcoin!.setAddressType(wallet, option);
    }
    if (wallet.type == WalletType.zcash) {
      await zcash!.setAddressType(wallet, option);
    }
  }

  void _init() {
    _baseItems = [];

    runInAction(() => _hasSpendableCoins.value = false);
    if (wallet.type == WalletType.bitcoin) {
      final current = wallet;
      bitcoin!.isPayjoinAvailable(current).then((value) {
        if (wallet == current) {
          runInAction(() => _hasSpendableCoins.value = value);
        }
      }).ignore();
    }

    if (wallet.walletAddresses.hiddenAddresses.isNotEmpty) {
      _baseItems.add(WalletAddressHiddenListHeader());
    }

    if ([
      WalletType.monero,
      WalletType.wownero,
      WalletType.haven,
    ].contains(wallet.type)) {
      _baseItems.add(WalletAccountListHeader());
    }

    if (![WalletType.nano, WalletType.banano].contains(wallet.type)) {
      _baseItems.add(WalletAddressListHeader());
    }
    if (wallet.isEnabledAutoGenerateSubaddress) {
      wallet.walletAddresses.address = wallet.walletAddresses.latestAddress;
    }

    // reaction((_) => amount, (_) => refreshUri());
    // reaction((_) => address, (_) => refreshUri());
  }

  @action
  void selectCurrency(Currency currency) {
    selectedCurrency = currency;

    if (currency is FiatCurrency && _appStore.settingsStore.fiatCurrency != currency) {
      var _cryptoCurrency = cryptoCurrency;
      if (_cryptoCurrency == CryptoCurrency.btcln) {
        _cryptoCurrency = CryptoCurrency.btc;
      }

      dev.log("Requesting Fiat rate for $_cryptoCurrency-$currency");
      FiatConversionService.fetchPrice(
        crypto: _cryptoCurrency,
        fiat: currency,
        torOnly: _appStore.settingsStore.fiatApiMode == FiatApiMode.torOnly,
      ).then((value) {
        dev.log("Received Fiat rate 1 $_cryptoCurrency = $value $currency");
        _fiatRate = value;
        _convertAmountToCrypto();
      });
    }
  }

  String lightningMemo = "";

  @action
  void changeAmount(Money? amount, {String memo = ""}) {
    if (selectedCurrency is FiatCurrency) {
      _amount = amount;
      _convertAmountToCrypto();
    } else if (selectedCurrency is CryptoCurrency) {
      _amount = amount;
    }
    if (isLightning) {
      lightningMemo = memo.trim();
      wallet.walletAddresses
          .getPaymentRequestUri(_amount?.toString() ?? "", description: lightningMemo)
          .then((uri) => _lnPaymentRequest = uri);
    }
  }

  @action
  void updateSearchText(String text) {
    searchText = text;
  }

  @action
  void _convertAmountToCrypto() {
    var _cryptoCurrency = cryptoCurrency;
    if (_cryptoCurrency == CryptoCurrency.btcln) {
      _cryptoCurrency = CryptoCurrency.btc;
    }
    final fiatRate = _fiatRate ?? (fiatConversionStore.prices[_cryptoCurrency] ?? 0.0);

    if (fiatRate <= 0.0) {
      dev.log("Invalid Fiat Rate $fiatRate");
      _amount = null;
      return;
    }

    try {
      final crypto = (double.parse(_amount.toString()) / fiatRate).toMoney(cryptoCurrency);
      if (_amount != crypto) {
        _amount = crypto;
      }
    } catch (e) {
      _amount = null;
    }
  }

  @action
  void deleteAddress(ListItem item) {
    if (wallet.type == WalletType.bitcoin && item is WalletAddressListItem) {
      bitcoin!.deleteSilentPaymentAddress(wallet, item.address);
    }
  }
}

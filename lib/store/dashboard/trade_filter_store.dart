import 'package:cake_wallet/exchange/exchange_provider_description.dart';
import "package:cake_wallet/monero/monero.dart";
import 'package:cake_wallet/view_model/dashboard/trade_list_item.dart';
import 'package:cw_core/wallet_base.dart';
import 'package:mobx/mobx.dart';

part 'trade_filter_store.g.dart';

class TradeFilterStore = TradeFilterStoreBase with _$TradeFilterStore;

abstract class TradeFilterStoreBase with Store {
  TradeFilterStoreBase()
      : displayXMRTO = true,
        displayChangeNow = true,
        displaySideShift = true,
        displayMorphToken = true,
        displaySimpleSwap = true,
        displayTrocador = true,
        displayExolix = true,
        displayChainflip = true,
        displayThorChain = true,
        displayWhyNot = true,
        displayStealthEx = true,
        displayXOSwap = true,
        displaySwapTrade = true,
        displaySwapXyz = true,
        displayNearIntents = true,
        displayJupiter = true,
        displayFlashnet = true,
        displayPegaroute = true,
        displayPegarouteCex = true;

  @observable
  bool displayXMRTO;

  @observable
  bool displayChangeNow;

  @observable
  bool displaySideShift;

  @observable
  bool displayMorphToken;

  @observable
  bool displaySimpleSwap;

  @observable
  bool displayTrocador;

  @observable
  bool displayExolix;

  @observable
  bool displayChainflip;

  @observable
  bool displayThorChain;

  @observable
  bool displayWhyNot;

  @observable
  bool displayStealthEx;

  @observable
  bool displayXOSwap;

  @observable
  bool displaySwapTrade;

  @observable
  bool displaySwapXyz;
  @observable
  bool displayNearIntents;

  @observable
  bool displayJupiter;

  @observable
  bool displayFlashnet;

  @observable
  bool displayPegaroute;

  @observable
  bool displayPegarouteCex;

  @computed
  int get enabledProvidersCount => [
        displayChangeNow,
        displaySideShift,
        displaySimpleSwap,
        displayTrocador,
        displayExolix,
        displayChainflip,
        displayThorChain,
        displayWhyNot,
        displayStealthEx,
        displayXOSwap,
        displaySwapTrade,
        displaySwapXyz,
        displayNearIntents,
        displayJupiter,
        displayFlashnet,
        displayPegaroute,
        displayPegarouteCex
      ].where((item) => item).length;

  @computed
  bool get displayAllTrades =>
      displayChangeNow &&
      displaySideShift &&
      displaySimpleSwap &&
      displayTrocador &&
      displayExolix &&
      displayChainflip &&
      displayThorChain &&
      displayWhyNot &&
      displayStealthEx &&
      displayXOSwap &&
      displaySwapTrade &&
      displaySwapXyz &&
      displayNearIntents &&
      displayJupiter &&
      displayFlashnet &&
      displayPegaroute &&
      displayPegarouteCex;

  @action
  void toggleDisplayExchange(ExchangeProviderDescription provider) {
    switch (provider) {
      case ExchangeProviderDescription.changeNow:
        displayChangeNow = !displayChangeNow;
        break;
      case ExchangeProviderDescription.sideShift:
        displaySideShift = !displaySideShift;
        break;
      case ExchangeProviderDescription.simpleSwap:
        displaySimpleSwap = !displaySimpleSwap;
        break;
      case ExchangeProviderDescription.xmrto:
        displayXMRTO = !displayXMRTO;
        break;
      case ExchangeProviderDescription.morphToken:
        displayMorphToken = !displayMorphToken;
        break;
      case ExchangeProviderDescription.trocador:
        displayTrocador = !displayTrocador;
        break;
      case ExchangeProviderDescription.exolix:
        displayExolix = !displayExolix;
        break;
      case ExchangeProviderDescription.chainflip:
        displayChainflip = !displayChainflip;
        break;
      case ExchangeProviderDescription.thorChain:
        displayThorChain = !displayThorChain;
        break;
      case ExchangeProviderDescription.whyNot:
        displayWhyNot = !displayWhyNot;
        break;
      case ExchangeProviderDescription.stealthEx:
        displayStealthEx = !displayStealthEx;
        break;
      case ExchangeProviderDescription.xoSwap:
        displayXOSwap = !displayXOSwap;
        break;
      case ExchangeProviderDescription.swapTrade:
        displaySwapTrade = !displaySwapTrade;
        break;
      case ExchangeProviderDescription.swapsXyz:
        displaySwapXyz = !displaySwapXyz;
        break;
      case ExchangeProviderDescription.nearIntents:
        displayNearIntents = !displayNearIntents;
        break;
      case ExchangeProviderDescription.jupiter:
        displayJupiter = !displayJupiter;
        break;
      case ExchangeProviderDescription.flashnet:
        displayFlashnet = !displayFlashnet;
        break;
      case ExchangeProviderDescription.pegaroute:
        displayPegaroute = !displayPegaroute;
        break;
      case ExchangeProviderDescription.pegarouteCex:
        displayPegarouteCex = !displayPegarouteCex;
        break;
      case ExchangeProviderDescription.all:
        if (displayAllTrades) {
          displayChangeNow = false;
          displaySideShift = false;
          displayXMRTO = false;
          displayMorphToken = false;
          displaySimpleSwap = false;
          displayTrocador = false;
          displayExolix = false;
          displayChainflip = false;
          displayThorChain = false;
          displayWhyNot = false;
          displayStealthEx = false;
          displayXOSwap = false;
          displaySwapTrade = false;
          displaySwapXyz = false;
          displayNearIntents = false;
          displayJupiter = false;
          displayFlashnet = false;
          displayPegaroute = false;
          displayPegarouteCex = false;
        } else {
          displayChangeNow = true;
          displaySideShift = true;
          displayXMRTO = true;
          displayMorphToken = true;
          displaySimpleSwap = true;
          displayTrocador = true;
          displayExolix = true;
          displayChainflip = true;
          displayThorChain = true;
          displayWhyNot = true;
          displayStealthEx = true;
          displayXOSwap = true;
          displaySwapTrade = true;
          displaySwapXyz = true;
          displayNearIntents = true;
          displayJupiter = true;
          displayFlashnet = true;
          displayPegaroute = true;
          displayPegarouteCex = true;
        }
        break;
    }
  }

  List<TradeListItem> filtered({required List<TradeListItem> trades, required WalletBase wallet}) {
    final _trades = trades.where((item) {
      return item.trade.walletId == wallet.id && isTradeInAccount(item, wallet);
    }).toList();
    final needToFilter = !displayAllTrades;

    return needToFilter
        ? _trades
            .where((item) =>
                (displayXMRTO && item.trade.provider == ExchangeProviderDescription.xmrto) ||
                (displaySideShift &&
                    item.trade.provider == ExchangeProviderDescription.sideShift) ||
                (displayChangeNow &&
                    item.trade.provider == ExchangeProviderDescription.changeNow) ||
                (displayMorphToken &&
                    item.trade.provider == ExchangeProviderDescription.morphToken) ||
                (displaySimpleSwap &&
                    item.trade.provider == ExchangeProviderDescription.simpleSwap) ||
                (displayTrocador && item.trade.provider == ExchangeProviderDescription.trocador) ||
                (displayExolix && item.trade.provider == ExchangeProviderDescription.exolix) ||
                (displayChainflip &&
                    item.trade.provider == ExchangeProviderDescription.chainflip) ||
                (displayThorChain &&
                    item.trade.provider == ExchangeProviderDescription.thorChain) ||
                (displayWhyNot &&
                    item.trade.provider == ExchangeProviderDescription.whyNot) ||
                (displayStealthEx &&
                    item.trade.provider == ExchangeProviderDescription.stealthEx) ||
                (displayXOSwap && item.trade.provider == ExchangeProviderDescription.xoSwap) ||
                (displaySwapTrade &&
                    item.trade.provider == ExchangeProviderDescription.swapTrade) ||
                (displaySwapXyz && item.trade.provider == ExchangeProviderDescription.swapsXyz) ||
                (displayNearIntents &&
                    item.trade.provider == ExchangeProviderDescription.nearIntents) ||
                (displayJupiter && item.trade.provider == ExchangeProviderDescription.jupiter) ||
                (displayFlashnet && item.trade.provider == ExchangeProviderDescription.flashnet) ||
                (displayPegaroute && item.trade.provider == ExchangeProviderDescription.pegaroute) ||
                (displayPegarouteCex &&
                    item.trade.provider == ExchangeProviderDescription.pegarouteCex))
            .toList()
        : _trades;
  }

  bool isTradeInAccount(TradeListItem item, WalletBase wallet) => switch (wallet.type) {
    _ when item.trade.accountIndex == -1 =>
      item.trade.fromWalletAddress == null ||
          wallet.walletAddresses.containsAddress(item.trade.fromWalletAddress!),
        .monero || .bitcoin => item.trade.accountIndex == wallet.currentAccountIndex,
    _ => true,
  };
}

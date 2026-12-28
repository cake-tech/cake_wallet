import 'dart:async';

import 'package:cake_wallet/exchange/exchange_provider_description.dart';
import 'package:cake_wallet/exchange/provider/chainflip/chainflip_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/changenow/changenow_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/exolix/exolix_exchange_provider.dart';
import "package:cake_wallet/exchange/provider/flashnet/flashnet_exchange_provider.dart";
import 'package:cake_wallet/exchange/provider/jupiter/jupiter_exchange_provider.dart';
import "package:cake_wallet/exchange/provider/near_intents/near_intents_exchange_provider.dart";
import "package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart";
import 'package:cake_wallet/exchange/provider/swapsxyz/swapsxyz_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/swaptrade/swaptrade_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/stealthex/stealthex_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/trocador/trocador_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/whynot/whynot_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/xoswap/xoswap_exchange_provider.dart';
import 'package:cake_wallet/exchange/trade.dart';
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/src/screens/trade_details/track_trade_list_item.dart';
import 'package:cake_wallet/src/screens/trade_details/trade_details_list_card.dart';
import 'package:cake_wallet/src/screens/trade_details/trade_details_status_item.dart';
import 'package:cake_wallet/src/screens/trade_details/trade_provider_unsupported_item.dart';
import 'package:cake_wallet/src/screens/transaction_details/standart_list_item.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/utils/date_formatter.dart';
import 'package:cake_wallet/utils/show_bar.dart';
import "package:cw_core/crypto_currency.dart";
import 'package:cw_core/utils/print_verbose.dart';
import 'package:flutter/services.dart';
import 'package:mobx/mobx.dart';
import 'package:url_launcher/url_launcher.dart';

part 'trade_details_view_model.g.dart';

class TradeDetailsViewModel = TradeDetailsViewModelBase with _$TradeDetailsViewModel;

abstract class TradeDetailsViewModelBase with Store {
  TradeDetailsViewModelBase({
    required Trade tradeForDetails,
    required this.appStore,
  })  : items = ObservableList<StandartListItem>(),
        trade = tradeForDetails {
    switch (trade.provider) {
      case ExchangeProviderDescription.changeNow:
        _provider = ChangeNowExchangeProvider(settingsStore: appStore.settingsStore);
        break;
      case ExchangeProviderDescription.trocador:
        _provider = TrocadorExchangeProvider();
        break;
      case ExchangeProviderDescription.exolix:
        _provider = ExolixExchangeProvider();
        break;

      case ExchangeProviderDescription.swapTrade:
        _provider = SwapTradeExchangeProvider();
      case ExchangeProviderDescription.whyNot:
        _provider = WhyNotExchangeProvider();
        break;
      case ExchangeProviderDescription.stealthEx:
        _provider = StealthExExchangeProvider();
        break;
      case ExchangeProviderDescription.chainflip:
        _provider = ChainflipExchangeProvider();
        break;
      case ExchangeProviderDescription.xoSwap:
        _provider = XOSwapExchangeProvider();
        break;
      case ExchangeProviderDescription.swapsXyz:
        _provider = SwapsXyzExchangeProvider(settingsStore: appStore.settingsStore);
        break;
      case ExchangeProviderDescription.jupiter:
        _provider = JupiterExchangeProvider();
        break;
      case ExchangeProviderDescription.nearIntents:
        _provider = NearIntentsExchangeProvider();
        break;
      case .flashnet:
        _provider = FlashnetExchangeProvider();
      case ExchangeProviderDescription.pegaroute:
        _provider = PegarouteExchangeProvider(
          description: ExchangeProviderDescription.pegaroute,
          routeProviders: PegarouteExchangeProvider.decentralisedRouteProviders,
        );
      case ExchangeProviderDescription.pegarouteCex:
        _provider = PegarouteExchangeProvider(
          description: ExchangeProviderDescription.pegarouteCex,
          routeProviders: PegarouteExchangeProvider.cexRouteProviders,
        );
      case ExchangeProviderDescription.xmrto:
      case ExchangeProviderDescription.morphToken:
      case ExchangeProviderDescription.sideShift:
      case ExchangeProviderDescription.simpleSwap:
      case ExchangeProviderDescription.all:
      case ExchangeProviderDescription.thorChain:
        _provider = null;
    }

    _updateItems();

    if (_provider != null) {
      _updateTrade();
      timer = Timer.periodic(Duration(seconds: 20), (_) async => _updateTrade());
    }
  }

  static String? getTrackUrl(ExchangeProviderDescription provider, Trade trade) =>
      switch (provider) {
            .changeNow => 'https://changenow.io/exchange/txs/${trade.id}',
            .sideShift => 'https://sideshift.ai/orders/${trade.id}',
            .simpleSwap => 'https://simpleswap.io/exchange?id=${trade.id}',
            .trocador => 'https://trocador.app/en/checkout/${trade.id}',
            .exolix => 'https://exolix.com/transaction/${trade.id}',
            .thorChain => 'https://track.ninerealms.com/${trade.id}',
            .swapTrade => 'https://swaptrade.io/send/${trade.id}',
            .whyNot => "https://receipt.whynot.exchange/${trade.id}",
            .stealthEx => 'https://stealthex.io/exchange/?id=${trade.id}',
            .chainflip => 'https://scan.chainflip.io/channels/${trade.id}',
            .xoSwap => 'https://orders.xoswap.com/${trade.id}',
            .swapsXyz => 'https://scan.swaps.xyz/transactions/${trade.id}',
            .jupiter => 'https://solscan.io/tx/${trade.txId}',
            .nearIntents => 'https://explorer.near-intents.org/transactions/${trade.id}',
            .flashnet => trade.providerId == null // (it's null on external swaps since they have no provider id)
                ? null
                : "https://orchestra.flashnet.xyz/explorer/${trade.providerId}",
            .pegaroute || .pegarouteCex => null,
            .xmrto || .morphToken || .all => null
      };

  @observable
  Trade trade;

  @observable
  ObservableList<StandartListItem> items;

  ExchangeProvider? _provider;

  Timer? timer;

  final AppStore appStore;

  @action
  Future<void> _updateTrade() async {
    try {
      trade = await _provider!.updateTrade(trade);
      await trade.save();

      _updateItems();
    } catch (e) {
      printV(e.toString());
    }
  }

  void _updateItems() {
    final dateFormat = DateFormatter.withCurrentLocal(reverse: true);

    items.clear();

    if (_provider == null)
      items.add(TradeProviderUnsupportedItem(
          error: S.current.exchange_provider_unsupported(trade.provider.title)));

    items.add(
        DetailsListStatusItem(title: S.current.trade_details_state, value: trade.state.toString()));

    final tradeFrom = trade.depositCurrency;
    final tradeTo = trade.payoutCurrency;

      items.add(TradeDetailsListCardItem.tradeDetails(
        id: trade.id,
        extraId: trade.extraId,
        createdAt: trade.createdAt != null ? dateFormat.format(trade.createdAt!) : '',
        from: tradeFrom,
        to: tradeTo,
        onTap: (context) {
          Clipboard.setData(ClipboardData(text: trade.id));
          showBar<void>(context, S.of(context).copied_to_clipboard);
        },
      ));

    final destinationMemo = trade.toAddressExtraId;
    final destinationCurrency = trade.payoutCurrency;
    if (destinationMemo != null && destinationMemo.isNotEmpty) {
      final isDestinationTag =
          destinationCurrency.memoLabelType == MemoLabelType.destinationTag;
      items.add(StandartListItem(
          title: isDestinationTag ? S.current.destination_tag : S.current.memo,
          value: destinationMemo));
    }

    final providerLabel = trade.providerName != null &&
            (trade.provider == ExchangeProviderDescription.pegaroute ||
                trade.provider == ExchangeProviderDescription.pegarouteCex)
        ? "${trade.provider.title} via ${trade.providerName}"
        : trade.provider.title;
    items.add(StandartListItem(
        title: S.current.trade_details_provider, value: providerLabel));

    final trackUrl = TradeDetailsViewModelBase.getTrackUrl(trade.provider, trade);
    if (trackUrl != null) {
      items.add(TrackTradeListItem(
          title: S.current.track, value: trackUrl, onTap: () => _launchUrl(trackUrl)));
    }

    if (trade.isRefund == true) {
      items.add(StandartListItem(title: 'Refund', value: trade.refundAddress ?? ''));
    }

    if (trade.provider == ExchangeProviderDescription.trocador) {
      items.add(StandartListItem(
          title: '${trade.providerName} ${S.current.id.toUpperCase()}',
          value: trade.providerId ?? ''));

      if (trade.password != null && trade.password!.isNotEmpty) {
        items.add(StandartListItem(
            title: '${trade.providerName} ${S.current.password}', value: trade.password ?? ''));
      }
    }

    if (trade.provider == ExchangeProviderDescription.swapsXyz &&
        trade.txId != null &&
        trade.txId!.isNotEmpty) {
      items.add(StandartListItem(title: 'Transaction ID', value: trade.txId!));
    }
  }

  void _launchUrl(String url) {
    final uri = Uri.parse(url);
    try {
      launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {}
  }
}

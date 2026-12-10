import 'dart:async';

import 'package:cake_wallet/exchange/exchange_provider_description.dart';
import 'package:cake_wallet/exchange/provider/chainflip/chainflip_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/changenow/changenow_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/exolix/exolix_exchange_provider.dart';
import "package:cake_wallet/exchange/provider/flashnet/flashnet_exchange_provider.dart";
import 'package:cake_wallet/exchange/provider/jupiter/jupiter_exchange_provider.dart';
import "package:cake_wallet/exchange/provider/near_intents/near_intents_exchange_provider.dart";
import 'package:cake_wallet/exchange/provider/swapsxyz/swapsxyz_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/swaptrade/swaptrade_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/stealthex/stealthex_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/trocador/trocador_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/whynot/whynot_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/xoswap/xoswap_exchange_provider.dart';
import 'package:cake_wallet/exchange/trade.dart';
import "package:cake_wallet/exchange/trade_display_status.dart";
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/utils/date_formatter.dart';
import "package:cw_core/transaction_info.dart";
import 'package:cw_core/utils/print_verbose.dart';
import "package:collection/collection.dart";
import 'package:mobx/mobx.dart';
import 'package:url_launcher/url_launcher.dart';

part 'trade_details_view_model.g.dart';

class TradeDetailsViewModel = TradeDetailsViewModelBase with _$TradeDetailsViewModel;

abstract class TradeDetailsViewModelBase with Store {
  TradeDetailsViewModelBase({
    required Trade tradeForDetails,
    required this.appStore,
  }) : trade = tradeForDetails {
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
      case ExchangeProviderDescription.xmrto:
      case ExchangeProviderDescription.morphToken:
      case ExchangeProviderDescription.sideShift:
      case ExchangeProviderDescription.simpleSwap:
      case ExchangeProviderDescription.all:
      case ExchangeProviderDescription.thorChain:
        _provider = null;
    }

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
            .xmrto || .morphToken || .all => null
      };

  @observable
  Trade trade;

  ExchangeProvider? _provider;

  Timer? timer;

  final AppStore appStore;

  @action
  Future<void> _updateTrade() async {
    try {
      trade = (await _provider!.updateTrade(trade)).copyWith(note: trade.note);
      await trade.save();
    } catch (e) {
      printV(e.toString());
    }
  }

  @computed
  TradeDisplayStatus get status => trade.state.displayStatus;

  String get formattedDate => trade.createdAt == null
      ? ""
      : DateFormatter.withCurrentLocal(reverse: true).format(trade.createdAt!);

  String get providerLabel => trade.providerName == null ||
          trade.providerName!.isEmpty ||
          trade.providerName == trade.provider.title
      ? trade.provider.title
      : "${trade.provider.title} (${trade.providerName})";

  String? get trackUrl => getTrackUrl(trade.provider, trade);

  void launchTrackUrl() {
    final url = trackUrl;
    if (url != null) _launchUrl(url);
  }

  @computed
  TransactionInfo? get depositTransaction {
    final txId = trade.txId;
    if (txId == null || txId.isEmpty) return null;

    return appStore.wallet?.transactionHistory.transactions.values
        .firstWhereOrNull((tx) => tx.txHash == txId || tx.id == txId);
  }

  @action
  Future<void> updateNote(String note) async {
    trade = trade.copyWith(note: note);
    await trade.save();
  }

  void _launchUrl(String url) {
    final uri = Uri.parse(url);
    try {
      launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {}
  }
}

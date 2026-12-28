import 'dart:async';
import 'package:cake_wallet/exchange/provider/jupiter/jupiter_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/near_intents/near_intents_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/pegaroute/pegaroute_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/swapsxyz/swapsxyz_exchange_provider.dart';
import 'package:cake_wallet/exchange/trade.dart';
import 'package:cake_wallet/exchange/trade_state.dart';
import 'package:cake_wallet/store/dashboard/trades_store.dart';
import 'package:cake_wallet/entities/exchange_api_mode.dart';
import 'package:cake_wallet/exchange/exchange_provider_description.dart';
import 'package:cake_wallet/exchange/provider/chainflip/chainflip_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/changenow/changenow_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/exolix/exolix_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/swaptrade/swaptrade_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/stealthex/stealthex_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/trocador/trocador_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/whynot/whynot_exchange_provider.dart';
import 'package:cake_wallet/exchange/provider/xoswap/xoswap_exchange_provider.dart';
import 'package:cw_core/utils/print_verbose.dart';
import "package:cake_wallet/exchange/provider/flashnet/flashnet_exchange_provider.dart";
import 'package:cake_wallet/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TradeMonitor {
  static const int _tradeCheckIntervalMinutes = 5;
  static const int _maxTradeAgeHours = 24;

  TradeMonitor({
    required this.tradesStore,
    required this.appStore,
    required this.preferences,
  });

  final TradesStore tradesStore;
  final AppStore appStore;
  final Map<String, Timer> _tradeTimers = {};
  final SharedPreferences preferences;

  ExchangeProvider? _getProviderByDescription(ExchangeProviderDescription description) =>
      switch (description) {
            .changeNow =>
            ChangeNowExchangeProvider(settingsStore: appStore.settingsStore),
            .trocador => TrocadorExchangeProvider(),
            .exolix => ExolixExchangeProvider(),
            .swapTrade => SwapTradeExchangeProvider(),
            .whyNot => WhyNotExchangeProvider(),
            .stealthEx => StealthExExchangeProvider(),
            .chainflip => ChainflipExchangeProvider(),
            .xoSwap => XOSwapExchangeProvider(),
            .jupiter => JupiterExchangeProvider(),
            .nearIntents => NearIntentsExchangeProvider(),
            .swapsXyz =>
            SwapsXyzExchangeProvider(settingsStore: appStore.settingsStore),
            .flashnet => FlashnetExchangeProvider(),
            .pegaroute => PegarouteExchangeProvider(
              description: ExchangeProviderDescription.pegaroute,
              routeProviders: PegarouteExchangeProvider.decentralisedRouteProviders,
            ),
            .pegarouteCex => PegarouteExchangeProvider(
              description: ExchangeProviderDescription.pegarouteCex,
              routeProviders: PegarouteExchangeProvider.cexRouteProviders,
            ),
            .xmrto ||
            .morphToken || .sideShift ||
            .simpleSwap || .all ||
            .thorChain => null
      };

  void monitorActiveTrades(String walletId) {
    // Checks if the trade monitoring is permitted
    // i.e the user has not disabled the exchange api mode or the status updates
    final isTradeMonitoringPermitted = _isTradeMonitoringPermitted();
    if (!isTradeMonitoringPermitted) {
      return;
    }

    final trades = tradesStore.trades;
    final tradesToCancel = <String>[];

    for (final item in trades) {
      final trade = item.trade;

      final provider = _getProviderByDescription(trade.provider);

      // Multiple checks to see if to skip the trade, if yes, we cancel the timer if it exists
      if (_shouldSkipTrade(trade, walletId, provider)) {
        tradesToCancel.add(trade.id);
        continue;
      }

      if (_tradeTimers.containsKey(trade.id)) {
        continue;
      } else {
        _startTradeMonitoring(trade.id, provider!);
      }
    }

    // After going through the list of available trades, we cancel the timers in the tradesToCancel list
    _cancelMultipleTradeTimers(tradesToCancel);
  }

  Future<void> recordDeposit(String tradeId, String txId) async {
    if (txId.isEmpty) {
      return;
    }

    try {
      final trade = await Trade.getByTradeId(tradeId);
      if (trade == null) {
        return;
      }

      await trade.copyWith(txId: txId).save();

      final provider = _getProviderByDescription(trade.provider);
      if (provider == null || !_isTradeMonitoringPermitted() || _isBlockedByTor(provider)) {
        return;
      }

      await _checkTradeStatus(tradeId, provider, force: true);
    } catch (e) {
      printV("Error recording deposit $txId for $tradeId: $e");
    }
  }

  bool _isTradeMonitoringPermitted() {
    final disableAutomaticExchangeStatusUpdates =
        appStore.settingsStore.disableAutomaticExchangeStatusUpdates;
    if (disableAutomaticExchangeStatusUpdates) {
      printV('Automatic exchange status updates are disabled');
      return false;
    }

    final exchangeApiMode = appStore.settingsStore.exchangeStatus;
    if (exchangeApiMode == ExchangeApiMode.disabled) {
      printV('Exchange API mode is disabled');
      return false;
    }

    return true;
  }

  bool _shouldSkipTrade(Trade trade, String walletId, ExchangeProvider? provider) {
    if (trade.walletId != walletId) {
      return true;
    }

    final createdAt = trade.createdAt;
    if (createdAt == null) {
      printV('Skipping trade ${trade.id} because it has no createdAt');
      return true;
    }

    if (DateTime.now().difference(createdAt).inHours > _maxTradeAgeHours) {
      printV('Skipping trade ${trade.id} because it\'s older than ${_maxTradeAgeHours} hours');
      return true;
    }

    if (_isFinalState(trade.state)) {
      return true;
    }

    if (provider == null) {
      printV('Skipping trade ${trade.id} because the provider is not supported');
      return true;
    }

    if (_isBlockedByTor(provider)) {
      printV('Skipping ${provider.description}, no TOR support');
      return true;
    }

    return false;
  }

  bool _isBlockedByTor(ExchangeProvider provider) =>
      appStore.settingsStore.exchangeStatus == ExchangeApiMode.torOnly &&
      !provider.supportsOnionAddress;

  void _startTradeMonitoring(String tradeId, ExchangeProvider provider) {
    final timer = Timer.periodic(
      Duration(minutes: _tradeCheckIntervalMinutes),
      (_) => _checkTradeStatus(tradeId, provider),
    );

    _checkTradeStatus(tradeId, provider);

    _tradeTimers[tradeId] = timer;
  }

  Future<void> _checkTradeStatus(String tradeId, ExchangeProvider provider, {bool force = false}) async {
    final lastUpdatedAtFromPrefs = preferences.getString('trade_${tradeId}_updated_at');

    if (!force && lastUpdatedAtFromPrefs != null) {
      final lastUpdatedAtDateTime = DateTime.parse(lastUpdatedAtFromPrefs);
      final timeSinceLastUpdate = DateTime.now().difference(lastUpdatedAtDateTime).inMinutes;

      if (timeSinceLastUpdate < _tradeCheckIntervalMinutes) {
        printV(
          "Skipping trade ${tradeId} status update check because it was updated less than ${_tradeCheckIntervalMinutes} minutes ago ($timeSinceLastUpdate minutes ago)",
        );
        return;
      }
    }

    try {
      final trade = await Trade.getByTradeId(tradeId);
      if (trade == null) {
        _cancelSingleTradeTimer(tradeId);
        return;
      }

      final updated = await provider.updateTrade(trade);
      printV('Trade ${tradeId} updated: ${updated.state}');
      await updated.save();

      await preferences.setString('trade_${tradeId}_updated_at', DateTime.now().toIso8601String());
      printV('Trade ${tradeId} updated at: ${DateTime.now().toIso8601String()}');

      // If the updated trade is in a final state, we cancel the timer
      if (_isFinalState(updated.state)) {
        printV('Trade ${tradeId} is in final state');
        _cancelSingleTradeTimer(tradeId);
      }
    } catch (e) {
      printV('Error fetching status for ${tradeId}: $e');
    }
  }

  bool _isFinalState(TradeState state) {
    return {
      TradeState.completed.raw,
      TradeState.success.raw,
      TradeState.confirmed.raw,
      TradeState.settled.raw,
      TradeState.finished.raw,
      TradeState.expired.raw,
      TradeState.failed.raw,
      TradeState.notFound.raw,
      TradeState.refunded.raw,
    }.contains(state.raw);
  }

  void _cancelSingleTradeTimer(String tradeId) {
    if (_tradeTimers.containsKey(tradeId)) {
      _tradeTimers[tradeId]?.cancel();
      _tradeTimers.remove(tradeId);
      printV('Trade timer for ${tradeId} cancelled');
    }
  }

  void _cancelMultipleTradeTimers(List<String> tradeIds) {
    for (final tradeId in tradeIds) {
      _cancelSingleTradeTimer(tradeId);
    }
  }

  /// This is called when the app is brought back to foreground.
  void resumeTradeMonitoring() {
    if (appStore.wallet != null) {
      monitorActiveTrades(appStore.wallet!.id);
    }
  }

  /// There's no need to run the trade checks when the app is in background.
  /// We only want to update the trade status when the app is in foreground.
  /// This helps to reduce the battery usage, network usage and enhance overall privacy.
  ///
  /// This is called when the app is sent to background or when the app is closed.
  void stopTradeMonitoring() {
    printV('Stopping trade monitoring');
    _cancelMultipleTradeTimers(_tradeTimers.keys.toList());
  }
}

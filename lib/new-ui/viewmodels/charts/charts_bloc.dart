import "dart:async";

import "package:bloc/bloc.dart";
import "package:bloc_concurrency/bloc_concurrency.dart";
import "package:cake_wallet/core/utilities.dart";
import "package:cake_wallet/entities/fiat_api_mode.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/new-ui/model/charts/charts_asset.dart";
import "package:cake_wallet/new-ui/model/charts/price_data.dart";
import "package:cake_wallet/new-ui/model/charts/price_store.dart";
import "package:cake_wallet/new-ui/model/charts/util/chart_range.dart";
import "package:cake_wallet/new-ui/model/charts/util/price_change_data.dart";
import "package:cake_wallet/new-ui/model/charts/util/price_change_direction.dart";
import "package:cake_wallet/new-ui/model/charts/util/price_data_sort_criteria.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cw_core/amount/money.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/foundation.dart";

part "charts_event.dart";

part "charts_state.dart";

class ChartsBloc extends Bloc<ChartsEvent, ChartsState> {
  ChartsBloc({required this.priceStore, required this.appStore}) : super(const ChartsInitial()) {
    on<RangeChanged>(_onRangeChanged, transformer: sequential());
    on<SortingCriteriumChanged>(_onSortingCriteriumChanged);
    on<CurrencyAdded>(_onCurrencyAdded, transformer: sequential());
    on<CurrencyRemoved>(_onCurrencyRemoved, transformer: sequential());
    on<CurrencyPinned>(_onCurrencyPinned, transformer: sequential());
    on<PageRefreshed>(_onPageRefreshed, transformer: sequential());
    on<PageLoadStarted>(_onPageLoadStarted, transformer: restartable());
    on<Init>(_init, transformer: sequential());
  }

  final PriceStore priceStore;
  final AppStore appStore;

  Future<void> _init(Init event, Emitter<ChartsState> emit) async {

    if(appStore.settingsStore.fiatApiMode == FiatApiMode.disabled) {
      emit(const ChartsDisabled());
      return;
    }

    if (state is! ChartsInitial) {
      emit(const ChartsInitial());
    }

    final assets = await ChartsAsset.get();

    if (assets.isEmpty) {
      // generally this shouldn't happen, but i wanna make sure we can recover from a broken db
      assets.add(const ChartsAsset(asset: CryptoCurrency.btc, isFavorite: true));
      unawaited(assets.first.insert());
    }

    if (assets.firstWhereOrNull((item) => item.isFavorite) == null) {
      assets.first = ChartsAsset(asset: assets.first.asset, isFavorite: true);
      unawaited(assets.first.insert());
    }

    emit(
      ChartsLoading(
        pinnedCurrency: assets.firstWhere((item) => item.isFavorite).asset,
        currencies: assets.map((item) => item.asset).toList(),
        range: ChartRange.thirtyDays,
        sortCriterium: PriceDataSortCriterium.all.first,
        fiatCurrency: appStore.settingsStore.fiatCurrency,
      ),
    );
    add(PageLoadStarted());
  }

  Future<void> _onPageLoadStarted(PageLoadStarted event, Emitter<ChartsState> emit) async {
    if (state case final ChartsStateWithData s) {
      final Map<CryptoCurrency, List<PriceData>> data = {};
      final currencies = s.currencies.toList();
      final range = s.range;
      final fiat = appStore.settingsStore.fiatCurrency;

      for (final curr in currencies) {
        data[curr] = await priceStore.getPrices(
            fiat, currencyFromApiString(curr.apiString), range);
      }

      final latestPriceEntries = await Future.wait(
        currencies.map(
          (curr) async => MapEntry(
            curr,
            await priceStore.getLatestPrice(fiat, currencyFromApiString(curr.apiString)),
          ),
        ),
      );
      final Map<CryptoCurrency, Money> latestPrices = {
        for (final entry in latestPriceEntries)
          if (entry.value != null) entry.key: entry.value!,
      };

      emit(
        ChartsLoaded(
          pinnedCurrency: s.pinnedCurrency,
          prices: data,
          latestPrices: latestPrices,
          range: s.range,
          sortCriterium: s.sortCriterium,
          fiatCurrency: fiat,
        ),
      );
    } else {
      throw StateError("attempted price load without currency data");
    }
  }

  Future<void> _onRangeChanged(
    RangeChanged event,
    Emitter<ChartsState> emit,
  ) async {
    if (state case final ChartsStateWithData s) {
      emit(s.toLoading().copyWith(range: event.newRange));
      add(PageLoadStarted());
    }
  }

  Future<void> _onSortingCriteriumChanged(
    SortingCriteriumChanged event,
    Emitter<ChartsState> emit,
  ) async {
    if (state case final ChartsStateWithData s) {
      emit(s.copyWith(sortCriterium: event.newCriterium));
    }
  }

  Future<void> _onCurrencyAdded(
    CurrencyAdded event,
    Emitter<ChartsState> emit,
  ) async {
    if (state case final ChartsStateWithData s) {
      final newCurrencies = s.currencies..add(event.currency);
      await ChartsAsset(asset: event.currency, isFavorite: false).insert();
      emit(s.toLoading().copyWith(currencies: newCurrencies));
      add(PageLoadStarted());
    }
  }

  Future<void> _onCurrencyRemoved(
    CurrencyRemoved event,
    Emitter<ChartsState> emit,
  ) async {
    if (state case final ChartsStateWithData s) {
      final newCurrencies = s.currencies..remove(event.currency);

      if (newCurrencies.isEmpty) {
        throw StateError(
          "removed the last currency ${kDebugMode ? "- your ui should block this! what did you do?" : ""}",
        );
      }

      final CryptoCurrency newPin;
      if (s.pinnedCurrency == event.currency) {
        newPin = newCurrencies.first;
        await ChartsAsset(asset: s.pinnedCurrency, isFavorite: false).insert();
        await ChartsAsset(asset: newPin, isFavorite: true).insert();
      } else {
        newPin = s.pinnedCurrency;
      }

      await ChartsAsset(asset: event.currency, isFavorite: false).remove();

      emit(s.toLoading().copyWith(currencies: newCurrencies, pinnedCurrency: newPin));
      add(PageLoadStarted());
    }
  }

  Future<void> _onCurrencyPinned(
    CurrencyPinned event,
    Emitter<ChartsState> emit,
  ) async {
    if (state case final ChartsStateWithData s) {
      if (s.pinnedCurrency == event.currency) {
        return;
      }
      await ChartsAsset(asset: s.pinnedCurrency, isFavorite: false).insert();
      await ChartsAsset(asset: event.currency, isFavorite: true).insert();
      emit(s.toLoading().copyWith(pinnedCurrency: event.currency));
      add(PageLoadStarted());
    }
  }

  Future<void> _onPageRefreshed(
    PageRefreshed event,
    Emitter<ChartsState> emit,
  ) async {
    if (state case final ChartsStateWithData s) {
      emit(s.toLoading());
      add(PageLoadStarted());
    }
  }
}

import "dart:async";

import "package:cake_wallet/di.dart";
import "package:cake_wallet/entities/fiat_currency.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/model/charts/util/price_change_data.dart";
import "package:cake_wallet/new-ui/model/charts/util/price_change_direction.dart";
import "package:cake_wallet/new-ui/viewmodels/charts/charts_bloc.dart";
import "package:cake_wallet/new-ui/widgets/charts_page/change_pill.dart";
import "package:cake_wallet/new-ui/widgets/charts_page/chart_modal.dart";
import "package:cake_wallet/new-ui/widgets/long_press_menu/long_press_footer.dart";
import "package:cake_wallet/new-ui/widgets/long_press_menu/long_press_menu.dart";
import "package:cake_wallet/new-ui/widgets/long_press_menu/long_press_popup.dart";
import "package:cake_wallet/new-ui/widgets/money/currency_symbol_text.dart";
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/store/app_store.dart";
import "package:cake_wallet/themes/core/theme_extension.dart";
import "package:cw_core/crypto_amount_format.dart";
import "package:cw_core/crypto_currency.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:flutter_bloc/flutter_bloc.dart";

class ChartsAssetGrid extends StatelessWidget {
  const ChartsAssetGrid({required this.bloc, super.key});

  final ChartsBloc bloc;

  @override
  Widget build(BuildContext context) => BlocBuilder<ChartsBloc, ChartsState>(
    bloc: bloc,
      builder: (context, state) {
        if (state is ChartsStateWithData) {
          final currencies = state.currencies;
          return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: currencies.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  mainAxisExtent: 105,),
              itemBuilder: (context, index) {
                final curr = currencies[index];
                return ChartsAssetCard(
                  bloc: bloc,
                  currency: curr,
                  price: state.priceFor(curr)?.toStringWithPrecision(fractionalDigits: 2, trimZeros: false, meaningfulDecimals: 2) ?? "...",
                  fiatCurrency: state.fiatCurrency,
                  changeData: state is ChartsLoaded ? state.changeDataFor(curr) : null,
                  favorite: curr == state.pinnedCurrency,
                  isSingleCurrency: state.hasSingleCurrency,
                );
              },);
        } else {
          return const SizedBox.shrink();
        }
      },
    );
}

class ChartsAssetCard extends StatelessWidget {
  const ChartsAssetCard(
      {required this.bloc, super.key,
      required this.currency,
      required this.price,
      required this.fiatCurrency,
      this.changeData,
      required this.favorite,
      required this.isSingleCurrency,});

  final CryptoCurrency currency;
  final String price;
  final FiatCurrency fiatCurrency;
  final PriceChangeData? changeData;
  final bool favorite;
  final bool isSingleCurrency;
  final ChartsBloc bloc;

  String get displayPrice {
    try {
      final priceDouble = double.parse(price);
      if (priceDouble > 10000) {
        return priceDouble.toStringAsFixed(0);
      } else if (priceDouble < 1) {
        return price;
      } else {
        return priceDouble.toStringAsFixed(2);
      }
    } catch (_) {
      return price;
    }
  }

  bool _symbolAfterAmount(BuildContext context) =>
      BaseUnit.settingsFor(context, fiatCurrency).symbolAfterAmount(fiatCurrency);

  bool _symbolTouchesAmount(BuildContext context) =>
      BaseUnit.settingsFor(context, fiatCurrency).symbolTouchesAmount(fiatCurrency);

  Widget _fiatSign(BuildContext context) => CurrencySymbolText(
        fiatCurrency,
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w500,
          fontSize: 20,
        ),
      );

  @override
  Widget build(BuildContext context) => LongPressPopupBuilder(
      popup: LongPressMenu(items: [
        LongPressMenuItem(
            label: S.of(context).favorite,
            iconPath: "assets/new-ui/favorite.svg",
            onSelected: () {
              bloc.add(CurrencyPinned(currency: currency));
              Navigator.of(context).pop();
            },
            color: favorite ? Theme.of(context).colorScheme.error : null,),
        LongPressMenuItem(
            label: S.of(context).remove,
            iconPath: "assets/new-ui/address_hide.svg",
            onSelected: () {
              if (!isSingleCurrency) {
                bloc.add(CurrencyRemoved(currency: currency));
                Navigator.of(context).pop();
              }
            },
            color: isSingleCurrency ? Theme.of(context).colorScheme.onSurfaceVariant : null,),
      ],),
      footer:
          isSingleCurrency ? LongPressFooter(text: S.of(context).cannot_remove_last_asset) : null,
      child: GestureDetector(
        onTap: () async {
          unawaited(HapticFeedback.mediumImpact());
          final res = await showModalBottomSheet(
              isScrollControlled: true,
              context: context,
              builder: (context) => ChartModal(
                bloc: bloc,
                    currency: currency,
                    isFavorite: favorite,
                  ),);
          if (res != null && res is bool && res) {
            bloc.add(CurrencyPinned(currency: currency));
          }
        },
        child: Container(
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  width: 1, color: Theme.of(context).colorScheme.surfaceContainerHighest,),
              gradient: LinearGradient(colors: [
                context.customColors.cardGradientColorPrimary,
                context.customColors.cardGradientColorSecondary,
              ], begin: Alignment.topCenter, end: Alignment.bottomCenter,),),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              spacing: 12,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            spacing: 5,
                            children: [
                              if (changeData != null)
                                RotatedBox(
                                  quarterTurns:
                                      changeData!.direction == PriceChangeDirection.up ? 0 : 2,
                                  child: CakeImageWidget(
                                    imageUrl: "assets/new-ui/price_change_arrow.svg",
                                    width: 8,
                                    height: 8,
                                    colorFilter: ColorFilter.mode(
                                        changeData!.direction.colorOf(context), BlendMode.srcIn,),
                                  ),
                                ),
                              Text(
                                currency.title.toUpperCase(),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                              ),
                            ],
                          ),
                          Text(
                            currency.fullName ?? "",
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,),
                          ),
                        ],
                      ),
                    ),
                    if (changeData != null)
                      ChangePill(
                          changePercentage: changeData!.percentage,
                          direction: changeData!.direction,),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    CakeImageWidget(
                      imageUrl: currency.iconPath,
                      width: 24,
                      height: 24,
                    ),
                    Expanded(
                      child: FittedBox(
                        alignment: Alignment.centerRight,
                        fit: BoxFit.scaleDown,
                        child: Row(
                          textDirection: TextDirection.ltr,
                          mainAxisAlignment: MainAxisAlignment.end,
                          spacing: _symbolTouchesAmount(context) ? 0 : 4,
                          children: [
                            if (!_symbolAfterAmount(context)) _fiatSign(context),
                            Text(
                              double.tryParse(displayPrice) == null
                                  ? displayPrice
                                  : displayPrice.withLocalSeperator(
                                      getIt.get<AppStore>().settingsStore.languageCode),
                              style: const TextStyle(
                                fontFamily: "IBM Plex Sans",
                                fontFeatures: [FontFeature.tabularFigures()],
                                fontWeight: FontWeight.w500,
                                fontSize: 20,
                              ),
                            ),
                            if (_symbolAfterAmount(context)) _fiatSign(context),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
}

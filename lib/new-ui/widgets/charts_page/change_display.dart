import 'package:cake_wallet/di.dart';
import "package:cake_wallet/entities/fiat_currency.dart";
import 'package:cake_wallet/new-ui/model/charts/util/price_change_data.dart';
import 'package:cake_wallet/new-ui/widgets/charts_page/change_pill.dart';
import "package:cake_wallet/new-ui/widgets/money/use_base_unit_provider.dart";
import 'package:cake_wallet/store/app_store.dart';
import 'package:cw_core/crypto_amount_format.dart';
import 'package:flutter/material.dart';

class ChangeDisplay extends StatelessWidget {
  const ChangeDisplay({super.key, required this.changeData, required this.fiatCurrency});

  final FiatCurrency fiatCurrency;
  final PriceChangeData changeData;

  String _change(BuildContext context) {
    final amount = changeData.amount
        .toStringWithPrecision(fractionalDigits: 2, meaningfulDecimals: 2)
        .withLocalSeperator(getIt.get<AppStore>().settingsStore.languageCode);

    return fiatCurrency.formatFor(
      "${changeData.direction.symbol}$amount",
      isoCode: BaseUnit.settingsFor(context, fiatCurrency).showFiatIsoCode,
    );
  }

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          Text(
            _change(context),
            style: TextStyle(fontSize: 16, color: changeData.direction.colorOf(context)),
          ),
          ChangePill(changePercentage: changeData.percentage, direction: changeData.direction)
        ],
      );
}

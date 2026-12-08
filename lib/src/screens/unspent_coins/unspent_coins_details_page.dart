import 'package:cake_wallet/new-ui/widgets/money/money_settings_cubit.dart';
import 'package:cake_wallet/new-ui/widgets/money/money_text.dart';
import 'package:cake_wallet/src/screens/transaction_details/blockexplorer_list_item.dart';
import 'package:cake_wallet/src/screens/transaction_details/money_list_item.dart';
import 'package:cake_wallet/src/screens/transaction_details/textfield_list_item.dart';
import 'package:cake_wallet/src/screens/transaction_details/widgets/textfield_list_row.dart';
import 'package:cake_wallet/src/screens/unspent_coins/widgets/unspent_coins_switch_row.dart';
import 'package:cake_wallet/src/widgets/standard_list.dart';
import 'package:cake_wallet/utils/show_bar.dart';
import 'package:cake_wallet/view_model/unspent_coins/unspent_coins_details_view_model.dart';
import 'package:cake_wallet/view_model/unspent_coins/unspent_coins_switch_item.dart';
import 'package:flutter/material.dart';
import 'package:cake_wallet/src/widgets/list_row.dart';
import 'package:cake_wallet/src/screens/transaction_details/standart_list_item.dart';
import 'package:cake_wallet/src/screens/base_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:cake_wallet/generated/i18n.dart';

class UnspentCoinsDetailsPage extends BasePage {
  UnspentCoinsDetailsPage({required this.unspentCoinsDetailsViewModel});

  @override
  String get title => S.current.unspent_coins_details_title;

  final UnspentCoinsDetailsViewModel unspentCoinsDetailsViewModel;

  @override
  Widget body(BuildContext context) {
    return SectionStandardList(
        sectionCount: 1,
        itemCounter: (int _) => unspentCoinsDetailsViewModel.items.length,
        itemBuilder: (__, index) {
          final item = unspentCoinsDetailsViewModel.items[index];

          if (item is StandartListItem) {
            return GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: item.value));
                showBar<void>(context, S.of(context).transaction_details_copied(item.title));
              },
              child: ListRow(title: '${item.title}:', value: item.value),
            );
          }

          if (item is MoneyListItem) {
            return GestureDetector(
              onTap: () {
                final useBaseUnit =
                    context.read<MoneySettingsCubit>().state.useBaseUnit(item.amount.currency);
                Clipboard.setData(ClipboardData(
                  text: item.amount.toStringWithSymbol(useBaseUnit: useBaseUnit, fractionalDigits: 8),
                ));
                showBar<void>(context, S.of(context).transaction_details_copied(item.title));
              },
              child: ListRow(
                title: '${item.title}:',
                value: item.value,
                textWidget: MoneyText(
                  item.amount,
                  isHiddenAmount: false,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                ),
              ),
            );
          }

          if (item is TextFieldListItem) {
            return TextFieldListRow(
              title: item.title,
              value: item.value,
              onSubmitted: item.onSubmitted,
            );
          }

          if (item is UnspentCoinsSwitchItem) {
            return Observer(
              builder: (_) => UnspentCoinsSwitchRow(
                title: item.title,
                switchValue: item.switchValue(),
                onSwitchValueChange: item.onSwitchValueChange,
              ),
            );
          }

          if (item is BlockExplorerListItem) {
            return GestureDetector(
              onTap: item.onTap,
              child: ListRow(title: '${item.title}:', value: item.value),
            );
          }

          return Container();
        });
  }
}

import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/new-ui/model/address_book/lookup_result.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_page_scaffold.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_top_bar.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:flutter/material.dart";

// TODO(serhii): localization.
const _titleText = "Addresses";

abstract final class AliasAddressesKeys {
  static const source = "alias_addresses_source";

  static String address(String currencyName) => "alias_addresses_$currencyName";
}

class AliasAddressesPage extends StatelessWidget {
  const AliasAddressesPage({required this.alias, super.key});

  final AliasSelection alias;

  @override
  Widget build(BuildContext context) => SheetPageScaffold(
    topBar: const SheetTopBar(title: _titleText, leading: SheetTopBarLeading.closePage),
    body: NewListSections(
      sections: {
        "": [
          ListItemRegularRow(
            keyValue: AliasAddressesKeys.source,
            testId: AliasAddressesKeys.source,
            label: alias.source.label,
            subtitle: alias.query,
            iconPath: alias.source.iconPath,
            showArrow: false,
          ),
          for (final entry in alias.addresses.entries)
            ListItemRegularRow(
              keyValue: AliasAddressesKeys.address(entry.key.name),
              testId: AliasAddressesKeys.address(entry.key.name),
              label: entry.key.fullName ?? entry.key.title,
              subtitle: entry.value,
              iconPath: entry.key.iconPath,
              copyableText: entry.value,
              showArrow: false,
            ),
        ],
      },
    ),
  );
}

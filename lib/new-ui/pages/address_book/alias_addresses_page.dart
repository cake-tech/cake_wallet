import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/model/address_book/lookup_result.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:flutter/material.dart";

// TODO(serhii): localization.
const _titleText = "Addresses";

const _topSpacing = 18.0;
const _contentPadding = EdgeInsets.fromLTRB(18, 0, 18, 18);

abstract final class AliasAddressesKeys {
  static const source = "alias_addresses_source";

  static String address(String currencyName) => "alias_addresses_$currencyName";
}

class AliasAddressesPage extends StatelessWidget {
  const AliasAddressesPage({required this.alias, super.key});

  final AliasSelection alias;

  @override
  Widget build(BuildContext context) {
    final addresses = alias.addresses.entries.toList();

    return Column(
      children: [
        ModalTopBar(
          title: _titleText,
          leadingIcon: const Icon(Icons.close),
          leadingSemanticLabel: S.of(context).close,
          onLeadingPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(height: _topSpacing),
        Expanded(
          child: SingleChildScrollView(
            padding: _contentPadding,
            child: NewListSections(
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
                  for (final entry in addresses)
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
          ),
        ),
      ],
    );
  }
}

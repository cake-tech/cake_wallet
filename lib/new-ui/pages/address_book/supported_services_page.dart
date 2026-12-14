import "package:cake_wallet/core/address_resolver/address_sources.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_page_scaffold.dart";
import "package:cake_wallet/new-ui/pages/address_book/widgets/sheet/sheet_top_bar.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_regular_row_widget.dart";
import "package:flutter/material.dart";

// TODO(serhii): localization.
const _titleText = "Supported services";

abstract final class SupportedServicesKeys {
  static String row(AddressSource source) => "supported_service_${source.name}";
}

class SupportedServicesPage extends StatelessWidget {
  const SupportedServicesPage({required this.sources, super.key});

  final List<AddressSource> sources;

  @override
  Widget build(BuildContext context) => SheetPageScaffold(
    topBar: const SheetTopBar(title: _titleText, leading: SheetTopBarLeading.back),
    body: Column(
      children: [
        for (var i = 0; i < sources.length; i++)
          ListItemRegularRowWidget(
            key: ValueKey(SupportedServicesKeys.row(sources[i])),
            keyValue: SupportedServicesKeys.row(sources[i]),
            testId: SupportedServicesKeys.row(sources[i]),
            label: sources[i].label,
            iconPath: sources[i].iconPath,
            trailingText: sources[i].alias,
            showArrow: false,
            isFirstInSection: i == 0,
            isLastInSection: i == sources.length - 1,
          ),
      ],
    ),
  );
}

import "package:cake_wallet/core/address_resolver/address_sources.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_regular_row_widget.dart";
import "package:flutter/material.dart";

// TODO(serhii): localization.
const _titleText = "Supported services";
const _backText = "Back";

const _topSpacing = 18.0;
const _contentPadding = EdgeInsets.fromLTRB(18, 0, 18, 18);

abstract final class SupportedServicesKeys {
  static String row(AddressSource source) => "supported_service_${source.name}";
}

class SupportedServicesPage extends StatelessWidget {
  const SupportedServicesPage({required this.sources, super.key});

  final List<AddressSource> sources;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ModalTopBar(
        title: _titleText,
        leadingIcon: const Icon(Icons.arrow_back),
        leadingSemanticLabel: _backText,
        onLeadingPressed: () => Navigator.of(context).pop(),
      ),
      const SizedBox(height: _topSpacing),
      Expanded(
        child: ListView.builder(
          padding: _contentPadding,
          itemCount: sources.length,
          itemBuilder: (context, index) {
            final source = sources[index];
            final key = SupportedServicesKeys.row(source);

            return ListItemRegularRowWidget(
              key: ValueKey(key),
              keyValue: key,
              testId: key,
              label: source.label,
              iconPath: source.iconPath,
              trailingText: source.alias,
              showArrow: false,
              isFirstInSection: index == 0,
              isLastInSection: index == sources.length - 1,
            );
          },
        ),
      ),
    ],
  );
}

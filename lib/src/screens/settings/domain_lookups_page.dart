import "package:cake_wallet/core/address_resolver/address_sources.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_toggle.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/modal_header.dart";
import "package:cake_wallet/new-ui/widgets/modal_page_wrapper.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/new-ui/widgets/select_deselect_all.dart";
import "package:cake_wallet/src/screens/base_page.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/view_model/settings/connection_sync_view_model.dart";
import "package:cw_core/utils/print_verbose.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:url_launcher/url_launcher.dart";

class DomainLookupsPage extends BasePage {
  DomainLookupsPage(this._connectionsSyncViewModel);

  static final _guideUri = Uri.parse(
    "https://docs.cakewallet.com/features/advanced/address-lookup-services",
  );

  @override
  bool get hideAppBar => true;

  final ConnectionSyncViewModel _connectionsSyncViewModel;

  @override
  Widget body(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ModalPageWrapper(
      topBar: ModalTopBar(
        title: "",
        leadingIcon: const Icon(Icons.arrow_back_ios_new),
        leadingSemanticLabel: S.of(context).seed_alert_back,
        onLeadingPressed: () => Navigator.of(context).pop(),
      ),
      header: ModalHeader(
        iconPath: "assets/new-ui/settings_row_icons/alias_pay.svg",
        title: S.of(context).alias_pay,
        message: S.of(context).alias_pay_desc,
        footer: _InfoLink(
          text: S.of(context).learn_more,
          color: colorScheme.primary,
          spacing: 8,
          onTap: () => _openGuide(_guideUri),
        ),
      ),
      content: Observer(
        builder: (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SelectDeselectAllBar(
                title: S.of(context).supported_aliases,
                titleColor: colorScheme.onSurface,
                onSelected: _connectionsSyncViewModel.setAllLookupValues,
              ),
            ),
            const SizedBox(height: 12),
            Container(height: 1, color: colorScheme.surfaceContainerHigh),
            for (final category in AddressSourceCategory.values) ...[
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: _categoryHeading(context, category),
              ),
              const SizedBox(height: 12),
              NewListSections(
                sections: {
                  category.name: [
                    for (final source in _connectionsSyncViewModel.domainLookupSources)
                      if (source.category == category)
                        ListItemToggle(
                          keyValue: source.name,
                          label: source.label,
                          iconPath: source.iconPath,
                          value: _connectionsSyncViewModel.lookupValue(source),
                          onChanged: (value) =>
                              _connectionsSyncViewModel.setLookupValue(source, value),
                        ),
                  ],
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _categoryHeading(BuildContext context, AddressSourceCategory category) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;

    switch (category) {
      case AddressSourceCategory.social:
        return _InfoLink(
          text: S.of(context).social_profile,
          color: color,
          fontWeight: FontWeight.w500,
          spacing: 10,
          onTap: () => _openGuide(_guideUri.replace(fragment: "x")),
        );
      case AddressSourceCategory.cryptoDomain:
        return _heading(S.of(context).crypto_domain_platforms, color);
      case AddressSourceCategory.traditionalDomain:
        return _heading(S.of(context).traditional_domains, color);
      case AddressSourceCategory.other:
        return _heading(S.of(context).other, color);
    }
  }

  Widget _heading(String text, Color color) => Text(
    text,
    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: color),
  );

  Future<void> _openGuide(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      printV("Could not open the Alias Pay guide: $e");
    }
  }
}

class _InfoLink extends StatelessWidget {
  const _InfoLink({
    required this.text,
    required this.color,
    required this.spacing,
    required this.onTap,
    this.fontWeight = FontWeight.w400,
  });

  final String text;
  final Color color;
  final double spacing;
  final VoidCallback onTap;
  final FontWeight fontWeight;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      link: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: spacing,
          children: [
            Flexible(
              child: Text(
                text,
                style: TextStyle(fontSize: 12, fontWeight: fontWeight, color: color),
              ),
            ),
            CakeImageWidget(
              imageUrl: "assets/new-ui/info.svg",
              width: 16,
              height: 16,
              color: color,
            ),
          ],
        ),
      ),
    );
  }
}

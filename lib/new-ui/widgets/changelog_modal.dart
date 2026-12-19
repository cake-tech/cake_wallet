import 'dart:convert';

import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/new_primary_button.dart';
import 'package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import 'package:cake_wallet/wallet_type_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

const changelogIconLocation = "assets/new-ui/changelog/icons";
const changelogTextLocation = "assets/new-ui/changelog/text";

/// The suffix `tool/translate_changelog.dart` gives a translation, for an app language code
/// (`SettingsStore.languageCode`): `pt_BR` reads the `pt` file and Chinese is written as `zh-cn`.
String changelogLanguage(String appLanguageCode) {
  final language = appLanguageCode.split("_").first;
  return language == "zh" ? "zh-cn" : language;
}

/// Bundled assets aren't files on disk, so look the translation up in the asset bundle.
Future<List<dynamic>> loadChangelogJson(String fileName, String appLanguageCode) async {
  final language = changelogLanguage(appLanguageCode);
  String raw;
  try {
    raw = await rootBundle.loadString("$changelogTextLocation/${fileName}_$language.json");
  } on FlutterError {
    // No translation bundled for this language (Monero.com ships English only)
    raw = await rootBundle.loadString("$changelogTextLocation/${fileName}_en.json");
  }
  return jsonDecode(raw) as List<dynamic>;
}

class ChangelogItem {
  final String iconFilename;
  final String title;
  final String description;

  ChangelogItem(this.iconFilename, this.title, this.description);
}

class ChangelogModal extends StatefulWidget {
  const ChangelogModal({required this.version, required this.languageCode, super.key});

  final String version;

  /// The app's language (`SettingsStore.languageCode`), which the rest of the modal is shown in
  final String languageCode;

  @override
  State<ChangelogModal> createState() => _ChangelogModalState();
}

class _ChangelogModalState extends State<ChangelogModal> {
  List<ChangelogItem> _items = [];

  @override
  void initState() {
    super.initState();
    loadChangelog();
  }

  void loadChangelog() async {
    final fileName = isMoneroOnly ? "monerocom_changelog" : "changelog";
    final changelog = await loadChangelogJson(fileName, widget.languageCode);

    for (final item in changelog) {
      final itemMap = item as Map<String, dynamic>;
      _items.add(ChangelogItem(
        itemMap["icon"] as String? ?? "",
        itemMap["title"] as String? ?? "",
        itemMap["description"] as String? ?? "",
      ));
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return SizedBox.shrink();

    return Container(
      decoration: RoundedDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            SizedBox(),
            ModalTopBar(title: S.of(context).whats_new, testId: "changelog_modal_top_bar"),
            SizedBox(),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    VersionNumberHeader(version: widget.version),
                    SizedBox(height: 40),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 32,
                      children: _items.map((item) => ChangelogItemWidget(item: item)).toList(),
                    ),
                    SizedBox(height: 32),
                    Text(
                      S.of(context).and_much_more_to_come,
                      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    )
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                spacing: 12,
                children: [
                  NewPrimaryButton(
                      onPressed: () {
                        try {
                          launchUrl(Uri.https("docs.cakewallet.com", "/release-notes"), mode: LaunchMode.externalApplication);
                        } catch (_) {}
                      },
                      text: S.of(context).view_more_info,
                      color: Theme.of(context).colorScheme.surfaceContainer,
                      textColor: Theme.of(context).colorScheme.primary),
                  NewPrimaryButton(
                      onPressed: Navigator.of(context).pop,
                      text: S.of(context).continue_text,
                      color: Theme.of(context).colorScheme.primary,
                      textColor: Theme.of(context).colorScheme.onPrimary),
                ],
              ),
            )
          ],
        ),
      ),
    );
  }
}

class VersionNumberHeader extends StatelessWidget {
  VersionNumberHeader({super.key, required this.version});

  final String version;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: RoundedDecoration(
          border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2),
          borderRadius: BorderRadius.circular(99999999)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 16),
        child: Row(
          spacing: 8,
          mainAxisSize: MainAxisSize.min,
          children: [
            CakeImageWidget(
              imageUrl: isMoneroOnly
                  ? "assets/images/monerocom_logo.svg"
                  : "assets/images/cake_logo_dark.svg",
              height: 32,
              width: 32,
              colorFilter:
                  ColorFilter.mode(Theme.of(context).colorScheme.onSurface, BlendMode.srcIn),
            ),
            Text(
              version,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 36),
            )
          ],
        ),
      ),
    );
  }
}

class ChangelogItemWidget extends StatelessWidget {
  const ChangelogItemWidget({super.key, required this.item});

  final ChangelogItem item;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          if (item.iconFilename.isNotEmpty)
            CakeImageWidget(
              imageUrl: "$changelogIconLocation/${item.iconFilename}.svg",
              height: 36,
              width: 36,
              colorFilter: ColorFilter.mode(Theme.of(context).colorScheme.primary, BlendMode.srcIn),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                if (item.title.isNotEmpty)
                  Text(
                    item.title,
                    style: TextStyle(fontWeight: FontWeight.w500),
                  ),
                if (item.description.isNotEmpty)
                  Text(
                    item.description,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  )
              ],
            ),
          )
        ],
      ),
    );
  }
}


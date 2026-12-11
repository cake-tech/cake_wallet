import "dart:async";

import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";
import "package:url_launcher/url_launcher.dart";

class ChainListInfoSheet extends StatelessWidget {
  const ChainListInfoSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const ChainListInfoSheet(),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bodyStyle = textTheme.bodySmall?.copyWith(letterSpacing: -0.06);

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
          child: Column(
            children: [
              Text(
                S.of(context).about_chainlist,
                textAlign: TextAlign.center,
                style: textTheme.headlineMedium?.copyWith(letterSpacing: -0.09),
              ),
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                    child: Column(
                      spacing: 32,
                      children: [
                        ExcludeSemantics(
                          child: CakeImageWidget(
                            imageUrl: "assets/new-ui/chainlist_logo.svg",
                            width: 200,
                            height: 48.3034,
                            colorFilter: ColorFilter.mode(colors.onSurface, BlendMode.srcIn),
                          ),
                        ),
                        Column(
                          spacing: 12,
                          children: [
                            Text(
                              S.of(context).chainlist_description,
                              textAlign: TextAlign.center,
                              style: bodyStyle?.copyWith(color: colors.onSurface),
                            ),
                            Text(
                              S.of(context).chainlist_networks_source,
                              textAlign: TextAlign.center,
                              style: bodyStyle?.copyWith(color: colors.onSurfaceVariant),
                            ),
                            Semantics(
                              link: true,
                              child: InkWell(
                                key: const ValueKey("chainlist_info_sheet_open_link_key"),
                                borderRadius: BorderRadius.circular(8),
                                onTap: _openChainList,
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 8,
                                    children: [
                                      Text(
                                        S.of(context).go_to_chainlist,
                                        style: textTheme.bodyMedium?.copyWith(
                                          color: colors.primary,
                                          letterSpacing: -0.07,
                                        ),
                                      ),
                                      CakeImageWidget(
                                        imageUrl: "assets/new-ui/external_link.svg",
                                        width: 16,
                                        height: 16,
                                        colorFilter: ColorFilter.mode(
                                          colors.primary,
                                          BlendMode.srcIn,
                                        ),
                                      ),
                                    ],
                                  ),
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
              NewPrimaryButton(
                key: const ValueKey("chainlist_info_sheet_close_button_key"),
                onPressed: Navigator.of(context).pop,
                text: S.of(context).close,
                color: colors.primary,
                textColor: colors.onPrimary,
                labelStyle: textTheme.labelLarge?.copyWith(letterSpacing: -0.07),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openChainList() =>
      unawaited(launchUrl(Uri.https("chainlist.org"), mode: LaunchMode.externalApplication));
}

import "dart:async";

import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/wallet_network/popular_networks_strip.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/themes/core/theme_extension.dart";
import "package:flutter/material.dart";
import "package:url_launcher/url_launcher.dart";

class EvmNetworksExplainerSheet extends StatefulWidget {
  const EvmNetworksExplainerSheet({super.key});

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const EvmNetworksExplainerSheet(),
  );

  @override
  State<EvmNetworksExplainerSheet> createState() => _EvmNetworksExplainerSheetState();
}

class _EvmNetworksExplainerSheetState extends State<EvmNetworksExplainerSheet> {
  final _pageController = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isLastPage = _page == 1;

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
                S.of(context).evm_networks,
                textAlign: TextAlign.center,
                style: textTheme.headlineMedium?.copyWith(letterSpacing: -0.09),
              ),
              Expanded(
                child: PageView(
                  controller: _pageController,
                  onPageChanged: (page) => setState(() => _page = page),
                  children: const [_TechnologyPage(), _KeepInMindPage()],
                ),
              ),
              _PageDots(current: _page, count: 2),
              const SizedBox(height: 24),
              NewPrimaryButton(
                key: ValueKey(
                  isLastPage
                      ? "evm_networks_explainer_understood_button_key"
                      : "evm_networks_explainer_okay_button_key",
                ),
                onPressed: isLastPage ? Navigator.of(context).pop : _showNextPage,
                text: isLastPage ? S.of(context).understood : S.of(context).okay,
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

  void _showNextPage() => unawaited(
    _pageController.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOut),
  );
}

class AboutEvmNetworksLink extends StatelessWidget {
  const AboutEvmNetworksLink({super.key});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return Semantics(
      button: true,
      child: InkWell(
        key: const ValueKey("about_evm_networks_link_key"),
        borderRadius: BorderRadius.circular(8),
        onTap: () => EvmNetworksExplainerSheet.show(context),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Text(
                S.of(context).about_evm_networks,
                style: Theme.of(
                  context,
                ).textTheme.labelMedium?.copyWith(color: primary, letterSpacing: -0.06),
              ),
              CakeImageWidget(
                imageUrl: "assets/new-ui/info.svg",
                width: 16,
                height: 16,
                colorFilter: ColorFilter.mode(primary, BlendMode.srcIn),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TechnologyPage extends StatelessWidget {
  const _TechnologyPage();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final bodyStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(letterSpacing: -0.07);
    final linkText = S.of(context).the_ethereum_virtual_machine;
    final sentenceParts = S.of(context).evm_networks_same_technology(linkText).split(linkText);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
        child: Column(
          spacing: 32,
          children: [
            const CakeImageWidget(
              imageUrl: "assets/new-ui/evm_network.svg",
              width: 100,
              height: 83.116,
            ),
            Column(
              spacing: 12,
              children: [
                Semantics(
                  link: true,
                  child: GestureDetector(
                    onTap: _openEvmDocs,
                    child: Text.rich(
                      TextSpan(
                        style: bodyStyle?.copyWith(color: colors.onSurface),
                        children: [
                          TextSpan(text: sentenceParts.first),
                          TextSpan(
                            text: linkText,
                            style: TextStyle(color: colors.primary),
                          ),
                          if (sentenceParts.length > 1) TextSpan(text: sentenceParts.last),
                        ],
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                Text(
                  S.of(context).evm_networks_compatibility,
                  textAlign: TextAlign.center,
                  style: bodyStyle?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
            Text(
              S.of(context).evm_networks_not_all_same,
              textAlign: TextAlign.center,
              style: bodyStyle?.copyWith(color: colors.onSurface),
            ),
          ],
        ),
      ),
    );
  }

  void _openEvmDocs() => unawaited(
    launchUrl(
      Uri.https("ethereum.org", "/developers/docs/evm/"),
      mode: LaunchMode.externalApplication,
    ),
  );
}

class _KeepInMindPage extends StatelessWidget {
  const _KeepInMindPage();

  @override
  Widget build(BuildContext context) {
    final cardStyle = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      letterSpacing: -0.06,
    );

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
        child: Column(
          spacing: 32,
          children: [
            const PopularNetworksStrip(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  S.of(context).some_things_to_keep_in_mind,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(letterSpacing: -0.07),
                ),
                _NoteCard(
                  child: Text(
                    S.of(context).evm_compatible_not_secured_by_ethereum,
                    textAlign: TextAlign.center,
                    style: cardStyle,
                  ),
                ),
                _NoteCard(
                  child: Text(
                    S.of(context).evm_networks_differ,
                    textAlign: TextAlign.center,
                    style: cardStyle,
                  ),
                ),
                _NoteCard(
                  child: Column(
                    spacing: 16,
                    children: [
                      Text(
                        S.of(context).evm_networks_hundreds_exist,
                        textAlign: TextAlign.center,
                        style: cardStyle,
                      ),
                      Text(
                        S.of(context).only_enable_trusted_networks,
                        textAlign: TextAlign.center,
                        style: cardStyle?.copyWith(color: context.customColors.warningOutlineColor),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
}

class _PageDots extends StatelessWidget {
  const _PageDots({required this.current, required this.count});

  final int current;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          for (int index = 0; index < count; index++)
            Container(
              width: 9.6,
              height: 9.6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: index == current ? colors.onSurface : colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

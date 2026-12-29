import "dart:async";

import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/screens/dashboard/widgets/token_list_section.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/view_model/dashboard/home_settings_view_model.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";

class FavoriteTokenPage extends StatelessWidget {
  const FavoriteTokenPage(this._homeSettingsViewModel, {super.key});

  final HomeSettingsViewModel _homeSettingsViewModel;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        body: SafeArea(
          child: Column(
            children: [
              ModalTopBar(
                testId: "favorite_token_page_top_bar",
                title: S.of(context).favorite_token,
                leadingIcon: const Icon(Icons.arrow_back_ios_new),
                leadingSemanticLabel: S.of(context).seed_alert_back,
                onLeadingPressed: Navigator.of(context).pop,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    spacing: 24,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          S.of(context).favorite_token_desc,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            letterSpacing: -0.06,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Observer(
                        builder: (_) => Column(
                          children: [
                            for (final (index, token)
                                in _homeSettingsViewModel.enabledTokens.indexed)
                              TokenRow(
                                viewModel: _homeSettingsViewModel,
                                token: token,
                                iconSize: 24,
                                showBalance: false,
                                isFirstInSection: index == 0,
                                isLastInSection:
                                    index == _homeSettingsViewModel.enabledTokens.length - 1,
                                onTap: () {
                                  unawaited(_homeSettingsViewModel.setFavoriteToken(token));
                                  Navigator.of(context).pop();
                                },
                                trailing: CakeImageWidget(
                                  imageUrl: "assets/new-ui/arrow_forward.svg",
                                  height: 14,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

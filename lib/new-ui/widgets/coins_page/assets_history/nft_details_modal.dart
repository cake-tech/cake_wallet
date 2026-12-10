import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/entities/nft_asset.dart";
import "package:cake_wallet/entities/solana_nft_asset_model.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/coins_page/assets_history/nft_image.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/reactions/wallet_connect.dart";
import "package:cake_wallet/routes.dart";
import "package:cake_wallet/src/screens/dashboard/pages/nft_send_page.dart";
import "package:cake_wallet/src/widgets/alert_with_two_actions.dart";
import "package:cake_wallet/src/widgets/base_alert_dialog.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/new_list_section.dart";
import "package:cake_wallet/themes/core/theme_extension.dart";
import "package:cake_wallet/utils/show_pop_up.dart";
import "package:cake_wallet/view_model/dashboard/nft_view_model.dart";
import "package:flutter/material.dart";
import "package:flutter_mobx/flutter_mobx.dart";
import "package:modal_bottom_sheet/modal_bottom_sheet.dart";
import "package:url_launcher/url_launcher.dart";

class NFTDetailsModal extends StatelessWidget {
  const NFTDetailsModal({required this.nft, required this.nftViewModel, super.key});

  final NFTAsset nft;
  final NFTViewModel nftViewModel;

  static const _buttonsBottomGap = 24.0;
  static const _buttonsHeight = 52.0;
  static const _fadeHeight = 125.0;

  SolanaNFTAssetModel? get _sendable {
    final nft = this.nft;

    return nft is SolanaNFTAssetModel && (nft.mint?.isNotEmpty ?? false) && nft.isOwned != false
        ? nft
        : null;
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
          ),
          child: Observer(
            builder: (context) {
              final colorScheme = Theme.of(context).colorScheme;
              final bottomInset = MediaQuery.of(context).viewPadding.bottom;
              final isHidden = nftViewModel.isHidden(nft);
              final isFlagged = nftViewModel.isFlagged(nft);
              final sendable = _sendable;
              final hasButtons = isHidden || sendable != null;

              return Column(
                children: [
                  ModalTopBar(
                    testId: "nft_details_modal_top_bar",
                    title: S.of(context).nft_details,
                    leadingIcon: const Icon(Icons.close),
                    leadingSemanticLabel: S.of(context).close,
                    onLeadingPressed: Navigator.of(context).pop,
                    trailingIcon: isHidden
                        ? null
                        : CakeImageWidget(
                            imageUrl: "assets/new-ui/hide.svg",
                            colorFilter: ColorFilter.mode(colorScheme.primary, BlendMode.srcIn),
                          ),
                    trailingSemanticLabel: S.of(context).hide,
                    onTrailingPressed: () => _hide(context),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        SingleChildScrollView(
                          controller: ModalScrollController.of(context),
                          child: Padding(
                            padding: EdgeInsets.only(
                              left: 28,
                              right: 28,
                              bottom: bottomInset +
                                  _buttonsBottomGap +
                                  (hasButtons ? _buttonsHeight + _buttonsBottomGap : 0),
                            ),
                            child: _buildDetails(context, isHidden: isHidden, isFlagged: isFlagged),
                          ),
                        ),
                        if (hasButtons)
                          ..._buildPinnedButtons(
                            context,
                            isHidden: isHidden,
                            isFlagged: isFlagged,
                            sendable: sendable,
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      );

  List<Widget> _buildPinnedButtons(
    BuildContext context, {
    required bool isHidden,
    required bool isFlagged,
    required SolanaNFTAssetModel? sendable,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return [
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: IgnorePointer(
          child: Container(
            height: bottomInset + _fadeHeight,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [colorScheme.surface, colorScheme.surface.withAlpha(0)],
              ),
            ),
          ),
        ),
      ),
      Positioned(
        left: 18,
        right: 18,
        bottom: bottomInset + _buttonsBottomGap,
        child: Row(
          spacing: 8,
          children: [
            if (isHidden)
              Expanded(
                child: NewPrimaryButton(
                  onPressed: () => isFlagged ? _unflag(context) : _show(context),
                  text: isFlagged ? S.of(context).nft_not_spam : S.of(context).nft_show,
                  color: colorScheme.primary,
                  textColor: colorScheme.onPrimary,
                ),
              ),
            if (sendable != null)
              Expanded(
                child: NewPrimaryButton(
                  onPressed: () => _send(context, sendable),
                  text: S.of(context).send,
                  color: isHidden ? colorScheme.surfaceContainer : colorScheme.primary,
                  textColor: isHidden ? colorScheme.primary : colorScheme.onPrimary,
                  image: isFlagged
                      ? CakeImageWidget(
                          imageUrl: "assets/new-ui/warning.svg",
                          width: 24,
                          height: 24,
                          color: colorScheme.primary,
                        )
                      : null,
                ),
              ),
          ],
        ),
      ),
    ];
  }

  Widget _buildDetails(BuildContext context, {required bool isHidden, required bool isFlagged}) {
    final colorScheme = Theme.of(context).colorScheme;
    final wallet = nftViewModel.appStore.wallet!;
    final nft = this.nft;
    final name = nft.displayName ?? "";
    final description = nftViewModel.descriptionOf(nft) ?? "";
    final collectionName = nft.collectionName ?? "";

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 24,
      children: [
        NFTImage(
          imageUrl: nft.imageUrl,
          isHidden: isHidden,
          isFlagged: isFlagged,
          borderRadius: 12,
          badgeIconSize: 48,
        ),
        if (name.isNotEmpty || description.isNotEmpty || isFlagged)
          _buildNameAndDescription(
            context,
            name: name,
            description: description,
            isFlagged: isFlagged,
          ),
        NewListSections(
          sections: {
            "details": [
              if (collectionName.isNotEmpty)
                _buildInfoRow(
                  context,
                  keyValue: "nft_collection",
                  label: S.of(context).nft_collection,
                  value: collectionName,
                ),
              _buildInfoRow(
                context,
                keyValue: "nft_network",
                label: S.of(context).network,
                value: networkDisplayName(wallet.type, wallet.chainId),
                iconPath: wallet.currency.chainIconPath,
              ),
              if (nft is SolanaNFTAssetModel && nft.isOwned == false)
                _buildInfoRow(
                  context,
                  keyValue: "nft_view_only",
                  label: S.of(context).watching,
                  value: S.of(context).nft_not_held_by_wallet,
                ),
            ],
          },
        ),
        if (nft.traits.isNotEmpty)
          NewListSections(
            showHeader: true,
            sections: {
              S.of(context).nft_properties: [
                for (final (index, trait) in nft.traits.indexed)
                  _buildInfoRow(
                    context,
                    keyValue: "nft_trait_$index",
                    label: trait.type,
                    value: trait.value,
                  ),
              ],
            },
          ),
        NewListSections(
          sections: {
            "links": [
              for (final link in nftViewModel.externalLinks(nft))
                ListItemRegularRow(
                  keyValue: link.host,
                  label: S.of(context).nft_see_on(link.host),
                  onTap: () => launchUrl(link, mode: LaunchMode.externalApplication),
                  foregroundColor: colorScheme.primary,
                  trailingIconPath: "assets/new-ui/external_link.svg",
                  trailingIconSize: 16,
                ),
            ],
          },
        ),
      ],
    );
  }

  Widget _buildNameAndDescription(
    BuildContext context, {
    required String name,
    required String description,
    required bool isFlagged,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (name.isNotEmpty || isFlagged)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                if (name.isNotEmpty)
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                if (isFlagged)
                  Text(
                    S.of(context).nft_marked_as_spam,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: context.customColors.warningOutlineColor,
                    ),
                  ),
              ],
            ),
          ),
        if (description.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(
                  S.of(context).description,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.outline,
                  ),
                ),
                Text(description, style: TextStyle(fontSize: 12, color: colorScheme.outline)),
              ],
            ),
          ),
      ],
    );
  }

  ListItemRegularRow _buildInfoRow(
    BuildContext context, {
    required String keyValue,
    required String label,
    required String value,
    String? iconPath,
  }) =>
      ListItemRegularRow(
        keyValue: keyValue,
        label: label,
        showArrow: false,
        foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        trailingWidget: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width / 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              if (iconPath != null) CakeImageWidget(imageUrl: iconPath, width: 12, height: 12),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                ),
              ),
            ],
          ),
        ),
      );

  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required Widget content,
    required String leftButtonText,
    required String rightButtonText,
    required bool leftButtonConfirms,
  }) async {
    final confirmed = await showPopUp<bool>(
      context: context,
      builder: (dialogContext) => AlertWithTwoActions(
        alertTitle: title,
        alertContent: "",
        alertContentTextWidget: content,
        leftButtonText: leftButtonText,
        rightButtonText: rightButtonText,
        leftAlertButtonStyle: AlertButtonStyle(
          backgroundColor: Theme.of(dialogContext).colorScheme.primary,
          textColor: Theme.of(dialogContext).colorScheme.onPrimary,
          fontWeight: FontWeight.w500,
        ),
        rightAlertButtonStyle: AlertButtonStyle.secondary(dialogContext),
        actionLeftButton: () => Navigator.of(dialogContext).pop(leftButtonConfirms),
        actionRightButton: () => Navigator.of(dialogContext).pop(!leftButtonConfirms),
      ),
    );

    return confirmed ?? false;
  }

  Future<void> _hide(BuildContext context) async {
    final textStyle = Theme.of(context).textTheme.bodyMedium;
    final colorScheme = Theme.of(context).colorScheme;

    final confirmed = await _confirm(
      context,
      title: S.of(context).nft_hide_title,
      content: Column(
        spacing: 12,
        children: [
          Text(
            S.of(context).nft_hide_confirm,
            textAlign: TextAlign.center,
            style: textStyle?.copyWith(color: colorScheme.onSurface),
          ),
          Text(
            S.of(context).nft_hide_reversible,
            textAlign: TextAlign.center,
            style: textStyle?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
      leftButtonText: S.of(context).cancel,
      rightButtonText: S.of(context).continue_text,
      leftButtonConfirms: false,
    );

    if (confirmed) {
      await nftViewModel.setHidden(nft, hidden: true);
    }
  }

  Future<void> _show(BuildContext context) async {
    final confirmed = await _confirm(
      context,
      title: S.of(context).nft_show_title,
      content: Text(
        S.of(context).nft_show_confirm,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
      ),
      leftButtonText: S.of(context).continue_text,
      rightButtonText: S.of(context).cancel,
      leftButtonConfirms: true,
    );

    if (confirmed) {
      await nftViewModel.setHidden(nft, hidden: false);
    }
  }

  Future<void> _unflag(BuildContext context) async {
    final textStyle = Theme.of(context).textTheme.bodyMedium;
    final colorScheme = Theme.of(context).colorScheme;

    final confirmed = await _confirm(
      context,
      title: S.of(context).nft_unflag_title,
      content: Column(
        spacing: 12,
        children: [
          Text(
            S.of(context).nft_unflag_confirm,
            textAlign: TextAlign.center,
            style: textStyle?.copyWith(color: colorScheme.onSurface),
          ),
          Text(
            S.of(context).nft_unflag_caution,
            textAlign: TextAlign.center,
            style: textStyle?.copyWith(color: context.customColors.warningOutlineColor),
          ),
        ],
      ),
      leftButtonText: S.of(context).cancel,
      rightButtonText: S.of(context).continue_text,
      leftButtonConfirms: false,
    );

    if (confirmed) {
      await nftViewModel.setHidden(nft, hidden: false);
    }
  }

  Future<void> _send(BuildContext context, SolanaNFTAssetModel nft) async {
    final walletName = nftViewModel.currentWalletName!;

    if (nftViewModel.isFlagged(nft)) {
      final confirmed = await _confirm(
        context,
        title: S.of(context).nft_send_flagged_title,
        content: Text(
          S.of(context).nft_send_flagged_confirm,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: context.customColors.warningOutlineColor,
              ),
        ),
        leftButtonText: S.of(context).cancel,
        rightButtonText: S.of(context).continue_text,
        leftButtonConfirms: false,
      );

      if (!confirmed || !context.mounted) {
        return;
      }
    }

    final sent = await Navigator.of(context).pushNamed(
      Routes.nftSendPage,
      arguments: NFTSendPageArguments(asset: nft),
    );

    if (sent != true) {
      return;
    }

    if (context.mounted) {
      Navigator.of(context).pop();
    }

    await nftViewModel.onNFTSent(walletName, nft.mint!);
  }
}

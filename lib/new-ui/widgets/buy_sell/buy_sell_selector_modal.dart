import "package:cake_wallet/di.dart";
import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/main.dart";
import "package:cake_wallet/new-ui/modal_navigator.dart";
import "package:cake_wallet/new-ui/pages/buy_sell/buy_sell_amount_page.dart";
import "package:cake_wallet/new-ui/viewmodels/charts/charts_bloc.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import "package:cake_wallet/themes/core/theme_extension.dart";
import "package:cake_wallet/view_model/buy/buy_sell_view_model.dart";
import "package:flutter/material.dart";

class BuySellSelectorModal extends StatelessWidget {
  const BuySellSelectorModal({super.key});

  @override
  Widget build(BuildContext context) => Container(
        decoration: RoundedDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          gradient: LinearGradient(
            colors: [
              Theme.of(context).colorScheme.surface,
              Theme.of(context).colorScheme.surfaceDim,
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            spacing: 24,
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox.shrink(),
              Text(
                S.of(context).buy_or_sell,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
              ),
              Text(
                S.of(context).buy_or_sell_desc,
                style:
                    TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Column(
                  spacing: 12,
                  children: [
                    BuySellSelectorModalButton(
                      title: S.of(context).buy_crypto,
                      description: S.of(context).buy_crypto_desc,
                      iconPath: "assets/new-ui/plus.svg",
                      onTap: () => openBuySellPage(context, BuySellPageMode.buy),
                    ),
                    BuySellSelectorModalButton(
                      title: S.of(context).sell_crypto,
                      description: S.of(context).sell_crypto_desc,
                      iconPath: "assets/new-ui/sell.svg",
                      onTap: () => openBuySellPage(context, BuySellPageMode.sell),
                    ),
                  ],
                ),
              ),
              const SizedBox.shrink(),
            ],
          ),
        ),
      );

  void openBuySellPage(BuildContext context, BuySellPageMode mode) {
    Navigator.of(context).pop();
    final page = getIt.get<NewBuySellAmountPage>(param1: NewBuySellParams(mode: mode));
    showModalBottomSheet(
      useSafeArea: true,
      isScrollControlled: true,
      context: navigatorKey.currentContext!,
      builder: (modalContext) => ModalNavigator(
        rootPage: page,
        parentContext: modalContext,
      ),
    );
  }
}

class BuySellSelectorModalButton extends StatelessWidget {
  const BuySellSelectorModalButton({
    required this.title,
    required this.description,
    required this.iconPath,
    required this.onTap,
    super.key,
  });

  final String title;
  final String description;
  final String iconPath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: RoundedDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              width: 1,
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
            ),
            gradient: LinearGradient(
              colors: [
                context.customColors.cardGradientColorPrimary,
                context.customColors.cardGradientColorSecondary,
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              spacing: 20,
              children: [
                CakeImageWidget(
                  imageUrl: iconPath,
                  width: 55,
                  height: 55,
                  colorFilter: ColorFilter.mode(
                    Theme.of(context).colorScheme.onSurfaceVariant,
                    BlendMode.srcIn,
                  ),
                ),
                Column(
                  spacing: 8,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 16),
                    ),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}

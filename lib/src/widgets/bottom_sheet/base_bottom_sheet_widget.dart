import 'package:cake_wallet/src/widgets/primary_button.dart';
import 'package:cake_wallet/src/widgets/standard_slide_button_widget.dart';
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import 'package:flutter/material.dart';

enum FooterType { none, slideActionButton, singleActionButton, doubleActionButton }

abstract class BaseBottomSheet extends StatelessWidget {
  const BaseBottomSheet({
    super.key,
    required this.titleText,
    this.titleIconPath,
    required this.footerType,
    this.slideActionButtonText,
    this.onSlideActionComplete,
    this.isSlideActionEnabled = true,
    this.singleActionButtonText,
    this.accessibleNavigationModeSlideActionButtonText,
    this.onSingleActionButtonPressed,
    this.singleActionButtonKey,
    this.doubleActionLeftButtonText,
    this.doubleActionRightButtonText,
    this.onLeftActionButtonPressed,
    this.onRightActionButtonPressed,
    this.leftActionButtonKey,
    this.rightActionButtonKey,
    required this.maxHeight,
  });

  final String titleText;
  final String? titleIconPath;
  final FooterType footerType;
  final String? slideActionButtonText;
  final VoidCallback? onSlideActionComplete;
  final bool isSlideActionEnabled;
  final String? singleActionButtonText;
  final String? accessibleNavigationModeSlideActionButtonText;
  final VoidCallback? onSingleActionButtonPressed;
  final Key? singleActionButtonKey;
  final String? doubleActionLeftButtonText;
  final String? doubleActionRightButtonText;
  final VoidCallback? onLeftActionButtonPressed;
  final VoidCallback? onRightActionButtonPressed;
  final Key? leftActionButtonKey;
  final Key? rightActionButtonKey;
  final double maxHeight;

  Widget contentWidget(BuildContext context);

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: RoundedClip(
        borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(30.0), topRight: Radius.circular(30.0)),
        child: Container(
          color: Theme.of(context).colorScheme.surface,
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _buildHeader(context),
                contentWidget(context),
                buildFooter(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) => Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 64,
            height: 5,
            decoration: RoundedDecoration(
              borderRadius: BorderRadius.circular(4),
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (titleIconPath != null) ...[
                Image.asset(titleIconPath!, height: 24, width: 24),
                const SizedBox(width: 6),
              ],
              Text(
                titleText,
                style: Theme.of(context).textTheme.titleLarge!.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.none,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 13),
        ],
      );

  Widget buildFooter(BuildContext context) {
    switch (footerType) {
      case FooterType.none:
        return const SizedBox.shrink();

      case FooterType.slideActionButton:
        return Padding(
          padding: const EdgeInsets.fromLTRB(40, 12, 40, 24),
          child: StandardSlideButton(
            key: ValueKey('base_bottom_sheet_widget_standard_slide_button_key'),
            buttonText: slideActionButtonText ?? '',
            onSlideComplete: onSlideActionComplete ?? () {},
            accessibleNavigationModeButtonText: accessibleNavigationModeSlideActionButtonText ?? '',
            isDisabled: !isSlideActionEnabled,
          ),
        );

      case FooterType.singleActionButton:
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: LoadingPrimaryButton(
            key: singleActionButtonKey,
            text: singleActionButtonText ?? '',
            onPressed: onSingleActionButtonPressed ?? () {},
            color: Theme.of(context).colorScheme.primary,
            textColor: Theme.of(context).colorScheme.onPrimary,
            isLoading: false,
            isDisabled: false,
          ),
        );

      case FooterType.doubleActionButton:
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Row(
            children: [
              Expanded(
                child: PrimaryButton(
                    key: leftActionButtonKey,
                    text: doubleActionLeftButtonText ?? '',
                    onPressed: onLeftActionButtonPressed,
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    textColor: Theme.of(context).colorScheme.onSecondaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: PrimaryButton(
                  key: rightActionButtonKey,
                  text: doubleActionRightButtonText ?? '',
                  onPressed: onRightActionButtonPressed,
                  color: Theme.of(context).colorScheme.primary,
                  textColor: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ],
          ),
        );
    }
  }
}

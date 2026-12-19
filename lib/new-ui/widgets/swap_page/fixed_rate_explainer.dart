import "package:cake_wallet/generated/i18n.dart";
import "package:cake_wallet/new-ui/widgets/new_primary_button.dart";
import "package:cake_wallet/new-ui/widgets/receive_page/receive_top_bar.dart";
import "package:cake_wallet/src/widgets/cake_image_widget.dart";
import "package:flutter/material.dart";

class FixedRateExplainer extends StatelessWidget {
  const FixedRateExplainer({super.key});

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: .min,
          spacing: 48,
          children: [
            ModalTopBar(
              title: "",
              leadingWidget: Text(
                S.of(context).swap_rates,
                style: const TextStyle(fontSize: 20, fontWeight: .w600),
              ),
              leadingSemanticLabel: S.of(context).swap_rates,
              trailingIcon: const Icon(Icons.close),
              trailingSemanticLabel: S.of(context).close,
              onTrailingPressed: Navigator.of(context).pop,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Column(
                mainAxisSize: .min,
                spacing: 24,
                children: [
                  _FixedRateExplainerSegment(
                    iconPath: "assets/new-ui/rate_fixed.svg",
                    iconColor: Theme.of(context).colorScheme.primary,
                    title: S.of(context).fixed_rate,
                    text: TextSpan(
                      children: [
                        TextSpan(text: S.of(context).fixed_rate_explainer_fixed_rate_1),
                        TextSpan(
                          text: S.of(context).fixed_rate_explainer_fixed_rate_2,
                          style: TextStyle(color: Theme.of(context).colorScheme.primary),
                        ),
                        TextSpan(text: S.of(context).fixed_rate_explainer_fixed_rate_3),
                      ],
                    ),
                  ),

                  _FixedRateExplainerSegment(
                    iconPath: "assets/new-ui/rate_variable.svg",
                    iconColor: Theme.of(context).colorScheme.onSurfaceVariant,
                    title: S.of(context).variable_rate_standard,
                    text: TextSpan(
                      children: [
                        TextSpan(text: S.of(context).fixed_rate_explainer_float_rate_1),
                        TextSpan(
                          text: S.of(context).fixed_rate_explainer_float_rate_2,
                          style: TextStyle(color: Theme.of(context).colorScheme.primary),
                        ),
                        TextSpan(text: S.of(context).fixed_rate_explainer_float_rate_3),
                      ],
                    ),
                  ),
                  Text(
                    S.of(context).fixed_rate_explainer_desc,
                    textAlign: .center,
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.only(left: 18,right:18,bottom: 8),
              child: NewPrimaryButton(
                onPressed: Navigator.of(context).pop,
                text: S.of(context).continue_text,
                color: Theme.of(context).colorScheme.primary,
                textColor: Theme.of(context).colorScheme.onPrimary,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _FixedRateExplainerSegment extends StatelessWidget {
  const _FixedRateExplainerSegment({
    required this.iconPath,
    required this.iconColor,
    required this.title,
    required this.text,
  });

  final String iconPath;
  final Color iconColor;
  final String title;
  final TextSpan text;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 12,
    children: [
      CakeImageWidget(
        imageUrl: iconPath,
        width: 75,
        height: 75,
        colorFilter: ColorFilter.mode(iconColor, .srcIn),
      ),
      Text(title, style: const TextStyle(fontSize: 16, fontWeight: .w500)),
      Text.rich(text, textAlign:.center,),
    ],
  );
}

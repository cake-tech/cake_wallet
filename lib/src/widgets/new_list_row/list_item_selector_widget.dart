import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/src/widgets/new_list_row/list_Item_style_wrapper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/svg.dart';

class ListItemSelectorWidget extends StatelessWidget {
  const ListItemSelectorWidget({
    super.key,
    required this.keyValue,
    required this.label,
    required this.options,
    required this.selectedIndex,
    required this.onChanged,
    this.isFirstInSection = false,
    this.isLastInSection = false,
    this.onTap,
    this.testId,
    this.optionImagePath,
    this.leadingEndWidget,
  });

  final String keyValue;
  final String label;
  final List<String> options;
  final String? optionImagePath;
  final Widget? leadingEndWidget;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final bool isFirstInSection;
  final bool isLastInSection;
  final VoidCallback? onTap;
  final String? testId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListItemStyleWrapper(
        testId: testId,
        onTap: onTap,
        isFirstInSection: isFirstInSection,
        isLastInSection: isLastInSection,
        builder: (context, textStyle, labelStyle) => Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Flexible(child: Text(label, style: textStyle)),
                    if (leadingEndWidget != null) leadingEndWidget!,
                  ],
                ),
              ),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4.0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 8,
                    children: [
                      if (optionImagePath != null)
                        CakeImageWidget(imageUrl: optionImagePath, width: 18, height: 18),
                      Flexible(
                        child: Text(
                          options[selectedIndex],
                          style: labelStyle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      CakeImageWidget(
                        imageUrl: "assets/new-ui/chooser.svg",
                        colorFilter:
                            ColorFilter.mode(theme.colorScheme.onSurfaceVariant, BlendMode.srcIn),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ));
  }
}

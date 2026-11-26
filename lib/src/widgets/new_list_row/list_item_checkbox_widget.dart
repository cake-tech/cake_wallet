import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import 'package:cake_wallet/src/widgets/new_list_row/list_Item_style_wrapper.dart';
import 'package:cake_wallet/src/widgets/new_list_row/new_simple_checkbox.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class ListItemCheckboxWidget extends StatefulWidget {
  const ListItemCheckboxWidget({
    super.key,
    required this.keyValue,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitleColor,
    this.onTap,
    this.isFirstInSection = false,
    this.isLastInSection = false,
    this.subtitle,
    this.iconPath,
    this.showArrow = false,
    this.isDense = false,
    this.testId,
  });

  final String keyValue;
  final String label;
  final String? subtitle;
  final String? iconPath;
  final bool showArrow;
  final bool value;
  final Color? subtitleColor;
  final VoidCallback? onTap;
  final ValueChanged<bool> onChanged;
  final bool isFirstInSection;
  final bool isLastInSection;
  final bool isDense;
  final String? testId;

  @override
  State<ListItemCheckboxWidget> createState() => _ListItemCheckboxWidgetState();
}

class _ListItemCheckboxWidgetState extends State<ListItemCheckboxWidget> {
  @override
  Widget build(BuildContext context) {
    final row = ListItemStyleWrapper(
      testId: widget.testId,
      mergeTestId: widget.onTap == null,
      hasLeading: widget.iconPath != null,
      onTap: widget.onTap ??
          () {
            widget.onChanged(!widget.value);
          },
      isFirstInSection: widget.isFirstInSection,
      height: widget.isDense
          ? (widget.subtitle != null ? 62 : 48)
          : (widget.subtitle != null ? 64 : 50),
      isLastInSection: widget.isLastInSection,
      isDense: widget.isDense,
      builder: (context, textStyle, labelStyle) {
        final iconSize = widget.isDense ? 24.0 : 26.0;

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                spacing: 12,
                children: [
                  if (widget.iconPath != null)
                    widget.iconPath!.toLowerCase().endsWith("svg")
                        ? CakeImageWidget(
                            imageUrl: widget.iconPath!,
                            height: iconSize,
                            width: iconSize,
                          )
                        : Image.asset(
                            widget.iconPath!,
                            width: iconSize,
                            height: iconSize,
                          ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.max,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(widget.label, style: widget.isDense ? textStyle : null),
                            ),
                            if (widget.showArrow)
                              Icon(
                                Icons.chevron_right,
                                size: 18,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              )
                          ],
                        ),
                        if (widget.subtitle != null && widget.isDense)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              widget.subtitle!,
                              style: labelStyle.copyWith(
                                fontSize: 12,
                                fontWeight: FontWeight.w400,
                                letterSpacing: -0.06,
                                color: widget.subtitleColor,
                              ),
                            ),
                          )
                        else if (widget.subtitle != null)
                          Text(
                            widget.subtitle!,
                            style: TextStyle(
                                fontSize: 12,
                                color: widget.subtitleColor ??
                                    Theme.of(context).colorScheme.onSurfaceVariant),
                          )
                      ],
                    ),
                  ),
                ],
              ),
            ),
            NewSimpleCheckbox(
              checkIconSize: widget.isDense ? 16 : 20,
              value: widget.value,
              semanticLabel: widget.onTap == null ? null : widget.label,
              onChanged: (newValue) {
                widget.onChanged(newValue);
              },
            ),
          ],
        );
      },
    );

    return widget.testId == null && widget.onTap == null ? MergeSemantics(child: row) : row;
  }
}

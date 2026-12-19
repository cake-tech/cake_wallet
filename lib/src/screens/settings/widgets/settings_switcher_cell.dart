import 'package:cake_wallet/src/widgets/standard_list.dart';
import 'package:cake_wallet/src/widgets/standard_switch.dart';
import "package:cake_wallet/themes/core/rounded_shapes.dart";
import "package:cake_wallet/utils/test_id.dart";
import 'package:flutter/material.dart';

class SettingsSwitcherCell extends StandardListRow {
  SettingsSwitcherCell({
    required String title,
    required this.value,
    this.onValueChange,
    Decoration? decoration,
    this.leading,
    void Function(BuildContext context)? onTap,
    Key? key,
    this.padding,
    this.switchBackgroundColor,
    this.height = 56,
    String? testId,
  }) : super(title: title, isSelected: false, decoration: decoration, onTap: onTap, key: key, testId: testId);

  final bool value;
  final Color? switchBackgroundColor;
  final void Function(BuildContext context, bool value)? onValueChange;
  final Widget? leading;
  final EdgeInsets? padding;
  final double? height;

  @override
  Widget buildTrailing(BuildContext context) => Semantics(
        container: onTap != null,
        label: onTap != null ? title : null,
        child: StandardSwitch(
          value: value,
          onTapped: () => onValueChange?.call(context, !value),
          backgroundColor: switchBackgroundColor,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final leading = buildLeading(context);
    final trailing = buildTrailing(context);
    final row = TestId.merge(testId ?? TestId.fromKey(key), child: Container(
      height: height,
      padding: padding ?? EdgeInsets.only(left: 12, right: 12),
      child: TextButton(
        onPressed: () {
          if (onTap != null) {
            onTap!.call(context);
          } else {
            onValueChange?.call(context, !value);
          }
        },
        style: ButtonStyle(
          padding: WidgetStateProperty.all(padding ?? null),
          //backgroundColor: MaterialStateProperty.all(Theme.of(context).colorScheme.surfaceContainer),
          shape: WidgetStateProperty.all(
            RoundedBorder(
              borderRadius: BorderRadius.all(Radius.circular(10)),
            ),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            if (leading != null) leading,
            buildCenter(context, hasLeftOffset: leading != null),
            trailing,
          ],
        ),
      ),
    ),
    );
    return onTap == null ? MergeSemantics(child: row) : row;
  }

  @override
  Widget? buildLeading(BuildContext context) => leading;
}

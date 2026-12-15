import "package:cake_wallet/themes/core/rounded_shapes.dart";
import 'package:cake_wallet/themes/core/theme_extension.dart';
import "package:cake_wallet/utils/test_id.dart";
import 'package:flutter/material.dart';

class StandardSwitch extends StatefulWidget {
  const StandardSwitch({
    required this.value,
    required this.onTapped,
    this.backgroundColor,
    this.backgroundColorActive,
    this.testId,
    super.key,
  });

  final bool value;
  final Color? backgroundColor;
  final Color? backgroundColorActive;
  final VoidCallback onTapped;
  final String? testId;
  @override
  StandardSwitchState createState() => StandardSwitchState();
}

class StandardSwitchState extends State<StandardSwitch> {
  @override
  Widget build(BuildContext context) {
    return Semantics(
      identifier: widget.testId ?? TestId.fromKey(widget.key),
      toggled: widget.value,
      child: GestureDetector(
        onTap: widget.onTapped,
        child: AnimatedContainer(
          padding: EdgeInsets.only(left: 2.0, right: 2.0),
          alignment: widget.value ? Alignment.centerRight : Alignment.centerLeft,
          duration: Duration(milliseconds: 250),
          width: 50,
          height: 28,
          decoration: RoundedDecoration(
            color: widget.value
                ? widget.backgroundColorActive ?? Theme.of(context).colorScheme.primary
                : widget.backgroundColor ?? context.currentTheme.customColors.toggleColorOffState,
            borderRadius: const BorderRadius.all(Radius.circular(14)),
          ),
          child: Container(
            width: 24.0,
            height: 24.0,
            decoration: BoxDecoration(
              color: context.currentTheme.isDark
                  ? Theme.of(context).colorScheme.surface
                  : context.currentTheme.customColors.toggleKnobStateColor,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }
}

import "package:cake_wallet/src/widgets/new_list_row/list_Item_style_wrapper.dart";
import "package:cake_wallet/utils/test_id.dart";
import "package:flutter/material.dart";

class ListItemTextFieldWidget extends StatefulWidget {
  const ListItemTextFieldWidget({
    required this.keyValue, required this.label, required this.controller, super.key,
    this.validator,
    this.onChanged,
    this.onFieldSubmitted,
    this.focusNode,
    this.isFirstInSection = false,
    this.isLastInSection = false,
    this.height = 50,
    this.border = InputBorder.none,
    this.focusedBorder = InputBorder.none,
    this.enabledBorder = InputBorder.none,
    this.disabledBorder = InputBorder.none,
    this.suffixIcon,
    this.suffixIconConstraints,
    this.testId,
    this.floatingLabelBehavior,
    this.textFontSize,
  });

  final String keyValue;
  final String label;
  final TextEditingController controller;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onFieldSubmitted;
  final FocusNode? focusNode;
  final bool isFirstInSection;
  final bool isLastInSection;
  final double height;
  final InputBorder border;
  final InputBorder focusedBorder;
  final InputBorder enabledBorder;
  final InputBorder disabledBorder;
  final Widget? suffixIcon;
  final BoxConstraints? suffixIconConstraints;
  final String? testId;
  final FloatingLabelBehavior? floatingLabelBehavior;
  final double? textFontSize;

  @override
  State<ListItemTextFieldWidget> createState() => _ListItemTextFieldWidgetState();
}

class _ListItemTextFieldWidgetState extends State<ListItemTextFieldWidget> {
  @override
  Widget build(BuildContext context) => ListItemStyleWrapper(
        isFirstInSection: widget.isFirstInSection,
        isLastInSection: widget.isLastInSection,
        height: widget.height,
        builder: (context, textStyle, labelStyle) => Row(
          children: [
            Expanded(
              child: TestId.container(
                widget.testId,
                child: TextFormField(
                  controller: widget.controller,
                  validator: widget.validator,
                  onChanged: widget.onChanged,
                  onFieldSubmitted: widget.onFieldSubmitted,
                  focusNode: widget.focusNode,
                  style: textStyle.copyWith(fontSize: widget.textFontSize),
                  decoration: InputDecoration(
                    labelText: widget.label,
                    labelStyle: labelStyle,
                    floatingLabelBehavior: widget.floatingLabelBehavior,
                    border: widget.border,
                    focusedBorder: widget.focusedBorder,
                    enabledBorder: widget.enabledBorder,
                    disabledBorder: widget.disabledBorder,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 7),
                    suffixIcon: widget.suffixIcon,
                    suffixIconConstraints: widget.suffixIconConstraints,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}

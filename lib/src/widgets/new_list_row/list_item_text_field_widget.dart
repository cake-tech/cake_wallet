import "package:cake_wallet/src/widgets/new_list_row/list_Item_style_wrapper.dart";
import "package:cake_wallet/utils/test_id.dart";
import "package:flutter/material.dart";

class ListItemTextFieldWidget extends StatefulWidget {
  const ListItemTextFieldWidget({
    required this.keyValue,
    required this.label,
    required this.controller,
    super.key,
    this.validator,
    this.onChanged,
    this.onFieldSubmitted,
    this.focusNode,
    this.isFirstInSection = false,
    this.isLastInSection = false,
    this.backgroundColor,
    this.testId,
    this.suffix,
    this.keyboardType,
    this.textInputAction,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.unfocusOnTapOutside = false,
    this.height = 50,
    this.cornerRadius = 18,
    this.textStyle,
    this.labelStyle,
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
  final Color? backgroundColor;
  final String? testId;
  final Widget? suffix;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool autocorrect;
  final bool enableSuggestions;
  final bool unfocusOnTapOutside;
  final double height;
  final double cornerRadius;
  final TextStyle? textStyle;
  final TextStyle? labelStyle;

  @override
  State<ListItemTextFieldWidget> createState() => _ListItemTextFieldWidgetState();
}

class _ListItemTextFieldWidgetState extends State<ListItemTextFieldWidget> {
  @override
  Widget build(BuildContext context) => ListItemStyleWrapper(
    isFirstInSection: widget.isFirstInSection,
    isLastInSection: widget.isLastInSection,
    backgroundColor: widget.backgroundColor,
    height: widget.height,
    cornerRadius: widget.cornerRadius,
    builder: (context, defaultTextStyle, defaultLabelStyle) {
      final textStyle = defaultTextStyle.merge(widget.textStyle);
      final labelStyle = defaultLabelStyle.merge(widget.labelStyle);
      return Row(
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
                keyboardType: widget.keyboardType,
                textInputAction: widget.textInputAction,
                autocorrect: widget.autocorrect,
                enableSuggestions: widget.enableSuggestions,
                onTapOutside: widget.unfocusOnTapOutside
                    ? (_) => FocusScope.of(context).unfocus()
                    : null,
                style: textStyle,
                decoration: InputDecoration(
                  labelText: widget.label,
                  labelStyle: labelStyle,
                  filled: false,
                  border: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 7),
                ),
              ),
            ),
          ),
          if (widget.suffix != null) ...[const SizedBox(width: 8), widget.suffix!],
        ],
      );
    },
  );
}

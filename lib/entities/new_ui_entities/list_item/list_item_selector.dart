import 'package:cake_wallet/entities/new_ui_entities/list_item/list_item.dart';
import 'package:flutter/material.dart';

class ListItemSelector extends ListItem {
  const ListItemSelector({
    required this.options,
    required super.keyValue,
    required super.label,
    super.testId,
    this.trailingText,
    this.optionImagePath,
    required this.onTap,
    this.leadingEndWidget,
  });

  final String? trailingText;
  final String? optionImagePath;
  final VoidCallback onTap;
  final Widget? leadingEndWidget;
  final List<String> options;
}

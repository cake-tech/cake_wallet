import "package:cake_wallet/entities/new_ui_entities/list_item/list_Item_checkbox.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_dropdown.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_expansion_tile.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_regular_row.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_selector.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_text_field.dart";
import "package:cake_wallet/entities/new_ui_entities/list_item/list_item_toggle.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_checkbox_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_dropdown_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_expansion_tile_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_regular_row_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_selector_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_text_field_widget.dart";
import "package:cake_wallet/src/widgets/new_list_row/list_item_toggle_widget.dart";
import "package:flutter/material.dart";

class ListSectionHeader extends StatelessWidget {
  const ListSectionHeader({required this.title, this.leading, super.key});

  final String title;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (leading != null) ExcludeSemantics(child: leading!),
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      );
}

class NewListSections extends StatelessWidget {
  const NewListSections(
      {super.key,
      required this.sections,
      this.controllers = const {},
      this.tapHandlers = const {},
      this.headerWidgets = const {},
      this.getCheckboxValue,
      this.updateCheckboxValue,
      this.showHeader = false});

  final Map<String, List<ListItem>> sections;
  final Map<String, TextEditingController> controllers;
  final bool Function(String key)? getCheckboxValue;
  final void Function(String key, bool value)? updateCheckboxValue;
  final Map<String, VoidCallback> tapHandlers;
  final Map<String, Widget> headerWidgets;
  final bool showHeader;

  static const double sectionSpacing = 20;

  @override
  Widget build(BuildContext context) {
    final entries = sections.entries.toList();

    return Column(
      children: [
        for (int i = 0; i < entries.length; i++) ...[
          if (i > 0) const SizedBox(height: sectionSpacing),
          _buildSection(entries[i].key, entries[i].value, context),
        ],
      ],
    );
  }

  Widget _buildSection(String headerText, List<ListItem> items, BuildContext context) {
    final header = headerWidgets[headerText] ??
        (headerText.isNotEmpty ? ListSectionHeader(title: headerText) : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeader && header != null && items.isNotEmpty) ...[
          header,
          const SizedBox(height: 12),
        ],
        for (int index = 0; index < items.length; index++)
          _withSectionFlags(items[index], index == 0, index == items.length - 1),
      ],
    );
  }

  Widget _withSectionFlags(ListItem item, bool isFirst, bool isLast) {
    if (item is ListItemTextField) {
      final controller = controllers[item.keyValue];

      assert(
      controller != null,
      'No controller provided for key ${item.keyValue}. '
          'Please provide a TextEditingController for this key.');

      return ListItemTextFieldWidget(
        testId: item.testId,
        keyValue: item.keyValue,
        label: item.label,
        controller: controllers[item.keyValue]!,
        validator: item.validator,
        isFirstInSection: isFirst,
        isLastInSection: isLast,
        onChanged: item.onChanged,
        onFieldSubmitted: item.onFieldSubmitted,
        focusNode: item.focusNode,
      );
    }

    if (item is ListItemRegularRow) {
      return ListItemRegularRowWidget(
        testId: item.testId,
        key: ValueKey(item.keyValue),
        keyValue: item.keyValue,
        label: item.label,
        subtitle: item.subtitle,
        subtitleWidget: item.subtitleWidget,
        trailingText: item.trailingText,
        iconPath: item.iconPath,
        badgeIconPath: item.badgeIconPath,
        trailingIconPath: item.trailingIconPath,
        secondaryLabel: item.secondaryLabel,
        subtitleColor: item.subtitleColor,
        onTap: tapHandlers[item.keyValue] ?? item.onTap,
        isFirstInSection: isFirst,
        isLastInSection: isLast,
        showArrow: item.showArrow,
        truncateTrailingText: item.truncateTrailingText,
        truncateLabel: item.truncateLabel,
        foregroundColor: item.foregroundColor,
        copyableText: item.copyableText,
        trailingIconSize: item.trailingIconSize,
        trailingWidget: item.trailingWidget,
        leadingAccessory: item.leadingAccessory,
        bottomWidget: item.bottomWidget,
        leadingIconErrorWidget: item.leadingIconErrorWidget,
        leadingIconSize: item.leadingIconSize,
        badgeIconSize: item.badgeIconSize,
        iconColor: item.iconColor,
        isEnabled: item.isEnabled,
      );
    }

    if (item is ListItemToggle) {
      return ListItemToggleWidget(
        testId: item.testId,
        key: ValueKey(item.keyValue),
        keyValue: item.keyValue,
        label: item.label,
        subtitle: item.subtitle,
        leadingEndWidget: item.leadingEndWidget,
        iconPath: item.iconPath,
        iconColor: item.iconColor,
        value: item.value,
        onChanged: item.onChanged,
        isFirstInSection: isFirst,
        isLastInSection: isLast,
      );
    }

    if (item is ListItemCheckbox) {
      return ListItemCheckboxWidget(
        testId: item.testId,
        key: ValueKey(item.keyValue),
        keyValue: item.keyValue,
        label: item.label,
        subtitle: item.subtitle,
        iconPath: item.iconPath,
        subtitleColor: item.subtitleColor,
        showArrow: item.showArrow,
        onTap: item.onTap,
        value: item.value,
        onChanged: item.onChanged,
        isFirstInSection: isFirst,
        isLastInSection: isLast,
      );
    }

    if (item is ListItemDropdown) {
      return ListItemDropdownWidget(
        testId: item.testId,
        key: ValueKey(item.keyValue),
        keyValue: item.keyValue,
        label: item.label,
        trailingText: item.trailingText,
        onTap: tapHandlers[item.keyValue] ?? item.onTap,
        isFirstInSection: isFirst,
        isLastInSection: isLast,
      );
    }

    if (item is ListItemSelector) {
      return ListItemSelectorWidget(
        testId: item.testId,
        key: ValueKey(item.keyValue),
        keyValue: item.keyValue,
        label: item.label,
        options: item.options,
        optionImagePath: item.optionImagePath,
        onTap: item.onTap,
        selectedIndex: 0,
        isFirstInSection: isFirst,
        isLastInSection: isLast,
        onChanged: (int value) {},
      );
    }

    if (item is ListItemExpansionTile) {
      return ListItemExpansionTileWidget(
        keyValue: item.keyValue,
        label: item.label,
        subtitle: item.subtitle,
        trailingText: item.trailingText,
        iconPath: item.iconPath,
        foregroundColor: item.foregroundColor,
        onTap: tapHandlers[item.keyValue] ?? item.onTap,
        trailingWidget: item.trailingWidget,
        isExpanded: item.isExpanded,
        onExpansionChanged: item.onExpansionChanged,
        isFirstInSection: isFirst,
        isLastInSection: isLast,
        children: [
          for (int i = 0; i < item.children.length; i++)
            _withSectionFlags(
              item.children[i],
              false,
              isLast && i == item.children.length - 1,
            ),
        ],
      );
    }

    return const SizedBox.shrink();
  }
}

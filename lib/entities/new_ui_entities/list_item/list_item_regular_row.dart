import "package:cake_wallet/entities/new_ui_entities/list_item/list_item.dart";
import "package:flutter/material.dart";

class ListItemRegularRow extends ListItem {
  const ListItemRegularRow({
    required super.keyValue,
    required super.label,
    super.testId,
    this.subtitle,
    this.subtitleWidget,
    this.trailingText,
    this.iconPath,
    this.badgeIconPath,
    this.onTap,
    this.trailingIconPath,
    this.showArrow = true,
    this.bottomWidget,
    this.trailingWidget,
    this.leadingAccessory,
    this.truncateTrailingText = false,
    this.truncateLabel = false,
    this.foregroundColor,
    this.trailingIconSize,
    this.copyableText,
    this.leadingIconErrorWidget,
    this.leadingIconSize,
    this.badgeIconSize,
    this.iconColor,
    this.secondaryLabel,
    this.subtitleColor,
    this.isEnabled = true,
  });

  final String? subtitle;

  /// Takes precedence over [subtitle] when set.
  final Widget? subtitleWidget;
  final String? trailingText;
  final String? iconPath;
  final String? trailingIconPath;
  final String? badgeIconPath;
  final String? copyableText;
  final VoidCallback? onTap;
  final String? secondaryLabel;
  final bool showArrow;
  final Widget? bottomWidget;
  final Widget? trailingWidget;
  final bool? leadingAccessory;
  final bool truncateTrailingText;
  final bool truncateLabel;
  final Color? subtitleColor;
  final Color? foregroundColor;
  final double? trailingIconSize;
  final Widget? leadingIconErrorWidget;
  final double? leadingIconSize;
  final double? badgeIconSize;
  final Color? iconColor;
  final bool isEnabled;
}
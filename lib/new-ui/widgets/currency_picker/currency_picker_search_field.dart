import "dart:ui";
import 'package:cake_wallet/generated/i18n.dart';
import 'package:cake_wallet/new-ui/widgets/currency_picker/currency_picker_args.dart';
import 'package:cw_core/crypto_currency.dart';
import 'package:flutter/material.dart';

class CurrencyPickerSearchField extends StatelessWidget {
  const CurrencyPickerSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.isFloating = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  });

  final TextEditingController controller;
  final String hintText;

  final bool isFloating;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textStyle = isFloating
        ? Theme.of(context).textTheme.bodyMedium?.copyWith(letterSpacing: -0.07)
        : Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 12.8);
    final borderRadius = BorderRadius.circular(isFloating ? 30 : 28);

    final field = Container(
      height: isFloating ? 40 : 44,
      padding: const EdgeInsets.only(right: 16),
      decoration: BoxDecoration(
        color: isFloating
            ? colors.surfaceContainerHigh.withValues(alpha: 0.75)
            : colors.surfaceContainer,
        border: Border.all(
          color: isFloating ? colors.surfaceContainerHighest : colors.surfaceContainer,
          width: 1,
        ),
        borderRadius: borderRadius,
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: isFloating
                ? Padding(
                    padding: const EdgeInsets.only(left: 12, right: 4),
                    child: Icon(Icons.search, size: 16, color: colors.onSurfaceVariant),
                  )
                : SizedBox(
                    width: 44,
                    child: Center(child: Icon(Icons.search, size: 20, color: colors.primary)),
                  ),
          ),
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                label: controller.text.isEmpty ? null : hintText,
                child: TextFormField(
                  controller: controller,
                  style: textStyle,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: isFloating ? false : null,
                    border: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: hintText,
                    hintStyle: textStyle?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            Semantics(
              button: true,
              label: S.of(context).clear,
              child: InkWell(
                onTap: controller.clear,
                customBorder: const CircleBorder(),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.close, size: 16, color: colors.onSurfaceVariant),
                ),
              ),
            ),
        ],
      ),
    );

    return Padding(
      padding: padding,
      child: isFloating
          ? ClipRRect(
              borderRadius: borderRadius,
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 2.25, sigmaY: 2.25),
                child: field,
              ),
            )
          : field,
    );
  }
}

bool currencyMatchesQuery(CryptoCurrency c, String query) {
  if (query.isEmpty) return true;
  final q = query.toLowerCase();
  if (c.title.toLowerCase().contains(q)) return true;
  if (c.name.toLowerCase().contains(q)) return true;
  if (c.fullName?.toLowerCase().contains(q) ?? false) return true;
  if (c.tag?.toLowerCase().contains(q) ?? false) return true;
  if (chainNameForCurrency(c).toLowerCase().contains(q)) return true;
  return false;
}

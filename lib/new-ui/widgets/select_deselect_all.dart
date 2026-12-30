import 'package:cake_wallet/generated/i18n.dart';
import 'package:flutter/material.dart';

class SelectDeselectAllBar extends StatelessWidget {
  const SelectDeselectAllBar(
      {super.key, required this.title, required this.onSelected, this.titleColor});

  final String title;
  final Function(bool) onSelected;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Text(
            title,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
                color: titleColor ?? Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          Wrap(
            spacing: 20,
            runSpacing: 8,
            children: [
              GestureDetector(
                onTap: () => onSelected(true),
                child: Text(
                  S.of(context).select_all,
                  style: TextStyle(color: Theme.of(context).colorScheme.primary),
                ),
              ),
              GestureDetector(
                onTap: () => onSelected(false),
                child: Text(S.of(context).unselect_all,
                    style: TextStyle(color: Theme.of(context).colorScheme.primary)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

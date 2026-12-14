import "package:flutter/material.dart";

class PillSegmentedControl<T> extends StatelessWidget {
  const PillSegmentedControl({
    required this.items,
    required this.selectedItem,
    required this.labelFor,
    required this.onSelected,
    super.key,
  }) : _isTabs = false;

  const PillSegmentedControl.tabs({
    required this.items,
    required this.selectedItem,
    required this.labelFor,
    required this.onSelected,
    super.key,
  }) : _isTabs = true;

  final List<T> items;
  final T selectedItem;
  final String Function(T item) labelFor;
  final ValueChanged<T> onSelected;
  final bool _isTabs;

  static const _switchDuration = Duration(milliseconds: 250);
  static const _dividerWidth = 0.6;

  bool _hasDividerBefore(int index, int selectedIndex) =>
      index > 0 && index != selectedIndex && index - 1 != selectedIndex;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.labelMedium!;
    final selectedIndex = items.indexOf(selectedItem);

    return Container(
      height: 36,
      padding: const EdgeInsets.all(2),
      decoration: ShapeDecoration(
        color: _isTabs
            ? colorScheme.surfaceContainer.withValues(alpha: 0.5)
            : colorScheme.surfaceContainer,
        shape: StadiumBorder(
          side: _isTabs
              ? BorderSide.none
              : BorderSide(color: colorScheme.surfaceContainerHighest, width: _dividerWidth),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final itemWidth = constraints.maxWidth / items.length;

          return Stack(
            children: [
              if (selectedIndex >= 0)
                AnimatedPositionedDirectional(
                  duration: _switchDuration,
                  curve: Curves.easeInOut,
                  start: selectedIndex * itemWidth,
                  top: 0,
                  bottom: 0,
                  width: itemWidth,
                  child: DecoratedBox(
                    decoration: _isTabs
                        ? ShapeDecoration(
                            color: colorScheme.onSurface.withValues(alpha: 0.1),
                            shape: StadiumBorder(
                              side: BorderSide(
                                color: colorScheme.onSurface.withValues(alpha: 0.15),
                                width: 0.5,
                              ),
                            ),
                          )
                        : ShapeDecoration(
                            color: colorScheme.primary,
                            shape: const StadiumBorder(),
                          ),
                  ),
                ),
              // InkWell for keyboard focus only; its highlight paints on this Material
              Material(
                type: MaterialType.transparency,
                child: Row(
                  children: [
                    for (final (index, item) in items.indexed)
                      Expanded(
                        child: Semantics(
                          identifier: "pill_segmented_control_${index}_key",
                          button: true,
                          selected: index == selectedIndex,
                          inMutuallyExclusiveGroup: true,
                          child: InkWell(
                            key: ValueKey("pill_segmented_control_${index}_key"),
                            onTap: () => onSelected(item),
                            customBorder: const StadiumBorder(),
                            splashFactory: NoSplash.splashFactory,
                            highlightColor: Colors.transparent,
                            child: Container(
                              alignment: Alignment.center,
                              margin: const EdgeInsets.symmetric(vertical: 2),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              decoration: _hasDividerBefore(index, selectedIndex)
                                  ? BoxDecoration(
                                      border: BorderDirectional(
                                        start: BorderSide(
                                          color: colorScheme.onSurface.withValues(alpha: 0.1),
                                          width: _dividerWidth,
                                        ),
                                      ),
                                    )
                                  : null,
                              child: AnimatedDefaultTextStyle(
                                duration: _switchDuration,
                                style: labelStyle.copyWith(
                                  color: index != selectedIndex
                                      ? colorScheme.onSurfaceVariant
                                      : _isTabs
                                          ? colorScheme.onSurface
                                          : colorScheme.onPrimary,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(labelFor(item), maxLines: 1),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

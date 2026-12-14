import "package:flutter/material.dart";

class ChipTab {
  const ChipTab(this.label, {this.key});

  final String label;
  final Key? key;
}

class ChipTabBar extends StatefulWidget {
  const ChipTabBar({required this.controller, required this.tabs, super.key});

  final TabController controller;
  final List<ChipTab> tabs;

  @override
  State<ChipTabBar> createState() => _ChipTabBarState();
}

class _ChipTabBarState extends State<ChipTabBar> {
  late final _chipKeys = List.generate(widget.tabs.length, (_) => GlobalKey());
  late int _currentIndex;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTabChanged);
    _currentIndex = widget.controller.index;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTabChanged);
    super.dispose();
  }

  void _onTabChanged() {
    if (_currentIndex != widget.controller.index) {
      _currentIndex = widget.controller.index;
      setState(() {});
      Scrollable.ensureVisible(
        _chipKeys[widget.controller.index].currentContext!,
        alignment: 0.5,
        duration: kTabScrollDuration,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.labelMedium!;

    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          spacing: 8,
          children: [
            for (final (index, tab) in widget.tabs.indexed)
              MergeSemantics(
                key: _chipKeys[index],
                child: Semantics(
                  button: true,
                  selected: index == widget.controller.index,
                  inMutuallyExclusiveGroup: true,
                  child: Material(
                    color: index == widget.controller.index
                        ? colorScheme.primary
                        : colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(80),
                    child: InkWell(
                      key: tab.key,
                      onTap: () => widget.controller.animateTo(index),
                      borderRadius: BorderRadius.circular(80),
                      splashFactory: NoSplash.splashFactory,
                      highlightColor: Colors.transparent,
                      child: Container(
                        height: 36,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          tab.label,
                          style: labelStyle.copyWith(
                            color: index == widget.controller.index
                                ? colorScheme.onPrimary
                                : colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

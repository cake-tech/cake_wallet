import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'package:cake_wallet/src/widgets/cake_image_widget.dart';
import "package:cake_wallet/utils/test_id.dart";
import 'package:flutter/material.dart';
import "package:flutter/services.dart";
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:cake_wallet/entities/new_main_actions.dart';
import 'package:cake_wallet/view_model/dashboard/dashboard_view_model.dart';

class NewMainNavBar extends StatefulWidget {
  const NewMainNavBar({
    super.key,
    required this.dashboardViewModel,
    required this.selectedIndex,
    required this.onItemTap,
  });

  final DashboardViewModel dashboardViewModel;
  final int selectedIndex;
  final Function(int index) onItemTap;

  static const barHeight = 68.0;
  static final barBottomPadding = Platform.isIOS ? 22.0 : 12.0;

  @override
  State<NewMainNavBar> createState() => _NEWNewMainNavBarState();
}

class _NEWNewMainNavBarState extends State<NewMainNavBar> {
  static const iconBoxWidth = 48.0;
  static const iconWidth = 28.0;
  static const iconHeight = 28.0;
  static const iconHorizontalPadding = 18.0;

  static const pillIconWidth = 24.0;
  static const pillIconHeight = 24.0;
  static const pillIconSpacing = 18.0;
  static const pillHorizontalPadding = 20.0;

  static const barBorderRadius = 50.0;
  static const pillBorderRadius = 50.0;

  static const barHorizontalPadding = 6.0;

  static const barResizeDuration = Duration(milliseconds: 300);
  static const inactiveIconMoveDuration = Duration(milliseconds: 300);
  static const inactiveIconFadeDuration = Duration(milliseconds: 300);
  static const inactiveIconAppearDuration = Duration(milliseconds: 300);
  static const pillMoveDuration = Duration(milliseconds: 250);
  static const pillResizeDuration = Duration(milliseconds: 250);
  static const iconColorChangeDuration = Duration(milliseconds: 200);

  static const pillTextStyle = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w500,
  );

  bool _firstFrame = true;
  bool _selectionChanged = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _firstFrame = false);
    });
  }

  @override
  void didUpdateWidget(NewMainNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selectionChanged |= oldWidget.selectedIndex != widget.selectedIndex;
  }

  void _onItemTap(int index) {
    HapticFeedback.mediumImpact();
    widget.onItemTap(index);

    NewMainActions.all[index].onTap.call();
  }

  // Estimate pill width based on text length
  double _estimatePillWidthForAction(BuildContext context, NewMainActions action, {Color? color}) {
    final text = action.name(context);
    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(pillTextStyle.copyWith(
              color: color,
              fontWeight: MediaQuery.boldTextOf(context) ? FontWeight.bold : null,
            )),
      ),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    return pillIconWidth + pillIconSpacing + textPainter.width + pillHorizontalPadding;
  }

  double calcLeft(int index, double pillWidth) {
    final baseOffset = iconBoxWidth * index;

    double additionalSpacing;
    if (index > widget.selectedIndex)
      additionalSpacing = pillWidth - iconBoxWidth;
    else
      additionalSpacing = 0;

    return baseOffset + additionalSpacing;
  }

  double calcBarWidth(double pillWidth, int visibleActionsLength) {
    return (iconWidth + iconHorizontalPadding) * visibleActionsLength +
        (pillWidth - iconWidth) +
        barHorizontalPadding +
        pillIconSpacing / double.infinity -
        2;
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) => _buildBar(context, constraints.maxWidth));

  Widget _buildBar(BuildContext context, double maxWidth) {
    final theme = Theme.of(context);
    final backgroundColor = theme.colorScheme.surfaceContainer.withAlpha(127);
    final pillColor = theme.colorScheme.onSurface.withAlpha(25);
    final activeColor = theme.colorScheme.onSurface;
    final inactiveColor = theme.colorScheme.primary;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Observer(
      builder: (_) {
        final visibleActions = NewMainActions.all
            .where((action) => action.canShow?.call(widget.dashboardViewModel) ?? true)
            .toList();

        final realSelectedIndex = visibleActions.indexOf(NewMainActions.all[widget.selectedIndex]);

        final pillWidth = min(
          _estimatePillWidthForAction(context, visibleActions[realSelectedIndex],
              color: activeColor),
          max(iconBoxWidth, maxWidth - calcBarWidth(0, visibleActions.length)),
        );

        final barWidth = calcBarWidth(pillWidth, visibleActions.length);


        final currentAction = visibleActions[realSelectedIndex];

        return AnimatedContainer(
          duration: barResizeDuration,
          curve: Curves.easeOutCubic,
          width: barWidth,
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(barBorderRadius),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
              child: Container(
                  height: NewMainNavBar.barHeight,
                  decoration: ShapeDecoration(
                    color: backgroundColor,
                    shape: RoundedSuperellipseBorder(
                      borderRadius: BorderRadius.circular(barBorderRadius),
                      side: const BorderSide(color: Color(0x14FFFFFF), width: 1),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: barHorizontalPadding),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AnimatedPill(
                          left: calcLeft(realSelectedIndex, pillWidth),
                          pillColor: pillColor,
                          currentAction: currentAction,
                          pillIconHeight: pillIconHeight,
                          pillIconWidth: pillIconWidth,
                          pillIconSpacing: pillIconSpacing,
                          pillHorizontalPadding: pillHorizontalPadding,
                          pillBorderRadius: pillBorderRadius,
                          contentColor: activeColor,
                          estimateWidthForAction: pillWidth,
                          pillTextStyle: pillTextStyle,
                          pillMoveDuration: pillMoveDuration,
                          pillResizeDuration: pillResizeDuration,
                        ),
                        for (int i = 0; i < visibleActions.length; i++)
                          AnimatedPositioned(
                            duration: pillResizeDuration,
                            width: iconBoxWidth,
                            left: calcLeft(i, pillWidth) +
                                ((i == realSelectedIndex)
                                    ? iconHorizontalPadding / 100
                                    : 0),
                            curve: Curves.easeOutCubic,
                            child: Semantics(
                              identifier: TestId.fromKey(visibleActions[i].key),
                              button: true,
                              selected: i == realSelectedIndex,
                              inMutuallyExclusiveGroup: true,
                              label: visibleActions[i].name(context),
                              child: InkWell(
                                key: visibleActions[i].key,
                                splashFactory: NoSplash.splashFactory,
                                splashColor: Colors.transparent,
                                borderRadius: BorderRadius.circular(pillBorderRadius),
                                onTap: () => _onItemTap(NewMainActions.all.indexOf(visibleActions[i])),
                                child: AnimatedContainer(
                                  duration:
                                      _firstFrame ? Duration.zero : inactiveIconMoveDuration,
                                  curve: Curves.easeOutCubic,
                                  width: i == realSelectedIndex ? pillWidth : iconBoxWidth,
                                  alignment: Alignment.center,
                                  child: AnimatedAlign(
                                    duration: inactiveIconFadeDuration,
                                    curve: Curves.easeOutCubic,
                                    alignment: Alignment.center,
                                    child: AnimatedScale(
                                      duration: inactiveIconAppearDuration,
                                      curve: Curves.easeOutCubic,
                                      scale: (i == realSelectedIndex) ? 0.857 : 1.0,
                                      child: TweenAnimationBuilder<Color?>(
                                          tween: ColorTween(
                                            begin: (i == realSelectedIndex)
                                                ? inactiveColor
                                                : activeColor,
                                            end: (i == realSelectedIndex)
                                                ? activeColor
                                                : inactiveColor,
                                          ),
                                          duration: iconColorChangeDuration,
                                          builder: (context, value, child) {
                                            return Container(
                                              height: NewMainNavBar.barHeight,
                                              child: CakeImageWidget(
                                                imageUrl: reduceMotion || !(i == realSelectedIndex) || !_selectionChanged
                                                    ? visibleActions[i].image
                                                    : visibleActions[i].animatedImage ??
                                                        visibleActions[i].image,
                                                width: iconWidth,
                                                height: iconHeight,
                                                //fit: BoxFit.scaleDown,
                                                colorFilter: ColorFilter.mode(
                                                  value ?? inactiveColor,
                                                  BlendMode.srcIn,
                                                ),
                                              ),
                                            );
                                          }),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  )),
            ),
          ),
        );
      },
    );
  }
}

class AnimatedPill extends StatelessWidget {
  const AnimatedPill({
    super.key,
    required this.left,
    required this.pillColor,
    required this.contentColor,
    required this.pillIconHeight,
    required this.pillIconWidth,
    required this.pillBorderRadius,
    required this.currentAction,
    required this.estimateWidthForAction,
    required this.pillIconSpacing,
    required this.pillHorizontalPadding,
    required this.pillTextStyle,
    required this.pillMoveDuration,
    required this.pillResizeDuration,
  });

  final double left;
  final Color pillColor;
  final Color contentColor;
  final double pillIconHeight;
  final double pillIconWidth;
  final double pillBorderRadius;
  final NewMainActions currentAction;
  final double estimateWidthForAction;
  final double pillIconSpacing;
  final double pillHorizontalPadding;
  final TextStyle pillTextStyle;
  final Duration pillMoveDuration;
  final Duration pillResizeDuration;

  @override
  Widget build(BuildContext context) {
    return AnimatedPositioned(
        duration: pillMoveDuration,
        curve: Curves.easeOutCubic,
        left: left,
        top: 6,
        bottom: 6,
        child: AnimatedContainer(
          duration: pillResizeDuration,
          curve: Curves.easeOutCubic,
          width: estimateWidthForAction,
          decoration: ShapeDecoration(
            color: pillColor,
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(pillBorderRadius)),
          ),
          clipBehavior: Clip.hardEdge,
          alignment: Alignment.center,
          padding: EdgeInsets.only(
            left: pillIconWidth + pillIconSpacing + 2,
            right: pillHorizontalPadding - 2,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            // The selected tab's InkWell already announces this name, so the
            // pill text must not become a second stop for screen readers.
            child: ExcludeSemantics(
              child: Text(
                currentAction.name(context),
                style: pillTextStyle.copyWith(color: contentColor),
                overflow: TextOverflow.fade,
                softWrap: false,
              ),
            ),
          ),
        ));
  }
}

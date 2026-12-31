import 'dart:math';

import 'package:cake_wallet/utils/device_info.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobx/mobx.dart';

part 'responsive_layout_util.g.dart';

class _ResponsiveLayoutUtil = ResponsiveLayoutUtilBase with _$_ResponsiveLayoutUtil;

abstract class ResponsiveLayoutUtilBase with Store, WidgetsBindingObserver {
  static const double kMobileThreshold = 550;
  static const double kDesktopMaxWidthConstraint = 400;
  static const double kDesktopMaxDashBoardWidthConstraint = 900;
  static const double kPopupWidth = 400;
  static const double kPopupSpaceHeight = 100;

  ResponsiveLayoutUtilBase() {
    WidgetsBinding.instance.addObserver(this);
    final initialMediaQuery = MediaQueryData.fromView(WidgetsBinding.instance!.window);
    updateDeviceInfo(initialMediaQuery);
  }

  @override
  void didChangeMetrics() {
    final mediaQuery = MediaQueryData.fromView(WidgetsBinding.instance!.window);
    updateDeviceInfo(mediaQuery);
  }

  @observable
  double screenWidth = 0.0;

  @observable
  double screenHeight = 0.0;

  @observable
  Orientation orientation = Orientation.portrait;

  @action
  void updateDeviceInfo(MediaQueryData mediaQuery) {
    orientation = mediaQuery.orientation;
    screenWidth = mediaQuery.size.width;
    screenHeight = mediaQuery.size.height;
  }

  @computed
  bool get shouldRenderMobileUI {
    return (screenWidth <= kMobileThreshold) ||
        (orientation == Orientation.portrait && screenWidth < screenHeight) ||
        (orientation == Orientation.landscape && screenWidth < screenHeight);
  }

  bool get shouldRenderTabletUI {
    return screenWidth > kMobileThreshold && screenWidth < kDesktopMaxDashBoardWidthConstraint;
  }
}

_ResponsiveLayoutUtil _singletonResponsiveLayoutUtil = _ResponsiveLayoutUtil();

_ResponsiveLayoutUtil get responsiveLayoutUtil => _singletonResponsiveLayoutUtil;

/// Whether mobile themes and the Theme settings group should be available.
/// Folded iOS devices can report a landscape viewport with side safe-area
/// insets even though they still run the mobile experience.
bool usesMobileThemeLayout(MediaQueryData mediaQuery) {
  final hasSideInsets =
      mediaQuery.viewPadding.left > 0 || mediaQuery.viewPadding.right > 0;
  return DeviceInfo.instance.isMobile &&
      (responsiveLayoutUtil.shouldRenderMobileUI ||
          (defaultTargetPlatform == TargetPlatform.iOS &&
              mediaQuery.orientation == Orientation.landscape &&
              hasSideInsets));
}

/// Width available between the left and right safe-area insets.
double safeHorizontalWidth(BuildContext context) {
  final viewPadding = MediaQuery.viewPaddingOf(context);
  return MediaQuery.sizeOf(context).width - viewPadding.left - viewPadding.right;
}

/// Width for account balance cards that stays inside the horizontal safe area
/// and uses the mobile or panel maximum for the current viewport.
double safeCardWidth(BuildContext context, double fraction) {
  return min(safeHorizontalWidth(context) * fraction,
      responsiveLayoutUtil.shouldRenderMobileUI ? 768 : 512);
}

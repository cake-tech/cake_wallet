import 'dart:async';
import 'dart:ui';

import 'package:cake_wallet/routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _nativeChannel = MethodChannel('com.cake_wallet/native_utils');

const Set<String> sensitiveRoutes = <String>{
  Routes.seed,
  Routes.walletSeedVerificationPage,
  Routes.showKeys,
  Routes.fullscreenQR,
  Routes.backup,
  Routes.editBackupPassword,
  Routes.restoreWalletFromSeedKeys,
  Routes.restoreWallet,
  Routes.setup_2faQRPage,
  Routes.securityBackupPage,
  Routes.securityBackupDuressPin,
};

class ScreenPrivacyController {
  ScreenPrivacyController();

  static final ScreenPrivacyController instance = ScreenPrivacyController();

  final ValueNotifier<bool> sensitive = ValueNotifier<bool>(false);

  final List<Route<dynamic>> _routes = <Route<dynamic>>[];

  void onRoutePush(Route<dynamic> route) {
    if (route is! PageRoute) {
      return;
    }
    if (!_routes.contains(route)) {
      _routes.add(route);
    }
    _update();
  }

  void onRoutePop(Route<dynamic> route) {
    if (_routes.remove(route)) {
      _update();
    }
  }

  void onRouteRemove(Route<dynamic> route) {
    if (_routes.remove(route)) {
      _update();
    }
  }

  void onRouteReplace(Route<dynamic>? oldRoute, Route<dynamic>? newRoute) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (index != -1) {
      if (newRoute is PageRoute) {
        _routes[index] = newRoute;
      } else {
        _routes.removeAt(index);
      }
    } else if (newRoute is PageRoute) {
      _routes.add(newRoute);
    }
    _update();
  }

  void _update() {
    final name = _routes.isEmpty ? null : _routes.last.settings.name;
    final value = name != null && sensitiveRoutes.contains(name);
    if (sensitive.value == value) {
      return;
    }
    sensitive.value = value;
    unawaited(_setNative(sensitive: value));
  }

  Future<void> _setNative({required bool sensitive}) async {
    try {
      await _nativeChannel.invokeMethod<void>('setSensitiveScreen', <String, bool>{
        'isSensitiveScreen': sensitive,
      });
    } catch (_) {}
  }
}

class ScreenPrivacyOverlay extends StatefulWidget {
  ScreenPrivacyOverlay({required this.child, ScreenPrivacyController? controller, super.key})
    : controller = controller ?? ScreenPrivacyController.instance;

  final Widget child;
  final ScreenPrivacyController controller;

  @override
  State<ScreenPrivacyOverlay> createState() => _ScreenPrivacyOverlayState();
}

class _ScreenPrivacyOverlayState extends State<ScreenPrivacyOverlay> with WidgetsBindingObserver {
  AppLifecycleState? _lifecycleState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycleState = WidgetsBinding.instance.lifecycleState;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_lifecycleState == state) {
      return;
    }
    setState(() => _lifecycleState = state);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.controller.sensitive,
      builder: (context, isSensitive, child) {
        final isBackground =
            _lifecycleState != null && _lifecycleState != AppLifecycleState.resumed;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            child!,
            if (isSensitive && isBackground)
              Positioned.fill(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                  child: ColoredBox(
                    color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.6),
                  ),
                ),
              ),
          ],
        );
      },
      child: widget.child,
    );
  }
}

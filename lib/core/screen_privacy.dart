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

  final Set<Object> _sensitiveSources = <Object>{};

  void setSourceSensitive(Object source, bool value) {
    final changed = value ? _sensitiveSources.add(source) : _sensitiveSources.remove(source);
    if (changed) {
      _update();
    }
  }

  void removeSource(Object source) {
    if (_sensitiveSources.remove(source)) {
      _update();
    }
  }

  void _update() {
    final value = _sensitiveSources.isNotEmpty;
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

class ScreenPrivacyRouteObserver extends NavigatorObserver {
  ScreenPrivacyRouteObserver({ScreenPrivacyController? controller})
    : controller = controller ?? ScreenPrivacyController.instance;

  final ScreenPrivacyController controller;
  final List<PageRoute<dynamic>> _routes = <PageRoute<dynamic>>[];

  void dispose() {
    controller.removeSource(this);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute<dynamic>) {
      _routes.add(route);
      _sync();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute<dynamic> && _routes.remove(route)) {
      _sync();
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute<dynamic> && _routes.remove(route)) {
      _sync();
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute is PageRoute<dynamic> ? _routes.indexOf(oldRoute) : -1;
    final replacement = newRoute is PageRoute<dynamic> ? newRoute : null;
    if (index != -1) {
      if (replacement != null) {
        _routes[index] = replacement;
      } else {
        _routes.removeAt(index);
      }
    } else if (replacement != null) {
      _routes.add(replacement);
    }
    _sync();
  }

  void _sync() {
    final name = _routes.isEmpty ? null : _routes.last.settings.name;
    controller.setSourceSensitive(this, name != null && sensitiveRoutes.contains(name));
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

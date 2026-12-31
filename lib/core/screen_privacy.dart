import 'dart:async';
import 'dart:typed_data';

import 'package:cake_wallet/core/screen_privacy_placeholder.dart';
import 'package:cake_wallet/routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _nativeChannel = MethodChannel('com.cake_wallet/native_utils');

const Key privacyCoverKey = ValueKey<String>('screen_privacy_cover');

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

  final ValueNotifier<String?> sensitiveRoute = ValueNotifier<String?>(null);

  final Map<Object, String> _sensitiveSources = <Object, String>{};

  void setSourceRoute(Object source, String? routeName) {
    if (routeName != null && sensitiveRoutes.contains(routeName)) {
      _sensitiveSources.remove(source);
      _sensitiveSources[source] = routeName;
    } else {
      _sensitiveSources.remove(source);
    }
    _update();
  }

  void removeSource(Object source) {
    if (_sensitiveSources.remove(source) != null) {
      _update();
    }
  }

  void _update() {
    final value = _sensitiveSources.isNotEmpty;
    final route = value ? _sensitiveSources.values.last : null;
    if (sensitive.value != value) {
      sensitive.value = value;
      unawaited(_setNative(sensitive: value));
    }
    if (sensitiveRoute.value != route) {
      sensitiveRoute.value = route;
    }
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
    controller.setSourceRoute(this, name);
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
  Uint8List? _placeholderPng;
  String? _placeholderRoute;
  String? _placeholderKey;
  String? _nativePlaceholderKey;
  int _renderGeneration = 0;
  bool _syncScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycleState = WidgetsBinding.instance.lifecycleState;
    widget.controller.sensitiveRoute.addListener(_schedulePlaceholderSync);
  }

  @override
  void didUpdateWidget(covariant ScreenPrivacyOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.sensitiveRoute.removeListener(_schedulePlaceholderSync);
      widget.controller.sensitiveRoute.addListener(_schedulePlaceholderSync);
      _placeholderPng = null;
      _placeholderRoute = null;
      _placeholderKey = null;
      _nativePlaceholderKey = null;
      _renderGeneration++;
      _schedulePlaceholderSync();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedulePlaceholderSync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.sensitiveRoute.removeListener(_schedulePlaceholderSync);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_lifecycleState == state) {
      return;
    }
    setState(() => _lifecycleState = state);
  }

  void _schedulePlaceholderSync() {
    if (_syncScheduled) {
      return;
    }
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (mounted) {
        _syncPlaceholder();
      }
    });
  }

  Future<void> _syncPlaceholder() async {
    final route = widget.controller.sensitiveRoute.value;
    if (route == null) {
      _renderGeneration++;
      if (_placeholderKey != null || _placeholderPng != null || _placeholderRoute != null) {
        setState(() {
          _placeholderPng = null;
          _placeholderRoute = null;
          _placeholderKey = null;
        });
      }
      await _sendPlaceholderToNative(null, null);
      return;
    }

    final view = View.of(context);
    final theme = Theme.of(context);
    final key =
        '$route|${theme.brightness.name}|${theme.colorScheme.surface.toARGB32()}|'
        '${theme.colorScheme.primary.toARGB32()}|'
        '${view.physicalSize.width.round()}x${view.physicalSize.height.round()}@${view.devicePixelRatio}';
    if (_placeholderKey == key && _placeholderPng != null) {
      await _sendPlaceholderToNative(_placeholderPng, key);
      return;
    }

    final generation = ++_renderGeneration;
    final png = await renderScreenPrivacyPlaceholderPng(context: context, routeName: route);
    if (!mounted || generation != _renderGeneration) {
      return;
    }
    if (png == null) {
      setState(() {
        _placeholderPng = null;
        _placeholderRoute = route;
        _placeholderKey = key;
      });
      await _sendPlaceholderToNative(null, key);
      return;
    }
    setState(() {
      _placeholderPng = png;
      _placeholderRoute = route;
      _placeholderKey = key;
    });
    await _sendPlaceholderToNative(png, key);
  }

  Future<void> _sendPlaceholderToNative(Uint8List? png, String? key) async {
    if (_nativePlaceholderKey == key) {
      return;
    }
    _nativePlaceholderKey = key;
    try {
      await _nativeChannel.invokeMethod<void>('setSensitivePlaceholder', <String, Object?>{
        'pngBytes': png,
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.controller.sensitive,
      builder: (context, isSensitive, child) {
        return ValueListenableBuilder<String?>(
          valueListenable: widget.controller.sensitiveRoute,
          builder: (context, route, _) {
            final isBackground =
                _lifecycleState != null && _lifecycleState != AppLifecycleState.resumed;
            final placeholder = _placeholderPng != null && _placeholderRoute == route
                ? _placeholderPng
                : null;
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                child!,
                if (isSensitive && isBackground)
                  Positioned.fill(
                    child: ColoredBox(
                      key: privacyCoverKey,
                      color: Theme.of(context).colorScheme.surface,
                      child: placeholder == null
                          ? null
                          : Image.memory(
                              placeholder,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                              excludeFromSemantics: true,
                            ),
                    ),
                  ),
              ],
            );
          },
        );
      },
      child: widget.child,
    );
  }
}

import 'dart:async';
import 'dart:io';

import "package:app_links/app_links.dart";
import 'package:cake_wallet/bitcoin/bitcoin.dart';
import 'package:cake_wallet/core/auth_service.dart';
import 'package:cake_wallet/core/node_switching_service.dart';
import 'package:cake_wallet/core/trade_monitor.dart';
import 'package:cake_wallet/entities/qr_scanner.dart';
import 'package:cake_wallet/reactions/wallet_utils.dart';
import 'package:cake_wallet/store/app_store.dart';
import 'package:cake_wallet/store/authentication_store.dart';
import 'package:cake_wallet/utils/device_info.dart';
import 'package:cake_wallet/view_model/link_view_model.dart';
import 'package:cw_core/utils/print_verbose.dart';
import 'package:cw_core/utils/socket_health_logger.dart';
import 'package:cw_core/wallet_base.dart';
import 'package:cw_core/wallet_type.dart';
import 'package:flutter/material.dart';
import 'package:mobx/mobx.dart';
import 'package:trezor_connect/trezor_connect.dart';

class Root extends StatefulWidget {
  Root({
    required Key key,
    required this.authenticationStore,
    required this.appStore,
    required this.child,
    required this.navigatorKey,
    required this.authService,
    required this.linkViewModel,
    required this.tradeMonitor,
    required this.nodeSwitchingService,
    required this.trezorConnect,
    this.initialQuickAction,
    required this.quickActionsStream,
  }) : super(key: key);

  final AuthenticationStore authenticationStore;
  final AppStore appStore;
  final GlobalKey<NavigatorState> navigatorKey;
  final AuthService authService;
  final Widget child;
  final LinkViewModel linkViewModel;
  final TradeMonitor tradeMonitor;
  final NodeSwitchingService nodeSwitchingService;
  final TrezorConnect trezorConnect;
  final String? initialQuickAction;
  final Stream<Uri?> quickActionsStream;

  @override
  RootState createState() => RootState();
}

class RootState extends State<Root> with WidgetsBindingObserver {
  bool _isInactive = false;

  StreamSubscription<Uri?>? stream;
  ReactionDisposer? _walletReactionDisposer;
  ReactionDisposer? _deepLinksReactionDisposer;
  ReactionDisposer? _unlockReactionDisposer;

  @override
  void initState() {
    WidgetsBinding.instance.addObserver(this);
    super.initState();
    _unlockReactionDisposer = reaction(
      (_) => widget.authenticationStore.isLocked,
      (isLocked) {
        if (!isLocked) {
          _setActive();
        }
      },
    );
    if (DeviceInfo.instance.isMobile) {
      initUniLinks();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stream?.cancel();
    _walletReactionDisposer?.call();
    _deepLinksReactionDisposer?.call();
    _unlockReactionDisposer?.call();
    super.dispose();
  }

  /// handle app links while the app is already started
  /// whether its in the foreground or in the background.
  Future<void> initUniLinks() async {
    try {
      stream = AppLinks().uriLinkStream.listen(handleDeepLinking);

      // listen for quick actions
      widget.quickActionsStream.listen(handleDeepLinking);

      if (widget.initialQuickAction != null) {
        final uri = Uri.parse('cakewallet://quickaction/${widget.initialQuickAction}');
        handleDeepLinking(uri);
      }
    } catch (e) {
      printV(e);
    }
  }

  void handleDeepLinking(Uri? uri) {
    if (uri == null || !mounted) return;

    widget.linkViewModel.currentLink = uri;

    if (uri.toString().startsWith(widget.trezorConnect.callbackBackUri)) {
      widget.trezorConnect.handleCallback(uri);
      return;
    }

    if (widget.authenticationStore.state == AuthenticationState.allowed ||
        widget.authenticationStore.state == AuthenticationState.allowedCreate) {
      _navigateToDeepLinkScreen();
      return;
    }

    _deepLinksReactionDisposer = reaction(
      (_) => widget.authenticationStore.state,
      (AuthenticationState state) {
        if (state == AuthenticationState.allowed || state == AuthenticationState.allowedCreate) {
          if (widget.appStore.wallet == null) {
            waitForWalletInstance(context);
          } else {
            _navigateToDeepLinkScreen();
          }
          _deepLinksReactionDisposer?.call();
          _deepLinksReactionDisposer = null;
        }
      },
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
        unawaited(widget.appStore.wallet?.resumeUpdates());
        break;
      case AppLifecycleState.hidden:
        widget.appStore.wallet?.pauseUpdates();
        break;
      case AppLifecycleState.paused:
        if (isQrScannerShown) {
          return;
        }

        if (widget.authenticationStore.state == AuthenticationState.allowed ||
            widget.authenticationStore.state == AuthenticationState.allowedCreate) {
          _isInactive = true;
        }

        if (widget.appStore.wallet?.type == WalletType.bitcoin) {
          bitcoin!.stopPayjoinSessions(widget.appStore.wallet!);
        }

        widget.tradeMonitor.stopTradeMonitoring();

        break;
      case AppLifecycleState.resumed:
        if (_isInactive) {
          if (widget.authService.requireAuth()) {
            widget.authenticationStore.lock();
          } else {
            _setActive();
          }
        }
        if (widget.appStore.wallet?.type == WalletType.bitcoin &&
            widget.appStore.settingsStore.usePayjoin) {
          bitcoin!.resumePayjoinSessions(widget.appStore.wallet!);
        }

        widget.tradeMonitor.resumeTradeMonitoring();

        // Trigger node health check when app resumes
        widget.nodeSwitchingService.performHealthCheck();

        // Electrum Wallet socket health check and reconnection flow
        final wallet = widget.appStore.wallet;
        if (wallet != null && isElectrumWallet(wallet.type)) {
          SocketHealthLogger().logHealthCheck(
            walletType: wallet.type,
            walletName: wallet.name,
            syncStatus: wallet.syncStatus.toString(),
            wasReconnected: false,
            trigger: 'app_resume',
          );

          wallet.checkSocketHealth().then((isHealthy) {
            SocketHealthLogger().logHealthCheck(
              walletType: wallet.type,
              walletName: wallet.name,
              isHealthy: isHealthy,
              syncStatus: wallet.syncStatus.toString(),
              wasReconnected: true,
              trigger: 'app_resume_socket_health_check',
            );
          });
        }

        break;
      default:
        break;
    }
  }

  @override
  void didChangePlatformBrightness() {
    // Only handle theme changes when the app is active (not in background)
    if (_isInactive) return;

    if (widget.appStore.themeStore.themeMode == ThemeMode.system) {
      Future.delayed(Duration(milliseconds: Platform.isIOS ? 500 : 0), () {
        // Double-check that app is still active before applying theme change
        if (_isInactive) return;

        final systemTheme = widget.appStore.themeStore.getThemeFromSystem();
        if (widget.appStore.themeStore.currentTheme != systemTheme) {
          widget.appStore.themeStore.setTheme(systemTheme);
        }
      });
    }
  }

  @override
  Future<bool> didPopRoute() async => widget.authenticationStore.isLocked;

  @override
  Widget build(BuildContext context) => widget.child;

  void _setActive() {
    _isInactive = false;

    if (widget.appStore.themeStore.themeMode == ThemeMode.system) {
      Future.delayed(Duration(milliseconds: 100), () {
        final systemTheme = widget.appStore.themeStore.getThemeFromSystem();
        if (widget.appStore.themeStore.currentTheme != systemTheme) {
          widget.appStore.themeStore.setTheme(systemTheme);
        }
      });
    }
  }

  void waitForWalletInstance(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _walletReactionDisposer = reaction(
          (_) => widget.appStore.wallet,
          (WalletBase? wallet) {
            if (wallet != null) {
              _navigateToDeepLinkScreen();
              _walletReactionDisposer?.call();
              _walletReactionDisposer = null;
            }
          },
        );
      }
    });
  }

  void _navigateToDeepLinkScreen() {
    widget.linkViewModel.handleLink();
  }
}

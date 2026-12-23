import 'dart:async';
import 'dart:io';

import "package:app_links/app_links.dart";
import 'package:cake_wallet/bitcoin/bitcoin.dart';
import 'package:cake_wallet/core/auth_service.dart';
import 'package:cake_wallet/core/node_switching_service.dart';
import 'package:cake_wallet/core/totp_request_details.dart';
import 'package:cake_wallet/core/trade_monitor.dart';
import 'package:cake_wallet/entities/qr_scanner.dart';
import 'package:cake_wallet/reactions/wallet_utils.dart';
import 'package:cake_wallet/routes.dart';
import 'package:cake_wallet/src/screens/auth/auth_page.dart';
import 'package:cake_wallet/src/screens/setup_2fa/setup_2fa_enter_code_page.dart';
import "package:cake_wallet/src/screens/wallet_connect/services/bottom_sheet_service.dart";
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
    required this.bottomSheetService,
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
  final BottomSheetService bottomSheetService;

  @override
  RootState createState() => RootState();
}

class RootState extends State<Root> with WidgetsBindingObserver {
  RootState()
      : _isInactiveController = StreamController<bool>.broadcast(),
        _isInactive = false,
        _requestAuth = true,
        _postFrameCallback = false;

  Stream<bool> get isInactive => _isInactiveController.stream;
  StreamController<bool> _isInactiveController;
  bool _isInactive;
  bool _postFrameCallback;
  bool _requestAuth;
  bool _isUnlockRouteOpen = false;

  /// A resume happened while the unlock route was open, so its requireAuth
  /// result could not be applied then (applying a "no PIN due" would
  /// release the dashboard under the unlock route). The check is re-run
  /// when the route closes, unless the user authenticated in the meantime
  /// ([_authenticatedWhileUnlockOpen]): dropping the result outright would
  /// lose a resume that requires the PIN if the route closes without a
  /// successful authentication.
  bool _resumedWhileUnlockOpen = false;
  bool _authenticatedWhileUnlockOpen = false;

  /// The app really backgrounded (hidden/paused) while the unlock route
  /// was still open after a successful authentication cleared
  /// [_isInactive] in [_reset] -- the route closing animation, or the
  /// TOTP page that follows it. That backgrounding arms the lock like
  /// any other, and this flag forces a re-check when the route closes
  /// if the app already came back to visible by then: checks that run
  /// while the route is open are dropped after an authentication, so
  /// without it a PIN that became due during that backgrounding would
  /// never lock. Cleared by a later successful authentication (the
  /// anchor was refreshed after the backgrounding) and on close; if
  /// the route closes while still hidden/paused the armed
  /// [_isInactive] alone carries the lock to the return check.
  bool _backgroundedWhileUnlockOpen = false;

  /// Generation of the latest requireAuth() check whose result may still be
  /// applied. Bumped whenever a newer check starts and whenever the app
  /// leaves the foreground or the unlock flow changes state, so a slow
  /// result from an earlier resume can never unlock (or re-lock) the app
  /// after a newer check has already decided.
  int _requireAuthGeneration = 0;

  StreamSubscription<Uri?>? stream;
  ReactionDisposer? _walletReactionDisposer;
  ReactionDisposer? _deepLinksReactionDisposer;

  @override
  void initState() {
    WidgetsBinding.instance.addObserver(this);

    final generation = ++_requireAuthGeneration;
    widget.authService.requireAuth().then((value) {
      if (generation != _requireAuthGeneration) {
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _requireAuthGeneration) {
          setState(() => _requestAuth = value);
        }
      });
    });
    _isInactiveController = StreamController<bool>.broadcast();
    _isInactive = false;
    _postFrameCallback = false;
    super.initState();
    if (DeviceInfo.instance.isMobile) {
      initUniLinks();
    }
  }

  @override
  void dispose() {
    stream?.cancel();
    _walletReactionDisposer?.call();
    _deepLinksReactionDisposer?.call();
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

  void handleDeepLinking(Uri? uri) async {
    if (uri == null || !mounted) return;

    widget.linkViewModel.currentLink = uri;

    if (uri.toString().startsWith(widget.trezorConnect.callbackBackUri)) {
      widget.trezorConnect.handleCallback(uri);
      return;
    }

    bool requireAuth = await widget.authService.requireAuth();

    if (!requireAuth &&
        (widget.authenticationStore.state == AuthenticationState.allowed ||
            widget.authenticationStore.state == AuthenticationState.allowedCreate)) {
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
        // Inactive is visible without input focus. Reached from resumed
        // it is the notification shade, a system dialog or focus loss
        // and must never lock; reached from hidden it is a desktop
        // window restored (or a tab visible again) without focus, which
        // stays inactive until it gains focus and may never pass
        // through resumed while already on screen. Only the second
        // case has the lock armed by the hidden/paused handlers, so
        // running the PIN check whenever [_isInactive] is set locks a
        // due PIN as soon as the dashboard becomes visible again,
        // focused or not, while a shade/dialog/focus cycle -- never
        // armed -- still cannot lock. A check that lands while the
        // unlock route is open is deferred to its close, exactly as on
        // resumed.
        if (_isInactive) {
          if (_isUnlockRouteOpen && !_authenticatedWhileUnlockOpen) {
            _resumedWhileUnlockOpen = true;
          }
          _checkRequireAuth();
        }
        break;
      case AppLifecycleState.hidden:
        _requireAuthGeneration++;
        widget.appStore.wallet?.pauseUpdates();
        // Hidden is real backgrounding, not a shade/focus change: on
        // desktop it is a minimized or fully occluded window and on web
        // a hidden tab, and neither ever reaches paused (paused is
        // iOS/Android only). On mobile hidden is synthesized just
        // before paused, so arming here covers every platform.
        _armLockOnBackground();
        break;
      case AppLifecycleState.paused:
        _requireAuthGeneration++;
        if (isQrScannerShown) {
          return;
        }

        _armLockOnBackground();

        if (widget.appStore.wallet?.type == WalletType.bitcoin) {
          bitcoin!.stopPayjoinSessions(widget.appStore.wallet!);
        }

        widget.tradeMonitor.stopTradeMonitoring();

        break;
      case AppLifecycleState.resumed:
        if (_isUnlockRouteOpen && !_authenticatedWhileUnlockOpen) {
          _resumedWhileUnlockOpen = true;
        }
        _checkRequireAuth();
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

  /// Arms the resume lock when the app really leaves the foreground
  /// (hidden or paused). Inactive alone never arms it: the notification
  /// shade, a system dialog and focus loss are inactive -> resumed with
  /// the app visible throughout. Arming only records that the next
  /// resume must re-check; whether it locks is decided by that check's
  /// result in [_checkRequireAuth]. The QR scanner is exempt, mirroring
  /// the paused handler. An open unlock route normally needs no arming
  /// -- it opened because the lock was armed, so [_isInactive] is
  /// already set -- but after a successful authentication [_reset]
  /// clears [_isInactive] while the route is still closing (or the
  /// TOTP page is up), and backgrounding in that window must arm like
  /// any other or a PIN that becomes due during it is lost: the close
  /// handler skips its re-check after an authentication and a later
  /// resume would find nothing armed. [_backgroundedWhileUnlockOpen]
  /// records that case so the close handler re-checks when the app
  /// already returned to visible before the route finished closing.
  void _armLockOnBackground() {
    if (isQrScannerShown || _isInactive) {
      return;
    }
    if (widget.authenticationStore.state == AuthenticationState.allowed ||
        widget.authenticationStore.state == AuthenticationState.allowedCreate) {
      if (_isUnlockRouteOpen) {
        _backgroundedWhileUnlockOpen = true;
      }
      setState(() {
        _requestAuth = false;
        _setInactive(true);
      });
      _updateBottomSheetHold();
    }
  }

  /// Runs a requireAuth check and applies its result unless a newer check
  /// or lifecycle/unlock transition superseded it. A result that arrives
  /// while the unlock route is open is not applied (a "no PIN due" must
  /// never release the dashboard under the unlock route, and a "PIN due"
  /// is already what the open route enforces); instead the check is
  /// re-run when the route closes, see [_onUnlockRouteClosed].
  void _checkRequireAuth() {
    final generation = ++_requireAuthGeneration;
    widget.authService.requireAuth().then((value) {
      if (!mounted || generation != _requireAuthGeneration) {
        return;
      }
      if (_isUnlockRouteOpen) {
        if (!_authenticatedWhileUnlockOpen) {
          _resumedWhileUnlockOpen = true;
        }
        return;
      }
      setState(() {
        _requestAuth = value;
        if (value) {
          // A due PIN only locks when the app really went to the
          // background: _isInactive is armed by the hidden/paused
          // handlers (and cleared by a successful authentication or a
          // "no PIN due" result), never by inactive. Returning from the
          // notification shade, a system dialog or a focus change is
          // inactive -> resumed with no hidden/paused in between, so it
          // must not lock, not even with the "always" timeout, while a
          // minimized desktop window or hidden tab (hidden, never
          // paused) does. The deferred re-check after
          // the unlock route closes without authentication still locks:
          // _isInactive stayed true while the route was open. Only lock
          // in the allowed state, mirroring the paused handler.
          if (_isInactive &&
              (widget.authenticationStore.state == AuthenticationState.allowed ||
                  widget.authenticationStore.state == AuthenticationState.allowedCreate)) {
            // Allow build() to push the unlock route again.
            _postFrameCallback = false;
            _setInactive(true);
          }
        } else if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
          // A "no PIN due" result while only visible-but-unfocused
          // (inactive, after hidden) shows the dashboard but keeps the
          // lock armed until a focused resume confirms it, so a PIN
          // that becomes due in between still locks on focus gain.
          _setInactive(false);
        }
      });
      _updateBottomSheetHold();
    });
  }

  @override
  Widget build(BuildContext context) {
    // this only happens when the app has been in the background for some time
    // this does NOT trigger when the app is started from the "closed" state!
    if (_isInactive && !_postFrameCallback && _requestAuth) {
      _postFrameCallback = true;
      _isUnlockRouteOpen = true;
      _resumedWhileUnlockOpen = false;
      _authenticatedWhileUnlockOpen = false;
      _backgroundedWhileUnlockOpen = false;
      _requireAuthGeneration++;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        bool isTotpPageNext = false;
        final unlockRoute = widget.navigatorKey.currentState?.pushNamed(
          Routes.unlock,
          arguments: (bool isAuthenticatedSuccessfully, AuthPageState auth) {
            if (!isAuthenticatedSuccessfully) {
              return;
            }
            final useTotp = widget.appStore.settingsStore.useTOTP2FA;
            final shouldUseTotp2FAToAccessWallets =
                widget.appStore.settingsStore.shouldRequireTOTP2FAForAccessingWallet;
            if (useTotp && shouldUseTotp2FAToAccessWallets) {
              isTotpPageNext = true;
              _reset();
              auth.close(
                route: Routes.totpAuthCodePage,
                arguments: TotpAuthArgumentsModel(
                  onTotpAuthenticationFinished:
                      (bool isAuthenticatedSuccessfully, TotpAuthCodePageState totpAuth) {
                    if (!isAuthenticatedSuccessfully) {
                      return;
                    }
                    _reset();
                    totpAuth
                        .close(
                          route: widget.linkViewModel.getRouteToGo(),
                          arguments: widget.linkViewModel.getRouteArgs(),
                        )
                        .whenComplete(_onUnlockRouteClosed);
                    widget.linkViewModel.currentLink = null;
                  },
                  isForSetup: false,
                  isClosable: false,
                ),
              );
            } else {
              _reset();
              auth.close(
                route: widget.linkViewModel.getRouteToGo(),
                arguments: widget.linkViewModel.getRouteArgs(),
              );
              widget.linkViewModel.currentLink = null;
            }
          },
        );
        unlockRoute?.then((_) {
          if (!isTotpPageNext) {
            _onUnlockRouteClosed();
          }
        });
      });
    }

    return WillPopScope(
      onWillPop: () async => false,
      child: widget.child,
    );
  }

  void _reset() {
    // Successful authentication: any resume check deferred while the
    // unlock route was open is moot, the anchor was just refreshed. (With
    // the "always" timeout a re-check on close would re-lock immediately.)
    // A backgrounding recorded before this authentication is moot for
    // the same reason; only one after it, while the route is still
    // closing, arms the lock again.
    _authenticatedWhileUnlockOpen = true;
    _resumedWhileUnlockOpen = false;
    _backgroundedWhileUnlockOpen = false;
    _requireAuthGeneration++;
    setState(() {
      _postFrameCallback = false;
      _setInactive(false);
    });

    // Apply any missed theme changes after successful authentication
    if (widget.appStore.themeStore.themeMode == ThemeMode.system) {
      Future.delayed(Duration(milliseconds: 100), () {
        final systemTheme = widget.appStore.themeStore.getThemeFromSystem();
        if (widget.appStore.themeStore.currentTheme != systemTheme) {
          widget.appStore.themeStore.setTheme(systemTheme);
        }
      });
    }
  }

  void _setInactive(bool value) {
    _isInactive = value;
    _isInactiveController.add(value);
  }

  void _onUnlockRouteClosed() {
    _requireAuthGeneration++;
    _isUnlockRouteOpen = false;
    _updateBottomSheetHold();
    // A resume while the route was open had its requireAuth result
    // deferred; re-run it now so a PIN that became due is not lost when
    // the route closed without a successful authentication. After a
    // successful authentication there is nothing to re-check -- unless
    // the app backgrounded again while the route was still closing
    // and already came back to visible (inactive or resumed) before
    // the close finished: the checks from that return were dropped
    // because of the authentication, so re-run one now or a PIN that
    // became due during that backgrounding never locks. If it is
    // still hidden/paused, do not check (or push the unlock route)
    // in the background; the armed _isInactive carries the lock to
    // the inactive/resumed check on return.
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    final recheck = (_resumedWhileUnlockOpen && !_authenticatedWhileUnlockOpen) ||
        (_backgroundedWhileUnlockOpen &&
            (lifecycleState == AppLifecycleState.inactive ||
                lifecycleState == AppLifecycleState.resumed));
    _resumedWhileUnlockOpen = false;
    _authenticatedWhileUnlockOpen = false;
    _backgroundedWhileUnlockOpen = false;
    if (recheck && mounted) {
      _checkRequireAuth();
    }
  }

  void _updateBottomSheetHold() {
    widget.bottomSheetService.isOnHold.value = _isInactive || _isUnlockRouteOpen;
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
